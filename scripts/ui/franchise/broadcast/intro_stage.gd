class_name IntroStage
extends Node3D
## The 3D side of the broadcast intro (see BroadcastIntro): a camera that flies over the real arena (stands, logos, the
## soldiers lined up on their spawn zones) along a smooth path, ending in the broadcast camera's own pose so the hand-over
## is seamless. It owns one Camera3D that the viewer makes current for the whole intro. Read-only on the engine.
##
## Path: keyframes (time as a share of the intro, position, look-at target, fov) joined by a Catmull-Rom spline.

var cam: Camera3D
var reduced := false

var spot: IntroSpotlight   # the star spotlight beats (null when the intro has none)
var lineup: IntroLineup    # the 3D team line-ups (null: the overlay draws 2D rows)
var lineup_team := -1
var lineup_anchors: Array = []

var _keys: Array = []   # [{t, pos, look, fov}]
var _total := 1.0
var _t := 0.0


func _init() -> void:
	cam = Camera3D.new()
	cam.near = 0.3
	cam.far = 700.0
	add_child(cam)


## `total`: intro length in seconds. `finish_t`: when the final glide starts (the FINISH beat). `end_xf` / `end_fov`: the
## broadcast camera's pose to land on. `bounds`: the field rect (x, z).
func begin(total: float, finish_t: float, end_xf: Transform3D, end_fov: float, reduced_motion: bool) -> void:
	_total = total
	_t = 0.0
	reduced = reduced_motion
	var end_look := end_xf.origin - end_xf.basis.z * 40.0
	var f := finish_t / total
	var f2 := (finish_t + 0.4) / total
	if reduced:
		_keys = [{"t": 0.0, "pos": end_xf.origin, "look": end_look, "fov": end_fov}, {"t": 1.0, "pos": end_xf.origin, "look": end_look, "fov": end_fov}]
	else:
		# high sweep over the stands, a slow pass along the touchline, a low move between the two squads, a wide
		# orbit under the cards, then the glide onto the broadcast pose
		_keys = [
			{"t": 0.0, "pos": Vector3(-95, 46, -88), "look": Vector3(-10, 2, 0), "fov": 46.0},
			{"t": f * 0.17, "pos": Vector3(-30, 30, -70), "look": Vector3(0, 2, 0), "fov": 42.0},
			{"t": f * 0.34, "pos": Vector3(24, 22, -52), "look": Vector3(8, 2, 0), "fov": 40.0},
			{"t": f * 0.58, "pos": Vector3(0, 12, -36), "look": Vector3(0, 2.5, 4), "fov": 40.0},
			{"t": f * 0.78, "pos": Vector3(-30, 16, -34), "look": Vector3(0, 1.5, 0), "fov": 40.0},
			{"t": f, "pos": Vector3(34, 20, -40), "look": Vector3(0, 1, 0), "fov": 42.0},
			{"t": f2, "pos": Vector3(34, 20, -40) .lerp(end_xf.origin, 0.25), "look": Vector3(0, 1, 0).lerp(end_look, 0.3), "fov": 41.0},
			{"t": 1.0, "pos": end_xf.origin, "look": end_look, "fov": end_fov},
		]
	_apply(0.0)
	cam.current = true


## The star spotlight beats: `windows` [{t0, t1, id, team}] in intro seconds, `actors` soldier id -> SoldierActor, `rings`
## the two team colours. While a window is on, the spotlight owns the camera and the arena lights.
func attach_spotlight(arena: Arena3D, actors: Dictionary, rings: Array, windows: Array, low_quality: bool) -> void:
	spot = IntroSpotlight.new()
	spot.setup(arena, actors, rings, windows, low_quality, reduced)
	add_child(spot)


## The 3D team line-ups (see IntroLineup): `fives` [[Soldier] home, [Soldier] away], `kits` [{main, trim, base}] per team,
## `windows` BroadcastIntro.lineup_windows(). They own the camera while a window is on.
func attach_lineup(arena: Arena3D, actors: Dictionary, fives: Array, kits: Array, rings: Array, windows: Array, low_quality: bool) -> void:
	lineup = IntroLineup.new()
	add_child(lineup)
	lineup.setup(arena, actors, fives, kits, rings, windows, low_quality, reduced)


## Puts the camera where the path is `t` seconds into the intro (the overlay's clock, so skipping stays in step).
## While a 3D line-up is on, `lineup_team` is its team and `lineup_anchors` the viewport px of the five's feet.
func seek(t: float) -> void:
	_t = t
	lineup_team = -1
	lineup_anchors = []
	if lineup != null and lineup.update(t):
		cam.global_transform = lineup.cam_xf
		cam.fov = lineup.cam_fov
		lineup_team = lineup.active_team()
		for p: Vector3 in lineup.chip_points():
			lineup_anchors.append(cam.unproject_position(p))
		return
	if spot != null and spot.update(t):
		cam.global_transform = spot.cam_xf
		cam.fov = spot.cam_fov
		return
	_apply(clampf(_t / _total, 0.0, 1.0))


func _apply(u: float) -> void:
	var n := _keys.size()
	var i := 0
	while i < n - 2 and u > float(_keys[i + 1]["t"]):
		i += 1
	var k1: Dictionary = _keys[i]
	var k2: Dictionary = _keys[mini(i + 1, n - 1)]
	var span := maxf(float(k2["t"]) - float(k1["t"]), 0.0001)
	var s := clampf((u - float(k1["t"])) / span, 0.0, 1.0)
	var k0: Dictionary = _keys[maxi(i - 1, 0)]
	var k3: Dictionary = _keys[mini(i + 2, n - 1)]
	var pos := _cr(k0["pos"], k1["pos"], k2["pos"], k3["pos"], s)
	var look := _cr(k0["look"], k1["look"], k2["look"], k3["look"], s)
	cam.global_position = pos
	cam.look_at(look, Vector3.UP)
	cam.fov = lerpf(float(k1["fov"]), float(k2["fov"]), smoothstep(0.0, 1.0, s))


static func _cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
