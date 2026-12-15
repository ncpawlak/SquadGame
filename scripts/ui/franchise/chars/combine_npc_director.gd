class_name CombineNpcDirector
extends Node
## Plays a CombineNpcSchedule (the clip picker for Combine Center NPCs) on a GltfSoldierModel or a SoldierActor: each
## cue cross-fades in through GltfSoldierModel.direct_clip, the rifle hidden for the unarmed roles. Attach one with
## attach(soldier, role, seed), or build a soldier on a facility anchor (a Marker3D with a "role" meta) with for_anchor.
## Player events go through notify(): player_good_rep, player_bad_rep, player_at_table (true / false).
## While a cue walks (OPFOR limp_walk) a bare model is moved forward (-Z) by the cue's speed; an actor is the caller's
## to move.

signal cue_started(cue: Dictionary)

const WALK_CLIP := &"walk_unarmed"

var role: StringName
var schedule: CombineNpcSchedule
## Walking (set_walking): the walk loop plays and the schedule waits.
var walking := false
## Manual: _process does nothing and the owner calls step(dt) (driven models, tools, tests).
var manual := false
var model: GltfSoldierModel
var _body: Node3D
var _walks := false
var _walk_natural := 0.0


## Directs `target` (a GltfSoldierModel, or a SoldierActor wearing one) as `role_id` with random numbers from `seed_value`.
## The first clip starts on the first step (so the model's own _ready can't restart it).
static func attach(target: Node3D, role_id: StringName, seed_value: int) -> CombineNpcDirector:
	var actor := target as SoldierActor
	var m := target as GltfSoldierModel
	if actor != null:
		m = actor.model as GltfSoldierModel
		actor.directed = true
	if m == null:
		push_error("CombineNpcDirector needs a GltfSoldierModel")
		return null
	var d := CombineNpcDirector.new()
	d.name = "NpcDirector"
	d.role = role_id
	d.model = m
	d._body = target
	d._walks = actor == null
	d.schedule = CombineNpcSchedule.new(role_id, seed_value, clip_table(m.animation_player()))
	pin_in_place(m.animation_player())
	m.set_directed(CombineNpcSchedule.is_armed(role_id))
	target.add_child(d)
	return d


## A soldier for a facility NPC anchor: an unarmed GltfSoldierModel added under `anchor`, directed by its "role" meta
## (a CombineNpcSchedule.ROLE_IDS id) and seeded by `seed_value`, or by the anchor's name when it is -1.
static func for_anchor(anchor: Node3D, seed_value := -1) -> GltfSoldierModel:
	var role_id := StringName(anchor.get_meta("role", "waiting_prospect"))
	var m := GltfSoldierModel.new()
	anchor.add_child(m)
	attach(m, role_id, seed_value if seed_value >= 0 else String(anchor.name).hash())
	return m


## clip -> [length s, loops] for every clip in `anim`'s library.
static func clip_table(anim: AnimationPlayer) -> Dictionary:
	var out := {}
	for n in anim.get_animation_list():
		var a := anim.get_animation(n)
		out[StringName(n)] = [a.length, a.loop_mode != Animation.LOOP_NONE]
	return out


## Makes CombineNpcSchedule.IN_PLACE_CLIPS in-place: their hips keep the first key's ground (x, z) all clip long, so
## the gestures stay but the root no longer paces off the anchor (the Range RO's goalkeeper-directing clips walk the
## hips up to 3.2 m forward and back). Edits the shared library once; idempotent.
static func pin_in_place(anim: AnimationPlayer) -> void:
	for c in CombineNpcSchedule.IN_PLACE_CLIPS:
		var a := anim.get_animation(c) if anim.has_animation(c) else null
		if a == null:
			continue
		for i in a.get_track_count():
			if a.track_get_type(i) != Animation.TYPE_POSITION_3D or not String(a.track_get_path(i)).ends_with("Hips"):
				continue
			if a.track_get_key_count(i) == 0:
				continue
			var at: Vector3 = a.track_get_key_value(i, 0)
			for k in a.track_get_key_count(i):
				var v: Vector3 = a.track_get_key_value(i, k)
				a.track_set_key_value(i, k, Vector3(at.x, v.y, at.z))


func _process(delta: float) -> void:
	if not manual:
		step(delta)


## Advances the schedule by `dt` and starts the cue that begins now, if any. While walking (set_walking) the schedule
## waits and the walk loop plays on.
func step(dt: float) -> void:
	if walking:
		return
	var cue := schedule.advance(dt)
	if not cue.is_empty():
		model.direct_clip(cue["clip"], cue["blend"], cue["rate"], cue["at"])
		cue_started.emit(cue)
	var speed: float = schedule.current().get("move", 0.0)
	if _walks and speed > 0.0:
		_body.translate_object_local(Vector3(0, 0, -speed * dt))


## Tells this NPC what the player did (see CombineNpcSchedule.notify); the reaction starts at once.
func notify(event: StringName, active := true) -> bool:
	var changed := schedule.notify(event, active)
	if changed:
		step(0.0)
	return changed


## The clip playing now.
func current_clip() -> StringName:
	if walking:
		return WALK_CLIP
	return schedule.current().get("clip", &"")


## Walks (WALK_CLIP from a random point of it; the owner moves the body) or stops: a stop drops the schedule's cue so
## a fresh idle starts at once, desynced. Used by CombineNpcCrowd for the concourse minglers. `speed` (m/s, the body's
## ground speed; < 0 leaves it) sets the walk's rate so the stride keeps pace and the planted foot stays put.
func set_walking(on: bool, speed := -1.0) -> void:
	if on != walking:
		walking = on
		if on:
			model.direct_clip(WALK_CLIP, CombineNpcSchedule.BLEND, 1.0, schedule.random_offset(WALK_CLIP))
		else:
			schedule.interrupt()
			step(0.0)
	if walking and speed >= 0.0:
		model.animation_player().speed_scale = walk_rate(speed)


## The WALK_CLIP rate whose stride matches `speed` m/s on this model (its scale included).
func walk_rate(speed: float) -> float:
	if _walk_natural <= 0.0:
		var a := model.animation_player().get_animation(WALK_CLIP)
		_walk_natural = GltfSoldierModel.stride_speed(a, model.skeleton()) * model.scale.x if a != null else 1.0
	return clampf(speed / maxf(_walk_natural, 0.01), GltfSoldierModel.RATE_MIN, GltfSoldierModel.RATE_MAX)
