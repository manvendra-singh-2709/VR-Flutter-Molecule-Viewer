import 'package:shared_preferences/shared_preferences.dart';

import 'ai_service.dart';
import 'gemini_client.dart';
import 'groq_client.dart';

/// The AI keys in use: saved on this device from the "AI keys" dialog, or
/// baked in at build time with `--dart-define=GEMINI_API_KEY=...` /
/// `--dart-define=GROQ_API_KEY=...` (a saved key wins). Never put a key in
/// source code.
class AiKeys {
  const AiKeys({this.geminiKey = '', this.groqKey = ''});

  final String geminiKey;
  final String groqKey;

  bool get hasAnyKey => geminiKey.isNotEmpty || groqKey.isNotEmpty;

  /// Providers to try, in order. Groq first when both are set: its free tier
  /// is rarely overloaded, and Gemini then acts as the backup.
  List<AiService> get services => <AiService>[
    if (groqKey.isNotEmpty) GroqClient(groqKey),
    if (geminiKey.isNotEmpty) GeminiClient(geminiKey),
  ];
}

class ApiKeyStore {
  // Storage slot names (not the keys themselves).
  static const String _geminiPreference = 'gemini_api_key';
  static const String _groqPreference = 'groq_api_key';

  static const String _buildTimeGeminiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const String _buildTimeGroqKey = String.fromEnvironment('GROQ_API_KEY');

  static Future<AiKeys> load() async {
    try {
      final SharedPreferences preferences = await SharedPreferences.getInstance();
      String savedOr(String preferenceName, String buildTimeKey) {
        final String savedKey = preferences.getString(preferenceName)?.trim() ?? '';
        return savedKey.isNotEmpty ? savedKey : buildTimeKey;
      }

      return AiKeys(
        geminiKey: savedOr(_geminiPreference, _buildTimeGeminiKey),
        groqKey: savedOr(_groqPreference, _buildTimeGroqKey),
      );
    } catch (_) {
      return const AiKeys(geminiKey: _buildTimeGeminiKey, groqKey: _buildTimeGroqKey);
    }
  }

  static Future<void> save(AiKeys keys) async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    Future<void> store(String preferenceName, String apiKey) async {
      final String trimmedKey = apiKey.trim();
      if (trimmedKey.isEmpty) {
        await preferences.remove(preferenceName);
      } else {
        await preferences.setString(preferenceName, trimmedKey);
      }
    }

    await store(_geminiPreference, keys.geminiKey);
    await store(_groqPreference, keys.groqKey);
  }
}
