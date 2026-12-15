class_name CombineNpcSchedule
extends RefCounted
## The clip schedule of one Combine Center NPC (prospects, scouts, range officers, OPFOR out): pure logic with no nodes,
## seeded, so the same role, seed, time steps and events give the same clips. CombineNpcDirector plays it on a soldier.
##
## A role (ROLES) has weighted **activities** (chains of steps played back to back, e.g. pushup_in, pushup xN,
## pushup_out), weighted **beats** (short chains such as a nod) every GAP seconds, an optional **intro** played once,
## **events** (one-off reactions to the player: player_good_rep, player_bad_rep) and **modes** (activities that replace
## the pool while an event is on, e.g. player_at_table). A role may add **solo_beats**, played instead of its beats while
## the NPC stands alone (set_grouped false). A step:
##   c     clip, or an Array of clips picked at random
##   n     plays (int or [min, max]); a loop clip plays as one cue of n lengths, a one-shot as n restarts
##   hold  [min, max] seconds of a loop clip, starting at a random point of it
##   rate  playback rate; negative plays it backwards from its end (situp_out reversed = sitting down)
##   bl    blend into it (default BLEND; POSE_BLEND for a kneel or lean)
##   beats true: a standing hold a beat or event reaction may cut into (it resumes afterwards)
##   move  m/s the body walks forward while it plays (limp_walk)
## Beats and reactions only start from a `beats` hold or between two activities, which always start and end standing.

const GAP := Vector2(4.0, 10.0)
const BLEND := 0.3
const POSE_BLEND := 0.6
const REPEAT_BLEND := 0.08
const MIN_HOLD := 1.5    # a beat never cuts a hold with less than this left
const FALLBACK := &"breathing_idle"

const ROLE_IDS: Array[StringName] = [&"warmup_prospect", &"waiting_prospect", &"standing_scout", &"seated_scout",
		&"range_officer", &"opfor_out", &"booth_shooter", &"mingling_prospect", &"seated_prospect", &"lab_prospect",
		&"house_instructor"]
const EVENTS: Array[StringName] = [&"player_good_rep", &"player_bad_rep", &"player_at_table", &"table_laugh",
		&"lab_kneel", &"player_in_lab"]

