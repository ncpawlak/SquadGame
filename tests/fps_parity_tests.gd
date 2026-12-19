extends SceneTree
## Career match parity with the franchise sim: spawn rules, abilities, stamina and substitutions, soldier AI.
## Pure rules are tested directly; the game wiring with real FpsBot nodes where it matters.
## Run: godot --headless --path . --script res://tests/fps_parity_tests.gd   (ONLY=test_a,test_b for a subset)

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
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
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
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
	check(is_equal_approx(b.health, b.max_health), "no damage while protected")
	_begin(g)
	g.step(FpsSpawnRules.protect_s() + 1.0)
	check(not g.spawn_protected(b), "protection faded for a soldier who stayed in the zone")
	b.take_damage(30.0, {})
	check(b.health < b.max_health, "he can be hit now")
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
	check(is_equal_approx(h.health, h.max_health), "no damage on the human while protected")
	check(not h.weapon.try_fire()["fired"], "the human cannot fire out of the zone either")
	_begin(g)
	g.step(FpsSpawnRules.protect_s() + 1.0)
	h.take_damage(40.0, {})
	check(h.health < h.max_health, "protection fades for the human")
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


# --- stamina and substitutions -------------------------------------------------------

## A bot-shaped node that does nothing, so a test drives positions, damage and kills by hand.
class StubUnit:
	extends Node3D
	signal died(source)
	signal damaged(amount, source)
	var soldier: Soldier
	var team_id := 0
	var alive := true
	var health := 100.0
	var world: Object = null
	var slot: StringName = &""
	var rng := RandomNumberGenerator.new()
	var sprinting := false
	var pace_mult := 1.0
	var sprint_locked := false

	func setup(s: Soldier, t: int, _role = 0) -> void:
		soldier = s
		team_id = t

	func respawn(at: Vector3) -> void:
		alive = true
		health = 100.0
		global_position = at

	func take_damage(amount: float, hit: Dictionary = {}) -> void:
		if not alive:
			return
		health -= amount
		damaged.emit(amount, hit.get("source"))
		if health <= 0.0:
			alive = false
			died.emit(hit.get("source"))


## Ten-man teams (five on the bench), every rating `v`.
func _stub_game(a_size := 10, human_slot := false) -> FpsMatchGame:
	var a := _team(1, 100, 60, a_size)
	var b := _team(2, 200, 60, 10)
	var g := FpsMatchGame.new()
	g.bot_factory = func() -> Node3D: return StubUnit.new()
	root.add_child(g)
	g.setup(a, b, 7, a.starters()[0] if human_slot else null, ArenaMap.legacy(), null)
	return g


func _alive_of(g: FpsMatchGame, team: int) -> Node3D:
	for u in g.squad(team):
		if not g._down.has(u.soldier.id) and u.alive:
			return u
	return null


func _kill_one(g: FpsMatchGame, kt: int) -> void:
	var victim: Node3D = _alive_of(g, 1 - kt)
	if victim == null:
		g.step(FpsMatchRules.RESPAWN_S + 0.1)
		victim = _alive_of(g, 1 - kt)
	var killer: Node3D = _alive_of(g, kt)
	victim.take_damage(999.0, {"source": killer})
	g.step(0.0)


func _win_tdm(g: FpsMatchGame, kt: int) -> void:
	var guard := 0
	while g.phase == FpsMatchGame.Phase.PLAY and g.mode == MatchEngine.MODE_TDM and guard < 400:
		_kill_one(g, kt)
		guard += 1


func test_stamina_pure_costs_match_the_sim() -> void:
	var walk := FpsStamina.move_cost(60.0, MatchEngine.TICK_SECONDS, false)
	var sprint := FpsStamina.move_cost(60.0, MatchEngine.TICK_SECONDS, true)
	check(is_equal_approx(walk, MatchEngine.ST_WALK * (1.0 - 60.0 / 110.0)), "a tick of walking costs ST_WALK x the Endurance scale")
	check(is_equal_approx(sprint / walk, MatchEngine.ST_SPRINT / MatchEngine.ST_WALK), "sprinting costs more by the sim ratio")
	check(FpsStamina.move_cost(40.0, 1.0, false) > FpsStamina.move_cost(95.0, 1.0, false), "Endurance matters: low pays more")
	check(FpsStamina.move_cost(110.0, 1.0, true) == 0.0, "no cost at the top of the scale")
	check(is_equal_approx(FpsStamina.death_cost(60.0), MatchEngine.ST_DEATH * (1.0 - 60.0 / 110.0)), "a death costs ST_DEATH scaled")
	check(FpsStamina.fire_move_cost(60.0) * MatchEngine.ROUNDS_PER_BURST > 0.0 and is_equal_approx(FpsStamina.fire_move_cost(60.0) * MatchEngine.ROUNDS_PER_BURST, MatchEngine.ST_FIRE_MOVE * (1.0 - 60.0 / 110.0)), "a burst on the move costs ST_FIRE_MOVE")
	check(is_equal_approx(FpsStamina.after_respawn(0.5), 0.5 * MatchEngine.ST_RESPAWN), "respawn relief")
	check(is_equal_approx(FpsStamina.after_round(0.5), 0.3), "Sudden Death round relief x0.6")
	check(is_equal_approx(FpsStamina.after_break(0.5, true), 0.5 * MatchEngine.ST_PLAYED_RECOVERY), "played recovery")
	check(is_equal_approx(FpsStamina.after_break(0.5, false), 0.5 * MatchEngine.ST_BENCH_RECOVERY), "bench recovers more")
	check(FpsStamina.sprint_locked(MatchEngine.ST_SPRINT_CAP) and not FpsStamina.sprint_locked(MatchEngine.ST_SPRINT_CAP - 0.01), "sprint cap")
	check(FpsStamina.pace_mult(1.0) < FpsStamina.pace_mult(0.0) and FpsStamina.pace_mult(0.0) == 1.0, "tired is slower")
	# ratings for a game: the fatigue stats shrink, the others do not
	var s := _soldier(1, 80)
	var fresh := FpsStamina.game_stats(s, 0.0)
	var tired := FpsStamina.game_stats(s, 1.0)
	check(int(fresh[Stats.SHORT_ACC]) == 80 and int(tired[Stats.SHORT_ACC]) < 80, "a spent soldier shoots worse")
	check(int(tired[Stats.STRENGTH]) == 80, "ratings fatigue does not touch stay")
	s.fatigue = 90.0
	check(int(FpsStamina.game_stats(s, 0.0)[Stats.SHORT_ACC]) < 80, "weekly fatigue lowers the match ratings too")
	Conditioning.stamina_enabled = false
	check(not FpsStamina.enabled() and int(FpsStamina.game_stats(s, 1.0)[Stats.SHORT_ACC]) == 80, "Stamina off: nobody tires")
	Conditioning.stamina_enabled = true


