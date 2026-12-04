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


# --- abilities -----------------------------------------------------------------------

func _tiers(ids: Array, tier := Abilities.GOLD) -> Dictionary:
	var d := {}
	for id in ids:
		d[id] = tier
	return d


func _give(s: Soldier, id: StringName, tier := Abilities.GOLD) -> void:
	s.abilities = [{"id": id, "tier": tier, "year": 2026}]


func test_ability_hit_mult_always_and_situational() -> void:
	check(is_equal_approx(FpsAbilityFx.hit_mult({}), 1.0), "nobody has abilities: exactly 1")
	var fw := _tiers([&"frontline_warrior"])
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": fw, "band": &"short"}), 1.0 + Abilities.POWER[3]), "Frontline Warrior at short range")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": fw, "band": &"medium"}), 1.0 + Abilities.POWER[3]), "...and medium")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": fw, "band": &"long"}), 1.0), "...but not at long range")
	var mk := _tiers([&"marksman"], Abilities.SILVER)
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": mk, "band": &"long"}), 1.0 + Abilities.POWER[2]), "Marksman at long range, by tier")
	# situational: only while the situation holds
	var op := _tiers([&"opening_strike"])
	check(FpsAbilityFx.hit_mult({"shooter": op, "since_spawn_s": 2.0}) > 1.0, "Opening Strike early in a life")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": op, "since_spawn_s": FpsAbilityFx.opening_s() + 1.0}), 1.0), "...gone later")
	var cl := _tiers([&"clutch"])
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": cl, "outnumbered": true}), 1.0 + Abilities.POWER[3] * 1.5), "Clutch outnumbered")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": cl, "outnumbered": false}), 1.0), "...not otherwise")
	var cr := _tiers([&"closer"])
	check(FpsAbilityFx.hit_mult({"shooter": cr, "late": true}) > 1.0 and FpsAbilityFx.hit_mult({"shooter": cr}) == 1.0, "Closer only late")
	var kh := _tiers([&"king_of_the_hill", &"hill_breaker", &"retaker"])
	check(FpsAbilityFx.hit_mult({"shooter": kh, "koth": true, "on_point": true}) > 1.0, "King of the Hill on the point")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": kh, "koth": false, "on_point": true}), 1.0), "...only in KOTH")
	check(FpsAbilityFx.hit_mult({"shooter": kh, "koth": true, "goes_point": true, "target_on_point": true}) > 1.0, "Hill Breaker vs the point")
	check(FpsAbilityFx.hit_mult({"shooter": kh, "koth": true, "since_hill_lost_s": 3.0}) > 1.0, "Retaker right after the loss")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": kh, "koth": true, "since_hill_lost_s": 99.0}), 1.0), "...and not later")
	var gs := _tiers([&"gunslinger"])
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": gs, "fresh": true}), 1.0 + Abilities.POWER[3] * 1.5), "Gunslinger first burst")
	var tm := _tiers([&"crossfire_partner", &"guardian_angel", &"flanker"])
	check(FpsAbilityFx.hit_mult({"shooter": tm, "backed": true}) > 1.0 and FpsAbilityFx.hit_mult({"shooter": tm, "saves": true}) > 1.0, "crossfire and guardian angel")
	check(FpsAbilityFx.hit_mult({"shooter": tm, "flanked": true}) > 1.0, "Flanker once flanking")
	# Field General: a squadmate tier counts for the whole squad, at 0.4 weight
	check(is_equal_approx(FpsAbilityFx.hit_mult({"shooter": {}, "leader": 3}), 1.0 + Abilities.POWER[3] * 0.4), "Field General helps the squad")


