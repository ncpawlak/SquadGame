class_name BroadcastCamera
extends Node3D
## Broadcast camera rig for the 3D match viewer. Engine-independent: it is fed plain dictionaries.
##
## Convention: sim metres (x, y) -> world (x, 0, y). The camera sits on the +z sideline (`sideline` = 1) looking
## toward -z, so +x is screen right and +y (sim) is toward the bottom of the screen, exactly like the old 2D view.
##
## Usage:
##   var cam := BroadcastCamera.new(); add_child(cam)
##   cam.setup(Rect2(-48, -30, 96, 60), Vector2.ZERO)
##   cam.set_mode(BroadcastCamera.Mode.BROADCAST)
##   each frame: cam.update(delta, [{pos=Vector2, team=0, alive=true, hp=1.0, firing=false, id=3}, ...])
##   on shots / kills / captures: cam.notify_event(&"shot" / &"kill" / &"capture", Vector2)
##
## The camera pose is a damped state (target, distance, pitch, yaw, fov), so every mode switch is a smooth blend.
## Distance is always solved exactly for the current orientation ("fit"), so zoom is a pure function of how
## spread out the soldiers are, never a guess.

enum Mode { BROADCAST, TACTICAL, FOLLOW, CINEMATIC }

# ---- tunables ---------------------------------------------------------------------------------------------
## Vertical field of view in degrees (horizontal follows the viewport aspect, so 16:9 and 21:9 both work).
@export var fov := 38.0
## Camera side: 1 = +z sideline (default), -1 = opposite sideline (view rotated 180 degrees).
@export var sideline := 1.0
## Broadcast pitch (degrees below horizontal) and extra yaw (degrees) for a less flat three-quarter angle.
@export var broadcast_pitch := 50.0
@export var broadcast_yaw := 0.0
## Fraction of the half-frame kept free on each side (x, y). The y part leaves room for a HUD bar top/bottom.
@export var frame_margin := Vector2(0.07, 0.13)
## Extra metres kept around the outermost soldiers.
@export var frame_pad := 5.0
## Closest the broadcast camera gets (centre-to-target distance in metres).
@export var min_distance := 17.0
## Action weights for the framing centroid.
@export var hill_weight := 2.0
@export var firing_weight := 1.0
@export var shot_weight := 1.5
@export var shot_memory := 1.4
@export var kill_weight := 3.0
## 0 = centre on the weighted action centroid, 1 = centre on the bounding box of live soldiers.
@export var bbox_blend := 0.35
## Dead zone: the focus point only moves once the desired point leaves this radius (metres); zoom has a
## relative dead zone (zooming in only after the fit has shrunk by this fraction).
@export var pan_deadzone := 2.5
@export var zoom_deadzone := 0.08
@export var zoom_headroom := 1.05
## Damping (seconds, critically damped): pan, zoom out (fast, keeps everyone visible), zoom in (slow), angles.
@export var pan_time := 0.9
@export var zoom_out_time := 0.5
@export var zoom_in_time := 1.4
@export var angle_time := 0.8
## Mode blend: smoothing time used while switching modes, and how long that lasts.
@export var transition_smooth := 0.8
@export var transition_time := 1.4
## Follow mode.
@export var follow_distance := 22.0
@export var follow_pitch := 52.0
@export var follow_time := 0.45
## Cinematic cut.
@export var cine_distance := 20.0
@export var cine_pitch := 34.0
@export var cine_hold := 1.7
@export var cine_cooldown := 7.0
@export var cine_in_time := 0.55
@export var cine_out_time := 0.9
## Pitch of the tactical view (90 = straight down).
@export var tactical_pitch := 90.0
## 0 = read the aspect from the viewport; otherwise force it (tests).
@export var aspect_override := 0.0
## Soldier height used so heads, not just feet, stay in frame.
@export var soldier_height := 2.4   # 1.9 m soldier drawn at 1.25x plus the nameplate

var mode: int = Mode.BROADCAST
var camera: Camera3D

var _bounds := Rect2(-48, -30, 96, 60)
var _hill := Vector2.ZERO
var _s := PackedFloat64Array([0, 0, 0, 40, 0.87, 0, 0.66])  # tx, ty, tz, dist, pitch(rad), yaw(rad), fov(rad)
var _v := PackedFloat64Array([0, 0, 0, 0, 0, 0, 0])
var _focus := Vector2.ZERO        # committed pan goal (after dead zone)
var _dist_goal := 40.0            # committed zoom goal
var _need_snap := true
var _trans := 0.0
var _events: Array = []           # {pos, age, w}
var _cine_t := -1.0               # >= 0 while a cut is playing
var _cine_pos := Vector2.ZERO
var _cine_cool := 0.0
var _follow_id: Variant = null
var _follow_pos := Vector2.ZERO
var _last_live: Array = []
var cuts_started := 0
var _cine_from := 40.0
var _cine_settle := 0.0

