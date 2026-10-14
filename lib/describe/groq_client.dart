import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'ai_service.dart';

/// Groq (free key from console.groq.com/keys, no credit card): fast hosted
/// open models through an OpenAI-compatible API, plus Whisper speech-to-text.
class GroqClient implements AiService {
  GroqClient(this.apiKey, {http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final String apiKey;
  final http.Client _http;

  @override
  String get providerName => 'Groq';

  static const String _apiBase = 'https://api.groq.com/openai/v1';

  /// Strongest general chat models first; the live model list decides which
  /// of these (or other chat models) are used.
  static const List<String> _preferredChatModels = <String>[
    'openai/gpt-oss-120b',
    'openai/gpt-oss-20b',
    'llama-3.3-70b-versatile',
    'qwen/qwen3-32b',
    'moonshotai/kimi-k2-instruct',
    'llama-3.1-8b-instant',
  ];

  static const List<String> _preferredSpeechModels = <String>['whisper-large-v3-turbo', 'whisper-large-v3'];

  /// Models that are not general chat models.
  static final RegExp _nonChatModel = RegExp(r'whisper|guard|tts|playai|orpheus|embed|vision|compound', caseSensitive: false);

  Set<String>? _availableModels;

  Map<String, String> get _authorization => <String, String>{'Authorization': 'Bearer $apiKey'};

  @override
  Future<MoleculeIdentification> identify(String description) async {
    DescribeException? lastFailure;
    for (final String modelId in await _chatModels()) {
      try {
        return identificationFromAnswer(await _chatJson(modelId, description));
      } on DescribeException catch (failure) {
        if (!failure.isServiceProblem) rethrow; // an answer about the molecule
        lastFailure = failure;
        if (failure.message.contains('rejected')) rethrow; // bad key: same for every model
      }
    }
    throw lastFailure ?? DescribeException('No Groq chat model is available right now.', isServiceProblem: true);
  }

  @override
  Future<String> transcribe(Uint8List wavAudio) async {
    DescribeException? lastFailure;
    for (final String modelId in chooseModels(_preferredSpeechModels, await _listAvailableModels())) {
      final http.MultipartRequest request = http.MultipartRequest('POST', Uri.parse('$_apiBase/audio/transcriptions'))
        ..headers.addAll(_authorization)
        ..fields['model'] = modelId
        ..fields['response_format'] = 'json'
        ..fields['prompt'] = 'A chemical compound name or description, e.g. caffeine, acetylsalicylic acid.'
        ..files.add(http.MultipartFile.fromBytes('file', wavAudio, filename: 'speech.wav'));
      final http.Response response = await _send(() async => http.Response.fromStream(await _http.send(request)));
      if (response.statusCode == 200) {
        try {
          return ((jsonDecode(response.body) as Map<String, Object?>)['text'] ?? '').toString().trim();
        } catch (_) {
          lastFailure = DescribeException('The Groq transcript could not be read.', isServiceProblem: true);
          continue;
        }
      }
      lastFailure = _failureFor(response, modelId);
      if (lastFailure.message.contains('rejected')) throw lastFailure;
    }
    throw lastFailure ?? DescribeException('Groq speech-to-text is not available right now.', isServiceProblem: true);
  }

  Future<Map<String, Object?>> _chatJson(String modelId, String description) async {
    final http.Response response = await _send(
      () => _http.post(
        Uri.parse('$_apiBase/chat/completions'),
        headers: <String, String>{..._authorization, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, Object?>{
          'model': modelId,
          'temperature': 0,
          'response_format': <String, Object?>{'type': 'json_object'},
          'messages': <Object?>[
            <String, Object?>{'role': 'system', 'content': moleculeIdentificationInstructions},
            <String, Object?>{'role': 'user', 'content': description},
          ],
        }),
      ),
    );
    if (response.statusCode != 200) throw _failureFor(response, modelId);
    try {
      final Map<String, Object?> completion = jsonDecode(response.body) as Map<String, Object?>;
      final List<Object?> choices = completion['choices'] as List<Object?>? ?? const <Object?>[];
      final Map<String, Object?> message =
          (choices.first! as Map<String, Object?>)['message'] as Map<String, Object?>? ?? const <String, Object?>{};
      final String content = (message['content'] ?? '').toString();
      // Some models wrap JSON in prose or code fences; take the outermost object.
      final int jsonStart = content.indexOf('{');
      final int jsonEnd = content.lastIndexOf('}');
      return jsonDecode(content.substring(jsonStart, jsonEnd + 1)) as Map<String, Object?>;
    } catch (_) {
      throw DescribeException('The Groq answer could not be read.', isServiceProblem: true);
    }
  }

  DescribeException _failureFor(http.Response response, String modelId) => switch (response.statusCode) {
    401 => DescribeException('The Groq API key was rejected. Check it in "AI keys".', isServiceProblem: true),
    403 => DescribeException('This Groq key is not allowed to use "$modelId".', isServiceProblem: true),
    404 => DescribeException('Groq model "$modelId" is not available.', isServiceProblem: true),
    413 => DescribeException('The recording is too long for Groq — keep it under 30 seconds.'),
    429 => DescribeException('The free Groq rate limit is reached for now.', isServiceProblem: true),
    >= 500 => DescribeException('Groq is having problems right now (${response.statusCode}).', isServiceProblem: true),
    _ => DescribeException('Groq returned an error (${response.statusCode}).', isServiceProblem: true),
  };

  Future<List<String>> _chatModels() async {
    final Set<String>? available = await _listAvailableModels();
    final List<String> preferred = chooseModels(_preferredChatModels, available);
    if (available == null || preferred.any(available.contains)) return preferred;
    // None of the preferred models exist any more: use whatever chat models do.
    return <String>[...available.where((String modelId) => !_nonChatModel.hasMatch(modelId))]..sort();
  }

  Future<Set<String>?> _listAvailableModels() async {
    if (_availableModels != null) return _availableModels;
    try {
      final http.Response response = await _http
          .get(Uri.parse('$_apiBase/models'), headers: _authorization)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final List<Object?> models =
          (jsonDecode(response.body) as Map<String, Object?>)['data'] as List<Object?>? ?? const <Object?>[];
      _availableModels = <String>{
        for (final Object? model in models)
          if (model case final Map<String, Object?> modelJson) modelJson['id'].toString(),
      };
      return _availableModels;
    } catch (_) {
      return null;
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 40));
    } on TimeoutException {
      throw DescribeException('Groq took too long to answer.', isServiceProblem: true);
    } on http.ClientException {
      throw DescribeException('Could not reach Groq. Check the internet connection.', isServiceProblem: true);
    }
  }
}
