class_name CombineGauntletRep
extends RefCounted
## One Gauntlet rep (station 3, unarmed) as pure logic: the 40 m dash (SPEED), the cone course (AGILITY) and the sled
## push (STRENGTH), run as one loop. CombineGauntletSlice moves the player and feeds his ground position in; this
## class owns the clocks, the cone gates and the sled physics (FpsSledDrill's rules) and reports what happened.
##   var r := CombineGauntletRep.new()
##   r.set_stance(); r.go()                    # on the start mark: the dash clock starts
##   r.advance(dt, pos)  -> [{type, ...}]      # every frame
##   r.grab_sled(); r.tap()                    # at the sled: Space taps drive it
##   r.raws()  -> {dash: {secs}, cones: {secs, cones_hit}, sled: {finished, secs, dist, limit}}
## Events: dash_start, split {secs}, dash_done {secs}, cones_start, gate {index}, cone_down {index}, wrong_way {gate},
## cones_done {secs, cones_hit}, sled_grab, sled_done {finished, secs, dist}, done.

enum Phase { READY, SET, DASH, TO_CONES, CONES, TO_SLED, SLED, TO_EXIT, DONE }

## How close counts as reaching a gate checkpoint (the right side of its cone).
const GATE_R := 1.25
## Runner centre this close to a cone knocks it over (his radius plus the cone's base).
const CONE_TOUCH := 0.45
## On the cones start / at the sled within this.
const START_R := 1.6
## Seconds between repeats of the "wrong way" call.
const WRONG_GAP := 2.0
## The exit line: within this of the finish line point across the door.
const EXIT_HALF := 2.5

var practice := false
var phase := Phase.READY
## Clock of the current scored task (s).
var clock := 0.0
var dash_secs := -1.0
## Seconds off the dash for a sharp launch (CombineDashStride's bonus).
var launch_bonus := 0.0
var split_secs := -1.0
var cones_secs := -1.0
var cones_hit := 0
var sled_secs := -1.0
var sled_finished := false
var force := 0.0
var dist := 0.0

var cones: Array[Vector2] = []
var gates: Array[Vector2] = []
var tipped: Array[bool] = []
## Index of the next gate to take.
var gate := 0
var line_x := 32.0
var split_x := 42.0
var finish_x := 72.0
var dash_z := -64.0
var cones_start := Vector2(82, -58)
var cones_finish := Vector2(82, -22)
var sled_start := Vector2(66, -12)
var finish_line := Vector2(20, -6)
var _wrong_t := 0.0
var _tasks_done := {}


func _init(is_practice := false, station: Dictionary = {}) -> void:
	practice = is_practice
	if station.is_empty():
		station = CombineStations.find(&"gauntlet")
	var a: Dictionary = station["anchors"]
	line_x = (a["dash_start"] as Vector2).x
	split_x = (a["dash_split_10"] as Vector2).x
	finish_x = (a["dash_finish"] as Vector2).x
	dash_z = (a["dash_start"] as Vector2).y
	cones_start = a["cones_start"]
	cones_finish = a["cones_finish"]
	sled_start = a["sled_start"]
	finish_line = a["finish_line"]
	for c in station["cones"]:
		cones.append(c)
		tipped.append(false)
	for g in station.get("cone_gates", []):
		gates.append(g)


func is_live() -> bool:
	return phase in [Phase.DASH, Phase.TO_CONES, Phase.CONES, Phase.TO_SLED, Phase.SLED, Phase.TO_EXIT]


func is_done() -> bool:
	return phase == Phase.DONE


## A task's clock is running (dash, cones or sled).
func timing() -> bool:
	return phase in [Phase.DASH, Phase.CONES, Phase.SLED]


## The task he is on now: &"dash", &"cones", &"sled" or &"" (before the stance, between tasks, after the sled).
func task() -> StringName:
	match phase:
		Phase.READY, Phase.SET, Phase.DASH:
			return &"dash"
		Phase.TO_CONES, Phase.CONES:
			return &"cones"
		Phase.TO_SLED, Phase.SLED:
			return &"sled"
	return &""


func task_done(t: StringName) -> bool:
	return _tasks_done.has(t)


## On the start mark: down into the stance. False unless ready.
func set_stance() -> bool:
	if phase != Phase.READY:
		return false
	phase = Phase.SET
	return true


## Up out of the stance without going (he stood up / walked off the mark).
func stand() -> void:
	if phase == Phase.SET:
		phase = Phase.READY


