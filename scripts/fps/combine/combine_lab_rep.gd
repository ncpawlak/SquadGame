class_name CombineLabRep
extends RefCounted
## One rep of the Combine 2.0 Weapons Lab: three tasks back to back, each scoring its own stat as the 2D drills do
## (CombineScoring reload / grouping / sway). Pure logic with no nodes, seeded, so the same seed, steps and inputs give
## the same rep.
##   RELOAD    on the reload-bay mark: pop-ups across the bay, three rounds a magazine; each reload is an active reload
##             with three seeded marks (reload_start / reload_tap / reload_done). Ends after RELOADS reloads.
##   GROUPING  on the bench: GROUPS strings of GROUP_SHOTS at the 15 m paper (group_shot). After each string the trolley
##             brings the paper in (TROLLEY_SECS), the group is shown until send_back() (or REVEAL_CAP), then it goes out.
##   SWAY      kneeling at the barricade: PLATES plates at 25 m, one shot each (plate_shot). Shift holds his breath
##             (breathe): SETTLE, STEADY, SHAKING, out of breath. A hit in STEADY is full credit, any other hit half.
## Phases: READY, CALL (the coach's call, CALL_SECS), LIVE, REVEAL (the trolley), REST (between plates), WALK (to the
## next task's mark; arrive() calls it), DONE. advance(dt) returns the step's events, in order:
##   call {task, index}   live {task}   pop {slot}   drop {slot}   task_end {task}   walk {task, mark}
##   group_start {group}  trolley_in {group}   reveal {group, spread}   trolley_out {group}
##   plate_start {plate}  plate_end {plate, dist, hit, steady, credit, phase, hold}   done {}

enum Phase { READY, CALL, LIVE, REVEAL, REST, WALK, DONE }

const TASKS: Array[StringName] = [&"reload", &"grouping", &"sway"]
## The facility anchor each task is run from (the player steps onto it).
const MARKS: Array[String] = ["reload_bay", "bench", "kneel_spot"]
const CALL_SECS := 2.0
const REST_SECS := 1.5

## Reload bay: FpsReloadDrill's pop-up pacing and rules.
const SLOTS := 3
const RELOAD_TARGETS := 30
const RELOAD_LIFE := 3.0
const RELOAD_FIRST := 1.0
const RELOAD_GAP := Vector2(0.9, 1.2)
const RELOAD_CAP := 60.0
## Active reload: TAPS marks a reload, each TAP_WIDTH s wide, placed at random (seeded per reload) after the first
## TAP_AFTER s, at least TAP_GAP apart and ending TAP_TAIL before the reload does. R on each in turn; a press TAP_FALLOFF
## or more outside its mark earns nothing. Lab reloads last at least MIN_RELOAD so the three always fit.
const TAPS := 3
const TAP_AFTER := 1.0
const TAP_WIDTH := 0.2
const TAP_GAP := 0.15
const TAP_TAIL := 0.15
const TAP_FALLOFF := 0.2
const MIN_RELOAD := 2.5

## Bench: three five-shot groups at 15 m.
const GROUPS := 3
const GROUP_SHOTS := 5
const GROUP_CAP := 25.0
const TROLLEY_SECS := 2.5
const REVEAL_CAP := 10.0
const BENCH_M := 15

## Kneeling steel: three plates at 25 m, one shot each. Shift holds his breath on a HOLD_MAX timeline: SETTLE (the rifle
## calms), the STEADY window (fire here), then SHAKING; at HOLD_MAX he runs out of breath and recovers for OUT_SECS.
## Letting go (or the shot) breathes out: he can hold again once the breath is back (REFILL_SECS for a full hold).
const PLATES := 3
const PLATE_M := 25
const SETTLE := 1.0
const STEADY_END := 3.5
const HOLD_MAX := 4.5
const OUT_SECS := 1.5
const REFILL_SECS := 1.5
## A plate not shot within this counts as a miss.
const PLATE_CAP := 10.0
## A hit outside the STEADY window earns this much of a steady hit.
const UNSTEADY_CREDIT := 0.5

