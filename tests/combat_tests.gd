extends SceneTree
## The shared combat core (scripts/combat/): rounds that fly and take time to land, never tunnel through a thin limb,
## stop on a wall but go through a hedge, see a teammate as a friendly hit, and FpsWeapon's projectile mode.
## Run: godot --headless --path . --script res://tests/combat_tests.gd   (ONLY=test_a,test_b for a subset)

var _failures := 0
var _passes := 0
var _current := ""
var _junk: Array[Node] = []


class Dummy extends CombatHitbox:
	var taken := 0.0
	var hits := 0

	func take_damage(amount: float, _info: Dictionary = {}) -> float:
		taken += amount
		hits += 1
		return amount


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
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


func _pool() -> BulletPool:
	return _keep(BulletPool.new()) as BulletPool


func _wall(size: Vector3, pos: Vector3, kind: StringName = &"") -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.position = pos
	if kind != &"":
		CombatMaterial.tag(b, kind)
	return _keep(b) as StaticBody3D


func _box(centre: Vector3, r: float, h: float, team := 1, region: StringName = HitRegions.CHEST) -> Dummy:
	var d := Dummy.new()
	d.team = team
	d.region = region
	_keep(d)
	d.place(centre, r, h)
	return d


func _fly(pool: BulletPool, dt: float, steps: int) -> void:
	for _i in steps:
		pool.step(dt)


func _shot(pool: BulletPool, from: Vector3, to: Vector3, team := 0, speed := 300.0) -> Array:
	var out: Array = []
	pool.spawn(from, to - from, speed, 200.0, CombatLayers.ROUND_MASK, [] as Array[RID], team,
		func(r: Dictionary) -> void: out.append(r))
	return out


func test_round_takes_time_to_land() -> void:
	var pool := _pool()
	var d := _box(Vector3(0, 1, -30), 0.3, 1.8)
	await physics_frame
	var out := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -30))
	pool.step(1.0 / 60.0)
	check(out.is_empty(), "a round 30 m out at 300 m/s does not land in one 60 Hz frame")
	check(pool.live() == 1, "still in the air")
	_fly(pool, 1.0 / 60.0, 10)
	check(out.size() == 1 and out[0]["hit"] and out[0]["collider"] == d, "it lands on the target ~0.1 s later")
	check(pool.live() == 0, "and is gone")


func test_over_budget_round_is_instant_on_the_same_geometry() -> void:
	for t: int in [LiveFireBudget.HIGH, LiveFireBudget.LOW]:
		var pool := _pool()
		pool.tier = t
		var d := _box(Vector3(0, 1, -30), 0.3, 1.8)
		await physics_frame
		for i in LiveFireBudget.max_live(LiveFireBudget.LOW):
			_shot(pool, Vector3(0, 1, 0), Vector3(0, 100, 0))   # into the sky, still flying
		var out := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -30))
		pool.step(1.0 / 60.0)
		if t == LiveFireBudget.LOW:
			check(pool.instant == 1, "Low: the round past its 96 live is instant")
			check(out.size() == 1 and out[0]["hit"] and out[0]["collider"] == d, "and still hits what is there, at once")
		else:
			check(pool.instant == 0 and out.is_empty(), "High: the 97th round still flies")
			_fly(pool, 1.0 / 60.0, 10)
			check(out.size() == 1 and out[0]["collider"] == d, "and lands on the same target")
		pool.queue_free()
		d.queue_free()


func test_far_round_is_instant_on_low_only() -> void:
	var cam := _keep(Camera3D.new()) as Camera3D
	cam.current = true
	for t: int in [LiveFireBudget.HIGH, LiveFireBudget.LOW]:
		var pool := _pool()
		pool.tier = t
		var far := Vector3(LiveFireBudget.far_m(LiveFireBudget.LOW) + 50.0, 1, 0)
		var d := _box(far + Vector3(0, 0, -30), 0.3, 1.8)
		await physics_frame
		var out := _shot(pool, far, far + Vector3(0, 0, -30))
		var near := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -30))
		pool.step(1.0 / 60.0)
		if t == LiveFireBudget.LOW:
			check(out.size() == 1 and out[0]["collider"] == d, "Low: a round far from the camera is one ray, on its target")
			check(near.is_empty(), "a round near the camera still flies")
		else:
			check(out.is_empty(), "High: every round flies")
		pool.queue_free()
		d.queue_free()


