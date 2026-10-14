import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'ai_service.dart';

export 'ai_service.dart' show DescribeException, MoleculeIdentification;

/// Google Gemini (free key from aistudio.google.com/apikey).
///
/// Reliability: Gemini answers 503 "model is overloaded" when a model is busy,
/// which has nothing to do with the key. Each model is retried with growing
/// waits, then the next model is tried; the model list comes from the API so
/// renamed or retired models are skipped.
class GeminiClient implements AiService {
  GeminiClient(
    this.apiKey, {
    http.Client? httpClient,
    this.retryDelays = const <Duration>[Duration(milliseconds: 1200), Duration(milliseconds: 3000)],
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final http.Client _http;

  /// Waits between attempts on the same model after a 5xx answer.
  final List<Duration> retryDelays;

  @override
  String get providerName => 'Gemini';

  static const String _apiBase = 'https://generativelanguage.googleapis.com/v1beta';

  /// Newest stable Flash models first, then Flash-Lite, then older ones.
  static const List<String> _preferredModels = <String>[
    'gemini-3.8-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-flash-latest',
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
  ];

  static const Map<String, Object?> _responseSchema = <String, Object?>{
    'type': 'OBJECT',
    'properties': <String, Object?>{
      'status': <String, Object?>{
        'type': 'STRING',
        'enum': <String>['ok', 'not_a_molecule', 'ambiguous'],
      },
      'name': <String, Object?>{'type': 'STRING'},
      'smiles': <String, Object?>{'type': 'STRING'},
      'message': <String, Object?>{'type': 'STRING'},
    },
    'required': <String>['status', 'message'],
  };

  Set<String>? _availableModels;

  @override
  Future<MoleculeIdentification> identify(String description) async {
    final String answerText = await _generate(<String, Object?>{
      'systemInstruction': <String, Object?>{
        'parts': <Object?>[
          <String, Object?>{'text': moleculeIdentificationInstructions},
        ],
      },
      'contents': <Object?>[
        <String, Object?>{
          'role': 'user',
          'parts': <Object?>[
            <String, Object?>{'text': description},
          ],
        },
      ],
      'generationConfig': <String, Object?>{
        'temperature': 0,
        'responseMimeType': 'application/json',
        'responseSchema': _responseSchema,
      },
    });
    final Map<String, Object?> answer;
    try {
      answer = jsonDecode(answerText) as Map<String, Object?>;
    } catch (_) {
      throw DescribeException('The Gemini answer could not be read. Please try again.', isServiceProblem: true);
    }
    return identificationFromAnswer(answer);
  }

  @override
  Future<String> transcribe(Uint8List wavAudio) async {
    final String transcript = await _generate(<String, Object?>{
      'contents': <Object?>[
        <String, Object?>{
          'role': 'user',
          'parts': <Object?>[
            <String, Object?>{
              'text':
                  'Transcribe this speech exactly as spoken. It is someone naming or describing a '
                  'chemical compound. Reply with only the transcript, no quotes or commentary. '
                  'If there is no speech, reply with an empty string.',
            },
            <String, Object?>{
              'inline_data': <String, Object?>{'mime_type': 'audio/wav', 'data': base64Encode(wavAudio)},
            },
          ],
        },
      ],
      'generationConfig': <String, Object?>{'temperature': 0},
    });
    return transcript.trim();
  }

  /// Runs [requestBody] against the preferred available models, retrying
  /// overloaded ones, and returns the answer text.
  Future<String> _generate(Map<String, Object?> requestBody) async {
    final List<String> models = chooseModels(_preferredModels, await _listAvailableModels());
    DescribeException? lastFailure;
    for (final String modelId in models) {
      for (int attempt = 0; attempt <= retryDelays.length; attempt++) {
        if (attempt > 0) await Future<void>.delayed(retryDelays[attempt - 1]);
        final _Attempt result = await _attempt(modelId, requestBody);
        if (result.answerText != null) return result.answerText!;
        lastFailure = result.failure;
        if (!result.isRetryable) break; // e.g. model missing → next model
      }
      if (lastFailure != null && !lastFailure.isServiceProblem) throw lastFailure;
      if (lastFailure?.message.contains('rejected') ?? false) throw lastFailure!; // bad key: same for all models
    }
    throw lastFailure ??
        DescribeException('No Gemini model is available for this key right now.', isServiceProblem: true);
  }

  Future<_Attempt> _attempt(String modelId, Map<String, Object?> requestBody) async {
    final http.Response response;
    try {
      response = await _http
          .post(
            Uri.parse('$_apiBase/models/$modelId:generateContent'),
            headers: <String, String>{'Content-Type': 'application/json', 'x-goog-api-key': apiKey},
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 40));
    } on TimeoutException {
      return _Attempt.failed(
        DescribeException('Gemini took too long to answer.', isServiceProblem: true),
        isRetryable: true,
      );
    } on http.ClientException {
      // package:http reports offline / DNS / socket failures this way.
      return _Attempt.failed(
        DescribeException('Could not reach Gemini. Check the internet connection.', isServiceProblem: true),
        isRetryable: false,
      );
    }

    final int statusCode = response.statusCode;
    if (statusCode == 200) {
      try {
        return _Attempt.succeeded(_answerText(response.body));
      } on DescribeException catch (unreadable) {
        return _Attempt.failed(unreadable, isRetryable: true);
      }
    }
    final bool isBadKey =
        statusCode == 401 ||
        (statusCode == 400 && (response.body.contains('API_KEY_INVALID') || response.body.contains('API key not valid')));
    if (isBadKey) {
      return _Attempt.failed(
        DescribeException('The Gemini API key was rejected. Check it in "AI keys".', isServiceProblem: true),
        isRetryable: false,
      );
    }
    return switch (statusCode) {
      403 => _Attempt.failed(
        DescribeException('This Gemini key is not allowed to use the API (permission denied).', isServiceProblem: true),
        isRetryable: false,
      ),
      404 => _Attempt.failed(
        DescribeException('Gemini model "$modelId" is not available for this key.', isServiceProblem: true),
        isRetryable: false,
      ),
      429 => _Attempt.failed(
        DescribeException('The free Gemini quota is used up for now.', isServiceProblem: true),
        isRetryable: false,
      ),
      >= 500 => _Attempt.failed(
        DescribeException('Gemini is overloaded right now ($statusCode).', isServiceProblem: true),
        isRetryable: true,
      ),
      _ => _Attempt.failed(
        DescribeException('Gemini returned an error ($statusCode).', isServiceProblem: true),
        isRetryable: false,
      ),
    };
  }

  /// Model IDs this key can call, or null if the list could not be read.
  Future<Set<String>?> _listAvailableModels() async {
    if (_availableModels != null) return _availableModels;
    try {
      final http.Response response = await _http
          .get(Uri.parse('$_apiBase/models?pageSize=200'), headers: <String, String>{'x-goog-api-key': apiKey})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final List<Object?> models =
          (jsonDecode(response.body) as Map<String, Object?>)['models'] as List<Object?>? ?? const <Object?>[];
      _availableModels = <String>{
        for (final Object? model in models)
          if (model case final Map<String, Object?> modelJson)
            if ((modelJson['supportedGenerationMethods'] as List<Object?>? ?? const <Object?>[]).contains(
              'generateContent',
            ))
              modelJson['name'].toString().replaceFirst('models/', ''),
      };
      return _availableModels;
    } catch (_) {
      return null;
    }
  }

  /// Gemini wraps the answer in candidates[0].content.parts[*].text.
  static String _answerText(String responseBody) {
    try {
      final Map<String, Object?> envelope = jsonDecode(responseBody) as Map<String, Object?>;
      final List<Object?> candidates = envelope['candidates'] as List<Object?>? ?? const <Object?>[];
      if (candidates.isEmpty) {
        throw DescribeException('Gemini declined to answer that request.');
      }
      final Map<String, Object?> content =
          (candidates.first! as Map<String, Object?>)['content'] as Map<String, Object?>? ??
          const <String, Object?>{};
      final List<Object?> parts = content['parts'] as List<Object?>? ?? const <Object?>[];
      return parts.map((Object? part) => (part as Map<String, Object?>?)?['text']?.toString() ?? '').join();
    } on DescribeException {
      rethrow;
    } catch (_) {
      throw DescribeException('The Gemini answer could not be read.', isServiceProblem: true);
    }
  }
}

class _Attempt {
  _Attempt.succeeded(String this.answerText) : failure = null, isRetryable = false;

  _Attempt.failed(DescribeException this.failure, {required this.isRetryable}) : answerText = null;

  final String? answerText;
  final DescribeException? failure;
  final bool isRetryable;
}
