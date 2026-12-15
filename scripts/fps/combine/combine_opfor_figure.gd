class_name CombineOpforFigure
extends Node3D
## How one Hill OPFOR (CombineOpfor) looks in the world: a SoldierActor on the base body in the OPFOR kit (combat shirt,
## plate carrier, multicam, a red helmet cover and red armbands on both arms so they read at 40 m), fed a snapshot from
## the bot every SNAP_SECS, plus a hit capsule the recruit's rifle can hit (group "damageable": take_damage forwards to
## `hit`). Crouched behind cover the capsule drops to cover height, so the plywood (which carries a bullet stop on the
## soldiers' layer) takes the rounds. The node itself sits at the ground height under him (the actor works on a flat
## floor); the actor and capsule carry his x / z.

signal hit(id: int, amount: float, headshot: bool)

const SNAP_SECS := 0.1
const KIT_MAIN := Color(0.3, 0.33, 0.24)
const KIT_TRIM := Color(0.75, 0.08, 0.06)
const RED := Color(0.78, 0.07, 0.05)
const GEAR := ["shirt_combat_torso", "shirt_combat_sleeve_long_L", "shirt_combat_sleeve_long_R", "pants_multicam",
		"boots_coyote", "vest_plate_carrier", "helmet_fast", "glove_tactical_L", "glove_tactical_R"]
const HEADS := ["head_h2", "head_h3", "head_h5", "head_h6", "head_h8"]
const CAPSULE_R := 0.38
const STAND_H := 1.85
const CROUCH_H := 0.95
## Armbands round both upper arms: bone-local offset along the bone, radius and height (metres, before the body scale).
const BAND_AT := 0.13
const BAND_R := 0.088
const BAND_H := 0.1

var id := -1
var actor: SoldierActor
var target: StaticBody3D
## The bot this figure last showed (its `alive` is the kill truth for the hit marker).
var bot: CombineOpfor
var _shape: CapsuleShape3D
var _cs: CollisionShape3D
var _snap_t := 0.0
var _last := Vector2.INF
var _was_alive := true
var _fired_t := 0.0
var _hit_t := 0.0


## A figure for OPFOR `p_id` standing at `at` (world x / z).
func _init(p_id := -1, at := Vector2.ZERO) -> void:
	id = p_id
	name = "Opfor%d" % p_id
	var was_base := GltfSoldierModel.base_body
	var was_loadout := GltfSoldierModel.default_loadout
	GltfSoldierModel.base_body = true
	GltfSoldierModel.default_loadout = null
	actor = SoldierActor.new()
	GltfSoldierModel.base_body = was_base
	GltfSoldierModel.default_loadout = was_loadout
	actor.name = "Actor"
	actor.show_ring = false
	actor.show_nameplate = false
	actor.ground_fx = false
	actor.ragdoll_fx = false
	actor.tick_seconds = SNAP_SECS
	actor.set_outfit(KIT_MAIN, KIT_TRIM)
	add_child(actor)
	var g := actor.model as GltfSoldierModel
	if g != null and g.is_base_body():
		g.set_loadout(SoldierLoadout.of(GEAR + [HEADS[absi(p_id) % HEADS.size()]]))
		_red_kit(g)
	actor.update_lod(Vector3.ZERO, 0)
	target = _Target.new()
	target.name = "HitBox"
	target.collision_layer = PilotBody.LAYER_SOLDIERS
	target.collision_mask = 0
	target.set(&"figure", self)
	_shape = CapsuleShape3D.new()
	_shape.radius = CAPSULE_R
	_shape.height = STAND_H
	_cs = CollisionShape3D.new()
	_cs.shape = _shape
	target.add_child(_cs)
	add_child(target)
	place(at)


## Snaps him to `at` without the walk in between.
func place(at: Vector2) -> void:
	actor.snap_to(at)
	_last = at
	_set_ground(at)
	_set_capsule(at, false)