func test_lineup_rule_matches_the_engine() -> void:
	var a := _team(1, 100, 60, 10)
	var b := _team(2, 200, 60, 10)
	# vary the bench so the choice is not a tie, and tire two starters
	var i := 0
	for s in a.bench():
		s.stats = Stats.make_uniform(55 + i * 3)
		i += 1
	var fat := {}
	for s in a.starters():
		fat[s.id] = 0.1
	fat[a.starters()[1].id] = 0.9
	fat[a.starters()[3].id] = 0.7
	var eng := MatchEngine.new()
	eng.initial_fatigue = fat
	eng.start(a, b, 7)
	var want: Array = eng.auto_sub_plan(0)
	var lu := FpsLineups.new()
	lu.setup(a, b, MatchResult.new(), null, fat)
	lu.next_mode = MatchEngine.MODE_TDM
	var got: Array = lu.auto_sub_plan(0)
	check(want.size() == 2 and got.size() == want.size(), "both tired starters are replaced (%d vs %d)" % [want.size(), got.size()])
	var same := got.size() == want.size()
	for k in mini(got.size(), want.size()):
		same = same and got[k]["slot"] == want[k]["slot"] and got[k]["out"] == want[k]["out"] and got[k]["in"] == want[k]["in"]
	check(same, "same swaps as MatchEngine.auto_sub_plan")
	var info := lu.sub_info(0)
	check(info["floor"].size() == 5 and info["bench"].size() == 5 and info["suggested"].size() == got.size(), "sub_info has the engine shape")
	var tired_rows: Array = info["floor"].filter(func(r: Dictionary): return r["tired"])
	check(tired_rows.size() == 2, "two starters flagged tired")


func test_break_recovery_modes_and_human_lock() -> void:
	var a := _team(1, 100, 60, 10)
	var b := _team(2, 200, 60, 10)
	var res := MatchResult.new()
	res.teams = [a, b]
	var lu := FpsLineups.new()
	var human: Soldier = a.starters()[0]
	lu.setup(a, b, res, human)
	var tired_starter: Soldier = a.starters()[1]
	lu.fatigue[human.id] = 0.95
	lu.fatigue[tired_starter.id] = 0.95
	var bench0: Soldier = a.bench()[0]
	lu.fatigue[bench0.id] = 0.8
	lu.modes = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_HOLD]
	var done := lu.open_break(MatchEngine.MODE_KOTH)
	check(done and not lu.awaiting_lineup(), "auto and hold teams decide at once")
	check(is_equal_approx(lu.fatigue_of(bench0), 0.8 * MatchEngine.ST_BENCH_RECOVERY), "bench recovery")
	check(not lu.floors[0].values().has(tired_starter), "the tired starter was taken off")
	check(lu.floors[0].values().has(human) and lu.fatigue_of(human) > 0.5, "the human stays on despite his stamina")
	check(lu.floors[1].values().size() == 5 and lu.bench[1].size() == 5, "hold: the other team is unchanged")
	# manual
	var lu2 := FpsLineups.new()
	lu2.setup(a, b, res, null)
	lu2.modes = [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO]
	check(not lu2.open_break(MatchEngine.MODE_KOTH) and lu2.awaiting_team(0) and not lu2.awaiting_team(1), "a manual team waits")
	var slot: StringName = a.slot_of(a.starters()[2])
	var inc: Soldier = lu2.bench[0][0]
	check(lu2.substitute(0, slot, inc) and lu2.floors[0][slot] == inc, "a manual swap")
	check(lu2.substitute(1, slot, inc) == false, "no swapping for a team that is not waiting")
	inc.injury_weeks = 2
	check(not lu2.substitute(0, a.slot_of(a.starters()[3]), inc), "an injured soldier cannot come on")
	lu2.confirm_lineup(0)
	check(not lu2.awaiting_lineup() and lu2.ready(), "confirm releases the match")
	# Sudden Death: a rested starter returns
	var lu3 := FpsLineups.new()
	lu3.setup(a, b, res, null)
	var weak: Soldier = a.starters()[4]
	lu3.fatigue[weak.id] = 0.3
	for s in lu3.bench[0]:
		lu3.fatigue[s.id] = 0.0
	lu3.next_mode = MatchEngine.MODE_SUDDEN_DEATH
	check(not lu3.auto_sub_plan(0).is_empty(), "before Sudden Death every slot is open to a rested soldier")