var seed_value := 0
var practice := false
var phase := Phase.READY
var task_index := 0
## Seconds since the current task (reload), string (grouping) or plate (sway) went live.
var now := 0.0

# Reload
## One Array of TAPS mark qualities (0..1) per finished reload.
var reload_taps: Array = []
var reload_hits := 0
var rounds_fired := 0
var reloading := false
## Reloads with all three marks clean.
var perfect := 0
## The running reload's marks (seconds into it, x..y) and each mark's quality so far (-1 = still open).
var marks: Array[Vector2] = []
var taps: Array = []
var reload_secs := 0.0
var _schedule: Array = []
var _next := 0
var _up := {}

# Grouping
var groups: Array = []
var group_index := 0
var group_fired := 0
var fired := 0
var _reveal_stage := 0   # 0 coming in, 1 on show, 2 going out

# Sway
var plates: Array = []
var plate_index := 0
var plate_rings := 0
var aim_error := 999.0
## Seconds into the breath hold (0 when breathing).
var hold_t := 0.0
## Seconds until he can hold again (breathing back in, or recovering when `breathless`).
var refill := 0.0
var breathless := false
var _refill_total := 0.0
var _refill_from := 0.0

var _timer := 0.0


func _init(seed_v := 0, is_practice := false) -> void:
	seed_value = seed_v
	practice = is_practice


## Starts the rep on the reload-bay mark: the coach's first call.
func start() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if phase == Phase.READY:
		_call(ev)
	return ev


func task() -> StringName:
	return TASKS[mini(task_index, TASKS.size() - 1)]


func mark() -> String:
	return MARKS[mini(task_index, MARKS.size() - 1)]


func is_live() -> bool:
	return phase == Phase.LIVE


func is_done() -> bool:
	return phase == Phase.DONE


## The rifle may fire: the reload bay, the bench and the steel while live.
func can_fire() -> bool:
	return phase == Phase.LIVE


func up_slots() -> Array:
	return _up.keys()


func popped() -> int:
	return _next


func reloads_done() -> int:
	return reload_taps.size()


func advance(dt: float) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match phase:
		Phase.CALL:
			_timer -= dt
			if _timer <= 0.0:
				_go_live(ev)
		Phase.LIVE:
			now += dt
			match task():
				&"reload":
					_live_reload(ev)
				&"grouping":
					if group_fired >= GROUP_SHOTS or now >= GROUP_CAP:
						_trolley(ev, 0)
				&"sway":
					_live_sway(ev)
		Phase.REVEAL:
			_timer -= dt
			if _reveal_stage == 0 and _timer <= 0.0:
				_trolley(ev, 1)
			elif _reveal_stage == 1 and _timer <= 0.0:
				send_back(ev)
			elif _reveal_stage == 2 and _timer <= 0.0:
				group_index += 1
				if group_index >= GROUPS:
					_end_task(ev)
				else:
					_start_group(ev)
		Phase.REST:
			_timer -= dt
			if _timer <= 0.0:
				plate_index += 1
				_start_plate(ev)
	return ev


# --- Reload bay ----------------------------------------------------------------------------------------------------

## A reload of `secs` (at least MIN_RELOAD) began: its three marks are drawn. Returns them (seconds into the reload).
func reload_start(secs := MIN_RELOAD) -> Array[Vector2]:
	if phase != Phase.LIVE or task() != &"reload" or reloading:
		return []
	reloading = true
	reload_secs = maxf(secs, MIN_RELOAD)
	marks = make_marks(seed_value * 977 + reload_taps.size() * 131 + 7, reload_secs)
	taps = []
	for i in TAPS:
		taps.append(-1.0)
	return marks


