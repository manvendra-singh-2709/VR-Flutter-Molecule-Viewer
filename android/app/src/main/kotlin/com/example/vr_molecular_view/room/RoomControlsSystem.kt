package com.example.vr_molecular_view.room

import com.meta.spatial.core.Entity
import com.meta.spatial.core.Pose
import com.meta.spatial.core.Quaternion
import com.meta.spatial.core.Query
import com.meta.spatial.core.SystemBase
import com.meta.spatial.core.Vector3
import com.meta.spatial.runtime.ButtonBits
import com.meta.spatial.toolkit.Controller
import com.meta.spatial.toolkit.Transform
import kotlin.math.acos
import kotlin.math.exp

/**
 * Controller input for Room Mode — the room-scale equivalents of the 2D
 * viewer's drag / rotate / pan / zoom:
 *
 * - Grip (either hand): grab the molecule and carry it anywhere in the room;
 *   it follows the hand's position and turn (drag + pan).
 * - Trigger held + move the hand: rotate the molecule in place, like dragging
 *   on the 2D canvas.
 * - Thumbstick up / down: zoom in / out. Left / right: spin around vertical.
 * - Both grips: pull hands apart / together to zoom.
 * - A or X: bring the molecule back in front of you at its original size.
 *
 * The Back panel lazily follows the user's gaze so it is always reachable.
 */