const ROLES := {
	&"warmup_prospect": {
		"activities": [
			{"w": 3.0, "chain": [{"c": "jog_circle", "n": [2, 3]}]},
			{"w": 2.0, "chain": [{"c": "jumping_jacks", "n": [6, 12]}]},
			{"w": 2.0, "chain": [{"c": "air_squat", "n": [5, 9]}]},
			{"w": 2.0, "chain": [{"c": "pushup_in"}, {"c": "pushup", "n": [4, 8]}, {"c": "pushup_out"}]},
			{"w": 2.0, "chain": [{"c": "situp_out", "rate": -1.0}, {"c": "situp", "n": [4, 8]}, {"c": "situp_out"}]},
			{"w": 2.0, "chain": [{"c": "standby_neck_stretch"}, {"c": "standby_arm_stretch"},
					{"c": "standby_shoulder_rub"}]},
		],
		"beats": [
			{"w": 3.0, "chain": [{"c": "winded", "hold": [3.0, 6.0]}]},
			{"w": 2.0, "chain": [{"c": "situp_out", "rate": -1.0}, {"c": ["sit_floor_a", "sit_floor_b"], "hold": [6.0, 12.0]},
					{"c": "situp_out"}]},
			{"w": 1.0, "chain": [{"c": ["lean_wall_a", "lean_wall_b"], "hold": [4.0, 8.0], "bl": POSE_BLEND}]},
			{"w": 1.0, "chain": [{"c": ["standby_look_around", "standby_bored"]}]},
		],
	},
	&"waiting_prospect": {
		"activities": [
			{"w": 4.0, "chain": [{"c": "breathing_idle", "hold": [8.0, 20.0], "beats": true}]},
			{"w": 2.0, "chain": [{"c": "take_knee", "hold": [10.0, 25.0], "bl": POSE_BLEND}]},
			{"w": 2.0, "chain": [{"c": ["lean_wall_a", "lean_wall_b"], "hold": [8.0, 20.0], "bl": POSE_BLEND}]},
		],
		"beats": [
			{"w": 3.0, "chain": [{"c": "nod"}]},
			{"w": 2.0, "chain": [{"c": "shrug"}]},
			{"w": 3.0, "chain": [{"c": "explain"}]},
		],
		"events": {
			&"player_good_rep": [{"w": 1.0, "chain": [{"c": "cheer_clap", "n": [2, 3]}]}],
			&"player_bad_rep": [{"w": 1.0, "chain": [{"c": "shrug"}]}],
		},
	},
	&"standing_scout": {
		"activities": [{"w": 1.0, "chain": [{"c": "scout_tablet", "hold": [15.0, 40.0], "beats": true}]}],
		"beats": [
			{"w": 3.0, "chain": [{"c": "nod"}]},
			{"w": 2.0, "chain": [{"c": "head_no"}]},
			{"w": 2.0, "chain": [{"c": "shrug"}]},
			{"w": 2.0, "chain": [{"c": "point"}]},
			{"w": 1.0, "chain": [{"c": "cheer_clap", "n": 2}]},
		],
		"events": {
			&"player_good_rep": [{"w": 2.0, "chain": [{"c": "nod"}]}, {"w": 1.0, "chain": [{"c": "cheer_clap", "n": [2, 3]}]}],
			&"player_bad_rep": [{"w": 1.0, "chain": [{"c": "head_no"}]}, {"w": 1.0, "chain": [{"c": "shrug"}]}],
		},
	},
	# Now and then (about one activity in four, never twice running) a scout laughs in his chair (sit_laugh: same
	# hips as the seated clips, so it blends in place).
	&"seated_scout": {
		"activities": [
			{"w": 2.0, "chain": [{"c": "scout_write_seated", "hold": [20.0, 60.0]}]},
			{"w": 2.0, "chain": [{"c": "scout_write_seated", "hold": [15.0, 40.0]}]},
			{"w": 1.0, "chain": [{"c": "scout_write_seated", "hold": [8.0, 20.0]}, {"c": "sit_laugh"}]},
		],
		"modes": {
			&"player_at_table": [{"w": 1.0, "chain": [{"c": "scout_talk_seated", "hold": [20.0, 40.0]}]}],
		},
	},
	&"range_officer": {
		"activities": [
			{"w": 1.0, "chain": [{"c": "ro_directing_a", "hold": [10.0, 25.0], "beats": true}]},
			{"w": 1.0, "chain": [{"c": "ro_directing_b", "hold": [10.0, 25.0], "beats": true}]},
		],
		"beats": [
			{"w": 2.0, "chain": [{"c": "explain"}]},
			{"w": 1.0, "chain": [{"c": "point"}]},
		],
		"events": {
			&"player_good_rep": [{"w": 1.0, "chain": [{"c": "point"}]}],
			&"player_bad_rep": [{"w": 1.0, "chain": [{"c": "explain"}]}],
		},
	},
	&"opfor_out": {
		"intro": [{"c": "out_wave", "n": 1}, {"c": "limp_walk", "hold": [4.0, 6.0], "move": 1.25}],
		"activities": [
			{"w": 1.0, "chain": [{"c": "out_idle_a", "hold": [10.0, 20.0], "bl": POSE_BLEND}]},
			{"w": 1.0, "chain": [{"c": "out_idle_b", "hold": [10.0, 20.0], "bl": POSE_BLEND}]},
		],
	},
	# A prospect in a Range booth beside the player: aims downrange, now and then reloads. Armed (is_armed).
	&"booth_shooter": {
		"activities": [
			{"w": 3.0, "chain": [{"c": "idle_aiming", "hold": [6.0, 14.0], "beats": true}]},
			{"w": 1.0, "chain": [{"c": "rifle_idle", "hold": [3.0, 6.0], "beats": true}]},
		],
		"beats": [
			{"w": 2.0, "chain": [{"c": "reload"}]},
		],
	},
	# A prospect working the Weapons Lab drill on its own (armed): aims and reloads at the bay or the bench; at the
	# steel he kneels behind the barricade (lab_kneel). When the player starts his rep they clear off and watch with the
	# rifle lowered (player_in_lab, the last mode set wins).
	&"lab_prospect": {
		"activities": [
			{"w": 3.0, "chain": [{"c": "idle_aiming", "hold": [6.0, 14.0], "beats": true}]},
			{"w": 1.0, "chain": [{"c": "rifle_idle", "hold": [3.0, 6.0], "beats": true}]},
		],
		"beats": [
			{"w": 2.0, "chain": [{"c": "reload"}]},
		],
		"modes": {
			&"lab_kneel": [{"w": 1.0, "chain": [{"c": "crouch_aiming", "hold": [10.0, 20.0], "bl": POSE_BLEND}]}],
			&"player_in_lab": [{"w": 1.0, "chain": [{"c": "rifle_idle", "hold": [10.0, 20.0]}]}],
		},
	},
	# A recruit milling about the concourse between drills (CombineMingle walks him and groups him; the director plays
	# walk_unarmed while he walks). In a group (set_grouped) he chats: agrees, disagrees and reacts ("beats"); standing
	# alone he only shifts his weight and looks about ("solo_beats").
	&"mingling_prospect": {
		"gap": Vector2(2.5, 6.0),
		"activities": [
			{"w": 4.0, "chain": [{"c": "breathing_idle", "hold": [6.0, 14.0], "beats": true}]},
			{"w": 2.0, "chain": [{"c": "weight_shift", "hold": [5.0, 12.0], "beats": true}]},
			{"w": 1.0, "chain": [{"c": "standby_look_around"}]},
			{"w": 1.0, "chain": [{"c": "standby_bored"}]},
			{"w": 1.0, "chain": [{"c": "standby_shoulder_rub"}]},
			{"w": 1.0, "chain": [{"c": "standby_neck_stretch"}]},
		],
		"beats": [
			{"w": 4.0, "chain": [{"c": ["nod", "nod_yes", "nod_long", "nod_hard", "acknowledge"]}]},
			{"w": 3.0, "chain": [{"c": ["head_no", "head_no_b", "head_no_annoyed", "head_no_thoughtful"]}]},
			{"w": 1.0, "chain": [{"c": "nod_sarcastic"}]},
			{"w": 2.0, "chain": [{"c": "shrug"}]},
			{"w": 3.0, "chain": [{"c": ["explain", "happy_gesture"]}]},
			{"w": 1.0, "chain": [{"c": "point"}]},
			{"w": 1.0, "chain": [{"c": "dismiss"}]},
			{"w": 1.0, "chain": [{"c": "cocky"}]},
			{"w": 0.5, "chain": [{"c": "angry_gesture"}]},
			{"w": 1.5, "chain": [{"c": "laugh"}]},
			{"w": 0.5, "chain": [{"c": "cheer_clap", "n": 2}]},
		],
		"solo_beats": [
			{"w": 3.0, "chain": [{"c": "look_away"}]},
			{"w": 3.0, "chain": [{"c": "weight_shift", "hold": [3.0, 6.0]}]},
			{"w": 2.0, "chain": [{"c": "standby_look_around"}]},
			{"w": 1.0, "chain": [{"c": "relieved_sigh"}]},
		],
		"events": {
			&"player_good_rep": [{"w": 1.0, "chain": [{"c": "cheer_clap", "n": [2, 3]}]}],
			&"player_bad_rep": [{"w": 1.0, "chain": [{"c": "head_no"}]}, {"w": 1.0, "chain": [{"c": "shrug"}]}],
		},
	},
	# A recruit sitting on a concourse bench or at a table (seat at CombineStations.SEAT_HEIGHT like the scouts' chairs).
	# He talks or fills in his forms; CombineNpcCrowd hands the laugh (table_laugh) to one member of his table at a time.
	&"seated_prospect": {
		"activities": [
			{"w": 3.0, "chain": [{"c": "scout_talk_seated", "hold": [8.0, 20.0], "beats": true}]},
			{"w": 1.0, "chain": [{"c": "scout_write_seated", "hold": [8.0, 20.0], "beats": true}]},
		],
		"events": {
			&"table_laugh": [{"w": 1.0, "chain": [{"c": "sit_laugh"}]}],
		},
	},
	# A Shoot House instructor: stands on his spot out of the firing lanes and only gestures (no directing loops: even
	# pinned in place, their pacing steps read as walking into a room's lanes).
	&"house_instructor": {
		"activities": [{"w": 1.0, "chain": [{"c": "breathing_idle", "hold": [8.0, 20.0], "beats": true}]}],
		"beats": [
			{"w": 2.0, "chain": [{"c": "explain"}]},
			{"w": 1.0, "chain": [{"c": "point"}]},
			{"w": 1.0, "chain": [{"c": "nod"}]},
		],
		"events": {
			&"player_good_rep": [{"w": 1.0, "chain": [{"c": "nod"}]}],
			&"player_bad_rep": [{"w": 1.0, "chain": [{"c": "explain"}]}],
		},
	},
}
## Roles that carry the rifle (the rest walk with it hidden).
const ARMED_ROLES: Array[StringName] = [&"booth_shooter", &"lab_prospect"]
## Clips whose hips walk off the spot, played in place (CombineNpcDirector.pin_in_place): the RO's directing loops.
const IN_PLACE_CLIPS: Array[StringName] = [&"ro_directing_a", &"ro_directing_b"]

