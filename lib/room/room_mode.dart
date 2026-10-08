import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/structure.dart';
import 'room_model.dart';

/// Room Mode: the structure leaves the 2D panel and floats in the real room
/// (passthrough), rendered by the immersive `RoomActivity` (Meta Spatial
/// SDK). Horizon OS runs one activity at a time, so entering closes this
/// panel; the Back button in the room reopens it on the same structure.
class RoomMode {
  static const MethodChannel _roomChannel = MethodChannel('molecular_viewer/room_mode');

  /// Room Mode needs Horizon OS (an Android build running on a Quest).
  static bool get isAvailable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Hands [model] to the immersive activity and switches to it.
  static Future<void> enter(RoomModel model) async {
    if (!isAvailable) {
      throw PlatformException(code: 'Unavailable', message: 'Room Mode runs on Meta Quest');
    }
    await _roomChannel.invokeMethod<void>('enterRoomMode', jsonEncode(model.toJson()));
  }

  /// Why Room Mode closed on its own, if it did (shown by the viewer once).
  static String? pendingRoomError;

  /// Reads the error Room Mode reported when it sent the user back, if any.
  static Future<String?> takeRoomError() async {
    if (!isAvailable) return null;
    try {
      return await _roomChannel.invokeMethod<String>('takeRoomError');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// The structure that was open in Room Mode when the user pressed Back,
  /// or null when the app was launched normally.
  static Future<Structure?> takeReturnedStructure() async {
    if (!isAvailable) return null;
    try {
      final String? structureJson = await _roomChannel.invokeMethod<String>('takeReturnedStructure');
      if (structureJson == null) return null;
      return Structure.fromJson(jsonDecode(structureJson) as JsonMap);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
