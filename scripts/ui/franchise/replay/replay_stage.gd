class_name ReplayStage
extends Node3D
## The 3D side of the round replay (see BroadcastReplay for the overlay): plays recorded ticks back through the match's own
## SoldierActors and runs a small camera director over them. Read-only on the engine (it only sees recorded snapshots).
##
## Playback: the soldiers' own _process is switched off and driven here with replay-scaled time, so interpolation,
## animation, hits and tracers all slow down together in slow motion. Each recorded tick is pushed at its original
## 0.5 s cadence, and its events (shots, kills) go out through `tick_pushed` so the viewer can run the same effects.
##
## Shots, relative to the key kill at time kt (seconds into the clip):
##   WIDE   start .. kt-2.0   high, wide, slowly closing on the pair
##   TRACK  kt-2.0 .. kt-0.7  low over the shoulder behind the player, following him
##   PUSH   kt-0.7 .. kt+0.9  dolly in on the kill, field of view narrowing, slow motion (0.25x), shake on impact
##   PULL   kt+0.9 .. end     pull back and up to a wide frame
## Reduced animations: no shake, no slow-motion ramp (a steady 0.6x), hard cuts between fixed shots.

signal tick_pushed(events: Array, n: int)
signal impact(n: int)

const TICK_S := 0.5
const SLOW := 0.25
const SLOW_REDUCED := 0.6
const T_TRACK := -2.0
const T_PUSH := -0.7
const T_PULL := 0.9
const SHAKE_TIME := 0.7

var cam: Camera3D
var reduced := false
var clip: Dictionary = {}
var ticks: Array = []
var rt := 0.0               # seconds into the clip (replay time)
var rate := 1.0
var duration := 0.0
var key_time := 0.0
var shake_age := 99.0       # real seconds since the impact
var flash := 0.0
var shot := &"wide"
var done := false

var _actors := {}
var _idx := 0
var _real := 0.0
var _kpos := Vector3.ZERO
var _vpos := Vector3.ZERO
var _p_pos := Vector3.ZERO
var _p_look := Vector3.ZERO
var _p_fov := 40.0
var _fresh := true
var _solids: Array = []     # the arena's prop boxes (ReplayShots)
var _rig: Dictionary = {}   # the chosen shot position (ReplayShots.choose)
var _rig_ok := false
var _rig_t := 0.0           # real seconds since the rig was chosen (slow orbit)
var _rig_cool := 0.0
var _side := 0
var rechooses := 0          # how many times a blocked shot was re-picked (tests)


func _init() -> void:
	cam = Camera3D.new()
	cam.near = 0.3
	cam.far = 700.0
	add_child(cam)


## `actors`: soldier id -> SoldierActor (the live ones; their processing is taken over until `end`).
func begin(p_clip: Dictionary, p_ticks: Array, actors: Dictionary, reduced_motion: bool, arena: ArenaMap = null) -> void:
	_solids = ReplayShots.solids(arena)
	_rig_ok = false
	clip = p_clip
	ticks = p_ticks.duplicate()
	_actors = actors
	reduced = reduced_motion
	# The sim stops on the deciding kill, so a clip can end right at it: hold the last frame (everyone standing where they
	# are, nothing firing) so the push-in and pull-back have their 2 s of tail.
	var key_idx := maxi(int(clip["key_n"]) - int(ticks[0]["n"]), 0)
	while ticks.size() < key_idx + 1 + BestPlay.TAIL_TICKS:
		var last: Dictionary = ticks[ticks.size() - 1]
		var held: Array = []
		for s: Dictionary in last["snaps"]:
			var d := s.duplicate()
			d["prev_pos"] = s["pos"]
			d["firing"] = false
			d["hit_recently"] = false
			held.append(d)
		ticks.append({"n": int(last["n"]) + 1, "snaps": held, "events": []})
	duration = ticks.size() * TICK_S
	key_time = float(key_idx) * TICK_S
	rt = 0.0
	_idx = 0
	shake_age = 99.0
	flash = 0.0
	done = false
	_fresh = true
	for a: SoldierActor in actors.values():
		a.set_process(false)
		a.celebrating = false
		a.show_nameplate = false   # floating callsigns pile up in close shots
		a.set_playback_speed(1.0)
	_push_tick(0, true)
	_idx = 1
	for a: SoldierActor in actors.values():
		a._process(0.0)
	_update_cam(0.0)
	cam.current = true


## Hands the soldiers back to the scene tree (the viewer restores their live state afterwards).
func end() -> void:
	for a: SoldierActor in _actors.values():
		if is_instance_valid(a):
			a.set_process(true)
			a.show_nameplate = true
	_actors = {}
	done = true


