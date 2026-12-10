class_name BodyRegions
extends RefCounted
## Splits the base body into named regions, per triangle, so a part can say which it covers ("forearm_L", "wrist_L")
## and the customizer can reason about what shows. A triangle's region is that of the bone with the most skin weight on
## its corners; joints (elbow, wrist, knee, ankle) are the band within JOINT_BAND of the joint's bone, and the face is
## the front of the head below the brow.

const REGIONS := [
	"head", "face", "neck", "torso_upper", "torso_lower", "hips",
	"upper_arm_L", "elbow_L", "forearm_L", "wrist_L", "hand_L", "fingers_L",
	"upper_arm_R", "elbow_R", "forearm_R", "wrist_R", "hand_R", "fingers_R",
	"thigh_L", "knee_L", "shin_L", "ankle_L", "foot_L",
	"thigh_R", "knee_R", "shin_R", "ankle_R", "foot_R",
]
## Half-width (metres) of the joint bands round the elbow, wrist, knee and ankle bones.
const JOINT_BAND := {"elbow": 0.05, "wrist": 0.05, "knee": 0.06, "ankle": 0.06}
## Face: in front of the Head bone by this much, and below this fraction of the way from it to the head's top.
const FACE_FRONT := 0.04
const FACE_BELOW := 0.55

static var _cache := {}


## REGIONS index per triangle of `mesh` (surface 0), cached per mesh.
static func of_mesh(mesh: Mesh, skin: Skin, skel: Skeleton3D) -> PackedByteArray:
	var key := mesh.get_instance_id()
	if _cache.has(key):
		return _cache[key]
	var a := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / v.size()
	var names := PackedStringArray()
	var origin := {}    # bone short name -> origin in mesh space (every skeleton bone, bound or not)
	var mesh_from_skel := Transform3D()
	for b in skin.get_bind_count():
		var n := skin.get_bind_name(b)
		var bone := skel.find_bone(n) if n != "" else skin.get_bind_bone(b)
		names.append(_short(skel.get_bone_name(bone)))
		mesh_from_skel = skin.get_bind_pose(b).affine_inverse() * skel.get_bone_global_rest(bone).affine_inverse()
	for bone in skel.get_bone_count():
		origin[_short(skel.get_bone_name(bone))] = mesh_from_skel * skel.get_bone_global_rest(bone).origin
	var head: Vector3 = origin.get("Head", Vector3.ZERO)
	var top: Vector3 = origin.get("HeadTop_End", head + Vector3.UP * 0.2)
	var out := PackedByteArray()
	out.resize(idx.size() / 3)
	for t in idx.size() / 3:
		var sum := {}
		var c := Vector3.ZERO
		for k in 3:
			var i := idx[t * 3 + k]
			c += v[i] / 3.0
			for j in per:
				var wt := w[i * per + j]
				if wt > 0.0:
					sum[bones[i * per + j]] = sum.get(bones[i * per + j], 0.0) + wt
		var best := -1
		for b in sum:
			if best < 0 or sum[b] > sum[best]:
				best = b
		var r := _region(names[best] if best >= 0 else "Hips", c, origin, head, top)
		out[t] = REGIONS.find(r)
	_cache[key] = out
	return out


## The regions with at least `share` of their triangles among `tris` (e.g. a part's hide_body). Under half, because a
## part keeps some skin near its openings (a helmet the ears and nape, trousers the waistband's band).
static func covered(mesh: Mesh, skin: Skin, skel: Skeleton3D, tris: PackedInt32Array, share := 0.45) -> PackedStringArray:
	var reg := of_mesh(mesh, skin, skel)
	var total := {}
	var hit := {}
	for r in reg:
		total[r] = total.get(r, 0) + 1
	for t in tris:
		hit[reg[t]] = hit.get(reg[t], 0) + 1
	var out := PackedStringArray()
	for r in REGIONS.size():
		if total.get(r, 0) > 0 and float(hit.get(r, 0)) / total[r] >= share:
			out.append(REGIONS[r])
	return out


static func _short(bone: String) -> String:
	return bone.trim_prefix("mixamorig:").trim_prefix("mixamorig_")


static func _region(bone: String, c: Vector3, origin: Dictionary, head: Vector3, top: Vector3) -> String:
	var side := "_L" if bone.begins_with("Left") else "_R"
	var near := func(b: String, band: float) -> bool:
		return origin.has(b) and c.distance_to(origin[b]) < band
	var lr := "Left" if side == "_L" else "Right"
	if bone == "Neck" or (bone.contains("Head") and not bone.contains("Hand") and c.y < head.y):
		return "neck"
	if bone.contains("Head") and not bone.contains("Hand"):
		var front := c.z - head.z > FACE_FRONT
		var low := c.y < head.y + (top.y - head.y) * FACE_BELOW
		return "face" if front and low else "head"
	if bone == "Spine2":
		return "torso_upper"
	if bone.begins_with("Spine"):
		return "torso_lower"
	if bone == "Hips":
		return "hips"
	if bone.contains("Hand"):
		return ("hand" if bone.ends_with("Hand") else "fingers") + side
	if bone.contains("ForeArm"):
		return ("wrist" if near.call(lr + "Hand", JOINT_BAND["wrist"]) else
				"elbow" if near.call(lr + "ForeArm", JOINT_BAND["elbow"]) else "forearm") + side
	if bone.contains("Arm") or bone.contains("Shoulder"):
		return ("elbow" if near.call(lr + "ForeArm", JOINT_BAND["elbow"]) else "upper_arm") + side
	if bone.contains("UpLeg"):
		return ("knee" if near.call(lr + "Leg", JOINT_BAND["knee"]) else "thigh") + side
	if bone.ends_with("Leg"):
		return ("knee" if near.call(lr + "Leg", JOINT_BAND["knee"]) else
				"ankle" if near.call(lr + "Foot", JOINT_BAND["ankle"]) else "shin") + side
	if bone.contains("Foot") or bone.contains("Toe"):
		return "foot" + side
	return "torso_lower"
