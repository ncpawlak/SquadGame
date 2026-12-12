class_name IntroLineup
extends Node3D
## The 3D side of the pregame team line-ups in the broadcast intro (see BroadcastIntro, Beat.HOME / Beat.AWAY). For each
## team window the starting five wait in the dark by their touchline boards as the Meshy base body in their 3D look and
## team kit, then step out one at a time onto their marks; each man's spotlight (with a visible beam) ignites as he stops
## and he goes on the unarmed standby (breathing, random fidgets). The stand behind them is on its feet and lit up: the
## home end packed and loud, the away end sparse. The camera dollies across the line, rising. Then (the star part of the
## window) it pushes in on the team's star, a ring of team colour lights the floor under him, the other beams dim and
## he celebrates.
##
## It owns no camera: `update(t)` returns true while a window is on, and then `cam_xf` / `cam_fov` hold the pose the
## IntroStage should use and `chip_points()` the feet of the five (where the overlay puts their name plates). While a
## window is on the match's own actors and the field props are hidden; everything is put back by `release` (also run
## when this node leaves the tree). Read-only on the engine.
##
## High: shadowed star key light. Low: no shadows. Reduced animations: no walk-out, no light pop, a still camera.

const BEAM_SHADER := preload("res://scripts/ui/franchise/broadcast/intro_beam.gdshader")
const LINE_Z := 25.2          # the marks, this far from the halfway line (room behind them to step out from the boards)
const SPACING := 2.35
const DIM_SUN := 0.1
const DIM_AMBIENT := 0.28
const DIM_SKY := 0.3
const BEAM_H := 13.0
const WALK_FROM := 2.2        # each man waits this far behind his mark, in the dark by the boards
const WALK_START := 0.3       # the first steps out; the others follow WALK_GAP apart
const WALK_GAP := 0.38
const WALK_TIME := 1.2        # seconds from the boards to the mark; his beam ignites as he stops
const FLOURISH_AT := 0.6      # seconds into the star part when he celebrates
## What a man does as he reaches his mark (one at random, then back to breathing): a celebration or a swagger idle.
const ARRIVALS := [&"cheer_victory", &"cheer_rally", &"cheer_arms_up", &"cheer_shout", &"cheer_fist_pump",
		&"standby_warrior", &"standby_offensive", &"standby_look_around", &"standby_arm_stretch"]
const STAR_RING := 5.6        # width of the team-colour ring on the floor under the star
# crowd (hype, thin, glow): home packed and lit up, away sparse and dimmer
const MOODS: Array[Vector3] = [Vector3(1.0, 0.0, 0.9), Vector3(0.45, 0.62, 0.35)]

var cam_xf := Transform3D.IDENTITY
var cam_fov := 38.0
var low_quality := false
var reduced := false

var _arena: Arena3D
var _actors: Dictionary = {}
var _windows: Array = []      # [{t0, t1, team, star_at, star_id}]
var _groups: Array = [null, null]   # per team: Node3D holding the five and their lights
var _men: Array = [[], []]    # per team: [{model, id, pos, key, beam, beam_mat, pool_mat}]
var _fill: Array = [null, null]
var _rim: Array = [null, null]
var _ring: Array = [null, null]    # per team: the star's floor ring (MeshInstance3D) and its material
var _ring_mat: Array = [null, null]
var _active := -1
var _flourished := false
var _saved := false
var _hidden_actors: Array = []
var _cones_were := true
var _lamps_were := true
var _sun0 := 1.0
var _amb0 := 1.0
var _sky0 := 1.0
var _fogl0 := 1.0


## True when the Meshy base body is in the project (else the intro draws its 2D five rows instead).
static func available() -> bool:
	return ResourceLoader.exists(GltfSoldierModel.BASE_SCENE_PATH)


## Where team `ti`'s line-up stands (z of the line) and the way they face (toward the field).
static func line_z(ti: int) -> float:
	return -LINE_Z if ti == 0 else LINE_Z


static func field_dir(ti: int) -> Vector3:
	return Vector3(0, 0, 1) if ti == 0 else Vector3(0, 0, -1)


