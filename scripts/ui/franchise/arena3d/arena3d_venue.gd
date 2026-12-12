class_name Arena3DVenue
extends RefCounted
## Everything around the field so the broadcast, Follow and tactical cameras all see a finished venue, built in the
## shared hand-authored low-poly style (chunky boxes, baked ambient occlusion in vertex colours, no third-party assets):
##   ad hoardings on the edge with sponsor-style panels (invented brands, league and team colours, see VenueSigns)
##   four stands with tiered seating, aisles and handrails, front barrier, player tunnels, roofs on the long sides with
##   ribbon boards and rooftop screens, back walls with banners, flags and end scoreboards
##   a crowd (MultiMesh, bobbing in the shader) in colour clusters with team-colour sections behind each end
##   lattice floodlight towers with lamp banks and faint light cones
##   a skyline per surface (VenueSkyline)
## Static geometry in sim metres (see Arena3D for the coordinate convention). Nothing here lies inside the sim field
## rectangle; the footprint is Arena3DVenue.outer_half() plus the floodlight towers and the skyline.
##
## USAGE   var v := Arena3DVenue.new(); var root := v.build(opts); add_child(root); v.set_quality(q)
## opts: surface, home, away, team_colors (2), weather_kind ("" / "rain" / "snow"), weather_level, props_mat, haze (Color),
##       quality.

const OFF := 3.0          ## apron between the field edge and the first stand tier
const TIERS := 7
const TIER_D := 1.1
const TIER_H := 0.75
const SEAT_SPACING := 0.9
const HOARD_H := 1.1
const HOARD_T := 0.35
const GAP := 0.02         ## hoardings stand this far outside the field edge
const ROOF_FROM := 4      ## first tier under the roof on the long sides
const AISLE_W := 1.4
const TUNNEL_HALF := 2.8

const SEAT_BASE: Array[Color] = [Color(0.17, 0.2, 0.3), Color(0.22, 0.23, 0.27)]
const SHIRT_COLS: Array[Color] = [Color(0.8, 0.2, 0.2), Color(0.2, 0.35, 0.8), Color(0.9, 0.9, 0.9), Color(0.95, 0.75, 0.2),
	Color(0.25, 0.25, 0.28), Color(0.2, 0.6, 0.35), Color(0.9, 0.5, 0.2), Color(0.55, 0.3, 0.7)]
const SKIN_COLS: Array[Color] = [Color(0.93, 0.76, 0.62), Color(0.78, 0.58, 0.42), Color(0.55, 0.38, 0.27), Color(0.35, 0.24, 0.17)]
const CROWD_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_crowd.gdshader")
const SKY_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_skyline.gdshader")
const SIGNS_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_crowd_signs.gdshader")
const GLOW_SHADER := preload("res://scripts/ui/franchise/arena3d/venue_glow.gdshader")

var root: Node3D
var crowd_high: Array[Node] = []
var crowd_low: Array[Node] = []
var cones: MeshInstance3D
var signs_node: MeshInstance3D
var solid_node: MeshInstance3D
var lamps_node: MeshInstance3D
var skyline_node: MeshInstance3D
var crowd_signs: MultiMeshInstance3D
var pools: MeshInstance3D
var halos: MeshInstance3D

var _solid := Arena3DBatch.new()
var _lamps := Arena3DBatch.new()
var _low := Arena3DBatch.new()
var _sv := PackedVector3Array()
var _sn := PackedVector3Array()
var _suv := PackedVector2Array()
var _si := PackedInt32Array()
var _crowd := {"xf": [], "shirt": [], "skin": []}
var _surface := "concrete"
var _home := ""
var _away := ""
var _tc: Array[Color] = [Color(0.25, 0.5, 0.95), Color(0.9, 0.3, 0.25)]
var _ta: Array[Color] = [Color.WHITE, Color.WHITE]   # accent colours
var _home_name := ""
var _away_name := ""
var _venue_name := ""
var _sign_inst := {"xf": [], "cell": [], "tint": []}
var _pool_mat: ShaderMaterial
var _halo_mat: ShaderMaterial
var _signs_mat: ShaderMaterial
var _glow_pool := 0.3
var _glow_halo := 0.5
var _night := 0.0
var _kind := ""
var _level := 0
var _occ := 0.75
var _lamp_mat: StandardMaterial3D
var _crowd_mat: ShaderMaterial
var _sky_mat: ShaderMaterial
var _cone_mat: StandardMaterial3D
var _signs_tex: ImageTexture


## Edge of the sim field plus the venue's outer reach on each axis.
static func outer_half() -> Vector2:
	return Vector2(ArenaMap.HALF.x + OFF + TIERS * TIER_D, ArenaMap.HALF.y + OFF + TIERS * TIER_D)


## Height of the top seat row.
static func top_row_height() -> float:
	return 0.9 + (TIERS - 1) * TIER_H


func build(opts: Dictionary) -> Node3D:
	_surface = opts.get("surface", "concrete")
	_home = opts.get("home", "")
	_away = opts.get("away", "")
	var tc: Array = opts.get("brand_colors", opts.get("team_colors", []))
	if tc.size() >= 2:
		_tc.assign([tc[0], tc[1]])
	var ta: Array = opts.get("brand_accents", [])
	if ta.size() >= 2:
		_ta.assign([ta[0], ta[1]])
	_home_name = opts.get("home_name", _home)
	_away_name = opts.get("away_name", _away)
	_venue_name = opts.get("venue", "")
	_kind = opts.get("weather_kind", "")
	_level = int(opts.get("weather_level", 0))
	_occ = 0.9 if _kind == "" else (0.66 if _kind == "rain" else 0.74)
	var haze: Color = opts.get("haze", Color(0.68, 0.77, 0.88))
	root = Node3D.new()
	root.name = "Venue"
	_make_materials(haze)
	_hoardings()
	_stands()
	_towers()
	_corner_details()
	var sky := Arena3DBatch.new()
	VenueSkyline.build(sky, _surface)
	root.add_child(_commit(_solid, opts["props_mat"], "VenueStructure", false))
	solid_node = root.get_child(root.get_child_count() - 1)
	lamps_node = _commit(_lamps, _lamp_mat, "VenueLamps", false)
	root.add_child(lamps_node)
	skyline_node = _commit(sky, _sky_mat, "Skyline", false)
	root.add_child(skyline_node)
	_commit_signs()
	_commit_crowd()
	_commit_cones()
	_commit_glows()
	set_quality(int(opts.get("quality", 0)))
	return root


