## Physics ragdoll for a dead soldier (High quality tier only; visual, the sim never sees it). Built from the live pose of a
## PlaceholderSoldierModel: one RigidBody3D per body part (torso, head, upper and lower arms, thighs, shins with boots, rifle)
## joined with cone-twist (neck, shoulders, hips) and hinge (elbows, knees) joints with limits, an impulse from the shot
## direction, damping, collision with a floor plane and with the footprints of nearby props (static boxes built only for
## the life of this ragdoll), and a hard freeze after about two seconds. Parts collide with the world, never with each
## other. At most MAX_LIVE ragdolls simulate at once; a newer one retires the oldest (it freezes where it lies).
class_name SoldierRagdoll
extends Node3D

const MAX_LIVE := 4
const LAYER_BODY := 1 << 19
const LAYER_WORLD := 1 << 18
const SETTLE_AFTER := 2.0
const MAX_SPIN := 14.0        # rad/s, the fastest any part may rotate
const PROP_RADIUS := 5.0
const MAX_PROP_BOXES := 8
## Prop footprint boxes (see pack_props). Off switch if a field ever needs it.
const USE_PROP_COLLIDERS := true

## Ragdolls that are still simulating, oldest first.
static var live: Array = []
## Packs the arena's props as [[kind, footprint Rect2], ...] for SoldierActor.ragdoll_props; they become boxes only while a
## ragdoll stands near them (props have no colliders of their own).
static func pack_props(arena_props: Array) -> Array:
	var out: Array = []
	for p in arena_props:
		if (ArenaMap.KINDS.get(p["k"], {}) as Dictionary).is_empty():
			continue   # floor decals (grass, water, boards...) have nothing to bump into
		out.append([p["k"], p["rect"]])
	return out

var bodies: Array[RigidBody3D] = []
var _t := 0.0
var _frozen := false
var _scale := 1.0


static func simulating_count() -> int:
	var n := 0
	for r in live:
		if is_instance_valid(r) and not (r as SoldierRagdoll)._frozen:
			n += 1
	return n


## Builds a ragdoll from `m`'s current pose. `shot_local` is the bullet direction in the model's frame (x right, z back).
static func spawn(m: Node3D, shot_local: Vector3, headshot: bool, prop_boxes := []) -> SoldierRagdoll:
	var alive: Array = []
	for r in live:
		if is_instance_valid(r) and not (r as SoldierRagdoll)._frozen:
			alive.append(r)
	live = alive
	while live.size() >= MAX_LIVE:
		(live.pop_front() as SoldierRagdoll).retire()
	var r := SoldierRagdoll.new()
	r.top_level = true
	m.add_child(r)
	r.global_transform = Transform3D.IDENTITY
	r._build(m, (m.global_transform.basis.orthonormalized() * shot_local).normalized(), headshot, prop_boxes)
	live.append(r)
	return r


