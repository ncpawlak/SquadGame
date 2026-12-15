class_name CombineGauntletRunners
extends Node3D
## The prospects running the Gauntlet while the player is not (station 3): each one takes a stance on the start
## mark, sprints the 40 m dash, rounds the cone weave on the dirt path, then jogs the back stretch to the queue spot
## behind the start and goes again. They yield the moment the player steps onto the mark or starts a rep: whoever is
## out on the course jogs back and both stand at the parked spots by the access lane until he is done. On a good rep
## they clap.
##   var r := CombineGauntletRunners.new(); add_child(r)
##   r.hold = true / false      # the player has the course (park) / it is theirs again
##   r.clap()                   # his rep was good
##   r.step(dt)                 # manual (tests); otherwise _process steps them

enum State { QUEUE, TO_MARK, STANCE, RUN, LEAVE, PARK, CLAP }

const COUNT := 2
const DASH_SPEED := 7.0
const TURN_SPEED := 5.0
const WEAVE_SPEED := 4.2
const JOG_SPEED := 3.0
const WALK_SPEED := 1.5
const STANCE_SECS := 1.6
const CLAP_SECS := 2.4
## The start mark is free for the next runner once the one ahead is this far along the course (m).
const GAP_M := 46.0
const STANCE_CLIP := &"ready_stance_a"
const CLAP_CLIP := &"cheer_clap"
## Where they wait while he has the course (by the access lane, off the dash's start line).
const PARK: Array[Vector2] = [Vector2(29.5, -50.0), Vector2(29.5, -47.5)]
const QUEUE := Vector2(29.5, -56.0)
## From the queue round the coach's spot to just behind the start line.
const MARK_WAY: Array = [Vector2(29.0, -62.0), Vector2(30.0, -64.0)]

@export var manual := false
var hold := false
## [{model, state, path: PackedVector2Array, speeds: PackedFloat32Array, s (m along), t (state secs), pos, park}]
var runners: Array[Dictionary] = []
## One lap: start mark -> dash -> the turn -> the weave -> back stretch -> the queue spot; then the walk to the mark.
var lap := PackedVector2Array()
var lap_speeds := PackedFloat32Array()
var lap_len := 0.0
var _dash_end := 0.0


func _init(station: Dictionary = {}) -> void:
	name = "GauntletRunners"
	if station.is_empty():
		station = CombineStations.find(&"gauntlet")
	var a: Dictionary = station["anchors"]
	var start: Vector2 = a["dash_start"]
	var finish: Vector2 = a["dash_finish"]
	var cones_start: Vector2 = a["cones_start"]
	var cones_finish: Vector2 = a["cones_finish"]
	_leg([start, finish], DASH_SPEED)
	_dash_end = lap_len
	_leg(CombineGauntletProps.catmull_rom([finish, Vector2(78, -62.5), cones_start], 8), TURN_SPEED)
	_leg(CombineGauntletProps.catmull_rom(station["weave"], 8), WEAVE_SPEED)
	_leg(CombineGauntletProps.catmull_rom([cones_finish, Vector2(78, -21), Vector2(34, -21), Vector2(29.5, -26),
		QUEUE], 6), JOG_SPEED)


func _ready() -> void:
	set_process(not manual)
	for i in COUNT:
		var was_base := GltfSoldierModel.base_body
		var was_loadout := GltfSoldierModel.default_loadout
		GltfSoldierModel.base_body = true
		GltfSoldierModel.default_loadout = null
		var m := GltfSoldierModel.new()
		m.name = "Runner%d" % i
		add_child(m)
		GltfSoldierModel.base_body = was_base
		GltfSoldierModel.default_loadout = was_loadout
		m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
		CombineRecruitLook.dress(m, ("gauntlet_runner_%d" % i).hash())
		m.set_driven(true)
		m.set_armed(false)
		var r := {"model": m, "state": State.QUEUE, "s": 0.0, "t": 0.0, "pos": QUEUE, "yaw": 0.0, "speed": 0.0,
			"way": [], "pace": WALK_SPEED}
		runners.append(r)
		if i == 0:
			r["state"] = State.RUN
			r["s"] = lap_len * 0.45   # out on the weave already when the scene opens
			r["pos"] = at(r["s"])
		else:
			r["pos"] = QUEUE + Vector2(0, 2.0)
			r["way"] = [QUEUE]
		_place(r, 0.0)


func _process(delta: float) -> void:
	step(delta)


## Appends a leg of the lap at `speed`.
func _leg(pts: Array, speed: float) -> void:
	for p: Vector2 in pts:
		if not lap.is_empty():
			if p.distance_to(lap[lap.size() - 1]) < 0.01:
				continue
			lap_len += p.distance_to(lap[lap.size() - 1])
		lap.append(p)
		lap_speeds.append(speed)


## Point `s` metres along the lap.
func at(s: float) -> Vector2:
	var left := clampf(s, 0.0, lap_len)
	for i in range(1, lap.size()):
		var d := lap[i - 1].distance_to(lap[i])
		if left <= d:
			return lap[i - 1].lerp(lap[i], left / maxf(d, 0.0001))
		left -= d
	return lap[lap.size() - 1]