## HIGH: animated crowd, cones. LOW: a cheap crowd band (one box per few seats, no heads, no animation), no cones.
func set_quality(q: int) -> void:
	var high := q == 0
	for n in crowd_high:
		n.visible = high
	for n in crowd_low:
		n.visible = not high
	if cones != null:
		cones.visible = high
	if _sky_mat != null:
		_sky_mat.set_shader_parameter("windows", high)
	if crowd_signs != null:
		crowd_signs.visible = high
	if halos != null:
		halos.visible = high


## The crowd's mood (HIGH tier; the LOW band is static): `hype` 0..1 gets more of them bouncing, higher; `thin` 0..1 is
## the share of seats left empty. Both 0 is the usual crowd.
func set_crowd_mood(hype: float, thin: float, glow := 0.0) -> void:
	if _crowd_mat != null:
		_crowd_mat.set_shader_parameter("hype", clampf(hype, 0.0, 1.0))
		_crowd_mat.set_shader_parameter("thin", clampf(thin, 0.0, 1.0))
		_crowd_mat.set_shader_parameter("glow", maxf(glow, 0.0))


## 0 = day, 1 = night: stronger floodlight pools, halos and cones.
func set_night(amount: float) -> void:
	_night = clampf(amount, 0.0, 1.0)
	_apply_glow()


func _apply_glow() -> void:
	var m := 1.0 + _night * 1.2
	if _pool_mat != null:
		_pool_mat.set_shader_parameter("strength", _glow_pool * m)
	if _halo_mat != null:
		_halo_mat.set_shader_parameter("strength", _glow_halo * m)
	if _cone_mat != null:
		_cone_mat.albedo_color = Color(1, 1, 1, 1).lerp(Color(1.8, 1.8, 1.8, 1), _night)


func _commit(b: Arena3DBatch, mat: Material, node_name: String, shadow: bool) -> MeshInstance3D:
	var mi := b.commit(mat)
	mi.name = node_name
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _make_materials(haze: Color) -> void:
	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.vertex_color_use_as_albedo = true
	_lamp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_crowd_mat = ShaderMaterial.new()
	_crowd_mat.shader = CROWD_SHADER
	_crowd_mat.set_shader_parameter("tint", 1.0 if _kind == "" else 0.88)
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	_sky_mat.set_shader_parameter("haze_color", haze)
	_sky_mat.set_shader_parameter("haze_k", 0.0022 if _kind == "" else (0.0045 if _level <= 1 else 0.0075))
	_sky_mat.set_shader_parameter("window_lit", 0.3 if _kind == "" else 0.5)
	_sky_mat.set_shader_parameter("night_boost", 0.0 if _kind == "" else 0.25)
	_cone_mat = StandardMaterial3D.new()
	_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cone_mat.vertex_color_use_as_albedo = true
	_cone_mat.disable_fog = true
	_cone_mat.no_depth_test = false
	_cone_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_signs_tex = VenueSigns.build(_home, _away, _tc[0], _tc[1], {"a0": _ta[0], "a1": _ta[1],
		"home_name": _home_name, "away_name": _away_name, "venue": _venue_name})
	_signs_mat = ShaderMaterial.new()
	_signs_mat.shader = SIGNS_SHADER
	_signs_mat.set_shader_parameter("atlas", _signs_tex)
	_signs_mat.set_shader_parameter("cell", Vector2(VenueSigns.SIGN) / Vector2(VenueSigns.ATLAS) - Vector2(2, 2) / Vector2(VenueSigns.ATLAS))
	_pool_mat = ShaderMaterial.new()
	_pool_mat.shader = GLOW_SHADER
	_pool_mat.set_shader_parameter("falloff", 1.5)
	_halo_mat = ShaderMaterial.new()
	_halo_mat.shader = GLOW_SHADER
	_halo_mat.set_shader_parameter("falloff", 2.4)
	_glow_pool = 0.55 if _kind == "" else (0.95 if _kind == "rain" else 0.8)
	_glow_halo = 0.5 if _kind == "" else (0.9 if _kind == "rain" else 0.8)
	_apply_glow()


# --- signs (textured quads, one mesh) -----------------------------------------------------------

## A quad centred on `c` in the frame `base`, facing along right x up, spanning w x h, showing `uv`.
func _sign(base: Transform3D, c: Vector3, right: Vector3, w: float, h: float, uv: Rect2) -> void:
	var r := base.basis * right
	var u := base.basis * Vector3.UP
	var p := base * c
	var n := r.cross(u).normalized()
	var k := _sv.size()
	_sv.append(p - r * w * 0.5 - u * h * 0.5)
	_sv.append(p + r * w * 0.5 - u * h * 0.5)
	_sv.append(p + r * w * 0.5 + u * h * 0.5)
	_sv.append(p - r * w * 0.5 + u * h * 0.5)
	for i in 4:
		_sn.append(n)
	_suv.append(Vector2(uv.position.x, uv.end.y))
	_suv.append(uv.end)
	_suv.append(Vector2(uv.end.x, uv.position.y))
	_suv.append(uv.position)
	_si.append_array([k, k + 2, k + 1, k, k + 3, k + 2])   # Godot front faces wind clockwise


func _commit_signs() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _sv
	arrays[Mesh.ARRAY_NORMAL] = _sn
	arrays[Mesh.ARRAY_TEX_UV] = _suv
	arrays[Mesh.ARRAY_INDEX] = _si
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _signs_tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission_texture = _signs_tex
	m.emission_energy_multiplier = 0.55
	m.cull_mode = BaseMaterial3D.CULL_BACK
	mesh.surface_set_material(0, m)
	signs_node = MeshInstance3D.new()
	signs_node.name = "VenueSigns"
	signs_node.mesh = mesh
	signs_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(signs_node)