## Feet of man `k` of `n` in team `ti`'s line, left to right as the camera sees it (a slight arc toward the camera).
static func slot_pos(ti: int, k: int, n: int) -> Vector3:
	var f := field_dir(ti)
	var right := (-f).cross(Vector3.UP)
	var off := float(k) - (n - 1) * 0.5
	return Vector3(0, 0, line_z(ti)) + right * off * SPACING + f * 0.16 * off * off


## Where man `k` waits before stepping out: WALK_FROM behind his mark, toward the boards.
static func wait_pos(ti: int, k: int, n: int) -> Vector3:
	return slot_pos(ti, k, n) - field_dir(ti) * WALK_FROM


## Seconds into a line-up window when man `k` steps out, and when he reaches his mark (his beam ignites then and the
## overlay brings in his name plate).
static func walk_at(k: int) -> float:
	return WALK_START + WALK_GAP * k


static func arrive_at(k: int) -> float:
	return walk_at(k) + WALK_TIME


## Call once in the tree. `fives`: [[Soldier] home, [Soldier] away] in the overlay's row order. `kits`: [{main, trim, base}]
## per team. `rings`: the vivid team colours. `windows`: BroadcastIntro.lineup_windows().
func setup(arena: Arena3D, actors: Dictionary, fives: Array, kits: Array, rings: Array, windows: Array, p_low: bool, p_reduced: bool) -> void:
	_arena = arena
	_actors = actors
	_windows = windows
	low_quality = p_low
	reduced = p_reduced
	for ti in 2:
		_build_team(ti, fives[ti], kits[ti], rings[ti])


