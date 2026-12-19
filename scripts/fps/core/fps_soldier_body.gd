class_name FpsSoldierBody
extends RefCounted
## What a career FPS soldier (FpsBot, FpsPlayer) is made of for the rounds: his bone hitboxes (HitboxRig), and the
## SoldierActor that poses (and for a bot draws) him in his team kit. His CharacterBody3D capsule only moves him
## (CombatLayers.BODY): no round sees it, the bones take them, so an elbow past a wall can be hit and a round over a
## crouched man misses. The first-person player's actor is `hidden`: never drawn, but posed every frame (his gait, his
## crouch, his rifle up) so his boxes ride its bones, as PLAY's PilotBody does. Without an actor (headless tests,
## `use_actor` off) the rig is the plain mannequin that follows his capsule.
## In the 3D arena a bot's actor also carries PLAY's overhead callsign and health bar (show_plates).
## The owner calls sync() every physics frame after he moved.

## Draw bots as SoldierActors (off: the old capsule meshes; the hitboxes stay).
static var use_actor := true

const KIT_A := {"main": Color(0.2, 0.36, 0.78), "trim": Color(0.9, 0.9, 0.95)}
const KIT_B := {"main": Color(0.72, 0.16, 0.12), "trim": Color(0.12, 0.12, 0.12)}
## The overhead plate hides when the camera is closer than this (PLAY's PILOT_PLATE_MIN_M).
const PLATE_MIN_M := 4.5

var unit: CharacterBody3D
var actor: SoldierActor
var rig: HitboxRig
## His actor is posed but never drawn (the first-person player).
var hidden := false
## The overhead callsign and health bar (show_plates).
var plates := false
var _plate_for: Soldier
var _hit := false


## `unit`'s body for `team`. `with_actor`: pose him (in `kit` {main, trim, base?}, wearing `soldier`'s look); `p_hidden`:
## without drawing him.
func _init(p_unit: CharacterBody3D, team: int, with_actor := false, kit := {}, soldier: Soldier = null,
		p_hidden := false) -> void:
	unit = p_unit
	hidden = p_hidden
	unit.collision_layer = CombatLayers.BODY
	unit.collision_mask = CombatLayers.WORLD_SOLID | CombatLayers.BODY | CombatLayers.MOVE_BLOCK
	if with_actor and use_actor:
		_make_actor(team, kit, soldier)
	rig = HitboxRig.new(unit, unit.get_instance_id(), team)
	var g := actor.model as GltfSoldierModel if actor != null else null
	rig.build(unit, g.skeleton() if g != null else null, SoldierActor.BODY_SCALE * (actor.scale.x if actor else 1.0))


func set_team(team: int) -> void:
	rig.team = team


## Everything his own rounds and sight lines must skip: his hitboxes and his capsule.
func exclude() -> Array[RID]:
	var out := rig.rids()
	out.append(unit.get_rid())
	return out


## The overhead callsign and health bar over him (the plate hides close to the camera and while he is down). The
## callsign follows whichever soldier the unit carries (a career bot changes hands between games).
func show_plates() -> void:
	if actor == null or hidden:
		return
	plates = true
	actor.show_health = true


## He took a round (the flinch on his model): `region` / `info` / `damage` (a live round's hit) pick the reaction
## (CombatReactions.react, as PLAY's); `killed` (that round put him down) starts the fall away from the shooter.
func notify_hit(region := &"", info := {}, damage := 0.0, killed := false) -> void:
	_hit = not killed
	if actor != null and region != &"":
		CombatReactions.react(actor, region, info, damage, killed)


## The rifle's muzzle on his posed model (INF without an actor).
func muzzle() -> Vector3:
	if actor == null or actor.model == null or not actor.is_inside_tree() or not actor.model.has_method(&"get_muzzle"):
		return Vector3.INF
	var m: Node3D = actor.model.get_muzzle()
	return m.global_position if m != null and m.is_inside_tree() else Vector3.INF


