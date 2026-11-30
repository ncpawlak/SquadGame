extends SceneTree
## Cover and small props (scripts/ui/franchise/arena3d/props/props_cover.gd): every kind registers with enough variants,
## fits its footprint, stays under the sim cover height, follows the model contract and the triangle budgets.
## Run: godot --headless --path . --script res://tests/props_cover_tests.gd

const HIGH_MAX := 700
const LOW_MAX := 150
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
	var total_hi := 0
	for kind: StringName in PropsCover.KINDS:
		var want: int = PropsCover.KINDS[kind][0]
		var foot: Vector2 = PropsCover.KINDS[kind][1]
		_check(lib.has_kind(kind), "%s registered through ProceduralProps.library()" % kind)
		var vs := lib.variants(kind)
		_check(vs.size() >= 2, "%s has at least 2 variants (%d)" % [kind, vs.size()])
		_check(vs.size() >= want, "%s registers all %d variants" % [kind, want])
		var hmax := PropSpec.height_of(kind)
		for m: PropModel in vs:
			var s := m.size
			var bb := m.mesh.get_aabb()
			var tag := m.id
			_check(m.kind == kind, "%s kind" % tag)
			# contract: origin at the bottom centre, +Y up, +X long
			_check(absf(bb.position.y) < 0.02, "%s sits on y=0 (%.3f)" % [tag, bb.position.y])
			_check(absf(bb.get_center().x) < 0.06 and absf(bb.get_center().z) < 0.06, "%s centred on the origin (%.2f, %.2f)" % [tag, bb.get_center().x, bb.get_center().z])
			_check(s.x >= s.z * 0.999 or kind in [&"crate", &"barrels", &"planter", &"hay"], "%s long side along X" % tag)
			# footprint fit: the native size is within 8% of the typical footprint the fitter will stretch to
			_check(absf(s.x - foot.x) <= foot.x * 0.08 + 0.02, "%s length %.2f vs %.2f" % [tag, s.x, foot.x])
			_check(absf(s.z - foot.y) <= foot.y * 0.08 + 0.02, "%s width %.2f vs %.2f" % [tag, s.z, foot.y])
			# never taller than the sim cover height, and not stretched more than ~12% to reach it
			_check(s.y <= hmax + 0.001, "%s height %.3f within %.2f" % [tag, s.y, hmax])
			if m.fit_mode != PropSpec.Fit.UNIFORM:
				_check(s.y >= hmax * 0.88, "%s height %.3f close to %.2f (no big stretch)" % [tag, s.y, hmax])
			# fitted through the real fitter: the result stays inside the rect and under the height
			var rect := Rect2(Vector2(0, 0), foot)
			for local in PropFitter.fit(m.size, foot.x, foot.y, m.height, m.fit_mode):
				var fitted := local * m.mesh.get_aabb()
				_check(fitted.size.y <= hmax + 0.01, "%s fitted height %.3f" % [tag, fitted.size.y])
				_check(fitted.size.z <= foot.y + 0.01, "%s fitted depth %.3f" % [tag, fitted.size.z])
			# budgets
			var hi := m.tri_count
			var lo := PropModel.count_triangles(m.mesh_low) if m.mesh_low != null else hi
			total_hi += hi
			_check(hi <= HIGH_MAX, "%s HIGH %d <= %d" % [tag, hi, HIGH_MAX])
			_check(m.mesh_low != null and lo <= LOW_MAX, "%s LOW %d <= %d" % [tag, lo, LOW_MAX])
			_check(lo < hi, "%s LOW lighter than HIGH (%d < %d)" % [tag, lo, hi])
			print("  %-22s HIGH %4d  LOW %3d  size %.2f x %.2f x %.2f" % [tag, hi, lo, s.x, s.y, s.z])
			# real upward-facing tops so snow reads
			_check(_up_faces(m.mesh) > 0, "%s has upward faces" % tag)
			# vertex colours exist and the tint mask is used where the kind is tinted
			var arr := m.mesh.surface_get_arrays(0)
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			_check(cols.size() == (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "%s vertex colours" % tag)
			if kind in PropsCover.TINTED:
				var any := false
				for c in cols:
					if c.a >= 0.25:
						any = true
						break
				_check(any, "%s tinted kind has masked parts" % tag)
		# the mirrored copy takes another variant
		var a := lib.pick(kind, Rect2(Vector2(10, 4), foot), "concrete", 14)
		var b := lib.pick(kind, Rect2(Vector2(-10 - foot.x, 4), foot), "concrete", 14)
		_check(a != null and b != null and a != b, "%s mirrored copy varies" % kind)
	# determinism: two builds are identical
	var m1 := PropsCover.build(&"sandbags", 0, true)
	var m2 := PropsCover.build(&"sandbags", 0, true)
	_check((m1.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array) == (m2.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array), "builds are deterministic")
	print("cover props: %d passed, %d failed (HIGH triangles of one of each variant: %d)" % [_passes, _fails, total_hi])
	quit(1 if _fails > 0 else 0)


static func _up_faces(m: Mesh) -> int:
	var n := 0
	var arr := m.surface_get_arrays(0)
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for v in nrm:
		if v.y > 0.9:
			n += 1
	return n