## Replay speed at clip time `t`: 1x, easing down to SLOW around the key kill and back.
static func rate_at(t: float, kt: float, reduced_motion := false) -> float:
	if reduced_motion:
		return SLOW_REDUCED
	var i := smoothstep(kt - 1.2, kt - 0.5, t)
	var o := smoothstep(kt + 0.5, kt + 1.2, t)
	return lerpf(1.0, SLOW, i * (1.0 - o))


func progress() -> float:
	return clampf(rt / maxf(duration, 0.01), 0.0, 1.0)


func key_progress() -> float:
	return clampf(key_time / maxf(duration, 0.01), 0.0, 1.0)


func shake_amount() -> float:
	if reduced or shake_age > SHAKE_TIME:
		return 0.0
	return exp(-shake_age * 5.5) * (1.0 - shake_age / SHAKE_TIME)


## Advance by `dt` real seconds (not called while paused).
func update(dt: float) -> void:
	if done:
		return
	_real += dt
	rate = rate_at(rt, key_time, reduced)
	rt += dt * rate
	while _idx < ticks.size() and rt >= float(_idx) * TICK_S:
		_push_tick(_idx, false)
		_idx += 1
	var sdt := dt * rate
	for a: SoldierActor in _actors.values():
		a._process(sdt)
	shake_age += dt
	flash = maxf(flash - dt * 4.0, 0.0)
	_update_cam(dt)
	if rt >= duration:
		done = true


func _push_tick(i: int, snap: bool) -> void:
	var tk: Dictionary = ticks[i]
	for s: Dictionary in tk["snaps"]:
		var a: SoldierActor = _actors.get(int(s["id"]))
		if a == null:
			continue
		if snap:
			a.snap_to(s["pos"])
			var d: Dictionary = s.duplicate()
			d["prev_pos"] = s["pos"]
			d["firing"] = false
			d["hit_recently"] = false
			a.push_snapshot(d)
		else:
			a.push_snapshot(s)
	var evs: Array = tk["events"]
	for e: Dictionary in evs:
		if e["t"] == "kill" and int(tk["n"]) == int(clip["key_n"]) and int(e["victim"]) == int(clip["victim"]):
			_impact()
		elif e["t"] == "hill" and int(tk["n"]) == int(clip["key_n"]) and int(clip["victim"]) < 0:
			_impact()
	if not snap:
		tick_pushed.emit(evs, int(tk["n"]))


func _impact() -> void:
	shake_age = 0.0
	if not reduced:
		flash = 1.0
	impact.emit(int(clip["key_n"]))


# --- camera director -------------------------------------------------------------------------------------

func _update_cam(dt: float) -> void:
	var ka: SoldierActor = _actors.get(int(clip["killer"]))
	var va: SoldierActor = _actors.get(int(clip["victim"]))
	if ka != null:
		_kpos = ka.position
	var focus: Vector2 = clip["focus"]
	_vpos = va.position if va != null else Vector3(focus.x, 0.0, focus.y)
	_plates()
	var t := rt
	var s: StringName = &"wide"
	if t >= key_time + T_PULL:
		s = &"pull"
	elif t >= key_time + T_PUSH:
		s = &"push"
	elif t >= key_time + T_TRACK:
		s = &"track"
	if s != shot or _fresh:
		shot = s
		_fresh = true
	if s in [&"track", &"push"]:
		_rig_cool = maxf(_rig_cool - dt, 0.0)
		_rig_t += dt
		if not _rig_ok:
			_pick()
		elif _rig_cool <= 0.0 and not _rig_valid(_rig_pos(_push_u(t), _orbit())):
			_pick()   # blocked: cut to the next best position
	var pose := _pose(s, t)
	var pos: Vector3 = pose["pos"]
	var look: Vector3 = pose["look"]
	var fov: float = pose["fov"]
	if _fresh or reduced:
		_p_pos = pos
		_p_look = look
		_p_fov = fov
		_fresh = false
	else:
		var k := 1.0 - exp(-12.0 * dt)
		_p_pos = _p_pos.lerp(pos, k)
		_p_look = _p_look.lerp(look, k)
		_p_fov = lerpf(_p_fov, fov, k)
	pos = _p_pos
	pos.y = maxf(pos.y, 1.0)
	cam.global_position = pos
	cam.look_at(_p_look, Vector3.UP)
	cam.fov = _p_fov
	var sh := shake_amount()
	if sh > 0.0:
		var q := _real * 61.0
		cam.global_position += Vector3(sin(q * 1.3), sin(q * 1.7 + 1.0), sin(q * 1.1 + 2.0)) * 0.14 * sh
		cam.rotate_object_local(Vector3.RIGHT, sin(q * 1.9) * 0.022 * sh)
		cam.rotate_object_local(Vector3.UP, sin(q * 1.5 + 0.7) * 0.022 * sh)
		cam.rotate_object_local(Vector3.FORWARD, sin(q * 1.2 + 1.9) * 0.03 * sh)
		cam.fov = _p_fov - 3.0 * sh


