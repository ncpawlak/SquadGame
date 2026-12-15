class_name CombineGauntletProps
extends RefCounted
## Props for station 3 Gauntlet: tippable training cones, a steel push sled and the worn dirt path of the route.
## Pure geometry (no colliders on cones, so a clipped cone tips instead of blocking the runner).

const CONE_H := 0.46
const CONE_R := 0.17
const C_CONE := Color(0.98, 0.45, 0.08)
const C_BASE := Color(0.15, 0.15, 0.15)
const C_FRAME := Color(0.13, 0.13, 0.14)
const C_CHROME := Color(0.78, 0.79, 0.81)
const C_DECK := Color(0.5, 0.52, 0.55)
const C_PAD := Color(0.07, 0.07, 0.07)
const C_PLATE_RED := Color(0.72, 0.12, 0.1)
const C_PLATE_BLUE := Color(0.12, 0.28, 0.68)
const C_DIRT_DARK := Color(0.36, 0.27, 0.18)
const C_DIRT_LIGHT := Color(0.6, 0.48, 0.33)
## Dirt sits just over the station floor (top 0.02) and under the painted marks' tops (0.035).
const PATH_LIFT := 0.028
const TIP_SECS := 0.35

static var _dirt: StandardMaterial3D


## A training cone at ground point `pos` (y ignored).
static func build_cone(parent: Node3D, pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Cone"
	parent.add_child(root)
	root.position = Vector3(pos.x, 0.0, pos.z)
	_part(root, Vector3(0, 0.015, 0), Vector3(0.38, 0.03, 0.38), _mat(C_BASE))
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = CONE_R
	cm.height = CONE_H
	body.mesh = cm
	body.position.y = 0.03 + CONE_H * 0.5
	body.material_override = _mat(C_CONE)
	root.add_child(body)
	root.set_meta(&"tipped", false)
	return root


## Knock a cone over, falling away from `from` (the runner's position). Returns false if it was already down.
static func tip_cone(cone: Node3D, from: Vector3) -> bool:
	if cone.get_meta(&"tipped", false):
		return false
	cone.set_meta(&"tipped", true)
	var away := Vector2(cone.global_position.x - from.x, cone.global_position.z - from.z)
	if away.length() < 0.01:
		away = Vector2(1, 0)
	away = away.normalized()
	# Lay the cone along `away`: rotate about the horizontal axis perpendicular to it.
	var axis := Vector3(away.y, 0, -away.x).normalized()
	var target := Basis(axis, -PI * 0.5)
	if cone.is_inside_tree():
		var tw := cone.create_tween()
		tw.tween_method(func(t: float) -> void: cone.basis = Basis().slerp(target, t), 0.0, 1.0, TIP_SECS)
		cone.set_meta(&"tip_tween", tw)
	else:
		cone.basis = target
	return true


static func reset_cone(cone: Node3D) -> void:
	var tw: Tween = cone.get_meta(&"tip_tween") if cone.has_meta(&"tip_tween") else null
	if tw != null and tw.is_valid():
		tw.kill()
	cone.set_meta(&"tipped", false)
	cone.basis = Basis()


## A steel push sled at ground point `pos`: skid runners with upturned noses, a deck, a weight horn stacked with
## bumper plates and two vertical push poles with foam grips at the back. The poles are on the +x side (the pusher
## stands east and drives west); yaw rotates the whole sled.
static func build_sled(parent: Node3D, pos: Vector3, yaw := 0.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Sled"
	parent.add_child(root)
	root.position = Vector3(pos.x, CombineStations.ground_height(pos.x, pos.z), pos.z)
	root.rotation.y = yaw
	var frame := _mat(C_FRAME, 0.5, 0.45)
	var chrome := _mat(C_CHROME, 0.9, 0.22)
	var deck := _mat(C_DECK, 0.7, 0.4)
	var rubber := _mat(C_PAD, 0.0, 0.9)
	for z in [-0.36, 0.36]:
		_part(root, Vector3(0.06, 0.025, z), Vector3(1.26, 0.05, 0.09), chrome)       # skid runner
		var nose := _part(root, Vector3(-0.66, 0.085, z), Vector3(0.3, 0.05, 0.09), chrome)
		nose.rotation.z = deg_to_rad(-32.0)                                            # upturned nose
		for x in [-0.4, 0.4]:
			_part(root, Vector3(x, 0.07, z), Vector3(0.07, 0.05, 0.07), frame)        # runner standoffs
	_part(root, Vector3(0.0, 0.11, 0.0), Vector3(0.96, 0.05, 0.8), frame)             # deck frame
	_part(root, Vector3(-0.02, 0.14, 0.0), Vector3(0.84, 0.012, 0.68), deck)          # tread plate
	_cyl(root, Vector3(-0.5, 0.13, 0.0), 0.03, 0.84, frame, Vector3(PI * 0.5, 0, 0))  # front bumper bar
	# Weight horn with stacked bumper plates.
	_cyl(root, Vector3(-0.08, 0.16, 0.0), 0.075, 0.04, chrome)
	_cyl(root, Vector3(-0.08, 0.42, 0.0), 0.03, 0.52, chrome)
	var y := 0.18
	for pl in [[0.225, 0.065, C_PLATE_RED], [0.225, 0.065, C_PAD], [0.2, 0.05, C_PAD], [0.16, 0.045, C_PLATE_BLUE]]:
		var h: float = pl[1]
		_cyl(root, Vector3(-0.08, y + h * 0.5, 0.0), pl[0], h, _mat(pl[2], 0.0, 0.85))
		_cyl(root, Vector3(-0.08, y + h * 0.5, 0.0), 0.055, h + 0.006, chrome)       # hub insert
		y += h + 0.004
	# Push poles: vertical, chrome, foam grips up top, braced to the deck and across low down.
	for z in [-0.3, 0.3]:
		_part(root, Vector3(0.42, 0.17, z), Vector3(0.12, 0.06, 0.12), frame)         # pole base plate
		_cyl(root, Vector3(0.42, 0.73, z), 0.028, 1.18, chrome)
		_cyl(root, Vector3(0.42, 1.12, z), 0.042, 0.36, rubber)                      # foam grip
		_cyl(root, Vector3(0.42, 1.33, z), 0.034, 0.025, frame)                      # end cap
		var brace := _cyl(root, Vector3(0.26, 0.34, z), 0.02, 0.46, frame)           # diagonal brace to the deck
		brace.rotation.z = deg_to_rad(-42.0)
	_cyl(root, Vector3(0.42, 0.48, 0.0), 0.022, 0.6, chrome, Vector3(PI * 0.5, 0, 0))  # low cross bar
	root.set_meta(&"grip", Vector3(1.15, 0, 0))   # where the pusher's feet go, in sled space
	return root


## World-space spot the pusher stands to grab the sled.
static func grip_point(sled: Node3D) -> Vector3:
	return sled.global_transform * Vector3(sled.get_meta(&"grip", Vector3(1.15, 0, 0)))


## A worn dirt path on the ground along `points` (Vector2 x/z), `width` metres across with soft edges. `smooth`
## runs a Catmull-Rom curve through the points (for the cone weave); otherwise corners are mitred.
static func build_path(parent: Node3D, points: Array, width: float, smooth := false, alpha := 1.0) -> MeshInstance3D:
	var pts: Array = catmull_rom(points, 8) if smooth else points.duplicate()
	var cols := [-1.0, -0.6, 0.6, 1.0]
	var alphas := [0.0, alpha, alpha, 0.0]
	var n := pts.size()
	var rows: Array = []
	for i in n:
		var p: Vector2 = pts[i]
		var a: Vector2 = pts[maxi(i - 1, 0)]
		var b: Vector2 = pts[mini(i + 1, n - 1)]
		var t := (b - a).normalized()
		var nrm := Vector2(-t.y, t.x)
		var seg: Vector2 = ((b - p) if i == 0 else (p - a)).normalized()
		var miter := 1.0 / maxf(0.5, nrm.dot(Vector2(-seg.y, seg.x)))
		var row: Array = []
		for k in cols.size():
			var q: Vector2 = p + nrm * cols[k] * width * 0.5 * miter
			row.append(Vector3(q.x, CombineStations.ground_height(q.x, q.y) + PATH_LIFT, q.y))
		rows.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n - 1:
		for k in cols.size() - 1:
			for v in [[i, k], [i + 1, k], [i + 1, k + 1], [i, k], [i + 1, k + 1], [i, k + 1]]:
				var w: Vector3 = rows[v[0]][v[1]]
				st.set_color(Color(1, 1, 1, alphas[v[1]]))
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(w.x, w.z) * 0.35)
				st.add_vertex(w)
	var mi := MeshInstance3D.new()
	mi.name = "DirtPath"
	mi.mesh = st.commit()
	mi.material_override = _dirt_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Uniform Catmull-Rom through `points` (Vector2), `steps` samples per span, ending on the last point.
static func catmull_rom(points: Array, steps: int) -> Array:
	var n := points.size()
	if n < 3:
		return points.duplicate()
	var out: Array = []
	for i in n - 1:
		var p0: Vector2 = points[maxi(i - 1, 0)]
		var p1: Vector2 = points[i]
		var p2: Vector2 = points[i + 1]
		var p3: Vector2 = points[mini(i + 2, n - 1)]
		for s in steps:
			var u := float(s) / steps
			out.append(0.5 * ((2.0 * p1) + (p2 - p0) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u * u
				+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * u * u * u))
	out.append(points[n - 1])
	return out


static func _dirt_mat() -> StandardMaterial3D:
	if _dirt != null:
		return _dirt
	var noise := FastNoiseLite.new()
	noise.frequency = 0.09
	noise.fractal_octaves = 4
	var g := Gradient.new()
	g.set_color(0, C_DIRT_DARK)
	g.set_color(1, C_DIRT_LIGHT)
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = g
	_dirt = StandardMaterial3D.new()
	_dirt.albedo_texture = tex
	_dirt.vertex_color_use_as_albedo = true
	_dirt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dirt.roughness = 1.0
	_dirt.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _dirt


static func _part(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, pos: Vector3, r: float, h: float, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 24
	cm.rings = 1
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _mat(c: Color, metallic := 0.0, roughness := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = roughness
	return m