func test_ability_caps_per_shot() -> void:
	var everything := _tiers([&"frontline_warrior", &"opening_strike", &"gunslinger", &"flanker", &"clutch", &"king_of_the_hill",
		&"retaker", &"closer", &"field_general", &"crossfire_partner", &"guardian_angel"])
	var ctx := {"shooter": everything, "band": &"short", "since_spawn_s": 1.0, "fresh": true, "flanked": true, "outnumbered": true,
		"koth": true, "on_point": true, "since_hill_lost_s": 1.0, "late": true, "backed": true, "saves": true}
	check(is_equal_approx(FpsAbilityFx.hit_mult(ctx), Abilities.HIT_CAP), "stacked bonuses stop at HIT_CAP (%.3f)" % FpsAbilityFx.hit_mult(ctx))
	var guards := _tiers([&"ghost", &"cover_specialist", &"sixth_sense", &"flanker"])
	var gctx := {"target": guards, "target_moving": true, "target_in_cover": true, "target_reloading": true, "flanked": true}
	check(is_equal_approx(FpsAbilityFx.hit_mult(gctx), Abilities.GUARD_CAP), "stacked cuts stop at GUARD_CAP (%.3f)" % FpsAbilityFx.hit_mult(gctx))
	var ghost := _tiers([&"ghost"])
	check(is_equal_approx(FpsAbilityFx.hit_mult({"target": ghost, "target_moving": true}), 1.0 - Abilities.GUARD[3]), "Ghost cuts hits against him moving")
	check(is_equal_approx(FpsAbilityFx.hit_mult({"target": ghost, "target_moving": false}), 1.0), "...not standing")
	check(FpsAbilityFx.spread_mult(1.3) < 1.0 and FpsAbilityFx.spread_mult(0.8) > 1.0, "a bonus tightens the cone, a cut opens it")


func test_ability_weapon_knobs() -> void:
	var qh := _tiers([&"quick_hands"])
	check(is_equal_approx(FpsAbilityFx.reload_mult(qh), 1.0 - Abilities.RELOAD_CUT[3]), "Quick Hands cuts reload time")
	var w := FpsWeapon.new()
	var base := w.reload_duration()
	w.reload_mult = FpsAbilityFx.reload_mult(qh)
	check(is_equal_approx(w.reload_duration(), base * (1.0 - Abilities.RELOAD_CUT[3])), "the weapon reloads faster")
	check(is_equal_approx(FpsAbilityFx.headshot_bonus(_tiers([&"headhunter"])), Abilities.HEADSHOT[3] * MatchEngine.BULLET_DAMAGE_SCALE), "Headhunter bonus")
	check(FpsAbilityFx.headshot_bonus({}) == 0.0, "no Headhunter, no bonus")
	# run and gun: moving aim penalty cut; marathoner: fatigue penalty cut
	w.stats = Stats.make_uniform(60)
	w.move_fraction = 1.0
	var moving := w.current_spread(20.0)
	w.move_cut = FpsAbilityFx.move_cut(_tiers([&"run_and_gun"]))
	check(w.current_spread(20.0) < moving, "Run & Gun tightens aim on the move")
	w.move_cut = 0.0
	w.move_fraction = 0.0
	w.fatigue = 0.8
	var tired := w.current_spread(20.0)
	w.fatigue_cut = FpsAbilityFx.fatigue_cut(_tiers([&"marathoner"]))
	check(w.current_spread(20.0) < tired, "Marathoner shrugs off fatigue")
	w.fatigue_cut = 0.0
	w.fatigue = 0.0
	w.match_fatigue = 0.8
	check(is_equal_approx(w.current_spread(20.0), tired), "match fatigue is added to the owner fatigue")
	w.free()
	check(is_equal_approx(FpsAbilityFx.damage_taken_mult(_tiers([&"stand_fast"]), 40.0), 1.0 - Abilities.GUARD[3]), "Stand Fast below half")
	check(FpsAbilityFx.damage_taken_mult(_tiers([&"stand_fast"]), 80.0) == 1.0, "...not above")
	check(FpsAbilityFx.hold_pressure([_tiers([&"point_controller"], 1), _tiers([&"point_controller"], 3), {}]) == Abilities.POWER[3], "best Point Controller on the point")


