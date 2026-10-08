import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../api.dart';
import '../models/atom.dart';
import '../models/bond.dart';
import '../models/structure.dart';
import '../room/room_model.dart';
import '../theme.dart';
import 'atom_color_schemes.dart';
import 'orbit_input.dart';

/// What a click in the viewer hit.
sealed class PickResult {}

class PickedAtom extends PickResult {
  PickedAtom(this.atom);

  final Atom atom;
}

class PickedBond extends PickResult {
  PickedBond(this.atom1Index, this.atom2Index);

  final int atom1Index;
  final int atom2Index;
}

/// An atom's scene node plus what is needed to recolour it.
class _AtomNodeEntry {
  _AtomNodeEntry(this.node, this.atom, this.standardHexColor);

  final Node node;
  final Atom atom;
  final String standardHexColor;
}

/// Ball-and-stick scene from view.js: spheres of radius
/// max(visualRadius × 0.55, 0.2), 0.08 Å grey bonds, cyan selection colour.
class StructureScene {
  StructureScene() {
    scene.add(cameraNode);
    applyStudioLighting(
      scene,
      keyLightPosition: vm.Vector3(10, 15, 10),
      fillLightPosition: vm.Vector3(-10, 5, -10),
      fillLightColor: vm.Vector3(0x88 / 255, 0xaa / 255, 1),
    );
    orbit = createOrbitController(vm.Vector3(10, 8, 10), vm.Vector3.zero());
    cameraNode.addComponent(orbit);
  }

  static const AtomVisual _fallbackVisual = AtomVisual('#CCCCCC', 0.7);

  final Scene scene = Scene();
  final Node cameraNode = Node()..addComponent(CameraComponent(activateOnMount: true));
  late OrbitCameraController orbit;

  /// Number of bonds listed in the info panel (includes unmatched ones,
  /// like view.js).
  int bondCount = 0;

  /// The model as drawn, for Room Mode; set by [build].
  RoomModel? roomModel;

  /// Current atom colouring (see [applyColorScheme]).
  AtomColorScheme colorScheme = AtomColorScheme.standard;

  /// Legend for [colorScheme] over this structure's species.
  List<ColorLegendEntry> colorLegendEntries = const <ColorLegendEntry>[];

  final List<_AtomNodeEntry> _atomNodes = <_AtomNodeEntry>[];

  static const double _bondRadius = 0.08;
  static const String _bondHexColor = '#9CA3AF';

  final Node _moleculeRoot = Node();
  final Map<Node, PickResult> _pickResultByNode = <Node, PickResult>{};
  final Map<String, PhysicallyBasedMaterial> _materialByColor = <String, PhysicallyBasedMaterial>{};
  final Map<double, Geometry> _sphereByRadius = <double, Geometry>{};
  late final PhysicallyBasedMaterial _bondMaterial = _createMaterial(_bondHexColor, 0.5);
  late final PhysicallyBasedMaterial _selectionMaterial = _createMaterial('#00F0FF', 0.3);
  Node? _selectedNode;
  Mesh? _selectedNodeOriginalMesh;

  /// Bounding box of all spheres, in right-handed structure coordinates.
  vm.Aabb3? _structureBounds;

  PhysicallyBasedMaterial _createMaterial(String hexColor, double roughness) => PhysicallyBasedMaterial()
    ..baseColorFactor = linearColor(colorFromHex(hexColor))
    ..metallicFactor = 0
    ..roughnessFactor = roughness;

