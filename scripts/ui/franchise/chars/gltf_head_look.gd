class_name GltfHeadLook
extends SkeletonModifier3D
## GltfSoldierModel's head look: turns his neck and head toward the model's `head_look` (radians from his body's facing,
## + to his left), e.g. the player's view while he sprints across it. Clamped to LIMIT; a look further round than FULL
## fades out (sprinting backward he looks where he runs). Runs after GltfAimPitch.

const LIMIT := deg_to_rad(70.0)
const FULL := deg_to_rad(115.0)
const NONE := deg_to_rad(150.0)
const RATE := 8.0
const NECK_SHARE := 0.4

var model: GltfSoldierModel
var yaw := 0.0
var _neck := -1
var _head := -1


func setup(m: GltfSoldierModel) -> void:
	model = m
	_neck = m._skel.find_bone("mixamorig_Neck")
	_head = m._skel.find_bone("mixamorig_Head")


## The head turn shown for a look `look` radians round from his facing.
static func shown(look: float) -> float:
	var w := clampf((NONE - absf(look)) / (NONE - FULL), 0.0, 1.0)
	return clampf(look, -LIMIT, LIMIT) * w


func _process_modification_with_delta(delta: float) -> void:
	yaw = lerpf(yaw, shown(model.head_look), 1.0 - exp(-RATE * delta))
	if absf(yaw) < 0.002 or _head < 0:
		return
	var sk := get_skeleton()
	if _neck >= 0:
		var n := sk.get_bone_global_pose(_neck)
		sk.set_bone_global_pose(_neck, Transform3D(Basis(Vector3.UP, yaw * NECK_SHARE) * n.basis, n.origin))
	var h := sk.get_bone_global_pose(_head)
	sk.set_bone_global_pose(_head, Transform3D(Basis(Vector3.UP, yaw * (1.0 - NECK_SHARE)) * h.basis, h.origin))
