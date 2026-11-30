extends SceneTree
## Nature props (trees, palms, hedges): contract, footprint fit, height limit, budgets, registration, surfaces.
## Run: godot --headless --path . --script res://tests/props_nature_tests.gd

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


func _run() -> void:
	var lib := ProceduralProps.library()
	_check(lib.has_kind(&"tree") and lib.has_kind(&"hedge"), "tree and hedge register")
	var trees := lib.variants(&"tree").filter(func(m: PropModel): return m.id.begins_with("nature_"))
	var hedges := lib.variants(&"hedge").filter(func(m: PropModel): return m.id.begins_with("nature_"))
	_check(trees.size() >= 3, "at least 3 tree variants (%d)" % trees.size())
	_check(hedges.size() >= 2, "at least 2 hedge variants (%d)" % hedges.size())
	for m: PropModel in trees + hedges:
		var tri_hi := PropModel.count_triangles(m.mesh)
		var tri_lo := PropModel.count_triangles(m.mesh_for(true))
		var cap_hi := 900 if m.kind == &"tree" else 700
		_check(tri_hi <= cap_hi and tri_hi > 40, "%s HIGH triangles %d <= %d" % [m.id, tri_hi, cap_hi])
		_check(m.mesh_low != null and tri_lo <= 150 and tri_lo < tri_hi, "%s LOW triangles %d <= 150 and below HIGH" % [m.id, tri_lo])
		print("  %-20s HIGH %4d LOW %3d size %s" % [m.id, tri_hi, tri_lo, str(m.size)])
		# contract: +Y up, origin at the bottom centre
		for low in [false, true]:
			var bb := m.mesh_for(low).get_aabb()
			_check(absf(bb.position.y) < 0.05, "%s origin at bottom (low=%s, y0=%.3f)" % [m.id, low, bb.position.y])
			_check(bb.size.y > bb.size.x * 0.5 or m.kind == &"hedge", "%s is upright" % m.id)
			var cx := bb.position.x + bb.size.x * 0.5
			var cz := bb.position.z + bb.size.z * 0.5
			_check(absf(cx) < 0.3 and absf(cz) < 0.3, "%s centred in XZ (%.2f, %.2f)" % [m.id, cx, cz])
		# fit: stays inside the sim footprint, never above the sim height
		var rects := [Rect2(0, 0, 2.8, 2.8), Rect2(0, 0, 3.0, 3.0), Rect2(0, 0, 3.6, 3.6)] if m.kind == &"tree" \
			else [Rect2(0, 0, 13.0, 1.2), Rect2(0, 0, 1.2, 6.3), Rect2(0, 0, 2.3, 1.2), Rect2(0, 0, 5.0, 0.8)]
		for r: Rect2 in rects:
			var L := maxf(r.size.x, r.size.y)
			var W := minf(r.size.x, r.size.y)
			var hh := m.height
			var xfs := PropFitter.fit(m.size, L, W, hh, m.fit_mode)
			var lo := 1e9
			var hi := -1e9
			var top := 0.0
			for xf: Transform3D in xfs:
				var s := xf.basis.get_scale()
				lo = minf(lo, xf.origin.x - m.size.x * s.x * 0.5)
				hi = maxf(hi, xf.origin.x + m.size.x * s.x * 0.5)
				_check(m.size.z * s.z <= W + 0.001, "%s fits width %.1f in %s" % [m.id, W, str(r.size)])
				top = maxf(top, m.size.y * s.y)
			_check(hi - lo <= L + 0.001, "%s fits length %.1f (got %.2f)" % [m.id, L, hi - lo])
			_check(top <= PropSpec.height_of(m.kind) + 0.001, "%s height %.2f <= sim %.2f for rect %s" % [m.id, top, PropSpec.height_of(m.kind), str(r.size)])
	# surfaces: palms only on sand, leafy and pines never on sand
	var grass := Rect2(0, 0, 3, 3)
	var seen_sand := {}
	var seen_grass := {}
	for hv in range(0, 700, 7):
		var s := lib.pick(&"tree", grass, "sand", hv)
		_check(s != null and s.id.begins_with("nature_palm"), "sand always gets a palm (hash %d)" % hv)
		if s != null:
			seen_sand[s.id] = true
		for surf in ["turf", "concrete", "asphalt"]:
			var g := lib.pick(&"tree", grass, surf, hv)
			_check(g != null and not g.id.begins_with("nature_palm"), "no palm on %s" % surf)
			if g != null:
				seen_grass[g.id] = true
	_check(seen_sand.size() >= 2, "both palms get used on sand")
	_check(seen_grass.size() >= 3, "all leafy/pine variants get used off sand")
	# mirrored copy takes another variant
	var a := lib.pick(&"tree", Rect2(10, 0, 3, 3), "turf", 14)
	var b := lib.pick(&"tree", Rect2(-13, 0, 3, 3), "turf", 14)
	_check(a != b, "mirrored tree takes the next variant")
	# determinism
	var t1 := PropsNature._oak(true).get_aabb()
	var t2 := PropsNature._oak(true).get_aabb()
	_check(t1 == t2, "builds are deterministic")
	print("props nature tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)