  void build(Structure structure, Map<String, AtomVisual> atomVisuals) {
    final Map<int, Atom> atomByIndex = <int, Atom>{};
    final List<RoomAtom> roomAtoms = <RoomAtom>[];
    final List<RoomBond> roomBonds = <RoomBond>[];
    vm.Vector3 boundsMin = vm.Vector3.all(double.infinity);
    vm.Vector3 boundsMax = vm.Vector3.all(-double.infinity);
    for (final Atom atom in structure.atoms) {
      final AtomVisual visual = atomVisuals[atom.species] ?? _fallbackVisual;
      final double sphereRadius = math.max(visual.radius * 0.55, 0.2);
      final Geometry sphere = _sphereByRadius.putIfAbsent(
        sphereRadius,
        () => SphereGeometry(radius: sphereRadius, segments: 32, rings: 32),
      );
      final PhysicallyBasedMaterial material = _materialByColor.putIfAbsent(
        visual.color,
        () => _createMaterial(visual.color, 0.3),
      );
      final vm.Vector3 atomPosition = vm.Vector3(atom.x, atom.y, atom.z);
      final Node atomNode = Node(mesh: Mesh(sphere, material))..position = toSceneSpace(atomPosition);
      _moleculeRoot.add(atomNode);
      _pickResultByNode[atomNode] = PickedAtom(atom);
      _atomNodes.add(_AtomNodeEntry(atomNode, atom, visual.color));
      atomByIndex[atom.index] = atom;
      roomAtoms.add(RoomAtom(x: atom.x, y: atom.y, z: atom.z, radius: sphereRadius, hexColor: visual.color));
      final vm.Vector3 radiusVector = vm.Vector3.all(sphereRadius);
      vm.Vector3.min(boundsMin, atomPosition - radiusVector, boundsMin);
      vm.Vector3.max(boundsMax, atomPosition + radiusVector, boundsMax);
    }

    // Bonds from the file; view.js computes them only when none are given.
    List<Bond> bonds = structure.bonds;
    if (bonds.isEmpty) {
      bonds = <Bond>[
        for (int firstIndex = 0; firstIndex < structure.atoms.length; firstIndex++)
          for (int secondIndex = firstIndex + 1; secondIndex < structure.atoms.length; secondIndex++)
            if (_isBonded(structure.atoms[firstIndex], structure.atoms[secondIndex], atomVisuals))
              Bond(structure.atoms[firstIndex].index, structure.atoms[secondIndex].index),
      ];
    }
    bondCount = bonds.length;

    final CylinderGeometry bondCylinder = CylinderGeometry(
      bottomRadius: _bondRadius,
      topRadius: _bondRadius,
      height: 1,
      radialSegments: 12,
    );
    for (final Bond bond in bonds) {
      final Atom? firstAtom = atomByIndex[bond.atom1];
      final Atom? secondAtom = atomByIndex[bond.atom2];
      if (firstAtom == null || secondAtom == null) continue;
      final vm.Vector3 start = vm.Vector3(firstAtom.x, firstAtom.y, firstAtom.z);
      final vm.Vector3 end = vm.Vector3(secondAtom.x, secondAtom.y, secondAtom.z);
      final vm.Vector3 sceneDirection = toSceneSpace(end) - toSceneSpace(start);
      final double bondLength = sceneDirection.length;
      if (bondLength < 1e-5) continue;
      // The cylinder is built along +Y with unit height.
      final Node bondNode = Node(mesh: Mesh(bondCylinder, _bondMaterial))
        ..position = toSceneSpace((start + end) * 0.5)
        ..rotation = vm.Quaternion.fromTwoVectors(vm.Vector3(0, 1, 0), sceneDirection / bondLength)
        ..scale = vm.Vector3(1, bondLength, 1);
      _moleculeRoot.add(bondNode);
      _pickResultByNode[bondNode] = PickedBond(bond.atom1, bond.atom2);
      roomBonds.add(
        RoomBond(startX: start.x, startY: start.y, startZ: start.z, endX: end.x, endY: end.y, endZ: end.z),
      );
    }
    roomModel = RoomModel(
      atoms: roomAtoms,
      bonds: roomBonds,
      bondRadius: _bondRadius,
      bondHexColor: _bondHexColor,
      structureJson: structure.toJson(),
    );

    scene.add(_moleculeRoot);
    _updateColorLegend();
    if (structure.atoms.isNotEmpty) {
      _structureBounds = vm.Aabb3.minMax(boundsMin, boundsMax);
    }
    resetView();
  }