class RoomControlsSystem(
    private val molecule: RoomMolecule,
    private val backPanel: Entity,
) : SystemBase() {

  private var hasPlacedInitially = false
  private var previousFrameNanos = System.nanoTime()

  private var grabbingController: Entity? = null
  private var moleculeFromGrabbingHand: Pose? = null

  private var rotatingController: Entity? = null
  private var previousRotateHandPosition: Vector3? = null

  private var twoHandStartDistance = 0f
  private var twoHandStartZoom = 0f
  private var isTwoHandZooming = false

  override fun execute() {
    val nowNanos = System.nanoTime()
    val deltaSeconds = ((nowNanos - previousFrameNanos) / 1e9f).coerceIn(0f, 0.1f)
    previousFrameNanos = nowNanos

    val headPose = getScene().getViewerPose()
    if (headPose.t.length() < 0.01f) return // Head tracking not ready yet.
    if (!hasPlacedInitially) {
      resetInFront(headPose)
      hasPlacedInitially = true
    }
    keepBackPanelReachable(headPose)

    val activeControllers =
        Query.where { has(Controller.id) }
            .eval()
            .filter { controllerEntity ->
              controllerEntity.isLocal() && controllerEntity.getComponent<Controller>().isActive
            }
            .toList()

    for (controllerEntity in activeControllers) {
      val controller = controllerEntity.getComponent<Controller>()
      if (controller.isPressed(ButtonBits.ButtonA) || controller.isPressed(ButtonBits.ButtonX)) {
        resetInFront(headPose)
      }
    }

    val grippingControllers = activeControllers.filter { controllerEntity ->
      isHeld(controllerEntity, ButtonBits.ButtonSqueezeL or ButtonBits.ButtonSqueezeR)
    }
    when {
      grippingControllers.size >= 2 -> zoomWithTwoHands(grippingControllers[0], grippingControllers[1])
      grippingControllers.size == 1 -> carryWithHand(grippingControllers[0])
      else -> {
        grabbingController = null
        isTwoHandZooming = false
      }
    }
    if (grippingControllers.size < 2) isTwoHandZooming = false

    val triggeringController =
        activeControllers.firstOrNull { controllerEntity ->
          controllerEntity !in grippingControllers &&
              isHeld(controllerEntity, ButtonBits.ButtonTriggerL or ButtonBits.ButtonTriggerR)
        }
    rotateWithHandMotion(triggeringController, headPose)

    for (controllerEntity in activeControllers) {
      if (controllerEntity !in grippingControllers) applyThumbstick(controllerEntity, deltaSeconds)
    }
  }

  private fun isHeld(controllerEntity: Entity, buttonMask: Int): Boolean =
      controllerEntity.getComponent<Controller>().buttonState and buttonMask != 0

  private fun handPose(controllerEntity: Entity): Pose =
      controllerEntity.getComponent<Transform>().transform

  /** Grip: the molecule keeps its offset from the hand, so it moves and turns with it. */
  private fun carryWithHand(controllerEntity: Entity) {
    val hand = handPose(controllerEntity)
    if (grabbingController != controllerEntity || moleculeFromGrabbingHand == null) {
      grabbingController = controllerEntity
      moleculeFromGrabbingHand = hand.inverse() * molecule.pose
    }
    molecule.pose = hand * moleculeFromGrabbingHand!!
  }

  /** Both grips: zoom by the change in distance between the hands. */
  private fun zoomWithTwoHands(firstController: Entity, secondController: Entity) {
    grabbingController = null
    val handDistance = (handPose(firstController).t - handPose(secondController).t).length()
    if (!isTwoHandZooming) {
      isTwoHandZooming = true
      twoHandStartDistance = handDistance.coerceAtLeast(0.01f)
      twoHandStartZoom = molecule.metersPerAngstrom
    }
    molecule.metersPerAngstrom = twoHandStartZoom * handDistance / twoHandStartDistance
  }

  /** Trigger + hand motion: turn the molecule like dragging on the 2D canvas. */
  private fun rotateWithHandMotion(controllerEntity: Entity?, headPose: Pose) {
    if (controllerEntity == null) {
      rotatingController = null
      previousRotateHandPosition = null
      return
    }
    val handPosition = handPose(controllerEntity).t
    val previousPosition = previousRotateHandPosition
    if (rotatingController == controllerEntity && previousPosition != null) {
      val handMovement = handPosition - previousPosition
      val yawDegrees = handMovement.dot(headPose.right()) * ROTATE_DEGREES_PER_METER
      val pitchDegrees = -handMovement.dot(headPose.up()) * ROTATE_DEGREES_PER_METER
      rotateInPlace(yawDegrees, pitchDegrees, headPose)
    }
    rotatingController = controllerEntity
    previousRotateHandPosition = handPosition
  }

  private fun applyThumbstick(controllerEntity: Entity, deltaSeconds: Float) {
    val controller = controllerEntity.getComponent<Controller>()
    val buttons = controller.buttonState
    fun isPushed(mask: Int) = buttons and mask != 0
    if (isPushed(ButtonBits.ButtonThumbLU or ButtonBits.ButtonThumbRU)) {
      molecule.metersPerAngstrom *= exp(ZOOM_RATE_PER_SECOND * deltaSeconds)
    } else if (isPushed(ButtonBits.ButtonThumbLD or ButtonBits.ButtonThumbRD)) {
      molecule.metersPerAngstrom *= exp(-ZOOM_RATE_PER_SECOND * deltaSeconds)
    }
    val spinDegrees = SPIN_DEGREES_PER_SECOND * deltaSeconds
    if (isPushed(ButtonBits.ButtonThumbLR or ButtonBits.ButtonThumbRR)) {
      rotateInPlace(spinDegrees, 0f, null)
    } else if (isPushed(ButtonBits.ButtonThumbLL or ButtonBits.ButtonThumbRL)) {
      rotateInPlace(-spinDegrees, 0f, null)
    }
  }

  /** Rotates about the molecule's centre: yaw around world up, pitch around the head's right axis. */
  private fun rotateInPlace(yawDegrees: Float, pitchDegrees: Float, headPose: Pose?) {
    val current = molecule.pose
    var rotation = Quaternion.fromAxisAngle(WORLD_UP, yawDegrees)
    if (headPose != null && pitchDegrees != 0f) {
      rotation = Quaternion.fromAxisAngle(headPose.right(), pitchDegrees) * rotation
    }
    molecule.pose = Pose(current.t, (rotation * current.q).normalize())
  }

  /** In front of the user at about chest height, original size and orientation. */
  private fun resetInFront(headPose: Pose) {
    val forward = flatForward(headPose)
    molecule.metersPerAngstrom = molecule.defaultMetersPerAngstrom
    molecule.pose =
        Pose(headPose.t + forward * MOLECULE_DISTANCE_METERS + Vector3(0f, -0.15f, 0f), Quaternion())
    placeBackPanel(headPose)
  }

  /** Re-place the Back panel when it drifts out of view. */
  private fun keepBackPanelReachable(headPose: Pose) {
    val panelPosition = backPanel.getComponent<Transform>().transform.t
    val toPanel = panelPosition - headPose.t
    toPanel.y = 0f
    val panelDistance = toPanel.length()
    if (panelDistance < 0.01f) {
      placeBackPanel(headPose)
      return
    }
    val angleDegrees =
        Math.toDegrees(acos(toPanel.normalize().dot(flatForward(headPose)).coerceIn(-1f, 1f).toDouble()))
    if (angleDegrees > BACK_PANEL_FOLLOW_ANGLE_DEGREES || panelDistance > 1.5f) {
      placeBackPanel(headPose)
    }
  }

  private fun placeBackPanel(headPose: Pose) {
    val panelPosition =
        headPose.t + flatForward(headPose) * BACK_PANEL_DISTANCE_METERS + Vector3(0f, -0.4f, 0f)
    // Panels face the user when oriented along the head-to-panel direction.
    val facing = Quaternion.lookRotation(panelPosition - headPose.t, WORLD_UP)
    backPanel.setComponent(Transform(Pose(panelPosition, facing)))
  }

  private fun flatForward(headPose: Pose): Vector3 {
    val forward = headPose.forward()
    forward.y = 0f
    return if (forward.length() < 1e-4f) Vector3(0f, 0f, -1f) else forward.normalize()
  }

  private companion object {
    val WORLD_UP = Vector3(0f, 1f, 0f)
    const val MOLECULE_DISTANCE_METERS = 0.8f
    const val BACK_PANEL_DISTANCE_METERS = 0.7f
    const val BACK_PANEL_FOLLOW_ANGLE_DEGREES = 50.0
    const val ROTATE_DEGREES_PER_METER = 400f
    const val SPIN_DEGREES_PER_SECOND = 90f
    const val ZOOM_RATE_PER_SECOND = 1.2f
  }
}