# --- hoardings -----------------------------------------------------------------------------------

func _hoardings() -> void:
	var hx := ArenaMap.HALF.x
	var hy := ArenaMap.HALF.y
	var t := HOARD_T
	var id := Transform3D()
	var body := Color(0.18, 0.19, 0.22)
	var rail := Color(0.82, 0.83, 0.86)
	var plinth := Color(0.1, 0.1, 0.12)
	# Bodies, one continuous box per side, a dark plinth, a pale top rail and a thin orange kicker.
	for sz in [-1.0, 1.0]:
		var zc: float = sz * (hy + GAP + t * 0.5)
		_solid.box(id, Vector3(0, 0, zc), Vector3(hx * 2.0 + 2.0 * (GAP + t), HOARD_H, t), body)
		_solid.box(id, Vector3(0, 0, zc + sz * 0.02), Vector3(hx * 2.0 + 2.0 * (GAP + t) + 0.05, 0.14, t + 0.04), plinth)
		_solid.box(id, Vector3(0, HOARD_H, zc), Vector3(hx * 2.0 + 2.0 * (GAP + t), 0.07, t + 0.06), rail)
		_lamps.box(id, Vector3(0, HOARD_H - 0.12, sz * (hy + GAP + 0.005)), Vector3(hx * 2.0, 0.04, 0.01), Color(1.0, 0.78, 0.35))
	for sx in [-1.0, 1.0]:
		var xc: float = sx * (hx + GAP + t * 0.5)
		_solid.box(id, Vector3(xc, 0, 0), Vector3(t, HOARD_H, hy * 2.0), body)
		_solid.box(id, Vector3(xc + sx * 0.02, 0, 0), Vector3(t + 0.04, 0.14, hy * 2.0 + 0.05), plinth)
		_solid.box(id, Vector3(xc, HOARD_H, 0), Vector3(t + 0.06, 0.07, hy * 2.0), rail)
		_lamps.box(id, Vector3(sx * (hx + GAP + 0.005), HOARD_H - 0.12, 0), Vector3(0.01, 0.04, hy * 2.0), Color(1.0, 0.78, 0.35))
	# Panels: 4 m wide, 0.9 m tall, facing the field, reading left to right as seen from the pitch.
	var n_long := int(hx * 2.0 / 4.0)
	for sz in [-1.0, 1.0]:
		for k in n_long:
			var x := -hx + (k + 0.5) * 4.0
			var cell := _long_cell(k, int(sz))
			_sign(id, Vector3(x, 0.58, sz * (hy + GAP - 0.005)), Vector3(-sz, 0, 0), 3.9, 0.92, VenueSigns.cell_uv(cell))
	var n_end := int(hy * 2.0 / 4.0)
	for sx in [-1.0, 1.0]:
		for k in n_end:
			var z := -hy + (k + 0.5) * 4.0
			var cell := 1 if sx < 0.0 else 2     # the end's own team, then league, then a sponsor
			match k % 3:
				1:
					cell = 0 if k % 2 == 0 else 3
				2:
					cell = VenueSigns.sponsor_cell(k * 3 + (3 if sx > 0.0 else 0))
			_sign(id, Vector3(sx * (hx + GAP - 0.005), 0.58, z), Vector3(0, 0, sx), 3.9, 0.92, VenueSigns.cell_uv(cell))


func _long_cell(k: int, side: int) -> int:
	var home_half := k < 12      # x < 0 is the home half
	match k % 4:
		0:
			return 1 if home_half else 2
		2:
			return 0 if (k / 4) % 2 == 0 else 3
	return VenueSigns.sponsor_cell(k * 5 + (side + 1) * 3)


# --- stands --------------------------------------------------------------------------------------

func _stands() -> void:
	var ext := outer_half()
	# yaw maps local +z to the outward normal: +z -> 0, -z -> PI, +x -> PI/2, -x -> -PI/2.
	_stand_side(0.0, ArenaMap.HALF.y, ext.x, 1, -1)
	_stand_side(PI, ArenaMap.HALF.y, ext.x, 2, -1)
	_stand_side(PI * 0.5, ArenaMap.HALF.x, ArenaMap.HALF.y + OFF, 3, 1)
	_stand_side(-PI * 0.5, ArenaMap.HALF.x, ArenaMap.HALF.y + OFF, 4, 0)


