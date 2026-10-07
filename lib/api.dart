import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'models/structure.dart';

const String apiBase = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://molecule-viewer-apis.vercel.app',
);

typedef JsonMap = Map<String, Object?>;

class Folder {
  Folder(this.name, this.files);

  final String name;
  final List<String> files;
}

/// Display colour and covalent radius for one element, from `/atom_visuals`.
class AtomVisual {
  const AtomVisual(this.color, this.radius);

  final String color;
  final double radius;
}

/// One periodic-table entry from `/element_data`.
class ElementInfo {
  const ElementInfo(this.atomicNumber, this.symbol, this.covalentRadius);

  final int atomicNumber;
  final String symbol;
  final double covalentRadius;
}

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Replaces the web app's sessionStorage "temporaryStructure".
class Session {
  static Structure? temporaryStructure;
}

class Api {
  static Uri _endpoint(String path, [Map<String, String>? queryParameters]) {
    final Uri url = Uri.parse('$apiBase$path').replace(queryParameters: queryParameters);
    debugPrint('Url is: $url');
    return url;
  }

  static JsonMap _decodeJson(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes)) as JsonMap;

  static bool _isSuccess(http.Response response) => response.statusCode >= 200 && response.statusCode < 300;

  static Future<List<JsonMap>> supportedFormats() async {
    final http.Response response = await http.get(_endpoint('/supported_formats'));
    if (!_isSuccess(response)) {
      throw ApiException('Unable to load supported formats');
    }
    final List<Object?> formatList = _decodeJson(response)['formats'] as List<Object?>? ?? const <Object?>[];
    return <JsonMap>[
      for (final Object? format in formatList)
        if (format case final JsonMap formatJson) formatJson,
    ];
  }

  static Future<List<Folder>> folders() async {
    final http.Response response = await http.get(_endpoint('/get_folders'));
    if (!_isSuccess(response)) throw ApiException('Failed to load folders');
    final Object? folderList = _decodeJson(response)['folders'];
    if (folderList is! List<Object?>) {
      throw ApiException('Invalid folder response');
    }
    return <Folder>[
      for (final Object? folderEntry in folderList)
        if (folderEntry case final JsonMap folderJson)
          Folder(folderJson['name'].toString(), <String>[
            for (final Object? fileName in folderJson['files'] as List<Object?>? ?? const <Object?>[])
              fileName.toString(),
          ]),
    ];
  }

  /// Mirrors browse.js / view.js: a 2xx with a `message` and no atoms is an error.
  static Future<Structure> structure(String folderName, String fileName) async {
    final http.Response response = await http.get(
      _endpoint('/get_structure', <String, String>{'folder_name': folderName, 'file_name': fileName}),
    );
    final JsonMap responseJson = _decodeJson(response);
    if (!_isSuccess(response) || !responseJson.containsKey('atoms')) {
      throw ApiException((responseJson['message'] ?? 'Unable to load structure').toString());
    }
    return Structure.fromJson(responseJson, fallbackName: fileName);
  }

  static Future<Structure> parse(List<int> fileBytes, String fileName) async {
    final http.MultipartRequest request = http.MultipartRequest('POST', _endpoint('/parse_structure'))
      ..files.add(http.MultipartFile.fromBytes('file', fileBytes, filename: fileName));
    final http.Response response = await http.Response.fromStream(await request.send());
    final JsonMap responseJson = _decodeJson(response);
    if (!_isSuccess(response) || responseJson['atoms'] is! List<Object?>) {
      throw ApiException((responseJson['message'] ?? 'Unable to parse structure').toString());
    }
    return Structure.fromJson(responseJson, fallbackName: fileName);
  }

  static Future<Map<String, AtomVisual>> atomVisuals() async {
    try {
      final http.Response response = await http.get(_endpoint('/atom_visuals'));
      if (response.statusCode != 200) return <String, AtomVisual>{};
      final JsonMap elementVisuals = _decodeJson(response)['elements'] as JsonMap? ?? <String, Object?>{};
      return <String, AtomVisual>{
        for (final MapEntry<String, Object?> elementEntry in elementVisuals.entries)
          if (elementEntry.value case final JsonMap visualJson)
            elementEntry.key: AtomVisual(
              (visualJson['color'] ?? '#CCCCCC').toString(),
              (visualJson['radius'] as num?)?.toDouble() ?? 0.7,
            ),
      };
    } catch (_) {
      return <String, AtomVisual>{}; // view.js falls back silently
    }
  }

  static Future<List<ElementInfo>> elements() async {
    final http.Response response = await http.get(_endpoint('/element_data'));
    if (response.statusCode != 200) throw ApiException('Unable to load elements');
    final List<Object?> elementList =
        _decodeJson(response)['elements'] as List<Object?>? ?? const <Object?>[];
    return <ElementInfo>[
      for (final Object? elementEntry in elementList)
        if (elementEntry case final JsonMap elementJson)
          ElementInfo(
            (elementJson['atomic_number']! as num).toInt(),
            elementJson['symbol'].toString(),
            (elementJson['covalent_radius']! as num).toDouble(),
          ),
    ];
  }
}