func test_fatigue_accrues_with_movement_and_endurance() -> void:
	var g := _stub_game()
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)
	var u1: StubUnit = g.squad(0)[1]
	var u2: StubUnit = g.squad(0)[2]
	u1.soldier.stats = Stats.make_uniform(40)
	u2.soldier.stats = Stats.make_uniform(95)
	g._prepare_for_game(u1)
	g._prepare_for_game(u2)
	var base1 := g.lineups.fatigue_of(u1.soldier)
	for k in 20:
		u1.global_position += Vector3(1.5, 0, 0)  # 3 m/s: walking
		u2.global_position += Vector3(1.5, 0, 0)
		g.step(0.5)
	var f1 := g.lineups.fatigue_of(u1.soldier) - base1
	var f2 := g.lineups.fatigue_of(u2.soldier)
	check(f1 > 0.0 and f2 > 0.0 and f1 > f2, "walking tires, and low Endurance tires more (%.4f vs %.4f)" % [f1, f2])
	# standing is free
	var still: Node3D = g.squad(0)[3]
	var before := g.lineups.fatigue_of(still.soldier)
	g.step(5.0)
	check(is_equal_approx(g.lineups.fatigue_of(still.soldier), before), "standing still costs nothing")
	# sprinting costs more than walking
	var w: StubUnit = g.squad(1)[1]
	var s: StubUnit = g.squad(1)[2]
	w.soldier.stats = Stats.make_uniform(60)
	s.soldier.stats = Stats.make_uniform(60)
	g._prepare_for_game(w)
	g._prepare_for_game(s)
	var w0 := g.lineups.fatigue_of(w.soldier)
	var s0 := g.lineups.fatigue_of(s.soldier)
	s.sprinting = true
	for k in 10:
		w.global_position += Vector3(0, 0, 1.5)
		s.global_position += Vector3(0, 0, 1.5)
		g.step(0.5)
	check(g.lineups.fatigue_of(s.soldier) - s0 > (g.lineups.fatigue_of(w.soldier) - w0) * 2.0, "sprinting costs several times walking")
	# a death costs, the respawn gives a little back, and the effects reach the unit
	var v: StubUnit = g.squad(1)[3]
	var f_before := g.lineups.fatigue_of(v.soldier)
	_kill_one(g, 0)
	var dead_one: Node3D = null
	for x in g.squad(1):
		if g._down.has(x.soldier.id):
			dead_one = x
	check(dead_one != null and g.lineups.fatigue_of(dead_one.soldier) > 0.0, "a death costs fatigue")
	var after_death := g.lineups.fatigue_of(dead_one.soldier)
	g.step(FpsMatchRules.RESPAWN_S + 0.1)
	check(g.lineups.fatigue_of(dead_one.soldier) < after_death, "a respawn gives a little back")
	check(f_before >= 0.0 and u1.pace_mult < 1.0, "fatigue reaches the unit as a slower pace (%.3f)" % u1.pace_mult)
	_free(g)


func test_game_break_swaps_units_and_counts_minutes() -> void:
	var g := _stub_game()
	var a: Team = g.teams[0]
	var tired: Soldier = a.starters()[2]
	var tired_slot: StringName = a.slot_of(tired)
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)
	g.lineups.fatigue[tired.id] = 0.95
	var subs_seen := []
	g.lineups_changed.connect(func(t: int, s: Array): subs_seen.append([t, s]))
	_win_tdm(g, 0)
	check(g.phase == FpsMatchGame.Phase.INTERMISSION and g.game_number == 1, "game 1 over, at the break")
	check(g.result.subs.size() >= 1, "the auto rule made a substitution")
	var sb: Dictionary = g.result.subs[0]
	check(sb["out_id"] == tired.id and sb["team"] == 0 and sb["slot"] == tired_slot and sb["game"] == 2, "recorded: %s" % str(sb))
	var unit: Node3D = g.unit_of(sb["in_id"])
	check(unit != null and unit.soldier.id == sb["in_id"] and g.unit_of(tired.id) == null, "the unit now holds the substitute")
	check(not subs_seen.is_empty() and subs_seen[0][0] == 0, "lineups_changed was emitted")
	check(g.result.box.has(sb["in_id"]) and g.result.box[sb["in_id"]]["games"] == 0, "the sub has a box line, no games yet")
	check(g.result.minutes_of(tired.id) > 0.0 and g.result.minutes_of(sb["in_id"]) == 0.0, "minutes: the starter played game 1, the sub did not")
	check(g.result.game_fatigue.size() == 1 and g.result.game_fatigue[0].has(tired.id), "fatigue at the end of game 1 is logged")
	check(g.lineups.fatigue_of(tired) < 0.95 * 0.99, "he recovers on the bench")
	# play game 2 (KOTH) and let team 1 win it on the hill
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)
	check(g.mode == MatchEngine.MODE_KOTH and g.result.box[sb["in_id"]]["games"] == 1 and g.result.box[tired.id]["games"] == 1, "games count only for those on the floor")
	g.sim_rest()
	var r := g.result
	check(g.finished and r.winner_index >= 0, "sim the rest finishes the match")
	check(r.load_share(sb["in_id"]) > 0.0 and r.load_share(sb["in_id"]) < 1.0, "the sub load share is part of the match (%.2f)" % r.load_share(sb["in_id"]))
	check(r.players_used(0).size() >= 6, "players_used lists the sub too (%d)" % r.players_used(0).size())
	check(a.lineup[tired_slot] == tired, "the team's own lineup was never touched")
	_free(g)


func _tire_out(g: FpsMatchGame, s: Soldier) -> void:
	g.lineups.fatigue[s.id] = 0.95


func test_career_subs_are_automatic() -> void:
	var g := _stub_game(10, true)
	check(g.sub_modes[0] == MatchEngine.SUBS_AUTO and g.sub_modes[1] == MatchEngine.SUBS_AUTO, "the coach decides for both teams: no SUBS_MANUAL")
	check(g.lineups.human == null, "nobody is locked into a slot")
	var out_signals := []
	g.human_subbed_out.connect(func(i: Dictionary): out_signals.append(i))
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)
	var other: Soldier = g.squad(0)[1].soldier
	_tire_out(g, other)
	_win_tdm(g, 0)
	await process_frame
	check(out_signals.is_empty() and not g.benched, "a tired teammate is swapped by the rule, no screen, the person plays on")
	check(g.result.subs.size() >= 1 and g.result.subs[0]["out_id"] == other.id, "the auto rule took the tired teammate off")
	check(not g.lineups.awaiting_lineup(), "nothing waits for a lineup")
	_free(g)


