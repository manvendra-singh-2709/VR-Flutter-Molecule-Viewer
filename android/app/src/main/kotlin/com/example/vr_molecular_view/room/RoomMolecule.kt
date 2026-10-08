package com.example.vr_molecular_view.room

import android.graphics.Color
import android.net.Uri
import com.meta.spatial.core.Color4
import com.meta.spatial.core.Entity
import com.meta.spatial.core.Pose
import com.meta.spatial.core.Quaternion
import com.meta.spatial.core.Vector3
import com.meta.spatial.toolkit.Box
import com.meta.spatial.toolkit.Material
import com.meta.spatial.toolkit.Mesh
import com.meta.spatial.toolkit.MeshCollision
import com.meta.spatial.toolkit.Scale
import com.meta.spatial.toolkit.Sphere
import com.meta.spatial.toolkit.Transform
import com.meta.spatial.toolkit.TransformParent
import java.io.File
import kotlin.math.max
import org.json.JSONArray
import org.json.JSONObject

/** One atom sphere as drawn by the Flutter viewer (Å, right-handed). */
data class RoomAtomSpec(val position: Vector3, val radius: Float, val color: Color4)

/** One bond rod between two atom centres (Å). */
data class RoomBondSpec(val start: Vector3, val end: Vector3)

/**
 * The ball-and-stick model written by the Flutter app (lib/room/room_model.dart)
 * before switching to Room Mode.
 */
class RoomMoleculeModel(
    val atoms: List<RoomAtomSpec>,
    val bonds: List<RoomBondSpec>,
    val bondRadius: Float,
    val bondColor: Color4,
) {
  companion object {
    fun fromFile(modelFile: File): RoomMoleculeModel {
      val modelJson = JSONObject(modelFile.readText())
      val atomJsonArray = modelJson.getJSONArray("atoms")
      val atoms =
          (0 until atomJsonArray.length()).map { atomIndex ->
            val atomJson = atomJsonArray.getJSONObject(atomIndex)
            RoomAtomSpec(
                position =
                    Vector3(
                        atomJson.getDouble("x").toFloat(),
                        atomJson.getDouble("y").toFloat(),
                        atomJson.getDouble("z").toFloat(),
                    ),
                radius = atomJson.getDouble("radius").toFloat(),
                color = colorFromHex(atomJson.getString("color")),
            )
          }
      val bondJsonArray = modelJson.getJSONArray("bonds")
      val bonds =
          (0 until bondJsonArray.length()).map { bondIndex ->
            val bondJson = bondJsonArray.getJSONObject(bondIndex)
            RoomBondSpec(
                start = vectorFromJson(bondJson.getJSONArray("start")),
                end = vectorFromJson(bondJson.getJSONArray("end")),
            )
          }
      return RoomMoleculeModel(
          atoms = atoms,
          bonds = bonds,
          bondRadius = modelJson.getDouble("bondRadius").toFloat(),
          bondColor = colorFromHex(modelJson.getString("bondColor")),
      )
    }

    private fun vectorFromJson(coordinates: JSONArray): Vector3 =
        Vector3(
            coordinates.getDouble(0).toFloat(),
            coordinates.getDouble(1).toFloat(),
            coordinates.getDouble(2).toFloat(),
        )

    /** CSS hex (`#RGB` / `#RRGGBB`) to an opaque [Color4]. */
    private fun colorFromHex(hexColor: String): Color4 {
      var digits = hexColor.removePrefix("#")
      if (digits.length == 3) digits = digits.map { digit -> "$digit$digit" }.joinToString("")
      val argb = Color.parseColor("#$digits")
      return Color4(Color.red(argb) / 255f, Color.green(argb) / 255f, Color.blue(argb) / 255f, 1f)
    }
  }
}

/**
 * The molecule in the room: a root entity (position, orientation and zoom
 * as a [Scale] in metres per Å) with one child entity per atom and bond, laid
 * out in Å around the molecule's centre.
 */
