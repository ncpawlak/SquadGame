class_name PlaceholderProps
extends RefCounted
## Generated stand-ins for six hero kinds (container, car, crate, barrels, wall, tree): chamfered edges, ribs,
## wheels, faceted foliage, with a cheaper LOW mesh for each. They exist to exercise the framework end to end
## (fit, tint, weather, instancing, tiers, fallback) before any third-party pack is chosen; a real pack replaces
## them by registering its own PropModel for the same kind. Everything else keeps its procedural prop.
##   Arena3D.prop_library = PlaceholderProps.library()

const PAINT := Color(0.92, 0.92, 0.92)   ## tint-masked parts start near white and take the field / palette colour
const DARK := Color(0.12, 0.12, 0.13)
const STEEL := Color(0.45, 0.47, 0.5)
const WOOD := Color(0.6, 0.45, 0.25)
const GLASS := Color(0.1, 0.14, 0.2)


static func library() -> PropLibrary:
	var lib := PropLibrary.new()
	for v in 2:
		lib.register(_model(&"container", "ph_container_%d" % v, func(d: bool): return _container(v, d), {"tint": true}))
		lib.register(_model(&"car", "ph_car_%d" % v, func(d: bool): return _car(v, d), {"tint": true}))
		lib.register(_model(&"barrels", "ph_barrels_%d" % v, func(d: bool): return _barrels(v, d), {}))
		lib.register(_model(&"tree", "ph_tree_%d" % v, func(d: bool): return _tree(v, d), {
			"accept": func(_r: Rect2, surface: String): return surface != "sand"}))  # palms stay procedural
		lib.register(_model(&"wall", "ph_wall_%d" % v, func(d: bool): return _wall(v, d), {
			"accept": func(r: Rect2, _s: String): return minf(r.size.x, r.size.y) <= 2.0}))  # buildings stay procedural
	lib.register(_model(&"crate", "ph_crate", func(d: bool): return _crate(d), {}))
	return lib


static func _model(kind: StringName, id: String, build: Callable, opts: Dictionary) -> PropModel:
	opts["mesh_low"] = build.call(false)
	var m := PropModel.from_mesh(kind, id, build.call(true), opts)
	return m


