import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A running camera feed, shown with Flutter's `Texture` widget.
class BackgroundCameraFeed {
  const BackgroundCameraFeed({required this.textureId, required this.size});

  final int textureId;

  /// Frame size in pixels (landscape, e.g. 1280x960 on Quest 3).
  final Size size;
}

/// The camera shown behind the 3D structure in the viewer.
///
/// On Meta Quest 3 / 3S this is the left passthrough camera, so the molecule
/// appears over a live view of the room. It is streamed by native code
/// (PassthroughCameraPreview.kt) because the passthrough cameras only support
/// a plain YUV preview, which the Flutter `camera` plugin cannot configure.
class BackgroundCamera {
  static const MethodChannel _passthroughChannel = MethodChannel('molecular_viewer/passthrough_camera');

  static bool get isAvailable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Asks for camera permission if needed and starts the feed. Throws a
  /// [PlatformException] with a readable message when it cannot.
  static Future<BackgroundCameraFeed> open() async {
    if (!isAvailable) {
      throw PlatformException(code: 'Unavailable', message: 'No camera access on this platform');
    }
    final Map<Object?, Object?>? previewInfo = await _passthroughChannel.invokeMapMethod<Object?, Object?>(
      'startPreview',
    );
    if (previewInfo == null) {
      throw PlatformException(code: 'CameraError', message: 'Camera did not start');
    }
    return BackgroundCameraFeed(
      textureId: (previewInfo['textureId']! as num).toInt(),
      size: Size((previewInfo['width']! as num).toDouble(), (previewInfo['height']! as num).toDouble()),
    );
  }

  static Future<void> close() async {
    if (!isAvailable) return;
    try {
      await _passthroughChannel.invokeMethod<void>('stopPreview');
    } on PlatformException {
      // Already stopped.
    }
  }
}