func test_no_tunnelling_through_a_thin_limb() -> void:
	var pool := _pool()
	var d := _box(Vector3(0, 1, -40), 0.045, 0.3, 1, HitRegions.ARM)
	await physics_frame
	var out := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -40))
	pool.step(0.5)   # a whole 150 m in one step: the sweep still sees a 9 cm forearm
	check(out.size() == 1 and out[0]["collider"] == d, "a swept round cannot skip a thin capsule on a long step")
	check(is_equal_approx(out[0]["distance"], 40.0 - 0.045) or absf(out[0]["distance"] - 39.955) < 0.05,
		"hit at the near face (%.3f)" % out[0]["distance"])


func test_elbow_past_the_wall_gets_shot() -> void:
	var pool := _pool()
	_wall(Vector3(2, 2, 0.4), Vector3(0, 1, -20))          # wall spanning x -1..1
	var torso := _box(Vector3(0, 1, -21), 0.2, 1.0)         # hidden behind it
	var elbow := _box(Vector3(1.12, 1.2, -21), 0.06, 0.3, 1, HitRegions.ARM)   # sticking out past the edge
	await physics_frame
	var at_torso := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -21))
	var at_elbow := _shot(pool, Vector3(1.12, 1.2, 0), Vector3(1.12, 1.2, -21))
	_fly(pool, 1.0 / 30.0, 10)
	check(at_torso.size() == 1 and at_torso[0]["collider"] != torso, "the wall stops the round at the torso")
	check(at_elbow.size() == 1 and at_elbow[0]["collider"] == elbow, "the exposed elbow is hit")
	check(is_equal_approx(elbow.mult(), HitRegions.mult(HitRegions.ARM)), "an arm hit carries the limb multiplier")


func test_hedge_lets_a_round_through_a_wall_does_not() -> void:
	var pool := _pool()
	_wall(Vector3(4, 2, 0.6), Vector3(0, 1, -10), CombatMaterial.FOLIAGE)
	_wall(Vector3(4, 2, 0.6), Vector3(10, 1, -10))
	var behind_hedge := _box(Vector3(0, 1, -15), 0.3, 1.8)
	var behind_wall := _box(Vector3(10, 1, -15), 0.3, 1.8)
	await physics_frame
	var a := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -15))
	var b := _shot(pool, Vector3(10, 1, 0), Vector3(10, 1, -15))
	_fly(pool, 1.0 / 30.0, 10)
	check(a.size() == 1 and a[0]["collider"] == behind_hedge, "through the hedge to the man behind it")
	check(a.size() == 1 and a[0]["penetrated"] == 1 and is_equal_approx(a[0]["share"], 0.75),
		"one soft layer passed, 75% of the round left")
	check(a.size() == 1 and (a[0]["passed"] as PackedVector3Array).size() == 1, "where it went in is kept")
	check(b.size() == 1 and b[0]["collider"] != behind_wall and b[0]["penetrated"] == 0, "the wall stops it")


func test_teammate_is_a_friendly_hit() -> void:
	var pool := _pool()
	var mate := _box(Vector3(0, 1, -10), 0.3, 1.8, 0)
	var foe := _box(Vector3(0, 1, -20), 0.3, 1.8, 1)
	await physics_frame
	var out := _shot(pool, Vector3(0, 1, 0), Vector3(0, 1, -20), 0)
	_fly(pool, 1.0 / 30.0, 10)
	check(out.size() == 1 and out[0]["collider"] == mate and out[0]["friendly"], "a teammate in the way takes it")
	check(foe.hits == 0, "the man behind him is not hit")