## One stand side. `yaw` turns local +z to point away from the field; `edge` is the field half-size on that axis;
## `half_len` the half length of the side along its tangent; `end_team` is -1 for a long side, else the team whose
## fans sit behind that end.
func _stand_side(yaw: float, edge: float, half_len: float, seed_i: int, end_team: int) -> void:
	var base := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var len := half_len * 2.0
	var secs := maxi(1, roundi(len / 12.0))
	var sw := len / secs
	var concrete := Color(0.56, 0.56, 0.59)
	var is_end := end_team >= 0
	var d_front := edge + OFF
	var top := top_row_height()
	# Risers, nosings and baked AO at the foot of each riser.
	for i in TIERS:
		var d := d_front + (i + 0.5) * TIER_D
		var h := 0.9 + i * TIER_H
		var h_prev := 0.0 if i == 0 else 0.9 + (i - 1) * TIER_H
		var tone := concrete.lightened(0.02 * i)
		_solid.box(base, Vector3(0, 0, d), Vector3(len, h, TIER_D), tone)
		_solid.box(base, Vector3(0, h - 0.06, d - TIER_D * 0.5 + 0.03), Vector3(len, 0.06, 0.07), Color(0.3, 0.3, 0.34))
		_solid.box(base, Vector3(0, h_prev, d - TIER_D * 0.5 - 0.012), Vector3(len, 0.26 if i > 0 else 0.4, 0.03), tone.darkened(0.45))
	# Seats, crowd and aisles per section.
	for k in secs:
		var sec_x0 := -half_len + k * sw
		var x0 := sec_x0 + AISLE_W * 0.5
		var x1 := sec_x0 + sw - AISLE_W * 0.5
		var cx := (x0 + x1) * 0.5
		var wx := (base * Vector3(cx, 0, 0)).x
		var team_c := _tc[end_team] if is_end else (_tc[0] if wx < 0.0 else _tc[1])
		var base_c: Color = (team_c.darkened(0.25) if is_end else SEAT_BASE[(k + seed_i) % 2])
		var accent: Color = Color(0.92, 0.92, 0.94) if is_end else team_c.lerp(Color(0.96, 0.62, 0.1), 0.25)
		for i in TIERS:
			var d := d_front + (i + 0.5) * TIER_D
			var h := 0.9 + i * TIER_H
			var sc := base_c
			if is_end:
				sc = base_c if (i + k) % 3 != 0 else accent.darkened(0.05)
			elif i == 3 or i == 5:
				sc = accent.darkened(0.1) if i == 3 else Color(0.8, 0.8, 0.83)
			for seg in _segments(x0, x1, i <= 2):
				var rw: float = seg.y - seg.x
				if rw < 0.5:
					continue
				var sx_c: float = (seg.x + seg.y) * 0.5
				_solid.box(base, Vector3(sx_c, h, d - 0.18), Vector3(rw - 0.08, 0.1, 0.46), sc)                       # seat pad
				_solid.box(base, Vector3(sx_c, h + 0.1, d + 0.12), Vector3(rw - 0.08, 0.42, 0.08), sc.lightened(0.06))   # back rest
				_crowd_row(base, seg.x, seg.y, i, h, d, k, seed_i, team_c, is_end, end_team)
	# Aisles: pale treads and a sloped handrail with posts.
	for k in secs + 1:
		var ax := -half_len + k * sw
		var edge_aisle := k == 0 or k == secs
		for i in TIERS:
			if i <= 2 and absf(ax) < TUNNEL_HALF + 0.3:
				continue
			var d := d_front + (i + 0.5) * TIER_D
			var h := 0.9 + i * TIER_H
			_solid.box(base, Vector3(ax, 0, d), Vector3(AISLE_W if not edge_aisle else AISLE_W * 0.5, h + 0.025, TIER_D), Color(0.72, 0.72, 0.75))
			_solid.box(base, Vector3(ax, h + 0.02, d - TIER_D * 0.5 + 0.04), Vector3(AISLE_W * 0.9, 0.03, 0.1), Color(0.9, 0.82, 0.2))   # nosing stripe
		if edge_aisle or absf(ax) < TUNNEL_HALF + 0.3:
			continue
		var p0 := Vector3(ax, 0.9 + 1.0, d_front + 0.5 * TIER_D)
		var p1 := Vector3(ax, 0.9 + (TIERS - 1) * TIER_H + 1.0, d_front + (TIERS - 0.5) * TIER_D)
		_beam(base, p0, p1, 0.06, Color(0.85, 0.86, 0.9))
		for i in range(0, TIERS, 2):
			var h := 0.9 + i * TIER_H
			_solid.box(base, Vector3(ax, h, d_front + (i + 0.5) * TIER_D), Vector3(0.06, 1.0, 0.06), Color(0.85, 0.86, 0.9))
	# Front barrier (a low wall with a rail), open at the tunnel.
	var half_gap := TUNNEL_HALF + 0.9
	for s in [-1.0, 1.0]:
		var bx0: float = s * half_gap
		var bx1: float = s * half_len
		var bc := (bx0 + bx1) * 0.5
		var bl := absf(bx1 - bx0)
		_solid.box(base, Vector3(bc, 0, d_front - 0.22), Vector3(bl, 0.9, 0.2), Color(0.34, 0.35, 0.4))
		_solid.box(base, Vector3(bc, 0.9, d_front - 0.22), Vector3(bl, 0.06, 0.26), Color(0.85, 0.86, 0.9))
		_solid.box(base, Vector3(bc, 0, d_front - 0.22), Vector3(bl + 0.04, 0.16, 0.24), Color(0.12, 0.12, 0.14))
	_tunnel(base, d_front, is_end, end_team)
	# Back wall, lit trim, banners and flags.
	var d_back := d_front + TIERS * TIER_D + 0.3
	var wall_h := top + (5.6 if is_end else 5.0)
	_solid.box(base, Vector3(0, 0, d_back), Vector3(len, wall_h, 0.6), Color(0.24, 0.25, 0.3))
	_solid.box(base, Vector3(0, wall_h, d_back), Vector3(len + 0.2, 0.25, 0.8), Color(0.82, 0.83, 0.86))
	_solid.box(base, Vector3(0, top + 0.5, d_back - 0.31), Vector3(len, 0.35, 0.04), Color(0.1, 0.1, 0.12))   # AO strip where seats meet the wall
	_lamps.box(base, Vector3(0, top + 0.12, d_back - 0.32), Vector3(len, 0.1, 0.05), Color(1.0, 0.92, 0.75))
	if is_end:
		_end_wall(base, d_back, len, top, end_team)
	else:
		_roof(base, d_front, d_back, len, half_len, top, sw, secs)
	var flag_cols := [_tc[0], _tc[1], Color(0.96, 0.62, 0.1)]
	var nf := int(len / 9.0)
	for f in nf:
		var fx := -half_len + (f + 0.5) * len / nf
		var fc: Color = flag_cols[(f + seed_i) % 3]
		_solid.cyl(base, Vector3(fx, wall_h, d_back), 0.06, 5.5, Color(0.8, 0.8, 0.84))
		_solid.box(base, Vector3(fx + 0.95, wall_h + 3.9, d_back), Vector3(1.9, 1.15, 0.05), fc)
		_solid.box(base, Vector3(fx + 0.95, wall_h + 4.35, d_back + 0.01), Vector3(1.9, 0.22, 0.05), fc.lightened(0.35))