func _init() -> void:
	camera = Camera3D.new()
	camera.far = 600.0
	camera.near = 0.5
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(camera)

# ---- API --------------------------------------------------------------------------------------------------
func setup(bounds: Rect2, hill_center: Vector2) -> void:
	_bounds = bounds
	_hill = hill_center
	_need_snap = true

func set_mode(m: int, snap := false) -> void:
	if m == mode:
		return
	mode = m
	_trans = transition_time
	_cine_t = -1.0
	if snap:
		_need_snap = true

## Follow one soldier (matched against the `id` key, or the array index when no id is given). Switches mode.
func follow(id: Variant) -> void:
	_follow_id = id
	set_mode(Mode.FOLLOW)

func notify_event(kind: StringName, pos: Vector2) -> void:
	match kind:
		&"shot":
			_events.append({"pos": pos, "age": 0.0, "w": shot_weight})
		&"kill":
			_events.append({"pos": pos, "age": 0.0, "w": kill_weight})
			_try_cut(pos)
		&"capture":
			_try_cut(pos)

func snap() -> void:
	_need_snap = true

## Clutch moment: a short punch-in (narrower fov) and shake, then back to normal. Visual only; the damped state is untouched.
## `strength` 0..1 is the envelope the viewer drives (see MatchViewer3D.clutch_envelope); 0 = off.
var punch_strength := 0.0
var punch_fov_cut := 0.14
var punch_shake := 0.045

func punch(strength: float) -> void:
	punch_strength = clampf(strength, 0.0, 1.0)

func is_cutting() -> bool:
	return _cine_t >= 0.0 or _cine_settle > 0.0

## Normalised device coords of a world point under the current pose (x, y in [-1, 1] when on screen, z = depth).
## Pure maths, no viewport needed, so tests can run headless.
func to_ndc(p: Vector3) -> Vector3:
	var b := _basis(_s[4], _s[5])
	var cam_pos := Vector3(_s[0], _s[1], _s[2]) + b.z * _s[3]
	var rel := p - cam_pos
	var depth := -rel.dot(b.z)
	var th := tan(_s[6] * 0.5)
	var asp := _aspect()
	return Vector3(rel.dot(b.x) / (depth * th * asp), rel.dot(b.y) / (depth * th), depth)

func get_state() -> Dictionary:
	return {"target": Vector3(_s[0], _s[1], _s[2]), "distance": _s[3], "pitch": rad_to_deg(_s[4]), "yaw": rad_to_deg(_s[5]), "fov": rad_to_deg(_s[6])}

