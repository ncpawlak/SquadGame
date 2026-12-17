class_name FpsSoldierBody
extends RefCounted
## What a career FPS soldier (FpsBot, FpsPlayer) is made of for the rounds: his bone hitboxes (HitboxRig), and for a bot
## the SoldierActor that draws him in his team kit. His CharacterBody3D capsule only moves him (CombatLayers.BODY): no
## round sees it, the bones take them, so an elbow past a wall can be hit and a round over a crouched man misses.
## Without an actor (the player, headless tests, `use_actor` off) the rig is the plain mannequin that follows his capsule.
## The owner calls sync() every physics frame after he moved.

## Draw bots as SoldierActors (off: the old capsule meshes; the hitboxes stay).
static var use_actor := true

const KIT_A := {"main": Color(0.2, 0.36, 0.78), "trim": Color(0.9, 0.9, 0.95)}
const KIT_B := {"main": Color(0.72, 0.16, 0.12), "trim": Color(0.12, 0.12, 0.12)}

var unit: CharacterBody3D
var actor: SoldierActor
var rig: HitboxRig
var _hit := false


## `unit`'s body for `team`. `with_actor`: draw him (in `kit` {main, trim, base?}, wearing `soldier`'s look).
func _init(p_unit: CharacterBody3D, team: int, with_actor := false, kit := {}, soldier: Soldier = null) -> void:
	unit = p_unit
	unit.collision_layer = CombatLayers.BODY
	unit.collision_mask = CombatLayers.WORLD_SOLID | CombatLayers.BODY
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


## He took a round (the flinch on his model).
func notify_hit() -> void:
	_hit = true


## One physics frame: his model onto him (looking at `look` world point; `low` crouched, `height` tall now) and his
## hitboxes onto his bones, on only while he is up.
func sync(alive: bool, low: bool, height: float, look: Vector3, firing := false, hp := 100.0, max_hp := 100.0,
		reloading := false, killer := Vector3.INF, head_kill := false, reload_secs := 0.0) -> void:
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
		actor.push_snapshot({"pos": p, "prev_pos": p, "hp": hp, "max_hp": max_hp, "alive": alive,
			"posture": &"ducked" if low else MatchEngine.POSTURE_ADVANCE, "reload_ticks": 1 if reloading else 0,
			"reload_secs": reload_secs if reloading else 0.0,
			"firing": firing and alive, "aim_pos": aim if alive else Vector2.INF, "aim_point": look if alive else Vector3.INF,
			"target_pos": aim if firing else Vector2.INF, "target_point": look if firing else Vector3.INF,
			"hit_recently": _hit and alive, "aim_pitch": pitch if alive else 0.0})
		_hit = false
	rig.sync(alive, height)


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
