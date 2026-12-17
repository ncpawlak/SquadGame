class_name GltfRagdoll
extends PhysicalBoneSimulator3D
## A physics ragdoll for a dead GltfSoldierModel (High tier only; visual, the sim never sees it): a capsule PhysicalBone3D
## per HitRegions.SEGS segment joined by cone joints, shoved along the killing round, falling onto a ground plane under
## him, then frozen where it lies after SETTLE_AFTER. It sits before the rifle rig, so the rifle stays in his right hand.
## Bones collide with the ground only (never with each other or other soldiers). Freed when he lives again.

const LAYER_BODY := 1 << 19
const LAYER_WORLD := 1 << 18
const SETTLE_AFTER := 2.0
const SHOVE := 2.5            # m/s along the round, given to every bone
const SHOVE_HIT := 3.0        # extra, given to the bone it hit
const SWING := 45.0
const TWIST := 25.0

var model: GltfSoldierModel
var _t := 0.0
var _frozen := false
var _floor: StaticBody3D


## Starts a ragdoll on `m` from its current pose, shoved along `dir_world`, the hit bone `bone` (Mixamo, no prefix)
## shoved hardest.
static func spawn(m: GltfSoldierModel, dir_world: Vector3, bone := "Head") -> GltfRagdoll:
	var r := GltfRagdoll.new()
	r.name = "Ragdoll"
	r.model = m
	m._skel.add_child(r)
	m._skel.move_child(r, m._rig_mod.get_index())
	r._build(dir_world, bone)
	return r


func _build(dir_world: Vector3, hit_bone: String) -> void:
	var sk := model._skel
	var sks := sk.global_basis.get_scale().x
	_floor = StaticBody3D.new()
	_floor.top_level = true
	_floor.collision_layer = LAYER_WORLD
	_floor.collision_mask = 0
	var plane := CollisionShape3D.new()
	plane.shape = WorldBoundaryShape3D.new()
	_floor.add_child(plane)
	add_child(_floor)
	_floor.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, model.global_position.y, 0.0))
	var bodies := {}
	for s: Array in HitRegions.SEGS:
		var b0 := sk.find_bone("mixamorig_" + String(s[1]))
		var b1 := sk.find_bone("mixamorig_" + String(s[2]))
		if b0 < 0:
			continue
		var seg_len := 0.2
		if b1 >= 0:
			seg_len = sk.get_bone_global_rest(b1).origin.distance_to(sk.get_bone_global_rest(b0).origin)
		var radius := float(s[3]) * model.global_basis.get_scale().x / sks   # SEGS radii are in the model's metres
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + String(s[1])
		pb.bone_name = "mixamorig_" + String(s[1])
		pb.collision_layer = LAYER_BODY
		pb.collision_mask = LAYER_WORLD
		pb.mass = 1.0 + float(s[3]) * 20.0
		pb.linear_damp = 0.3
		pb.angular_damp = 2.0
		pb.body_offset = Transform3D(Basis.IDENTITY, Vector3(0.0, seg_len * 0.5, 0.0))
		pb.joint_offset = Transform3D(Basis.IDENTITY, Vector3(0.0, -seg_len * 0.5, 0.0))
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
		pb.set(&"joint_constraints/swing_span", SWING)
		pb.set(&"joint_constraints/twist_span", TWIST)
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = radius * sks
		cap.height = maxf(seg_len * sks, radius * sks * 2.0 + 0.01)
		cs.shape = cap
		pb.add_child(cs)
		add_child(pb)
		bodies[String(s[1])] = pb
	physical_bones_start_simulation()
	var dir := dir_world.normalized()
	for n: String in bodies:
		var pb: PhysicalBone3D = bodies[n]
		pb.linear_velocity = dir * (SHOVE + (SHOVE_HIT if n == hit_bone else 0.0))


func _process(delta: float) -> void:
	if model._state != SoldierModel.DEATH and _t > 0.0:
		physical_bones_stop_simulation()
		queue_free()
		return
	_t += delta
	if not _frozen and _t >= SETTLE_AFTER:
		_frozen = true
		for c in get_children():
			if c is PhysicalBone3D:
				PhysicsServer3D.body_set_mode((c as PhysicalBone3D).get_rid(), PhysicsServer3D.BODY_MODE_STATIC)


func is_frozen() -> bool:
	return _frozen