  /// Recolours every atom (keeping the cyan selection highlight) and the
  /// Room Mode model, so the room shows the same colours.
  void applyColorScheme(AtomColorScheme scheme) {
    colorScheme = scheme;
    final List<String> hexColors = <String>[];
    for (int atomPosition = 0; atomPosition < _atomNodes.length; atomPosition++) {
      final _AtomNodeEntry entry = _atomNodes[atomPosition];
      final String hexColor = atomHexColor(
        scheme,
        species: entry.atom.species,
        atomPosition: atomPosition,
        atomCount: _atomNodes.length,
        standardHexColor: entry.standardHexColor,
      );
      hexColors.add(hexColor);
      final PhysicallyBasedMaterial material = _materialByColor.putIfAbsent(
        hexColor,
        () => _createMaterial(hexColor, 0.3),
      );
      final Mesh currentMesh = identical(entry.node, _selectedNode)
          ? _selectedNodeOriginalMesh!
          : entry.node.mesh!;
      final Mesh recolouredMesh = Mesh(currentMesh.primitives.first.geometry, material);
      if (identical(entry.node, _selectedNode)) {
        _selectedNodeOriginalMesh = recolouredMesh; // stays cyan until deselected
      } else {
        entry.node.mesh = recolouredMesh;
      }
    }
    final RoomModel? currentRoomModel = roomModel;
    if (currentRoomModel != null) {
      roomModel = RoomModel(
        atoms: <RoomAtom>[
          for (int atomPosition = 0; atomPosition < currentRoomModel.atoms.length; atomPosition++)
            RoomAtom(
              x: currentRoomModel.atoms[atomPosition].x,
              y: currentRoomModel.atoms[atomPosition].y,
              z: currentRoomModel.atoms[atomPosition].z,
              radius: currentRoomModel.atoms[atomPosition].radius,
              hexColor: hexColors[atomPosition],
            ),
        ],
        bonds: currentRoomModel.bonds,
        bondRadius: currentRoomModel.bondRadius,
        bondHexColor: currentRoomModel.bondHexColor,
        structureJson: currentRoomModel.structureJson,
      );
    }
    _updateColorLegend();
  }

  void _updateColorLegend() {
    colorLegendEntries = colorLegend(
      colorScheme,
      speciesInOrder: <String>[for (final _AtomNodeEntry entry in _atomNodes) entry.atom.species],
      standardHexColorBySpecies: <String, String>{
        for (final _AtomNodeEntry entry in _atomNodes) entry.atom.species: entry.standardHexColor,
      },
    );
  }

  /// view.js fallback bond rule: 0.1 Å < distance ≤ 1.25 × (r1 + r2).
  static bool _isBonded(Atom firstAtom, Atom secondAtom, Map<String, AtomVisual> atomVisuals) {
    final double firstRadius = (atomVisuals[firstAtom.species] ?? _fallbackVisual).radius;
    final double secondRadius = (atomVisuals[secondAtom.species] ?? _fallbackVisual).radius;
    final double distance = vm.Vector3(
      firstAtom.x - secondAtom.x,
      firstAtom.y - secondAtom.y,
      firstAtom.z - secondAtom.z,
    ).length;
    return distance > 0.1 && distance <= (firstRadius + secondRadius) * 1.25;
  }

  /// view.js resetView(): camera at centre + (d, 0.7d, d), d = 2.5 × max extent.
  void resetView() {
    final vm.Aabb3? bounds = _structureBounds;
    final OrbitCameraController resetOrbit;
    if (bounds == null) {
      resetOrbit = createOrbitController(vm.Vector3(0, 0, 10), vm.Vector3.zero());
    } else {
      final vm.Vector3 boundsSize = bounds.max - bounds.min;
      final double largestDimension = <double>[
        boundsSize.x,
        boundsSize.y,
        boundsSize.z,
        1.0,
      ].reduce(math.max);
      final double cameraDistance = largestDimension * 2.5;
      resetOrbit = createOrbitController(
        bounds.center + vm.Vector3(cameraDistance, cameraDistance * 0.7, cameraDistance),
        bounds.center,
      );
    }
    cameraNode.removeComponent(orbit);
    orbit = resetOrbit;
    cameraNode.addComponent(orbit);
  }

  /// Ray-picks under [viewPoint] and highlights what it hits, as view.js does.
  PickResult? pick(Offset viewPoint, Size viewSize) {
    final Camera? activeCamera = scene.camera;
    if (activeCamera == null) return null;
    final SceneRaycastHit? hit = scene.raycast(
      activeCamera.screenPointToRay(viewPoint, viewSize),
      where: _pickResultByNode.containsKey,
    );
    if (hit == null) return null;
    final Node hitNode = hit.node;
    // Restore the previous selection's colour, then tint the new one cyan.
    _selectedNode?.mesh = _selectedNodeOriginalMesh;
    _selectedNode = hitNode;
    _selectedNodeOriginalMesh = hitNode.mesh;
    hitNode.mesh = Mesh(hitNode.mesh!.primitives.first.geometry, _selectionMaterial);
    return _pickResultByNode[hitNode];
  }
}
