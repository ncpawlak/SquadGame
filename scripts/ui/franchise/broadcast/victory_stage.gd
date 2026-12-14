class_name VictoryStage
extends Node3D
## The 3D side of the victory screen (see BroadcastVictory): the winner celebration on the field (camera push-in,
## confetti and streamers in the winner's kit colours, soldiers on their rings in the celebrate pose) and the
## "player of the match" stage (podium, dark backdrop, team-colour spotlights and light rays, the MVP as a 3D
## soldier in his kit with a slow camera orbit).
##
## The stage sits 2 km east of the arena, outside every camera's far plane, on render layer 2 with its own
## spotlights, so it never shows up in the match view and the arena sun does not light it.
##
## It owns one Camera3D that the viewer makes current for the whole screen. Read-only on the engine.

const ORIGIN := Vector3(2000.0, 0.0, 0.0)
const STAGE_LAYER := 2
const CONFETTI_SHADER := preload("res://scripts/ui/franchise/broadcast/confetti.gdshader")
const CELEB_SPOTS := [-6.0, -3.0, 0.0, 3.0, 6.0]

var cam: Camera3D
var low_quality := false
var reduced := false

var _beat := &""
var _t := 0.0
var _from_xf := Transform3D.IDENTITY
var _confetti: Array[GPUParticles3D] = []
var _stage_root: Node3D
var _hero: SoldierActor
var _rays: Node3D
var _env: Environment
var _winner_actors: Array = []
var _kits: Array = []   # [{main, trim}] winner first
var _field_arena: Arena3D
var _field_root: Node3D
var _field_mvp: GltfSoldierModel
var _field_rig: Dictionary = {}
var _field_hidden: Array = []
var _field_sun0 := 1.0
var _field_amb0 := 1.0
var _field_sky0 := 1.0
var _field_fogl0 := 1.0
var _field_lamps0 := true
var _field_mates: Array[GltfSoldierModel] = []
## Where the MVP's team mates stand behind him (he is at the origin facing -Z, the camera on the -Z side).
const MATE_SPOTS: Array[Vector3] = [Vector3(-1.7, 0, 4.6), Vector3(1.7, 0, 4.6), Vector3(-4.3, 0, 5.6), Vector3(4.3, 0, 5.6)]


func _init() -> void:
	cam = Camera3D.new()
	cam.fov = 42.0
	cam.near = 0.2
	cam.far = 320.0
	add_child(cam)


## `kit_winner` / `kit_mvp`: {main, trim, ring} for the winning team and for the MVP's team.
func setup(kit_winner: Dictionary, kit_mvp: Dictionary, p_low: bool, p_reduced: bool) -> void:
	low_quality = p_low
	reduced = p_reduced
	_kits = [kit_winner, kit_mvp]


# --- celebration ---------------------------------------------------------------------------------

## Winners line up near the middle of the field, facing the camera, in the celebrate pose; the camera eases in
## from where the broadcast camera was. `losers` are hidden.
func begin_celebration(winners: Array, losers: Array, from_xf: Transform3D) -> void:
	_beat = &"celebration"
	_t = 0.0
	_from_xf = from_xf
	_winner_actors = winners
	for a: SoldierActor in losers:
		a.visible = false
	for i in winners.size():
		var a: SoldierActor = winners[i]
		var p := Vector2(CELEB_SPOTS[i % CELEB_SPOTS.size()], 2.0 + (0.8 if i % 2 == 1 else 0.0))
		a.visible = true
		a.snap_to(p)
		a.celebrating = true
		a.push_snapshot({"pos": p, "prev_pos": p, "hp": 100.0, "alive": true, "posture": &"point", "target_pos": Vector2(0.0, -40.0)})
	cam.environment = null
	cam.current = true
	cam.global_transform = from_xf
	if not reduced:
		_make_confetti(Vector3(0.0, 9.0, 2.0), _kits[0])


func _celebration_pose(t: float) -> Transform3D:
	var sway := sin(t * 0.55) * 4.0
	var pos := Vector3(-5.0 + sway + t * 0.9, 3.4 - 0.2 * minf(t, 2.0), -13.5 + t * 0.35)
	var look := Vector3(0.0, 1.6, 2.0)
	return Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)


