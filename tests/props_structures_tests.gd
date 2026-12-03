extends SceneTree
## Structures prop group (walls, buildings, pillars, bleachers, dugout, cabana): registration, model contract,
## triangle budgets, footprint and height fit on every real field rect, normals, determinism, PropSet integration.
## Run: godot --headless --path . --script res://tests/props_structures_tests.gd

const KINDS: Array[StringName] = [&"wall", &"pillar", &"bleachers", &"dugout", &"cabana"]
const HIGH_BUDGET := 700
const LOW_BUDGET := 150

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


## Geometry facts of a mesh: triangle count, share of triangles whose stored normal agrees with the winding (Godot front
## faces are clockwise), and the area facing up.
func _facts(m: ArrayMesh) -> Dictionary:
	var tris := 0
	var bad := 0
	var up_area := 0.0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in range(0, v.size(), 3):
			tris += 1
			var cr := (v[i + 1] - v[i]).cross(v[i + 2] - v[i])
			if cr.length() < 1e-9:
				continue
			if cr.dot(n[i]) > 0.0:
				bad += 1
			if n[i].y > 0.9:
				up_area += cr.length() * 0.5
	return {"tris": tris, "bad": bad, "up": up_area}


func _run() -> void:
	var lib := PropLibrary.new()
	PropsStructures.register(lib)
	for k in KINDS:
		_check(lib.has_kind(k), "kind %s registered" % k)
		_check(lib.variants(k).size() >= 2, "kind %s has at least 2 variants" % k)
	_check(not lib.has_kind(&"stall"), "stall is not a structures kind")
	var total_hi := 0
	var worst_hi := 0
	var worst_lo := 0
	var counts := {}
	# --- per model: contract, budgets, normals
	for k in KINDS:
		for m: PropModel in lib.variants(k):
			var a := m.mesh.get_aabb()
			var f := _facts(m.mesh)
			var flo := _facts(m.mesh_low)
			total_hi += f["tris"]
			worst_hi = maxi(worst_hi, f["tris"])
			worst_lo = maxi(worst_lo, flo["tris"])
			counts[m.id] = [f["tris"], flo["tris"]]
			_check(f["tris"] <= HIGH_BUDGET, "%s HIGH %d tris <= %d" % [m.id, f["tris"], HIGH_BUDGET])
			_check(flo["tris"] <= LOW_BUDGET, "%s LOW %d tris <= %d" % [m.id, flo["tris"], LOW_BUDGET])
			_check(flo["tris"] < f["tris"], "%s LOW is cheaper than HIGH" % m.id)
			_check(absf(a.position.y) < 0.001, "%s origin at the bottom" % m.id)
			_check(absf(a.get_center().x) < 0.01 and absf(a.get_center().z) < 0.01, "%s centred on x and z" % m.id)
			var want := PropSpec.height_of(k)
			_check(absf(a.size.y - want) < 0.01, "%s native height %.3f = spec %.2f (scale 1)" % [m.id, a.size.y, want])
			if k in [&"bleachers", &"dugout"] or (k == &"wall" and m.fit_mode == PropSpec.Fit.TILE_X):
				_check(a.size.x >= a.size.z, "%s long side along +X" % m.id)
			_check(f["bad"] == 0 and flo["bad"] == 0, "%s normals agree with winding (bad %d/%d)" % [m.id, f["bad"], flo["bad"]])
			_check(f["up"] > 0.4 and flo["up"] > 0.3, "%s has upward-facing tops for snow (%.2f / %.2f m2)" % [m.id, f["up"], flo["up"]])
			_check(not m.tint, "%s takes no field tint" % m.id)
			# deterministic: a second build is identical
			_check(_same_mesh(m), "%s builds identically twice" % m.id)
	print("triangles: worst HIGH %d, worst LOW %d, sum of all HIGH variants %d" % [worst_hi, worst_lo, total_hi])
	for id in counts:
		print("  %-22s HIGH %4d  LOW %4d" % [id, counts[id][0], counts[id][1]])
	# --- every real field rect of these kinds gets a model that fits it
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/fields.json"))
	_check(data is Dictionary, "fields.json parses")
	var used := {}
	var fitted := 0
	for abbrev in data:
		var surface: String = data[abbrev].get("surface", "concrete")
		for p in data[abbrev]["props"]:
			var kind := StringName(p["k"])
			if kind not in KINDS:
				continue
			var r := Rect2(Vector2(p["x"] - p["w"] * 0.5, p["y"] - p["h"] * 0.5), Vector2(p["w"], p["h"]))
			var pl := PropFitter.placement(kind, r)
			var m := lib.pick(kind, r, surface, pl["hash"])
			_check(m != null, "%s %s %.1fx%.1f on %s has a model" % [abbrev, kind, r.size.x, r.size.y, surface])
			if m == null:
				continue
			used[m.id] = true
			var L: float = pl["L"]
			var W: float = pl["W"]
			var h := PropFitter.height_for(kind, m.height, L, pl["rnd"])
			var top_limit := PropSpec.height_of(kind) + (0.25 if kind == &"wall" else 0.0) + 0.001
			var xmin := 1e9
			var xmax := -1e9
			var zmin := 1e9
			var zmax := -1e9
			var ymax := 0.0
			for t in PropFitter.fit(m.size, L, W, h, m.fit_mode):
				var bb: AABB = t * m.mesh.get_aabb()
				xmin = minf(xmin, bb.position.x)
				xmax = maxf(xmax, bb.end.x)
				zmin = minf(zmin, bb.position.z)
				zmax = maxf(zmax, bb.end.z)
				ymax = maxf(ymax, bb.end.y)
			fitted += 1
			var tag := "%s %s %.1fx%.1f (%s)" % [abbrev, kind, L, W, m.id]
			_check(xmin >= -L * 0.5 - 0.01 and xmax <= L * 0.5 + 0.01, "%s fits the length" % tag)
			_check(zmin >= -W * 0.5 - 0.01 and zmax <= W * 0.5 + 0.01, "%s fits the width" % tag)
			_check(ymax <= top_limit, "%s height %.2f <= %.2f" % [tag, ymax, top_limit])
	print("fitted %d real field props with %d distinct models" % [fitted, used.size()])
	# variety: the mirrored copy of a prop takes another variant when more than one is eligible
	var r1 := Rect2(Vector2(10, -3), Vector2(7.0, 2.4))
	var r2 := Rect2(Vector2(-17, 0.6), Vector2(7.0, 2.4))
	_check(lib.pick(&"dugout", r1, "turf", 14) != lib.pick(&"dugout", r2, "turf", 14), "mirrored dugout takes the other variant")
	_check(lib.pick(&"cabana", Rect2(5, 5, 3, 3), "sand", 14) != lib.pick(&"cabana", Rect2(-8, -8, 3, 3), "sand", 14), "mirrored cabana takes the other variant")
	_check(lib.pick(&"wall", Rect2(0, 0, 7.5, 1.2), "concrete", 14) != lib.pick(&"wall", Rect2(-8, 0, 7.5, 1.2), "concrete", 14), "mirrored wall slab takes the other variant")
	# classification
	_check(PropsStructures.is_slab(Rect2(0, 0, 20.5, 1.2)) and PropsStructures.is_slab(Rect2(0, 0, 1.2, 1.2)) and PropsStructures.is_slab(Rect2(0, 0, 13.5, 2.2)), "long and small walls are slabs")
	_check(PropsStructures.building_class(Rect2(0, 0, 7.5, 7.5)) == 2 and PropsStructures.building_class(Rect2(0, 0, 4.5, 3.5)) == 1 and PropsStructures.building_class(Rect2(0, 0, 3.0, 2.0)) == 0, "building size classes")
	var shack := lib.pick(&"wall", Rect2(0, 0, 4.5, 3.5), "sand", 5)
	var town := lib.pick(&"wall", Rect2(0, 0, 4.5, 3.5), "concrete", 5)
	_check(shack != null and town != null and shack != town and (shack.id.ends_with("_2") or shack.id.ends_with("_3")), "sand gets beach huts, towns get walk-ups")
	# --- through PropSet: handled, instanced HIGH, one baked mesh LOW, LOW cheaper
	var set := PropSet.new(lib, NoiseTexture2D.new(), 0.0, 0.0)
	_check(set.try_add(&"wall", Rect2(-10, 10, 7.6, 1.2), "concrete", ""), "wall slab handled")
	_check(set.try_add(&"wall", Rect2(10, 10, 4.5, 4.5), "concrete", ""), "building handled")
	_check(set.try_add(&"pillar", Rect2(0, 0, 2, 2), "concrete", ""), "pillar handled")
	_check(set.try_add(&"bleachers", Rect2(-33, -17, 3.4, 15), "turf", ""), "bleachers handled")
	_check(set.try_add(&"dugout", Rect2(-26.5, -11.4, 7, 2.4), "turf", ""), "dugout handled")
	_check(set.try_add(&"cabana", Rect2(-9.5, -4.5, 3, 3), "sand", ""), "cabana handled")
	root.add_child(set.root)
	set.set_quality(0)
	var hi := set.stats()
	set.set_quality(1)
	var lo := set.stats()
	_check(lo["draw_surfaces"] == 1, "LOW draws the structures in one call (got %d)" % lo["draw_surfaces"])
	_check(lo["triangles"] * 2 < hi["triangles"], "LOW has well under half the triangles (%d vs %d)" % [lo["triangles"], hi["triangles"]])
	print("PropSet sample: HIGH %d tris / %d surfaces, LOW %d tris / %d surfaces" % [hi["triangles"], hi["draw_surfaces"], lo["triangles"], lo["draw_surfaces"]])
	print("props_structures_tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


## Rebuilds the library and compares the first surface vertex for vertex (no engine RNG, no runtime random).
func _same_mesh(m: PropModel) -> bool:
	var lib2 := PropLibrary.new()
	PropsStructures.register(lib2)
	for m2: PropModel in lib2.variants(m.kind):
		if m2.id == m.id:
			var a: PackedVector3Array = m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var b: PackedVector3Array = m2.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			return a == b
	return false
