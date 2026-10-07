import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opens the camera shown behind the 3D structure in the viewer.
///
/// On Meta Quest 3 / 3S this is the left passthrough camera, found through
/// Meta's Camera2 vendor tags (see MainActivity.kt), so the molecule appears
/// over a live view of the room. Elsewhere it falls back to a rear/external
/// camera, or whatever camera exists (e.g. a laptop webcam on the web).
class BackgroundCamera {
  static const MethodChannel _passthroughChannel = MethodChannel('molecular_viewer/passthrough_camera');

  /// Starts the best available camera. Throws [CameraException] when no
  /// camera exists or permission is denied.
  static Future<CameraController> open() async {
    final List<CameraDescription> cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw CameraException('NoCamera', 'No camera found on this device');
    }
    final CameraDescription camera = await _chooseCamera(cameras);
    final CameraController controller = CameraController(camera, ResolutionPreset.high, enableAudio: false);
    await controller.initialize();
    return controller;
  }

  /// Whether the preview should be mirrored like a selfie camera (the web
  /// app mirrors its user-facing webcam; the Quest passthrough is not).
  static bool isMirrored(CameraController controller) =>
      controller.description.lensDirection == CameraLensDirection.front;

  static Future<CameraDescription> _chooseCamera(List<CameraDescription> cameras) async {
    final List<String> passthroughCameraIds = await _passthroughCameraIds();
    for (final String passthroughCameraId in passthroughCameraIds) {
      for (final CameraDescription camera in cameras) {
        if (camera.name == passthroughCameraId) return camera;
      }
    }
    for (final CameraLensDirection preferredDirection in <CameraLensDirection>[
      CameraLensDirection.back,
      CameraLensDirection.external,
    ]) {
      for (final CameraDescription camera in cameras) {
        if (camera.lensDirection == preferredDirection) return camera;
      }
    }
    return cameras.first;
  }

  /// Camera2 IDs of the Quest passthrough cameras (left first); empty on
  /// other devices and on the web.
  static Future<List<String>> _passthroughCameraIds() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return <String>[];
    }
    try {
      final List<Object?>? cameraIds = await _passthroughChannel.invokeListMethod<Object?>(
        'passthroughCameraIds',
      );
      return <String>[for (final Object? cameraId in cameraIds ?? <Object?>[]) '$cameraId'];
    } on PlatformException {
      return <String>[];
    } on MissingPluginException {
      return <String>[];
    }
  }
}