func _make_confetti(at: Vector3, kit: Dictionary) -> void:
	_free_confetti()
	var cols: Array = [kit["main"], kit["trim"], Color.WHITE, kit["main"].lightened(0.35), kit["trim"].lightened(0.25)]
	var grad := Gradient.new()
	var offs := PackedFloat32Array()
	var cl := PackedColorArray()
	for i in cols.size():
		offs.append(float(i) / float(cols.size() - 1))
		cl.append(cols[i])
	grad.offsets = offs
	grad.colors = cl
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	tex.width = 64
	var specs := [
		# [amount, lifetime, size, gravity, spread box]
		[60 if low_quality else 200, 4.0, Vector3(0.42, 0.03, 0.28), -3.2, 9.0],
		[8 if low_quality else 20, 5.0, Vector3(0.1, 1.7, 0.03), -1.6, 8.0],
	]
	for sp in specs:
		var ps := GPUParticles3D.new()
		ps.amount = sp[0]
		ps.lifetime = sp[1]
		ps.preprocess = 2.0
		ps.local_coords = false
		ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(sp[4], 0.3, 4.0)
		pm.direction = Vector3(0, -1, 0)
		pm.spread = 20.0
		pm.initial_velocity_min = 0.5
		pm.initial_velocity_max = 2.5
		pm.gravity = Vector3(0, sp[3], 0)
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.color_initial_ramp = tex
		pm.turbulence_enabled = false
		ps.process_material = pm
		var bm := BoxMesh.new()
		bm.size = sp[2]
		var mat := ShaderMaterial.new()
		mat.shader = CONFETTI_SHADER
		mat.set_shader_parameter("flutter", 0.0 if reduced else 1.0)
		bm.material = mat
		ps.draw_pass_1 = bm
		ps.position = at
		add_child(ps)
		ps.emitting = true
		_confetti.append(ps)


func _free_confetti() -> void:
	for p in _confetti:
		p.queue_free()
	_confetti.clear()


# --- MVP stage -----------------------------------------------------------------------------------

## Builds the stage (once) and puts the MVP on the podium. `soldier_tag` goes on the nameplate.
func begin_mvp(tag: String) -> void:
	_beat = &"mvp"
	_t = 0.0
	_free_confetti()
	for a: SoldierActor in _winner_actors:
		a.celebrating = false
	if _stage_root == null:
		_build_stage(tag)
	_stage_root.visible = true
	cam.environment = _env
	cam.current = true
	_hero.celebrating = true
	_hero.push_snapshot({"pos": Vector2(ORIGIN.x, ORIGIN.z), "prev_pos": Vector2(ORIGIN.x, ORIGIN.z), "hp": 100.0, "alive": true,
		"posture": &"point", "target_pos": Vector2(ORIGIN.x, ORIGIN.z - 30.0)})


