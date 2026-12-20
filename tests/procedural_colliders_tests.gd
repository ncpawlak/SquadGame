extends SceneTree
## ProceduralColliders: the hand-built props collide for rounds as they are drawn, not as their sim rect box.
##  - every procedural model has a fitted compound, inside its rect, few shapes, every body tagged;
##  - a round goes under a picnic table, between the rails of a ranch fence and under a car, but stops on (or is slowed
##    by) the solid part; a car's glass lets it through at most of its punch;
##  - an elbow past a tree trunk or a slab wall's end is hit; the torso behind the slab is not;
##  - a Meshy model still takes over its kind (meshy_id), the procedural model is the fallback;
##  - the arena keeps the rect box for movement on MOVE_BLOCK, which no round sees.
## Run: godot --headless --path . --script res://tests/procedural_colliders_tests.gd   (ONLY=test_a,test_b for a subset)

var _failures := 0
var _passes := 0
var _current := ""
var _junk: Array[Node] = []
var _lib: PropLibrary


class Dummy extends CombatHitbox:
	func take_damage(amount: float, _info: Dictionary = {}) -> float:
		return amount


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_lib = ProceduralProps.library()
	var tests: Array = []
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			tests.append(String(method["name"]))
	var only := OS.get_environment("ONLY")
	if only != "":
		tests = tests.filter(func(x): return only.split(",").has(x))
	for t in tests:
		_current = t
		var before := _failures
		await call(t)
		for n in _junk:
			if is_instance_valid(n):
				n.queue_free()
		_junk.clear()
		await physics_frame
		print("  %s  %s" % ["PASS" if _failures == before else "FAIL", t])
		if _failures == before:
			_passes += 1
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		print("    [%s] %s" % [_current, msg])


func _keep(n: Node) -> Node:
	root.add_child(n)
	_junk.append(n)
	return n


func _model(id: String) -> PropModel:
	for kind: StringName in _lib.kinds():
		for m: PropModel in _lib.variants(kind):
			if m.id == id:
				return m
	return null


## The rect a model is drawn on at its own size, long side along X, centred on `at` (x, z).
func _rect(m: PropModel, at := Vector2.ZERO) -> Rect2:
	return Rect2(at - Vector2(m.size.x, m.size.z) * 0.5, Vector2(m.size.x, m.size.z))


func _compound(m: PropModel, r: Rect2) -> StaticBody3D:
	var pl := PropFitter.placement(m.kind, r)
	return ProceduralColliders.build(m, pl, PropFitter.height_for(m.kind, m.height, pl["L"], pl["rnd"]))


func _place(id: String, at := Vector2.ZERO) -> StaticBody3D:
	var m := _model(id)
	check(m != null, "model %s registered" % id)
	if m == null:
		return null
	var b := _compound(m, _rect(m, at))
	check(b != null, "%s has a compound" % id)
	if b != null:
		_keep(b)
	return b


func _man(centre: Vector3, r: float, h: float, region: StringName = HitRegions.CHEST) -> Dummy:
	var d := Dummy.new()
	d.team = 1
	d.region = region
	_keep(d)
	d.place(centre, r, h)
	return d


## Fires one round from `from` to `to` and flies it out; returns its result.
func _shot(from: Vector3, to: Vector3) -> Dictionary:
	var pool := _keep(BulletPool.new()) as BulletPool
	var out: Array = []
	pool.spawn(from, to - from, 300.0, 200.0, CombatLayers.ROUND_MASK, [] as Array[RID], 0,
		func(r: Dictionary) -> void: out.append(r))
	for _i in 10:
		pool.step(1.0 / 30.0)
	return out[0] if out.size() == 1 else {}