## One physics frame: his model onto him (looking at `look` world point; `low` crouched, `height` tall now) and his
## hitboxes onto his bones, on only while he is up. `extra` goes into the actor's snapshot (sprinting, look_yaw: the
## locomotion rules, SoldierActor).
func sync(alive: bool, low: bool, height: float, look: Vector3, firing := false, hp := 100.0, max_hp := 100.0,
		reloading := false, killer := Vector3.INF, head_kill := false, reload_secs := 0.0, extra := {}) -> void:
	if actor != null and unit.is_inside_tree():
		var gp := unit.global_position
		var p := Vector2(gp.x, gp.z)
		actor.position = gp
		var v := unit.velocity
		actor.drive_speed = Vector2(v.x, v.z).length() if alive else 0.0
		actor.drive_move = Vector3(v.x, 0.0, v.z)
		var aim := Vector2(look.x, look.z)
		if aim.distance_to(p) < 1.0:
			aim = p + Vector2(-sin(unit.rotation.y), -cos(unit.rotation.y)) * 20.0
		var eye := gp + Vector3(0, height - 0.15, 0)
		var pitch := atan2(look.y - eye.y, Vector2(look.x - eye.x, look.z - eye.z).length())
		if alive == false and killer.x < INF:
			actor.notify_kill(Vector2(killer.x, killer.z), head_kill)
		var snap := {"pos": p, "prev_pos": p, "hp": hp, "max_hp": max_hp, "alive": alive,
			"posture": &"ducked" if low else MatchEngine.POSTURE_ADVANCE, "reload_ticks": 1 if reloading else 0,
			"reload_secs": reload_secs if reloading else 0.0,
			"firing": firing and alive, "aim_pos": aim if alive else Vector2.INF, "aim_point": look if alive else Vector3.INF,
			"target_pos": aim if firing else Vector2.INF, "target_point": look if firing else Vector3.INF,
			"hit_recently": _hit and alive, "aim_pitch": pitch if alive else 0.0}
		if alive and not extra.is_empty():
			snap.merge(extra, true)
		actor.push_snapshot(snap)
		_hit = false
		if plates:
			_place_plate(alive)
	rig.sync(alive, height)


# The plate shows while he is up and the camera is not right on him (PLAY's rule).
func _place_plate(alive: bool) -> void:
	var s: Variant = unit.get("soldier")
	if s is Soldier and s != _plate_for:
		_plate_for = s
		actor.callsign = (s as Soldier).tag()
	var cam := unit.get_viewport().get_camera_3d()
	var on := alive and (cam == null or cam.global_position.distance_to(unit.global_position) > PLATE_MIN_M)
	if actor.show_nameplate != on:
		actor.show_nameplate = on


func free_body() -> void:
	rig.clear()
	if actor != null and is_instance_valid(actor):
		actor.queue_free()
	actor = null


func _make_actor(team: int, kit: Dictionary, soldier: Soldier) -> void:
	if kit.is_empty():
		kit = KIT_B if team == 1 else KIT_A
	var was_base := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	actor = SoldierActor.new()
	GltfSoldierModel.base_body = was_base
	actor.name = "Actor"
	actor.top_level = true
	actor.process_mode = Node.PROCESS_MODE_PAUSABLE   # a downed bot stops processing; his model still falls
	actor.scale = Vector3.ONE / SoldierActor.BODY_SCALE   # the model draws at BODY_SCALE: life size in the arena
	actor.show_ring = false
	actor.show_nameplate = false
	actor.ground_fx = false
	actor.ragdoll_fx = false
	actor.set_outfit(kit.get("main", Color.GRAY), kit.get("trim", Color.WHITE), kit.get("base", Color(0, 0, 0, 0)))
	if soldier != null:
		if soldier.look != null:
			actor.set_skin(Look.SKIN[soldier.look.skin])
		actor.set_look_soldier(soldier)
	actor.update_lod(Vector3.ZERO, 0)
	unit.add_child(actor)
	if hidden and actor.model != null:
		actor.model.visible = false