var role: StringName
var _def: Dictionary
var _clips: Dictionary          # clip -> [length s, loops]
var _rng := RandomNumberGenerator.new()
var _queue: Array[Dictionary] = []
var _cue := {}
var _left := 0.0
var _beat_in := 0.0
var _intro_done := false
var _modes: Array[StringName] = []
var _last := {}                 # pool key -> index of the chain picked last time (never twice running)
var _first := true
var grouped := false         # standing with others: the role's "beats"; alone, its "solo_beats" if it has them
## func(clip) -> bool: the clip fits where the NPC stands (its floor footprint clear, a wall behind a lean). Chains
## with a step that doesn't fit are never picked.
var placement: Callable
## func(clip) -> bool: an NPC close by is playing the clip already; picked only when nothing else fits.
var taken: Callable
var _last_clip := &""


## `clips` maps each clip name to [length in seconds, loops] (CombineNpcDirector.clip_table reads it off a model).
func _init(role_id: StringName, seed_value: int, clips: Dictionary) -> void:
	role = role_id if ROLES.has(role_id) else &"waiting_prospect"
	_def = ROLES[role]
	_clips = clips
	_rng.seed = seed_value
	_beat_in = _roll(_gap())


static func is_role(role_id: StringName) -> bool:
	return ROLES.has(role_id)


