package com.example.vr_molecular_view

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PASSTHROUGH_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "passthroughCameraIds" -> result.success(findPassthroughCameraIds())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Camera2 IDs of the Quest 3 / 3S passthrough RGB cameras, left camera
     * first. Meta marks them with vendor tags: camera_source == 0 means
     * passthrough RGB, position 0 = left eye, 1 = right eye. Returns an empty
     * list on devices without those tags (any non-Quest device).
     */
    private fun findPassthroughCameraIds(): List<String> {
        val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val passthroughCameras = mutableListOf<Pair<String, Int>>()
        for (cameraId in cameraManager.cameraIdList) {
            val characteristics = cameraManager.getCameraCharacteristics(cameraId)
            val cameraSource = readVendorTag(characteristics, CAMERA_SOURCE_TAG) ?: continue
            if (cameraSource != PASSTHROUGH_RGB_SOURCE) continue
            val eyePosition = readVendorTag(characteristics, POSITION_TAG) ?: Int.MAX_VALUE
            passthroughCameras.add(cameraId to eyePosition)
        }
        return passthroughCameras.sortedBy { (_, eyePosition) -> eyePosition }
            .map { (cameraId, _) -> cameraId }
    }

    @Suppress("UNCHECKED_CAST")
    private fun readVendorTag(characteristics: CameraCharacteristics, tagName: String): Int? {
        val tagKey = characteristics.keys.firstOrNull { key -> key.name == tagName }
            ?: return null
        val tagValue: Any? = characteristics.get(tagKey as CameraCharacteristics.Key<Any>)
        return when (tagValue) {
            is Number -> tagValue.toInt()
            is ByteArray -> tagValue.firstOrNull()?.toInt()
            is IntArray -> tagValue.firstOrNull()
            else -> null
        }
    }

    private companion object {
        const val PASSTHROUGH_CHANNEL = "molecular_viewer/passthrough_camera"
        const val CAMERA_SOURCE_TAG = "com.meta.extra_metadata.camera_source"
        const val POSITION_TAG = "com.meta.extra_metadata.position"
        const val PASSTHROUGH_RGB_SOURCE = 0
    }
}