func _build(model: Node3D, dir: Vector3, headshot: bool, prop_boxes: Array) -> void:
	var m = model   # untyped on purpose: no type dependency on PlaceholderSoldierModel (which preloads this script)
	_scale = m.global_transform.basis.get_scale().x
	_build_world(m.global_position, prop_boxes)
	var s := _scale
	var torso := _body_for(m._body, [m._torso], 12.0)
	var dims: Dictionary = m.ragdoll_dims()
	_set_shape(torso, _box(dims["torso"][0]), Transform3D(Basis.IDENTITY, dims["torso"][1]))
	if not (dims["pack"] as Array).is_empty():
		_add_shape(torso, _box(dims["pack"][0]), Transform3D(Basis.IDENTITY, dims["pack"][1]))
	var head := _body_for(m._head, [m._head.get_child(0)], 3.5)
	_set_shape(head, _sphere(dims["head"][0]), Transform3D(Basis.IDENTITY, dims["head"][1]))
	var rifle := _body_for(m._rifle, [m._rifle.get_child(0), m._mag], 3.0)
	_set_shape(rifle, _box(Vector3(0.07, 0.14, 0.95)), Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.2)))
	var arms: Array = []
	var fores: Array = []
	var thighs: Array = []
	var shins: Array = []
	for i in 2:
		var ua := _body_for(m._arms[i], [m._arms[i].get_child(0)], 1.6)
		_set_shape(ua, _capsule(dims["upper"][0], dims["upper"][1]), Transform3D(Basis.IDENTITY, Vector3(0, -dims["upper"][1] * 0.5, 0)))
		var fa := _body_for(m._elbows[i], [m._elbows[i].get_child(0)], 1.2)
		_set_shape(fa, _capsule(dims["fore"][0], dims["fore"][1]), Transform3D(Basis.IDENTITY, Vector3(0, -dims["fore"][1] * 0.5, 0)))
		var th := _body_for(m._legs[i], [m._legs[i].get_child(0)], 3.0)
		_set_shape(th, _capsule(dims["thigh"][0], dims["thigh"][1]), Transform3D(Basis.IDENTITY, Vector3(0, -dims["thigh"][1] * 0.5, 0)))
		var sh := _body_for(m._knees[i], [m._knees[i].get_child(0), m._boots[i].get_child(0)], 2.2)
		_set_shape(sh, _capsule(dims["shin"][0], dims["shin"][1]), Transform3D(Basis.IDENTITY, Vector3(0, -dims["shin"][1] * 0.5, 0)))
		_add_shape(sh, _box(dims["foot"][0]), Transform3D(Basis.IDENTITY, dims["foot"][1]))
		arms.append(ua)
		fores.append(fa)
		thighs.append(th)
		shins.append(sh)
	# joints
	_cone(torso, head, m._head, 40.0, 35.0)
	for i in 2:
		_cone(torso, arms[i], m._arms[i], 85.0, 50.0)
		_hinge(arms[i], fores[i], m._elbows[i], 0.0, 2.5, m._elbows[i].rotation.x)
		_cone(torso, thighs[i], m._legs[i], 70.0, 25.0)
		_hinge(thighs[i], shins[i], m._knees[i], -2.5, 0.0, m._knees[i].rotation.x)
	# the shot: the whole body is shoved along the bullet, the head harder on a headshot
	var shove := dir * (3.2 if headshot else 2.4) + Vector3(0, 1.2, 0)
	for b in bodies:
		b.linear_velocity = shove
	head.linear_velocity = shove + dir * (2.5 if headshot else 0.5) + Vector3(0, 0.5, 0)
	rifle.linear_velocity = dir * 2.0 + Vector3(0, 2.0, 0)
	rifle.angular_velocity = Vector3(-3.0 * dir.z, 1.5, 3.0 * dir.x + 2.0)


# --- construction helpers ----------------------------------------------------------------------------------------

func _body_for(rig: Node3D, mesh_nodes: Array, mass: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	add_child(b)
	var xf := Transform3D(rig.global_transform.basis.orthonormalized(), rig.global_transform.origin)
	b.global_transform = xf
	b.mass = mass
	b.collision_layer = LAYER_BODY
	b.collision_mask = LAYER_WORLD
	b.linear_damp = 0.6
	b.angular_damp = 2.5
	b.can_sleep = true
	for src in mesh_nodes:
		var mi := MeshInstance3D.new()
		mi.mesh = (src as MeshInstance3D).mesh
		mi.material_override = (src as MeshInstance3D).material_override
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(mi)
		mi.transform = xf.affine_inverse() * (src as Node3D).global_transform
	bodies.append(b)
	return b


func _box(size: Vector3) -> Shape3D:
	var s := BoxShape3D.new()
	s.size = size * _scale
	return s


func _sphere(r: float) -> Shape3D:
	var s := SphereShape3D.new()
	s.radius = r * _scale
	return s


func _capsule(r: float, h: float) -> Shape3D:
	var s := CapsuleShape3D.new()
	s.radius = r * _scale
	s.height = maxf(h * _scale, 2.0 * r * _scale + 0.01)
	return s


func _scaled(xf: Transform3D) -> Transform3D:
	return Transform3D(xf.basis, xf.origin * _scale)


func _add_shape(b: RigidBody3D, shape: Shape3D, xf: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = _scaled(xf)
	b.add_child(cs)


func _set_shape(b: RigidBody3D, shape: Shape3D, xf: Transform3D) -> void:
	_add_shape(b, shape, xf)


func _cone(a: RigidBody3D, b: RigidBody3D, rig: Node3D, swing_deg: float, twist_deg: float) -> void:
	var j := ConeTwistJoint3D.new()
	add_child(j)
	var rb := rig.global_transform.basis.orthonormalized()
	# the joint's X axis is the limb (rig -Y)
	j.global_transform = Transform3D(Basis(-rb.y, rb.x, rb.z), rig.global_transform.origin)
	j.node_a = j.get_path_to(a)
	j.node_b = j.get_path_to(b)
	j.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing_deg))
	j.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist_deg))