func _build_stage(tag: String) -> void:
	var kit: Dictionary = _kits[1]
	var main: Color = kit["main"]
	var trim: Color = kit["trim"]
	var glow: Color = kit["ring"]
	_stage_root = Node3D.new()
	_stage_root.position = ORIGIN
	add_child(_stage_root)
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.012, 0.016, 0.03)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.2, 0.23, 0.32)
	_env.ambient_light_energy = 0.5
	# floor: dark and glossy
	_box(Vector3(0, -0.55, 0), Vector3(70, 0.2, 70), Color(0.03, 0.04, 0.07), 0.25)
	# dark backdrop ring and a team-colour halo behind the hero
	var wall := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 30.0
	cm.bottom_radius = 30.0
	cm.height = 30.0
	cm.cap_top = false
	cm.cap_bottom = false
	wall.mesh = cm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.02, 0.03, 0.06)
	wm.cull_mode = BaseMaterial3D.CULL_FRONT
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wall.material_override = wm
	wall.position.y = 10.0
	_stage_root.add_child(wall)
	var halo := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(22, 22)
	halo.mesh = qm
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 128
	gt.height = 128
	var gr := Gradient.new()
	gr.set_color(0, Color(glow, 0.55))
	gr.set_color(1, Color(glow, 0.0))
	gt.gradient = gr
	hm.albedo_texture = gt
	halo.material_override = hm
	halo.position = Vector3(0, 5.0, 9.0)
	halo.rotation.y = PI
	_stage_root.add_child(halo)
	# podium: a low round plinth with a glowing trim edge
	var pod := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 2.1
	pc.bottom_radius = 2.35
	pc.height = 0.5
	pod.mesh = pc
	pod.position = Vector3(0, -0.2, 0)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.07, 0.08, 0.12)
	pm.metallic = 0.4
	pm.roughness = 0.35
	pod.material_override = pm
	_stage_root.add_child(pod)
	var edge := MeshInstance3D.new()
	var ec := CylinderMesh.new()
	ec.top_radius = 2.12
	ec.bottom_radius = 2.12
	ec.height = 0.07
	edge.mesh = ec
	edge.position = Vector3(0, 0.03, 0)
	var em := StandardMaterial3D.new()
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	em.albedo_color = trim
	edge.material_override = em
	_stage_root.add_child(edge)
	# light rays fanned behind the hero
	_rays = Node3D.new()
	_rays.position = Vector3(0, 0, 4.0)
	_stage_root.add_child(_rays)
	var ray_cols: Array = [glow, trim, glow, trim, glow]
	for i in 5:
		var ray := MeshInstance3D.new()
		var rc := CylinderMesh.new()
		rc.top_radius = 0.15
		rc.bottom_radius = 1.7
		rc.height = 22.0
		rc.radial_segments = 12
		ray.mesh = rc
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		rm.albedo_color = Color(ray_cols[i], 0.055)
		ray.material_override = rm
		var ang := (float(i) - 2.0) * 0.28
		ray.position = Vector3(sin(ang) * 6.0, 9.5, 0.0)
		ray.rotation = Vector3(0.0, 0.0, -ang * 0.6)
		_rays.add_child(ray)
	# lights: kit-colour key and rim spots plus a soft white top light, on the stage layer only
	_spot(Vector3(4.5, 7.5, -5.5), main.lightened(0.15), 7.0)
	_spot(Vector3(-5.0, 6.5, 4.5), trim, 5.0)
	_spot(Vector3(0.0, 11.0, -1.0), Color(1, 1, 1), 5.0)
	# the hero
	_hero = SoldierActor.new()
	_hero.callsign = tag
	_hero.show_nameplate = false
	_hero.set_outfit(main, trim, kit.get("base", Color(0, 0, 0, 0)))
	_hero.set_camo(bool(kit.get("camo", false)))
	_hero.update_lod(Vector3.ZERO, 0)   # the podium soldier is always HERO
	_hero.set_ring_color(glow)
	add_child(_hero)   # world coordinates: the stage root is only an offset for the set pieces
	_hero.snap_to(Vector2(ORIGIN.x, ORIGIN.z))
	_set_layer(_stage_root, STAGE_LAYER)
	_set_layer(_hero, STAGE_LAYER)


func _spot(at: Vector3, col: Color, energy: float) -> void:
	var s := SpotLight3D.new()
	s.light_color = col
	s.light_energy = energy
	s.spot_range = 30.0
	s.spot_angle = 32.0
	s.spot_attenuation = 0.6
	s.light_cull_mask = 1 << (STAGE_LAYER - 1)
	s.position = at
	_stage_root.add_child(s)
	s.look_at(ORIGIN + Vector3(0, 1.0, 0), Vector3.UP)


func _box(at: Vector3, size: Vector3, col: Color, rough: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = 0.3
	mi.material_override = m
	_stage_root.add_child(mi)


func _set_layer(n: Node, layer: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = 1 << (layer - 1)
	for c in n.get_children():
		_set_layer(c, layer)


# --- per frame -----------------------------------------------------------------------------------

func update(delta: float) -> void:
	_t += delta
	match _beat:
		&"celebration":
			var u := smoothstep(0.0, 1.0, minf(_t / 1.5, 1.0))
			var target := _celebration_pose(_t)
			var q := _from_xf.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), u)
			cam.global_transform = Transform3D(Basis(q), _from_xf.origin.lerp(target.origin, u))
			cam.fov = lerpf(38.0, 46.0, u)
		&"mvp":
			var a := -0.55 + (0.2 * _t if not reduced else 0.0)
			var r := lerpf(11.5, 8.6, smoothstep(0.0, 1.0, minf(_t / 3.5, 1.0)))
			var h := 1.7 + 0.25 * sin(_t * 0.5)
			var pos := ORIGIN + Vector3(sin(a) * r, h, -cos(a) * r)
			var look := ORIGIN + Vector3(0.0, 1.45, 0.0)
			cam.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
			cam.fov = 40.0
			if _rays != null and not reduced:
				_rays.rotation.y = sin(_t * 0.35) * 0.25
		&"mvp_field":
			_field_frame()


