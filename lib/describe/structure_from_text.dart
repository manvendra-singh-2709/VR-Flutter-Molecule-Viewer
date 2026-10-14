import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api.dart';
import '../models/structure.dart';
import 'ai_service.dart';

/// Progress steps shown on the Describe screen while a structure is built.
enum DescribeStep {
  lookingUpName('Looking up the name in PubChem…'),
  askingAi('Understanding your description with AI…'),
  fetching3d('Downloading 3D coordinates from PubChem…'),
  readingStructure('Reading atoms and bonds…');

  const DescribeStep(this.label);

  final String label;
}

/// Builds a temporary [Structure] from a typed or spoken description:
///
/// 1. A plain name ("caffeine") or SMILES ("CCO") is looked up in PubChem
///    directly — no AI and no API key needed.
/// 2. Otherwise an AI service (Groq or Gemini, with failover between them)
///    identifies the compound (name + SMILES).
/// 3. PubChem supplies its experimental/computed 3D conformer (SDF), which the
///    app's `/parse_structure` API turns into atoms and bonds.
class StructureFromText {
  StructureFromText({required this.aiServices, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  /// Providers tried in order; empty when no key is set (descriptions then
  /// need a plain name).
  final List<AiService> aiServices;
  final http.Client _http;

  static const String _pubChem = 'https://pubchem.ncbi.nlm.nih.gov/rest/pug';

  Future<Structure> build(String rawText, {required void Function(DescribeStep step) onStep}) async {
    final String text = rawText.trim();
    if (text.isEmpty) {
      throw DescribeException('Type or say a molecule first — for example "caffeine".');
    }
    if (text.length > 600) {
      throw DescribeException('That description is too long. Please keep it under 600 characters.');
    }

    int? compoundId;
    String displayName = text;

    // 1. Plain names and SMILES go straight to PubChem.
    if (_looksLikeSmiles(text)) {
      onStep(DescribeStep.lookingUpName);
      compoundId = await _compoundIdFor('smiles', text);
      // Names with digits ("1-propanol") can look like SMILES; try both.
      if (compoundId == null && _looksLikeName(text)) compoundId = await _compoundIdFor('name', text);
    } else if (_looksLikeName(text)) {
      onStep(DescribeStep.lookingUpName);
      compoundId = await _compoundIdFor('name', text);
    }

    // 2. Anything else (or an unknown name) needs an AI service.
    if (compoundId == null) {
      if (aiServices.isEmpty) {
        throw DescribeException(
          'PubChem doesn\'t know "$text" as a compound name. To describe molecules in your own '
          'words, add a free Groq or Gemini API key with the "AI keys" button.',
        );
      }
      onStep(DescribeStep.askingAi);
      final MoleculeIdentification identification = await _identifyWithFailover(text);
      onStep(DescribeStep.lookingUpName);
      if (identification.name.isNotEmpty) {
        compoundId = await _compoundIdFor('name', identification.name);
        displayName = identification.name;
      }
      if (compoundId == null && identification.smiles.isNotEmpty) {
        compoundId = await _compoundIdFor('smiles', identification.smiles);
      }
      if (compoundId == null) {
        throw DescribeException(
          'The AI suggested "${identification.name.isEmpty ? identification.smiles : identification.name}", '
          'but PubChem has no record of it. Try a more common name.',
        );
      }
    }

    // 3. 3D coordinates from PubChem, parsed by the app's API.
    onStep(DescribeStep.fetching3d);
    final String sdfText = await _threeDimensionalSdf(compoundId, displayName);
    onStep(DescribeStep.readingStructure);
    final Structure structure;
    try {
      structure = await Api.parse(utf8.encode(sdfText), '${_fileNameFor(displayName)}.sdf');
    } on ApiException catch (parseError) {
      throw DescribeException('The structure could not be read: ${parseError.message}');
    } on http.ClientException {
      throw DescribeException('Could not reach the structure API. Check the internet connection.');
    }
    if (structure.atoms.isEmpty) {
      throw DescribeException('PubChem returned an empty structure for "$displayName".');
    }
    return structure;
  }

  /// Asks each provider in turn; a provider problem (overloaded, bad key,
  /// rate limit, offline) moves on to the next one.
  Future<MoleculeIdentification> _identifyWithFailover(String description) async {
    final List<String> providerProblems = <String>[];
    for (final AiService service in aiServices) {
      try {
        return await service.identify(description);
      } on DescribeException catch (failure) {
        if (!failure.isServiceProblem) rethrow;
        providerProblems.add(failure.message);
      }
    }
    throw DescribeException(
      providerProblems.length == 1
          ? '${providerProblems.single} Please try again in a minute.'
          : 'No AI service could answer right now — ${providerProblems.join(' ')} Please try again in a minute.',
    );
  }

  /// PubChem compound ID for a name or SMILES, or null when PubChem has none.
  Future<int?> _compoundIdFor(String identifierType, String identifier) async {
    final http.Response response = await _send(
      () => _http.post(
        Uri.parse('$_pubChem/compound/$identifierType/cids/TXT'),
        body: <String, String>{identifierType: identifier},
      ),
    );
    if (response.statusCode == 404 || response.statusCode == 400) return null;
    _throwOnPubChemError(response);
    final String firstLine = response.body.trim().split('\n').first.trim();
    final int? compoundId = int.tryParse(firstLine);
    return (compoundId == null || compoundId == 0) ? null : compoundId;
  }

  Future<String> _threeDimensionalSdf(int compoundId, String displayName) async {
    final http.Response response = await _send(
      () => _http.get(Uri.parse('$_pubChem/compound/cid/$compoundId/SDF?record_type=3d')),
    );
    if (response.statusCode == 404) {
      throw DescribeException(
        'PubChem has no 3D model for "$displayName" — it is probably too large or flexible '
        '(e.g. proteins and polymers). Try a small molecule.',
      );
    }
    _throwOnPubChemError(response);
    return response.body;
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 25));
    } on TimeoutException {
      throw DescribeException('PubChem took too long to answer. Please try again.');
    } on http.ClientException {
      throw DescribeException('Could not reach PubChem. Check the internet connection.');
    }
  }

  void _throwOnPubChemError(http.Response response) {
    if (response.statusCode == 503 || response.statusCode == 429) {
      throw DescribeException('PubChem is busy right now. Wait a few seconds and try again.');
    }
    if (response.statusCode != 200) {
      throw DescribeException('PubChem returned an error (${response.statusCode}).');
    }
  }

  /// One short token with SMILES-only characters, e.g. "CCO" or "c1ccccc1O".
  static bool _looksLikeSmiles(String text) {
    if (text.contains(' ') || text.length < 2) return false;
    final bool usesSmilesSyntax = RegExp(r'[=#\[\]()@+\\/]|\d').hasMatch(text);
    final bool onlySmilesCharacters = RegExp(r'^[A-Za-z0-9@+\-\[\]()=#$/\\%.:*]+$').hasMatch(text);
    final bool allUpperOrganicAtoms = RegExp(r'^[CNOSPFIBrcl]+$').hasMatch(text) && text == text.toUpperCase();
    return onlySmilesCharacters && (usesSmilesSyntax || allUpperOrganicAtoms);
  }

  /// Short text without sentence words is worth trying as a compound name.
  static bool _looksLikeName(String text) {
    final List<String> words = text.split(RegExp(r'\s+'));
    if (words.length > 5 || text.length > 80) return false;
    const Set<String> sentenceWords = <String>{
      'the', 'a', 'an', 'which', 'that', 'with', 'in', 'of', 'is', 'molecule', 'found', 'used', 'make', 'show',
    };
    return !words.any((String word) => sentenceWords.contains(word.toLowerCase()));
  }

  static String _fileNameFor(String displayName) {
    final String cleaned = displayName.trim().replaceAll(RegExp(r'[^A-Za-z0-9 _\-]'), '').replaceAll(' ', '_');
    return cleaned.isEmpty ? 'described_structure' : cleaned;
  }
}
