class_name IntroSpotlight
extends Node3D
## The 3D side of the star spotlight in the broadcast intro (see BroadcastIntro and IntroStarView). For each star window
## the arena's own lights are dimmed, a floodlight beam and a spotlight come down on the star's spawn ring, the real 3D
## soldier (his kit) stands in the light and turns slowly toward the camera, and the camera does a low hero push-in with
## a short orbit. Dust drifts in the beam. Everything is put back when the window ends or the intro is skipped
## (`release`, also run when this node leaves the tree).
##
## It owns no camera: `update(t)` returns true while a window is active, and then `cam_xf` / `cam_fov` hold the pose the
## IntroStage should use. Pure view: it moves no engine state, only the lined-up SoldierActors it was given (put back on
## release) and the arena's sun and environment values (saved on entry, restored on release).
##
## High: shadowed key light, dust. Low: no shadows, no dust, the same beam. Reduced animations: no light pop, a still camera.

const BEAM_SHADER := preload("res://scripts/ui/franchise/broadcast/intro_beam.gdshader")
const DIM_SUN := 0.08         # share of the sun left while the spotlight is on
const DIM_AMBIENT := 0.2
const DIM_SKY := 0.15
const IGNITE_AT := 0.4        # seconds into a window when the beam switches on
const BEAM_H := 15.0

var cam_xf := Transform3D.IDENTITY
var cam_fov := 36.0
var low_quality := false
var reduced := false

var _arena: Arena3D
var _actors: Dictionary = {}
var _rings: Array = []
var _windows: Array = []       # [{t0, t1, id, team}]
var _active := -1
var _saved := false
var _cones_were := true
var _sun0 := 1.0
var _amb0 := 1.0
var _sky0 := 1.0
var _fogl0 := 1.0
var _bright0 := 1.0
var _hero: SoldierActor
var _hero_pos := Vector2.ZERO
var _field_dir := Vector3.RIGHT
var _rig: Node3D
var _key: SpotLight3D
var _front: SpotLight3D
var _rim: SpotLight3D
var _beam: MeshInstance3D
var _beam_mat: ShaderMaterial
var _pool: MeshInstance3D
var _pool_mat: StandardMaterial3D
var _dust: GPUParticles3D


## `windows`: [{t0, t1, id, team}] in intro seconds (team 0 home, 1 away). `rings`: the two vivid team colours.
func setup(arena: Arena3D, actors: Dictionary, rings: Array, windows: Array, p_low: bool, p_reduced: bool) -> void:
	_arena = arena
	_actors = actors
	_rings = rings
	low_quality = p_low
	reduced = p_reduced
	_windows = windows.filter(func(w): return actors.has(w["id"]))


func has_windows() -> bool:
	return not _windows.is_empty()


## The window index that intro second `t` falls in, or -1.
func window_at(t: float) -> int:
	for i in _windows.size():
		if t >= float(_windows[i]["t0"]) and t < float(_windows[i]["t1"]):
			return i
	return -1


## Drives the beat for intro second `t`. True while a star window is on (then `cam_xf` and `cam_fov` are the camera).
func update(t: float) -> bool:
	var i := window_at(t)
	if i < 0:
		if _active >= 0:
			release()
		return false
	if i != _active:
		_enter(i)
	var w: Dictionary = _windows[i]
	_frame(t - float(w["t0"]), float(w["t1"]) - float(w["t0"]))
	return true


func _exit_tree() -> void:
	release()


# --- enter / leave -----------------------------------------------------------------------------------------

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
		_bright0 = env.adjustment_brightness
	# the venue's own floodlight cones are additive and wash the picture out when the camera sits inside one
	var cones := _venue_cones()
	if cones != null:
		_cones_were = cones.visible
		cones.visible = false


func _venue_cones() -> MeshInstance3D:
	if _arena == null or not is_instance_valid(_arena) or _arena._venue == null:
		return null
	return _arena._venue.cones