## `x0..x1` split around the tunnel (x = 0) when `cut`.
func _segments(x0: float, x1: float, cut: bool) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if not cut or x1 < -TUNNEL_HALF or x0 > TUNNEL_HALF:
		out.append(Vector2(x0, x1))
		return out
	if x0 < -TUNNEL_HALF:
		out.append(Vector2(x0, -TUNNEL_HALF))
	if x1 > TUNNEL_HALF:
		out.append(Vector2(TUNNEL_HALF, x1))
	return out


## Crowd for one seat run: full instances for HIGH, plus a cheap band for LOW.
func _crowd_row(base: Transform3D, xa: float, xb: float, tier: int, h: float, d: float, sec: int, seed_i: int, team_c: Color, is_end: bool, end_team := -1) -> void:
	var rw := xb - xa
	var seats := int(rw / SEAT_SPACING)
	if seats <= 0:
		return
	var occ := minf(0.97, _occ * (1.18 if is_end else 1.0)) * (1.0 - tier * 0.035)
	var dom := SHIRT_COLS[absi((sec * 31 + (tier / 2) * 17 + seed_i * 7) % SHIRT_COLS.size())]
	var dom2 := SHIRT_COLS[absi((sec * 13 + (tier / 2) * 5 + seed_i * 3 + 3) % SHIRT_COLS.size())]
	var team_share := 0.78 if is_end else 0.3
	var shown := 0
	for s in seats:
		var hsh := absi((s * 73856093) ^ (tier * 19349663) ^ (seed_i * 83492791) ^ (sec * 2654435))
		if float(hsh % 1000) / 1000.0 >= occ:
			continue
		var x := xa + (s + 0.5) * rw / seats
		var sc := 0.9 + 0.2 * float(hsh % 7) / 7.0
		var p := Vector3(x, h + 0.1, d - 0.1)
		_crowd["xf"].append(base * Transform3D(Basis.from_scale(Vector3(1, sc, 1)), p))
		var roll := float((hsh / 1000) % 100) / 100.0
		var col: Color
		if roll < team_share:
			col = team_c.lightened(0.18 * float((hsh / 7) % 3) / 2.0) if (hsh / 5) % 3 != 0 else team_c.darkened(0.15)
		elif roll < team_share + 0.35:
			col = dom if (hsh / 11) % 3 != 0 else dom2
		elif roll < team_share + 0.45:
			col = Color(0.92, 0.92, 0.92)
		else:
			col = SHIRT_COLS[(hsh / 100) % SHIRT_COLS.size()]
		_crowd["shirt"].append(col)
		_crowd["skin"].append(SKIN_COLS[(hsh / 700) % SKIN_COLS.size()])
		shown += 1
		_maybe_sign(base, p, hsh, is_end, end_team)
	# LOW band: a few boxes along the row coloured by what the row mostly wears.
	if shown > 0:
		var chunk := 3.2
		var n := maxi(1, int(rw / chunk))
		for c in n:
			var xx := xa + (c + 0.5) * rw / n
			var lc := team_c if (c + tier + sec) % 3 != 0 and is_end else (dom if (c + tier) % 2 == 0 else dom2)
			if not is_end and (c * 5 + tier * 3 + sec) % 7 < 2:
				lc = team_c
			_low.box(base, Vector3(xx, h + 0.1, d - 0.1), Vector3(rw / n - 0.2, 0.9, 0.34), lc.darkened(0.08) if shown > seats / 2 else lc.darkened(0.35))


## Held signs and flags: mostly home-team in the home end, a lighter sprinkling of away-team signs in the away end.
func _maybe_sign(base: Transform3D, p: Vector3, hsh: int, is_end: bool, end_team: int) -> void:
	var rs := float((hsh / 3000) % 1000) / 1000.0
	var wxm := (base * p).x
	var team_idx := end_team if is_end else (0 if wxm < 0.0 else 1)
	var chance := ((0.15 if team_idx == 0 else 0.06) if is_end else 0.035)
	var pick := (hsh / 17) % 100
	var cell := -1
	var xf := Transform3D(Basis.from_scale(Vector3.ONE), Vector3(p.x, p.y + 0.55, p.z - 0.25))
	var tint := Color.WHITE
	if rs < chance:
		var home_pool := [0, 1, 2, 3, 9, 12, 0, 2, 8, 11]
		var away_pool := [4, 5, 6, 7, 10, 13, 4, 6]
		var own := home_pool if team_idx == 0 else away_pool
		var other := away_pool if team_idx == 0 else home_pool
		cell = own[pick % own.size()]
		if pick < (6 if team_idx == 0 else 10):
			cell = other[pick % other.size()]
	elif is_end and rs < chance + 0.03:
		cell = 15      # a flag in the team colour
		tint = _tc[team_idx].lightened(0.1) if pick % 2 == 0 else _ta[team_idx]
		xf = Transform3D(Basis.from_scale(Vector3(1.7, 1.3, 1.0)), Vector3(p.x, p.y + 0.55, p.z - 0.25))
	if cell < 0:
		return
	_sign_inst["xf"].append(base * xf)
	_sign_inst["cell"].append(cell)
	_sign_inst["tint"].append(tint)