func test_tired_player_is_subbed_out_and_the_match_is_handed_over() -> void:
	var g := _stub_game(10, true)
	var human: Soldier = g.human.soldier
	var out_signals := []
	g.human_subbed_out.connect(func(i: Dictionary): out_signals.append(i))
	g.step(FpsMatchRules.INTERMISSION_S + 0.1)
	# his stamina drains from what he does (the sim's costs): run him around until the rule would take him off
	var guard := 0
	while (not g.lineups.is_tired(human) or g.lineups.fatigue_of(human) < 0.6) and guard < 5000:
		g._tire(g.human, 4.0, 1.0)
		guard += 1
	check(g.lineups.fatigue_of(human) > 0.0, "movement costs stamina for the person too")
	g.lineups.fatigue[human.id] = 0.95
	_win_tdm(g, 0)
	await process_frame
	check(g.benched and out_signals.size() == 1, "the coach took him off at the break: play stops")
	var st: Dictionary = out_signals[0]
	check(not st["floors"][0].values().has(human), "he is not in the next lineup")
	check(st["result"].games.size() == 1 and float(st["fatigue"][human.id]) > 0.5, "the state carries the games so far and his stamina (%.2f)" % float(st["fatigue"][human.id]))
	var left := g.intermission_left
	g.step(20.0)
	check(is_equal_approx(g.intermission_left, left) and g.phase == FpsMatchGame.Phase.INTERMISSION, "nothing plays while he is on the bench")
	_free(g)


func test_bench_start_equals_simulate() -> void:
	var a := _team(1, 100, 60, 10)
	var b := _team(2, 200, 60, 10)
	var field := ArenaMap.legacy()
	var ref := MatchEngine.simulate(a, b, 11, field, null, 0.0)
	var benchman: Soldier = a.bench()[0]
	var fb := FpsBench.begin(a, b, 11, field, null, 0.0, benchman)
	check(not fb.user_on_floor(), "he starts on the bench")
	fb.sim_to_end()
	var r := fb.commit()
	check(r.score_line() == ref.score_line() and r.winner_index == ref.winner_index and r.mvp_id == ref.mvp_id, "same score, winner and MVP as MatchEngine.simulate (%s vs %s)" % [r.score_line(), ref.score_line()])
	check(r.events == ref.events and str(r.games) == str(ref.games), "same events and games")
	check(r.minutes_of(benchman.id) == ref.minutes_of(benchman.id) and r.subs.size() == ref.subs.size(), "same minutes and subs")
	# the same lineups passed as floors do not change a thing
	var floors: Array = [a.lineup.duplicate(), b.lineup.duplicate()]
	var fb2 := FpsBench.begin(a, b, 11, field, null, 0.0, benchman, null, floors)
	fb2.sim_to_end()
	check(fb2.commit().events == ref.events, "floors from the current lineups: identical again")
	check(a.lineup == floors[0], "the team's own lineup is untouched")


func test_bench_returns_when_the_coach_brings_him_back() -> void:
	var found := false
	for seed_value in range(1, 25):
		var a := _team(1, 100, 60, 10)
		var b := _team(2, 200, 60, 10)
		a.bench()[0].stats = Stats.make_uniform(99)  # a star on the bench: the rule brings him on at the next chance
		var star: Soldier = a.bench()[0]
		var res := MatchResult.new()
		res.teams = [a, b]
		res.score = [1, 0]
		var prefix := MatchResult.new()
		prefix.teams = [a, b]
		prefix.score = [1, 0]
		prefix.games.append({"number": 1, "mode": MatchEngine.MODE_TDM, "score": [50, 40], "winner": 0, "duration_s": 100.0, "rounds": []})
		var fb := FpsBench.begin(a, b, seed_value, ArenaMap.legacy(), null, 0.0, star, prefix, [a.lineup.duplicate(), b.lineup.duplicate()], {})
		if not fb.sim_until_return():
			continue
		found = true
		check(fb.user_on_floor() and not fb.finished(), "back on the floor with the match still on")
		check(fb.games_done() == 1 and prefix.games.size() == 1, "one game played by the engine from game 2")
		var st := fb.resume_state()
		check(st["floors"][0].values().has(star) and st["result"].games.size() == 2 and st["result"] == prefix, "the state resumes game 3 with him in it, results merged into one")
		check(st["fatigue"].has(star.id), "his stamina carries over (%.2f)" % float(st["fatigue"][star.id]))
		# the first-person game carries on from there
		var g := FpsMatchGame.new()
		g.bot_factory = func() -> Node3D: return StubUnit.new()
		root.add_child(g)
		g.setup(a, b, seed_value, star, ArenaMap.legacy(), null, {"fatigue": st["fatigue"], "prefix": st["result"], "floors": st["floors"]})
		check(g.game_number == 2 and g.next_game_number == 3 and g.next_mode == MatchEngine.MODE_SUDDEN_DEATH, "the game resumes at game 3: Sudden Death")
		check(g.human != null and g.human.soldier == star and is_equal_approx(g.lineups.fatigue_of(star), float(st["fatigue"][star.id])), "he is the person again, at his current stamina")
		check(g.games_won[0] + g.games_won[1] == 2, "games won carried over")
		g.step(FpsMatchRules.INTERMISSION_S + 0.1)
		check(g.phase == FpsMatchGame.Phase.PLAY and g.mode == MatchEngine.MODE_SUDDEN_DEATH and g.game_number == 3, "game 3 plays")
		g.sim_rest()
		check(g.finished and g.result.games.size() == 3 and not g.result.events.is_empty(), "sim the rest finishes the whole match")
		_free(g)
		break
	check(found, "within 24 seeds the coach brought him back at least once")