func test_exclude_and_miss() -> void:
	var pool := _pool()
	var me := _box(Vector3(0, 1, 0), 0.3, 1.8, 0)
	await physics_frame
	var out: Array = []
	pool.spawn(Vector3(0, 1, 0), Vector3(0, 0, -1), 300.0, 50.0, CombatLayers.ROUND_MASK, [me.get_rid()] as Array[RID],
		0, func(r: Dictionary) -> void: out.append(r))
	_fly(pool, 0.1, 5)
	check(out.size() == 1 and not out[0]["hit"], "out of range with nothing hit: a miss")
	check(out.size() == 1 and absf(out[0]["distance"] - 50.0) < 0.01, "it flew its full range")


func test_weapon_projectile_mode_lands_late() -> void:
	var pool := _pool()
	var target := _box(Vector3(0, 1.5, -30), 0.4, 2.0, 1)
	var shooter := _keep(Node3D.new()) as Node3D
	var w := FpsWeapon.new()
	shooter.add_child(w)
	w.shooter = shooter
	w.apply_stats({})
	w.equip(&"rifle")
	w.seed_rng(7)
	w.projectiles = pool
	w.team = 0
	w.aim_source = func() -> Transform3D: return Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))
	var landed: Array = []
	w.landed.connect(func(r: Dictionary) -> void: landed.append(r))
	await physics_frame
	var res := w.try_fire()
	check(res["fired"] and res.get("pending", false) and not res["hit"], "the trigger result does not know yet")
	check(target.hits == 0, "no damage at trigger time")
	_fly(pool, 1.0 / 30.0, 10)
	check(landed.size() == 1 and landed[0]["hit"] and landed[0]["target"] == target, "the round lands on him")
	check(landed.size() == 1 and landed[0].get("origin", Vector3.INF) == Vector3(0, 1.5, 0),
		"it says where it came from (near misses rattle whoever it passed)")
	check(target.hits == 1 and target.taken > 0.0, "and the damage is dealt then (%.1f)" % target.taken)


func test_round_leaves_the_barrel_not_the_crosshair() -> void:
	var pool := _pool()
	var wall := _wall(Vector3(4, 1.0, 0.4), Vector3(0, 0.5, -2))   # waist-high cover, top at 1.0 m, 2 m in front of him
	var target := _box(Vector3(0, 1.5, -30), 0.4, 2.0, 1)
	var shooter := _keep(Node3D.new()) as Node3D
	var w := FpsWeapon.new()
	shooter.add_child(w)
	w.shooter = shooter
	w.apply_stats({})
	w.equip(&"rifle")
	w.spread_mult_hook = func(_d: float, _t: Node) -> float: return 0.0
	w.projectiles = pool
	w.collision_mask = CombatLayers.ROUND_MASK
	w.team = 0
	var eye := Vector3(0, 1.5, 0)   # the crosshair line clears the cover
	w.aim_source = func() -> Transform3D: return Transform3D(Basis.looking_at(Vector3(0, 1.5, -30) - eye), eye)
	var landed: Array = []
	w.landed.connect(func(r: Dictionary) -> void: landed.append(r))
	await physics_frame
	w.try_fire()
	_fly(pool, 1.0 / 30.0, 10)
	check(landed.size() == 1 and landed[0]["target"] == target, "no muzzle: the crosshair line reaches him")
	w.muzzle_source = func() -> Vector3: return Vector3(0, 0.7, -0.5)   # but the barrel is below the cover's top
	landed.clear()
	w._cooldown = 0.0
	w.try_fire()
	_fly(pool, 1.0 / 30.0, 10)
	check(landed.size() == 1 and landed[0]["collider"] == wall, "from the barrel the cover takes the round")
	check(landed.size() == 1 and landed[0].get("origin", Vector3.INF) == Vector3(0, 0.7, -0.5), "it left the muzzle")
	check(target.hits == 1, "he was only hit the first time")


## A rifle (team `team`) at origin `from` that fires one live round at `at` into `pool`; returns where it landed.
func _rifle_at(pool: BulletPool, from: Vector3, at: Vector3, team: int) -> Array:
	var shooter := _keep(Node3D.new()) as Node3D
	var w := FpsWeapon.new()
	shooter.add_child(w)
	w.shooter = shooter
	w.apply_stats({})
	w.equip(&"rifle")
	w.spread_mult_hook = func(_d: float, _t: Node) -> float: return 0.0
	w.projectiles = pool
	w.collision_mask = CombatLayers.ROUND_MASK
	w.team = team
	w.aim_source = func() -> Transform3D: return Transform3D(Basis.looking_at(at - from), from)
	var landed: Array = []
	w.landed.connect(func(r: Dictionary) -> void: landed.append(r))
	w.try_fire()
	return landed