func _tunnel(base: Transform3D, d_front: float, is_end: bool, end_team: int) -> void:
	var dark := Color(0.05, 0.05, 0.07)
	var frame := Color(0.3, 0.31, 0.36)
	var w := TUNNEL_HALF * 2.0
	_solid.box(base, Vector3(0, 0, d_front - 0.07), Vector3(w, 3.1, 0.12), dark)
	for s in [-1.0, 1.0]:
		_solid.box(base, Vector3(s * (TUNNEL_HALF + 0.3), 0, d_front - 0.2), Vector3(0.6, 3.6, 0.6), frame)
	_solid.box(base, Vector3(0, 3.1, d_front - 0.2), Vector3(w + 1.2, 0.55, 0.6), frame)
	var bar := Color(0.96, 0.62, 0.1) if not is_end else _tc[end_team].lightened(0.15)
	_lamps.box(base, Vector3(0, 3.2, d_front - 0.52), Vector3(w + 0.6, 0.18, 0.04), bar)
	# Name plate over the tunnel: the venue at the home end, the away team at the away end, the home team on the long sides.
	var plate := 0 if end_team == 0 else (2 if end_team == 1 else 1)
	for px in [-3.3, 3.3]:
		_solid.box(base, Vector3(px, 3.6, d_front - 0.5), Vector3(0.14, 1.1, 0.14), frame)
	_solid.box(base, Vector3(0, 3.95, d_front - 0.47), Vector3(7.7, 1.05, 0.12), Color(0.06, 0.06, 0.08))
	_sign(base, Vector3(0, 4.47, d_front - 0.55), Vector3(-1, 0, 0), 7.3, 0.92, VenueSigns.plate_uv(plate))
	# Chevron floor ramp into the tunnel mouth.
	_solid.box(base, Vector3(0, 0, d_front - 0.9), Vector3(w + 0.4, 0.05, 1.2), Color(0.2, 0.2, 0.24))


func _end_wall(base: Transform3D, d_back: float, len: float, top: float, team: int) -> void:
	var tcol := _tc[team]
	var face := d_back - 0.32
	# Scoreboard: league board centre, matchup boards either side.
	var by := top + 0.55
	_solid.box(base, Vector3(0, by - 0.25, d_back - 0.2), Vector3(13.0, 4.9, 0.3), Color(0.08, 0.08, 0.1))
	_sign(base, Vector3(0, by + 2.0, face), Vector3(-1, 0, 0), 12.0, 4.5, VenueSigns.board_uv(1))
	# The end's own team mural either side of the scoreboard, and hanging banners.
	for sg in [-1.0, 1.0]:
		var bx: float = sg * 21.0
		_solid.box(base, Vector3(bx, by - 0.2, d_back - 0.2), Vector3(11.0, 4.25, 0.3), Color(0.08, 0.08, 0.1))
		_sign(base, Vector3(bx, by + 1.92, face), Vector3(-1, 0, 0), 10.2, 3.83, VenueSigns.mural_uv(team))
	var jn := 0
	for sg in [-1.0, 1.0]:
		for bxa in [13.5, 30.0]:
			var bx: float = sg * bxa
			var bi := (0 if jn % 2 == 0 else 1) if team == 0 else (2 if jn % 2 == 0 else 3)
			jn += 1
			_solid.box(base, Vector3(bx, top + 4.7, face + 0.03), Vector3(1.7, 0.12, 0.12), Color(0.8, 0.8, 0.84))
			_sign(base, Vector3(bx, top + 4.7 - 1.78, face + 0.0), Vector3(-1, 0, 0), 1.4, 3.5, VenueSigns.banner_uv(bi))


func _roof(base: Transform3D, d_front: float, d_back: float, len: float, half_len: float, top: float, sw: float, secs: int) -> void:
	var df := d_front + ROOF_FROM * TIER_D - 0.2
	var db := d_back + 0.2
	var yf := 0.9 + ROOF_FROM * TIER_H + 2.7
	var yb := top + 4.4
	var p0 := Vector3(0, yf, df)
	var p1 := Vector3(0, yb, db)
	var dirv := (p1 - p0)
	var rl := dirv.length()
	var mid := (p0 + p1) * 0.5
	var rb := Basis.looking_at(dirv.normalized(), Vector3.UP)
	# Slab (light), a dark underside slab for baked AO, and a fascia band.
	_solid.add("box", base * Transform3D(rb * Basis.from_scale(Vector3(len, 0.34, rl)), mid), Color(0.6, 0.62, 0.67))
	_solid.add("box", base * Transform3D(rb * Basis.from_scale(Vector3(len - 0.1, 0.12, rl - 0.1)), mid - Vector3(0, 0.2, 0)), Color(0.14, 0.15, 0.18))
	_solid.box(base, Vector3(0, yf - 0.55, df), Vector3(len, 1.0, 0.18), Color(0.12, 0.13, 0.17))
	_lamps.box(base, Vector3(0, yf - 0.62, df - 0.1), Vector3(len, 0.06, 0.05), Color(1.0, 0.92, 0.75))
	# Ribbon board panels on the fascia.
	var n := int(len / 4.0)
	for k in n:
		var x := -half_len + (k + 0.5) * 4.0
		var cell := VenueSigns.sponsor_cell(k * 7 + 9)
		if k % 9 == 4:
			cell = 0
		_sign(base, Vector3(x, yf - 0.55, df - 0.1), Vector3(-1, 0, 0), 3.9, 0.92, VenueSigns.cell_uv(cell))
	# Banners hanging from the fascia at each section: home colours on the home half, away on the away half.
	for k in secs:
		var bx := -half_len + (k + 0.5) * sw
		var wxb := (base * Vector3(bx, 0, 0)).x
		var bi := 4
		if absf(wxb) >= 8.0:
			bi = (0 if k % 2 == 0 else 1) if wxb < 0.0 else (2 if k % 2 == 0 else 3)
		_solid.box(base, Vector3(bx, yf - 1.0, df - 0.2), Vector3(1.6, 0.12, 0.12), Color(0.8, 0.8, 0.84))
		_sign(base, Vector3(bx, yf - 1.0 - 1.78, df - 0.16), Vector3(-1, 0, 0), 1.4, 3.5, VenueSigns.banner_uv(bi))
	# Columns at the aisles and two rooftop screens.
	for k in secs + 1:
		var ax := -half_len + k * sw
		if k == 0 or k == secs:
			continue
		_solid.box(base, Vector3(ax, 0.9 + ROOF_FROM * TIER_H, df + 0.15), Vector3(0.4, yf - 0.9 - ROOF_FROM * TIER_H, 0.4), Color(0.4, 0.41, 0.46))
	for sgn in [-1.0, 1.0]:
		var bx: float = sgn * 24.0
		var sy := yf + 1.2
		var sd := df + 0.8
		for px in [-4.2, 4.2]:
			_solid.box(base, Vector3(bx + px, yf + 0.2, sd), Vector3(0.35, 1.2, 0.35), Color(0.3, 0.31, 0.35))
		_solid.box(base, Vector3(bx, sy - 0.2, sd + 0.15), Vector3(11.0, 4.5, 0.3), Color(0.08, 0.08, 0.1))
		_sign(base, Vector3(bx, sy + 1.95, sd - 0.01), Vector3(-1, 0, 0), 10.4, 3.9, VenueSigns.board_uv(0 if sgn < 0.0 else 1))


