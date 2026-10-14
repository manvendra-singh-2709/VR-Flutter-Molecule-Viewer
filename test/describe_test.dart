import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vr_molecular_view/describe/ai_service.dart';
import 'package:vr_molecular_view/describe/gemini_client.dart';
import 'package:vr_molecular_view/describe/groq_client.dart';
import 'package:vr_molecular_view/describe/structure_from_text.dart';

/// A Gemini response whose JSON answer is [answer].
http.Response geminiAnswer(Map<String, Object?> answer) => http.Response(
  jsonEncode(<String, Object?>{
    'candidates': <Object?>[
      <String, Object?>{
        'content': <String, Object?>{
          'parts': <Object?>[
            <String, Object?>{'text': jsonEncode(answer)},
          ],
        },
      },
    ],
  }),
  200,
);

Future<String> failureMessage(Future<Object?> Function() action) async {
  try {
    await action();
  } on DescribeException catch (error) {
    return error.message;
  }
  fail('expected a DescribeException');
}

void main() {
  group('GeminiClient', () {
    test('returns the identified name and SMILES', () async {
      final GeminiClient client = GeminiClient(
        'test-key',
        httpClient: MockClient(
          (http.Request request) async =>
              geminiAnswer(<String, Object?>{'status': 'ok', 'name': 'caffeine', 'smiles': 'CN1C=NC2=C1C(=O)N(C(=O)N2C)C', 'message': ''}),
        ),
      );
      final MoleculeIdentification identification = await client.identify('the stimulant in coffee');
      expect(identification.name, 'caffeine');
      expect(identification.smiles, startsWith('CN1'));
    });

    test('sends the key in a header, not the URL', () async {
      late http.Request sentRequest;
      final GeminiClient client = GeminiClient(
        'secret-key',
        httpClient: MockClient((http.Request request) async {
          sentRequest = request;
          return geminiAnswer(<String, Object?>{'status': 'ok', 'name': 'water', 'smiles': 'O', 'message': ''});
        }),
      );
      await client.identify('water');
      expect(sentRequest.headers['x-goog-api-key'], 'secret-key');
      expect(sentRequest.url.toString(), isNot(contains('secret-key')));
    });

    test('explains non-molecules, bad keys and quota limits', () async {
      GeminiClient clientReturning(http.Response response) =>
          GeminiClient('k', httpClient: MockClient((http.Request request) async => response));

      expect(
        await failureMessage(
          () => clientReturning(
            geminiAnswer(<String, Object?>{'status': 'not_a_molecule', 'message': 'That is a city, not a molecule.'}),
          ).identify('Paris'),
        ),
        'That is a city, not a molecule.',
      );
      expect(
        await failureMessage(
          () => clientReturning(http.Response('{"error":{"status":"API_KEY_INVALID"}}', 400)).identify('x'),
        ),
        contains('rejected'),
      );
      expect(
        await failureMessage(() => clientReturning(http.Response('{}', 429)).identify('x')),
        contains('quota'),
      );
    });

    test('falls back to the next model when one is unavailable', () async {
      final List<String> requestedModels = <String>[];
      final GeminiClient client = GeminiClient(
        'k',
        httpClient: MockClient((http.Request request) async {
          if (request.method == 'GET') return http.Response('{"models": []}', 200);
          requestedModels.add(request.url.pathSegments.last);
          if (requestedModels.length == 1) return http.Response('{}', 404);
          return geminiAnswer(<String, Object?>{'status': 'ok', 'name': 'water', 'smiles': 'O', 'message': ''});
        }),
      );
      expect((await client.identify('water')).name, 'water');
      expect(requestedModels.length, 2);
    });
  });

  group('StructureFromText', () {
    test('rejects empty input', () async {
      expect(
        await failureMessage(
          () => StructureFromText(aiServices: const <AiService>[]).build('   ', onStep: (DescribeStep step) {}),
        ),
        contains('Type or say'),
      );
    });

    test('asks for an AI key when PubChem does not know the text', () async {
      final StructureFromText builder = StructureFromText(
        aiServices: const <AiService>[],
        httpClient: MockClient((http.Request request) async => http.Response('', 404)),
      );
      expect(
        await failureMessage(
          () => builder.build('the molecule that makes chillies hot', onStep: (DescribeStep step) {}),
        ),
        contains('Gemini API key'),
      );
    });

    test('explains when PubChem has no 3D model', () async {
      final List<DescribeStep> steps = <DescribeStep>[];
      final StructureFromText builder = StructureFromText(
        aiServices: const <AiService>[],
        httpClient: MockClient((http.Request request) async {
          if (request.url.path.endsWith('/cids/TXT')) return http.Response('5770\n', 200);
          return http.Response('', 404); // no 3D conformer
        }),
      );
      expect(
        await failureMessage(() => builder.build('insulin', onStep: steps.add)),
        contains('no 3D model'),
      );
      expect(steps, <DescribeStep>[DescribeStep.lookingUpName, DescribeStep.fetching3d]);
    });
  });

  group('Reliability', () {
    test('Gemini retries an overloaded (503) model and then succeeds', () async {
      int generateCalls = 0;
      final GeminiClient client = GeminiClient(
        'k',
        retryDelays: const <Duration>[Duration.zero, Duration.zero],
        httpClient: MockClient((http.Request request) async {
          if (request.method == 'GET') return http.Response('{"models": []}', 200);
          generateCalls++;
          if (generateCalls < 3) return http.Response('{"error":{"status":"UNAVAILABLE"}}', 503);
          return geminiAnswer(<String, Object?>{'status': 'ok', 'name': 'caffeine', 'smiles': 'C', 'message': ''});
        }),
      );
      expect((await client.identify('coffee stimulant')).name, 'caffeine');
      expect(generateCalls, 3);
    });

    test('Groq parses JSON answers, even wrapped in prose', () async {
      final GroqClient client = GroqClient(
        'k',
        httpClient: MockClient((http.Request request) async {
          if (request.method == 'GET') return http.Response('{"data": [{"id": "openai/gpt-oss-20b"}]}', 200);
          expect(request.headers['Authorization'], 'Bearer k');
          return http.Response(
            jsonEncode(<String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'message': <String, Object?>{
                    'content': 'Here you go: {"status":"ok","name":"capsaicin","smiles":"CC(C)","message":""}',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      expect((await client.identify('what makes chillies hot')).name, 'capsaicin');
    });

    test('Groq transcribes recorded speech with Whisper', () async {
      final GroqClient client = GroqClient(
        'k',
        httpClient: MockClient((http.Request request) async {
          if (request.method == 'GET') return http.Response('{"data": [{"id": "whisper-large-v3-turbo"}]}', 200);
          expect(request.url.path, endsWith('/audio/transcriptions'));
          return http.Response('{"text": " caffeine "}', 200);
        }),
      );
      expect(await client.transcribe(Uint8List(16)), 'caffeine');
    });

    test('a busy provider fails over to the next one', () async {
      final StructureFromText builder = StructureFromText(
        aiServices: <AiService>[_AlwaysBusyService(), _FixedAnswerService('caffeine')],
        httpClient: MockClient((http.Request request) async {
          if (request.url.path.endsWith('/cids/TXT')) {
            // The description itself is not a PubChem name; the AI's answer is.
            final bool isAiAnswer = request.bodyFields.values.contains('caffeine');
            return isAiAnswer ? http.Response('2519\n', 200) : http.Response('', 404);
          }
          return http.Response('', 404); // stop at the 3D download
        }),
      );
      final List<DescribeStep> steps = <DescribeStep>[];
      expect(
        await failureMessage(() => builder.build('the stimulant in coffee', onStep: steps.add)),
        contains('no 3D model'),
      );
      expect(steps, contains(DescribeStep.askingAi));
    });
  });
}

class _AlwaysBusyService implements AiService {
  @override
  String get providerName => 'Busy';

  @override
  Future<MoleculeIdentification> identify(String description) async =>
      throw DescribeException('Busy is overloaded (503).', isServiceProblem: true);

  @override
  Future<String> transcribe(Uint8List wavAudio) async => throw UnimplementedError();
}

class _FixedAnswerService implements AiService {
  _FixedAnswerService(this.name);

  final String name;

  @override
  String get providerName => 'Fixed';

  @override
  Future<MoleculeIdentification> identify(String description) async =>
      MoleculeIdentification(name: name, smiles: '');

  @override
  Future<String> transcribe(Uint8List wavAudio) async => name;
}