## Only the featured player's nameplate (and the victim's around the kill) stays on: stacked callsigns are unreadable.
func _plates() -> void:
	var kid := int(clip["killer"])
	var vid := int(clip["victim"])
	var near_kill := rt >= key_time - 0.6 and rt <= key_time + 1.6
	for id in _actors:
		(_actors[id] as SoldierActor).show_nameplate = id == kid or (id == vid and near_kill)


func _aspect() -> float:
	if is_inside_tree():
		var sz := get_viewport().get_visible_rect().size
		if sz.y > 0.0:
			return sz.x / sz.y
	return 16.0 / 9.0


## Chooses the shot position for the track and push-in (and again whenever it gets blocked).
func _pick() -> void:
	var prev := _side
	_rig = ReplayShots.choose(_solids, _kpos, _vpos, {"bounds": Rect2(-48, -30, 96, 60), "aspect": _aspect(), "prefer_side": prev})
	_rig_ok = true
	_rig_t = 0.0
	_rig_cool = 0.4
	_side = int(_rig["side"])
	if prev != 0 or shot == &"push":
		rechooses += 1
	_fresh = true


## 0 on the track shot, 0..1 through the push-in.
func _push_u(t: float) -> float:
	if t < key_time + T_PUSH:
		return 0.0
	if reduced:
		return 1.0
	return _ease(clampf((t - (key_time + T_PUSH)) / (T_PULL - T_PUSH), 0.0, 1.0))


## Slow orbit around the pair (radians), off in reduced motion.
func _orbit() -> float:
	return 0.0 if reduced else float(_rig.get("side", 1)) * deg_to_rad(3.0) * _rig_t


func _rig_pos(u: float, orbit: float) -> Vector3:
	var off: Vector2 = (_rig["off"] as Vector2).rotated(orbit)
	var scale := lerpf(1.0, ReplayShots.PUSH_END_SCALE, u)
	var h := lerpf(float(_rig["h"]), ReplayShots.PUSH_END_HEIGHT, u)
	return ReplayShots.place(_kpos, _vpos, _rig["anchor"], off, scale, h)


func _rig_valid(p: Vector3) -> bool:
	if not ReplayShots.camera_clear(_solids, p):
		return false
	return not ReplayShots.blocked(_solids, p, _kpos + Vector3(0, ReplayShots.CHEST, 0)) 		and not ReplayShots.blocked(_solids, p, _vpos + Vector3(0, ReplayShots.CHEST, 0))


## Camera pose of shot `s` at clip time `t`: {pos, look, fov}.
func _pose(s: StringName, t: float) -> Dictionary:
	var d := _vpos - _kpos
	d.y = 0.0
	d = d.normalized() if d.length() >= 0.5 else Vector3(0, 0, 1)
	var mid := (_kpos + _vpos) * 0.5
	var span := maxf(_kpos.distance_to(_vpos), 6.0)
	match s:
		&"wide":
			var u := 0.0 if reduced else clampf(t / maxf(key_time + T_TRACK, 0.5), 0.0, 1.0)
			var back := lerpf(1.0, 0.8, u)
			return {"pos": mid + Vector3(0, 22.0 + span * 0.15, -(28.0 + span * 0.2)) * back, "look": mid + Vector3(0, 1.0, 0), "fov": lerpf(40.0, 36.0, u)}
		&"track", &"push":
			var u2 := _push_u(t)
			return {"pos": _rig_pos(u2, _orbit()), "look": ReplayShots.aim(_kpos, _vpos, u2), "fov": ReplayShots.fov_for(_kpos, _vpos, u2)}
		_:
			var u4 := 1.0 if reduced else _ease(clampf((t - (key_time + T_PULL)) / maxf(duration - (key_time + T_PULL), 0.5), 0.0, 1.0))
			var close := _rig_pos(1.0, _orbit())
			var side := float(_rig.get("side", 1)) if _rig_ok else 1.0
			var high := mid + Vector3(0, 14.0 + span * 0.2, 0) + (-d).rotated(Vector3.UP, side * deg_to_rad(65.0)) * (12.0 + span * 0.35)
			return {"pos": close.lerp(high, u4), "look": ReplayShots.aim(_kpos, _vpos, 1.0).lerp(mid + Vector3(0, 0.8, 0), u4), "fov": lerpf(ReplayShots.fov_for(_kpos, _vpos, 1.0), 40.0, u4)}


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
