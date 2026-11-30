extends SceneTree
## Prop model framework (scripts/ui/franchise/arena3d/props): fitting maths, registry, fallback, tiers, tint.
## Run: godot --headless --path . --script res://tests/prop_framework_tests.gd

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
	# --- fitter
	var one := PropFitter.fit(Vector3(6.1, 2.6, 2.6), 6.1, 2.6, 2.6, PropSpec.Fit.STRETCH)
	_check(one.size() == 1 and one[0].basis.get_scale().is_equal_approx(Vector3.ONE), "stretch of a native-size model is identity")
	var big := PropFitter.fit(Vector3(2, 3, 0.5), 7.6, 1.2, 3.0, PropSpec.Fit.TILE_X)
	_check(big.size() == 4, "7.6 m wall = 4 tiles of a 2 m module (got %d)" % big.size())
	var span := 0.0
	for t in big:
		span += 2.0 * t.basis.get_scale().x
	_check(is_equal_approx(span, 7.6), "tiles cover exactly the footprint length")
	_check(is_equal_approx(big[0].basis.get_scale().z, 2.4), "tile thickness follows the rect width")
	var tiny := PropFitter.fit(Vector3(2, 3, 0.5), 1.2, 0.4, 3.0, PropSpec.Fit.TILE_X)
	_check(tiny.size() == 1 and tiny[0].basis.get_scale().x < 1.0, "a short wall is one squeezed tile")
	var u := PropFitter.fit(Vector3(3, 4.3, 3), 2.8, 2.8, -1.0, PropSpec.Fit.UNIFORM)
	_check(is_equal_approx(u[0].basis.get_scale().y, 2.8 / 3.0), "uniform fit keeps proportions")
	# --- normalise: a Z-up, off-centre, long-in-Z model ends bottom-centred, long along X
	var raw := AABB(Vector3(10, 5, 20), Vector3(2, 8, 6))   # long side along Z
	var nm := PropFitter.normalise(raw, Basis(), true)
	var xf: Transform3D = nm["xf"]
	var box := xf * raw
	_check(is_equal_approx(box.size.x, 6.0) and is_equal_approx(box.size.z, 2.0), "long axis rotated onto X")
	_check(is_equal_approx(box.position.y, 0.0) and absf(box.get_center().x) < 0.001 and absf(box.get_center().z) < 0.001, "pivot moved to the bottom centre")
	# --- placement matches the procedural rule
	var r := Rect2(Vector2(10, -5), Vector2(6, 2))
	var pl := PropFitter.placement(&"car", r)
	_check((pl["base"] as Transform3D).origin.is_equal_approx(Vector3(13, 0, -4)), "placement origin is the rect centre")
	_check(pl["L"] == 6.0 and pl["W"] == 2.0, "L and W are long and short side")
	# --- library, fallback, variants
	var lib := PlaceholderProps.library()
	for k in [&"container", &"car", &"crate", &"barrels", &"wall", &"tree"]:
		_check(lib.has_kind(k), "placeholder kind %s registered" % k)
	_check(not lib.has_kind(&"bus"), "bus has no model (falls back)")
	var cr := Rect2(Vector2(-3, -3), Vector2(6, 1))
	var thick_wall := Rect2(Vector2(0, 0), Vector2(8, 5))
	_check(lib.pick(&"wall", cr, "concrete", 1) != null, "thin wall takes a model")
	_check(lib.pick(&"wall", thick_wall, "concrete", 1) == null, "a building-thick wall falls back to procedural")
	_check(lib.pick(&"tree", Rect2(0, 0, 3, 3), "sand", 1) == null, "palm (sand) falls back")
	var a := lib.pick(&"car", Rect2(Vector2(10, 0), Vector2(4.6, 2)), "asphalt", 14)
	var b := lib.pick(&"car", Rect2(Vector2(-14.6, 0), Vector2(4.6, 2)), "asphalt", 14)
	_check(a != b, "the mirrored copy takes the other variant")
	# --- PropSet: handled vs fallback, tiers, draw groups
	var noise := NoiseTexture2D.new()
	var set := PropSet.new(lib, noise, 0.0, 0.0)
	_check(set.try_add(&"container", Rect2(Vector2(0, 0), Vector2(6.1, 2.6)), "concrete", ""), "container handled")
	_check(set.try_add(&"container", Rect2(Vector2(20, 5), Vector2(6.1, 2.6)), "concrete", "#336699"), "tinted container handled")
	_check(not set.try_add(&"bus", Rect2(Vector2(0, 10), Vector2(7.5, 2.6)), "concrete", ""), "bus not handled")
	_check(not set.try_add(&"pad", Rect2(Vector2(0, 0), Vector2(7, 3)), "concrete", ""), "decals never handled")
	_check(set.try_add(&"wall", Rect2(Vector2(-10, 10), Vector2(7.6, 1.2)), "concrete", ""), "wall handled (tiled)")
	root.add_child(set.root)
	set.set_quality(0)
	var hi := set.stats()
	_check(hi["instances"] == 2 + 4, "2 containers + 4 wall tiles = 6 instances (got %d)" % hi["instances"])
	_check(set.root.get_child(0) is MultiMeshInstance3D, "HIGH draws instanced")
	set.set_quality(1)
	var lo := set.stats()
	_check(set.root.get_child_count() == 1 and set.root.get_child(0) is MeshInstance3D, "LOW draws one baked mesh")
	_check(lo["draw_surfaces"] == 1, "LOW: one material, one draw call (got %d)" % lo["draw_surfaces"])
	_check(lo["triangles"] < hi["triangles"], "LOW has fewer triangles (%d < %d)" % [lo["triangles"], hi["triangles"]])
	# --- weather material conversion keeps albedo
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.2, 0.4, 0.6)
	sm.roughness = 0.5
	var cm := PropWeather.convert(sm, {"noise_tex": noise, "snow": 0.9, "wet": 0.0}) as ShaderMaterial
	_check(cm.get_shader_parameter("albedo_color") == Color(0.2, 0.4, 0.6) and cm.get_shader_parameter("snow") == 0.9, "converted material keeps albedo and carries snow")
	print("prop framework tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)
