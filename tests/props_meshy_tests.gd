extends SceneTree
## Textured Meshy props (scripts/ui/franchise/arena3d/props/props_meshy.gd): every PACK entry loads, follows the model
## contract, fits under its sim cover height, stays in its triangle budget, has a bullet material and keeps its
## textures through the arena's weather shader. Layering over the procedural pack replaces only the listed kinds.
## Run: godot --headless --path . --script res://tests/props_meshy_tests.gd

const MATERIALS := ["concrete", "steel", "sandbag", "wood", "foliage", "glass"]
const TRI_BUDGET := {&"tree": 3000, &"car": 5000, &"truck": 5000, &"bus": 5000, &"boat": 5000}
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
	var lib := PropsMeshy.over(PropLibrary.new())
	var ids := {}
	for e: Dictionary in PropsMeshy.PACK:
		var kind: StringName = e["kind"]
		var tag: String = e["id"]
		_check(not ids.has(tag), "%s id unique" % tag)
		ids[tag] = true
		_check(String(e["material"]) in MATERIALS, "%s material %s" % [tag, e["material"]])
		_check(String(e["collision"]) != "" and e["collision"] != "?", "%s has a collision proposal" % tag)
		var m: PropModel = null
		for v: PropModel in lib.variants(kind):
			if v.id == tag:
				m = v
		_check(m != null, "%s registered" % tag)
		if m == null:
			continue
		var bb := m.mesh.get_aabb()
		_check(absf(bb.position.y) < 0.02, "%s sits on y=0 (%.3f)" % [tag, bb.position.y])
		_check(absf(bb.get_center().x) < 0.06 and absf(bb.get_center().z) < 0.06, "%s centred on the origin" % tag)
		_check(m.size.x >= m.size.z * 0.999, "%s long side along X" % tag)
		# MESH_REQUESTS asks for "about" the budget; a non-remeshed Meshy export lands slightly over.
		var budget: int = roundi(TRI_BUDGET.get(kind, 2000) * 1.1)
		_check(m.tri_count <= budget, "%s %d tris <= %d" % [tag, m.tri_count, budget])
		var hmax := PropSpec.height_of(kind)
		for foot in [Vector2(2.0, 1.0), Vector2(15.5, 1.5), Vector2(6.4, 1.0)]:
			var all := AABB()
			var first := true
			for local in PropFitter.fit(m.size, foot.x, foot.y, m.height, m.fit_mode):
				var fitted := local * bb
				all = fitted if first else all.merge(fitted)
				first = false
				_check(fitted.size.z <= foot.y + 0.01, "%s fitted depth %.2f" % [tag, fitted.size.z])
			_check(all.end.y <= hmax + 0.01, "%s fitted height %.2f <= %.2f" % [tag, all.end.y, hmax])
		var src := m.mesh.surface_get_material(0) as BaseMaterial3D
		_check(src != null and src.albedo_texture != null, "%s has an albedo texture" % tag)
		_check(src != null and src.albedo_texture.get_width() <= 1024, "%s texture <= 1024" % tag)
		var w := PropWeather.convert(src, {"noise_tex": null, "snow": 0.0, "wet": 0.0}) as ShaderMaterial
		_check(w.get_shader_parameter("use_tex") == true, "%s albedo survives the weather shader" % tag)
		if src.roughness_texture != null:
			_check(w.get_shader_parameter("use_mr") == true, "%s metal/rough map survives the weather shader" % tag)
		print("  %-22s %-9s %5d tris  native %.2f x %.2f x %.2f  %s / %s" % [tag, kind, m.tri_count, m.size.x, m.size.y, m.size.z, e["material"], e["collision"]])
	# layered over the procedural pack: listed kinds are replaced, the rest untouched
	var base := ProceduralProps.library()
	var before := {}
	for k in base.kinds():
		before[k] = base.variants(k).size()
	var both := PropsMeshy.over(base)
	for k in before:
		var mine := 0
		var added := 0
		for e: Dictionary in PropsMeshy.PACK:
			if e["kind"] == k:
				if e.get("add", false):
					added += 1
				else:
					mine += 1
		if mine > 0:
			_check(both.variants(k).size() == mine + added, "%s replaced by its %d Meshy variant(s)" % [k, mine + added])
		elif added > 0:
			_check(both.variants(k).size() == before[k] + added, "%s keeps its variants plus %d Meshy" % [k, added])
		else:
			_check(both.variants(k).size() == before[k], "%s untouched" % k)
	print("meshy props: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)