## Back to the arena (the viewer is closing, or the screen was skipped past): nothing to restore but particles.
func end() -> void:
	_free_confetti()
	_release_field()
	if _stage_root != null:
		_stage_root.visible = false


func _exit_tree() -> void:
	_release_field()


# --- MVP on the field (Meshy model) -----------------------------------------------------------------

## True when the MVP can be shown as the Meshy model in the middle of the real field (else the podium stage).
static func field_mvp_available() -> bool:
	return IntroLineup.available()


## The player of the match in the middle of the field as the Meshy base body in his look and kit, cheering (one
## celebration after another), under a spotlight with the arena lights down and the crowd up; everyone else and the
## field props are hidden, confetti in his kit colours. The camera orbits in close. `actors`: every SoldierActor.
## `mates`: the winning side's other soldiers, who stand applauding further back in the half-light behind him.
func begin_mvp_field(arena: Arena3D, actors: Array, so: Soldier, mates: Array = []) -> void:
	_beat = &"mvp_field"
	_t = 0.0
	_free_confetti()
	_field_arena = arena
	for a: SoldierActor in actors:
		if is_instance_valid(a) and a.visible:
			a.celebrating = false
			a.visible = false
			_field_hidden.append(a)
	arena.set_props_visible(false)
	if arena._venue != null and arena._venue.lamps_node != null:
		_field_lamps0 = arena._venue.lamps_node.visible
		arena._venue.lamps_node.visible = false   # lit strips float as stray lines with the lights down
	arena.set_crowd_mood(1.0, 0.0, 0.9)
	_field_sun0 = arena.sun.light_energy if arena.sun != null else 1.0
	var env := _arena_env()
	if env != null:
		_field_amb0 = env.ambient_light_energy
		_field_sky0 = env.background_energy_multiplier
		_field_fogl0 = env.fog_light_energy
	var kit: Dictionary = _kits[1]
	_field_root = Node3D.new()
	_field_root.name = "FieldMvp"
	add_child(_field_root)
	var was := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	_field_mvp = GltfSoldierModel.new()
	GltfSoldierModel.base_body = was
	if so != null:
		_field_mvp.set_loadout(SoldierLook3D.loadout_for(so))
		_field_mvp.set_hair(SoldierLook3D.hair_for(so))
	_field_mvp.set_outfit(kit["main"], kit["trim"], kit.get("base", Color(0, 0, 0, 0)))
	_field_mvp.scale = Vector3.ONE * GltfSoldierModel.ACTOR_SCALE
	_field_root.add_child(_field_mvp)   # faces -Z: the broadcast side
	_field_mvp.set_standby(GltfSoldierModel.Standby.CHEER)
	_field_rig = IntroLineup.light_rig(_field_root, Vector3.ZERO, kit["ring"])
	_add_field_mates(mates, kit)
	for spec in [[Vector3(4.5, 6.5, -7.0), (kit["main"] as Color).lightened(0.3), 3.0], [Vector3(-4.0, 6.0, 5.0), kit["ring"], 5.0]]:
		var s := SpotLight3D.new()
		s.light_color = spec[1]
		s.light_energy = spec[2]
		s.spot_range = 24.0
		s.spot_angle = 30.0
		s.spot_attenuation = 0.7
		_field_root.add_child(s)
		s.position = spec[0]
		s.look_at(Vector3(0, 1.2, 0), Vector3.UP)
	cam.environment = null
	cam.current = true
	if not reduced:
		_make_confetti(Vector3(0.0, 10.0, 0.0), kit)