## Hinge about the rig's X axis. The limits are absolute bend angles (rotation.x of the child); `bend0` is where the joint
## stands now, since a joint's zero is the pose it was made in.
func _hinge(a: RigidBody3D, b: RigidBody3D, rig: Node3D, lo: float, hi: float, bend0: float) -> void:
	var j := HingeJoint3D.new()
	add_child(j)
	var rb := rig.global_transform.basis.orthonormalized()
	j.global_transform = Transform3D(Basis(rb.y, rb.z, rb.x), rig.global_transform.origin)   # joint Z = rig X
	j.node_a = j.get_path_to(a)
	j.node_b = j.get_path_to(b)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	# The pose the joint is made in must sit inside its limits: a limb caught mid-flail slightly past a limit (an elbow just
	# under 0, say) would otherwise start violating it and the solver snaps it out with a huge impulse (arms flailing wildly).
	var span_lo := minf(lo, bend0 - 0.1)
	var span_hi := maxf(hi, bend0 + 0.1)
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, span_lo - bend0)
	j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, span_hi - bend0)


## Floor plane plus boxes for the props near the body (props have no colliders of their own).
func _build_world(at: Vector3, prop_boxes: Array) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = LAYER_WORLD
	sb.collision_mask = 0
	add_child(sb)
	sb.global_transform = Transform3D.IDENTITY
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	sb.add_child(floor_shape)
	if not USE_PROP_COLLIDERS:
		return
	var near: Array = []
	for p in prop_boxes:
		var r0: Rect2 = p[1]
		var d := Vector2(r0.get_center().x - at.x, r0.get_center().y - at.z).length() - maxf(r0.size.x, r0.size.y) * 0.5
		if d <= PROP_RADIUS:
			near.append([d, p])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for n in near.slice(0, MAX_PROP_BOXES):
		var p: Array = n[1]
		var rect: Rect2 = p[1]
		var c := rect.get_center()
		var h := PropSpec.height_of(p[0])
		if h <= 0.0:
			h = 1.5
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(maxf(rect.size.x, 0.1), h, maxf(rect.size.y, 0.1))
		cs.shape = bs
		cs.position = Vector3(c.x, h * 0.5, c.y)
		sb.add_child(cs)


# --- life ---------------------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _frozen:
		return
	_t += delta
	# Safety net: joints and shoves can still throw a light limb around; never let a body spin faster than a flung limb could.
	for b in bodies:
		if b.angular_velocity.length_squared() > MAX_SPIN * MAX_SPIN:
			b.angular_velocity = b.angular_velocity.normalized() * MAX_SPIN
	if _t >= SETTLE_AFTER:
		retire()
		return
	if _t > 0.6:
		var asleep := true
		for b in bodies:
			if not b.sleeping and (b.linear_velocity.length() > 0.12 or b.angular_velocity.length() > 0.4):
				asleep = false
				break
		if asleep:
			retire()


## Stops the simulation where it lies (the pose stays until the model dissolves).
func retire() -> void:
	if _frozen:
		return
	_frozen = true
	for b in bodies:
		if is_instance_valid(b):
			b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			b.freeze = true
	live.erase(self)


## Takes the physics bodies down in a safe order (joints, bodies, then the static world) when the ragdoll leaves the tree,
## whether it was freed or the game is closing.
func _exit_tree() -> void:
	live.erase(self)
	for c in get_children():
		if c is Joint3D:
			c.free()
	for b in bodies:
		if is_instance_valid(b):
			b.free()
	bodies.clear()
	for c in get_children():
		if c is StaticBody3D:
			c.free()
