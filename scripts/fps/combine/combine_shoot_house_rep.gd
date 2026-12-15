class_name CombineShootHouseRep
extends RefCounted
## Combine 2.0 Shoot House rep (station 5): the five rooms' seeded sequencer and scorer, no scene tree. The slice feeds it
## time (advance), room entries (enter_room), shots and target hits; it answers with events and the raw results for
## CombineScoring (rooms -> AWARENESS, buddy -> TEAMWORK, strobe -> COMPOSURE).
##   R1, R2  Awareness: 4 pop-ups (3 of the room's 4 spots + one behind him) stay up until shot; time, accuracy, spot.
##   R3      Lit colour: 3 rounds; one of the four wall signs lights, 6-8 colour-placarded pop-ups appear behind cover;
##           only the lit colour may be shot. Round 3 switches colour mid-wave. Right hits before the first wrong one
##           (the buddy scorer's order credit) and light-to-first-hit reaction.
##   R4      Composure: 12 pop-ups in pairs (two cycles of the six spots) that drop after R4_EXPOSE if not shot, under
##           strobes while the instructors fire sim rounds and near-miss bursts; scored against the R1-R2 baseline.
##   R5      Shoot / no-shoot: 2 waves of 4-5 targets stand edge-on, then turn showing a gun, a phone or empty hands.
##           A hit on an unarmed (or unturned) target costs NO_SHOOT_SECS and counts as a no-shoot.
## Events (dicts with "type"): room_start {room}, radio {text}, light {colour (&"" = off)}, round {round},
## pop {room, slot, colour, kind, behind, edge}, turn {room, slot, kind}, drop {room, slot}, fire {instructor},
## burst {rounds},
## good / wrong / no_shoot {room, slot}, room_clear {room}, done.

enum Phase { WAIT, LIVE, CLEAR, DONE }

const ROOMS := 5
const COLOURS: Array[StringName] = [&"blue", &"green", &"red", &"yellow"]
const KIND_GUN := &"gun"
const KINDS: Array[StringName] = [&"gun", &"phone", &"hands"]
## Spots per room in the station data (R1/R2: 4 + the one behind him at slot 4).
const SPOTS: Array[int] = [5, 5, 8, 6, 5]
const BEHIND_SLOT := 4
const AWARE_FIRST := 0.5
const AWARE_GAP := Vector2(0.4, 1.1)
const ROOM_LIMIT := 16.0
const R3_ROUNDS := 3
## The instructor's line before the first sign lights; each later round waits R3_REST.
const R3_CALL := 1.8
const R3_REST := 1.2
## Sign on -> pop-ups up.
const R3_LEAD := 0.6
const R3_POPS := Vector2i(6, 8)
const R3_ROUND_LIMIT := 8.0
## Round 3 switches colour after this many right hits, or this long after the pop-ups.
const R3_SWITCH_HITS := 2
const R3_SWITCH_SECS := 2.5
## R4: pairs pop together; a target stays up R4_EXPOSE seconds, then drops as a miss.
const R4_CYCLES := 2
const R4_PAIR := 2
const R4_FIRST := 0.8
const R4_GAP := Vector2(1.0, 1.5)
const R4_EXPOSE := 1.7
const R4_FIRE_GAP := Vector2(0.7, 1.4)
## Near-miss bursts: rounds cracking past him every few seconds, each one more suppression.
const R4_BURST_GAP := Vector2(2.0, 3.2)
const R4_BURST_ROUNDS := 3
const R4_LIMIT := 20.0
const R5_WAVES := 2
const R5_PER_WAVE := Vector2i(4, 5)
const R5_TURN := 0.3
const R5_TURN_JITTER := 0.6
const R5_WAVE_LIMIT := 7.0
const R5_REST := 1.0
const NO_SHOOT_SECS := 2.0
const RADIO_R3 := "Engage only the lit colour."
const RADIO_R5 := "Some targets are armed, some aren't. Shoot only the armed ones."

var practice := false
var phase := Phase.WAIT
## The room being run (0..4) or last cleared; -1 before the rep starts.
var room := -1
## Seconds since the current room started.
var now := 0.0
## R3 / R5: the round or wave index, and the lit colour (R3).
var round_index := -1
var lit := &""
## Per room: {targets, hits, shots, secs, spot: [], no_shoot_hits, wrong}.
var results: Array[Dictionary] = []
## R3 rounds for the buddy scorer: {called, engaged, reaction}.
var r3_rounds: Array[Dictionary] = []
## Scheduled / standing targets of the current room or wave: {slot, at, up, down, colour, kind, behind, turn_at, turned,
## popped}.
var live: Array[Dictionary] = []
var fire_count := 0