func _career_player(at: Vector3) -> FpsPlayer:
	var p := FpsPlayer.new()
	p.capture_mouse = false
	p.position = at
	_keep(p)
	return p


func test_exposed_elbow_takes_an_arm_hit_and_a_wound() -> void:
	var pool := _pool()
	var p := _career_player(Vector3(0, 0, -20))
	await physics_frame
	await physics_frame
	var arm := p.body.rig.aim_point(HitRegions.ARM)
	check(arm.is_finite(), "his rig has an arm box")
	var hp := p.health
	# His posed rig holds the rifle, so the arm hangs beside the chest: shoot it from its own side.
	var out := Vector3(arm.x - p.global_position.x, 0.0, arm.z - p.global_position.z)
	out = out.normalized() if out.length() > 0.01 else Vector3.RIGHT
	var landed := _rifle_at(pool, arm + out * 1.5, arm, 1)
	_fly(pool, 1.0 / 30.0, 10)
	check(landed.size() == 1 and landed[0].get("region", &"") == HitRegions.ARM and landed[0]["target"] == p,
		"the round lands on his arm and the result names him (%s)" % [landed])
	var full := FpsWeapon.final_damage(FpsWeaponDefs.get_def(&"rifle"), 1.5, false)
	check(p.health < hp and hp - p.health < full * FpsRatings.DAMAGE_MULT * 0.75,
		"an arm hit does limb damage (%.1f of %.1f)" % [hp - p.health, full * FpsRatings.DAMAGE_MULT])
	check(p.wounds.arm > 0.0 and p.wounds.leg == 0.0, "and leaves an arm wound")
	await physics_frame
	check(p.weapon.wound_sway > 1.0 and p.weapon.wound_recoil > 1.0, "the wound sways and kicks his rifle")


func test_teammate_stops_the_round_without_damage() -> void:
	var pool := _pool()
	var p := _career_player(Vector3(0, 0, -15))
	await physics_frame
	await physics_frame
	var chest := p.body.rig.aim_point(HitRegions.CHEST)
	var hp := p.health
	var landed := _rifle_at(pool, chest + Vector3(0, 0, 1.5), chest, p.team_id)
	_fly(pool, 1.0 / 30.0, 10)
	check(landed.size() == 1 and landed[0]["hit"] and landed[0]["friendly"], "the round stops on the teammate")
	check(is_equal_approx(p.health, hp) and not p.wounds.any(), "and he takes no damage")


func test_wound_effects_by_region() -> void:
	var w := FpsWounds.new()
	w.hit(HitRegions.LEG, 50.0)
	check(w.speed_mult() < 1.0 and w.arm == 0.0 and w.head == 0.0, "a leg wound slows him only")
	w.hit(HitRegions.HEAD, 5.0)
	check(w.head >= 0.4, "any head hit shakes his aim")
	var e := FpsWounds.effects(0.0, 1.0, 1.0)
	check(e["sway"] > 1.0 and e["recoil"] > 1.0 and e["shake"] > 0.0 and is_equal_approx(e["speed"], 1.0),
		"an arm wound sways and kicks, a head wound shakes")
	w.tick(10.0)
	check(w.head == 0.0 and w.leg > 0.0, "the head shake clears; the leg wound stays until he respawns")
	w.reset()
	check(not w.any(), "a respawn heals him")


func test_visual_is_eight_triangles() -> void:
	var pool := _pool().with_visual()
	var mesh := pool.visual.multimesh.mesh
	var arr: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx = arr[Mesh.ARRAY_INDEX]
	var tris: int = (idx as PackedInt32Array).size() / 3 if idx != null else verts.size() / 3
	check(tris == 8, "the slug is 8 triangles (%d)" % tris)
	_shot(pool, Vector3.ZERO, Vector3(0, 0, -100))
	pool.step(0.01)
	check(pool.visual.multimesh.visible_instance_count == 1, "one live round drawn")
	pool.clear()
	check(pool.visual.multimesh.visible_instance_count == 0, "clear() drops them all")