## Out of the stance: the dash clock starts.
func go() -> Array[Dictionary]:
	if phase != Phase.SET:
		return []
	phase = Phase.DASH
	clock = 0.0
	return [{"type": "dash_start"}]


## He takes the sled's grips: the push clock starts.
func grab_sled() -> Array[Dictionary]:
	if phase != Phase.TO_SLED:
		return []
	phase = Phase.SLED
	clock = 0.0
	force = 0.0
	dist = 0.0
	return [{"type": "sled_grab"}]


## One Space tap on the sled.
func tap() -> void:
	if phase == Phase.SLED:
		force = FpsSledDrill.tap_force(force)


func resistance() -> float:
	return FpsSledDrill.resistance_at(dist)


func sled_speed() -> float:
	return FpsSledDrill.sled_speed(force, resistance())


## Seconds he will be charged on the cone course so far (penalties for cones down).
func cone_penalty() -> float:
	return CombineScoring.CONE_PENALTY * cones_hit


func advance(dt: float, pos: Vector2) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match phase:
		Phase.DASH:
			clock += dt
			if split_secs < 0.0 and pos.x >= split_x:
				split_secs = clock
				ev.append({"type": "split", "secs": clock})
			if pos.x >= finish_x:
				dash_secs = maxf(clock - launch_bonus, 0.0)
				ev.append(_end_task(&"dash", {"type": "dash_done", "secs": dash_secs}, Phase.TO_CONES))
			elif clock >= CombineScoring.DASH_LIMIT:
				ev.append(_end_task(&"dash", {"type": "dash_done", "secs": -1.0}, Phase.TO_CONES))
		Phase.TO_CONES:
			if pos.distance_to(cones_start) < START_R:
				phase = Phase.CONES
				clock = 0.0
				ev.append({"type": "cones_start"})
		Phase.CONES:
			clock += dt
			_wrong_t -= dt
			for i in cones.size():
				if not tipped[i] and pos.distance_to(cones[i]) < CONE_TOUCH:
					tipped[i] = true
					cones_hit += 1
					ev.append({"type": "cone_down", "index": i})
			if gate < gates.size() and pos.distance_to(gates[gate]) < GATE_R:
				ev.append({"type": "gate", "index": gate})
				gate += 1
			if pos.y >= cones_finish.y and absf(pos.x - cones_finish.x) < 4.0:
				if gate >= gates.size():
					cones_secs = clock
					ev.append(_end_task(&"cones", {"type": "cones_done", "secs": clock, "cones_hit": cones_hit},
						Phase.TO_SLED))
				elif _wrong_t <= 0.0:
					_wrong_t = WRONG_GAP
					ev.append({"type": "wrong_way", "gate": gate})
			if phase == Phase.CONES and clock >= CombineScoring.CONE_LIMIT:
				ev.append(_end_task(&"cones", {"type": "cones_done", "secs": -1.0, "cones_hit": cones_hit},
					Phase.TO_SLED))
		Phase.SLED:
			clock += dt
			force = FpsSledDrill.decay_force(force, dt)
			dist = minf(dist + sled_speed() * dt, FpsSledDrill.LANE_LENGTH)
			if dist >= FpsSledDrill.LANE_LENGTH:
				sled_finished = true
				sled_secs = clock
				ev.append(_end_task(&"sled", {"type": "sled_done", "finished": true, "secs": clock, "dist": dist},
					Phase.TO_EXIT))
			elif clock >= CombineScoring.SLED_LIMIT:
				sled_secs = clock
				ev.append(_end_task(&"sled", {"type": "sled_done", "finished": false, "secs": clock, "dist": dist},
					Phase.TO_EXIT))
		Phase.TO_EXIT:
			if pos.x <= finish_line.x + 0.6 and absf(pos.y - finish_line.y) < EXIT_HALF:
				phase = Phase.DONE
				ev.append({"type": "done"})
	return ev


func _end_task(t: StringName, e: Dictionary, next: Phase) -> Dictionary:
	_tasks_done[t] = true
	phase = next
	clock = 0.0
	return e


## The scoring raws (CombineScoring dash / cones / sled) of the tasks finished or timed out so far.
func raws() -> Dictionary:
	var out := {}
	if task_done(&"dash"):
		out[&"dash"] = {"secs": dash_secs}
	if task_done(&"cones"):
		out[&"cones"] = {"secs": cones_secs, "cones_hit": cones_hit}
	if task_done(&"sled"):
		out[&"sled"] = {"finished": sled_finished, "secs": sled_secs, "dist": dist, "limit": CombineScoring.SLED_LIMIT}
	return out