var _rng := RandomNumberGenerator.new()
var _seed := 0
var _round_t := 0.0
var _round_state := ""
var _light_at := 0.0
var _round_hits := 0
var _round_tokens: Array = []
var _round_reaction := -1.0
var _switch_to := &""
var _next_fire := 0.0
var _next_burst := 0.0
var _wave_secs := 0.0


func _init(p_seed := 1, p_practice := false) -> void:
	_seed = p_seed
	_rng.seed = p_seed
	practice = p_practice
	for i in ROOMS:
		results.append({"targets": 0, "hits": 0, "shots": 0, "secs": 0.0, "spot": [], "no_shoot_hits": 0, "wrong": 0})


## Starts room 1 (he is on the mark, armed).
func start() -> Array[Dictionary]:
	return enter_room(0)


func is_live() -> bool:
	return phase == Phase.LIVE


func is_done() -> bool:
	return phase == Phase.DONE


## The next room to walk into (-1 when the current one is still live or the rep is done).
func next_room() -> int:
	return room + 1 if phase == Phase.CLEAR and room + 1 < ROOMS else -1


## He stepped into room `i`: only the next room after a clear one (or room 1 at the start) starts.
func enter_room(i: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not ((i == 0 and room == -1) or i == next_room()):
		return out
	room = i
	now = 0.0
	phase = Phase.LIVE
	live = []
	round_index = -1
	lit = &""
	out.append({"type": "room_start", "room": i})
	match i:
		0, 1:
			_plan_awareness(i)
		2:
			out.append({"type": "radio", "text": RADIO_R3})
			_round_state = "call"
			_round_t = 0.0
		3:
			_plan_pressure()
		4:
			out.append({"type": "radio", "text": RADIO_R5})
			_round_state = "rest"
			_round_t = R5_REST * 0.5
	return out


func advance(dt: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if phase != Phase.LIVE:
		return out
	now += dt
	match room:
		0, 1:
			_pop_due(out)
			if _all_down() or now >= ROOM_LIMIT:
				_clear(out, minf(now, ROOM_LIMIT))
		2:
			_advance_colour(dt, out)
		3:
			_pop_due(out)
			_expire(out)
			if now >= _next_burst:
				out.append({"type": "burst", "rounds": R4_BURST_ROUNDS})
				_next_burst = now + _rng.randf_range(R4_BURST_GAP.x, R4_BURST_GAP.y)
			if now >= _next_fire:
				out.append({"type": "fire", "instructor": fire_count % 2})
				fire_count += 1
				_next_fire = now + _rng.randf_range(R4_FIRE_GAP.x, R4_FIRE_GAP.y)
			if _all_down() or now >= R4_LIMIT:
				_clear(out, minf(now, R4_LIMIT))
		4:
			_advance_waves(dt, out)
	return out


## A shot fired in the current room (for accuracy).
func shot() -> void:
	if phase == Phase.LIVE:
		results[room]["shots"] = int(results[room]["shots"]) + 1


## Target `slot` of the current room was hit (it falls). Returns good / wrong / no_shoot.
func hit(slot: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t := _standing(slot)
	if phase != Phase.LIVE or t.is_empty():
		return out
	t["up"] = false
	t["down"] = true
	var res := results[room]
	match room:
		2:
			if t["colour"] == lit:
				_round_hits += 1
				_round_tokens.append("ok")
				res["hits"] = int(res["hits"]) + 1
				if _round_reaction < 0.0:
					_round_reaction = now - _light_at
				out.append({"type": "good", "room": room, "slot": slot})
			else:
				_round_tokens.append("x")
				res["wrong"] = int(res["wrong"]) + 1
				out.append({"type": "wrong", "room": room, "slot": slot})
		4:
			if t["kind"] == KIND_GUN and t["turned"]:
				res["hits"] = int(res["hits"]) + 1
				(res["spot"] as Array).append(now - float(t["turn_at"]))
				out.append({"type": "good", "room": room, "slot": slot})
			else:
				res["no_shoot_hits"] = int(res["no_shoot_hits"]) + 1
				out.append({"type": "no_shoot", "room": room, "slot": slot})
		_:
			res["hits"] = int(res["hits"]) + 1
			(res["spot"] as Array).append(now - float(t["at"]))
			out.append({"type": "good", "room": room, "slot": slot})
	return out


## What the slice shows for target `slot` while it stands ({} when it is not up).
func standing(slot: int) -> Dictionary:
	return _standing(slot)


## Raw results for CombineDay.record_rep: rooms (R1, R2, R5), buddy (R3 rounds), strobe (R1-R2 vs R4).
func raws() -> Dictionary:
	return {
		&"rooms": {"rooms": [room_raw(0), room_raw(1), room_raw(4)], "room_count": 3},
		&"buddy": {"rounds": r3_rounds.duplicate(true), "round_count": R3_ROUNDS},
		&"strobe": {"baseline": [room_raw(0), room_raw(1)], "pressure": [room_raw(3)]},
	}


## Room `i` as a CombineScoring room dict.
func room_raw(i: int) -> Dictionary:
	var r := results[i]
	return {"targets": r["targets"], "hits": r["hits"], "shots": maxi(int(r["shots"]), int(r["hits"]) + int(r["no_shoot_hits"])),
		"secs": r["secs"], "spot": (r["spot"] as Array).duplicate(), "no_shoot_hits": r["no_shoot_hits"]}


## Mean time-to-spot and accuracy (0..1) of rooms `list` (the HUD's baseline / live lines).
func spot_and_accuracy(list: Array) -> Vector2:
	var spots := 0.0
	var n := 0
	var hits := 0
	var shots := 0
	for i in list:
		var r := room_raw(int(i))
		for s in r["spot"]:
			spots += float(s)
			n += 1
		hits += int(r["hits"])
		shots += int(r["shots"])
	return Vector2(spots / float(n) if n > 0 else 0.0, float(hits) / float(shots) if shots > 0 else 0.0)


## Targets of the current room or wave still standing / still to pop.
func remaining() -> int:
	return live.filter(func(t: Dictionary) -> bool: return not t["down"]).size()


# --- Room plans ----------------------------------------------------------------------------------------------

func _target(slot: int, at: float) -> Dictionary:
	return {"slot": slot, "at": at, "up": false, "down": false, "popped": false, "colour": &"", "kind": &"",
		"behind": false, "turn_at": 0.0, "turned": true}


func _shuffled(n: int) -> Array:
	var a: Array = range(n)
	for i in range(n - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t
	return a


## 3 of the room's 4 spots plus the one behind him (never first), staggered.
func _plan_awareness(i: int) -> void:
	var order := _shuffled(BEHIND_SLOT).slice(0, 3)
	order.insert(_rng.randi_range(1, order.size()), BEHIND_SLOT)
	var at := AWARE_FIRST
	for s in order:
		var t := _target(int(s), at)
		t["behind"] = int(s) == BEHIND_SLOT
		live.append(t)
		at += _rng.randf_range(AWARE_GAP.x, AWARE_GAP.y)
	results[i]["targets"] = live.size()


## Two cycles of the six spots, popping in pairs. A cycle starts once the last one's targets have dropped, so a spot is
## never up twice at once.
func _plan_pressure() -> void:
	var at := R4_FIRST
	for c in R4_CYCLES:
		var order := _shuffled(SPOTS[3])
		for p in range(0, order.size(), R4_PAIR):
			for s in order.slice(p, p + R4_PAIR):
				live.append(_target(int(s), at))
			at += _rng.randf_range(R4_GAP.x, R4_GAP.y)
		at = maxf(at, float(live.back()["at"]) + R4_EXPOSE + 0.2)
	results[3]["targets"] = live.size()
	_next_fire = 0.5
	_next_burst = 1.2


## R4 targets left standing R4_EXPOSE after they popped drop as misses.
func _expire(out: Array[Dictionary]) -> void:
	for t in live:
		if t["up"] and now >= float(t["at"]) + R4_EXPOSE:
			t["up"] = false
			t["down"] = true
			out.append({"type": "drop", "room": room, "slot": t["slot"]})


func _pop_due(out: Array[Dictionary]) -> void:
	for t in live:
		if not t["popped"] and now >= float(t["at"]):
			t["popped"] = true
			t["up"] = true
			out.append({"type": "pop", "room": room, "slot": t["slot"], "colour": t["colour"], "kind": t["kind"],
				"behind": t["behind"], "edge": not t["turned"]})


func _all_down() -> bool:
	return live.all(func(t: Dictionary) -> bool: return t["down"])


func _standing(slot: int) -> Dictionary:
	for t in live:
		if int(t["slot"]) == slot and t["up"]:
			return t
	return {}


func _drop_rest(out: Array[Dictionary]) -> void:
	for t in live:
		if t["up"]:
			t["up"] = false
			out.append({"type": "drop", "room": room, "slot": t["slot"]})
		t["down"] = true


func _clear(out: Array[Dictionary], secs: float) -> void:
	_drop_rest(out)
	results[room]["secs"] = float(results[room]["secs"]) + secs
	phase = Phase.CLEAR
	out.append({"type": "room_clear", "room": room})
	if room == ROOMS - 1:
		phase = Phase.DONE
		out.append({"type": "done"})


# --- R3: lit colour ------------------------------------------------------------------------------------------

func _advance_colour(dt: float, out: Array[Dictionary]) -> void:
	_round_t += dt
	match _round_state:
		"call", "rest":
			if _round_t >= (R3_CALL if _round_state == "call" else R3_REST):
				if round_index + 1 >= R3_ROUNDS:
					_clear(out, now)
					return
				_start_round(out)
		"light":
			_pop_due(out)
			var pops_at := _light_at + R3_LEAD
			if _switch_to != &"" and (_round_hits >= R3_SWITCH_HITS or now >= pops_at + R3_SWITCH_SECS):
				lit = _switch_to
				_switch_to = &""
				_light_at = now
				out.append({"type": "light", "colour": lit, "switch": true})
			var popped := live.all(func(t: Dictionary) -> bool: return t["popped"])
			var left := live.filter(func(t: Dictionary) -> bool: return t["up"] and t["colour"] == lit).size()
			if (popped and left == 0 and _switch_to == &"") or _round_t >= R3_ROUND_LIMIT:
				_end_round(out)


func _start_round(out: Array[Dictionary]) -> void:
	round_index += 1
	_round_state = "light"
	_round_t = 0.0
	_round_hits = 0
	_round_tokens = []
	_round_reaction = -1.0
	_switch_to = &""
	var colours := COLOURS.duplicate()
	colours.erase(lit)
	lit = colours[_rng.randi_range(0, colours.size() - 1)]
	var n := _rng.randi_range(R3_POPS.x, R3_POPS.y)
	var plan: Array[StringName] = []
	var others := COLOURS.filter(func(c: StringName) -> bool: return c != lit)
	if round_index == R3_ROUNDS - 1:
		_switch_to = others[_rng.randi_range(0, others.size() - 1)]
		others.erase(_switch_to)
		plan = [lit, lit, _switch_to, _switch_to]
	else:
		for k in _rng.randi_range(2, 3):
			plan.append(lit)
	while plan.size() < n:
		plan.append(others[_rng.randi_range(0, others.size() - 1)])
	_light_at = now
	live = []
	var spots := _shuffled(SPOTS[2])
	for k in n:
		var t := _target(int(spots[k]), now + R3_LEAD + _rng.randf_range(0.0, 0.4))
		t["colour"] = plan[k]
		live.append(t)
	results[2]["targets"] = int(results[2]["targets"]) + plan.count(lit) + plan.count(_switch_to)
	out.append({"type": "round", "round": round_index})
	out.append({"type": "light", "colour": lit, "switch": false})


func _end_round(out: Array[Dictionary]) -> void:
	var needed := _round_hits + live.filter(func(t: Dictionary) -> bool: return t["up"] and t["colour"] == lit).size()
	var called: Array = []
	called.resize(maxi(needed, 1))
	called.fill("ok")
	r3_rounds.append({"called": called, "engaged": _round_tokens.duplicate(), "reaction": _round_reaction})
	_drop_rest(out)
	lit = &""
	out.append({"type": "light", "colour": &"", "switch": false})
	_round_state = "rest"
	_round_t = 0.0


# --- R5: shoot / no-shoot ------------------------------------------------------------------------------------

func _advance_waves(dt: float, out: Array[Dictionary]) -> void:
	_round_t += dt
	if _round_state == "rest":
		if _round_t >= R5_REST:
			if round_index + 1 >= R5_WAVES:
				var r := results[4]
				_clear(out, _wave_secs + NO_SHOOT_SECS * float(r["no_shoot_hits"]))
				return
			_start_wave(out)
		return
	_pop_due(out)
	for t in live:
		if t["up"] and not t["turned"] and now >= float(t["turn_at"]):
			t["turned"] = true
			out.append({"type": "turn", "room": room, "slot": t["slot"], "kind": t["kind"]})
	var armed_left := live.filter(func(t: Dictionary) -> bool: return not t["down"] and t["kind"] == KIND_GUN).size()
	if armed_left == 0 or _round_t >= R5_WAVE_LIMIT:
		_wave_secs += minf(_round_t, R5_WAVE_LIMIT)
		_drop_rest(out)
		_round_state = "rest"
		_round_t = 0.0


func _start_wave(out: Array[Dictionary]) -> void:
	round_index += 1
	_round_state = "wave"
	_round_t = 0.0
	var n := _rng.randi_range(R5_PER_WAVE.x, R5_PER_WAVE.y)
	var armed := _rng.randi_range(2, n - 2)
	var kinds: Array[StringName] = []
	for k in n:
		kinds.append(KIND_GUN if k < armed else KINDS[_rng.randi_range(1, KINDS.size() - 1)])
	var order := _shuffled(n)
	var spots := _shuffled(SPOTS[4])
	live = []
	for k in n:
		var t := _target(int(spots[k]), now)
		t["kind"] = kinds[int(order[k])]
		t["turned"] = false
		t["turn_at"] = now + R5_TURN + _rng.randf_range(0.0, R5_TURN_JITTER)
		live.append(t)
	results[4]["targets"] = int(results[4]["targets"]) + armed
	out.append({"type": "round", "round": round_index})