func _rated(comp: float, grouping: float, sway := 50.0, tough := 50.0) -> Dictionary:
	return {Stats.COMPOSURE: comp, Stats.GROUPING: grouping, Stats.SWAY: sway, Stats.TOUGHNESS: tough}


func test_fire_policy_from_ratings_and_range() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var avg := _rated(50.0, 50.0)
	check(Shooter.policy(avg, 8.0, 0.0, rng)["mode"] == Shooter.AUTO, "close: full auto")
	var mid := Shooter.policy(avg, 22.0, 0.0, rng)
	check(mid["mode"] == Shooter.BURST and int(mid["rounds"]) >= 3 and int(mid["rounds"]) <= 5 and float(mid["rest"]) > 0.0,
		"mid range: a 3-5 round burst, then a pause (%s)" % [mid])
	check(Shooter.policy(avg, 50.0, 0.0, rng)["mode"] == Shooter.TAP, "long range: taps")
	check(Shooter.policy(_rated(95.0, 95.0), 22.0, 0.0, rng)["mode"] == Shooter.TAP, "calm and tight grouping: taps at mid range")
	check(Shooter.policy(_rated(10.0, 50.0), 22.0, 0.0, rng)["mode"] == Shooter.AUTO, "low composure sprays")
	check(Shooter.policy(avg, 50.0, Shooter.PANIC, rng)["mode"] == Shooter.AUTO, "panicked: sprays even at range")
	var sloppy := Shooter.policy(_rated(50.0, 5.0, 5.0), 22.0, 0.0, rng)
	var tight := Shooter.policy(_rated(50.0, 70.0, 95.0), 22.0, 0.0, rng)
	check(int(sloppy["rounds"]) < int(tight["rounds"]), "better control holds longer bursts (%d < %d)" % [sloppy["rounds"], tight["rounds"]])


func test_composure_pressure_builds_resists_and_ebbs() -> void:
	var cool := _rated(95.0, 50.0, 50.0, 95.0)
	var shaky := _rated(5.0, 50.0, 50.0, 5.0)
	check(Shooter.near_amount(0.2) > Shooter.near_amount(1.2) and Shooter.near_amount(1.2) > 0.0
		and Shooter.near_amount(Shooter.NEAR_MISS_M) == 0.0, "a near miss rattles, closer more, none past 1.5 m")
	check(Shooter.add_pressure(0.0, 0.5, shaky) > Shooter.add_pressure(0.0, 0.5, cool), "Composure and Toughness resist it")
	check(Shooter.add_pressure(1.4, 1.0, shaky) == Shooter.MAX_PRESSURE, "capped")
	check(Shooter.decay(0.5, 0.25, cool) < Shooter.decay(0.5, 0.25, shaky) and Shooter.decay(0.1, 5.0, shaky) == 0.0,
		"it ebbs, faster for a calm man")
	check(Shooter.cone_mult(1.0, shaky) > Shooter.cone_mult(0.0, shaky), "pressure widens the cone")
	check(Shooter.duck_chance(0.0, shaky) == 0.0 and Shooter.duck_chance(1.5, shaky) > Shooter.duck_chance(1.5, cool),
		"calm, nobody ducks; rattled, the shaky man ducks more")
	var w := FpsWeapon.new()
	w.apply_stats(shaky)
	w.suppress(0.5)
	var w2 := FpsWeapon.new()
	w2.apply_stats(cool)
	w2.suppress(0.5)
	check(w.suppression > w2.suppression, "his rifle's meter is the same pressure (%.2f > %.2f)" % [w.suppression, w2.suppression])
	w.free()
	w2.free()


func test_recoil_walk_climbs_by_sway() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bad := Vector2.ZERO
	var good := Vector2.ZERO
	for _i in 5:
		bad = Shooter.recoil_step(bad, _rated(50.0, 50.0, 5.0), rng)
		good = Shooter.recoil_step(good, _rated(50.0, 50.0, 95.0), rng)
	check(bad.y > 0.0 and good.y > 0.0, "every round climbs")
	check(bad.y > good.y, "poor Sway walks further up (%.4f > %.4f)" % [bad.y, good.y])
	var dir := Shooter.walk_dir(Vector3.FORWARD, Vector2(0.0, 0.02))
	check(dir.y > 0.0 and is_equal_approx(dir.length(), 1.0), "the walk turns the round up")


