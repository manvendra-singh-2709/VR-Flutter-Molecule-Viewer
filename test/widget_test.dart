import 'package:flutter_test/flutter_test.dart';
import 'package:vr_molecular_view/models/atom.dart';
import 'package:vr_molecular_view/models/bond.dart';
import 'package:vr_molecular_view/models/structure.dart';

void main() {
  test('parses the /get_structure JSON shape (0-based indices, object positions)', () {
    final Structure waterStructure = Structure.fromJson(<String, Object?>{
      'name': 'water.xyz',
      'format': '.xyz',
      'atom_count': 3,
      'atoms': <Object?>[
        <String, Object?>{
          'index': 0,
          'species': 'O',
          'position': <String, Object?>{'x': 0.0, 'y': 0.0, 'z': 0.0},
        },
        <String, Object?>{
          'index': 1,
          'species': 'H',
          'position': <String, Object?>{'x': 0.757, 'y': 0.586, 'z': 0.0},
        },
        <String, Object?>{
          'index': 2,
          'species': 'H',
          'position': <String, Object?>{'x': -0.757, 'y': 0.586, 'z': 0.0},
        },
      ],
      'bonds': <Object?>[
        <String, Object?>{'atom1': 0, 'atom2': 1},
        <String, Object?>{'atom1': 0, 'atom2': 2},
      ],
    });

    expect(waterStructure.atoms.length, 3);
    expect(waterStructure.atoms[1].species, 'H');
    expect(waterStructure.atoms[1].x, closeTo(0.757, 1e-9));
    expect(waterStructure.bonds.map((Bond bond) => (bond.atom1, bond.atom2)), <(int, int)>[(0, 1), (0, 2)]);
  });

  test('accepts array positions and defaults a missing index to 1-based', () {
    final Structure carbonStructure = Structure.fromJson(<String, Object?>{
      'atoms': <Object?>[
        <String, Object?>{
          'species': 'C',
          'position': <Object?>[1, 2, 3],
        },
      ],
    });

    expect(carbonStructure.atoms.single.index, 1);
    expect(carbonStructure.atoms.single.z, 3);
    expect(carbonStructure.name, 'Created Structure');
  });

  test('round-trips the builder save shape', () {
    final Structure createdStructure = Structure(
      name: 'Created Structure',
      format: 'ASE',
      atomCount: 1,
      atoms: <Atom>[Atom(1, 'C', 0, 0, 0)],
      bonds: const <Bond>[],
    );

    final Structure reparsedStructure = Structure.fromJson(createdStructure.toJson());

    expect(reparsedStructure.toJson(), createdStructure.toJson());
  });
}