func test_abilities_in_the_game() -> void:
	var a := _team(1, 100, 70)
	var b := _team(2, 200, 70)
	_give(a.starters()[0], &"marksman")
	_give(b.starters()[0], &"ghost")
	var g := FpsMatchGame.launch(root, a, b, 5, null, ArenaMap.legacy(), null)
	var shooter: FpsBot = g.unit_of(a.starters()[0].id)
	var plain: FpsBot = g.unit_of(a.starters()[1].id)
	var ghost: FpsBot = g.unit_of(b.starters()[0].id)
	check(not g.tiers_of(shooter).is_empty() and g.tiers_of(plain).is_empty(), "tiers read at setup")
	check(shooter.weapon.spread_mult_hook.is_valid(), "the weapon asks the game for its spread")
	var m: float = shooter.weapon.current_spread(60.0, null) / plain.weapon.current_spread(60.0, null)
	check(m < 1.0 and absf(m - FpsAbilityFx.spread_mult(1.0 + Abilities.POWER[3])) < 0.03, "Marksman has a tighter cone at 60 m (%.3f)" % m)
	var near_m: float = shooter.weapon.current_spread(10.0, null) / plain.weapon.current_spread(10.0, null)
	check(is_equal_approx(near_m, 1.0), "...and no change up close")
	# Ghost: the target cut applies while he moves
	ghost.velocity = Vector3(5, 0, 0)
	var vs_ghost: float = plain.weapon.current_spread(20.0, ghost)
	ghost.velocity = Vector3.ZERO
	var vs_still: float = plain.weapon.current_spread(20.0, ghost)
	check(vs_ghost > vs_still, "a moving Ghost is harder to hit")
	_free(g)
	# effects off: nothing changes
	Abilities.effects_enabled = false
	var g2 := FpsMatchGame.launch(root, a, b, 5, null, ArenaMap.legacy(), null)
	var s2: FpsBot = g2.unit_of(a.starters()[0].id)
	var p2: FpsBot = g2.unit_of(a.starters()[1].id)
	check(is_equal_approx(s2.weapon.current_spread(60.0, null), p2.weapon.current_spread(60.0, null)), "effects switch off = identical cones")
	Abilities.effects_enabled = true
	_free(g2)


func test_stand_fast_and_point_controller_in_the_game() -> void:
	var a := _team(1, 100, 70)
	var b := _team(2, 200, 70)
	_give(a.starters()[0], &"stand_fast")
	_give(a.starters()[1], &"point_controller")
	var g := FpsMatchGame.launch(root, a, b, 5, null, ArenaMap.legacy(), null)
	var sf: FpsBot = g.unit_of(a.starters()[0].id)
	var plain: FpsBot = g.unit_of(a.starters()[2].id)
	for u in [sf, plain]:
		u.global_position = Vector3(0, 0.1, 0)
		u.health = 40.0
		u.take_damage(10.0, {})
	check(sf.health > plain.health, "Stand Fast takes less damage below half (%.1f vs %.1f)" % [sf.health, plain.health])
	# Point Controller banks hold time faster
	g.mode = MatchEngine.MODE_KOTH
	g.phase = FpsMatchGame.Phase.PLAY
	var pc: FpsBot = g.unit_of(a.starters()[1].id)
	pc.global_position = Vector3(0, 0.1, 0)
	g._score_hill(10.0)
	var with_pc: float = g.game_scores[0]
	g.game_scores = [0.0, 0.0]
	g.hill_holder = -1
	pc.global_position = g.arena.spawn_point(0, a.scheme, g._slot(pc))
	plain.global_position = Vector3(0, 0.1, 0)
	g._score_hill(10.0)
	check(with_pc > g.game_scores[0] and is_equal_approx(with_pc, 10.0 * (1.0 + Abilities.POWER[3])), "Point Controller banks %.1f s for 10 s on the point (plain %.1f)" % [with_pc, g.game_scores[0]])
	_free(g)
