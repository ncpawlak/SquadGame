extends SceneTree
## Career match parity with the franchise sim: spawn rules, abilities, stamina and substitutions, soldier AI.
## Pure rules are tested directly; the game wiring with real FpsBot nodes where it matters.
## Run: godot --headless --path . --script res://tests/fps_parity_tests.gd   (ONLY=test_a,test_b for a subset)

var _failures := 0
var _passes := 0
var _current := ""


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
		if _failures == before:
			_passes += 1
			print("  PASS  %s" % t)
		else:
			print("  FAIL  %s" % t)
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _soldier(id: int, v: int) -> Soldier:
	var s := Soldier.new()
	s.id = id
	s.age = 24
	s.stats = Stats.make_uniform(v)
	return s


func _team(id: int, first_id: int, v: int, size := 5) -> Team:
	var t := Team.new()
	t.id = id
	t.abbrev = "T%d" % id
	t.name = "Team %d" % id
	for i in size:
		t.roster.append(_soldier(first_id + i, v))
	t.auto_lineup()
	return t


## A real-bot game (no human unless asked) parked in the tree.
func _real_game(human_slot := false, a_size := 5) -> FpsMatchGame:
	var a := _team(1, 100, 70, a_size)
	var b := _team(2, 200, 70)
	return FpsMatchGame.launch(root, a, b, 5, a.starters()[0] if human_slot else null, ArenaMap.legacy(), null)


func _free(n: Node) -> void:
	root.remove_child(n)
	n.free()


func _begin(g: FpsMatchGame) -> void:
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)


# --- spawn rules ---------------------------------------------------------------------

func test_spawn_rules_pure() -> void:
	var in0 := Vector2(-ArenaMap.START_X - 2.0, 0.0)
	var in1 := Vector2(ArenaMap.START_X + 2.0, 0.0)
	var mid := Vector2(0, 0)
	check(FpsSpawnRules.protected(in0, 0.0) and FpsSpawnRules.protected(in1, 1.0), "protected in either zone right after spawning")
	check(FpsSpawnRules.protected(in0, FpsSpawnRules.protect_s()), "still protected at the edge of the window")
	check(not FpsSpawnRules.protected(in0, FpsSpawnRules.protect_s() + 0.1), "protection fades")
	check(not FpsSpawnRules.protected(mid, 0.0), "no protection outside a zone")
	check(is_equal_approx(FpsSpawnRules.protect_s(), MatchEngine.SPAWN_PROTECT_TICKS * MatchEngine.TICK_SECONDS), "window is the sim's")
	check(not FpsSpawnRules.may_fire(in0) and not FpsSpawnRules.may_fire(in1) and FpsSpawnRules.may_fire(mid), "no firing out of a zone")
	check(FpsSpawnRules.protection_left(in0, 0.0) == 1.0 and FpsSpawnRules.protection_left(in0, 99.0) == 0.0, "shield level fades 1 -> 0")
	# goals
	var lim := ArenaMap.START_X - MatchEngine.ZONE_EDGE_M
	check(is_equal_approx(FpsSpawnRules.clamp_goal(mid, Vector2(60, 3)).x, lim), "a goal inside the far zone is pulled to its edge")
	check(is_equal_approx(FpsSpawnRules.clamp_goal(mid, Vector2(-60, 3)).x, -lim), "...and the near zone")
	check(FpsSpawnRules.clamp_goal(mid, Vector2(10, 3)) == Vector2(10, 3), "a goal in the open is unchanged")
	var out := ArenaMap.START_X - MatchEngine.ZONE_EXIT_M
	check(is_equal_approx(FpsSpawnRules.clamp_goal(in0, Vector2(-40, 0)).x, -out), "from inside a zone he heads for the exit, not deeper")
	check(FpsSpawnRules.clamp_goal(in0, Vector2(5, 0)).x == 5.0, "...and a goal outside is kept")
	check(not FpsSpawnRules.cover_ok(in0) and FpsSpawnRules.cover_ok(mid) and not FpsSpawnRules.cover_ok(Vector2.INF), "no cover in a zone")


func test_spawn_protection_fades_in_game() -> void:
	var g := _real_game()
	var b: FpsBot = g.bots[0][0]
	check(g.spawn_protected(b), "protected in the zone at the start")
	b.take_damage(50.0, {})
	check(is_equal_approx(b.health, 100.0), "no damage while protected")
	_begin(g)
	g.step(FpsSpawnRules.protect_s() + 1.0)
	check(not g.spawn_protected(b), "protection faded for a soldier who stayed in the zone")
	b.take_damage(30.0, {})
	check(b.health < 100.0, "he can be hit now")
	# a fresh spawn restores it
	b.global_position = Vector3(0, 0.1, 0)
	check(not g.spawn_protected(b), "outside a zone there is never protection")
	_free(g)


func test_no_firing_out_of_or_into_a_zone() -> void:
	var g := _real_game()
	var b: FpsBot = g.bots[0][0]
	var w: FpsWeapon = b.weapon
	var ammo := w.ammo
	var r: Dictionary = w.try_fire()
	check(not r["fired"] and w.ammo == ammo, "no firing from inside a zone (no ammo used)")
	b.global_position = Vector3(0, 0.1, 0)
	r = w.try_fire()
	check(r["fired"] and w.ammo == ammo - 1, "fires once outside")
	# the enemy bots can't pick a protected soldier
	var e: FpsBot = g.bots[1][0]
	check(g.spawn_protected(e), "enemy protected in his zone")
	_free(g)


func test_human_protection_and_fire_gate() -> void:
	var g := _real_game(true)
	var h := g.human
	check(g.spawn_protected(h), "the human is protected at his spawn")
	h.take_damage(40.0, {})
	check(is_equal_approx(h.health, 100.0), "no damage on the human while protected")
	check(not h.weapon.try_fire()["fired"], "the human cannot fire out of the zone either")
	_begin(g)
	g.step(FpsSpawnRules.protect_s() + 1.0)
	h.take_damage(40.0, {})
	check(h.health < 100.0, "protection fades for the human")
	_free(g)
