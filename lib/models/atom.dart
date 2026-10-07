class Atom {
  Atom(this.index, this.species, this.x, this.y, this.z);

  final int index;
  final String species;
  double x;
  double y;
  double z;

  Map<String, Object?> toJson() => <String, Object?>{
    'index': index,
    'species': species,
    'position': <String, double>{'x': x, 'y': y, 'z': z},
  };
}
