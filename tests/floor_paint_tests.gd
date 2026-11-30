extends SceneTree
## FloorPaint: deterministic, ragged, area-faithful, confined to the decal rects; Arena3D wiring and sim untouched.
## Run: godot --headless --path . --script res://tests/floor_paint_tests.gd

var _fails := 0
var _passes := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		print("FAIL: ", msg)


func _decals(arena: ArenaMap) -> Array:
	var out := []
	for p in arena.props:
		if FloorPaint.KIND_MAT.has(p["k"]):
			out.append(p)
	return out


func _run() -> void:
	var hill := ArenaMap.HILL
	var fields_with_decals := 0
	for team in ["BOS", "LOU", "ARL", "NYE", "LRK", "SDV", "BKN", "DEN", "CHA", "NSH", "REN"]:
		var arena := ArenaMap.for_team(team)
		arena.ensure_built()
		var decals := _decals(arena)
		if decals.is_empty():
			continue
		fields_with_decals += 1
		var a := FloorPaint.from_arena(arena)
		var b := FloorPaint.from_arena(arena)
		_check(a.mat == b.mat and a.cov == b.cov and a.dir == b.dir and a.tone == b.tone, "%s: deterministic" % team)
		_check(a.painted_cells() > 0, "%s: something is painted" % team)
		var hill_dec := false
		var zone_dec := [false, false]
		for p in decals:
			var r: Rect2 = p["rect"]
			if r.grow(3.0).intersects(hill):
				hill_dec = true
			if r.grow(3.0).intersects(Rect2(-48, -30, 48 - ArenaMap.START_X, 60)):
				zone_dec[0] = true
			if r.grow(3.0).intersects(Rect2(ArenaMap.START_X, -30, 48 - ArenaMap.START_X, 60)):
				zone_dec[1] = true
		var stray := 0
		var in_hill := 0
		var in_z0 := 0
		var in_z1 := 0
		for z in a.rows:
			for x in a.cols:
				if a.cov[z * a.cols + x] == 0:
					continue
				var c := a.cell_center(x, z)
				var near := false
				for p in decals:
					var r: Rect2 = p["rect"]
					if r.grow(3.0).has_point(c):
						near = true
						break
				if not near:
					stray += 1
				if hill.has_point(c):
					in_hill += 1
				if c.x < -ArenaMap.START_X:
					in_z0 += 1
				if c.x > ArenaMap.START_X:
					in_z1 += 1
		_check(stray == 0, "%s: %d painted cells away from every decal" % [team, stray])
		_check(hill_dec or in_hill == 0, "%s: hill clean unless a decal covers it" % team)
		_check(zone_dec[0] or in_z0 == 0, "%s: home zone clean unless a decal covers it" % team)
		_check(zone_dec[1] or in_z1 == 0, "%s: away zone clean unless a decal covers it" % team)
	_check(fields_with_decals >= 8, "enough fields with decals tested (%d)" % fields_with_decals)

	# --- Boston: the 11.5 x 23 m dirt decal (mirrored) becomes ragged, area-faithful dirt around the hill.
	var bos := ArenaMap.for_team("BOS")
	bos.ensure_built()
	var fp := FloorPaint.from_arena(bos)
	var dirt_rects: Array[Rect2] = []
	for p in bos.props:
		if p["k"] == &"dirt":
			dirt_rects.append(p["rect"])
	var area := 0.0
	for r in dirt_rects:
		area += r.get_area()
	var cells := 0.0
	for i in fp.mat.size():
		if fp.mat[i] == FloorPaint.Mat.DIRT and fp.cov[i] > 0:
			cells += FloorPaint.CELL * FloorPaint.CELL
	_check(dirt_rects.size() == 2 and absf(cells / area - 1.0) < 0.2, "BOS dirt coverage %.0f m2 vs decal %.0f m2" % [cells, area])
	var clean := FloorPaint.new()
	for r in dirt_rects:
		clean.stamp_rect(FloorPaint.Mat.DIRT, r, 1, 0.0, 0.0)
	_check(fp.perimeter_edges() > clean.perimeter_edges() * 1.8, "BOS dirt edge is ragged (perimeter %d vs rect %d cell edges)" % [fp.perimeter_edges(), clean.perimeter_edges()])
	var thin := 0
	var solid := 0
	for i in fp.cov.size():
		if fp.cov[i] > 0:
			if fp.cov[i] < 200:
				thin += 1
			else:
				solid += 1
	_check(thin > 40 and solid > thin, "dithered thin edge cells exist (%d thin, %d solid)" % [thin, solid])

	# --- brush API
	var rb := FloorPaint.new()
	rb.stamp(FloorPaint.Mat.DIRT, Vector2(10, 10), 4.0, 5)
	var rb2 := FloorPaint.new()
	rb2.stamp(FloorPaint.Mat.DIRT, Vector2(10, 10), 4.0, 6)
	var circle := PI * 16.0
	var got := rb.painted_cells() * 0.25
	_check(absf(got / circle - 1.0) < 0.3, "round stamp area %.1f vs %.1f" % [got, circle])
	_check(rb.cov != rb2.cov, "different seeds give different patches")
	_check(rb.material_at(Vector2(10, 10)) == FloorPaint.Mat.DIRT and rb.material_at(Vector2(-30, -20)) == FloorPaint.Mat.NONE, "material_at")
	var ov := FloorPaint.new()
	ov.stamp(FloorPaint.Mat.DIRT, Vector2(0, 0), 3.0, 1)
	ov.stamp(FloorPaint.Mat.DIRT, Vector2(3, 0), 3.0, 2)
	_check(ov.painted_cells() > rb.painted_cells() * 0.8, "overlapping stamps merge into one larger patch")
	ov.stamp(FloorPaint.Mat.WATER, Vector2(0, 0), 1.5, 3)
	_check(ov.material_at(Vector2(0, 0)) == FloorPaint.Mat.WATER and ov.material_at(Vector2(4.5, 0)) == FloorPaint.Mat.DIRT, "a later material replaces only where it paints")
	var tex := fp.build_texture()
	_check(tex.get_width() == 192 and tex.get_height() == 120, "mask texture is one texel per 0.5 m cell")

	# --- Arena3D wiring: decals are no longer geometry; the shader gets the mask; sim data unchanged
	var n_obstacles := bos.obstacles.size()
	var n_props := bos.props.size()
	var ar := Arena3D.build(bos, Weather.clear(), {"quality": Arena3D.Quality.HIGH})
	root.add_child(ar)
	_check(ar.floor_paint != null and ar._floor_mat.get_shader_parameter("has_paint") == true, "floor shader has the paint mask")
	ar.set_quality(Arena3D.Quality.LOW)
	_check(ar._floor_mat.get_shader_parameter("paint_tex") != null, "LOW keeps the single mask texture")
	_check(bos.obstacles.size() == n_obstacles and bos.props.size() == n_props, "arena data untouched by painting")
	for k in FloorPaint.KIND_MAT:
		_check(ArenaMap.KINDS[k].is_empty(), "%s decal has no collision, cover or sight blocking" % k)
	ar.free()
	print("floor paint tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)
