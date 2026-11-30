class_name Arena3D
extends Node3D
## A 3D match arena built from the same data the sim uses (ArenaMap props, surface, mirrored skins, spawn
## zones, hill, weather patch grid). Visual only: no collision, no physics, no navigation.
##
## COORDINATE CONVENTION (camera and character code rely on it)
##   sim (x, y) metres  ->  3D Vector3(x, 0, y)       i.e. sim y becomes world +Z, up is +Y, floor is y = 0.
##   Same mapping as FpsArena.to3, so a sim position can be used as-is. Field: x in [-48, 48], z in [-30, 30].
##   Team 0 (home) spawns at -x (screen-left for a camera on the +z side looking toward -z), team 1 at +x.
##   A camera at +z looking toward -z therefore sees the sim's own top-down picture, un-mirrored.
##   Characters facing +x have rotation.y = -PI/2 (forward is -Z in Godot), as FpsArena.spawn_facing_yaw.
##   Team logos are painted upright for that camera (top of the image points toward -z).
##   Heights: low cover <= 1.5 m, tall blockers 3-3.6 m, hoarding round the edge 1.1 m, stands behind it.
##
## USAGE
##   var a := Arena3D.build(ArenaMap.for_team("BOS"), weather, {"away": "MIA"})
##   add_child(a)                       # brings its own sun + sky (opts.environment = false to skip)
##   a.set_hill_color(team_color)       # tint the hill ring by its holder (Color.WHITE-ish when contested)
##   a.set_quality(Arena3D.Quality.LOW) # shadows, crowd and particle density
## Renderer: the project uses GL Compatibility (project.godot), so there are no SDFGI/SSR/SSAO/volumetric
## effects here; everything is plain spatial shaders, StandardMaterial3D and GPUParticles3D.

enum Quality { HIGH, LOW }

## Web builds are single-threaded and draw-call bound, so they default to LOW.
static var default_quality: int = Quality.LOW if OS.has_feature("web") else Quality.HIGH
## Optional model library for the field props (see scripts/ui/franchise/arena3d/props). null = every prop is built
## procedurally, exactly as before. Kinds the library has no model for fall back to the procedural prop.
static var prop_library: PropLibrary = null

const FLOOR_SHADER := preload("res://scripts/ui/franchise/arena3d/arena3d_floor.gdshader")
const PROPS_SHADER := preload("res://scripts/ui/franchise/arena3d/arena3d_props.gdshader")
const LOGO_DIR := "res://assets/logos/"
const SURFACE_COLORS := {
	"asphalt": Color(0.2, 0.21, 0.23), "concrete": Color(0.52, 0.52, 0.5),
	"turf": Color(0.2, 0.42, 0.2), "sand": Color(0.8, 0.7, 0.5),
}
const SURFACE_INDEX := {"asphalt": 0, "concrete": 1, "turf": 2, "sand": 3}
const DEFAULT_TEAM_COLORS: Array[Color] = [Color(0.25, 0.5, 0.95), Color(0.9, 0.3, 0.25)]
const RAIN_AMOUNT := {Quality.HIGH: 5000, Quality.LOW: 1400}
const SNOW_AMOUNT := {Quality.HIGH: 3000, Quality.LOW: 900}

var arena: ArenaMap
var weather: Weather
var home := ""
var away := ""
var quality: int = Quality.HIGH
var team_colors: Array[Color] = [DEFAULT_TEAM_COLORS[0], DEFAULT_TEAM_COLORS[1]]

var sun: DirectionalLight3D
var world_environment: WorldEnvironment

var _noise_tex: Texture2D
var _floor_mat: ShaderMaterial
var _props_mat: ShaderMaterial
var _glass_mat: StandardMaterial3D
var _lamp_mat: StandardMaterial3D
var _zone_mats: Array[StandardMaterial3D] = []
var _hill_ring_mat: StandardMaterial3D
var _hill_fill_mat: StandardMaterial3D
var _hill_color := Color(1.0, 0.85, 0.2)
var _crowd_nodes: Array[Node] = []
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _with_env := true
var _prop_set: PropSet
## True when the camera is on the -z sideline (view rotated 180 degrees): logo decals and the sun turn with it.
var _far_side := false


