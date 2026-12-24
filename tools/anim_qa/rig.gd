extends RefCounted
## Animation QA (tools/anim_qa): one soldier on a floor, stepped by hand one frame at a time, with each frame's pose read
## after the skeleton modifiers (LegLayer, FootPlant, AimPitch, RifleRig ...) - the pose the player sees, which headless
## tests that only read the clip never check. An AI soldier is a SoldierActor fed engine snapshots; the player is a
## PilotBody (its own actor) driven by script_input. Each frame becomes a sample (see _sample).

const DT := 1.0 / 60.0
## Bones sampled each frame, in world space and in the soldier's own frame (x right, y up, -z forward).
const BONES := ["Hips", "Spine", "Spine2", "Neck", "Head", "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand",
	"RightShoulder", "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase",
	"RightUpLeg", "RightLeg", "RightFoot", "RightToeBase"]

var root: Node
var actor: SoldierActor
var body: PilotBody
var model: GltfSoldierModel
var skel: Skeleton3D
var ap: AnimationPlayer
var floor_body: StaticBody3D
var t := 0.0
var frames: Array = []
## Set by the scenario each frame: what this frame should look like (phase name, aim target, expectations).
var context := {}
var _ids := PackedInt32Array()
var _grabbed: Variant = null
var _rest_len := {}


## An AI soldier (SoldierActor) standing at the origin facing -Z.
static func ai(p_root: Node) -> RefCounted:
	var r = load("res://tools/anim_qa/rig.gd").new()
	r.root = p_root
	r._floor()
	r.actor = SoldierActor.new()
	p_root.add_child(r.actor)
	r.actor.snap_to(Vector2.ZERO)
	r._wire()
	return r


## The player (PilotBody, standard drill ratings, dressed in his own base-body model) at the origin facing -Z.
static func player(p_root: Node) -> RefCounted:
	var r = load("res://tools/anim_qa/rig.gd").new()
	r.root = p_root
	r._floor()
	var b := PilotBody.new()
	b.capture_mouse = false
	b.self_driven = false
	var s := Soldier.new()
	s.stats = FpsDrill.standard_stats()
	b.setup(s)
	p_root.add_child(b)
	b.dress(null, Color(0.2, 0.3, 0.6), Color(0.1, 0.1, 0.1))
	b.spawn(Vector3.ZERO, 0.0)
	r.body = b
	r.actor = b.actor
	r._wire()
	return r


func _floor() -> void:
	floor_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	cs.shape = box
	cs.position.y = -0.5
	floor_body.add_child(cs)
	root.add_child(floor_body)


func _wire() -> void:
	actor.set_process(false)
	model = actor.model as GltfSoldierModel
	skel = model.skeleton()
	ap = model.animation_player()
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	skel.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for b in BONES:
		_ids.append(skel.find_bone("mixamorig_" + b))
	skel.skeleton_updated.connect(_on_updated)


func free_all() -> void:
	if body != null:
		body.queue_free()
	elif actor != null:
		actor.queue_free()
	floor_body.queue_free()


## One frame: the player's controller (if any), the actor, the clip, then the modifiers; returns the sample.
func step(dt := DT) -> Dictionary:
	t += dt
	if body != null:
		body.step(dt)
		body.drive_actor({"alive": not body.is_downed})
		body.place_camera()
	actor._process(dt)
	ap.advance(dt)
	_grabbed = null
	skel.advance(dt)
	if _grabbed == null:
		skel.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	if _grabbed == null:
		_on_updated()
	var s: Dictionary = _grabbed
	frames.append(s)
	return s


# Modifier output is only readable while the skeleton reports its update (it is discarded afterwards).
func _on_updated() -> void:
	if _grabbed != null:
		return
	_grabbed = _sample()


func _sample() -> Dictionary:
	var sx := skel.global_transform
	var own := actor.global_transform.affine_inverse()
	var world := PackedVector3Array()
	var local := PackedVector3Array()
	for id in _ids:
		var p := sx * skel.get_bone_global_pose(id).origin
		world.append(p)
		local.append(own * p)
	var rifle_xf: Transform3D = sx * model.rifle_node().transform
	var s := {"t": t, "clip": String(model.current_clip()), "state": String(actor.state), "world": world, "local": local,
		"yaw": actor.rotation.y, "pos": actor.global_position, "crouched": bool(model.get("_crouched")),
		"alive": bool(actor.get("_alive")), "muzzle": rifle_xf * model.get_muzzle().transform.origin,
		"barrel": (-rifle_xf.basis.x).normalized(), "rifle_visible": model.rifle_node().visible,
		"two_hand": model.rifle_rig().weights.x, "left_target": (rifle_xf * GltfSoldierModel._left_in_rifle).origin,
		"chest": _chest_frame(), "ctx": context.duplicate()}
	if body != null:
		s["reloading"] = body.weapon.reloading
		s["kneeling"] = body.kneeling
		s["sprinting"] = body.sprinting
	return s


## The chest ellipse GltfRifleRig keeps the elbows out of, in world space: [centre, right, up, forward].
func _chest_frame() -> Array:
	var sx := skel.global_transform
	var g := func(b: String) -> Vector3: return sx * skel.get_bone_global_pose(skel.find_bone("mixamorig_" + b)).origin
	var c: Vector3 = g.call("Spine2")
	var up: Vector3 = (g.call("Neck") - c).normalized()
	var right: Vector3 = g.call("RightArm") - g.call("LeftArm")
	right = (right - up * right.dot(up)).normalized()
	return [c, right, up, up.cross(right)]


## Bone index in BONES.
static func bi(name: String) -> int:
	return BONES.find(name)


## The world-space rest distance between two sampled bones (the limb segment's length), cached.
func rest_length(a: String, b: String) -> float:
	var k := a + ">" + b
	if not _rest_len.has(k):
		var pa := skel.get_bone_global_rest(skel.find_bone("mixamorig_" + a)).origin
		var pb := skel.get_bone_global_rest(skel.find_bone("mixamorig_" + b)).origin
		_rest_len[k] = pa.distance_to(pb) * skel.global_transform.basis.get_scale().x
	return _rest_len[k]
