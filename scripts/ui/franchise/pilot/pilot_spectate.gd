class_name PilotSpectate
extends RefCounted
## Player mode after he dies: the camera pulls back off his shoulder onto his body through the death animation and holds
## on him lying there for DEATH_HOLD seconds, then follows a living teammate over the shoulder (left / right click to
## switch) until his squad respawns and he plays again. A teammate followed who goes down stays on screen a moment, then
## the camera moves to the next one; with nobody left standing it stays on his body.

const DEATH_HOLD := 3.5
## The death camera: back and up from his body, slowly circling it, eased in over PULL_S.
const DEATH_BACK := 4.2
const DEATH_UP := 2.4
const ORBIT := 0.12
const PULL_S := 1.2
## Moving the camera to a new teammate takes this long.
const SWITCH_S := 0.6
const LOST_S := 1.5
const FOLLOW_PITCH := -0.12

var mode: PilotMode
var dead := false
var died_at := 0.0
var killer_id := -1
var headshot := false
## The teammate followed (-1: his own body).
var subject := -1
var _yaw := 0.0
var _lost_at := -1.0
var _from := Transform3D()
var _blend := 1.0
var _blend_s := PULL_S


func _init(m: PilotMode) -> void:
	mode = m


## He just went down (killer_id / headshot are already set by the kill event of this frame).
func begin(now: float) -> void:
	dead = true
	died_at = now
	subject = -1
	_lost_at = -1.0
	_yaw = mode.body.yaw
	_ease_from(PULL_S)


## He is back in (his squad respawned or a new round began).
func end() -> void:
	dead = false
	subject = -1
	killer_id = -1
	headshot = false


func spectating() -> bool:
	return dead and subject >= 0


## Living teammates the camera can follow, in squad order.
func teammates() -> Array[int]:
	var out: Array[int] = []
	var c := mode.pilot.combatant()
	if c == null:
		return out
	for t: MatchEngine.Combatant in mode.viewer.engine.squads[c.team]:
		if t.alive and t != c and mode.viewer.actors.has(t.soldier.id):
			out.append(t.soldier.id)
	return out


## The next (step 1) or previous (-1) living teammate; nothing to do before the hold is over or with nobody standing.
func cycle(step: int) -> void:
	var ids := teammates()
	if not spectating() or ids.is_empty():
		return
	var at := ids.find(subject)
	_follow(ids[posmod(at + step, ids.size())] if at >= 0 else ids[0])


func update(now: float, delta: float) -> void:
	_blend = minf(_blend + delta / _blend_s, 1.0)
	if now - died_at >= DEATH_HOLD:
		_pick(now)
	var want := _follow_view(delta) if subject >= 0 else _death_view(delta)
	var t := ease(_blend, -2.0)
	mode.camera.global_transform = _from.interpolate_with(want, t) if t < 1.0 else want
	mode.camera.fov = PilotMode.FOV


## Keep (or find) a living teammate to follow.
func _pick(now: float) -> void:
	var ids := teammates()
	if subject >= 0 and subject in ids:
		_lost_at = -1.0
		return
	if subject >= 0 and _lost_at < 0.0:
		_lost_at = now
	if subject >= 0 and now - _lost_at < LOST_S:
		return
	if ids.is_empty():
		return
	var body := mode.viewer.actors.get(mode.pilot.soldier_id) as SoldierActor
	var best := ids[0]
	if body != null and subject < 0:
		for id in ids:
			if (mode.viewer.actors[id] as SoldierActor).position.distance_to(body.position) \
					< (mode.viewer.actors[best] as SoldierActor).position.distance_to(body.position):
				best = id
	_follow(best)


func _follow(id: int) -> void:
	if id == subject:
		return
	var a := mode.viewer.actors.get(id) as SoldierActor
	if subject < 0 and a != null:
		_yaw = a.rotation.y
	subject = id
	_lost_at = -1.0
	_ease_from(SWITCH_S)


func _ease_from(secs: float) -> void:
	_from = mode.camera.global_transform
	_blend = 0.0
	_blend_s = secs


func _death_view(delta: float) -> Transform3D:
	var a := mode.viewer.actors.get(mode.pilot.soldier_id) as SoldierActor
	var at := a.position if a != null else mode.body.position
	_yaw += ORBIT * delta
	var pivot := at + Vector3(0, 0.5, 0)
	var want := mode.clear_view(pivot, pivot + Basis(Vector3.UP, _yaw) * Vector3(0, DEATH_UP, DEATH_BACK))
	return Transform3D.IDENTITY.translated(want).looking_at(pivot, Vector3.UP)


func _follow_view(delta: float) -> Transform3D:
	var a := mode.viewer.actors.get(subject) as SoldierActor
	if a == null:
		return mode.camera.global_transform
	_yaw = lerp_angle(_yaw, a.rotation.y, 1.0 - exp(-4.0 * delta))
	var basis := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, FOLLOW_PITCH)
	var pivot := a.position + Vector3(0, PilotMode.EYE, 0)
	var want := pivot + basis * Vector3(PilotMode.CAM_RIGHT, PilotMode.CAM_UP, PilotMode.CAM_BACK)
	return Transform3D(basis, mode.clear_view(pivot, want))
