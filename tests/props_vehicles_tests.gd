extends SceneTree
## Vehicles prop group (car, truck, bus, boat): registration, variants, footprint fit, height limit, model contract,
## triangle budgets, tint mask, upward tops, winding, determinism.
## Run: godot --headless --path . --script res://tests/props_vehicles_tests.gd

var _fails := 0
var _passes := 0
const HIGH_BUDGET := 1200
const LOW_BUDGET := 250


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		print("FAIL: ", msg)


func _tris(m: ArrayMesh) -> Dictionary:
	var arr := m.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var c: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var up_area := 0.0
	var bad_wind := 0
	var count := v.size() / 3
	var nan := false
	var masked := 0
	var unmasked := 0
	var bad_alpha := 0
	for i in count:
		var a := v[i * 3]
		var b := v[i * 3 + 1]
		var d := v[i * 3 + 2]
		var cr := (b - a).cross(d - a)
		var nn := (n[i * 3] + n[i * 3 + 1] + n[i * 3 + 2]).normalized()
		if is_nan(cr.x) or is_nan(nn.x):
			nan = true
		if cr.dot(nn) > 0.0:
			bad_wind += 1
		if nn.y > 0.9:
			up_area += cr.length() * 0.5
	for col in c:
		if col.a > 0.99:
			masked += 1
		elif col.a < 0.01:
			unmasked += 1
		else:
			bad_alpha += 1
	return {"count": count, "up_area": up_area, "bad_wind": bad_wind, "nan": nan, "masked": masked, "unmasked": unmasked, "bad_alpha": bad_alpha}