static func _container(v: int, detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var L := 6.1
	var W := 2.5
	k.bevel_box(Vector3(0, 0.12, 0), Vector3(L, 2.36, W - 0.06), 0.05, PAINT, 1.0)
	k.bevel_box(Vector3(0, 0, 0), Vector3(L, 0.14, W), 0.03, DARK)
	k.bevel_box(Vector3(0, 2.46, 0), Vector3(L, 0.12, W), 0.03, PAINT * 0.8, 1.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for y in [0.0, 2.4]:
				k.bevel_box(Vector3(sx * (L * 0.5 - 0.1), y, sz * (W * 0.5 - 0.1)), Vector3(0.2, 0.2, 0.2), 0.03, DARK)
	if detail:
		var step := 0.42 if v == 0 else 0.6
		var n := int((L - 0.6) / step)
		for sz in [-1.0, 1.0]:
			for i in n:
				k.bevel_box(Vector3(-L * 0.5 + 0.45 + i * step, 0.2, sz * (W * 0.5 - 0.03)), Vector3(step * 0.45, 2.15, 0.08), 0.02, PAINT * 0.78, 1.0)
		for sx in [-1.0, 1.0]:
			for dz in [-0.5, 0.5]:
				k.bevel_box(Vector3(sx * (L * 0.5 - 0.02), 0.2, dz), Vector3(0.07, 2.15, 0.07), 0.02, STEEL)
			k.bevel_box(Vector3(sx * (L * 0.5 - 0.02), 1.05, 0), Vector3(0.09, 0.08, 1.1), 0.02, STEEL)
	return k.build()


static func _car(v: int, detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var L := 4.6
	var W := 1.9
	k.bevel_box(Vector3(0, 0.26, 0), Vector3(L, 0.58, W), 0.12, PAINT, 1.0)
	var cab_x := -0.25 if v == 0 else -0.55
	var cab_len := 2.3 if v == 0 else 3.0
	k.frustum(Vector3(cab_x, 0.8, 0), Vector2(cab_len, W * 0.9), Vector2(cab_len * 0.68, W * 0.78), 0.5, 0.0, GLASS)
	k.bevel_box(Vector3(cab_x, 1.26, 0), Vector3(cab_len * 0.68, 0.07, W * 0.78), 0.02, PAINT, 1.0)
	k.bevel_box(Vector3(0, 0.12, 0), Vector3(L * 1.01, 0.14, W * 0.98), 0.04, DARK)
	for sx in [-1.0, 1.0]:
		k.bevel_box(Vector3(sx * (L * 0.5 - 0.04), 0.2, 0), Vector3(0.16, 0.24, W * 0.96), 0.05, DARK)
	for sx in [-1.45, 1.45]:
		for sz in [-1.0, 1.0]:
			k.cylinder(Vector3(sx, 0.33, sz * (W * 0.5 - 0.06)), 0.33, 0.24, 10 if detail else 7, DARK, 0.0, 2)
			if detail:
				k.cylinder(Vector3(sx, 0.33, sz * (W * 0.5 - 0.05)), 0.17, 0.26, 8, STEEL, 0.0, 2)
	if detail:
		for sz in [-1.0, 1.0]:
			k.bevel_box(Vector3(L * 0.5 - 0.02, 0.42, sz * 0.62), Vector3(0.05, 0.12, 0.32), 0.02, Color(1.0, 0.95, 0.7))
			k.bevel_box(Vector3(-L * 0.5 + 0.02, 0.42, sz * 0.62), Vector3(0.05, 0.12, 0.32), 0.02, Color(0.8, 0.1, 0.1))
	return k.build()


static func _crate(detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var S := 2.0
	var H := 1.25
	k.bevel_box(Vector3.ZERO, Vector3(S, H, S), 0.06, WOOD)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			k.bevel_box(Vector3(sx * (S * 0.5 - 0.09), 0, sz * (S * 0.5 - 0.09)), Vector3(0.19, H + 0.02, 0.19), 0.03, WOOD * 0.72)
	if detail:
		for y in [0.0, H * 0.45, H - 0.1]:
			k.bevel_box(Vector3(0, y, 0), Vector3(S + 0.04, 0.1, S - 0.3), 0.02, WOOD * 0.8)
			k.bevel_box(Vector3(0, y, 0), Vector3(S - 0.3, 0.1, S + 0.04), 0.02, WOOD * 0.8)
	return k.build()


static func _barrels(v: int, detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var cols: Array[Color] = [Color(0.65, 0.22, 0.18), Color(0.22, 0.38, 0.6), Color(0.3, 0.32, 0.34), Color(0.8, 0.55, 0.15)]
	var i := 0
	for sx in [-0.4, 0.4]:
		for sz in [-0.4, 0.4]:
			var c := cols[(i + v * 2) % cols.size()]
			var segs := 12 if detail else 7
			k.cylinder(Vector3(sx, 0.5, sz), 0.36, 1.0, segs, c, 0.0, 1, 0.94)
			if detail:
				for y in [0.28, 0.72]:
					k.cylinder(Vector3(sx, y, sz), 0.385, 0.07, segs, c * 0.7, 0.0)
				k.cylinder(Vector3(sx, 0.98, sz), 0.34, 0.05, segs, c * 0.6, 0.0)
				k.cylinder(Vector3(sx, 0.04, sz), 0.37, 0.08, segs, c * 0.6, 0.0)
			i += 1
	return k.build()


static func _wall(v: int, detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var body := Color(0.62, 0.58, 0.52) if v == 0 else Color(0.56, 0.5, 0.46)
	k.bevel_box(Vector3.ZERO, Vector3(2.0, 0.6, 0.56), 0.03, body * 0.78)
	k.bevel_box(Vector3(0, 0.6, 0), Vector3(2.0, 2.4, 0.5), 0.03, body)
	k.bevel_box(Vector3(0, 3.0, 0), Vector3(2.0, 0.18, 0.66), 0.05, body * 1.12)
	if detail:
		for y in [1.0, 1.45, 1.9, 2.35, 2.75]:
			k.bevel_box(Vector3(0, y, 0), Vector3(2.0, 0.035, 0.53), 0.01, body * 0.7)
		k.bevel_box(Vector3(-0.96, 0.6, 0), Vector3(0.12, 2.4, 0.58), 0.03, body * 0.9)
		k.bevel_box(Vector3(0.96, 0.6, 0), Vector3(0.12, 2.4, 0.58), 0.03, body * 0.9)
	return k.build()


static func _tree(v: int, detail: bool) -> ArrayMesh:
	var k := PropMeshKit.new()
	var leaf := Color(0.17, 0.42, 0.18) if v == 0 else Color(0.28, 0.5, 0.2)
	k.cylinder(Vector3(0, 1.2, 0), 0.22, 2.4, 8 if detail else 5, Color(0.4, 0.28, 0.18), 0.0, 1, 0.8)
	var segs := 8 if detail else 5
	var rings := 4 if detail else 3
	k.blob(Vector3(0, 3.4, 0), Vector3(1.5, 1.15, 1.5), leaf, 11 + v, segs, rings)
	k.blob(Vector3(0.65, 2.75, 0.3), Vector3(1.0, 0.8, 1.0), leaf * 0.85, 23 + v, segs, rings)
	k.blob(Vector3(-0.6, 2.95, -0.45), Vector3(0.95, 0.8, 0.95), leaf * 1.1, 37 + v, segs, rings)
	return k.build()