## Combine NPCs walk the concourse and the stations with the rifle hidden; only the Range booth shooters and the Lab
## prospects carry one.
static func is_armed(role_id: StringName) -> bool:
	return role_id in ARMED_ROLES


## Every clip `role_id` can play.
static func clips_of(role_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for chain in chains_of(role_id):
		for s in chain:
			for c in (s["c"] if s["c"] is Array else [s["c"]]):
				if not out.has(StringName(c)):
					out.append(StringName(c))
	return out


## Every chain of `role_id`: intro, activities, beats, event reactions and modes.
static func chains_of(role_id: StringName) -> Array:
	var d: Dictionary = ROLES.get(role_id, {})
	var out := []
	if d.has("intro"):
		out.append(d["intro"])
	for key in ["activities", "beats", "solo_beats"]:
		for e in d.get(key, []):
			out.append(e["chain"])
	for key in ["events", "modes"]:
		for ev in d.get(key, {}):
			for e in d[key][ev]:
				out.append(e["chain"])
	return out


## The cue playing now: {clip, dur, rate, at, blend, move, beats, beat}.
func current() -> Dictionary:
	return _cue


## Seconds left of the current cue.
func time_left() -> float:
	return _left


func is_active(event: StringName) -> bool:
	return _modes.has(event)


## Steps the schedule by `dt` seconds; returns the cue that starts now ({} when the current one carries on). The first
## call (dt 0 is fine) returns the first cue.
func advance(dt: float) -> Dictionary:
	if _def.has("beats"):
		_beat_in -= dt
	_left -= dt
	if _beat_in <= 0.0 and _def.has("beats") and _modes.is_empty() and _cue.get("beats", false) and _left > MIN_HOLD:
		_cut_in(_pick(_beat_pool(), _beat_key()))
	var started := {}
	while _left <= 0.0:
		_cue = _next()
		_left += _cue["dur"]
		started = _cue
	return started


## The player did something: a one-off event (player_good_rep, player_bad_rep) plays the role's reaction if he is in a
## standing hold; a mode event (player_at_table) switches the pool while `active`. True when the schedule changed.
func notify(event: StringName, active := true) -> bool:
	var modes: Dictionary = _def.get("modes", {})
	if modes.has(event):
		if active == _modes.has(event):
			return false
		if active:
			_modes.append(event)
		else:
			_modes.erase(event)
		_queue.clear()
		_left = 0.0
		return true
	var events: Dictionary = _def.get("events", {})
	if not active or not events.has(event) or not _cue.get("beats", false) or not _modes.is_empty():
		return false
	_cut_in(_pick(events[event], "event:" + event))
	return true


## Drops the cue playing and the queued ones: the next advance starts a fresh activity at a random point of it (desynced
## like the first), e.g. when a walking mingler stops.
func interrupt() -> void:
	_queue.clear()
	_left = 0.0
	_first = true
	_cue = {}


## A random start point of `clip` (s), from this schedule's numbers.
func random_offset(clip: StringName) -> float:
	return _offset(clip) if _clips.has(clip) else 0.0


## In a group (chat beats) or standing alone (the role's "solo_beats", when it has them).
func set_grouped(on: bool) -> void:
	grouped = on


func _beat_key() -> String:
	return "solo_beats" if not grouped and _def.has("solo_beats") else "beats"


func _beat_pool() -> Array:
	return _def[_beat_key()]


## Seconds between beats: the role's "gap" or GAP.
func _gap() -> Vector2:
	return _def.get("gap", GAP)


## Plays `chain` now and then the rest of the current hold.
func _cut_in(chain: Array) -> void:
	var rest := _cue.duplicate()
	rest["dur"] = _left
	rest["at"] = _offset(rest["clip"])
	rest["blend"] = BLEND
	_queue.push_front(rest)
	var cues := _expand(chain, true)
	for i in range(cues.size() - 1, -1, -1):
		_queue.push_front(cues[i])
	_left = 0.0
	if _def.has("beats"):
		_beat_in = _roll(_gap())    # no random beat straight after a reaction either


func _next() -> Dictionary:
	if _queue.is_empty():
		_refill()
	if _queue.is_empty():
		_queue.append({"clip": FALLBACK, "dur": 2.0, "rate": 1.0, "at": 0.0, "blend": BLEND, "move": 0.0,
				"beats": false, "beat": false})
	var c: Dictionary = _queue.pop_front()
	_last_clip = c["clip"]
	if _first:
		_first = false
		if c["at"] == 0.0:    # desync: a group never starts in step
			if _loops(c["clip"]):
				c["at"] = _offset(c["clip"])
			else:
				var skip: float = _rng.randf() * 0.8 * c["dur"]
				var length: float = _clips[c["clip"]][0]
				c["at"] = skip * c["rate"] if c["rate"] > 0.0 else length - skip * absf(c["rate"])
				c["dur"] -= skip
	return c


func _refill() -> void:
	if not _intro_done:
		_intro_done = true
		if _def.has("intro"):
			_queue.append_array(_expand(_def["intro"], false))
			return
	if not _modes.is_empty():
		var ev: StringName = _modes[_modes.size() - 1]
		_queue.append_array(_expand(_pick(_def["modes"][ev], "mode:" + ev), false))
		return
	if _def.has("beats") and _beat_in <= 0.0:
		_beat_in = _roll(_gap())
		_queue.append_array(_expand(_pick(_beat_pool(), _beat_key()), true))
		return
	_queue.append_array(_expand(_pick(_def["activities"], "activities"), false))


## A weighted chain from `pool`, never the one picked last time from the same pool. Chains with a step `placement`
## rules out are never picked (none left: an empty chain, so the FALLBACK idle plays); of the rest, ones that would
## copy a neighbour (`taken`) or repeat the clip just played are only picked when nothing else is left.
func _pick(pool: Array, key: String) -> Array:
	var last: int = _last.get(key, -1) if pool.size() > 1 else -1
	var fits: Array[int] = []
	var fresh: Array[int] = []
	for i in pool.size():
		if i == last or not _chain_ok(pool[i]["chain"], false):
			continue
		fits.append(i)
		if _chain_ok(pool[i]["chain"], true):
			fresh.append(i)
	var cands := fresh if not fresh.is_empty() else fits
	if cands.is_empty():
		return []
	var total := 0.0
	for i in cands:
		total += float(pool[i]["w"])
	var r := _rng.randf() * total
	var pick := cands[0]
	for i in cands:
		pick = i
		r -= float(pool[i]["w"])
		if r < 0.0:
			break
	_last[key] = pick
	return pool[pick]["chain"]


## Every step of `chain` has a clip that fits here (and with `fresh`, one no neighbour plays and, for the first step,
## not the clip just played).
func _chain_ok(chain: Array, fresh: bool) -> bool:
	for k in chain.size():
		if not _variants(chain[k]).any(func(c: StringName) -> bool: return _fits(c, fresh, k == 0)):
			return false
	return true


func _fits(clip: StringName, fresh: bool, first: bool) -> bool:
	if not _clips.has(clip):
		return not fresh    # missing clips are skipped (with a warning) by _expand
	if placement.is_valid() and not placement.call(clip):
		return false
	if fresh and ((first and clip == _last_clip) or (taken.is_valid() and taken.call(clip))):
		return false
	return true


func _variants(s: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	var c: Variant = s["c"]
	for v in (c if c is Array else [c]):
		out.append(StringName(v))
	return out


func _expand(chain: Array, beat: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in chain.size():
		var s: Dictionary = chain[k]
		var vs := _variants(s)
		if vs.size() > 1:
			var ok := vs.filter(func(c: StringName) -> bool: return _fits(c, true, k == 0))
			if ok.is_empty():
				ok = vs.filter(func(c: StringName) -> bool: return _fits(c, false, k == 0))
			vs.assign(ok if not ok.is_empty() else vs)
		var clip: StringName = vs[_rng.randi_range(0, vs.size() - 1)]
		if not _clips.has(clip):
			push_warning("CombineNpcSchedule: no clip %s" % clip)
			continue
		var length: float = _clips[clip][0]
		var rate: float = s.get("rate", 1.0)
		var cue := {"clip": clip, "rate": rate, "at": 0.0, "blend": s.get("bl", BLEND), "move": s.get("move", 0.0),
				"beats": s.get("beats", false), "beat": beat}
		if s.has("hold"):
			cue["dur"] = _roll(s["hold"])
			cue["at"] = _offset(clip)
			out.append(cue)
			continue
		var n := _count(s.get("n", 1))
		if _loops(clip):
			cue["dur"] = n * length / absf(rate)
			out.append(cue)
			continue
		for r in n:
			var e := cue.duplicate()
			e["dur"] = length / absf(rate)
			if r > 0:
				e["blend"] = REPEAT_BLEND
			out.append(e)
	return out

func _loops(clip: StringName) -> bool:
	return _clips.has(clip) and bool(_clips[clip][1])


func _offset(clip: StringName) -> float:
	return _rng.randf() * float(_clips[clip][0]) if _loops(clip) else 0.0


func _roll(range_v: Variant) -> float:
	var r: Variant = range_v
	if r is Vector2:
		return _rng.randf_range(r.x, r.y)
	return _rng.randf_range(float(r[0]), float(r[1]))


func _count(n: Variant) -> int:
	if n is Array:
		return _rng.randi_range(int(n[0]), int(n[1]))
	return int(n)