## Up to four of the MVP's team mates in a shallow arc behind him (beyond the reach of his spotlight, so they read as
## silhouettes in the half-light), applauding out of step with each other.
func _add_field_mates(mates: Array, kit: Dictionary) -> void:
	_field_mates.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in mini(mates.size(), MATE_SPOTS.size()):
		var so: Soldier = mates[i]
		var was := GltfSoldierModel.base_body
		GltfSoldierModel.base_body = true
		var m := GltfSoldierModel.new()
		GltfSoldierModel.base_body = was
		if so != null:
			m.set_loadout(SoldierLook3D.loadout_for(so))
			m.set_hair(SoldierLook3D.hair_for(so))
		m.set_outfit(kit["main"], kit["trim"], kit.get("base", Color(0, 0, 0, 0)))
		m.scale = Vector3.ONE * GltfSoldierModel.ACTOR_SCALE
		m.cheer_clip = &"cheer_clap" if i % 3 != 2 else &""
		_field_root.add_child(m)
		m.position = MATE_SPOTS[i]
		m.rotation.y = atan2(MATE_SPOTS[i].x, MATE_SPOTS[i].z) * 0.25
		m.set_standby(GltfSoldierModel.Standby.CHEER)
		var ap := m.animation_player()
		if ap != null and ap.current_animation != &"":
			ap.seek(rng.randf() * ap.current_animation_length, true)
		_field_mates.append(m)


## The team mates behind the field MVP (tests, screenshots).
func field_mates() -> Array[GltfSoldierModel]:
	return _field_mates


## The Meshy MVP on the field (tests, screenshots), or null.
func field_mvp() -> GltfSoldierModel:
	return _field_mvp


func _arena_env() -> Environment:
	if _field_arena == null or not is_instance_valid(_field_arena) or _field_arena.world_environment == null:
		return null
	return _field_arena.world_environment.environment


func _field_frame() -> void:
	var d := smoothstep(0.0, 0.5, _t) if not reduced else 1.0
	if _field_arena != null and is_instance_valid(_field_arena):
		if _field_arena.sun != null:
			_field_arena.sun.light_energy = _field_sun0 * lerpf(1.0, 0.08, d)
		var env := _arena_env()
		if env != null:
			env.ambient_light_energy = _field_amb0 * lerpf(1.0, 0.25, d)
			env.background_energy_multiplier = _field_sky0 * lerpf(1.0, 0.3, d)
			env.fog_light_energy = _field_fogl0 * lerpf(1.0, 0.3, d)
	var pop := 1.5 * exp(-8.0 * (_t - 0.3)) if _t >= 0.3 and not reduced else 0.0
	IntroLineup.set_rig(_field_rig, smoothstep(0.2, 0.5, _t) * (1.0 + pop) if not reduced else 1.0, not low_quality)
	var a := -0.5 + (0.16 * _t if not reduced else 0.0)
	var r := lerpf(9.5, 5.6, smoothstep(0.0, 1.0, minf(_t / 3.0, 1.0)))
	var h := 1.75 + 0.2 * sin(_t * 0.5)
	var pos := Vector3(sin(a) * r, h, -cos(a) * r)
	var look := Vector3(0.0, 1.35, 0.0)
	cam.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	cam.fov = 38.0


func _release_field() -> void:
	if _field_root == null:
		return
	if _field_arena != null and is_instance_valid(_field_arena):
		if _field_arena.sun != null:
			_field_arena.sun.light_energy = _field_sun0
		var env := _arena_env()
		if env != null:
			env.ambient_light_energy = _field_amb0
			env.background_energy_multiplier = _field_sky0
			env.fog_light_energy = _field_fogl0
		_field_arena.set_props_visible(true)
		if _field_arena._venue != null and _field_arena._venue.lamps_node != null:
			_field_arena._venue.lamps_node.visible = _field_lamps0
		_field_arena.set_crowd_mood(0.0, 0.0)
	for a in _field_hidden:
		if is_instance_valid(a):
			a.visible = true
	_field_hidden.clear()
	if is_instance_valid(_field_root):
		_field_root.queue_free()
	_field_root = null
	_field_mvp = null
	_field_mates.clear()