## Pace `s` metres along the lap.
func speed_at(s: float) -> float:
	var left := clampf(s, 0.0, lap_len)
	for i in range(1, lap.size()):
		var d := lap[i - 1].distance_to(lap[i])
		if left <= d:
			return lap_speeds[i]
		left -= d
	return lap_speeds[lap_speeds.size() - 1]


## The start mark is free: nobody in a stance, and the runner ahead is well clear of the dash.
func start_free(me: Dictionary) -> bool:
	for r in runners:
		if r == me:
			continue
		if r["state"] == State.STANCE or (r["state"] == State.RUN and float(r["s"]) < GAP_M):
			return false
	return true


func clap() -> void:
	for r in runners:
		if r["state"] in [State.PARK, State.QUEUE, State.LEAVE]:
			r["state"] = State.CLAP
			r["t"] = 0.0
			r["speed"] = 0.0
			(r["model"] as GltfSoldierModel).play_clip(CLAP_CLIP)


func step(dt: float) -> void:
	for i in runners.size():
		var r: Dictionary = runners[i]
		r["t"] = float(r["t"]) + dt
		var m := r["model"] as GltfSoldierModel
		match r["state"]:
			State.RUN:
				if hold and float(r["s"]) > _dash_end:
					_go(r, State.LEAVE, [PARK[i]], JOG_SPEED)   # off the course now: he is coming
				else:
					var spd := speed_at(r["s"])
					r["s"] = float(r["s"]) + spd * dt
					r["speed"] = spd
					if r["s"] >= lap_len:
						r["pos"] = at(lap_len)
						if hold:
							_go(r, State.LEAVE, [PARK[i]], WALK_SPEED)
						else:
							_go(r, State.QUEUE, [QUEUE], WALK_SPEED)
			State.QUEUE:
				if hold:
					_go(r, State.LEAVE, [PARK[i]], WALK_SPEED)
				elif _follow(r, dt) and start_free(r):
					_go(r, State.TO_MARK, MARK_WAY + [lap[0] - Vector2(0.4, 0)], WALK_SPEED)
			State.TO_MARK:
				if hold:
					_go(r, State.LEAVE, [PARK[i]], WALK_SPEED)
				elif _follow(r, dt):
					r["state"] = State.STANCE
					r["t"] = 0.0
					r["yaw"] = -PI * 0.5
					r["speed"] = 0.0
					m.play_clip(STANCE_CLIP)
			State.STANCE:
				if hold:
					_go(r, State.LEAVE, [PARK[i]], WALK_SPEED)
				elif float(r["t"]) >= STANCE_SECS:
					r["state"] = State.RUN
					r["s"] = 0.0
			State.LEAVE:
				if _follow(r, dt):
					r["state"] = State.PARK
					r["yaw"] = -PI * 0.5   # watching the lane
			State.PARK:
				r["speed"] = 0.0
				if not hold:
					_go(r, State.QUEUE, [QUEUE], WALK_SPEED)
			State.CLAP:
				r["speed"] = 0.0
				if float(r["t"]) >= CLAP_SECS:
					r["state"] = State.PARK
		_place(r, dt)


## Sets `r` off along `way` at `pace` in `state`.
func _go(r: Dictionary, state: State, way: Array, pace: float) -> void:
	r["state"] = state
	r["t"] = 0.0
	r["way"] = way.duplicate()
	r["pace"] = pace


## Walks `r` along its waypoints; true once at the last.
func _follow(r: Dictionary, dt: float) -> bool:
	var way: Array = r.get("way", [])
	var left := float(r.get("pace", WALK_SPEED)) * dt
	while not way.is_empty():
		var p: Vector2 = r["pos"]
		var d: Vector2 = way[0] - p
		if d.length() > 0.001:
			r["yaw"] = atan2(-d.x, -d.y)
		if d.length() > left:
			r["pos"] = p + d.normalized() * left
			r["speed"] = float(r.get("pace", WALK_SPEED))
			return false
		left -= d.length()
		r["pos"] = way[0]
		way.pop_front()
	r["speed"] = 0.0
	return true


func _place(r: Dictionary, dt: float) -> void:
	var m := r["model"] as GltfSoldierModel
	if r["state"] == State.RUN:
		var p := at(r["s"])
		var ahead := at(float(r["s"]) + 0.6)
		if ahead.distance_to(p) > 0.01:
			r["yaw"] = atan2(-(ahead.x - p.x), -(ahead.y - p.y))
		r["pos"] = p
	var pos: Vector2 = r["pos"]
	m.position = Vector3(pos.x, CombineStations.ground_height(pos.x, pos.y), pos.y)
	m.rotation.y = lerp_angle(m.rotation.y, float(r["yaw"]), 1.0 - exp(-12.0 * dt)) if dt > 0.0 else float(r["yaw"])
	if not r["state"] in [State.STANCE, State.CLAP]:
		m.move_unarmed(float(r["speed"]))
	m.advance(dt)


## Where runner `i` is (tests).
func pos_of(i: int) -> Vector2:
	return runners[i]["pos"]


func state_of(i: int) -> State:
	return runners[i]["state"]