## Every rating the live AI cone reads tightens it monotonically (the engine's hit chance sets the rest).
func test_live_cone_tightens_with_each_rating() -> void:
	var lo := Stats.make_uniform(15)
	var mid := Stats.make_uniform(60)
	var hi := Stats.make_uniform(99)
	var rows := [
		["Accuracy (short)", func(s: Dictionary) -> float: return Shooter.aim_mult(s, 8.0)],
		["Accuracy (medium)", func(s: Dictionary) -> float: return Shooter.aim_mult(s, 25.0)],
		["Accuracy (long)", func(s: Dictionary) -> float: return Shooter.aim_mult(s, 60.0)],
		["Grouping into a string", func(s: Dictionary) -> float: return Shooter.follow_mult(s, 1.0)],
		["Sway on the move", func(s: Dictionary) -> float: return Shooter.move_fire_mult(s, 1.0)],
		["Toughness when hurt", func(s: Dictionary) -> float: return Shooter.wound_mult(s, 0.3)],
	]
	for r: Array in rows:
		var f: Callable = r[1]
		check(f.call(lo) > f.call(mid) and f.call(mid) > f.call(hi), "%s: %.2f > %.2f > %.2f" % [r[0], f.call(lo),
			f.call(mid), f.call(hi)])
	check(Shooter.follow_mult(lo, 0.0) == 1.0 and Shooter.move_fire_mult(lo, 0.0) == 1.0 and Shooter.wound_mult(lo, 1.0) == 1.0,
		"the first round, standing, unhurt: no change")
	check(Shooter.track_mult(hi, 1.0) > Shooter.track_mult(lo, 1.0) and Shooter.track_mult(hi, 0.0) == 1.0,
		"an agile mover is harder to track; a still one is not")
	check(Shooter.head_aim_chance(hi, 20.0) > Shooter.head_aim_chance(mid, 20.0) and Shooter.head_aim_chance(lo, 20.0) == 0.0
		and Shooter.head_aim_chance(hi, 60.0) < Shooter.head_aim_chance(hi, 20.0), "marksmen go for the head, less at long range")
	check(Shooter.limp_rate(hi) > Shooter.limp_rate(lo), "a sound body (Injury) keeps more pace on a leg wound")
	var packed := [4.0, 6.0]
	check(Shooter.team_mult(hi, packed) < 1.0 and Shooter.team_mult(lo, packed) > 1.0 and Shooter.team_mult(hi, []) == 1.0,
		"Teamwork tightens the cone with friends close (%.2f), loosens it for a loner type (%.2f); alone, nothing" % [
		Shooter.team_mult(hi, packed), Shooter.team_mult(lo, packed)])
	var mix := lo.duplicate()
	mix[Stats.SHORT_ACC] = 99
	check(absf(Shooter.aim_mult(mix, 14.9) - Shooter.aim_mult(mix, 15.1)) < 0.02
		and Shooter.aim_mult(mix, 5.0) < Shooter.aim_mult(mix, 30.0), "the range bands blend at the edge (no step)")
	var c := MatchEngine.Combatant.new()
	c._stats = lo
	CombatReactions.wound(c, HitRegions.LEG)
	var c2 := MatchEngine.Combatant.new()
	c2._stats = hi
	CombatReactions.wound(c2, HitRegions.LEG)
	check(c.limp < c2.limp and is_equal_approx(c.limp, Shooter.limp_rate(lo)), "the limp is his Injury's (%.2f < %.2f)" % [
		c.limp, c2.limp])


