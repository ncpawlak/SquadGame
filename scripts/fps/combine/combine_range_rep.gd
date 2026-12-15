class_name CombineRangeRep
extends RefCounted
## One Range rep of the Combine 2.0 Range station: three strings fired from the same booth, the 10 m row, then 25 m,
## then 50 m. Pure logic with no nodes, seeded, so the same seed, steps and hits give the same rep.
##   CALL   the RO calls "range hot" for the next row (CALL_SECS)
##   LIVE   the row's targets pop on the string's schedule (FpsDrill.make_schedule); each stays up for the task's life
##   REST   a beat between strings (REST_SECS)
##   DONE   raws() holds one CombineScoring raw per task, ready for CombineDay.record_rep(&"range", raws, practice)
## advance(dt) returns the events of the step, in order, as {"type": ...} dictionaries:
##   call {string, task, row_m}   string_start {string}   pop {string, slot}   drop {string, slot}
##   string_end {string, hits}    done {}
## hit(slot, closeness) records a hit on a target that is up (its reaction is the time since it popped).

enum Phase { READY, CALL, LIVE, REST, DONE }

const TASKS: Array[StringName] = [&"range_10", &"range_25", &"range_50"]
const ROWS_M: Array[int] = [10, 25, 50]
const SLOTS := 3
const CALL_SECS := 2.0
const REST_SECS := 1.5
## FpsPopupDrill's pacing: first target a second after the call, then one every 0.8-1.6 s.
const FIRST_AT := 1.0
const GAP := Vector2(0.8, 1.6)

var seed_value := 0
var practice := false
var phase := Phase.READY
var string_index := 0
## Seconds since the current string went live.
var now := 0.0

var _timer := 0.0
var _schedule: Array = []
var _next := 0
var _up := {}                  # slot -> popped-at time
var _hits: Array = []          # per string: Array of {reaction, closeness}


func _init(seed_v := 0, is_practice := false) -> void:
	seed_value = seed_v
	practice = is_practice
	for i in TASKS.size():
		_hits.append([])


## Starts the rep: the RO's first call. Returns the events.
func start() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if phase == Phase.READY:
		_call(ev)
	return ev


func task() -> StringName:
	return TASKS[mini(string_index, TASKS.size() - 1)]


func row_m() -> int:
	return ROWS_M[mini(string_index, ROWS_M.size() - 1)]


func life() -> float:
	return float(CombineScoring.RANGE_LIFE[task()])


func is_live() -> bool:
	return phase == Phase.LIVE


func is_done() -> bool:
	return phase == Phase.DONE


## Slots up right now (on the current row).
func up_slots() -> Array:
	return _up.keys()


## The current string's schedule ({slot, at, life} entries).
func schedule() -> Array:
	return _schedule


func hits(string_i: int) -> Array:
	return _hits[string_i]


## How many targets of the current string have popped so far.
func popped() -> int:
	return _next


func advance(dt: float) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match phase:
		Phase.CALL:
			_timer -= dt
			if _timer <= 0.0:
				_go_live(ev)
		Phase.LIVE:
			now += dt
			for slot in _up.keys():
				if now >= float(_up[slot]) + life():
					_up.erase(slot)
					ev.append({"type": "drop", "string": string_index, "slot": slot})
			while _next < _schedule.size() and float(_schedule[_next]["at"]) <= now:
				var slot: int = _schedule[_next]["slot"]
				if _up.has(slot):
					ev.append({"type": "drop", "string": string_index, "slot": slot})
				_up[slot] = float(_schedule[_next]["at"])
				_next += 1
				ev.append({"type": "pop", "string": string_index, "slot": slot})
			if _next >= _schedule.size() and _up.is_empty():
				_end_string(ev)
		Phase.REST:
			_timer -= dt
			if _timer <= 0.0:
				string_index += 1
				_call(ev)
	return ev


## A hit on `slot` of the live row at `closeness` (0..1 to the bullseye). False when no target is up there.
func hit(slot: int, closeness: float) -> bool:
	if phase != Phase.LIVE or not _up.has(slot):
		return false
	_hits[string_index].append({"reaction": maxf(now - float(_up[slot]), 0.0), "closeness": clampf(closeness, 0.0, 1.0)})
	_up.erase(slot)
	return true


## One CombineScoring raw per task fired so far (all three once DONE).
func raws() -> Dictionary:
	var out := {}
	var fired := TASKS.size() if phase == Phase.DONE else string_index
	for i in fired:
		out[TASKS[i]] = {"hits": _hits[i].duplicate(true), "targets": CombineScoring.RANGE_TARGETS,
			"life": float(CombineScoring.RANGE_LIFE[TASKS[i]])}
	return out


## The 0..1 score of each finished string, in order (CombineScoring.range_string).
func string_scores() -> Array[float]:
	var out: Array[float] = []
	var r := raws()
	for t in TASKS:
		if r.has(t):
			out.append(float(CombineScoring.range_string(r[t], float(CombineScoring.RANGE_LIFE[t]))["score"]))
	return out


func _call(ev: Array[Dictionary]) -> void:
	phase = Phase.CALL
	_timer = CALL_SECS
	ev.append({"type": "call", "string": string_index, "task": task(), "row_m": row_m()})


func _go_live(ev: Array[Dictionary]) -> void:
	phase = Phase.LIVE
	now = 0.0
	_next = 0
	_up.clear()
	_schedule = FpsDrill.make_schedule(seed_value * 31 + string_index * 7 + 1, CombineScoring.RANGE_TARGETS, SLOTS,
		FIRST_AT, GAP.x, GAP.y, life())
	ev.append({"type": "string_start", "string": string_index})


func _end_string(ev: Array[Dictionary]) -> void:
	ev.append({"type": "string_end", "string": string_index, "hits": _hits[string_index].size()})
	if string_index >= TASKS.size() - 1:
		phase = Phase.DONE
		string_index = TASKS.size() - 1
		ev.append({"type": "done"})
	else:
		phase = Phase.REST
		_timer = REST_SECS
