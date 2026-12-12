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
##   a.set_quality(Arena3D.Quality.LOW) # shadows, crowd, cones, grade, vignette and particle density
## Renderer: the project uses GL Compatibility (project.godot), so there are no SDFGI/SSR/SSAO/volumetric
## effects here; everything is plain spatial shaders, StandardMaterial3D and GPUParticles3D. Ambient occlusion is
## baked into the venue's vertex colours; the look is a warm key light, soft shadows, depth fog, a colour grade
## (Environment adjustments) and a vignette over the 3D picture. The venue itself lives in Arena3DVenue (venue_*.gd).

enum Quality { HIGH, LOW }

## Web builds are single-threaded and draw-call bound, so they default to LOW.
static var default_quality: int = Quality.LOW if OS.has_feature("web") else Quality.HIGH
## Optional model library for the field props (see scripts/ui/franchise/arena3d/props). null = every prop is built
## procedurally, exactly as before. Kinds the library has no model for fall back to the procedural prop.
static var prop_library: PropLibrary = null


## Drop the shared prop library. PropModel.accept holds lambda Callables, and a static var that still owns them at
## shutdown crashes the engine on exit (exit code 139). Call before quit(); the next arena rebuilds it on demand.
static func release_shared() -> void:
	prop_library = null

const FLOOR_SHADER := preload("res://scripts/ui/franchise/arena3d/arena3d_floor.gdshader")
const PROPS_SHADER := preload("res://scripts/ui/franchise/arena3d/arena3d_props.gdshader")
const VIGNETTE_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_vignette.gdshader")
const GROUND_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_ground.gdshader")
const LOGO_DIR := "res://assets/logos/"
const PSL_LOGO := "res://assets/branding/psl_logo.png"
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
var _venue: Arena3DVenue
## Floor decals as a paint grid (see FloorPaint); the floor shader reads its mask texture.
var floor_paint: FloorPaint
var _vignette: CanvasLayer
var _env: Environment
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


## The crowd's mood (see Arena3DVenue.set_crowd_mood): all 0 is the usual crowd.
func set_crowd_mood(hype: float, thin: float, glow := 0.0) -> void:
	if _venue != null:
		_venue.set_crowd_mood(hype, thin, glow)


## Shows or hides the field's props (cover, vehicles, glass): the pregame line-ups stand on a clear touchline.
func set_props_visible(on: bool) -> void:
	for n in [get_node_or_null(^"Props"), get_node_or_null(^"Glass"), _prop_set.root if _prop_set != null else null]:
		if n != null:
			n.visible = on


## HIGH: sun shadows, animated crowd, light cones, colour grade, vignette, window-lit skyline, full particle counts.
## LOW: no shadows, a cheap crowd band, no cones, no grade pass, no vignette, plain skyline, lighter floor shader,
## ~30% of the particles.
func set_quality(q: int) -> void:
	quality = q
	var high := q == Quality.HIGH
	if sun != null:
		sun.shadow_enabled = high
	if _venue != null:
		_venue.set_quality(q)
	if _vignette != null:
		_vignette.visible = high
	if _env != null:
		_env.adjustment_enabled = high
	if _floor_mat != null:
		_floor_mat.set_shader_parameter("low_quality", not high)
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
	_floor_mat.set_shader_parameter("start_x", ArenaMap.START_X)
	floor_paint = FloorPaint.from_arena(arena)
	if ResourceLoader.exists(PSL_LOGO):
		_floor_mat.set_shader_parameter("psl_tex", load(PSL_LOGO))
		_floor_mat.set_shader_parameter("has_psl", true)
		_floor_mat.set_shader_parameter("psl_flip", _far_side)
	_floor_mat.set_shader_parameter("paint_tex", floor_paint.build_texture())
	_floor_mat.set_shader_parameter("has_paint", floor_paint.painted_cells() > 0)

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
	# Ground out to the horizon, under the stands and apron, fading into the haze with distance.
	var g := MeshInstance3D.new()
	g.name = "Ground"
	var gm := PlaneMesh.new()
	gm.size = Vector2(1400, 1100)
	g.mesh = gm
	var base: Color = SURFACE_COLORS.get(arena.surface, SURFACE_COLORS["concrete"])
	var rain := weather.kind == Weather.RAIN and not weather.is_clear()
	var snow := weather.kind == Weather.SNOW and not weather.is_clear()
	var m := ShaderMaterial.new()
	m.shader = GROUND_SHADER
	var gcol := Color(0.17, 0.3, 0.16) if arena.surface == "turf" else (Color(0.72, 0.6, 0.42) if arena.surface == "sand" else base.darkened(0.4))
	if snow:
		gcol = gcol.lerp(Color(0.88, 0.9, 0.95), 0.75)
	elif rain:
		gcol = gcol.darkened(0.2)
	m.set_shader_parameter("ground_col", gcol)
	m.set_shader_parameter("haze_color", _haze_color(rain, snow))
	m.set_shader_parameter("haze_k", 0.0022 if not (rain or snow) else (0.0045 if weather.level <= 1 else 0.0075))
	m.set_shader_parameter("noise_tex", _noise_tex)
	g.material_override = m
	g.position.y = -0.04
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	if prop_library != null:
		_prop_set = PropSet.new(prop_library, _noise_tex, float(_props_mat.get_shader_parameter("snow")), float(_props_mat.get_shader_parameter("wet")))
	# ArenaMap already holds the mirrored half re-skinned through ArenaMap.mirror_skin, so drawing
	# each prop by its stored kind gives the "different object on the other side" look.
	for p in arena.props:
		if FloorPaint.KIND_MAT.has(p["k"]):
			continue   # floor decals are painted into the floor (FloorPaint), not built as geometry
		if _prop_set != null and _prop_set.try_add(p["k"], p["rect"], arena.surface, p.get("color", "")):
			continue
		Arena3DProps.add(solid, glass, p["k"], p["rect"], arena.surface, p.get("color", ""))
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
	_venue = Arena3DVenue.new()
	var rain := weather.kind == Weather.RAIN and not weather.is_clear()
	var snow := weather.kind == Weather.SNOW and not weather.is_clear()
	var brand := _brand()
	add_child(_venue.build({
		"surface": arena.surface, "home": home, "away": away, "team_colors": team_colors,
		"brand_colors": brand["main"], "brand_accents": brand["accent"],
		"home_name": _team_name(home), "away_name": _team_name(away), "venue": arena.venue,
		"weather_kind": "rain" if rain else ("snow" if snow else ""), "weather_level": weather.level,
		"props_mat": _props_mat, "haze": _haze_color(rain, snow), "quality": quality}))