# --- towers ----------------------------------------------------------------------------------------

## A thin beam from p0 to p1 (in `base`), square section `t`.
func _beam(base: Transform3D, p0: Vector3, p1: Vector3, t: float, color: Color, batch: Arena3DBatch = null) -> void:
	var v := p1 - p0
	var l := v.length()
	if l < 0.001:
		return
	var b := batch if batch != null else _solid
	b.add("box", base * Transform3D(Basis.looking_at(v / l, Vector3.UP if absf(v.normalized().y) < 0.99 else Vector3.RIGHT) * Basis.from_scale(Vector3(t, t, l)), (p0 + p1) * 0.5), color)


func _towers() -> void:
	var ext := outer_half()
	var steel := Color(0.52, 0.54, 0.58)
	var h := 25.0
	var segs := 5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var pos := Vector3(sx * (ext.x + 4.0), 0, sz * (ext.y + 4.0))
			var yaw := atan2(pos.x, pos.z)   # local +z points away from the field, lamps on -z face it
			var base := Transform3D(Basis(Vector3.UP, yaw), pos)
			var r0 := 2.0
			var r1 := 1.0
			var corners := [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
			for c: Vector2 in corners:
				_beam(base, Vector3(c.x * r0, 0, c.y * r0), Vector3(c.x * r1, h, c.y * r1), 0.26, steel)
			for s in segs + 1:
				var f := float(s) / segs
				var r := lerpf(r0, r1, f)
				var y := f * h
				if s > 0:
					for ci in 4:
						var a: Vector2 = corners[ci]
						var b: Vector2 = corners[(ci + 1) % 4]
						_beam(base, Vector3(a.x * r, y, a.y * r), Vector3(b.x * r, y, b.y * r), 0.16, steel.darkened(0.1))
			for s in segs:
				var fa := float(s) / segs
				var fb := float(s + 1) / segs
				var ra := lerpf(r0, r1, fa)
				var rb2 := lerpf(r0, r1, fb)
				for ci in 4:
					var a: Vector2 = corners[ci]
					var b: Vector2 = corners[(ci + 1) % 4]
					var flip := (s + ci) % 2 == 0
					var pa := Vector3(a.x * ra, fa * h, a.y * ra)
					var pb := Vector3(b.x * rb2, fb * h, b.y * rb2)
					if flip:
						pa = Vector3(b.x * ra, fa * h, b.y * ra)
						pb = Vector3(a.x * rb2, fb * h, a.y * rb2)
					_beam(base, pa, pb, 0.1, steel.darkened(0.2))
			_solid.box(base, Vector3(0, 0, 0), Vector3(5.2, 0.5, 5.2), Color(0.3, 0.3, 0.33))
			# Catwalk and lamp bank: dark frame, 3 rows of 6 lit lamps in their own visors.
			_solid.box(base, Vector3(0, h - 0.2, -0.2), Vector3(7.6, 0.3, 2.4), Color(0.25, 0.26, 0.3))
			_solid.box(base, Vector3(0, h, 0.1), Vector3(7.4, 4.6, 0.5), Color(0.14, 0.14, 0.17))
			_solid.box(base, Vector3(0, h + 4.6, 0.1), Vector3(7.6, 0.2, 0.7), Color(0.4, 0.4, 0.44))
			for r in 3:
				for c in 6:
					var lx := -3.0 + c * 1.2
					var ly := h + 0.35 + r * 1.4
					_solid.box(base, Vector3(lx, ly - 0.08, -0.22), Vector3(1.08, 1.2, 0.12), Color(0.09, 0.09, 0.11))
					_lamps.box(base, Vector3(lx, ly, -0.3), Vector3(0.9, 1.0, 0.08), Color(1.0, 0.97, 0.86))
			# Ladder cage.
			_solid.box(base, Vector3(0, 0, 1.3), Vector3(0.1, h - 1.0, 0.1), Color(0.6, 0.6, 0.64))


## Roof-level details at the four corners (where the long and end walls meet).
func _corner_details() -> void:
	var ext := outer_half()
	var top := top_row_height()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := Vector3(sx * (ext.x + 0.3), 0, sz * (ext.y + 0.3))
			_solid.box(Transform3D(), p + Vector3(0, 0, 0), Vector3(1.4, top + 6.4, 1.4), Color(0.3, 0.31, 0.36))
			_lamps.box(Transform3D(), p + Vector3(0, top + 6.4, 0), Vector3(1.0, 0.2, 1.0), Color(1.0, 0.92, 0.75))


# --- committing crowd and cones ------------------------------------------------------------------

func _commit_crowd() -> void:
	var xfs: Array = _crowd["xf"]
	if not xfs.is_empty():
		var torso := Arena3DBatch.new()
		torso.box(Transform3D(), Vector3(0, 0.0, 0), Vector3(0.58, 0.78, 0.38), Color.WHITE)
		var head := Arena3DBatch.new()
		head.box(Transform3D(), Vector3(0, 0.78, 0), Vector3(0.3, 0.3, 0.3), Color.WHITE)
		for part in [[torso, "shirt", "CrowdShirts"], [head, "skin", "CrowdHeads"]]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			var holder: MeshInstance3D = (part[0] as Arena3DBatch).commit(_crowd_mat)   # only its mesh is wanted
			mm.mesh = holder.mesh
			holder.free()   # the temporary node was never in the tree: it leaked, two nodes per arena, every match
			mm.instance_count = xfs.size()
			var cols: Array = _crowd[part[1]]
			for i in xfs.size():
				mm.set_instance_transform(i, xfs[i])
				mm.set_instance_color(i, (cols[i] as Color).srgb_to_linear())
			var mmi := MultiMeshInstance3D.new()
			mmi.name = part[2]
			mmi.multimesh = mm
			mmi.material_override = _crowd_mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)
			crowd_high.append(mmi)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	var low := _commit(_low, m, "CrowdBand", false)
	root.add_child(low)
	crowd_low.append(low)


