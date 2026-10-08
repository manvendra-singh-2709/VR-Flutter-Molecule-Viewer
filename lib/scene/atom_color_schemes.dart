import 'package:flutter/painting.dart' show HSVColor;

/// How atoms are coloured in the viewer (and in Room Mode).
enum AtomColorScheme {
  /// The colours served by the API's `/atom_visuals` (Jmol-style).
  standard('Standard'),

  /// Classic Corey–Pauling–Koltun model colours.
  cpk('CPK'),

  /// The RasMol "CPK" palette, also used by PyMOL-style viewers.
  rasmol('RasMol'),

  /// By periodic-table family (alkali metals, halogens, …).
  elementGroup('Groups'),

  /// By position in the structure file, red → violet.
  rainbow('Rainbow');

  const AtomColorScheme(this.label);

  final String label;
}

/// One legend entry: a swatch colour and what it stands for.
class ColorLegendEntry {
  const ColorLegendEntry(this.label, this.hexColor);

  final String label;
  final String hexColor;
}

/// Hex colour for one atom under [scheme]. [standardHexColor] is the API's
/// colour for the element; [atomPosition] / [atomCount] place it for Rainbow.
String atomHexColor(
  AtomColorScheme scheme, {
  required String species,
  required int atomPosition,
  required int atomCount,
  required String standardHexColor,
}) {
  return switch (scheme) {
    AtomColorScheme.standard => standardHexColor,
    AtomColorScheme.cpk => _cpkColors[species] ?? _cpkOtherColor,
    AtomColorScheme.rasmol => _rasmolColors[species] ?? _rasmolOtherColor,
    AtomColorScheme.elementGroup => elementGroupOf(species).hexColor,
    AtomColorScheme.rainbow => rainbowHexColor(atomPosition, atomCount),
  };
}

/// Legend for a structure's species under [scheme]. Rainbow has no
/// per-element legend (the viewer draws a gradient bar instead).
List<ColorLegendEntry> colorLegend(
  AtomColorScheme scheme, {
  required List<String> speciesInOrder,
  required Map<String, String> standardHexColorBySpecies,
}) {
  final List<String> uniqueSpecies = speciesInOrder.toSet().toList();
  return switch (scheme) {
    AtomColorScheme.rainbow => const <ColorLegendEntry>[],
    AtomColorScheme.elementGroup => <ColorLegendEntry>[
      for (final ElementGroup group in uniqueSpecies.map(elementGroupOf).toSet())
        ColorLegendEntry(group.label, group.hexColor),
    ],
    _ => <ColorLegendEntry>[
      for (final String species in uniqueSpecies)
        ColorLegendEntry(
          species,
          atomHexColor(
            scheme,
            species: species,
            atomPosition: 0,
            atomCount: 1,
            standardHexColor: standardHexColorBySpecies[species] ?? '#CCCCCC',
          ),
        ),
    ],
  };
}

