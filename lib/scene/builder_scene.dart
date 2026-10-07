import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../api.dart';
import '../models/atom.dart';
import '../models/bond.dart';
import '../models/structure.dart';
import '../theme.dart';
import 'orbit_input.dart';

/// An atom placed in the builder. [position] is in right-handed structure
/// coordinates (Å); the scene node holds the converted scene position.
class BuilderAtom {
  BuilderAtom(this.element, this.position, this.node, this.material);

  final ElementInfo element;
  vm.Vector3 position;
  final Node node;
  final PhysicallyBasedMaterial material;
}

/// create.js atom colours by atomic number; everything else is #94a3b8.
const Map<int, String> _colorByAtomicNumber = <int, String>{
  1: '#ffffff',
  6: '#444444',
  7: '#3050f8',
  8: '#ff0d0d',
  9: '#90e050',
  15: '#ff8000',
  16: '#ffff30',
  17: '#1ff01f',
  35: '#a62929',
  53: '#940094',
};
const String _defaultAtomColor = '#94a3b8';

/// The create.js 3D scene: atoms only (bonds are computed on save).
class BuilderScene {
  BuilderScene() {
    scene.add(cameraNode);
    applyStudioLighting(
      scene,
      keyLightPosition: vm.Vector3(5, 8, 10),
      fillLightPosition: vm.Vector3(-8, -3, 5),
      fillLightColor: vm.Vector3(0x88 / 255, 0xcc / 255, 1),
    );
    orbit = createOrbitController(
      vm.Vector3(7, 6, 8),
      vm.Vector3.zero(),
      rotateSpeedScale: 0.7,
      panSpeed: 0.8,
    );
    cameraNode.addComponent(orbit);
  }

  final Scene scene = Scene();
  final Node cameraNode = Node()..addComponent(CameraComponent(activateOnMount: true));
  late final OrbitCameraController orbit;
  final List<BuilderAtom> atoms = <BuilderAtom>[];

  /// The "Safety factor" slider: d_min = safety × (r_cov,1 + r_cov,2).
  double safetyFactor = 0.80;

  final Map<double, Geometry> _sphereByRadius = <double, Geometry>{};

  static double displayRadius(ElementInfo element) {
    return math.max(element.covalentRadius * 0.35, 0.12);
  }

  vm.Ray? _rayThrough(Offset viewPoint, Size viewSize) {
    return scene.camera?.screenPointToRay(viewPoint, viewSize);
  }

  BuilderAtom? atomAt(Offset viewPoint, Size viewSize) {
    final vm.Ray? ray = _rayThrough(viewPoint, viewSize);
    if (ray == null) return null;
    final SceneRaycastHit? hit = scene.raycast(
      ray,
      where: (Node node) => atoms.any((BuilderAtom atom) => atom.node == node),
    );
    if (hit == null) return null;
    return atoms.firstWhere((BuilderAtom atom) => atom.node == hit.node);
  }

  /// Intersects the pointer ray with the screen-parallel plane through
  /// [planePoint]. [planePoint] and the result are right-handed coordinates.
  vm.Vector3? screenPlaneHit(Offset viewPoint, Size viewSize, vm.Vector3 planePoint) {
    final vm.Ray? ray = _rayThrough(viewPoint, viewSize);
    final Camera? activeCamera = scene.camera;
    if (ray == null || activeCamera == null) return null;
    final vm.Vector3 planeNormal = activeCamera.forward.normalized();
    final double rayAlongNormal = planeNormal.dot(ray.direction);
    if (rayAlongNormal.abs() < 1e-8) return null;
    final double rayDistance = planeNormal.dot(toSceneSpace(planePoint) - ray.origin) / rayAlongNormal;
    return toSceneSpace(ray.origin + ray.direction * rayDistance);
  }

  /// The point the camera orbits, in right-handed coordinates.
  vm.Vector3 get orbitTarget => toSceneSpace(orbit.target);

  double minimumDistance(ElementInfo firstElement, ElementInfo secondElement) =>
      (firstElement.covalentRadius + secondElement.covalentRadius) * safetyFactor;

  bool _isValidPosition(vm.Vector3 candidate, ElementInfo element, BuilderAtom? ignoredAtom) {
    for (final BuilderAtom other in atoms) {
      if (identical(other, ignoredAtom)) continue;
      if (candidate.distanceTo(other.position) < minimumDistance(element, other.element)) {
        return false;
      }
    }
    return true;
  }