# ---- per-frame --------------------------------------------------------------------------------------------
func update(delta: float, soldiers: Array) -> void:
	delta = clampf(delta, 0.0001, 0.1)
	_cine_cool = maxf(0.0, _cine_cool - delta)
	_cine_settle = maxf(0.0, _cine_settle - delta)
	_trans = maxf(0.0, _trans - delta)
	for e in _events:
		e.age += delta
	_events = _events.filter(func(e): return e.age < shot_memory)
	if _cine_t >= 0.0:
		_cine_t += delta
		if _cine_t > cine_hold:
			_cine_t = -1.0
			_cine_settle = cine_out_time * 3.0

	var live: Array = []
	for i in soldiers.size():
		var sd: Dictionary = soldiers[i]
		if sd.get("alive", true):
			live.append(sd)
	_last_live = live

	var goal_pitch := deg_to_rad(broadcast_pitch)
	var goal_yaw := _yaw0()
	var goal_fov := deg_to_rad(fov)
	var raw_target := _bounds.get_center()
	var smooth_pan := pan_time
	var smooth_out := zoom_out_time
	var smooth_in := zoom_in_time
	var use_deadzone := true
	var fit_dist := 0.0
	var cutting := _cine_t >= 0.0

	match mode:
		Mode.TACTICAL:
			goal_pitch = deg_to_rad(tactical_pitch)
			goal_yaw = _yaw0(false)
			raw_target = _bounds.get_center()
			use_deadzone = false
			fit_dist = _fit_points(_bounds_points(), raw_target, goal_pitch, goal_yaw, goal_fov, frame_margin * 0.4, 0.0)
		Mode.FOLLOW:
			goal_pitch = deg_to_rad(follow_pitch)
			var fp: Variant = _find_follow(soldiers)
			if fp != null:
				_follow_pos = fp
			raw_target = _follow_pos
			use_deadzone = false
			fit_dist = follow_distance
			smooth_pan = follow_time
			smooth_out = 0.6
			smooth_in = 0.6
		_:  # BROADCAST, CINEMATIC
			raw_target = _action_target(live)
			fit_dist = 0.0
			if cutting and mode == Mode.CINEMATIC:
				raw_target = _cine_pos
				goal_pitch = deg_to_rad(cine_pitch)
				use_deadzone = false
				fit_dist = clampf(minf(cine_distance, _cine_from * 0.6), 11.0, cine_distance)
				smooth_pan = cine_in_time
				smooth_out = cine_in_time
				smooth_in = cine_in_time
			elif mode == Mode.CINEMATIC and _cine_cool > cine_cooldown - cine_hold - 1.5:
				# easing back after a cut
				smooth_pan = cine_out_time
				smooth_in = cine_out_time
				smooth_out = cine_out_time

	raw_target = _clamp_to_bounds(raw_target)

	# commit pan goal with dead zone
	if _need_snap or not use_deadzone:
		_focus = raw_target
	else:
		var d := raw_target - _focus
		var l := d.length()
		if l > pan_deadzone:
			_focus = _focus + d / l * (l - pan_deadzone * 0.5)

	# zoom goal: exact fit around the committed focus
	if mode == Mode.BROADCAST or (mode == Mode.CINEMATIC and not cutting):
		var pts := _soldier_points(live)
		if pts.is_empty():
			pts = _bounds_points()
		var need := _fit_points(pts, _focus, goal_pitch, goal_yaw, goal_fov, frame_margin, frame_pad)
		fit_dist = clampf(need, min_distance, maxf(min_distance, _fit_points(_bounds_points(), _focus, goal_pitch, goal_yaw, goal_fov, frame_margin * 0.5, 0.0)))
		var g := fit_dist * zoom_headroom
		if _need_snap or g > _dist_goal or g < _dist_goal * (1.0 - zoom_deadzone):
			_dist_goal = g
	else:
		_dist_goal = fit_dist

	var tr := _trans > 0.0
	if tr:
		smooth_pan = maxf(smooth_pan, transition_smooth)
		smooth_out = maxf(smooth_out, transition_smooth)
		smooth_in = maxf(smooth_in, transition_smooth)

	if _need_snap:
		_s = PackedFloat64Array([_focus.x, 0, _focus.y, _dist_goal, goal_pitch, goal_yaw, goal_fov])
		_v.fill(0.0)
		_need_snap = false
	else:
		var at := maxf(angle_time, transition_smooth if tr else 0.0)
		_smooth(0, _focus.x, smooth_pan, delta)
		_smooth(2, _focus.y, smooth_pan, delta)
		_smooth(1, 0.0, smooth_pan, delta)
		_smooth(3, _dist_goal, smooth_out if _dist_goal > _s[3] else smooth_in, delta)
		_smooth(4, goal_pitch, at, delta)
		_smooth(5, _s[5] + angle_difference(_s[5], goal_yaw), at, delta)
		_smooth(6, goal_fov, at, delta)

	# Safety net: whatever the damping did, never let a live soldier leave the frame in steady broadcast.
	if (mode == Mode.BROADCAST or (mode == Mode.CINEMATIC and not cutting)) and not tr and _cine_settle <= 0.0:
		var hard := _fit_points(_soldier_points(live), Vector3(_s[0], _s[1], _s[2]), _s[4], _s[5], _s[6], Vector2(0.015, 0.015), 0.0, true)
		if hard > _s[3]:
			_s[3] = hard
			_v[3] = maxf(_v[3], 0.0)

	_apply()

# ---- internals --------------------------------------------------------------------------------------------
func _yaw0(with_extra := true) -> float:
	var y := 0.0 if sideline >= 0.0 else PI
	if with_extra:
		y += deg_to_rad(broadcast_yaw) * (1.0 if sideline >= 0.0 else -1.0)
	return y

