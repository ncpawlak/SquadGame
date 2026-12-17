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
var _neck := -2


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
	var sx := skel.global_transform
	var p := sx * drawn(skel, b0)
	var q := p + Vector3.UP * radius * 2.0
	if b1 >= 0:
		q = sx * drawn(skel, b1)
	elif is_head():
		if _neck == -2:
			_neck = skel.find_bone("mixamorig_Neck")
		if _neck >= 0:
			q = p + (p - sx * drawn(skel, _neck)).normalized() * radius * 1.4
	var axis := q - p
	var l := axis.length()
	if _len < 0.0:
		_len = l
		_make_shape(radius, l + radius * 2.0)
	if is_head():
		global_transform = Transform3D(Basis(), (p + q) * 0.5)
		return true
	var y := axis / l if l > 0.001 else Vector3.UP
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	global_transform = Transform3D(Basis(x, y, x.cross(y)), (p + q) * 0.5)
	return true


## Where bone `b` of `sk` is drawn (skeleton space). Skeleton3D puts the animated pose back once its modifiers have run
## (GltfTurnStep's twist, aim pitch, the hands' IK), so the drawn bone origins are kept on skeleton_updated, while live.
static func drawn(sk: Skeleton3D, b: int) -> Vector3:
	if not sk.has_meta(&"drawn"):
		sk.set_meta(&"drawn", PackedVector3Array())
		sk.skeleton_updated.connect(func() -> void:
			var d := PackedVector3Array()
			d.resize(sk.get_bone_count())
			for i in d.size():
				d[i] = sk.get_bone_global_pose(i).origin
			sk.set_meta(&"drawn", d))
	var kept: PackedVector3Array = sk.get_meta(&"drawn")
	return kept[b] if b < kept.size() else sk.get_bone_global_pose(b).origin


## No skeleton: an upright body capsule (`r` wide, `h` tall) centred at `centre`, or the head sphere there.
func place(centre: Vector3, r: float, h: float) -> void:
	if _shape.shape == null:
		_make_shape(radius if is_head() else r, h)
	global_transform = Transform3D(Basis(), centre)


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