## TAPS marks for a reload of `secs`: the slack after TAP_AFTER is split at random before, between and after them.
static func make_marks(rng_seed: int, secs: float) -> Array[Vector2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var free := maxf(0.0, secs - TAP_TAIL - TAP_AFTER - TAPS * TAP_WIDTH - (TAPS - 1) * TAP_GAP)
	var cuts: Array[float] = []
	var sum := 0.0
	for i in TAPS + 1:
		cuts.append(rng.randf_range(0.1, 1.0))
		sum += cuts[i]
	var out: Array[Vector2] = []
	var t := TAP_AFTER + free * cuts[0] / sum
	for i in TAPS:
		out.append(Vector2(t, t + TAP_WIDTH))
		t += TAP_WIDTH + TAP_GAP + free * cuts[i + 1] / sum
	return out


## One mark's quality for a press `at` seconds: 1 inside, falling to 0 over TAP_FALLOFF outside, never above 0.5 outside.
static func mark_quality(at: float, m: Vector2) -> float:
	if at >= m.x and at <= m.y:
		return 1.0
	var dist := m.x - at if at < m.x else at - m.y
	return 0.5 * FpsDrill.clamp01(1.0 - dist / TAP_FALLOFF)


## R during the reload, `at` seconds into it: scored on the next open mark. A mark he is already past (beyond its falloff)
## is a miss and the press moves on to the next. {index, quality}, or {} when nothing is left to press.
func reload_tap(at: float) -> Dictionary:
	if not reloading:
		return {}
	for i in taps.size():
		if float(taps[i]) >= 0.0:
			continue
		if at > marks[i].y + TAP_FALLOFF and i < taps.size() - 1:
			taps[i] = 0.0
			continue
		taps[i] = mark_quality(at, marks[i])
		return {"index": i, "quality": taps[i]}
	return {}


## Marks hit cleanly in the running reload.
func clean_taps() -> int:
	return taps.filter(func(q): return float(q) >= 1.0).size()


## Every mark of the running reload has been pressed.
func taps_done() -> bool:
	return not taps.is_empty() and taps.all(func(q): return float(q) >= 0.0)


## The magazine is seated: one reload counted (marks never pressed count 0).
func reload_done() -> void:
	if not reloading:
		return
	reloading = false
	var qs: Array = taps.map(func(q): return maxf(float(q), 0.0))
	if qs.all(func(q): return q >= 1.0):
		perfect += 1
	reload_taps.append(qs)


## A round fired in the reload bay.
func reload_shot() -> void:
	if phase == Phase.LIVE and task() == &"reload":
		rounds_fired += 1


## A hit on pop-up `slot`. False when nothing is up there.
func reload_hit(slot: int) -> bool:
	if phase != Phase.LIVE or task() != &"reload" or not _up.has(slot):
		return false
	_up.erase(slot)
	reload_hits += 1
	return true


func _live_reload(ev: Array[Dictionary]) -> void:
	for slot in _up.keys():
		if now >= float(_up[slot]) + RELOAD_LIFE:
			_up.erase(slot)
			ev.append({"type": "drop", "slot": slot})
	while _next < _schedule.size() and float(_schedule[_next]["at"]) <= now:
		var slot: int = _schedule[_next]["slot"]
		if _up.has(slot):
			ev.append({"type": "drop", "slot": slot})
		_up[slot] = float(_schedule[_next]["at"])
		_next += 1
		ev.append({"type": "pop", "slot": slot})
	var out := _next >= _schedule.size() and _up.is_empty()
	if (reload_taps.size() >= FpsReloadDrill.RELOADS and not reloading) or now >= RELOAD_CAP or out:
		for slot in _up.keys():
			ev.append({"type": "drop", "slot": slot})
		_up.clear()
		reloading = false
		_end_task(ev)


# --- Bench ---------------------------------------------------------------------------------------------------------

## A round fired at the paper: `offset` is where it struck the face in metres from the centre (null: off the paper).
func group_shot(offset: Variant) -> void:
	if phase != Phase.LIVE or task() != &"grouping" or group_fired >= GROUP_SHOTS:
		return
	group_fired += 1
	fired += 1
	if offset is Vector2:
		(groups[group_index] as Array).append(offset)


## E at the reveal: the paper goes back out (the next string, or the end of the bench).
func send_back(ev: Array[Dictionary] = []) -> Array[Dictionary]:
	if phase == Phase.REVEAL and _reveal_stage == 1:
		_trolley(ev, 2)
	return ev


func is_revealing() -> bool:
	return phase == Phase.REVEAL and _reveal_stage == 1


## 0 trolley coming in, 1 on show, 2 going out (-1 when not in the reveal).
func reveal_stage() -> int:
	return _reveal_stage if phase == Phase.REVEAL else -1


## Extreme spread of `pts` (the widest pair), in metres.
static func extreme_spread(pts: Array) -> float:
	var best := 0.0
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			best = maxf(best, (pts[i] as Vector2).distance_to(pts[j]))
	return best


## The 2D grouping drill's word for one group: TIGHT, FAIR or WIDE (FpsDrill.group_ring_score of it alone).
static func group_grade(pts: Array) -> String:
	if pts.size() < 2:
		return "WIDE"
	var q := FpsDrill.group_ring_score([pts], FpsGroupingDrill.REF_SPREAD)
	return "TIGHT" if q >= 0.66 else "FAIR" if q >= 0.33 else "WIDE"


func _start_group(ev: Array[Dictionary]) -> void:
	phase = Phase.LIVE
	now = 0.0
	group_fired = 0
	_reveal_stage = 0
	ev.append({"type": "group_start", "group": group_index})


func _trolley(ev: Array[Dictionary], stage: int) -> void:
	phase = Phase.REVEAL
	_reveal_stage = stage
	match stage:
		0:
			_timer = TROLLEY_SECS
			ev.append({"type": "trolley_in", "group": group_index})
		1:
			_timer = REVEAL_CAP
			ev.append({"type": "reveal", "group": group_index, "spread": extreme_spread(groups[group_index])})
		2:
			_timer = TROLLEY_SECS
			ev.append({"type": "trolley_out", "group": group_index})


# --- Kneeling steel ------------------------------------------------------------------------------------------------

## This frame's breath (Shift held). Holding runs the hold timeline; past HOLD_MAX he is out of breath for OUT_SECS.
## Letting go breathes out: no new hold until the breath is back. Returns the weapon's steady multiplier.
func breathe(dt: float, holding: bool) -> float:
	if refill > 0.0:
		refill = maxf(0.0, refill - dt)
		if refill <= 0.0:
			breathless = false
	elif holding:
		hold_t += dt
		if hold_t >= HOLD_MAX:
			breathless = true
			_breathe_out(OUT_SECS)
	elif hold_t > 0.0:
		_breathe_out(REFILL_SECS * hold_t / HOLD_MAX)
	return steady_mult()


## Where he is in the breath: &"breathing", &"settle", &"steady", &"shaking" or &"out" (recovering).
func breath_phase() -> StringName:
	if breathless:
		return &"out"
	if hold_t <= 0.0:
		return &"breathing"
	return &"settle" if hold_t < SETTLE else &"steady" if hold_t < STEADY_END else &"shaking"


## The weapon's steady multiplier for the breath phase (FpsSwayDrill's held / winded levels; settling eases between).
func steady_mult() -> float:
	match breath_phase():
		&"settle":
			return lerpf(1.0, FpsSwayDrill.STEADY_HELD, hold_t / SETTLE)
		&"steady":
			return FpsSwayDrill.STEADY_HELD
		&"shaking", &"out":
			return FpsSwayDrill.STEADY_WINDED
	return 1.0


## The hold timeline's cursor (0..1 of HOLD_MAX): runs out while holding and slides back while he breathes in.
func breath_cursor() -> float:
	if refill > 0.0 and _refill_total > 0.0:
		return _refill_from * refill / _refill_total
	return clampf(hold_t / HOLD_MAX, 0.0, 1.0)


## Seconds of the STEADY window left this hold (0 outside it).
func steady_left() -> float:
	return maxf(STEADY_END - hold_t, 0.0) if breath_phase() == &"steady" else 0.0


## Breathing back in (or recovering): Shift does nothing until it is back.
func refilling() -> bool:
	return refill > 0.0


func _breathe_out(secs: float) -> void:
	_refill_from = clampf(hold_t / HOLD_MAX, 0.0, 1.0) if not breathless else 1.0
	refill = secs
	_refill_total = secs
	hold_t = 0.0


## How far (m) the aim crosses the plate's plane from its centre, this frame.
func set_aim_error(err: float) -> void:
	aim_error = err


## The one shot at the plate: `dist` metres from its centre (its plane), `hit` when it rang the steel. A hit in the
## STEADY window is full credit, any other hit UNSTEADY_CREDIT, a miss nothing. The shot breathes him out.
func plate_shot(dist: float, hit := false) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if phase != Phase.LIVE or task() != &"sway":
		return ev
	var ph := breath_phase()
	var steady := hit and ph == &"steady"
	if hit:
		plate_rings += 1
	var p := {"hit": hit, "steady": steady, "phase": ph, "hold": hold_t, "shot_dist": dist,
		"credit": 1.0 if steady else UNSTEADY_CREDIT if hit else 0.0}
	if not breathless and hold_t > 0.0:
		_breathe_out(REFILL_SECS * hold_t / HOLD_MAX)
	_end_plate(p, ev)
	return ev


func _live_sway(ev: Array[Dictionary]) -> void:
	if now >= PLATE_CAP:
		_end_plate({"hit": false, "steady": false, "phase": &"timeout", "hold": 0.0, "shot_dist": -1.0, "credit": 0.0}, ev)


func _start_plate(ev: Array[Dictionary]) -> void:
	phase = Phase.LIVE
	now = 0.0
	ev.append({"type": "plate_start", "plate": plate_index})


func _end_plate(p: Dictionary, ev: Array[Dictionary]) -> void:
	plates.append(p)
	var e := p.duplicate()
	e.merge({"type": "plate_end", "plate": plate_index, "dist": p["shot_dist"]})
	ev.append(e)
	if plate_index >= PLATES - 1:
		_end_task(ev)
	else:
		phase = Phase.REST
		_timer = REST_SECS


# --- Flow ----------------------------------------------------------------------------------------------------------

## He stepped onto the next task's mark: the coach calls it.
func arrive() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if phase == Phase.WALK:
		_call(ev)
	return ev


func _call(ev: Array[Dictionary]) -> void:
	phase = Phase.CALL
	_timer = CALL_SECS
	ev.append({"type": "call", "task": task(), "index": task_index})


func _go_live(ev: Array[Dictionary]) -> void:
	phase = Phase.LIVE
	now = 0.0
	ev.append({"type": "live", "task": task()})
	match task():
		&"reload":
			_next = 0
			_up.clear()
			_schedule = FpsDrill.make_schedule(seed_value * 31 + 1, RELOAD_TARGETS, SLOTS, RELOAD_FIRST, RELOAD_GAP.x,
				RELOAD_GAP.y, RELOAD_LIFE)
		&"grouping":
			groups.clear()
			for i in GROUPS:
				groups.append([])
			group_index = 0
			fired = 0
			_start_group(ev)
		&"sway":
			plates.clear()
			plate_index = 0
			plate_rings = 0
			hold_t = 0.0
			refill = 0.0
			breathless = false
			_start_plate(ev)


func _end_task(ev: Array[Dictionary]) -> void:
	ev.append({"type": "task_end", "task": task()})
	if task_index >= TASKS.size() - 1:
		phase = Phase.DONE
		ev.append({"type": "done"})
		return
	task_index += 1
	phase = Phase.WALK
	ev.append({"type": "walk", "task": task(), "mark": mark()})


## One CombineScoring raw per task run so far (all three once DONE).
func raws() -> Dictionary:
	var out := {}
	var finished := TASKS.size() if phase == Phase.DONE else task_index
	if finished > 0:
		out[&"reload"] = {"taps": reload_taps.duplicate(true), "reloads": FpsReloadDrill.RELOADS, "hits": reload_hits, "rounds": CombineScoring.RELOAD_ROUNDS}
	if finished > 1:
		out[&"grouping"] = {"groups": groups.duplicate(true), "fired": fired, "ref_spread": FpsGroupingDrill.REF_SPREAD}
	if finished > 2:
		out[&"sway"] = {"plates": plates.duplicate(true), "plate_count": PLATES}
	return out