func _enter(i: int) -> void:
	_save_lights()
	_restore_hero()
	_active = i
	var w: Dictionary = _windows[i]
	_hero = _actors[w["id"]]
	_hero_pos = Vector2(_hero.position.x, _hero.position.z)
	_field_dir = Vector3.RIGHT if int(w["team"]) == 0 else Vector3.LEFT   # home stands on -x, away on +x
	_hero.show_nameplate = false
	_hero.emphasised = true
	if _rig == null:
		_build_rig()
	var ring: Color = _rings[int(w["team"])]
	_rig.position = Vector3(_hero_pos.x, 0.0, _hero_pos.y)
	_rig.visible = true
	_rim.light_color = ring.lightened(0.25)
	_rim.position = Vector3(-_field_dir.x * 3.0, 4.2, 2.4)
	_front.position = Vector3(_field_dir.x * 5.0, 5.5, -1.5)
	var at := _rig.global_position + Vector3(0.0, 1.2, 0.0)
	_front.look_at(at, Vector3.UP)
	_rim.look_at(at, Vector3.UP)
	_pool_mat.albedo_color = Color(ring.lightened(0.3), 0.0)
	_beam_mat.set_shader_parameter("tint", Color(1.0, 0.96, 0.88).lerp(ring, 0.18))
	if _dust != null:
		_dust.restart()
		_dust.emitting = true


## Everything back to the plain arena (idempotent).
func release() -> void:
	_restore_hero()
	if _rig != null and is_instance_valid(_rig):
		_rig.visible = false
		if _dust != null:
			_dust.emitting = false
	if _saved:
		_set_dim(0.0)
		var cones := _venue_cones()
		if cones != null:
			cones.visible = _cones_were
		_saved = false
	_active = -1


func _restore_hero() -> void:
	if _hero == null or not is_instance_valid(_hero):
		_hero = null
		return
	_hero.show_nameplate = true
	_hero.emphasised = false
	_hero.ring_scale = 1.0
	# back to the line-up pose: facing across the field
	_hero.push_snapshot({"pos": _hero_pos, "prev_pos": _hero_pos, "hp": 100.0, "alive": true, "posture": &"point", "target_pos": Vector2(0.0, _hero_pos.y)})
	_hero = null


func _set_dim(d: float) -> void:
	if _arena == null or not is_instance_valid(_arena):
		return
	if _arena.sun != null:
		_arena.sun.light_energy = _sun0 * lerpf(1.0, DIM_SUN, d)
	var env := _env()
	if env != null:
		env.ambient_light_energy = _amb0 * lerpf(1.0, DIM_AMBIENT, d)
		env.background_energy_multiplier = _sky0 * lerpf(1.0, DIM_SKY, d)
		env.fog_light_energy = _fogl0 * lerpf(1.0, 0.25, d)
		env.adjustment_brightness = _bright0 * lerpf(1.0, 0.9, d)


# --- per frame -----------------------------------------------------------------------------------------------

func _frame(lt: float, dur: float) -> void:
	var u := clampf(lt / maxf(dur, 0.01), 0.0, 1.0)
	_set_dim(smoothstep(0.0, 0.3, lt))
	var on := smoothstep(IGNITE_AT, IGNITE_AT + 0.45, lt)
	var pop := 0.0
	if not reduced and lt >= IGNITE_AT:
		pop = 2.2 * exp(-9.0 * (lt - IGNITE_AT))
	var fade_out := 1.0 - smoothstep(dur - 0.25, dur, lt)
	var lit := on * fade_out
	_key.light_energy = 6.0 * lit * (1.0 + pop)
	_front.light_energy = 3.0 * lit
	_rim.light_energy = lerpf(1.0, 3.5, on) * fade_out
	_beam_mat.set_shader_parameter("intensity", lit * (1.0 + 0.8 * pop))
	_pool_mat.albedo_color.a = 0.55 * lit * (0.85 + 0.15 * sin(lt * 3.0))
	_beam.visible = lit > 0.01
	_pool.visible = lit > 0.01
	# the soldier: a slow turn toward the camera
	var e := smoothstep(0.0, 1.0, u)
	var cam_ang := -0.55 + 0.85 * e if not reduced else 0.12
	var face_ang := cam_ang + (lerpf(0.75, 0.04, smoothstep(0.05, 0.85, u)) if not reduced else 0.04)
	var face := _field_dir.rotated(Vector3.UP, face_ang)
	var target := _hero_pos + Vector2(face.x, face.z) * 10.0
	_hero.push_snapshot({"pos": _hero_pos, "prev_pos": _hero_pos, "hp": 100.0, "alive": true, "posture": &"point", "target_pos": target})
	_hero.ring_scale = 1.0 + 0.25 * on
	# the camera: low and wide, pushing in and up while it swings round
	var dist := lerpf(8.4, 6.0, 1.0 - pow(1.0 - u, 2.5)) if not reduced else 6.8
	var h := lerpf(0.5, 1.3, e) if not reduced else 1.1
	var s := Vector3(_hero_pos.x, 0.0, _hero_pos.y)
	var pos := s + _field_dir.rotated(Vector3.UP, cam_ang) * dist + Vector3(0.0, h, 0.0)
	var look := s + Vector3(0.0, lerpf(1.0, 1.28, e), 0.0)
	cam_xf = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	cam_fov = lerpf(42.0, 33.0, e) if not reduced else 36.0


