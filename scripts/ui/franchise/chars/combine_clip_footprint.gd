class_name CombineClipFootprint
extends RefCounted
## The floor a clip sweeps: every sampled limb bone's position over the whole clip, by forward kinematics off the
## tracks (no player is disturbed), as a rectangle in skeleton space (x, z; Mixamo faces +Z there, the rig turns it so the model looks down -Z).
## CombineNpcCrowd checks it against the facility's colliders before an NPC starts a clip, so a sit-up never lies back
## into a wall and a jog circle never runs through one. Measured once per clip and body, shared by every NPC.

const BONES := ["Hips", "Spine2", "Head", "HeadTop_End", "LeftForeArm", "RightForeArm", "LeftHand", "RightHand",
		"LeftLeg", "RightLeg", "LeftFoot", "RightFoot", "LeftToeBase", "RightToeBase"]
const SAMPLES := 24

static var _cache := {}


## The skeleton-space XZ rectangle (x, z) every BONES bone stays inside while `anim` plays.
static func of(anim: Animation, skel: Skeleton3D) -> Rect2:
	if anim == null:
		return Rect2()
	var key := "%d:%d" % [anim.get_instance_id(), skel.get_bone_count()]
	if _cache.has(key):
		return _cache[key]
	var tracks := {}
	for t in anim.get_track_count():
		var b := skel.find_bone(anim.track_get_path(t).get_concatenated_subnames())
		if b < 0:
			continue
		if not tracks.has(b):
			tracks[b] = [-1, -1, -1]
		match anim.track_get_type(t):
			Animation.TYPE_POSITION_3D: tracks[b][0] = t
			Animation.TYPE_ROTATION_3D: tracks[b][1] = t
			Animation.TYPE_SCALE_3D: tracks[b][2] = t
	var bones: Array[int] = []
	for n in BONES:
		var b := skel.find_bone("mixamorig_" + n)
		if b >= 0:
			bones.append(b)
	var r := Rect2()
	var first := true
	for i in SAMPLES + 1:
		var t := anim.length * i / SAMPLES
		for b in bones:
			var xf := Transform3D()
			var k := b
			while k >= 0:
				xf = GltfFootPlant._bone_pose(anim, skel, tracks, k, t) * xf
				k = skel.get_bone_parent(k)
			var p := Vector2(xf.origin.x, xf.origin.z)
			if first:
				r = Rect2(p, Vector2.ZERO)
				first = false
			else:
				r = r.expand(p)
	_cache[key] = r
	return r


## `rect` (skeleton space) on the floor in world space: the XZ bounds of its corners under `skel`'s transform now.
static func world(rect: Rect2, skel: Skeleton3D) -> Rect2:
	var xf := xform(skel)
	var out := Rect2()
	for k in 4:
		var c := rect.position + rect.size * Vector2(k & 1, k >> 1)
		var w := xf * Vector3(c.x, 0.0, c.y)
		out = Rect2(Vector2(w.x, w.z), Vector2.ZERO) if k == 0 else out.expand(Vector2(w.x, w.z))
	return out


## `n`'s global transform, also before its scene is in the tree (its Node3D parents' transforms composed).
static func xform(n: Node3D) -> Transform3D:
	if n.is_inside_tree():
		return n.global_transform
	var xf := Transform3D.IDENTITY
	var k: Node = n
	while k is Node3D:
		xf = (k as Node3D).transform * xf
		k = k.get_parent()
	return xf