## Builds the arena for `p_arena` (null = legacy field) under `p_weather` (null = clear).
## opts: home / away (team abbreviations for the zone logos; home defaults to the field's own team),
## team_colors (Array of 2 Colors for the zone tints), quality (Arena3D.Quality), environment (bool, default true),
## far_side (bool: the camera is on the -z sideline, so logos are painted upright for it and the sun is turned 180).
static func build(p_arena: ArenaMap, p_weather: Weather = null, opts: Dictionary = {}) -> Arena3D:
	var a := Arena3D.new()
	a.name = "Arena3D"
	a.arena = p_arena if p_arena != null else ArenaMap.legacy()
	a.weather = p_weather if p_weather != null else Weather.clear()
	a.home = opts.get("home", a.arena.id)
	a.away = opts.get("away", "")
	a.quality = opts.get("quality", default_quality)
	a._with_env = opts.get("environment", true)
	a._far_side = opts.get("far_side", false)
	var tc: Array = opts.get("team_colors", [])
	if tc.size() >= 2:
		a.team_colors.assign([tc[0], tc[1]])
	a._construct()
	return a


# --- public API -------------------------------------------------------------------------

static func to3(p: Vector2, y := 0.0) -> Vector3:
	return Vector3(p.x, y, p.y)


static func to2(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## The sim field rectangle in sim (x, z) metres: Rect2(-48, -30, 96, 60).
func bounds() -> Rect2:
	return Rect2(-ArenaMap.HALF, ArenaMap.HALF * 2.0)


## Everything built, stands included, as an (x, z) rect: nothing of the venue lies outside it except the
## skyline (~130-210 m out) and the floodlight towers.
func venue_bounds() -> Rect2:
	var e := Arena3DVenue.outer_half()
	return Rect2(-e, e * 2.0)


## The start zone of `team` in (x, z): x from START_X to the edge, full depth.
func spawn_rect(team: int) -> Rect2:
	var w := ArenaMap.HALF.x - ArenaMap.START_X
	return Rect2(-ArenaMap.HALF.x if team == 0 else ArenaMap.START_X, -ArenaMap.HALF.y, w, ArenaMap.HALF.y * 2.0)


## Middle of a team's start zone on the floor (where the logo is painted).
func spawn_anchor(team: int) -> Vector3:
	return to3(spawn_rect(team).get_center())


func hill_rect() -> Rect2:
	return ArenaMap.HILL


func hill_center() -> Vector3:
	return to3(ArenaMap.HILL.get_center())


## Soldier spawn point for a team/slot, same as FpsArena.spawn_point (y = 0 here).
func spawn_point(team: int, scheme: Scheme, slot: StringName) -> Vector3:
	return to3(ArenaMap.world(team, scheme.spawn_of(slot)))


## Tints the hill ring, its pylons and its floor fill (alpha of the fill is kept).
func set_hill_color(c: Color) -> void:
	_hill_color = c
	if _hill_ring_mat != null:
		_hill_ring_mat.albedo_color = Color(c.r, c.g, c.b, 1.0)
		_hill_fill_mat.albedo_color = Color(c.r, c.g, c.b, 0.2)


## Zone tints (team 0, team 1).
func set_team_colors(c0: Color, c1: Color) -> void:
	team_colors.assign([c0, c1])
	for i in _zone_mats.size():
		var c := team_colors[i]
		_zone_mats[i].albedo_color = Color(c.r, c.g, c.b, 0.3)


## HIGH: sun shadows, crowd, full particle counts. LOW: no shadows, no crowd, ~30% of the particles.
func set_quality(q: int) -> void:
	quality = q
	var high := q == Quality.HIGH
	if sun != null:
		sun.shadow_enabled = high
	for n in _crowd_nodes:
		n.visible = high
	if _prop_set != null:
		_prop_set.set_quality(q)
	if _rain != null:
		_rain.amount = RAIN_AMOUNT[q] * (2 if weather.level == 2 else 1)
	if _snow != null:
		_snow.amount = SNOW_AMOUNT[q] * (2 if weather.level == 2 else 1)


# --- construction -----------------------------------------------------------------------

func _construct() -> void:
	arena.ensure_built()
	weather.prepare(arena)
	_make_materials()
	_build_ground()
	_build_zones()
	_build_hill()
	_build_props_and_venue()
	if _with_env:
		_build_environment()
	_build_weather_fx()
	set_hill_color(_hill_color)
	set_quality(quality)


func _make_materials() -> void:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4
	n.frequency = 0.02
	n.seed = 7
	var img := n.get_seamless_image(256, 256)
	img.generate_mipmaps()
	_noise_tex = ImageTexture.create_from_image(img)

	var w := weather
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = FLOOR_SHADER
	_floor_mat.set_shader_parameter("surface", SURFACE_INDEX.get(arena.surface, 1))
	_floor_mat.set_shader_parameter("base_col", SURFACE_COLORS.get(arena.surface, SURFACE_COLORS["concrete"]))
	_floor_mat.set_shader_parameter("noise_tex", _noise_tex)
	_floor_mat.set_shader_parameter("patch_tex", _patch_texture())
	_floor_mat.set_shader_parameter("weather", 0 if w.is_clear() else (1 if w.kind == Weather.RAIN else 2))
	_floor_mat.set_shader_parameter("level", w.level)
	_floor_mat.set_shader_parameter("wetness", (0.5 if w.level == 1 else 0.9) if w.kind == Weather.RAIN and not w.is_clear() else 0.0)
	_floor_mat.set_shader_parameter("half_size", ArenaMap.HALF)

	_props_mat = ShaderMaterial.new()
	_props_mat.shader = PROPS_SHADER
	_props_mat.set_shader_parameter("noise_tex", _noise_tex)
	_props_mat.set_shader_parameter("snow", (0.45 if w.level == 1 else 0.9) if w.kind == Weather.SNOW and not w.is_clear() else 0.0)
	_props_mat.set_shader_parameter("wet", (0.4 if w.level == 1 else 0.8) if w.kind == Weather.RAIN and not w.is_clear() else 0.0)

	_glass_mat = StandardMaterial3D.new()
	_glass_mat.vertex_color_use_as_albedo = true
	_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glass_mat.roughness = 0.1
	_glass_mat.metallic_specular = 0.9

	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.vertex_color_use_as_albedo = true
	_lamp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


## One texel per 1 m cell (R = patch depth), smoothed up 4x so patch edges are round.
func _patch_texture() -> Texture2D:
	var cols := Weather.COLS
	var rows := Weather.ROWS
	var data := PackedByteArray()
	data.resize(cols * rows)
	if not weather.is_clear():
		for y in rows:
			for x in cols:
				data[y * cols + x] = clampi(int(weather.cell_depth(x, y) * 255.0), 0, 255)
	var img := Image.create_from_data(cols, rows, false, Image.FORMAT_R8, data)
	img.resize(cols * 4, rows * 4, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _build_ground() -> void:
	var f := MeshInstance3D.new()
	f.name = "Floor"
	var pm := PlaneMesh.new()
	pm.size = ArenaMap.HALF * 2.0
	f.mesh = pm
	f.material_override = _floor_mat
	add_child(f)
	# Ground out to the horizon, under the stands and apron.
	var g := MeshInstance3D.new()
	g.name = "Ground"
	var gm := PlaneMesh.new()
	gm.size = Vector2(900, 700)
	g.mesh = gm
	var m := StandardMaterial3D.new()
	var base: Color = SURFACE_COLORS.get(arena.surface, SURFACE_COLORS["concrete"])
	m.albedo_color = Color(0.17, 0.28, 0.17) if arena.surface == "turf" else base.darkened(0.45)
	m.roughness = 1.0
	g.material_override = m
	g.position.y = -0.04
	add_child(g)
	# Lit apron right round the field.
	var a := MeshInstance3D.new()
	a.name = "Apron"
	var am := PlaneMesh.new()
	var e := Arena3DVenue.outer_half()
	am.size = e * 2.0
	a.mesh = am
	var m2 := StandardMaterial3D.new()
	m2.albedo_color = base.darkened(0.25) if arena.surface != "turf" else Color(0.3, 0.32, 0.3)
	m2.roughness = 0.95
	a.material_override = m2
	a.position.y = -0.02
	add_child(a)


func _flat(size: Vector2, pos: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _build_zones() -> void:
	for team in 2:
		var r := spawn_rect(team)
		var c := team_colors[team]
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(c.r, c.g, c.b, 0.3)
		m.roughness = 0.9
		_zone_mats.append(m)
		_flat(r.size, Vector3(r.get_center().x, 0.02, 0), m, "Zone%d" % team)
		# White boundary line at x = +-START_X.
		var lm := StandardMaterial3D.new()
		lm.albedo_color = Color(0.92, 0.92, 0.9)
		lm.roughness = 0.8
		var lx := -ArenaMap.START_X if team == 0 else ArenaMap.START_X
		_flat(Vector2(0.35, ArenaMap.HALF.y * 2.0), Vector3(lx, 0.04, 0), lm, "ZoneLine%d" % team)
		# Logo, upright for a camera on +z looking toward -z.
		var abbr := home if team == 0 else away
		var path := LOGO_DIR + abbr + ".png"
		if abbr != "" and ResourceLoader.exists(path):
			var tex: Texture2D = load(path)
			var lg := StandardMaterial3D.new()
			lg.albedo_texture = tex
			lg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lg.roughness = 0.9
			var ratio := float(tex.get_width()) / maxf(1.0, float(tex.get_height()))
			var h := minf(r.size.x * 0.8 / maxf(ratio, 1.0), 10.0)
			var logo := _flat(Vector2(h * ratio, h), Vector3(r.get_center().x, 0.06, 0), lg, "Logo%d" % team)
			if _far_side:
				logo.rotation.y = PI


func _build_hill() -> void:
	var hr := ArenaMap.HILL
	var c := hr.get_center()
	_hill_ring_mat = StandardMaterial3D.new()
	_hill_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hill_fill_mat = StandardMaterial3D.new()
	_hill_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hill_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var root := Node3D.new()
	root.name = "Hill"
	add_child(root)
	var fill := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = hr.size
	fill.mesh = pm
	fill.material_override = _hill_fill_mat
	fill.position = Vector3(c.x, 0.08, c.y)
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	var t := 0.45
	var sides := [
		[Vector3(c.x, 0, hr.position.y + t * 0.5), Vector3(hr.size.x, 0.1, t)],
		[Vector3(c.x, 0, hr.end.y - t * 0.5), Vector3(hr.size.x, 0.1, t)],
		[Vector3(hr.position.x + t * 0.5, 0, c.y), Vector3(t, 0.1, hr.size.y - t * 2.0)],
		[Vector3(hr.end.x - t * 0.5, 0, c.y), Vector3(t, 0.1, hr.size.y - t * 2.0)],
	]
	for s in sides:
		root.add_child(_box_node(s[0] + Vector3(0, 0.05, 0), s[1], _hill_ring_mat))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := Vector3(c.x + sx * (hr.size.x * 0.5), 0.0, c.y + sz * (hr.size.y * 0.5))
			root.add_child(_box_node(p + Vector3(0, 0.6, 0), Vector3(0.5, 1.2, 0.5), _hill_ring_mat))


func _box_node(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build_props_and_venue() -> void:
	var solid := Arena3DBatch.new()
	var glass := Arena3DBatch.new()
	var lamps := Arena3DBatch.new()
	if prop_library != null:
		_prop_set = PropSet.new(prop_library, _noise_tex, float(_props_mat.get_shader_parameter("snow")), float(_props_mat.get_shader_parameter("wet")))
	# ArenaMap already holds the mirrored half re-skinned through ArenaMap.mirror_skin, so drawing
	# each prop by its stored kind gives the "different object on the other side" look.
	for p in arena.props:
		if _prop_set != null and _prop_set.try_add(p["k"], p["rect"], arena.surface, p.get("color", "")):
			continue
		Arena3DProps.add(solid, glass, p["k"], p["rect"], arena.surface, p.get("color", ""))
	var crowd := {"xf": [], "shirt": [], "skin": []}
	Arena3DVenue.build(solid, lamps, crowd, arena.surface)
	var mi := solid.commit(_props_mat)
	mi.name = "Props"
	add_child(mi)
	if not glass.is_empty():
		var gi := glass.commit(_glass_mat)
		gi.name = "Glass"
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(gi)
	if _prop_set != null:
		add_child(_prop_set.root)
	var li := lamps.commit(_lamp_mat)
	li.name = "Lamps"
	li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(li)
	_build_crowd(crowd)


## The crowd: two MultiMeshes (shirts, heads) over the same seat transforms; hidden in LOW quality.
func _build_crowd(crowd: Dictionary) -> void:
	var xfs: Array = crowd["xf"]
	if xfs.is_empty():
		return
	var torso := Arena3DBatch.new()
	torso.box(Transform3D(), Vector3(0, 0.0, 0), Vector3(0.5, 0.75, 0.34), Color.WHITE)
	var head := Arena3DBatch.new()
	head.sphere(Transform3D(), Vector3(0, 0.95, 0), Vector3(0.13, 0.15, 0.13), Color.WHITE)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	for part in [[torso, "shirt", "CrowdShirts"], [head, "skin", "CrowdHeads"]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = (part[0] as Arena3DBatch).commit(mat).mesh
		mm.instance_count = xfs.size()
		var cols: Array = crowd[part[1]]
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
			mm.set_instance_color(i, (cols[i] as Color).srgb_to_linear())
		var mmi := MultiMeshInstance3D.new()
		mmi.name = part[2]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_crowd_nodes.append(mmi)


func _build_environment() -> void:
	var w := weather
	var rain := w.kind == Weather.RAIN and not w.is_clear()
	var snow := w.kind == Weather.SNOW and not w.is_clear()
	var sky_mat := ProceduralSkyMaterial.new()
	var env := Environment.new()
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -38 + (180.0 if _far_side else 0.0), 0)
	if rain:
		sky_mat.sky_top_color = Color(0.3, 0.34, 0.4)
		sky_mat.sky_horizon_color = Color(0.52, 0.56, 0.6)
		sky_mat.ground_horizon_color = Color(0.4, 0.43, 0.46)
		sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.25)
		sun.light_energy = 0.55 if w.level == 1 else 0.4
		sun.light_color = Color(0.78, 0.83, 0.92)
		env.fog_light_color = Color(0.5, 0.54, 0.58)
		env.fog_density = 0.0016 if w.level == 1 else 0.0028
	elif snow:
		sky_mat.sky_top_color = Color(0.55, 0.6, 0.68)
		sky_mat.sky_horizon_color = Color(0.82, 0.85, 0.89)
		sky_mat.ground_horizon_color = Color(0.7, 0.73, 0.77)
		sky_mat.ground_bottom_color = Color(0.45, 0.48, 0.52)
		sun.light_energy = 0.75 if w.level == 1 else 0.55
		sun.light_color = Color(0.92, 0.94, 1.0)
		env.fog_light_color = Color(0.78, 0.81, 0.86)
		env.fog_density = 0.0016 if w.level == 1 else 0.0026
	else:
		sky_mat.sky_top_color = Color(0.22, 0.42, 0.78)
		sky_mat.sky_horizon_color = Color(0.68, 0.78, 0.9)
		sky_mat.ground_horizon_color = Color(0.6, 0.66, 0.72)
		sky_mat.ground_bottom_color = Color(0.3, 0.33, 0.36)
		sun.light_energy = 1.25
		sun.light_color = Color(1.0, 0.96, 0.88)
		env.fog_light_color = Color(0.68, 0.77, 0.88)
		env.fog_density = 0.0007
	sky_mat.sun_angle_max = 0.0
	sky_mat.sun_curve = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = env
	add_child(world_environment)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 170.0
	sun.directional_shadow_split_1 = 0.25
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	add_child(sun)


func _build_weather_fx() -> void:
	if weather.is_clear():
		return
	var ext := Arena3DVenue.outer_half()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(ext.x * 0.9, 0.1, ext.y * 0.9)
	pm.gravity = Vector3.ZERO
	var p := GPUParticles3D.new()
	p.position = Vector3(0, 16, 0)
	p.visibility_aabb = AABB(Vector3(-ext.x, -18, -ext.y), Vector3(ext.x * 2.0, 22, ext.y * 2.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.process_material = pm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if weather.kind == Weather.RAIN:
		p.name = "Rain"
		pm.direction = Vector3(0.14, -1.0, 0.05)
		pm.spread = 1.5
		pm.initial_velocity_min = 24.0
		pm.initial_velocity_max = 28.0
		pm.particle_flag_align_y = true
		var bm := BoxMesh.new()
		bm.size = Vector3(0.03, 1.1, 0.03)
		mat.albedo_color = Color(0.8, 0.86, 0.96, 0.4)
		bm.material = mat
		p.draw_pass_1 = bm
		p.lifetime = 0.8
		p.preprocess = 1.0
		_rain = p
	else:
		p.name = "Snow"
		pm.direction = Vector3(0.2, -1.0, 0.1)
		pm.spread = 25.0
		pm.initial_velocity_min = 1.6
		pm.initial_velocity_max = 3.0
		pm.scale_min = 0.6
		pm.scale_max = 1.5
		var qm := QuadMesh.new()
		qm.size = Vector2(0.16, 0.16)
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.albedo_color = Color(1, 1, 1, 0.9)
		var gt := GradientTexture2D.new()
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(0.5, 0.0)
		gt.width = 32
		gt.height = 32
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 1))
		grad.set_color(1, Color(1, 1, 1, 0))
		gt.gradient = grad
		mat.albedo_texture = gt
		qm.material = mat
		p.draw_pass_1 = qm
		p.lifetime = 7.0
		p.preprocess = 7.0
		_snow = p
	add_child(p)
