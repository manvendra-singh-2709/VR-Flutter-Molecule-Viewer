class Bond {
  const Bond(this.atom1, this.atom2);

  final int atom1;
  final int atom2;

  Map<String, Object?> toJson() => <String, Object?>{'atom1': atom1, 'atom2': atom2};
}
