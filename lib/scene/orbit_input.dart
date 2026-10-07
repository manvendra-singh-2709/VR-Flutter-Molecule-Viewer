import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Structure files and three.js are right-handed; flutter_scene is
/// left-handed (its glTF importer applies the same `scale(1, 1, -1)`).
/// Positions cross into the scene through this flip — without it every
/// molecule would render as its mirror image. It is its own inverse.
vm.Vector3 toSceneSpace(vm.Vector3 rightHandedPoint) {
  return vm.Vector3(rightHandedPoint.x, rightHandedPoint.y, -rightHandedPoint.z);
}

/// An [OrbitCameraController] placed so the camera sits at [cameraPosition]
/// looking at [lookAtTarget] — the flutter_scene equivalent of setting a
/// three.js camera position plus `OrbitControls.target`. Both points are in
/// right-handed (three.js) coordinates.
OrbitCameraController createOrbitController(
  vm.Vector3 cameraPosition,
  vm.Vector3 lookAtTarget, {
  double rotateSpeedScale = 1,
  double panSpeed = 1,
}) {
  final vm.Vector3 sceneTarget = toSceneSpace(lookAtTarget);
  final vm.Vector3 offsetFromTarget = toSceneSpace(cameraPosition) - sceneTarget;
  final double horizontalDistance = math.sqrt(
    offsetFromTarget.x * offsetFromTarget.x + offsetFromTarget.z * offsetFromTarget.z,
  );
  return OrbitCameraController(
    target: sceneTarget,
    distance: math.max(offsetFromTarget.length, 1e-3),
    azimuth: math.atan2(-offsetFromTarget.x, -offsetFromTarget.z),
    polar: math.atan2(offsetFromTarget.y, horizontalDistance),
    // three.js OrbitControls default: one full drag of the view height = π.
    rotateSpeed: math.pi * rotateSpeedScale,
    panSpeed: panSpeed,
    minDistance: 0.05,
  );
}

typedef ScenePointerCallback<EventType extends PointerEvent> = void Function(EventType event, Size viewSize);

/// Pointer handling with three.js OrbitControls' mapping:
/// left/primary drag rotates, right drag pans, middle drag and the wheel
/// dolly, two touches pinch-zoom and pan.
///
/// On Quest 3 the controller ray arrives as a primary pointer: holding the
/// trigger and moving rotates, the thumbstick sends scroll events (zoom).
class OrbitInput extends StatefulWidget {
  const OrbitInput({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.canOrbit,
    this.cursor = MouseCursor.defer,
    this.onPointerDown,
    this.onPointerMove,
    this.onPointerUp,
    this.onHover,
    this.onExit,
  });

  final OrbitCameraController controller;
  final Widget child;
  final bool enabled;

  /// Checked on every move, so a pointer-down handler can take over a drag
  /// (e.g. grabbing an atom) before the next frame rebuilds this widget.
  final ValueGetter<bool>? canOrbit;
  final MouseCursor cursor;
  final ScenePointerCallback<PointerDownEvent>? onPointerDown;
  final ScenePointerCallback<PointerMoveEvent>? onPointerMove;
  final ScenePointerCallback<PointerUpEvent>? onPointerUp;
  final ScenePointerCallback<PointerHoverEvent>? onHover;
  final VoidCallback? onExit;

  @override
  State<OrbitInput> createState() => _OrbitInputState();
}

class _OrbitInputState extends State<OrbitInput> {
  /// Positions of the touch pointers currently down, for two-finger pinch.
  final Map<int, Offset> _touchPositions = <int, Offset>{};
  double? _previousPinchDistance;
  Size _viewSize = Size.zero;

  OrbitCameraController get _orbit => widget.controller;

  void _handlePointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch) {
      _touchPositions[event.pointer] = event.localPosition;
    }
    _previousPinchDistance = null;
    widget.onPointerDown?.call(event, _viewSize);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    widget.onPointerMove?.call(event, _viewSize);
    final bool orbitAllowed = widget.enabled && (widget.canOrbit?.call() ?? true);
    if (!orbitAllowed) {
      if (_touchPositions.containsKey(event.pointer)) {
        _touchPositions[event.pointer] = event.localPosition;
      }
      return;
    }
    if (_touchPositions.length >= 2 && _touchPositions.containsKey(event.pointer)) {
      _touchPositions[event.pointer] = event.localPosition;
      final List<Offset> firstTwoTouches = _touchPositions.values.take(2).toList();
      final double pinchDistance = (firstTwoTouches[0] - firstTwoTouches[1]).distance;
      if (_previousPinchDistance != null && pinchDistance > 0) {
        _orbit.dollyBy((pinchDistance / _previousPinchDistance! - 1) * 4);
      }
      _previousPinchDistance = pinchDistance;
      _orbit.handleSecondaryDragUpdate(event.delta / 2);
      return;
    }
    final int pressedButtons = event.buttons;
    if (pressedButtons & kSecondaryMouseButton != 0) {
      _orbit.handleSecondaryDragUpdate(event.delta);
    } else if (pressedButtons & kMiddleMouseButton != 0) {
      _orbit.dollyBy(-event.delta.dy * 0.05);
    } else {
      _orbit.handleDragUpdate(event.delta);
    }
  }

  void _handlePointerEnd(PointerEvent event) {
    _touchPositions.remove(event.pointer);
    _previousPinchDistance = null;
    if (event is PointerUpEvent) widget.onPointerUp?.call(event, _viewSize);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _viewSize = constraints.biggest;
        _orbit.viewportSize = _viewSize;
        return MouseRegion(
          cursor: widget.cursor,
          onHover: (PointerHoverEvent event) => widget.onHover?.call(event, _viewSize),
          onExit: (PointerExitEvent _) => widget.onExit?.call(),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handlePointerDown,
            onPointerMove: _handlePointerMove,
            onPointerUp: _handlePointerEnd,
            onPointerCancel: _handlePointerEnd,
            onPointerSignal: (PointerSignalEvent event) {
              if (widget.enabled && event is PointerScrollEvent) {
                _orbit.handleScroll(event.scrollDelta.dy);
              }
            },
            child: widget.child,
          ),
        );
      },
    );
  }
}

/// Scene lighting shared by both 3D screens: a constant ambient term plus
/// a white key light and a cool fill light, as in view.js / create.js.
void applyStudioLighting(
  Scene scene, {
  required vm.Vector3 keyLightPosition,
  required vm.Vector3 fillLightPosition,
  required vm.Vector3 fillLightColor,
}) {
  scene.toneMapping = ToneMappingMode.linear;
  scene.environment = EnvironmentMap.constantDiffuse(vm.Vector3.all(0.55));
  scene.directionalLight = DirectionalLight(
    direction: -toSceneSpace(keyLightPosition).normalized(),
    color: vm.Vector3.all(1),
    intensity: 2.2,
  );
  scene.add(
    Node()..addComponent(
      DirectionalLightComponent.aimed(
        DirectionalLight(color: fillLightColor, intensity: 1.1),
        -toSceneSpace(fillLightPosition).normalized(),
      ),
    ),
  );
}

/// CSS/three.js colours are sRGB; flutter_scene material factors are linear.
vm.Vector4 linearColor(Color srgbColor) {
  double srgbToLinear(double channel) =>
      channel <= 0.04045 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return vm.Vector4(srgbToLinear(srgbColor.r), srgbToLinear(srgbColor.g), srgbToLinear(srgbColor.b), 1);
}