## One frame: the bot `o` as it stands now and `player` (world), the recruit he fights.
func sync(o: CombineOpfor, player: Vector3, dt: float) -> void:
	bot = o
	_snap_t -= dt
	_fired_t = maxf(_fired_t - dt, 0.0)
	_hit_t = maxf(_hit_t - dt, 0.0)
	var low := o.crouched()
	_set_capsule(o.pos, low)
	# Always solid while he lives: ducked, the crouched capsule sits behind the plywood (its bullet stop takes the
	# rounds); flanked or seen from above he's exposed and takes them. (Switching it off in HIDE made him a ghost.)
	_cs.disabled = not o.alive
	if o.alive != _was_alive and not o.alive:
		actor.notify_kill(Vector2(player.x, player.z))
	if _snap_t > 0.0 and o.alive == _was_alive:
		_set_ground(Vector2(actor.position.x, actor.position.z))
		return
	_snap_t = SNAP_SECS
	_was_alive = o.alive
	var p2 := Vector2(player.x, player.z)
	var cover: Vector2 = o.spots[o.spot] if not o.spots.is_empty() else o.pos
	var posture := &"advancing"
	if o.state == CombineOpfor.State.HIDE:
		posture = &"ducked"
	elif o.state == CombineOpfor.State.PEEK:
		posture = &"peeking"
	elif o.state == CombineOpfor.State.MOVE:
		posture = &"bounding"
	var snap := {"pos": o.pos, "prev_pos": _last if _last.x < INF else o.pos, "alive": o.alive, "hp": o.hp,
		"posture": posture, "firing": _fired_t > 0.0, "threat_pos": p2, "hit_recently": _hit_t > 0.0,
		"aim_pos": p2 if o.state == CombineOpfor.State.PEEK else Vector2.INF,
		"target_pos": p2 if _fired_t > 0.0 else Vector2.INF}
	if o.state != CombineOpfor.State.MOVE and o.pos.distance_to(cover) < 2.0:
		snap["cover_rect"] = Rect2(cover - Vector2(0.8, 0.8), Vector2(1.6, 1.6))
		snap["cover_h"] = 1.0
	actor.push_snapshot(snap)
	_last = o.pos
	_set_ground(o.pos)


## Up and in the fight as last shown (dead figures lie where they fell).
func alive_shown() -> bool:
	return _was_alive


## He fired a round this step (the muzzle flash and the aim clip).
func fired() -> void:
	_fired_t = 0.25


## He took a round that didn't put him down (the flinch).
func flinch() -> void:
	_hit_t = 0.3


func _set_ground(p: Vector2) -> void:
	position.y = CombineStations.ground_height(p.x, p.y)


func _set_capsule(p: Vector2, low: bool) -> void:
	_shape.height = CROUCH_H if low else STAND_H
	target.position = Vector3(p.x, _shape.height * 0.5, p.y)


## The red helmet cover and the red armbands.
func _red_kit(g: GltfSoldierModel) -> void:
	var red := StandardMaterial3D.new()
	red.albedo_color = RED
	red.roughness = 0.85
	for mi in g.worn_instances():
		if String(mi.name).begins_with("helmet"):
			mi.material_override = red
	var skel := g.skeleton()
	if skel == null:
		return
	for side in ["Left", "Right"]:
		var bone := skel.find_bone("mixamorig_%sArm" % side)
		if bone < 0:
			continue
		var att := BoneAttachment3D.new()
		att.name = side + "Armband"
		att.bone_idx = bone
		skel.add_child(att)
		var band := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = BAND_R
		cm.bottom_radius = BAND_R
		cm.height = BAND_H
		cm.radial_segments = 12
		band.mesh = cm
		band.material_override = red
		# Bone-space metres: undo the rig's own scale (Mixamo rigs import at 0.01) so the band is BAND_R round.
		var s := 1.0
		var n: Node = skel
		while n != null and n != g:
			if n is Node3D:
				s *= (n as Node3D).scale.x
			n = n.get_parent()
		band.scale = Vector3.ONE / maxf(s, 0.0001)
		band.position = Vector3(0, BAND_AT, 0) * band.scale.y
		att.add_child(band)


## The hit capsule: the recruit's rifle finds it ("damageable") and its rounds go to the figure's `hit` signal.
class _Target:
	extends StaticBody3D
	var figure: CombineOpforFigure

	func _init() -> void:
		add_to_group(&"damageable")

	## Down once his bot is dead (the rifle reads this for the red kill marker; the hit resolves in the same call).
	func is_down() -> bool:
		return figure == null or (figure.bot != null and not figure.bot.alive)

	func take_damage(amount: float, info: Dictionary = {}) -> float:
		if figure == null:
			return 0.0
		var head := false
		var p: Variant = info.get("position", null)
		if p is Vector3:
			head = (p as Vector3).y - global_position.y > (figure._shape.height * 0.5 - 0.3)
		figure.hit.emit(figure.id, amount, head)
		return amount