func test_every_procedural_model_fits_its_rect() -> void:
	var ids := 0
	for kind: StringName in _lib.kinds():
		if PropSpec.DECALS.has(kind):
			continue
		for m: PropModel in _lib.variants(kind):
			var r := _rect(m)
			var b := _compound(m, r)
			check(b != null, "%s (%s) has a spec" % [m.id, kind])
			if b == null:
				continue
			ids += 1
			check(b.get_meta(&"procedural_id", "") == m.id, "%s tagged with its id" % m.id)
			var n := 0
			for body: Node in [b] + b.get_children().filter(func(c): return c is StaticBody3D):
				check((body as StaticBody3D).collision_layer == CombatLayers.WORLD_SOLID, "%s on the world layer" % m.id)
				check(CombatMaterial.PASS.has(CombatMaterial.kind_of(body)), "%s body tagged" % m.id)
			for cs: CollisionShape3D in b.find_children("*", "CollisionShape3D", true, false):
				n += 1
				var a: AABB = b.transform * _xf_to(cs, b) * cs.shape.get_debug_mesh().get_aabb()
				var grown := r.grow(0.12)
				check(grown.has_point(Vector2(a.position.x, a.position.z)) and grown.has_point(Vector2(a.end.x, a.end.z)),
					"%s shape %s inside its rect %s" % [m.id, a, r])
				check(a.position.y > -0.1, "%s shape not under the ground (%.2f)" % [m.id, a.position.y])
			check(n > 0 and n <= 60, "%s: %d shapes" % [m.id, n])
			b.free()
	check(ids >= 50, "every procedural model fitted (%d)" % ids)


func _xf_to(n: Node3D, top: Node) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and p != top:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


func test_round_goes_under_a_table_not_through_its_top() -> void:
	_place("cover_table_0")
	var man := _man(Vector3(0, 0.9, -3.0), 0.3, 1.8)
	await physics_frame
	var low := _shot(Vector3(0, 0.2, 5), Vector3(0, 0.2, -3))
	check(low.get("collider") == man and low.get("penetrated", -1) == 0, "under the picnic table, clean (%s)" % low)
	var top := _shot(Vector3(0, 0.82, 5), Vector3(0, 0.82, -3))
	check(top.get("collider") == man and top.get("penetrated", 0) == 1 and is_equal_approx(top.get("share", 0.0), 0.5),
		"through the wooden top at half its punch (%s)" % top)


func test_round_goes_between_ranch_fence_rails() -> void:
	_place("cover_fence_2")
	var man := _man(Vector3(0, 0.9, -3.0), 0.3, 1.8)
	await physics_frame
	var gap := _shot(Vector3(0, 0.53, 5), Vector3(0, 0.53, -3))
	check(gap.get("collider") == man and gap.get("penetrated", -1) == 0, "between the rails, clean (%s)" % gap)
	var rail := _shot(Vector3(0, 0.72, 5), Vector3(0, 0.72, -3))
	check(rail.get("penetrated", 0) == 1, "a rail slows it (%s)" % rail)


func test_car_glass_passes_steel_stops_gap_under_is_open() -> void:
	_place("veh_car_sedan")
	var man := _man(Vector3(0, 0.9, -4.0), 0.3, 1.8)
	await physics_frame
	var under := _shot(Vector3(0, 0.1, 6), Vector3(0, 0.1, -4))
	check(under.get("collider") == man and under.get("penetrated", -1) == 0, "under the car between the wheels (%s)" % under)
	var door := _shot(Vector3(0, 0.5, 6), Vector3(0, 0.5, -4))
	check(door.get("collider") != man and CombatMaterial.kind_of(door.get("collider")) == CombatMaterial.STEEL,
		"the steel body stops it (%s)" % door)
	var glass := _shot(Vector3(0, 1.1, 6), Vector3(0, 1.1, -4))
	check(glass.get("collider") == man and is_equal_approx(glass.get("share", 0.0), CombatMaterial.PASS[CombatMaterial.GLASS]),
		"through the cabin glass (%s)" % glass)
	var sp := root.get_world_3d().direct_space_state
	check(not CombatMaterial.hard_between(sp, Vector3(0, 1.1, 6), Vector3(0, 1.1, -3), CombatLayers.ROUND_MASK, [] as Array[RID]),
		"glass is soft cover for the aim (hard_between)")
	check(CombatMaterial.hard_between(sp, Vector3(0, 0.5, 6), Vector3(0, 0.5, -3), CombatLayers.ROUND_MASK, [] as Array[RID]),
		"the steel door is hard cover")