/// Red (first atom) → violet (last atom).
String rainbowHexColor(int atomPosition, int atomCount) {
  final double fraction = atomCount <= 1 ? 0 : atomPosition / (atomCount - 1);
  final HSVColor hsv = HSVColor.fromAHSV(1, fraction * 270, 0.75, 0.95);
  final int argb = hsv.toColor().toARGB32();
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

// ---- CPK (Corey–Pauling–Koltun) ----------------------------------------------

const String _cpkOtherColor = '#DD77FF';
const Map<String, String> _cpkColors = <String, String>{
  'H': '#FFFFFF',
  'C': '#222222',
  'N': '#2233FF',
  'O': '#FF2200',
  'F': '#1FF01F',
  'Cl': '#1FF01F',
  'Br': '#992200',
  'I': '#6600BB',
  'He': '#00FFFF',
  'Ne': '#00FFFF',
  'Ar': '#00FFFF',
  'Kr': '#00FFFF',
  'Xe': '#00FFFF',
  'P': '#FF9900',
  'S': '#DDDD00',
  'B': '#FFAA77',
  'Li': '#7700FF',
  'Na': '#7700FF',
  'K': '#7700FF',
  'Rb': '#7700FF',
  'Cs': '#7700FF',
  'Fr': '#7700FF',
  'Be': '#007700',
  'Mg': '#007700',
  'Ca': '#007700',
  'Sr': '#007700',
  'Ba': '#007700',
  'Ra': '#007700',
  'Ti': '#999999',
  'Fe': '#DD7700',
};

// ---- RasMol ------------------------------------------------------------------

const String _rasmolOtherColor = '#FF1493';
const Map<String, String> _rasmolColors = <String, String>{
  'C': '#C8C8C8',
  'O': '#F00000',
  'H': '#FFFFFF',
  'N': '#8F8FFF',
  'S': '#FFC832',
  'Cl': '#00FF00',
  'B': '#00FF00',
  'P': '#FFA500',
  'Fe': '#FFA500',
  'Ba': '#FFA500',
  'Na': '#0000FF',
  'Mg': '#228B22',
  'Zn': '#A52A2A',
  'Cu': '#A52A2A',
  'Ni': '#A52A2A',
  'Br': '#A52A2A',
  'Ca': '#808090',
  'Mn': '#808090',
  'Al': '#808090',
  'Ti': '#808090',
  'Cr': '#808090',
  'Ag': '#808090',
  'F': '#DAA520',
  'Si': '#DAA520',
  'Au': '#DAA520',
  'I': '#A020F0',
  'Li': '#B22222',
  'He': '#FFC0CB',
};

// ---- Periodic-table families -------------------------------------------------

/// Periodic-table family, with a colour that reads well on the dark viewer.
enum ElementGroup {
  alkaliMetal('Alkali metal', '#FF6B6B'),
  alkalineEarthMetal('Alkaline earth', '#FFA94D'),
  transitionMetal('Transition metal', '#FFD43B'),
  postTransitionMetal('Post-transition metal', '#74C0FC'),
  metalloid('Metalloid', '#69DB7C'),
  nonmetal('Nonmetal', '#E9ECEF'),
  halogen('Halogen', '#38D9A9'),
  nobleGas('Noble gas', '#B197FC'),
  lanthanide('Lanthanide', '#F783AC'),
  actinide('Actinide', '#E599F7'),
  unknown('Other', '#868E96');

  const ElementGroup(this.label, this.hexColor);

  final String label;
  final String hexColor;
}

const Set<String> _alkaliMetals = <String>{'Li', 'Na', 'K', 'Rb', 'Cs', 'Fr'};
const Set<String> _alkalineEarthMetals = <String>{'Be', 'Mg', 'Ca', 'Sr', 'Ba', 'Ra'};
const Set<String> _postTransitionMetals = <String>{
  'Al',
  'Ga',
  'In',
  'Sn',
  'Tl',
  'Pb',
  'Bi',
  'Po',
  'Nh',
  'Fl',
  'Mc',
  'Lv',
};
const Set<String> _metalloids = <String>{'B', 'Si', 'Ge', 'As', 'Sb', 'Te'};
const Set<String> _nonmetals = <String>{'H', 'C', 'N', 'O', 'P', 'S', 'Se'};
const Set<String> _halogens = <String>{'F', 'Cl', 'Br', 'I', 'At', 'Ts'};
const Set<String> _nobleGases = <String>{'He', 'Ne', 'Ar', 'Kr', 'Xe', 'Rn', 'Og'};

/// Element symbols in atomic-number order (index + 1 = Z).
const List<String> _symbolsByAtomicNumber = <String>[
  'H', 'He', 'Li', 'Be', 'B', 'C', 'N', 'O', 'F', 'Ne', 'Na', 'Mg', 'Al', 'Si', 'P', 'S', 'Cl', 'Ar', //
  'K', 'Ca', 'Sc', 'Ti', 'V', 'Cr', 'Mn', 'Fe', 'Co', 'Ni', 'Cu', 'Zn', 'Ga', 'Ge', 'As', 'Se', 'Br', 'Kr', //
  'Rb', 'Sr', 'Y', 'Zr', 'Nb', 'Mo', 'Tc', 'Ru', 'Rh', 'Pd', 'Ag', 'Cd', 'In', 'Sn', 'Sb', 'Te', 'I', 'Xe', //
  'Cs', 'Ba', 'La', 'Ce', 'Pr', 'Nd', 'Pm', 'Sm', 'Eu', 'Gd', 'Tb', 'Dy', 'Ho', 'Er', 'Tm', 'Yb', 'Lu', //
  'Hf', 'Ta', 'W', 'Re', 'Os', 'Ir', 'Pt', 'Au', 'Hg', 'Tl', 'Pb', 'Bi', 'Po', 'At', 'Rn', //
  'Fr', 'Ra', 'Ac', 'Th', 'Pa', 'U', 'Np', 'Pu', 'Am', 'Cm', 'Bk', 'Cf', 'Es', 'Fm', 'Md', 'No', 'Lr', //
  'Rf', 'Db', 'Sg', 'Bh', 'Hs', 'Mt', 'Ds', 'Rg', 'Cn', 'Nh', 'Fl', 'Mc', 'Lv', 'Ts', 'Og',
];

ElementGroup elementGroupOf(String species) {
  if (_alkaliMetals.contains(species)) return ElementGroup.alkaliMetal;
  if (_alkalineEarthMetals.contains(species)) return ElementGroup.alkalineEarthMetal;
  if (_halogens.contains(species)) return ElementGroup.halogen;
  if (_nobleGases.contains(species)) return ElementGroup.nobleGas;
  if (_nonmetals.contains(species)) return ElementGroup.nonmetal;
  if (_metalloids.contains(species)) return ElementGroup.metalloid;
  if (_postTransitionMetals.contains(species)) return ElementGroup.postTransitionMetal;
  final int atomicNumber = _symbolsByAtomicNumber.indexOf(species) + 1;
  if (atomicNumber >= 57 && atomicNumber <= 71) return ElementGroup.lanthanide;
  if (atomicNumber >= 89 && atomicNumber <= 103) return ElementGroup.actinide;
  final bool isTransitionMetal =
      (atomicNumber >= 21 && atomicNumber <= 30) ||
      (atomicNumber >= 39 && atomicNumber <= 48) ||
      (atomicNumber >= 72 && atomicNumber <= 80) ||
      (atomicNumber >= 104 && atomicNumber <= 112);
  if (isTransitionMetal) return ElementGroup.transitionMetal;
  return ElementGroup.unknown;
}