func _build_team(ti: int, five: Array, kit: Dictionary, ring: Color) -> void:
	var g := Node3D.new()
	g.name = "Lineup%d" % ti
	g.visible = false
	add_child(g)
	_groups[ti] = g
	var f := field_dir(ti)
	var cam_at := Vector3(0, 0, line_z(ti)) + f * 11.0
	var was := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	for k in five.size():
		var so: Soldier = five[k]
		var m := GltfSoldierModel.new()
		if so != null:
			m.set_loadout(SoldierLook3D.loadout_for(so))
			m.set_hair(SoldierLook3D.hair_for(so))
		m.set_outfit(kit["main"], kit["trim"], kit.get("base", Color(0, 0, 0, 0)))
		var p := slot_pos(ti, k, five.size())
		m.position = p
		m.scale = Vector3.ONE * GltfSoldierModel.ACTOR_SCALE
		var face := (cam_at - p) * Vector3(1, 0, 1)
		m.rotation.y = atan2(-face.x, -face.z)
		g.add_child(m)
		m.set_standby(GltfSoldierModel.Standby.UNARMED)
		var man := {"model": m, "id": so.id if so != null else -1, "pos": p, "phase": -1}
		man.merge(light_rig(g, p, ring))
		_men[ti].append(man)
	GltfSoldierModel.base_body = was
	# a soft front key from the camera side (readable faces) and a team-colour rim from behind the line
	var c := Vector3(0, 1.2, line_z(ti))
	var fill := SpotLight3D.new()
	fill.spot_range = 26.0
	fill.spot_angle = 32.0
	fill.spot_attenuation = 0.7
	fill.light_color = Color(1.0, 0.97, 0.92)
	fill.light_energy = 0.0
	g.add_child(fill)
	fill.global_position = c + f * 10.0 + Vector3(0, 5.0, 0)
	fill.look_at(c, Vector3.UP)
	_fill[ti] = fill
	var rim := SpotLight3D.new()
	rim.spot_range = 22.0
	rim.spot_angle = 42.0
	rim.spot_attenuation = 0.8
	rim.light_color = ring.lightened(0.25)
	rim.light_energy = 0.0
	g.add_child(rim)
	rim.global_position = c - f * 4.0 + Vector3(0, 7.0, 0)
	rim.look_at(c, Vector3.UP)
	_rim[ti] = rim
	# the star's ring of team colour on the floor (moved under him when the camera goes to him)
	var ring_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(STAR_RING, STAR_RING)
	ring_mi.mesh = pm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 128
	gt.height = 128
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.45, 0.7, 0.78, 1.0])
	gr.colors = PackedColorArray([Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.2), Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	gt.gradient = gr
	rm.albedo_texture = gt
	rm.albedo_color = Color(ring.lightened(0.1), 0.0)
	ring_mi.material_override = rm
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mi.visible = false
	g.add_child(ring_mi)
	_ring[ti] = ring_mi
	_ring_mat[ti] = rm


## One man's spotlight under `g`, over the feet at `p`: a spot straight down, its visible beam and the pool of light on
## the floor, all off. Returns {key, beam, beam_mat, pool_mat}; drive it with `set_rig`. (Also the postgame MVP's.)
static func light_rig(g: Node3D, p: Vector3, ring: Color) -> Dictionary:
	var key := SpotLight3D.new()
	key.position = p + Vector3(0, BEAM_H, 0)
	key.rotation_degrees = Vector3(-90, 0, 0)
	key.spot_range = BEAM_H + 5.0
	key.spot_angle = 9.0
	key.spot_attenuation = 0.5
	key.light_color = Color(1.0, 0.95, 0.86)
	key.light_energy = 0.0
	g.add_child(key)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = BEAM_H
	cm.top_radius = 0.22
	cm.bottom_radius = 1.25
	cm.radial_segments = 20
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	beam.position = p + Vector3(0, BEAM_H * 0.5, 0)
	var bm := ShaderMaterial.new()
	bm.shader = BEAM_SHADER
	bm.set_shader_parameter("beam_height", BEAM_H)
	bm.set_shader_parameter("tint", Color(1.0, 0.96, 0.88).lerp(ring, 0.15))
	bm.set_shader_parameter("intensity", 0.0)
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visible = false
	g.add_child(beam)
	var pool := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(3.4, 3.4)
	pool.mesh = pm
	pool.position = p + Vector3(0, 0.03, 0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 64
	gt.height = 64
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = gr
	mat.albedo_texture = gt
	mat.albedo_color = Color(ring.lightened(0.4), 0.0)
	pool.material_override = mat
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(pool)
	return {"key": key, "beam": beam, "beam_mat": bm, "pool_mat": mat}


## Sets a `light_rig` to level `lvl` (0 off, 1 full, more for a flash).
static func set_rig(rig: Dictionary, lvl: float, shadow := false) -> void:
	var key: SpotLight3D = rig["key"]
	key.light_energy = 7.0 * lvl
	key.shadow_enabled = shadow
	(rig["beam_mat"] as ShaderMaterial).set_shader_parameter("intensity", 0.85 * lvl)
	(rig["beam"] as MeshInstance3D).visible = lvl > 0.01
	var pm: StandardMaterial3D = rig["pool_mat"]
	pm.albedo_color.a = 0.5 * minf(lvl, 1.5)


## The window that intro second `t` falls in, or -1.
func window_at(t: float) -> int:
	for i in _windows.size():
		if t >= float(_windows[i]["t0"]) and t < float(_windows[i]["t1"]):
			return i
	return -1


## The team on show now, or -1.
func active_team() -> int:
	return int(_windows[_active]["team"]) if _active >= 0 else -1


## The feet of the five on show (world positions, row order, where they stand now: a man still stepping out is on
## his way), for the overlay's name plates. Empty when none is on.
func chip_points() -> Array:
	var ti := active_team()
	if ti < 0:
		return []
	return _men[ti].map(func(m: Dictionary) -> Vector3: return (m["model"] as Node3D).position)


## The models of team `ti` (tests, screenshots).
func models(ti: int) -> Array:
	return _men[ti].map(func(m: Dictionary) -> GltfSoldierModel: return m["model"])


## Drives the line-ups for intro second `t`. True while a window is on (then `cam_xf` and `cam_fov` are the camera).
func update(t: float) -> bool:
	var i := window_at(t)
	if i < 0:
		if _active >= 0:
			release()
		return false
	if i != _active:
		_enter(i)
	var w: Dictionary = _windows[i]
	_frame(t - float(w["t0"]), float(w["t1"]) - float(w["t0"]), float(w["star_at"]) - float(w["t0"]) if float(w["star_at"]) >= 0.0 else -1.0)
	return true


func _exit_tree() -> void:
	release()


func _enter(i: int) -> void:
	_save_lights()
	_active = i
	_flourished = false
	var ti := active_team()
	for k in 2:
		_groups[k].visible = k == ti
	for m: Dictionary in _men[ti]:
		m["phase"] = -1
	_arena.set_crowd_mood(MOODS[ti].x, MOODS[ti].y, MOODS[ti].z)


## Everything back to the plain arena (idempotent).
func release() -> void:
	for k in 2:
		if _groups[k] != null and is_instance_valid(_groups[k]):
			_groups[k].visible = false
	if _saved:
		_set_dim(0.0)
		if _arena != null and is_instance_valid(_arena):
			_arena.set_crowd_mood(0.0, 0.0)
			_arena.set_props_visible(true)
			if _arena._venue != null and _arena._venue.cones != null:
				_arena._venue.cones.visible = _cones_were
			if _arena._venue != null and _arena._venue.lamps_node != null:
				_arena._venue.lamps_node.visible = _lamps_were
		for a in _hidden_actors:
			if is_instance_valid(a):
				a.visible = true
		_hidden_actors.clear()
		_saved = false
	_active = -1


func _env() -> Environment:
	if _arena == null or not is_instance_valid(_arena) or _arena.world_environment == null:
		return null
	return _arena.world_environment.environment


func _save_lights() -> void:
	if _saved or _arena == null or not is_instance_valid(_arena):
		return
	_saved = true
	_sun0 = _arena.sun.light_energy if _arena.sun != null else 1.0
	var env := _env()
	if env != null:
		_amb0 = env.ambient_light_energy
		_sky0 = env.background_energy_multiplier
		_fogl0 = env.fog_light_energy
	if _arena._venue != null and _arena._venue.cones != null:
		_cones_were = _arena._venue.cones.visible
		_arena._venue.cones.visible = false
	# the lit strips (back-wall trim, tunnel bar, hoarding edge) float as stray lines once the lights are down
	if _arena._venue != null and _arena._venue.lamps_node != null:
		_lamps_were = _arena._venue.lamps_node.visible
		_arena._venue.lamps_node.visible = false
	_arena.set_props_visible(false)
	for a in _actors.values():
		if is_instance_valid(a) and a.visible:
			a.visible = false
			_hidden_actors.append(a)


func _set_dim(d: float) -> void:
	if _arena == null or not is_instance_valid(_arena):
		return
	if _arena.sun != null:
		_arena.sun.light_energy = _sun0 * lerpf(1.0, DIM_SUN, d)
	var env := _env()
	if env != null:
		env.ambient_light_energy = _amb0 * lerpf(1.0, DIM_AMBIENT, d)
		env.background_energy_multiplier = _sky0 * lerpf(1.0, DIM_SKY, d)
		env.fog_light_energy = _fogl0 * lerpf(1.0, 0.3, d)


# --- per frame -----------------------------------------------------------------------------------------------

## `lt`: seconds into the window, `dur` its length, `star` when the star part starts (-1: none).
func _frame(lt: float, dur: float, star: float) -> void:
	var ti := active_team()
	var men: Array = _men[ti]
	_set_dim(smoothstep(0.0, 0.35, lt) if not reduced else 1.0)
	var star_k := -1
	if star >= 0.0:
		for k in men.size():
			if int(men[k]["id"]) == int(_windows[_active]["star_id"]):
				star_k = k
	var st := lt - star if star >= 0.0 else -1.0
	var focus := smoothstep(0.0, 0.6, st) if st >= 0.0 and star_k >= 0 else 0.0
	for k in men.size():
		var m: Dictionary = men[k]
		_walk(ti, k, men.size(), m, lt)
		var at := arrive_at(k) - 0.05
		var on := smoothstep(at, at + 0.25, lt) if not reduced else 1.0
		var pop := 0.0
		if not reduced and lt >= at:
			pop = 1.6 * exp(-9.0 * (lt - at))
		var lvl := on * (1.0 + pop)
		if k == star_k:
			lvl *= 1.0 + 0.5 * focus
			if not reduced and st >= IntroSpotlight.IGNITE_AT:
				lvl *= 1.0 + 1.4 * exp(-9.0 * (st - IntroSpotlight.IGNITE_AT))
		else:
			lvl *= lerpf(1.0, 0.3, focus)
		set_rig(m, lvl, k == star_k and focus > 0.0 and not low_quality)
	var ring: MeshInstance3D = _ring[ti]
	ring.visible = star_k >= 0 and focus > 0.0
	if ring.visible:
		ring.position = (men[star_k]["pos"] as Vector3) + Vector3(0, 0.04, 0)
		ring.rotation.y = st * 0.5 if not reduced else 0.0
		var flare := 1.0 + (0.8 * exp(-7.0 * (st - IntroSpotlight.IGNITE_AT)) if not reduced and st >= IntroSpotlight.IGNITE_AT else 0.0)
		(_ring_mat[ti] as StandardMaterial3D).albedo_color.a = 0.85 * focus * flare
	(_fill[ti] as SpotLight3D).light_energy = 2.6 * smoothstep(0.1, 0.6, lt)
	(_rim[ti] as SpotLight3D).light_energy = 4.0 * smoothstep(0.1, 0.6, lt)
	if star_k >= 0 and st >= FLOURISH_AT and not _flourished:
		_flourished = true
		(men[star_k]["model"] as GltfSoldierModel).flourish()
	# the camera: a slow lateral dolly across the line rising as it goes (the stand fills the back of the frame), then a
	# push onto the star
	var f := field_dir(ti)
	var right := (-f).cross(Vector3.UP)
	var c := Vector3(0, 0, line_z(ti))
	var span := star if star >= 0.0 else dur
	var e := smoothstep(0.0, 1.0, clampf(lt / maxf(span, 0.01), 0.0, 1.0)) if not reduced else 0.5
	var pos := c + f * lerpf(12.6, 11.0, e) + right * lerpf(-1.4, 1.4, e) + Vector3(0, lerpf(1.35, 2.7, e), 0)
	var look := c + Vector3(0, lerpf(1.45, 1.6, e), 0) + right * lerpf(-0.4, 0.4, e)
	var fov := 38.0
	if star_k >= 0 and st >= 0.0:
		var s: Vector3 = men[star_k]["pos"]
		var e2 := smoothstep(0.0, 1.0, clampf(st / maxf(dur - star, 0.01), 0.0, 1.0)) if not reduced else 0.5
		var to_cam := ((c + f * 11.0) - s) * Vector3(1, 0, 1)
		to_cam = to_cam.normalized().rotated(Vector3.UP, lerpf(-0.16, 0.08, e2) if not reduced else 0.0)
		var spos := s + to_cam * lerpf(6.6, 5.6, e2) + Vector3(0, 1.55, 0)
		var slook := s + Vector3(0, 1.3, 0)
		var b := smoothstep(0.0, 1.0, clampf(st / 0.9, 0.0, 1.0)) if not reduced else 1.0
		pos = pos.lerp(spos, b)
		look = look.lerp(slook, b)
		fov = lerpf(38.0, 32.0, b)
	cam_xf = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	cam_fov = fov

## Man `k`'s step out for window second `lt`: standing in the dark by the boards, walking (empty-handed) to his mark, then on the unarmed
## standby there, opening with a random ARRIVALS clip (straight to standby when animations are reduced). Only switches the model when the phase changes.
func _walk(ti: int, k: int, n: int, m: Dictionary, lt: float) -> void:
	var model: GltfSoldierModel = m["model"]
	var t0 := walk_at(k)
	var phase := 2 if reduced or lt >= t0 + WALK_TIME else (1 if lt >= t0 else 0)
	if phase != int(m["phase"]):
		m["phase"] = phase
		match phase:
			0:
				model.set_standby(GltfSoldierModel.Standby.UNARMED)
			1:
				model.stroll(WALK_FROM / WALK_TIME)
			2:
				model.set_standby(GltfSoldierModel.Standby.UNARMED)
				if not reduced:
					model.flourish(ARRIVALS[randi() % ARRIVALS.size()])    # on his mark: a random celebration or swagger
	var mark: Vector3 = m["pos"]
	if phase == 2:
		model.position = mark
		return
	var u := clampf((lt - t0) / WALK_TIME, 0.0, 1.0) if phase == 1 else 0.0
	model.position = wait_pos(ti, k, n).lerp(mark, u)