func test_elbow_past_a_tree_trunk_is_hit() -> void:
	_place("nature_oak")
	var elbow := _man(Vector3(0.45, 1.2, -1.0), 0.06, 0.3, HitRegions.ARM)
	await physics_frame
	var r := _shot(Vector3(0.45, 1.2, 10), Vector3(0.45, 1.2, -1.0))
	check(r.get("collider") == elbow and r.get("penetrated", -1) == 0, "the elbow beside the trunk is hit clean (%s)" % r)
	var trunk := _shot(Vector3(0, 1.2, 10), Vector3(0, 1.2, -1.0))
	check(trunk.get("penetrated", 0) >= 1 or trunk.get("collider") != elbow, "the trunk is in the way of its centre")


func test_elbow_past_a_slab_wall_end_is_hit_torso_is_not() -> void:
	var m := _model("st_slab_0")
	var r := Rect2(-2.4, -0.6, 4.8, 1.2)   # two modules: x -2.4..2.4
	var b := _keep(_compound(m, r)) as StaticBody3D
	var torso := _man(Vector3(1.9, 1.0, -1.2), 0.22, 1.8)
	var elbow := _man(Vector3(2.55, 1.3, -1.0), 0.06, 0.3, HitRegions.ARM)
	await physics_frame
	var at_torso := _shot(Vector3(1.9, 1.0, 20), Vector3(1.9, 1.0, -1.2))
	var hit: Object = at_torso.get("collider")
	check(hit != null and hit != torso and (hit == b or b.is_ancestor_of(hit as Node)),
		"the wall stops the round at the torso (%s)" % at_torso)
	var at_elbow := _shot(Vector3(2.55, 1.3, 20), Vector3(2.55, 1.3, -1.0))
	check(at_elbow.get("collider") == elbow, "the elbow past the wall's end is hit (%s)" % at_elbow)


func test_meshy_model_still_takes_over() -> void:
	var meshy := PropsMeshy.over(ProceduralProps.library())
	var r := Rect2(-1.1, -1.1, 2.2, 2.2)
	var drawn := PropColliders.build(&"crate", r, "grass", meshy)
	check(drawn != null and drawn.has_meta(&"meshy_id") and not drawn.has_meta(&"procedural_id"),
		"a Meshy crate collides as its model")
	var proc := PropColliders.build(&"crate", r, "grass", _lib)
	check(proc != null and proc.has_meta(&"procedural_id") and not proc.has_meta(&"meshy_id"),
		"without the GLB the procedural crate is fitted")
	var table := PropColliders.build(&"table", Rect2(-1.3, -0.6, 2.6, 1.2), "grass", meshy)
	check(table != null and table.has_meta(&"procedural_id"), "a kind with no Meshy model yet is fitted procedurally")
	for n: Node in [drawn, proc, table]:
		if n != null:
			n.free()


func test_arena_keeps_the_rect_for_movement_only() -> void:
	var f := ArenaMap.for_team(ArenaMap.authored()[0])
	var a := FpsArena.make(f, {"arena3d": true, "quality": Arena3D.Quality.LOW})
	_keep(a)
	await physics_frame
	var moves := 0
	var fitted := 0
	for b: StaticBody3D in a.find_children("*", "StaticBody3D", true, false):
		if b.has_meta(&"procedural_id"):
			fitted += 1
		elif String(b.name).contains("_move"):
			moves += 1
			check(b.collision_layer == CombatLayers.MOVE_BLOCK, "%s on MOVE_BLOCK only" % b.name)
			check(b.collision_layer & CombatLayers.ROUND_MASK == 0, "%s unseen by rounds" % b.name)
	check(moves > 0 and moves == fitted, "one movement rect per fitted compound (%d / %d)" % [moves, fitted])
