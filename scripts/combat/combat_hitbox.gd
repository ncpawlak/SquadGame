class_name CombatHitbox
extends StaticBody3D
## One body-part hitbox: a capsule from bone b0 to bone b1 of an animated Skeleton3D (a sphere for the head), moved onto
## the bones each frame by follow(), so a round hits what is drawn: an elbow past a wall, a head over a crate. Without a
## skeleton, place() puts a plain body capsule or head sphere at a point.
## It belongs to soldier `owner_id` of `team`; a round of the same team stops here and does no damage (no friendly fire).
## Damage is resolved by whoever owns the hitboxes (subclass take_damage); `mult()` is the region's share.

var owner_id := -1
var team := -1
var region: StringName = HitRegions.CHEST
var radius := 0.15
var skel: Skeleton3D
var b0 := -1
var b1 := -1
var _shape: CollisionShape3D
var _len := -1.0
var _neck := -1
var _pose: Drawn
## Tell the physics server of a move at once (PilotHitboxes' lazy sync moves boxes between rays), not at the end of the
## frame with the node's transform notification.
var eager := false


func _init() -> void:
	collision_mask = 0
	collision_layer = CombatLayers.HITBOX
	top_level = true
	add_to_group(&"damageable")
	_shape = CollisionShape3D.new()
	add_child(_shape)


func mult() -> float:
	return HitRegions.mult(region)


func is_head() -> bool:
	return region == HitRegions.HEAD


## A round of `shooter_team` would hit a teammate here.
func friendly_to(shooter_team: int) -> bool:
	return shooter_team >= 0 and team == shooter_team


## Onto the bones as they are posed now. False: no skeleton (use place()).
func follow() -> bool:
	if skel == null or not is_instance_valid(skel) or b0 < 0:
		return false
	if _pose == null or _pose.sk != skel:
		prepare()
	return follow_from(_pose.xform())


## follow() with where the skeleton stands (sx, its Drawn.xform()) already read: a rig's boxes share it.
func follow_from(sx: Transform3D) -> bool:
	if skel == null or b0 < 0:
		return false
	if _pose == null or _pose.sk != skel:
		prepare()
	var p := sx * _pose.at(b0)
	var q := p + Vector3.UP * radius * 2.0
	if b1 >= 0:
		q = sx * _pose.at(b1)
	elif is_head() and _neck >= 0:
		q = p + (p - sx * _pose.at(_neck)).normalized() * radius * 1.4
	var axis := q - p
	var l := axis.length()
	if _len < 0.0:
		_len = l
		_make_shape(radius, l + radius * 2.0)
	if is_head():
		_put(Transform3D(Basis(), (p + q) * 0.5))
		return true
	var y := axis / l if l > 0.001 else Vector3.UP
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	_put(Transform3D(Basis(x, y, x.cross(y)), (p + q) * 0.5))
	return true


## Says which bones this box reads (Drawn.want), so their drawn origins are kept from the next pose on: call it once skel
## and the bones are set when the box may not follow() every frame (a lazy sync), else follow() does it the first time.
func prepare() -> void:
	if skel == null or not is_instance_valid(skel) or b0 < 0:
		return
	_pose = Drawn.of(skel)
	_pose.want(b0)
	_pose.want(b1)
	if is_head():
		_neck = skel.find_bone("mixamorig_Neck")
		_pose.want(_neck)


## Where bone b0 is drawn now, world space (INF: not on a skeleton, or not followed yet).
func middle() -> Vector3:
	if _pose == null or skel == null or not is_instance_valid(skel):
		return Vector3.INF
	return _pose.xform() * _pose.at(b0)


## Where bone `b` of `sk` is drawn (skeleton space). Skeleton3D puts the animated pose back once its modifiers have run
## (GltfTurnStep's twist, aim pitch, the hands' IK), so the drawn bone origins are kept on skeleton_updated, while live.
## (Every bone of `sk` is kept from then on; the hitboxes keep only theirs, Drawn.want.)
static func drawn(sk: Skeleton3D, b: int) -> Vector3:
	var d := Drawn.of(sk)
	d.want_all()
	return d.at(b)


## The drawn origins of the bones someone wants of one skeleton, copied on its skeleton_updated (one per skeleton, kept
## in its meta): the hitboxes' bones only, not the whole rig, so a pose costs a few copies.
class Drawn extends RefCounted:
	var sk: Skeleton3D
	var pos := PackedVector3Array()
	var have := PackedByteArray()
	var bones := PackedInt32Array()
	var _all := false
	## Kept as they are (PilotHitboxes' lazy sync holds them through its frame; skeleton_updated mid-frame is skipped).
	var held := false
	var _xf := Transform3D()

	## Holds (or lets go of) the pose as it is now: the bones and where the skeleton stands.
	func hold(on: bool) -> void:
		held = on
		if on:
			_xf = sk.global_transform

	## Where the skeleton stands (as held).
	func xform() -> Transform3D:
		return _xf if held else sk.global_transform

	static func of(s: Skeleton3D) -> Drawn:
		var d: Drawn = s.get_meta(&"drawn") if s.has_meta(&"drawn") else null
		if d == null:
			d = Drawn.new()
			d.sk = s
			d.pos.resize(s.get_bone_count())
			d.have.resize(s.get_bone_count())
			s.set_meta(&"drawn", d)
			s.skeleton_updated.connect(d.keep)
		return d

	func want(b: int) -> void:
		if b >= 0 and b < pos.size() and not bones.has(b):
			bones.append(b)

	func want_all() -> void:
		if not _all:
			_all = true
			for b in pos.size():
				want(b)

	func keep() -> void:
		if held:
			return
		for b in bones:
			pos[b] = sk.get_bone_global_pose(b).origin
			have[b] = 1

	func at(b: int) -> Vector3:
		return pos[b] if b < have.size() and have[b] == 1 else sk.get_bone_global_pose(b).origin


## No skeleton: an upright body capsule (`r` wide, `h` tall) centred at `centre`, or the head sphere there.
func place(centre: Vector3, r: float, h: float) -> void:
	if _shape.shape == null:
		_make_shape(radius if is_head() else r, h)
	_put(Transform3D(Basis(), centre))


## Move (ager: and tell the physics server now; Node3D transform notifications wait for the end of the frame, so a ray
## cast after a mid-frame move would still see the old pose).
func _put(t: Transform3D) -> void:
	global_transform = t
	if eager:
		PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)


func _make_shape(r: float, h: float) -> void:
	if is_head():
		var sp := SphereShape3D.new()
		sp.radius = r
		_shape.shape = sp
	else:
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = maxf(h, r * 2.0 + 0.01)
		_shape.shape = cap


func is_headshot(_world_pos: Vector3) -> bool:
	return is_head()


## Override: the round's damage into whoever owns this body.
func take_damage(amount: float, _info: Dictionary = {}) -> float:
	return amount
