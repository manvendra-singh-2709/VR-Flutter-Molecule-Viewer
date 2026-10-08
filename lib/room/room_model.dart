import '../api.dart' show JsonMap;

/// One sphere of the ball-and-stick model, in Å (right-handed structure
/// coordinates, the same as Spatial SDK / OpenXR world space).
class RoomAtom {
  const RoomAtom({
    required this.x,
    required this.y,
    required this.z,
    required this.radius,
    required this.hexColor,
  });

  final double x;
  final double y;
  final double z;
  final double radius;
  final String hexColor;

  JsonMap toJson() => <String, Object?>{
        'x': x,
        'y': y,
        'z': z,
        'radius': radius,
        'color': hexColor,
      };
}

/// One bond rod between two atom centres, in Å.
class RoomBond {
  const RoomBond({
    required this.startX,
    required this.startY,
    required this.startZ,
    required this.endX,
    required this.endY,
    required this.endZ,
  });

  final double startX;
  final double startY;
  final double startZ;
  final double endX;
  final double endY;
  final double endZ;

  JsonMap toJson() => <String, Object?>{
        'start': <double>[startX, startY, startZ],
        'end': <double>[endX, endY, endZ],
      };
}

/// Everything Room Mode needs to rebuild the molecule exactly as the 2D
/// viewer draws it (same radii, colours and bonds), plus the original
/// structure JSON so the viewer can be reopened on return.
class RoomModel {
  const RoomModel({
    required this.atoms,
    required this.bonds,
    required this.bondRadius,
    required this.bondHexColor,
    required this.structureJson,
  });

  final List<RoomAtom> atoms;
  final List<RoomBond> bonds;
  final double bondRadius;
  final String bondHexColor;
  final JsonMap structureJson;

  JsonMap toJson() => <String, Object?>{
        'atoms': <JsonMap>[for (final RoomAtom atom in atoms) atom.toJson()],
        'bonds': <JsonMap>[for (final RoomBond bond in bonds) bond.toJson()],
        'bondRadius': bondRadius,
        'bondColor': bondHexColor,
        'structure': structureJson,
      };
}
