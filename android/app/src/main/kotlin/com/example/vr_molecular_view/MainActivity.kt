package com.example.vr_molecular_view

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.example.vr_molecular_view.camera.PassthroughCameraPreview
import com.example.vr_molecular_view.room.RoomActivity
import java.io.File
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    /**
     * Render Flutter into a surface with an alpha channel. Every screen paints
     * an opaque background, so nothing changes visually except where the
     * viewer deliberately clears pixels (its see-through background), which
     * then show whatever Horizon OS draws behind the panel.
     */
    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    private var cameraPreview: PassthroughCameraPreview? = null

    /** A preview start waiting for the user to answer the camera permission prompt. */
    private var resultWaitingForCameraPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cameraPreview = PassthroughCameraPreview(this, flutterEngine.renderer)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PASSTHROUGH_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "passthroughCameraIds" -> result.success(findPassthroughCameraIds())
                    "startPreview" -> startCameraPreviewWithPermission(result)
                    "stopPreview" -> {
                        cameraPreview?.stop()
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ROOM_MODE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enterRoomMode" -> {
                        val roomModelJson = call.arguments as? String
                        if (roomModelJson == null) {
                            result.error("BadArguments", "Room Mode needs the model JSON", null)
                        } else {
                            result.success(null)
                            enterRoomMode(roomModelJson)
                        }
                    }

                    "takeReturnedStructure" -> result.success(takeReturnedStructureJson())
                    "takeRoomError" -> {
                        val roomError = intent?.getStringExtra(RoomActivity.EXTRA_ROOM_ERROR)
                        intent?.removeExtra(RoomActivity.EXTRA_ROOM_ERROR)
                        result.success(roomError)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        cameraPreview?.stop()
        super.onDestroy()
    }

    // ---- Camera background ------------------------------------------------

    private fun hasCameraPermission(): Boolean =
        CAMERA_PERMISSIONS.any { permission ->
            checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        }

    private fun startCameraPreviewWithPermission(result: MethodChannel.Result) {
        if (hasCameraPermission()) {
            startCameraPreview(result)
            return
        }
        if (resultWaitingForCameraPermission != null) {
            result.error("PermissionPending", "Camera permission request already in progress", null)
            return
        }
        resultWaitingForCameraPermission = result
        requestPermissions(CAMERA_PERMISSIONS, CAMERA_PERMISSION_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != CAMERA_PERMISSION_REQUEST_CODE) return
        val waitingResult = resultWaitingForCameraPermission ?: return
        resultWaitingForCameraPermission = null
        if (hasCameraPermission()) {
            startCameraPreview(waitingResult)
        } else {
            waitingResult.error("PermissionDenied", "Camera permission was denied", null)
        }
    }

    private fun startCameraPreview(result: MethodChannel.Result) {
        val preview = cameraPreview
        if (preview == null) {
            result.error("NotReady", "Camera is not ready yet", null)
            return
        }
        preview.start(
            preferredCameraIds = findPassthroughCameraIds(),
            onStarted = { previewInfo -> result.success(previewInfo) },
            onError = { message -> result.error("CameraError", message, null) },
        )
    }

    // ---- Room Mode --------------------------------------------------------

    /**
     * Writes the molecule for [RoomActivity] and switches to it. Horizon OS
     * runs a hybrid app in one mode at a time, so this panel closes; the
     * room's Back button relaunches it (see [takeReturnedStructureJson]).
     */
    private fun enterRoomMode(roomModelJson: String) {
        android.util.Log.i("MainActivity", "Switching to Room Mode (${roomModelJson.length} chars of model)")
        cameraPreview?.stop()
        val modelFile = RoomActivity.modelFile(this)
        modelFile.parentFile?.mkdirs()
        modelFile.writeText(roomModelJson)
        val roomIntent =
            Intent(this, RoomActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra(RoomActivity.EXTRA_MODEL_PATH, modelFile.absolutePath)
            }
        startActivity(roomIntent)
        finishAndRemoveTask()
    }

    /**
     * When launched by Room Mode's Back button: the structure JSON that was
     * in the room, so Flutter can reopen the viewer on it. Null otherwise.
     * Consumed once so a later relaunch starts normally.
     */
    private fun takeReturnedStructureJson(): String? {
        val returnedModelPath =
            intent?.getStringExtra(RoomActivity.EXTRA_RETURNED_MODEL_PATH) ?: return null
        intent?.removeExtra(RoomActivity.EXTRA_RETURNED_MODEL_PATH)
        return try {
            JSONObject(File(returnedModelPath).readText()).getJSONObject("structure").toString()
        } catch (error: Exception) {
            null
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
        const val ROOM_MODE_CHANNEL = "molecular_viewer/room_mode"
        const val CAMERA_SOURCE_TAG = "com.meta.extra_metadata.camera_source"
        const val POSITION_TAG = "com.meta.extra_metadata.position"
        const val PASSTHROUGH_RGB_SOURCE = 0
        const val CAMERA_PERMISSION_REQUEST_CODE = 4107
        val CAMERA_PERMISSIONS =
            arrayOf("android.permission.CAMERA", "horizonos.permission.HEADSET_CAMERA")
    }
}