func _try_cut(pos: Vector2) -> void:
	if mode != Mode.CINEMATIC or _cine_cool > 0.0 or _cine_t >= 0.0:
		return
	_cine_t = 0.0
	_cine_from = _s[3]
	_cine_pos = pos
	_cine_cool = cine_cooldown
	cuts_started += 1

func _find_follow(soldiers: Array) -> Variant:
	for i in soldiers.size():
		var sd: Dictionary = soldiers[i]
		if sd.get("id", i) == _follow_id:
			return sd.pos
	return null

func _action_target(live: Array) -> Vector2:
	var wsum := 0.0
	var acc := Vector2.ZERO
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sd in live:
		var p: Vector2 = sd.pos
		var w := 1.0 + (firing_weight if sd.get("firing", false) else 0.0)
		acc += p * w
		wsum += w
		lo = lo.min(p)
		hi = hi.max(p)
	for e in _events:
		var w: float = e.w * (1.0 - e.age / shot_memory)
		acc += e.pos * w
		wsum += w
	if hill_weight > 0.0:
		acc += _hill * hill_weight
		wsum += hill_weight
	if wsum <= 0.0:
		return _bounds.get_center()
	var centroid := acc / wsum
	if live.is_empty():
		return centroid
	return centroid.lerp((lo + hi) * 0.5, bbox_blend)

func _clamp_to_bounds(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, _bounds.position.x, _bounds.end.x), clampf(p.y, _bounds.position.y, _bounds.end.y))

func _bounds_points() -> Array:
	var r := _bounds
	return [Vector3(r.position.x, 0, r.position.y), Vector3(r.end.x, 0, r.position.y),
		Vector3(r.position.x, 0, r.end.y), Vector3(r.end.x, 0, r.end.y)]

func _soldier_points(live: Array) -> Array:
	var pts: Array = []
	for sd in live:
		var p: Vector2 = sd.pos
		pts.append(Vector3(p.x, 0, p.y))
		pts.append(Vector3(p.x, soldier_height, p.y))
	return pts

static func _basis(pitch: float, yaw: float) -> Basis:
	var h := Vector3(sin(yaw), 0, -cos(yaw))
	var fwd := h * cos(pitch) + Vector3(0, -sin(pitch), 0)
	var up := h * sin(pitch) + Vector3(0, cos(pitch), 0)
	var right := h.cross(Vector3.UP)
	return Basis(right, up, -fwd)

func _aspect() -> float:
	if aspect_override > 0.0:
		return aspect_override
	if is_inside_tree():
		var s := get_viewport().get_visible_rect().size
		if s.y > 0.0:
			return s.x / s.y
	return 16.0 / 9.0

## Smallest distance at which every point sits inside the frame (exact for a fixed orientation).
func _fit_points(pts: Array, target, pitch: float, yaw: float, vfov: float, margin: Vector2, pad: float, from_state := false) -> float:
	var t3: Vector3 = target if target is Vector3 else Vector3(target.x, 0, target.y)
	var b := _basis(pitch, yaw)
	var ty := tan(vfov * 0.5) * (1.0 - margin.y)
	var tx := tan(vfov * 0.5) * _aspect() * (1.0 - margin.x)
	var pad_y := pad * maxf(sin(pitch), 0.3)
	var need := 0.0
	for p in pts:
		var rel: Vector3 = p - t3
		var f := -rel.dot(b.z)
		need = maxf(need, (absf(rel.dot(b.x)) + pad) / tx - f)
		need = maxf(need, (absf(rel.dot(b.y)) + pad_y) / ty - f)
	return need

func _smooth(i: int, goal: float, st: float, dt: float) -> void:
	var omega := 2.0 / maxf(st, 0.0001)
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := _s[i] - goal
	var temp := (_v[i] + omega * change) * dt
	_v[i] = (_v[i] - omega * temp) * e
	_s[i] = goal + (change + temp) * e

func _apply() -> void:
	var b := _basis(_s[4], _s[5])
	global_transform = Transform3D(b, Vector3(_s[0], _s[1], _s[2]))
	camera.position = Vector3(0, 0, _s[3])
	camera.fov = rad_to_deg(_s[6]) * (1.0 - punch_fov_cut * punch_strength)
	if punch_strength > 0.0:
		var t := Time.get_ticks_msec() * 0.001
		var k := punch_shake * punch_strength * _s[3] * 0.1
		camera.position += Vector3(sin(t * 61.0), sin(t * 47.0 + 1.3), 0.0) * k
	else:
		camera.position = Vector3(0, 0, _s[3])