## Full upper-case team name ("DETROIT IRONMEN") from the league table, or the abbreviation.
func _team_name(abbr: String) -> String:
	for t in LeagueData.TEAMS:
		if t[0] == abbr:
			return (str(t[1]) + " " + str(t[2])).to_upper()
	return abbr


## Venue branding colours of the home and away teams: [main, accent] each, from the league table. A near-black primary
## makes the secondary the main colour so stands, banners and crowd do not go black. Falls back to the kit colours.
func _brand() -> Dictionary:
	var main: Array[Color] = [team_colors[0], team_colors[1]]
	var accent: Array[Color] = [Color.WHITE, Color.WHITE]
	var abbrs := [home, away]
	for i in 2:
		for t in LeagueData.TEAMS:
			if t[0] == abbrs[i]:
				var c1 := Color.html(str(t[3]))
				var c2 := Color.html(str(t[4]))
				if c1.get_luminance() < 0.12 and c2.get_luminance() > c1.get_luminance():
					main[i] = c2
					accent[i] = c1.lightened(0.25)
				else:
					main[i] = c1
					accent[i] = c2
	return {"main": main, "accent": accent}


## Horizon / fog colour for the weather: the skyline and the ground fade into it.
func _haze_color(rain: bool, snow: bool) -> Color:
	if rain:
		return Color(0.5, 0.54, 0.58)
	if snow:
		return Color(0.78, 0.81, 0.86)
	return Color(0.72, 0.8, 0.9)


## Sky, one warm key light with soft shadows, sky ambient, depth fog and a light colour grade. The same grade is
## used in every weather (only the numbers shift) so clear, rain and snow read as one broadcast look.
## GL Compatibility has no SSAO / SSIL: ambient occlusion is baked into the venue's vertex colours instead.
func _build_environment() -> void:
	var w := weather
	var rain := w.kind == Weather.RAIN and not w.is_clear()
	var snow := w.kind == Weather.SNOW and not w.is_clear()
	var sky_mat := ProceduralSkyMaterial.new()
	var env := Environment.new()
	_env = env
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48, -38 + (180.0 if _far_side else 0.0), 0)
	env.fog_light_color = _haze_color(rain, snow)
	if rain:
		sky_mat.sky_top_color = Color(0.3, 0.34, 0.4)
		sky_mat.sky_horizon_color = Color(0.52, 0.56, 0.6)
		sky_mat.ground_horizon_color = Color(0.5, 0.54, 0.58)
		sky_mat.ground_bottom_color = Color(0.2, 0.22, 0.25)
		sun.light_energy = 0.6 if w.level == 1 else 0.45
		sun.light_color = Color(0.82, 0.86, 0.94)
		env.fog_density = 0.0016 if w.level == 1 else 0.0028
		env.adjustment_saturation = 0.96
		env.adjustment_contrast = 1.07
	elif snow:
		sky_mat.sky_top_color = Color(0.55, 0.6, 0.68)
		sky_mat.sky_horizon_color = Color(0.82, 0.85, 0.89)
		sky_mat.ground_horizon_color = Color(0.78, 0.81, 0.86)
		sky_mat.ground_bottom_color = Color(0.45, 0.48, 0.52)
		sun.light_energy = 0.7 if w.level == 1 else 0.55
		sun.light_color = Color(0.96, 0.95, 1.0)
		env.fog_density = 0.0016 if w.level == 1 else 0.0026
		env.adjustment_saturation = 1.05
		env.adjustment_contrast = 1.12
	else:
		sky_mat.sky_top_color = Color(0.2, 0.4, 0.76)
		sky_mat.sky_horizon_color = Color(0.62, 0.75, 0.92)
		sky_mat.ground_horizon_color = Color(0.72, 0.8, 0.9)
		sky_mat.ground_bottom_color = Color(0.32, 0.35, 0.38)
		sun.light_energy = 1.15
		sun.light_color = Color(1.0, 0.92, 0.78)    # warm key
		env.fog_density = 0.0006
		env.adjustment_saturation = 1.18
		env.adjustment_contrast = 1.12
	sky_mat.sky_curve = 0.12
	sky_mat.ground_curve = 0.05
	sky_mat.sun_angle_max = 0.0
	sky_mat.sun_curve = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.fog_enabled = true
	env.fog_sky_affect = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.98
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = env
	add_child(world_environment)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 150.0
	sun.directional_shadow_split_1 = 0.3
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.8
	add_child(sun)
	# Vignette over the 3D picture (the HUD is not in this viewport).
	_vignette = CanvasLayer.new()
	_vignette.name = "Vignette"
	_vignette.layer = -1
	var vr := ColorRect.new()
	vr.set_anchors_preset(Control.PRESET_FULL_RECT)
	vr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	vm.shader = VIGNETTE_SHADER
	vr.material = vm
	_vignette.add_child(vr)
	add_child(_vignette)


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