func test_bench_menu_and_coach_card() -> void:
	for kind in [FpsCoachCard.PULLED, FpsCoachCard.BENCH_START, FpsCoachCard.RETURNS]:
		var ctx := {"kind": kind, "name": "X", "game": 2, "stamina": 0.4}
		var line := FpsCoachCard.message(ctx)
		check(not line.is_empty() and not FpsCoachCard.title_of(ctx).is_empty(), "a coach line for %s" % kind)
		var digits := RegEx.create_from_string("[0-9]")
		check(digits.search(line) == null and not line.contains("%"), "no numbers in the line for %s" % kind)
	var tired := FpsCoachCard.message({"kind": FpsCoachCard.PULLED, "game": 2, "stamina": 0.2})
	check(CoachVoice.PULLED_TIRED.has(tired) and CoachVoice.BACK_LINES.has(FpsCoachCard.message({"kind": FpsCoachCard.RETURNS, "game": 3, "stamina": 0.5})), "the lines come from CoachVoice")
	check(CoachVoice.PULLED_PLAIN.has(FpsCoachCard.message({"kind": FpsCoachCard.BENCH_START, "game": 1})), "a bench start gets the plain pull line")
	var menu := FpsBenchMenu.make({"kind": FpsCoachCard.PULLED, "game": 2, "stamina": 0.5})
	root.add_child(menu)
	var got := []
	menu.chosen.connect(func(k: StringName): got.append(k))
	check(menu.button(FpsBenchMenu.WATCH).text.begins_with("WATCH") and menu.button(FpsBenchMenu.SIM_RETURN).text.contains("NEXT APPEARANCE") and menu.button(FpsBenchMenu.SIM_END).text == "SIM TO END", "the three options")
	menu.button(FpsBenchMenu.SIM_RETURN).pressed.emit()
	check(got == [FpsBenchMenu.SIM_RETURN], "a choice is reported")
	check(menu.find_child("CoachCard", true, false) != null, "the coach card is on the menu")
	root.remove_child(menu)
	menu.free()


func test_runner_bench_start_sim_to_end() -> void:
	var a := _team(1, 100, 60, 10)
	var b := _team(2, 200, 60, 10)
	var m := ScheduledMatch.new()
	m.home = a
	m.away = b
	m.match_seed = 21
	m.stage = &"scrimmage"  # clear weather, nobody tires, no season needed
	var benchman: Soldier = a.bench()[0]
	var got := []
	var r := FpsMatchRunner.launch(root, m, func(res: MatchResult): got.append(res), benchman)
	check(r.bench != null and r.bench_menu != null and r.game == null, "he starts on the bench: the menu, no first-person game")
	r.bench_menu.chosen.emit(FpsBenchMenu.SIM_END)
	for i in 5:
		await process_frame
	check(got.size() == 1, "the match finished")
	if got.size() == 1:
		var ref := m.live_engine()
		while ref.step():
			pass
		check(got[0].events == ref.result().events, "the result is the engine's for the same seed")
	if is_instance_valid(r):
		r.queue_free()


func test_ratings_read_effective_stats() -> void:
	var g := _real_game()
	var bot: FpsBot = g.bots[0][1]
	var s: Soldier = bot.soldier
	var before := int(bot.rating_stats()[Stats.AGILITY])
	s.set_match_bonus({Stats.AGILITY: 4})  # warm-up (gear works the same way) sits on his stats
	bot.setup(s, 0, bot.role)
	check(int(bot.rating_stats()[Stats.AGILITY]) == mini(before + 4, Stats.MAX_RATING), "a warm-up bonus shows in his ratings")
	var hp := FpsPlayer.new()
	hp.setup(s)
	check(int(hp._stats[Stats.AGILITY]) == int(s.effective_stats()[Stats.AGILITY]), "the player reads effective ratings too")
	hp.free()
	s.set_match_bonus({})
	_free(g)


func _bench_viewer(seed_value: int, star: bool) -> Dictionary:
	var a := _team(1, 100, 60, 10)
	var b := _team(2, 200, 60, 10)
	var benchman: Soldier = a.bench()[0]
	if star:
		benchman.stats = Stats.make_uniform(99)
	var m := ScheduledMatch.new()
	m.home = a
	m.away = b
	m.match_seed = seed_value
	var fb := FpsBench.begin(a, b, seed_value, m.field(), Weather.clear(), 0.0, benchman, null, [], {}, false)
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.stop_for = benchman
	v.setup_engine(m, fb.engine)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	var out := {"returned": false, "finished": false}
	v.returned.connect(func(): out["returned"] = true)
	v.finished.connect(func(_r): out["finished"] = true)
	root.add_child(v)
	await process_frame
	return {"v": v, "fb": fb, "out": out, "man": benchman}


func test_viewer_sim_to_return_and_sim_to_end() -> void:
	# Sim to my return: stops at the break after which he is on the floor, or finishes when he never gets on.
	var got_return := false
	for seed_value in range(1, 30):
		var d: Dictionary = await _bench_viewer(seed_value, true)
		var v: MatchViewer3D = d["v"]
		check(v._return_btn != null, "the viewer offers Sim to my return while he is off")
		v.sim_to_return()
		var out: Dictionary = d["out"]
		if out["returned"]:
			got_return = true
			check(not v.engine.finished and v._user_on_floor(), "stopped at a break with him in the next lineup")
			check(d["fb"].user_on_floor() and d["fb"].games_done() >= 1, "the bench session agrees")
			root.remove_child(v)
			v.free()
			break
		check(out["finished"] or v._hold, "or the match ran to its end")
		root.remove_child(v)
		v.free()
	check(got_return, "the viewer handed the match back at least once")
	var d2: Dictionary = await _bench_viewer(5, false)
	var v2: MatchViewer3D = d2["v"]
	v2.sim_to_end()
	check(v2.engine.finished, "Sim to End still finishes the match")
	root.remove_child(v2)
	v2.free()


# --- soldier AI (the sim's fight behaviours) -----------------------------------------

func _fight_brain(role: int, v := 70, flags := {}) -> FpsRoleBrain:
	var tm := _team(1, 10, v)
	var slot := &""
	for s: Soldier in tm.starters():
		var sl: StringName = tm.slot_of(s)
		if Scheme.SLOT_ROLES.get(sl, -1) == role:
			slot = sl
	var so := _soldier(1, v)
	var b := FpsRoleBrain.new()
	b.rng.seed = 5
	b.setup(so, 0, role, slot, tm.scheme)
	b.enable_fight(so)
	for k in flags:
		b.set(k, flags[k])
	return b


func _arena() -> ArenaMap:
	var a := ArenaMap.legacy()
	a.ensure_built()
	return a


