class_name PilotHitboxes
extends RefCounted
## PLAY's hitboxes: a capsule on every bone segment of every soldier's animated Mixamo skeleton (head, neck, chest, belly,
## upper and lower arms and legs), moved onto the bones each frame, so a round hits what the person sees: the arm over the
## crate, the head popping up to peek, the legs mid-stride. Both ways: his rifle hits the others' boxes (layer
## LAYER_SOLDIERS), the AI's rounds (PilotFire) hit everyone's, his own included (LAYER_SELF, which his rifle never sees).
## A soldier off the floor or dead has no boxes. A model without a skeleton gets a body capsule and a head sphere.
##
## Damage by region (MULT): head 2 (the rifle's headshot), neck 1.5, chest 1, belly 0.9, limbs 0.6.

const LAYER_SELF := 4
const HEAD := &"head"
## [region, from bone, to bone ("" = a sphere at the from bone), radius m at life size]
const SEGS := [
	[&"head", "Head", "HeadTop_End", 0.12],
	[&"neck", "Neck", "Head", 0.065],
	[&"chest", "Spine1", "Neck", 0.17],
	[&"belly", "Hips", "Spine1", 0.16],
	[&"arm", "LeftArm", "LeftForeArm", 0.055], [&"arm", "LeftForeArm", "LeftHand", 0.045],
	[&"arm", "RightArm", "RightForeArm", 0.055], [&"arm", "RightForeArm", "RightHand", 0.045],
	[&"leg", "LeftUpLeg", "LeftLeg", 0.085], [&"leg", "LeftLeg", "LeftFoot", 0.06],
	[&"leg", "RightUpLeg", "RightLeg", 0.085], [&"leg", "RightLeg", "RightFoot", 0.06],
]
const MULT := {&"head": 2.0, &"neck": 1.5, &"chest": 1.0, &"belly": 0.9, &"arm": 0.6, &"leg": 0.6}

var mode: PilotMode
var root: Node3D
var _sets := {}   # soldier id -> Array[Hitbox]


func _init(p_mode: PilotMode, p_root: Node3D) -> void:
	mode = p_mode
	root = p_root


## Every frame, after the actors have posed: boxes onto the bones, on for the living on the floor.
func sync() -> void:
	var v := mode.viewer
	for id: int in _sets.keys():
		if not v.actors.has(id):
			for h: Hitbox in _sets[id]:
				h.queue_free()
			_sets.erase(id)
	for id: int in v.actors:
		var a: SoldierActor = v.actors[id]
		if not _sets.has(id):
			_sets[id] = _build(id, a)
		var c: MatchEngine.Combatant = v._by_id.get(id)
		var on: bool = c != null and c.alive and v.engine.squads[c.team].has(c)
		var layer := 0
		if on:
			layer = LAYER_SELF if id == mode.pilot.soldier_id else PilotMode.LAYER_SOLDIERS
		for h: Hitbox in _sets[id]:
			h.collision_layer = layer
			if on:
				h.follow(a)


func ids() -> Array:
	return _sets.keys()


## Where to aim at soldier `id`: the middle of his chest as drawn.
func aim_point(id: int) -> Vector3:
	for h: Hitbox in _sets.get(id, []):
		if h.region == &"chest":
			return h.global_position
	var a: SoldierActor = mode.viewer.actors.get(id)
	return a.position + Vector3(0.0, SoldierActor.CHEST, 0.0) if a != null else Vector3.ZERO


## His own boxes (a shooter's rays skip them).
func rids(id: int) -> Array[RID]:
	var out: Array[RID] = []
	for h: Hitbox in _sets.get(id, []):
		out.append(h.get_rid())
	return out


func _build(id: int, a: SoldierActor) -> Array:
	var out: Array = []
	var g := a.model as GltfSoldierModel
	var sk := g.skeleton() if g != null else null
	if sk != null and sk.find_bone("mixamorig_Hips") >= 0:
		for s: Array in SEGS:
			var b0 := sk.find_bone("mixamorig_" + String(s[1]))
			var b1 := sk.find_bone("mixamorig_" + String(s[2]))
			if b0 < 0:
				continue
			out.append(_add(id, s[0], float(s[3]) * SoldierActor.BODY_SCALE, sk, b0, b1))
	if out.is_empty():   # no skeleton: a body and a head
		out.append(_add(id, &"chest", PilotMode.RADIUS, null, -1, -1))
		out.append(_add(id, HEAD, 0.14 * SoldierActor.BODY_SCALE, null, -2, -1))
	return out


