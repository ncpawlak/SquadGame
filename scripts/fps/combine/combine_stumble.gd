class_name CombineStumble
extends RefCounted
## The dash stumble (same foot twice): a procedural trip laid over his run, since the unarmed gaits have no stumble
## clip and the hit reactions are rifle poses. He pitches forward and drops (the trip), rolls toward the foot he
## double-stepped, takes a smaller catch step (the hitch), and comes back up into the run. Only the model's local
## pitch, roll and height move: never his yaw or position, so he stays on the lane line.
##   s.start(foot)   s.step(dt)   s.active()   s.pose() -> {pitch (rad, negative = forward), roll, dip (m)}

const SECS := 0.65
## The trip peaks at TRIP_AT of SECS, the catch step at CATCH_AT.
const TRIP_AT := 0.22
const CATCH_AT := 0.55
const PITCH := deg_to_rad(24.0)
const ROLL := deg_to_rad(7.0)
const DIP := 0.12
## The catch step's share of the trip.
const CATCH := 0.35

var t := -1.0
var foot := 0


func start(p_foot: int) -> void:
	t = 0.0
	foot = p_foot


func step(dt: float) -> void:
	if t >= 0.0:
		t += dt
		if t >= SECS:
			t = -1.0


func active() -> bool:
	return t >= 0.0


func reset() -> void:
	t = -1.0


## How far into the trip he is, 0..1.
func weight() -> float:
	if t < 0.0:
		return 0.0
	var u := t / SECS
	var w := ease(u / TRIP_AT, 0.4) if u < TRIP_AT else 1.0 - smoothstep(TRIP_AT, 1.0, u)
	return clampf(w + CATCH * maxf(0.0, 1.0 - absf(u - CATCH_AT) / 0.12), 0.0, 1.0)


func pose() -> Dictionary:
	var w := weight()
	var side := 1.0 if foot == 0 else -1.0   # rotation.z > 0 leans him left
	return {"pitch": -PITCH * w, "roll": ROLL * w * side, "dip": DIP * w}


## Lays the pose on `model` (the actor's model: its local transform under the actor, which owns yaw and position).
func apply(model: Node3D) -> void:
	if model == null:
		return
	var p := pose()
	model.rotation.x = p["pitch"]
	model.rotation.z = p["roll"]
	model.position.y = -p["dip"]