class RoomMolecule(model: RoomMoleculeModel) {
  val root: Entity = Entity.create(listOf(Transform(Pose()), Scale(Vector3(1f))))

  /** Zoom that makes the largest dimension about [FITTED_SIZE_METERS]. */
  val defaultMetersPerAngstrom: Float

  var metersPerAngstrom: Float = 1f
    set(value) {
      field = value.coerceIn(defaultMetersPerAngstrom * MIN_ZOOM, defaultMetersPerAngstrom * MAX_ZOOM)
      root.setComponent(Scale(Vector3(field)))
    }

  var pose: Pose
    get() = root.getComponent<Transform>().transform
    set(value) {
      root.setComponent(Transform(value))
    }

  init {
    val centre = boundsCentre(model)
    val largestDimension = largestDimension(model)
    defaultMetersPerAngstrom = FITTED_SIZE_METERS / max(largestDimension, 1f)
    metersPerAngstrom = defaultMetersPerAngstrom

    for (atom in model.atoms) {
      Entity.create(
          listOf(
              Mesh(Uri.parse("mesh://sphere"), hittable = MeshCollision.NoCollision),
              Sphere(atom.radius),
              materialFor(atom.color, roughness = 0.3f),
              Transform(Pose(atom.position - centre)),
              TransformParent(root),
          )
      )
    }

    val bondMaterial = materialFor(model.bondColor, roughness = 0.5f)
    for (bond in model.bonds) {
      val direction = bond.end - bond.start
      val bondLength = direction.length()
      if (bondLength < 1e-5f) continue
      val halfLength = bondLength / 2f
      // A thin box along +Y, rotated onto the bond direction.
      Entity.create(
          listOf(
              Mesh(Uri.parse("mesh://box"), hittable = MeshCollision.NoCollision),
              Box(
                  Vector3(-model.bondRadius, -halfLength, -model.bondRadius),
                  Vector3(model.bondRadius, halfLength, model.bondRadius),
              ),
              bondMaterial,
              Transform(
                  Pose(
                      (bond.start + bond.end) * 0.5f - centre,
                      Quaternion.fromTwoVectors(Vector3(0f, 1f, 0f), direction.normalize()),
                  )
              ),
              TransformParent(root),
          )
      )
    }
  }

  private fun materialFor(color: Color4, roughness: Float): Material =
      Material().apply {
        baseColor = color
        this.roughness = roughness
        metallic = 0f
      }

  private fun boundsCentre(model: RoomMoleculeModel): Vector3 {
    if (model.atoms.isEmpty()) return Vector3(0f)
    val (minimum, maximum) = bounds(model)
    return (minimum + maximum) * 0.5f
  }

  private fun largestDimension(model: RoomMoleculeModel): Float {
    if (model.atoms.isEmpty()) return 1f
    val (minimum, maximum) = bounds(model)
    val size = maximum - minimum
    return maxOf(size.x, size.y, size.z)
  }

  private fun bounds(model: RoomMoleculeModel): Pair<Vector3, Vector3> {
    val minimum = Vector3(Float.MAX_VALUE)
    val maximum = Vector3(-Float.MAX_VALUE)
    for (atom in model.atoms) {
      minimum.x = minOf(minimum.x, atom.position.x - atom.radius)
      minimum.y = minOf(minimum.y, atom.position.y - atom.radius)
      minimum.z = minOf(minimum.z, atom.position.z - atom.radius)
      maximum.x = maxOf(maximum.x, atom.position.x + atom.radius)
      maximum.y = maxOf(maximum.y, atom.position.y + atom.radius)
      maximum.z = maxOf(maximum.z, atom.position.z + atom.radius)
    }
    return minimum to maximum
  }

  companion object {
    /** Initial size of the molecule's largest dimension in the room. */
    const val FITTED_SIZE_METERS = 0.45f
    const val MIN_ZOOM = 0.1f
    const val MAX_ZOOM = 12f
  }
}