func test_fight_constants_match_the_sim() -> void:
	for v in [45, 70, 95]:
		var s := _soldier(1, v)
		s.stats[Stats.COMPOSURE] = v - 10 if v > 50 else v
		s.stats[Stats.AWARENESS] = v + 3 if v < 90 else v
		var c := MatchEngine.Combatant.new()
		c.soldier = s
		c.role = Scheme.Role.FRONTMAN
		c.setup()
		var d := FpsFight.derive(s.effective_stats(), Scheme.Role.FRONTMAN)
		check(is_equal_approx(d["rate_mult"], c.rate_mult) and is_equal_approx(d["close_gain"], c.close_gain) and is_equal_approx(d["react_floor"], c.react_floor), "fire constants at %d" % v)
		check(d["commit_ticks"] == c.commit_ticks and is_equal_approx(d["strafe_duty"], c.strafe_duty) and is_equal_approx(d["strafe_speed"], c.strafe_speed), "commit and strafe at %d" % v)
		check(is_equal_approx(d["cq_break_hp"], c.cq_break_hp) and is_equal_approx(d["cq_target"], c.cq_target) and is_equal_approx(d["retreat_hp"], c.retreat_hp), "close quarters and health at %d" % v)
		check(d["ammo_call"] == c.ammo_call and d["react_delay"] == c.react_delay and d["surprise_ticks"] == c.surprise_ticks and is_equal_approx(d["cover_sense"], c.cover_sense) and is_equal_approx(d["mood_iq"], c.mood_iq), "reaction, ammo and cover sense at %d" % v)
	var weak := FpsFight.derive(Stats.make_uniform(45), Scheme.Role.FLEX)
	var elite := FpsFight.derive(Stats.make_uniform(95), Scheme.Role.FLEX)
	check(elite["commit_ticks"] > weak["commit_ticks"] and elite["rate_mult"] > weak["rate_mult"] and elite["retreat_hp"] < weak["retreat_hp"], "the same ratings, the same direction")


func test_shot_chance_matches_the_sim() -> void:
	var a := _team(1, 100, 60)
	var b := _team(2, 200, 60)
	var eng := MatchEngine.new()
	eng.start(a, b, 7)
	var shooter: MatchEngine.Combatant = eng.squads[0][0]
	var target: MatchEngine.Combatant = eng.squads[1][0]
	target._stats[Stats.AGILITY] = 60.0  # the career leaves the target's Agility out of the fire rate (nothing to roll in 3D)
	var d := FpsFight.derive(shooter._stats, shooter.role)
	for dist in [1.5, 6.0, 15.0, 30.0, 50.0]:
		for still in [true, false]:
			shooter.pos = Vector2(0, 0)
			target.pos = Vector2(dist, 0)
			shooter.prev_pos = shooter.pos if still else Vector2(0.4, 0)
			var want := eng.shot_chance(shooter, target, dist)
			var got := FpsFight.shot_chance(d, dist, still)
			check(is_equal_approx(want, got), "shot chance at %.1f m still=%s: sim %.4f, career %.4f" % [dist, still, want, got])
	check(FpsFight.shot_chance(d, 2.0, false) > FpsFight.shot_chance(d, 20.0, false) and FpsFight.shot_chance(d, 20.0, false) > FpsFight.shot_chance(d, 50.0, false), "fire rate rises as the range closes")
	check(FpsFight.settle_scale(0.6) < FpsFight.settle_scale(0.1) and FpsFight.settle_scale(0.6) >= FpsFight.SETTLE_MIN, "a higher chance means a shorter pause between bursts")
	check(FpsFight.shot_chance(d, 20.0, false, true) < FpsFight.shot_chance(d, 20.0, false), "reacting halves it")


func test_mood_and_hold_distance() -> void:
	check(is_zero_approx(FpsFight.mood(MatchEngine.MODE_TDM, [10.0, 10.0], 0)), "level game: no mood")
	var lead := FpsFight.mood(MatchEngine.MODE_TDM, [30.0, 10.0], 0)
	var trail := FpsFight.mood(MatchEngine.MODE_TDM, [30.0, 10.0], 1)
	check(lead > 0.0 and is_equal_approx(trail, -lead), "leading is positive, trailing negative")
	check(absf(FpsFight.mood(MatchEngine.MODE_TDM, [40.0, 20.0], 0)) > absf(FpsFight.mood(MatchEngine.MODE_TDM, [4.0, 2.0], 0)), "stronger as the game goes on")
	check(FpsFight.mood(MatchEngine.MODE_KOTH, [60.0, 0.0], 0) > 0.0 and FpsFight.mood(MatchEngine.MODE_SUDDEN_DEATH, [3, 1], 1) < 0.0, "KOTH and Sudden Death too")
	var base := FpsFight.hold_distance(Scheme.Role.FRONTMAN, 12.0, false, 0.0, 1.0, true)
	check(is_equal_approx(base, 12.0), "no mood, not committed: his role standoff")
	check(FpsFight.hold_distance(Scheme.Role.FRONTMAN, 12.0, false, 1.0, 1.0, true) > base and FpsFight.hold_distance(Scheme.Role.FRONTMAN, 12.0, false, -1.0, 1.0, true) < base, "leading holds back, trailing presses")
	check(is_equal_approx(FpsFight.hold_distance(Scheme.Role.FRONTMAN, 12.0, true, 0.0, 1.0, true), MatchEngine.FIGHT_HOLD_M[Scheme.Role.FRONTMAN]), "committed: the fight hold distance")
	check(is_equal_approx(FpsFight.hold_distance(Scheme.Role.FRONTMAN, 12.0, false, 1.0, 0.0, true), 12.0), "a soldier who cannot read the score ignores it")


