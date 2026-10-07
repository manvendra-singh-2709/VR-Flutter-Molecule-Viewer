import 'atom.dart';
import 'bond.dart';

typedef JsonMap = Map<String, Object?>;

class Structure {
  Structure({
    required this.name,
    required this.format,
    required this.atomCount,
    required this.atoms,
    required this.bonds,
  });

  final String name;
  final String format;
  final int atomCount;
  final List<Atom> atoms;
  final List<Bond> bonds;

  factory Structure.fromJson(JsonMap json, {String? fallbackName}) {
    final List<Object?> atomJsonList = json['atoms'] as List<Object?>? ?? const <Object?>[];
    final List<Atom> atoms = <Atom>[];
    for (int atomPosition = 0; atomPosition < atomJsonList.length; atomPosition++) {
      final JsonMap atomJson = atomJsonList[atomPosition]! as JsonMap;
      final Object? position = atomJson['position'];
      // view.js accepts [x, y, z], {x, y, z} or x/y/z directly on the atom.
      double coordinate(String axis, int axisIndex) {
        final Object? value = switch (position) {
          List<Object?>() => position[axisIndex],
          Map<String, Object?>() => position[axis],
          _ => atomJson[axis],
        };
        return (value as num? ?? 0).toDouble();
      }

      atoms.add(
        Atom(
          (atomJson['index'] as num?)?.toInt() ?? atomPosition + 1,
          (atomJson['species'] ?? atomJson['symbol'] ?? atomJson['element'] ?? 'X').toString(),
          coordinate('x', 0),
          coordinate('y', 1),
          coordinate('z', 2),
        ),
      );
    }

    final List<Object?> bondJsonList = json['bonds'] as List<Object?>? ?? const <Object?>[];
    final List<Bond> bonds = <Bond>[
      for (final Object? bondEntry in bondJsonList)
        if (bondEntry case final JsonMap bondJson)
          Bond(
            ((bondJson['atom1'] ?? bondJson['i'] ?? bondJson['from'])! as num).toInt(),
            ((bondJson['atom2'] ?? bondJson['j'] ?? bondJson['to'])! as num).toInt(),
          ),
    ];

    return Structure(
      name: (json['name'] ?? json['file_name'] ?? fallbackName ?? 'Created Structure').toString(),
      format: (json['format'] ?? '').toString(),
      atomCount: (json['atom_count'] as num?)?.toInt() ?? atoms.length,
      atoms: atoms,
      bonds: bonds,
    );
  }

  JsonMap toJson() => <String, Object?>{
    'name': name,
    'format': format,
    'atom_count': atomCount,
    'atoms': <JsonMap>[for (final Atom atom in atoms) atom.toJson()],
    'bonds': <JsonMap>[for (final Bond bond in bonds) bond.toJson()],
  };
}
