package com.example.vr_molecular_view.camera

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Log
import android.util.Size
import android.view.Surface
import io.flutter.view.TextureRegistry

/**
 * A live camera feed rendered into a Flutter texture, for the viewer's camera
 * background.
 *
 * Quest 3 passthrough cameras only stream YUV at 1280x960 / 1280x1280 and do
 * not support JPEG or phone video profiles, so the Flutter `camera` plugin
 * (which always adds a JPEG still-capture output) fails with "Failed to
 * configure camera session". This opens a capture session with a single
 * output — the Flutter texture — at a size the camera itself reports.
 */
class PassthroughCameraPreview(
    context: Context,
    private val textureRegistry: TextureRegistry,
) {
  private val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
  private val mainHandler = Handler(Looper.getMainLooper())
  private var cameraThread: HandlerThread? = null
  private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
  private var previewSurface: Surface? = null
  private var cameraDevice: CameraDevice? = null
  private var captureSession: CameraCaptureSession? = null

  /**
   * Opens [cameraId] (or the best fallback) and reports
   * `{textureId, width, height}` through [onStarted] on the main thread.
   * Requires camera permission to be granted already.
   */
  @SuppressLint("MissingPermission")
  fun start(
      preferredCameraIds: List<String>,
      onStarted: (Map<String, Any>) -> Unit,
      onError: (String) -> Unit,
  ) {
    stop()
    val reportError: (String) -> Unit = { message ->
      Log.w(TAG, "Camera preview failed: $message")
      mainHandler.post {
        stop()
        onError(message)
      }
    }
    try {
      val cameraId = chooseCameraId(preferredCameraIds) ?: return reportError("No camera found on this device")
      val previewSize = choosePreviewSize(cameraId) ?: return reportError("Camera $cameraId has no preview sizes")
      Log.i(
          TAG,
          "Opening camera $cameraId at ${previewSize.width}x${previewSize.height} " +
              "(passthrough ids: $preferredCameraIds, all ids: ${cameraManager.cameraIdList.toList()})",
      )

      val thread = HandlerThread("PassthroughCameraPreview").also { it.start() }
      cameraThread = thread
      val cameraHandler = Handler(thread.looper)

      val entry = textureRegistry.createSurfaceTexture()
      textureEntry = entry
      val surfaceTexture: SurfaceTexture = entry.surfaceTexture()
      surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
      val surface = Surface(surfaceTexture)
      previewSurface = surface

      cameraManager.openCamera(
          cameraId,
          object : CameraDevice.StateCallback() {
            override fun onOpened(device: CameraDevice) {
              cameraDevice = device
              startRepeatingPreview(device, surface, cameraHandler, previewSize, entry.id(), onStarted, reportError)
            }

            override fun onDisconnected(device: CameraDevice) {
              device.close()
              reportError("Camera disconnected")
            }

            override fun onError(device: CameraDevice, errorCode: Int) {
              device.close()
              reportError("Camera could not be opened (error $errorCode)")
            }
          },
          cameraHandler,
      )
    } catch (error: Exception) {
      reportError(error.message ?: error.javaClass.simpleName)
    }
  }

  @Suppress("DEPRECATION") // The List<Surface> overload is the simplest that works on API 24+.
  private fun startRepeatingPreview(
      device: CameraDevice,
      surface: Surface,
      cameraHandler: Handler,
      previewSize: Size,
      textureId: Long,
      onStarted: (Map<String, Any>) -> Unit,
      reportError: (String) -> Unit,
  ) {
    try {
      device.createCaptureSession(
          listOf(surface),
          object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(session: CameraCaptureSession) {
              captureSession = session
              try {
                val previewRequest =
                    device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply { addTarget(surface) }
                session.setRepeatingRequest(previewRequest.build(), null, cameraHandler)
                Log.i(TAG, "Camera preview running")
                mainHandler.post {
                  onStarted(
                      mapOf(
                          "textureId" to textureId,
                          "width" to previewSize.width,
                          "height" to previewSize.height,
                      )
                  )
                }
              } catch (error: Exception) {
                reportError(error.message ?: "Could not start the camera preview")
              }
            }

            override fun onConfigureFailed(session: CameraCaptureSession) {
              reportError("Camera rejected a ${previewSize.width}x${previewSize.height} preview")
            }
          },
          cameraHandler,
      )
    } catch (error: Exception) {
      reportError(error.message ?: "Could not configure the camera")
    }
  }

  fun stop() {
    try {
      captureSession?.close()
    } catch (_: Exception) {}
    captureSession = null
    try {
      cameraDevice?.close()
    } catch (_: Exception) {}
    cameraDevice = null
    previewSurface?.release()
    previewSurface = null
    textureEntry?.release()
    textureEntry = null
    cameraThread?.quitSafely()
    cameraThread = null
  }

  /** The passthrough camera if found, else a back/external camera, else any. */
  private fun chooseCameraId(preferredCameraIds: List<String>): String? {
    val allCameraIds = cameraManager.cameraIdList.toList()
    preferredCameraIds.firstOrNull { it in allCameraIds }?.let { return it }
    val lensPreference =
        listOf(CameraCharacteristics.LENS_FACING_BACK, CameraCharacteristics.LENS_FACING_EXTERNAL)
    for (preferredLens in lensPreference) {
      allCameraIds
          .firstOrNull { cameraId ->
            cameraManager.getCameraCharacteristics(cameraId).get(CameraCharacteristics.LENS_FACING) ==
                preferredLens
          }
          ?.let { return it }
    }
    return allCameraIds.firstOrNull()
  }

  /** 1280x960 when offered (Quest 3 passthrough), else the closest supported size. */
  private fun choosePreviewSize(cameraId: String): Size? {
    val streamMap =
        cameraManager
            .getCameraCharacteristics(cameraId)
            .get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return null
    val supportedSizes = streamMap.getOutputSizes(SurfaceTexture::class.java)?.toList().orEmpty()
    if (supportedSizes.isEmpty()) return null
    supportedSizes.firstOrNull { it.width == 1280 && it.height == 960 }?.let { return it }
    return supportedSizes.minByOrNull { size ->
      kotlin.math.abs(size.width * size.height - PREFERRED_PIXEL_COUNT)
    }
  }

  private companion object {
    const val TAG = "PassthroughCamera"
    const val PREFERRED_PIXEL_COUNT = 1280 * 960
  }
}