func test_engagement_commitment_and_hold() -> void:
	var arena := _arena()
	var b := _fight_brain(Scheme.Role.FRONTMAN, 99, {"f_cover": false})
	b.tick = 100
	var pos := Vector2(-10, 0)
	var threat := Vector2(8, 0)
	b.note_visible(threat)
	b.update_fight(pos, arena, threat, 100.0, 1.0, false, false)
	check(b.eng_until == 100 + int(b.fight["commit_ticks"]) and b.near_d == 18.0, "a sighting commits him")
	# contact memory lapses (16 ticks) but the commitment (24 for top Composure) does not: he pushes the last contact
	b.tick = 100 + FpsRoleBrain.CONTACT_MEMORY + 2
	b.near_d = INF
	var g := b.goal(pos, arena, [], [])
	check(g.is_equal_approx(threat) and b.posture == FpsRoleBrain.POSTURE_ADVANCE, "committed, he pushes the last known contact")
	var plain := _fight_brain(Scheme.Role.FRONTMAN, 99)
	plain.f_states = false
	plain.f_cq = false
	plain.f_react = false
	plain.f_health = false
	plain.tick = b.tick
	plain.threat_pos = threat
	plain.threat_tick = 100
	plain.last_contact_tick = 100
	check(not plain.fight_any() and not plain.goal(pos, arena, [], []).is_equal_approx(threat), "without the behaviours he drifts back to his role goal")
	# hold distance: 15 m from the threat in the open, with contact. Standoff 12 would keep closing; committed holds at 20.
	var c := _fight_brain(Scheme.Role.FRONTMAN, 99, {"f_cover": false, "f_strafe": false})
	c.tick = 200
	var p2 := Vector2(-7, 0)
	c.note_visible(threat)
	c.update_fight(p2, arena, threat, 100.0, 1.0, false, false)
	check(c.goal(p2, arena, [], []).is_equal_approx(p2), "committed at 15 m (inside his 20 m hold) he plants and fights")
	var d := _fight_brain(Scheme.Role.FRONTMAN, 99, {"f_states": false, "f_cover": false, "f_cq": false, "f_react": false, "f_health": false})
	d.tick = 200
	d.note_visible(threat)
	check(not d.goal(p2, arena, [], []).is_equal_approx(p2), "legacy: 15 m is outside his 12 m standoff, so he keeps closing")


func test_close_quarters_and_break_away() -> void:
	var arena := _arena()
	var b := _fight_brain(Scheme.Role.FRONTMAN, 70, {"f_cover": false})
	b.tick = 50
	var pos := Vector2(0, 0)
	var enemy := Vector2(2, 0)
	b.note_visible(enemy)
	b.update_fight(pos, arena, enemy, 100.0, 1.0, false, false)
	check(b.goal(pos, arena, [], []).is_equal_approx(pos), "an enemy on top of him: stand and fight, never walk past")
	# hurt below his break HP: backs off along the line away
	var h := _fight_brain(Scheme.Role.FRONTMAN, 70, {"f_cover": false})
	h.tick = 50
	h.note_visible(enemy)
	h.update_fight(pos, arena, enemy, 10.0, 1.0, false, false)
	check(h.break_until == 50 + MatchEngine.CQ_BREAK_TICKS, "hurt close to an enemy: breaks away")
	var g := h.goal(pos, arena, [], [])
	check(h.posture == FpsRoleBrain.POSTURE_FALLBACK and g.x < pos.x - 5.0, "...backing off, away from him")
	h.tick += MatchEngine.CQ_BREAK_TICKS + 1
	h.update_fight(pos, arena, enemy, 10.0, 1.0, false, false)
	check(h.break_until < h.tick, "then a cooldown before he can break again")


func test_health_and_ammo_fall_back() -> void:
	var arena := _arena()
	var spot: Vector2 = arena.cover_spots[0]
	var threat := spot + Vector2(10, 0)
	var pos := spot + Vector2(3, 0)
	var found := arena.find_cover(pos, threat, MatchEngine.FALLBACK_RADIUS)
	if found == Vector2.INF:
		for s in arena.cover_spots:
			threat = s + Vector2(10, 0)
			pos = s + Vector2(2, 0)
			found = arena.find_cover(pos, threat, MatchEngine.FALLBACK_RADIUS)
			if found != Vector2.INF:
				break
	check(found != Vector2.INF, "the test arena offers cover")
	var hurt := _fight_brain(Scheme.Role.FLEX, 70, {"f_cover": false})
	hurt.update_fight(pos, arena, threat, 5.0, 1.0, false, false)
	check(hurt.cover_spot != Vector2.INF and hurt.hold_until > hurt.tick and not hurt.peeking, "badly hurt: falls back to cover and holds")
	var healthy := _fight_brain(Scheme.Role.FLEX, 70, {"f_cover": false})
	healthy.update_fight(pos, arena, threat, 100.0, 1.0, false, false)
	check(healthy.cover_spot == Vector2.INF, "healthy and loaded: stays")
	var aware := _fight_brain(Scheme.Role.FLEX, 99, {"f_cover": false})
	check(int(aware.fight["ammo_call"]) > 0, "a top-Awareness soldier calls his ammo")
	aware.update_fight(pos, arena, threat, 100.0, 0.05, false, false)
	check(aware.cover_spot != Vector2.INF, "nearly out of ammo: falls back to reload in cover")
	var reloading := _fight_brain(Scheme.Role.FLEX, 99, {"f_cover": false})
	reloading.update_fight(pos, arena, threat, 100.0, 0.05, true, false)
	check(reloading.cover_spot == Vector2.INF, "already reloading: no need")
	var off := _fight_brain(Scheme.Role.FLEX, 70, {"f_cover": false, "f_health": false})
	off.update_fight(pos, arena, threat, 5.0, 1.0, false, false)
	check(off.cover_spot == Vector2.INF, "behaviour off: no fall-back")