func _run() -> void:
	var lib := PropLibrary.new()
	PropsVehicles.register(lib)
	var full := ProceduralProps.library()
	for kind: StringName in PropsVehicles.VARIANTS:
		_check(lib.has_kind(kind), "%s registered by the vehicles group" % kind)
		_check(full.has_kind(kind), "%s present in ProceduralProps.library()" % kind)
		var variants := lib.variants(kind)
		_check(variants.size() == PropsVehicles.VARIANTS[kind] and variants.size() >= 2, "%s has at least 2 variants (%d)" % [kind, variants.size()])
		var foot: Vector2 = PropsVehicles.FOOT[kind]
		var height: float = PropSpec.height_of(kind)
		var seen := {}
		for i in variants.size():
			var m: PropModel = variants[i]
			var tag := "%s/%s" % [kind, m.id]
			_check(not seen.has(m.id), "%s: unique id" % tag)
			seen[m.id] = true
			_check(m.tint, "%s: tint-masked model" % tag)
			_check(m.fit_mode == PropSpec.Fit.STRETCH and is_equal_approx(m.height, height), "%s: stretch fit at the sim height %.2f" % [tag, height])
			_check(m.mesh_low != null, "%s: has a LOW mesh" % tag)
			# --- contract: +Y up, +X long, origin bottom centre
			var box := m.mesh.get_aabb()
			_check(box.size.x > box.size.z, "%s: long axis is +X" % tag)
			_check(absf(box.position.y) < 0.02, "%s: bottom at y = 0 (%.3f)" % [tag, box.position.y])
			_check(absf(box.get_center().x) < 0.1 and absf(box.get_center().z) < 0.05, "%s: centred on x and z" % tag)
			# --- fit: natural size close to the sim footprint, fitted top never above the cover height
			_check(absf(box.size.x / foot.x - 1.0) < 0.04 and absf(box.size.z / foot.y - 1.0) < 0.04, "%s: footprint %s ~ %s" % [tag, str(box.size), str(foot)])
			var fit := PropFitter.fit(m.size, foot.x, foot.y, m.height, m.fit_mode)
			var t: Transform3D = fit[0]
			_check(m.size.y * t.basis.get_scale().y <= height + 0.001, "%s: fitted height <= %.2f" % [tag, height])
			_check(m.size.x * t.basis.get_scale().x <= foot.x + 0.001 and m.size.z * t.basis.get_scale().z <= foot.y + 0.001, "%s: fitted footprint within the rect" % tag)
			_check(absf(t.basis.get_scale().y - 1.0) < 0.08, "%s: close to native height (y scale %.3f)" % [tag, t.basis.get_scale().y])
			# also on a smaller / rotated rect than the authored one (the sim uses 4.6x2.0 and 2.0x4.6, 7.5x2.6 and 2.6x7.5)
			var f2 := PropFitter.fit(m.size, foot.x * 0.9, foot.y * 0.9, m.height, m.fit_mode)
			_check(m.size.y * (f2[0] as Transform3D).basis.get_scale().y <= height + 0.001, "%s: smaller rect still within height" % tag)
			# --- budgets
			var hi := _tris(m.mesh)
			var lo := _tris(m.mesh_low)
			_check(hi["count"] <= HIGH_BUDGET, "%s: HIGH %d <= %d tris" % [tag, hi["count"], HIGH_BUDGET])
			_check(lo["count"] <= LOW_BUDGET, "%s: LOW %d <= %d tris" % [tag, lo["count"], LOW_BUDGET])
			_check(lo["count"] < hi["count"], "%s: LOW is cheaper than HIGH" % tag)
			print("  %-18s HIGH %4d  LOW %3d  size %s" % [tag, hi["count"], lo["count"], str(m.size)])
			# --- LOW matches HIGH: same footprint, same top within 8 %
			var lb := m.mesh_low.get_aabb()
			_check(absf(lb.size.x / box.size.x - 1.0) < 0.06 and absf(lb.size.z / box.size.z - 1.0) < 0.06, "%s: LOW footprint matches HIGH" % tag)
			_check(absf((lb.position.y + lb.size.y) / (box.position.y + box.size.y) - 1.0) < 0.08, "%s: LOW top matches HIGH" % tag)
			_check(lb.position.y < 0.03, "%s: LOW rests on the ground (%.3f)" % [tag, lb.position.y])
			# --- mesh health
			for pair in [[hi, "HIGH"], [lo, "LOW"]]:
				var info: Dictionary = pair[0]
				_check(not info["nan"], "%s %s: no NaN" % [tag, pair[1]])
				_check(info["bad_wind"] == 0, "%s %s: all triangles wind to face their normal (%d bad)" % [tag, pair[1], info["bad_wind"]])
				_check(info["bad_alpha"] == 0, "%s %s: tint mask is 0 or 1 only" % [tag, pair[1]])
				_check(info["masked"] > 30 and info["unmasked"] > 30, "%s %s: has tinted body and fixed-colour parts" % [tag, pair[1]])
				# snow reads on tops: upward faces cover a good part of the plan area
				_check(info["up_area"] > 0.3 * foot.x * foot.y, "%s %s: upward-facing tops %.1f m2 of %.1f footprint" % [tag, pair[1], info["up_area"], foot.x * foot.y])
	# --- determinism: building twice gives identical vertices
	for kind: StringName in PropsVehicles.VARIANTS:
		for v in PropsVehicles.VARIANTS[kind]:
			var a := PropsVehicles.mesh(kind, v, true).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
			var b := PropsVehicles.mesh(kind, v, true).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
			_check(a == b, "%s %d builds deterministically" % [kind, v])
	# --- mirrored pairs take different variants, and the sim's rect shapes are accepted
	for kind: StringName in PropsVehicles.VARIANTS:
		var foot: Vector2 = PropsVehicles.FOOT[kind]
		var r1 := Rect2(Vector2(-20.0, 3.0), foot)
		var r2 := Rect2(Vector2(20.0 - foot.x, -3.0), foot)
		var h := PropFitter.hash_of(r1.get_center())
		var p1 := lib.pick(kind, r1, "asphalt", h)
		var p2 := lib.pick(kind, r2, "asphalt", h)
		_check(p1 != null and p2 != null and p1 != p2, "%s: mirrored copy takes another variant" % kind)
		_check(lib.pick(kind, Rect2(Vector2(0, 0), Vector2(foot.y, foot.x)), "sand", 3) != null, "%s: rotated rect on sand accepted" % kind)
	print("props_vehicles_tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)