## Live fire's movement: Speed is his walk and, more, his sprint, Agility how soon he is back to full pace after a start or a reversal.
func test_live_pace_speed_sprints_agility_recovers() -> void:
	var sprint := []
	var regain := []
	for r in [15, 50, 99]:
		var c := MatchEngine.Combatant.new()
		c._stats = Stats.make_uniform(r)
		sprint.append([LivePace.walk_rate(c), LivePace.walk_rate(c) * LivePace.sprint_mult(c)])
		var lp := LivePace.new()
		var paces := []
		for t in 4:
			paces.append(lp.agile(c, Vector2.RIGHT, t))
		paces.append(lp.agile(c, Vector2.LEFT, 4))   # a reversal
		var total := 0.0
		for t in range(5, 9):
			total += lp.agile(c, Vector2.LEFT, t)
		check(paces[0] < 0.5 and paces[3] > paces[0] and paces[4] < paces[3], "Agility %d: a start and a reversal cost pace (%s)" % [
			r, paces])
		regain.append(total)
	for i in 2:
		check(sprint[i][0] < sprint[i + 1][0] and sprint[i][1] < sprint[i + 1][1], "a faster man walks and sprints faster (%s)" % [sprint])
	check(sprint[2][1] - sprint[0][1] > 2.0 * (sprint[2][0] - sprint[0][0]), "Speed shows most in the sprint (%s)" % [sprint])
	check(regain[0] < regain[1] and regain[1] < regain[2], "an agile man is back to pace sooner after a turn (%s)" % [regain])
	var actor := SoldierActor.new()
	actor.set_action_ratings(Stats.make_uniform(15))
	var slow := [actor.flinch, actor._quickness]
	actor.set_action_ratings(Stats.make_uniform(99))
	check(actor.flinch < slow[0] and actor._quickness > slow[1], "Toughness shortens his flinch, Agility quickens his crouch")
	actor.free()


func test_live_strength_is_a_health_pool() -> void:
	var cost := []
	for r in [15, 99]:
		var c := MatchEngine.Combatant.new()
		c._stats = Stats.make_uniform(r)
		cost.append(LivePace.hp_cost(c, 16.8))
		c.hp = 100.0
		check(is_equal_approx(LivePace.shown_hp(c), 200.0 + r), "Strength %d: %d health" % [r, 200 + r])
	var hits := [ceili(100.0 / cost[0]), ceili(100.0 / cost[1])]
	check(cost[1] < cost[0] and hits[1] - hits[0] <= 2 and hits[1] > hits[0],
		"a strong man takes a hit or two more, not twice as many (%s chest hits)" % [hits])

func test_aim_point_is_what_he_can_see() -> void:
	_wall(Vector3(2, 2, 0.4), Vector3(0, 1, -20))
	var torso := _box(Vector3(0, 1, -21), 0.2, 1.0)
	var elbow := _box(Vector3(1.12, 1.2, -21), 0.06, 0.3, 1, HitRegions.ARM)
	_box(Vector3(3, 1, -10), 0.25, 1.8, 0)   # a teammate between him and the next man
	var foe := _box(Vector3(3, 1, -21), 0.25, 1.8)
	await physics_frame
	var space := root.get_world_3d().direct_space_state
	var mask := CombatLayers.ROUND_MASK
	var from := Vector3(0.6, 1.1, 0)
	var me_tgt := func(c: Object) -> bool: return c == torso or c == elbow
	var no_ally := func(c: Object) -> bool: return c is CombatHitbox and (c as CombatHitbox).team == 0
	var got := Shooter.pick_point(space, from, [torso.global_position, elbow.global_position], mask, [] as Array[RID],
		me_tgt, no_ally)
	check(got["clear"] and int(got["index"]) == 1, "the chest is behind the wall: he shoots the elbow (%s)" % [got])
	var blocked := Shooter.pick_point(space, Vector3(3, 1, 0), [foe.global_position], mask, [] as Array[RID],
		func(c: Object) -> bool: return c == foe, no_ally)
	check(blocked["ally"] and not blocked["clear"], "a teammate in the line: hold fire")
	var hidden := Shooter.pick_point(space, Vector3(0, 1, 0), [torso.global_position], mask, [] as Array[RID],
		func(c: Object) -> bool: return c == torso, no_ally)
	check(not hidden["clear"] and not hidden["ally"] and hidden["point"] == torso.global_position,
		"nothing in sight: the chest anyway (the wall takes it)")