# --- the light rig -------------------------------------------------------------------------------------------

func _build_rig() -> void:
	_rig = Node3D.new()
	_rig.name = "StarRig"
	add_child(_rig)
	# the floodlight: a vertical spot straight down onto the ring, with its visible beam
	_key = SpotLight3D.new()
	_key.position = Vector3(0.0, BEAM_H, 0.0)
	_key.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_key.spot_range = BEAM_H + 6.0
	_key.spot_angle = 13.0
	_key.spot_attenuation = 0.5
	_key.light_color = Color(1.0, 0.95, 0.86)
	_key.shadow_enabled = not low_quality
	_key.light_energy = 0.0
	_rig.add_child(_key)
	# a softer front key from the camera side (a readable face) and a team-colour rim from behind
	_front = SpotLight3D.new()
	_front.spot_range = 10.5
	_front.spot_angle = 20.0
	_front.spot_attenuation = 0.8
	_front.light_color = Color(1.0, 0.97, 0.92)
	_front.light_energy = 0.0
	_rig.add_child(_front)
	_rim = SpotLight3D.new()
	_rim.spot_range = 18.0
	_rim.spot_angle = 30.0
	_rim.spot_attenuation = 0.8
	_rim.light_energy = 0.0
	_rig.add_child(_rim)
	# the beam
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = BEAM_H
	cm.top_radius = 0.35
	cm.bottom_radius = 2.4
	cm.radial_segments = 24
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	_beam.mesh = cm
	_beam.position = Vector3(0.0, BEAM_H * 0.5, 0.0)
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = BEAM_SHADER
	_beam_mat.set_shader_parameter("beam_height", BEAM_H)
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(_beam)
	# the pool of light on the floor: a soft additive disc in the team colour
	_pool = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6.4, 6.4)
	_pool.mesh = pm
	_pool.position = Vector3(0.0, 0.16, 0.0)
	_pool_mat = StandardMaterial3D.new()
	_pool_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pool_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_pool_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 128
	gt.height = 128
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = gr
	_pool_mat.albedo_texture = gt
	_pool.material_override = _pool_mat
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(_pool)
	# dust motes drifting in the beam (High tier, full animation only)
	if not low_quality and not reduced:
		_dust = GPUParticles3D.new()
		_dust.amount = 48
		_dust.lifetime = 4.0
		_dust.preprocess = 3.0
		_dust.local_coords = false
		_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dust.position = Vector3(0.0, 5.5, 0.0)
		_dust.visibility_aabb = AABB(Vector3(-4, -7, -4), Vector3(8, 14, 8))
		var pr := ParticleProcessMaterial.new()
		pr.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pr.emission_box_extents = Vector3(1.7, 5.5, 1.7)
		pr.direction = Vector3(0.2, -1.0, 0.1)
		pr.spread = 30.0
		pr.initial_velocity_min = 0.08
		pr.initial_velocity_max = 0.3
		pr.gravity = Vector3(0.0, -0.05, 0.0)
		pr.scale_min = 0.5
		pr.scale_max = 1.5
		_dust.process_material = pr
		var sm := SphereMesh.new()
		sm.radius = 0.028
		sm.height = 0.056
		sm.radial_segments = 6
		sm.rings = 3
		var dm := StandardMaterial3D.new()
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.albedo_color = Color(1.0, 0.96, 0.85, 0.75)
		sm.material = dm
		_dust.draw_pass_1 = sm
		_dust.emitting = false
		_rig.add_child(_dust)