func test_reaction_and_surprise() -> void:
	var arena := _arena()
	var b := _fight_brain(Scheme.Role.FLEX, 45)
	b.tick = 40
	var pos := Vector2(0, 0)
	b.facing = Vector2(-1, 0)
	b.update_fight(pos, arena, Vector2(10, 0), 100.0, 1.0, false, false)
	check(int(b.fight["react_delay"]) > 0 and b.react_until == 40 + int(b.fight["react_delay"]) and b.slowed(), "first sighting behind him: slow to answer")
	var c := _fight_brain(Scheme.Role.FLEX, 45)
	c.tick = 40
	c.facing = Vector2(1, 0)
	c.update_fight(pos, arena, Vector2(10, 0), 100.0, 1.0, false, false)
	check(c.react_until < c.tick and not c.slowed(), "in front of him: no delay")
	var d := _fight_brain(Scheme.Role.FLEX, 45)
	d.tick = 40
	d.facing = Vector2(-1, 0)
	d.update_fight(pos, arena, Vector2(10, 0), 100.0, 1.0, false, false)
	d.tick = 41
	d.react_until = -1
	d.update_fight(pos, arena, Vector2(10, 0), 100.0, 1.0, false, false)
	check(d.react_until < d.tick, "no second delay inside a fight (only after a quiet spell)")
	var s := _fight_brain(Scheme.Role.FLEX, 45)
	s.tick = 60
	s.surprised_by(pos, Vector2(0, 10))
	check(s.slowed() and s.facing.is_equal_approx(Vector2(0, 1)), "hit from the side: caught out and turned toward it")
	var aw99 := FpsFight.derive(Stats.make_uniform(99), Scheme.Role.FLEX)
	check(aw99["react_delay"] == 0 and aw99["surprise_ticks"] < FpsFight.derive(Stats.make_uniform(45), Scheme.Role.FLEX)["surprise_ticks"], "Awareness shortens both")


func test_cover_before_the_fight() -> void:
	var arena := _arena()
	var pos := Vector2.INF
	var threat := Vector2.INF
	for sp in arena.cover_spots:
		var t: Vector2 = sp + Vector2(12, 0)
		var p: Vector2 = sp + Vector2(3, 0)
		if arena.find_cover(p, t, MatchEngine.COVER_SEEK_RADIUS_MAX) != Vector2.INF:
			pos = p
			threat = t
			break
	check(pos != Vector2.INF, "found a spot with cover nearby")
	var b := _fight_brain(Scheme.Role.FRONTMAN, 99)
	b.tick = 30
	b.threat_pos = threat
	check(b.open_cover(pos, arena) and b.cover_spot != Vector2.INF and not b.peeking, "planted in the open at range: he takes cover first")
	var again := _fight_brain(Scheme.Role.FRONTMAN, 99)
	again.tick = 30
	again.threat_pos = threat
	again.seek_tick = 29
	check(not again.open_cover(pos, arena), "he only looks every few ticks")
	var none := _fight_brain(Scheme.Role.FRONTMAN, 99)
	none.tick = 30
	none.threat_pos = Vector2(-900, -900)
	check(not none.open_cover(Vector2(-950, -950), arena) and none.open_until > none.tick, "no cover: he fights and does not look again for a while")


func test_strafe_phases_and_leash() -> void:
	var b := _fight_brain(Scheme.Role.FRONTMAN, 70)
	b.threat_pos = Vector2(20, 0)
	check(b.strafe_vec(Vector2.ZERO) == Vector2.ZERO, "not planted and committed: no strafing")
	b.strafe_ok = true
	b.tick = 10
	var dirs := {}
	var on_ticks := 0
	var pos := Vector2.ZERO
	for t in range(10, 80):
		b.tick = t
		var v := b.strafe_vec(pos)
		if v != Vector2.ZERO:
			on_ticks += 1
			dirs[signf(v.y)] = true
			check(absf(v.dot((b.threat_pos - pos).normalized())) < 0.01, "the step is across the line to the threat")
			check(b.strafing_now(), "marked as a mover for the dodge bonus while stepping")
			pos += v * 0.2
	var duty := float(on_ticks) / 70.0
	check(dirs.size() == 2, "alternates sides")
	check(absf(duty - float(b.fight["strafe_duty"])) < 0.2, "the share of time follows his Sway/Agility duty (%.2f vs %.2f)" % [duty, b.fight["strafe_duty"]])
	check(absf(pos.y) <= MatchEngine.STRAFE_LEASH_M + 2.0, "kept near where he stood")
	check(FpsFight.strafe_dodge_mult(90.0) < FpsFight.strafe_dodge_mult(30.0) and FpsFight.strafe_dodge_mult(30.0) < 1.0, "a strafing target is harder to hit, more so with Agility")


func test_bot_wires_the_fight_behaviours() -> void:
	var g := _real_game()
	var bot: FpsBot = g.bots[0][1]
	bot._role_init()
	check(bot.brain.fight_any() and bot.brain.f_rate and not bot.brain.fight.is_empty(), "role-mode bots run the fight behaviours")
	FpsBot.fight_behaviours = false
	var other: FpsBot = g.bots[0][2]
	other._role_init()
	FpsBot.fight_behaviours = true
	check(not other.brain.fight_any() and other.brain.settle_scale(10.0, false, Vector2.ZERO) == 1.0, "switched off: the older bot exactly")
	# planted accuracy through the weapon hook
	bot.brain.near_d = 10.0
	bot.velocity = Vector3.ZERO
	var planted: float = bot.weapon.current_spread(30.0, null)
	bot.velocity = Vector3(5, 0, 0)
	var moving: float = bot.weapon.current_spread(30.0, null)
	check(planted < moving, "planted in a fight he is steadier (%.3f vs %.3f)" % [planted, moving])
	# tactical reload: ducked in cover with a low magazine
	bot.velocity = Vector3.ZERO
	bot.brain.cover_spot = Vector2(bot.global_position.x, bot.global_position.z)
	bot.brain.peeking = false
	bot.weapon.ammo = 2
	bot._tactical_reload()
	check(bot.weapon.reloading, "low on ammo and ducked in cover: he reloads")
	# surprise: shot by an enemy he cannot see
	var shooter: Node3D = g.bots[1][0]
	shooter.global_position = Vector3(0, 0.1, 0)
	bot.global_position = Vector3(5, 0.1, 5)
	bot._vis.clear()
	bot.take_damage(5.0, {"source": shooter})
	check(bot.brain.slowed() and bot.brain.surprise_until > bot.brain.tick, "hit from an unseen shooter: surprised")
	check(is_equal_approx(g.mood_of(0), 0.0), "no mood before play")
	_free(g)
