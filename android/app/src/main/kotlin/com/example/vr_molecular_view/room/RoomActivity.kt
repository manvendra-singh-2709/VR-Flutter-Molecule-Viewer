package com.example.vr_molecular_view.room

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.widget.Button
import com.example.vr_molecular_view.MainActivity
import com.example.vr_molecular_view.R
import com.meta.spatial.core.Entity
import com.meta.spatial.core.Pose
import com.meta.spatial.core.SpatialFeature
import com.meta.spatial.core.Vector3
import com.meta.spatial.runtime.LayerConfig
import com.meta.spatial.runtime.PanelShapeLayerBlendType
import com.meta.spatial.runtime.ReferenceSpace
import com.meta.spatial.toolkit.AppSystemActivity
import com.meta.spatial.toolkit.PanelRegistration
import com.meta.spatial.toolkit.TickTransformSystem
import com.meta.spatial.toolkit.Transform
import com.meta.spatial.toolkit.createPanelEntity
import com.meta.spatial.vr.LocomotionSystem
import com.meta.spatial.vr.VRFeature
import com.meta.spatial.vr.VrInputSystemType
import java.io.File

/**
 * Room Mode: an immersive (OpenXR) activity built with the Meta Spatial SDK.
 * Passthrough shows the real room; the only things rendered are the
 * molecule and a small Back panel. See [RoomControlsSystem] for the controls.
 */
class RoomActivity : AppSystemActivity() {
  private var modelFile: File? = null
  private var moleculeModel: RoomMoleculeModel? = null

  override fun registerFeatures(): List<SpatialFeature> =
      listOf(VRFeature(this, inputSystemType = VrInputSystemType.SIMPLE_CONTROLLER))

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val modelPath = intent.getStringExtra(EXTRA_MODEL_PATH)
    Log.i(TAG, "Room Mode starting with model $modelPath")
    modelFile = modelPath?.let(::File)
    moleculeModel =
        try {
          modelFile?.let(RoomMoleculeModel::fromFile)
        } catch (error: Exception) {
          Log.e(TAG, "Could not read the Room Mode model", error)
          null
        }
    if (moleculeModel == null) returnToPanel("Could not read the structure for Room Mode")
  }

  override fun onSceneReady() {
    super.onSceneReady()
    val model = moleculeModel ?: return
    try {
      Log.i(TAG, "Scene ready: ${model.atoms.size} atoms, ${model.bonds.size} bonds")
      buildRoom(model)
      Log.i(TAG, "Room Mode ready")
    } catch (error: Exception) {
      Log.e(TAG, "Room Mode setup failed", error)
      returnToPanel("Room Mode failed: ${error.message ?: error.javaClass.simpleName}")
    }
  }

  private fun buildRoom(model: RoomMoleculeModel) {
    scene.setReferenceSpace(ReferenceSpace.LOCAL_FLOOR)
    scene.enablePassthrough(true)
    scene.setLightingEnvironment(
        ambientColor = Vector3(0.8f),
        sunColor = Vector3(2.5f),
        sunDirection = -Vector3(1f, 3f, -2f),
        environmentIntensity = 0.4f,
    )
    // The thumbsticks zoom and spin the molecule instead of moving the user.
    systemManager.tryFindSystem<LocomotionSystem>()?.enableLocomotion(false)
    // Let the molecule root's Scale (the zoom) apply to its atom/bond children.
    systemManager.tryFindSystem<TickTransformSystem>()?.applyScale = true

    val molecule = RoomMolecule(model)
    val backPanel =
        Entity.createPanelEntity(R.layout.room_back_button, Transform(Pose(Vector3(0f, 1f, -0.7f))))
    systemManager.registerSystem(RoomControlsSystem(molecule, backPanel))
  }

  override fun registerPanels(): List<PanelRegistration> =
      listOf(
          PanelRegistration(R.layout.room_back_button) {
            config {
              themeResourceId = R.style.RoomPanelTheme
              includeGlass = false
              layoutWidthInDp = 200f
              layoutHeightInDp = 84f
              width = 0.2f
              height = 0.084f
              layerConfig = LayerConfig()
              layerBlendType = PanelShapeLayerBlendType.MASKED
              enableLayerFeatheredEdge = true
            }
            panel {
              rootView?.findViewById<Button>(R.id.room_back_button)?.setOnClickListener {
                returnToPanel(errorMessage = null)
              }
            }
          }
      )

  /**
   * Back to the 2D app, reopened on the same structure (Meta's hybrid-app
   * pattern: launch Home with a pending intent for the panel activity).
   */
  private fun returnToPanel(errorMessage: String?) {
    Log.i(TAG, "Returning to the 2D app" + (errorMessage?.let { " (error: $it)" } ?: ""))
    val panelIntent =
        Intent(applicationContext, MainActivity::class.java).apply {
          action = Intent.ACTION_MAIN
          addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
          modelFile?.let { file -> putExtra(EXTRA_RETURNED_MODEL_PATH, file.absolutePath) }
          errorMessage?.let { message -> putExtra(EXTRA_ROOM_ERROR, message) }
        }
    val pendingPanelIntent =
        PendingIntent.getActivity(
            applicationContext,
            0,
            panelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    val homeIntent =
        Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_HOME)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra("extra_launch_in_home_pending_intent", pendingPanelIntent)
    startActivity(homeIntent)
    finish()
  }

  companion object {
    private const val TAG = "RoomActivity"
    const val EXTRA_MODEL_PATH = "room_model_path"
    const val EXTRA_RETURNED_MODEL_PATH = "room_returned_model_path"
    const val EXTRA_ROOM_ERROR = "room_error"

    /** Where the Flutter side's Room Mode model is written before launching. */
    fun modelFile(context: Context): File = File(context.filesDir, "room/room_model.json")
  }
}
