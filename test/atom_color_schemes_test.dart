import 'package:flutter_test/flutter_test.dart';
import 'package:vr_molecular_view/scene/atom_color_schemes.dart';

String colorOf(AtomColorScheme scheme, String species, {int atomPosition = 0, int atomCount = 1}) =>
    atomHexColor(
      scheme,
      species: species,
      atomPosition: atomPosition,
      atomCount: atomCount,
      standardHexColor: '#ABCDEF',
    );

void main() {
  test('standard keeps the API colour', () {
    expect(colorOf(AtomColorScheme.standard, 'O'), '#ABCDEF');
  });

  test('CPK and RasMol use their published element colours, with a fallback', () {
    expect(colorOf(AtomColorScheme.cpk, 'O'), '#FF2200');
    expect(colorOf(AtomColorScheme.cpk, 'Pt'), '#DD77FF');
    expect(colorOf(AtomColorScheme.rasmol, 'C'), '#C8C8C8');
    expect(colorOf(AtomColorScheme.rasmol, 'Pt'), '#FF1493');
  });

  test('elements are sorted into periodic-table families', () {
    expect(elementGroupOf('Na'), ElementGroup.alkaliMetal);
    expect(elementGroupOf('Cl'), ElementGroup.halogen);
    expect(elementGroupOf('Fe'), ElementGroup.transitionMetal);
    expect(elementGroupOf('Pt'), ElementGroup.transitionMetal);
    expect(elementGroupOf('Si'), ElementGroup.metalloid);
    expect(elementGroupOf('Ce'), ElementGroup.lanthanide);
    expect(elementGroupOf('U'), ElementGroup.actinide);
    expect(elementGroupOf('Ar'), ElementGroup.nobleGas);
    expect(elementGroupOf('O'), ElementGroup.nonmetal);
  });

  test('rainbow runs red for the first atom to violet for the last', () {
    expect(rainbowHexColor(0, 10), isNot(rainbowHexColor(9, 10)));
    expect(colorOf(AtomColorScheme.rainbow, 'C', atomPosition: 0, atomCount: 10), rainbowHexColor(0, 10));
    final String firstColor = rainbowHexColor(0, 10);
    expect(int.parse(firstColor.substring(1, 3), radix: 16), greaterThan(200)); // mostly red
  });

  test('legend lists each element once, in order of appearance', () {
    final List<ColorLegendEntry> legend = colorLegend(
      AtomColorScheme.cpk,
      speciesInOrder: <String>['O', 'H', 'H', 'O', 'Si'],
      standardHexColorBySpecies: const <String, String>{},
    );
    expect(legend.map((ColorLegendEntry entry) => entry.label), <String>['O', 'H', 'Si']);
    expect(
      colorLegend(
        AtomColorScheme.rainbow,
        speciesInOrder: <String>['O'],
        standardHexColorBySpecies: const <String, String>{},
      ),
      isEmpty,
    );
  });
}