## Faint additive shafts from each lamp bank toward the field; stronger in rain and snow where the air is hazy.
func _commit_cones() -> void:
	var ext := outer_half()
	var v := PackedVector3Array()
	var cl := PackedColorArray()
	var idx := PackedInt32Array()
	var a0 := 0.03 if _kind == "" else (0.05 if _level <= 1 else 0.06)
	var segs := 10
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var from := Vector3(sx * (ext.x + 4.0) - sx * 0.8, 27.0, sz * (ext.y + 4.0) - sz * 0.8)
			var to := Vector3(-sx * 8.0, 9.0, -sz * 5.0)   # ends above head height: shafts, not a wash over the field
			var ax := (to - from).normalized()
			var u := ax.cross(Vector3.UP).normalized()
			var w := ax.cross(u).normalized()
			var k0 := v.size()
			for ring in 2:
				for s in segs:
					var ang := TAU * s / segs
					var off := (u * cos(ang) + w * sin(ang))
					v.append(from + off * 2.6 if ring == 0 else to + off * 7.0)
					cl.append(Color(1.0, 0.95, 0.8, a0) if ring == 0 else Color(1.0, 0.95, 0.8, 0.0))
			for s in segs:
				var s2 := (s + 1) % segs
				idx.append_array([k0 + s, k0 + s2, k0 + segs + s, k0 + s2, k0 + segs + s2, k0 + segs + s])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = cl
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _cone_mat)
	cones = MeshInstance3D.new()
	cones.name = "LightCones"
	cones.mesh = mesh
	cones.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cones)


## The crowd signs: one MultiMesh of a stick plus a sign quad; per-instance atlas cell and tint, swaying in the shader.
func _commit_crowd_signs() -> void:
	var xfs: Array = _sign_inst["xf"]
	if xfs.is_empty():
		return
	var v := PackedVector3Array([
		Vector3(-0.015, 0.0, 0.0), Vector3(0.015, 0.0, 0.0), Vector3(0.015, 0.75, 0.0), Vector3(-0.015, 0.75, 0.0),
		Vector3(-0.31, 0.72, 0.0), Vector3(0.31, 0.72, 0.0), Vector3(0.31, 1.18, 0.0), Vector3(-0.31, 1.18, 0.0)])
	var uv := PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0)])
	var cl := PackedColorArray()
	for i in 8:
		cl.append(Color(1, 1, 1, 0.0 if i < 4 else 1.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = cl
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1),
		Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2, 4, 6, 5, 4, 7, 6])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, (_sign_inst["tint"][i] as Color).srgb_to_linear())
		var uvr := VenueSigns.sign_uv(_sign_inst["cell"][i])
		mm.set_instance_custom_data(i, Color(uvr.position.x, uvr.position.y, 0, 0))
	crowd_signs = MultiMeshInstance3D.new()
	crowd_signs.name = "CrowdSigns"
	crowd_signs.multimesh = mm
	crowd_signs.material_override = _signs_mat
	crowd_signs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(crowd_signs)


## Floodlight pools on the floor under each tower (always on, soft falloff) and a haze around each lamp bank (HIGH).
func _commit_glows() -> void:
	_commit_crowd_signs()
	var ext := outer_half()
	var pv := PackedVector3Array()
	var puv := PackedVector2Array()
	var pc := PackedColorArray()
	var pi := PackedInt32Array()
	var hv := PackedVector3Array()
	var huv := PackedVector2Array()
	var hc := PackedColorArray()
	var hi := PackedInt32Array()
	var warm := Color(1.0, 0.93, 0.74, 1.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var tower := Vector3(sx * (ext.x + 4.0), 0, sz * (ext.y + 4.0))
			var c := Vector3(sx * 32.0, 0.06, sz * 16.0)
			var u := Vector3(tower.x - c.x, 0, tower.z - c.z).normalized() * 16.0
			var w := Vector3(-u.z, 0, u.x).normalized() * 12.0
			_quad4(pv, puv, pc, pi, c - u - w, c + u - w, c + u + w, c - u + w, warm)
			# a tighter, brighter core: the hot spot under the lamp bank's aim
			var cu := u * 0.5
			var cw := w * 0.5
			var cc := c + Vector3(0, 0.01, 0)
			_quad4(pv, puv, pc, pi, cc - cu - cw, cc + cu - cw, cc + cu + cw, cc - cu + cw, Color(1.0, 0.95, 0.8, 0.45))
			var top := tower + Vector3(0, 27.2, 0) - Vector3(sx * 0.9, 0, sz * 0.9)
			var toward := Vector3(-sx, 0, -sz).normalized()
			var right := Vector3(-toward.z, 0, toward.x) * 8.0
			var up := Vector3(0, 6.0, 0)
			_quad4(hv, huv, hc, hi, top - right - up, top + right - up, top + right + up, top - right + up, warm)
	pools = _glow_mesh(pv, puv, pc, pi, _pool_mat, "FloodlightPools")
	halos = _glow_mesh(hv, huv, hc, hi, _halo_mat, "FloodlightHalos")
	root.add_child(pools)
	root.add_child(halos)


func _quad4(v: PackedVector3Array, uv: PackedVector2Array, cl: PackedColorArray, idx: PackedInt32Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var k := v.size()
	v.append_array([a, b, c, d])
	uv.append_array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	for i in 4:
		cl.append(col)
	idx.append_array([k, k + 1, k + 2, k, k + 2, k + 3])


func _glow_mesh(v: PackedVector3Array, uv: PackedVector2Array, cl: PackedColorArray, idx: PackedInt32Array, mat: Material, node_name: String) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = cl
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
