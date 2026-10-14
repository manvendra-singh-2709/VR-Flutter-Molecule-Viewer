import 'dart:typed_data';

/// What an AI service understood from a free-text description.
class MoleculeIdentification {
  const MoleculeIdentification({required this.name, required this.smiles});

  /// Common or IUPAC name PubChem is likely to know, e.g. "caffeine".
  final String name;

  /// Canonical SMILES, used when the name lookup fails.
  final String smiles;
}

/// A failure the user can act on; [message] is shown as-is.
///
/// [isServiceProblem] marks failures of the provider itself (overloaded,
/// down, rate-limited, unreachable, bad key) — another provider may still
/// succeed. Answers about the molecule ("not a molecule", "ambiguous") are
/// not service problems and are shown directly.
class DescribeException implements Exception {
  DescribeException(this.message, {this.isServiceProblem = false});

  final String message;
  final bool isServiceProblem;

  @override
  String toString() => message;
}

/// One AI provider (Gemini, Groq, …) used by the Describe screen.
abstract class AiService {
  /// Shown in messages, e.g. "Gemini".
  String get providerName;

  /// Identifies the compound a description refers to.
  Future<MoleculeIdentification> identify(String description);

  /// Transcribes recorded speech (16 kHz mono WAV) to text.
  Future<String> transcribe(Uint8List wavAudio);
}

/// Shared instructions so every provider answers in the same JSON shape.
const String moleculeIdentificationInstructions =
    'You identify chemical compounds for a molecular 3D viewer. The user describes a molecule '
    'in plain language, possibly via voice dictation with transcription errors. '
    'Return the single most likely specific compound. '
    'name: a common or IUPAC name that PubChem recognises. smiles: its canonical SMILES. '
    'If the text is not about a specific chemical compound, set status to "not_a_molecule". '
    'If it could reasonably be several different compounds, set status to "ambiguous". '
    'Put a short, friendly explanation for the user in message (one sentence). '
    'Answer only with a JSON object with the keys status, name, smiles and message, where '
    'status is one of "ok", "not_a_molecule" or "ambiguous".';

/// Turns the provider's parsed JSON answer into an identification, throwing
/// the user-facing explanation for non-molecules and ambiguous text.
MoleculeIdentification identificationFromAnswer(Map<String, Object?> answer) {
  final String status = (answer['status'] ?? '').toString().trim();
  final String message = (answer['message'] ?? '').toString().trim();
  final String name = (answer['name'] ?? '').toString().trim();
  final String smiles = (answer['smiles'] ?? '').toString().trim();
  if (status == 'not_a_molecule') {
    throw DescribeException(message.isNotEmpty ? message : 'That does not seem to describe a chemical compound.');
  }
  if (status == 'ambiguous') {
    throw DescribeException(
      message.isNotEmpty ? message : 'That could be several compounds — please be more specific.',
    );
  }
  if (name.isEmpty && smiles.isEmpty) {
    throw DescribeException('The AI could not name a compound for that description.');
  }
  return MoleculeIdentification(name: name, smiles: smiles);
}

/// Picks models in order of [preferredModelIds] that the key can use; when
/// the provider's model list could not be read, the preferences are tried
/// as-is.
List<String> chooseModels(List<String> preferredModelIds, Set<String>? availableModelIds) {
  if (availableModelIds == null || availableModelIds.isEmpty) return preferredModelIds;
  final List<String> chosen = <String>[
    for (final String modelId in preferredModelIds)
      if (availableModelIds.contains(modelId)) modelId,
  ];
  return chosen.isEmpty ? preferredModelIds : chosen;
}