func _add(id: int, region: StringName, r: float, sk: Skeleton3D, b0: int, b1: int) -> Hitbox:
	var h := Hitbox.new()
	h.mode = mode
	h.soldier_id = id
	h.region = region
	h.radius = r
	h.skel = sk
	h.b0 = b0
	h.b1 = b1
	h.name = "Hit_%d_%s" % [id, region]
	root.add_child(h)
	return h


## One box: a capsule from bone b0 to b1 (a sphere when b1 < 0), damageable for his rifle (FpsWeapon) like any body.
class Hitbox extends StaticBody3D:
	var mode: PilotMode
	var soldier_id := -1
	var region: StringName = &"chest"
	var radius := 0.15
	var skel: Skeleton3D
	var b0 := -1
	var b1 := -1
	var _shape: CollisionShape3D
	var _len := -1.0

	func _init() -> void:
		collision_mask = 0
		collision_layer = 0
		top_level = true
		add_to_group(&"damageable")
		_shape = CollisionShape3D.new()
		add_child(_shape)

	func mult() -> float:
		return float(PilotHitboxes.MULT.get(region, 1.0))

	## Onto his bones now (or, without a skeleton, the capsule at his feet and the sphere at his head height).
	func follow(a: SoldierActor) -> void:
		if skel == null or not is_instance_valid(skel):
			_fallback(a)
			return
		var p := skel.global_transform * skel.get_bone_global_pose(b0).origin
		var q := p + Vector3.UP * radius * 2.0
		if b1 >= 0:
			q = skel.global_transform * skel.get_bone_global_pose(b1).origin
		elif region == PilotHitboxes.HEAD:
			var neck := skel.find_bone("mixamorig_Neck")
			if neck >= 0:
				q = p + (p - skel.global_transform * skel.get_bone_global_pose(neck).origin).normalized() * radius * 1.4
		var axis := q - p
		var l := axis.length()
		if _len < 0.0:
			_len = l
			if region == PilotHitboxes.HEAD:
				var sp := SphereShape3D.new()
				sp.radius = radius
				_shape.shape = sp
			else:
				var cap := CapsuleShape3D.new()
				cap.radius = radius
				cap.height = maxf(l + radius * 2.0, radius * 2.0 + 0.01)
				_shape.shape = cap
		if region == PilotHitboxes.HEAD:
			global_transform = Transform3D(Basis(), (p + q) * 0.5)
			return
		var y := axis / l if l > 0.001 else Vector3.UP
		var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		global_transform = Transform3D(Basis(x, y, x.cross(y)), (p + q) * 0.5)

	func _fallback(a: SoldierActor) -> void:
		if _shape.shape == null:
			if region == PilotHitboxes.HEAD:
				var sp := SphereShape3D.new()
				sp.radius = radius
				_shape.shape = sp
			else:
				var cap := CapsuleShape3D.new()
				cap.radius = PilotMode.RADIUS
				cap.height = PilotMode.HEAD_Y
				_shape.shape = cap
		var up := PilotMode.HEAD_Y + radius if region == PilotHitboxes.HEAD else PilotMode.HEAD_Y * 0.5
		global_transform = Transform3D(Basis(), a.position + Vector3(0.0, up, 0.0))

	## His rifle's round (FpsWeapon already doubled a headshot): the region's share of it.
	func take_damage(amount: float, info: Dictionary = {}) -> float:
		var head := region == PilotHitboxes.HEAD or bool(info.get("headshot", false))
		mode._hit(soldier_id, amount * (1.0 if head else mult()), head)
		return amount

	func is_headshot(_world_pos: Vector3) -> bool:
		return region == PilotHitboxes.HEAD

	## His ratings and how fast he moves, for FpsWeapon's graze (a fast mover at a run takes a little less).
	func rating_stats() -> Dictionary:
		var c: MatchEngine.Combatant = mode.viewer._by_id.get(soldier_id)
		return c.soldier.effective_stats() if c != null else {}

	func move_fraction_now() -> float:
		var c: MatchEngine.Combatant = mode.viewer._by_id.get(soldier_id)
		if c == null:
			return 0.0
		var top := mode.viewer.engine._step_rate(c) * c.sprint
		return clampf(c.pos.distance_to(c.prev_pos) / maxf(top, 0.01), 0.0, 1.0)