  /// 300 near-uniform directions on the unit sphere (Fibonacci sphere).
  static final List<vm.Vector3> _searchDirections = <vm.Vector3>[
    for (int directionIndex = 0; directionIndex < 300; directionIndex++) _fibonacciDirection(directionIndex),
  ];

  static vm.Vector3 _fibonacciDirection(int directionIndex) {
    final double y = 1 - (directionIndex / 299) * 2;
    final double ringRadius = math.sqrt(math.max(0, 1 - y * y));
    final double theta = directionIndex * math.pi * (3 - math.sqrt(5));
    return vm.Vector3(math.cos(theta) * ringRadius, y, math.sin(theta) * ringRadius);
  }

  /// create.js findValidPosition: shells of 300 Fibonacci directions from
  /// 0.05 to 20 Å in 0.10 steps; first valid candidate wins.
  vm.Vector3 findValidPosition(vm.Vector3 desiredPosition, ElementInfo element, {BuilderAtom? ignoredAtom}) {
    if (_isValidPosition(desiredPosition, element, ignoredAtom)) {
      return desiredPosition.clone();
    }
    for (double shellRadius = 0.05; shellRadius <= 20; shellRadius += 0.10) {
      for (final vm.Vector3 direction in _searchDirections) {
        final vm.Vector3 candidate = desiredPosition + direction * shellRadius;
        if (_isValidPosition(candidate, element, ignoredAtom)) return candidate;
      }
    }
    return desiredPosition.clone();
  }

  BuilderAtom createAtom(ElementInfo element, vm.Vector3 position) {
    final double sphereRadius = displayRadius(element);
    final PhysicallyBasedMaterial material = PhysicallyBasedMaterial()
      ..baseColorFactor = linearColor(
        colorFromHex(_colorByAtomicNumber[element.atomicNumber] ?? _defaultAtomColor),
      )
      ..roughnessFactor = 0.28
      ..metallicFactor = 0.05;
    final Geometry sphere = _sphereByRadius.putIfAbsent(
      sphereRadius,
      () => SphereGeometry(radius: sphereRadius, segments: 32, rings: 24),
    );
    final Node atomNode = Node(mesh: Mesh(sphere, material))..position = toSceneSpace(position);
    scene.add(atomNode);
    final BuilderAtom atom = BuilderAtom(element, position, atomNode, material);
    atoms.add(atom);
    return atom;
  }

  void moveAtom(BuilderAtom atom, vm.Vector3 newPosition) {
    atom.position = newPosition;
    atom.node.position = toSceneSpace(newPosition);
  }

  void removeAtom(BuilderAtom atom) {
    scene.remove(atom.node);
    atoms.remove(atom);
  }

  void removeAllAtoms() {
    for (final BuilderAtom atom in <BuilderAtom>[...atoms]) {
      removeAtom(atom);
    }
  }

  /// create.js selection glow: emissive #00f0ff at intensity 0.65.
  void setHighlighted(BuilderAtom atom, bool isHighlighted) {
    atom.material.emissiveFactor = isHighlighted ? linearColor(AppColors.accent) * 0.65 : vm.Vector4.zero();
  }

  /// The JSON that create.js stores as "temporaryStructure": 1-based
  /// indices, bonds where distance ≤ 1.25 × (r_cov,1 + r_cov,2).
  Structure toStructure() {
    final List<Atom> structureAtoms = <Atom>[
      for (int atomIndex = 0; atomIndex < atoms.length; atomIndex++)
        Atom(
          atomIndex + 1,
          atoms[atomIndex].element.symbol,
          atoms[atomIndex].position.x,
          atoms[atomIndex].position.y,
          atoms[atomIndex].position.z,
        ),
    ];
    final List<Bond> bonds = <Bond>[];
    for (int firstIndex = 0; firstIndex < atoms.length; firstIndex++) {
      for (int secondIndex = firstIndex + 1; secondIndex < atoms.length; secondIndex++) {
        final BuilderAtom firstAtom = atoms[firstIndex];
        final BuilderAtom secondAtom = atoms[secondIndex];
        final double bondCutoff =
            (firstAtom.element.covalentRadius + secondAtom.element.covalentRadius) * 1.25;
        if (firstAtom.position.distanceTo(secondAtom.position) <= bondCutoff) {
          bonds.add(Bond(firstIndex + 1, secondIndex + 1));
        }
      }
    }
    return Structure(
      name: 'Created Structure',
      format: 'ASE',
      atomCount: structureAtoms.length,
      atoms: structureAtoms,
      bonds: bonds,
    );
  }
}
