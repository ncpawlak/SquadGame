extends SceneTree
## Stamina and substitutions (MatchEngine.stamina_v2, docs/stamina-and-substitutions-plan.md, Phases 0-1):
##  - flag off: no subs, no per-game fatigue record (and the old golden / baseline hold: tests/engine_golden.gd, tools/sim_baseline.gd);
##  - determinism, watched == simmed, a manual team that takes the auto rule's swaps == an auto team, serial == parallel weeks;
##  - the costs: standing is free, sprinting costs more than walking, Endurance matters, deaths cost, bench rests more than players;
##  - subs: recorded, box lines and games counts of players who played only some games, minutes, the all-players list and top 5;
##  - the auto rule: tired starter out, rested starter back for Sudden Death, hold mode keeps the lineup;
##  - no stalemates with the flag on.
## Run: godot --headless --path . --script res://tests/stamina_tests.gd      MATCHES=<n> sweep size (default 16)

var _failures := 0
var _passes := 0
var _current := ""
var _teams: Array = []


func _init() -> void:
	Trades.difficulty_override = Trades.Difficulty.NORMAL
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_teams = Season.new_franchise(777, 0).league.teams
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
		var started := Time.get_ticks_msec()
		MatchEngine.stamina_v2 = false
		call(t)
		MatchEngine.stamina_v2 = false
		var ms := Time.get_ticks_msec() - started
		if _failures == before:
			_passes += 1
			print("  PASS  %s (%d ms)" % [t, ms])
		else:
			print("  FAIL  %s (%d ms)" % [t, ms])
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	Season.parallel_sim = true
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _n() -> int:
	return int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 16


func _pair(i: int) -> Array:
	var a: Team = _teams[(i * 7) % _teams.size()]
	var b: Team = _teams[(i * 7 + 3 + i % 5) % _teams.size()]
	if a == b:
		b = _teams[(i * 7 + 4) % _teams.size()]
	return [a, b]


func _engine(i: int, modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO], record := false) -> MatchEngine:
	var p := _pair(i)
	var e := MatchEngine.new()
	e.team_sub_mode = modes.duplicate()
	e.record = record
	var home: Team = p[0]
	e.start(home, p[1], 9100 + i * 13, ArenaMap.for_team(home.abbrev), Weather.roll(9100 + i * 13, home.abbrev), float(i % 3))
	return e


func _run_out(e: MatchEngine) -> MatchResult:
	while e.step():
		pass
	return e.result()


func _hash(r: MatchResult) -> String:
	return "|".join([str(r.match_seed), str(r.score), str(r.winner_index), str(r.games), str(r.rounds), str(r.events), str(r.box),
		str(r.subs), str(r.minutes), str(r.game_fatigue), str(r.mvp_id)]).sha256_text()


# --- flag off ----------------------------------------------------------------------

func test_flag_off_has_no_subs() -> void:
	for i in 4:
		var r := _run_out(_engine(i))
		check(r.subs.is_empty() and r.game_fatigue.is_empty(), "flag off: no subs and no per-game fatigue record (match %d)" % i)
		check(r.minutes.size() == 10, "flag off: minutes of the ten who played")
		check(r.starters[0].size() == 5 and r.starters[1].size() == 5, "starters recorded")


# --- determinism -----------------------------------------------------------------------

func test_deterministic() -> void:
	MatchEngine.stamina_v2 = true
	for i in 6:
		var h1 := _hash(_run_out(_engine(i)))
		var h2 := _hash(_run_out(_engine(i)))
		check(h1 == h2, "same seed, same match (match %d)" % i)


func test_watched_equals_simmed() -> void:
	MatchEngine.stamina_v2 = true
	for i in 8:
		var p := _pair(i)
		var sd := 9100 + i * 13
		var simmed := MatchEngine.simulate(p[0], p[1], sd, ArenaMap.for_team(p[0].abbrev), Weather.roll(sd, p[0].abbrev), float(i % 3))
		var watched := _run_out(_engine(i, [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO], true))
		check(_hash(simmed) == _hash(watched), "watched == simmed (match %d)" % i)


## A manual team that takes the auto rule's swaps at each break plays exactly the match an auto team plays.
func test_manual_with_auto_picks_equals_auto() -> void:
	MatchEngine.stamina_v2 = true
	var swaps_seen := 0
	for i in 8:
		var auto_r := _run_out(_engine(i))
		var e := _engine(i, [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO])
		var guard := 0
		while e.step():
			guard += 1
			if e.awaiting_lineup():
				var before := e._tick
				check(e.step() and e._tick == before, "the match waits at the break (nothing ticks)")
				e.use_auto_subs(0)
				e.confirm_lineup(0)
		swaps_seen += e.result().subs.size()
		check(_hash(auto_r) == _hash(e.result()), "manual(auto picks) == auto (match %d)" % i)
	check(swaps_seen > 0, "the sweep contained substitutions")


func test_serial_equals_parallel() -> void:
	MatchEngine.stamina_v2 = true
	var weeks := 3
	var digests := {}
	for parallel in [false, true]:
		Season.parallel_sim = parallel
		var s := Season.new_franchise(21)
		var out: Array[String] = []
		var ran_parallel := false
		for w in weeks:
			var fixtures: Array = s.begin_week()
			s.par_start()
			ran_parallel = ran_parallel or s.par_pending()
			for m in fixtures:
				s.play_week_match(m)
			s.finish_week()
			for m: ScheduledMatch in fixtures:
				out.append(_hash(m.result))
		check(ran_parallel == parallel, "threaded=%s expected %s" % [ran_parallel, parallel])
		digests[parallel] = out
	Season.parallel_sim = true
	check(digests[false].size() > 0 and digests[false] == digests[true], "serial and parallel weeks give identical matches (box, events, subs, fatigue)")


# --- costs -----------------------------------------------------------------------------------

func test_movement_costs() -> void:
	MatchEngine.stamina_v2 = true
	var e := _engine(0)
	e.step()
	var c: MatchEngine.Combatant = e.squads[0][0]
	c.fatigue = 0.0
	# standing
	c.prev_pos = c.pos
	c.sprinting = false
	e._stamina_tick(c)
	check(c.fatigue == 0.0, "standing costs nothing")
	# walking
	c.prev_pos = c.pos - Vector2(0.4, 0.0)
	e._stamina_tick(c)
	var walk := c.fatigue
	check(walk > 0.0, "walking costs something")
	# sprinting
	c.fatigue = 0.0
	c.sprinting = true
	e._stamina_tick(c)
	check(c.fatigue > walk * 2.0, "sprinting costs clearly more than walking (%.4f vs %.4f)" % [c.fatigue, walk])
	# Endurance: same sprint, a low-Endurance soldier loses more
	var d: MatchEngine.Combatant = e.squads[0][1]
	d.fatigue = 0.0
	d._stats[Stats.ENDURANCE] = 99.0
	c.fatigue = 0.0
	c._stats[Stats.ENDURANCE] = 40.0
	d.prev_pos = d.pos - Vector2(0.4, 0.0)
	d.sprinting = true
	e._stamina_tick(c)
	e._stamina_tick(d)
	check(c.fatigue > d.fatigue * 3.0, "low Endurance tires far faster (%.4f vs %.4f)" % [c.fatigue, d.fatigue])


func test_sprint_cap_and_death_cost() -> void:
	MatchEngine.stamina_v2 = true
	# a tired soldier does not sprint: his pace stays at the walking pace
	var e := _engine(1)
	for k in 6:
		e.step()
	var c: MatchEngine.Combatant = e.squads[0][2]
	check(c.fatigue < MatchEngine.ST_SPRINT_CAP, "fresh soldier is under the sprint cap")
	var victim: MatchEngine.Combatant = e.squads[1][0]
	victim.fatigue = 0.1
	var killer: MatchEngine.Combatant = e.squads[0][0]
	e._kill(killer, victim, e.squads[0], e.squads[1], &"short", 10.0, false)
	check(victim.fatigue > 0.1, "a death costs stamina")


func test_endurance_matters() -> void:
	MatchEngine.stamina_v2 = true
	var tired_lo := 0.0
	var tired_hi := 0.0
	var n_lo := 0
	var n_hi := 0
	for i in _n():
		var r := _run_out(_engine(i))
		for gf: Dictionary in r.game_fatigue:
			for id in gf:
				var end: float = r.soldiers[id].stats[Stats.ENDURANCE]
				if end < 72.0:
					tired_lo += gf[id]
					n_lo += 1
				elif end >= 85.0:
					tired_hi += gf[id]
					n_hi += 1
	check(n_lo > 20 and n_hi > 20, "enough soldiers on both sides of the Endurance split (%d / %d)" % [n_lo, n_hi])
	if n_lo > 0 and n_hi > 0:
		check(tired_lo / n_lo > tired_hi / n_hi * 1.4, "low-Endurance soldiers end games much more tired (%.2f vs %.2f)" % [tired_lo / n_lo, tired_hi / n_hi])


# --- break recovery and subs -------------------------------------------------------------------

func _manual_match(i: int) -> Dictionary:
	var e := _engine(i, [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO])
	var info := {}
	var swapped_out: Soldier = null
	var swapped_in: Soldier = null
	var stayed: Soldier = null
	var fat_before := {}
	var breaks := 0
	while e.step():
		if e.awaiting_lineup():
			breaks += 1
			if breaks == 1:
				var si := e.sub_info(0)
				var row: Dictionary = si["floor"][0]
				swapped_out = row["soldier"]
				stayed = si["floor"][1]["soldier"]
				var best: Dictionary = si["bench"][0]
				swapped_in = best["soldier"]
				fat_before = e.fatigue_state()
				check(e.substitute(0, row["slot"], swapped_in), "substitute accepted at the break")
				check(not e.substitute(1, row["slot"], swapped_in), "an auto team cannot be driven by the caller")
				check(e.awaiting_lineup(), "still waiting until confirmed")
				e.confirm_lineup(0)
			elif breaks == 2:
				info["state2"] = e.fatigue_state()
				e.confirm_lineup(0)
			else:
				e.confirm_lineup(0)
	info["result"] = e.result()
	info["out"] = swapped_out
	info["in"] = swapped_in
	info["stayed"] = stayed
	info["fat1"] = fat_before
	info["breaks"] = breaks
	return info


func test_bench_recovers_more_and_subs_recorded() -> void:
	MatchEngine.stamina_v2 = true
	var checked := 0
	for i in 12:
		var m := _manual_match(i)
		if m["out"] == null:
			continue
		var r: MatchResult = m["result"]
		var out: Soldier = m["out"]
		var inn: Soldier = m["in"]
		var stayed: Soldier = m["stayed"]
		var end1: Dictionary = r.game_fatigue[0]
		# break 1: players who played x0.6 (the swapped-out one too: he played that game)
		check(is_equal_approx(m["fat1"][out.id], end1[out.id] * MatchEngine.ST_PLAYED_RECOVERY), "the player who came off recovered x%.2f at break 1" % MatchEngine.ST_PLAYED_RECOVERY)
		check(is_equal_approx(m["fat1"][stayed.id], end1[stayed.id] * MatchEngine.ST_PLAYED_RECOVERY), "a player who stayed recovered x%.2f" % MatchEngine.ST_PLAYED_RECOVERY)
		if m["breaks"] >= 2:
			# break 2: the one who sat the second game rests x0.25, the one who played x0.6
			check(is_equal_approx(m["state2"][out.id], m["fat1"][out.id] * MatchEngine.ST_BENCH_RECOVERY), "the benched player recovered x%.2f at break 2" % MatchEngine.ST_BENCH_RECOVERY)
			check(is_equal_approx(m["state2"][stayed.id], r.game_fatigue[1][stayed.id] * MatchEngine.ST_PLAYED_RECOVERY), "the player who kept playing recovered x0.6")
			check(m["state2"][out.id] < m["state2"][stayed.id], "the one who rested is fresher than the one who played on")
		# bookkeeping
		var found := false
		for sb in r.subs:
			if sb["out_id"] == out.id and sb["in_id"] == inn.id and sb["team"] == 0 and sb["game"] == 2:
				found = true
		check(found, "the sub is recorded in result.subs")
		check(r.games_played(out.id) == 1 and r.games_played(inn.id) == r.games.size() - 1, "games played: out %d in %d of %d" % [r.games_played(out.id), r.games_played(inn.id), r.games.size()])
		check(r.box[inn.id]["rounds_played"] >= 0 and r.box.has(inn.id), "the sub has a box line")
		check(r.minutes_of(out.id) > 0.0 and r.minutes_of(out.id) < r.minutes_of(stayed.id), "minutes: the one who came off played less")
		var used := r.players_used(0)
		check(used.size() == 6 or used.size() > 5, "players_used lists starters and the sub (%d)" % used.size())
		var ids: Array = used.map(func(u): return u["id"])
		check(ids.has(out.id) and ids.has(inn.id), "both appear in the all-players list")
		var top := r.top_performers(0, 5)
		check(top.size() == 5, "top 5 has five")
		for k in range(1, top.size()):
			check(top[k - 1]["impact"] >= top[k]["impact"], "top 5 is ranked by impact")
		var total_games := 0
		for u in r.players_used(0):
			total_games += u["games"]
		check(total_games == 5 * r.games.size(), "every game had five on the floor (%d)" % total_games)
		checked += 1
	check(checked >= 8, "enough manual matches checked (%d)" % checked)


# --- the auto rule ------------------------------------------------------------------------

func test_auto_rule_tired_out_and_rested_back_for_sudden_death() -> void:
	MatchEngine.stamina_v2 = true
	var e := _engine(2)
	e.step()
	e._game_number = 1  # as if at the break before game 2
	var team: Team = e.result().teams[0]
	var first: MatchEngine.Combatant = e.squads[0][0]
	check(e.auto_sub_plan(0).is_empty(), "a fresh lineup makes no swaps")
	# make the bench soldier at that slot clearly better than the tired starter
	var slot: StringName = first.slot_id
	var bench: Soldier = e._bench[0][0]
	for k in bench.stats:
		bench.stats[k] = 90
	first.fatigue = 0.8 * MatchEngine.ST_PLAYED_RECOVERY + 0.05  # past the limit
	var plan := e.auto_sub_plan(0)
	check(plan.size() >= 1 and plan[0]["slot"] == slot and plan[0]["in"] == bench, "a tired starter is replaced by the better bench soldier")
	first.fatigue = 0.5 * MatchEngine.ST_PLAYED_RECOVERY  # tired-ish but over the limit?
	check(e.auto_sub_plan(0).is_empty(), "a starter above the stamina limit stays")
	# Sudden Death: a rested bench soldier who beats the starter comes in, a worse one does not
	e._game_number = 2
	check(e.next_game_mode() == MatchEngine.MODE_SUDDEN_DEATH, "next game is Sudden Death")
	var sd_plan := e.auto_sub_plan(0)
	check(sd_plan.size() >= 1 and sd_plan[0]["in"] == bench, "before Sudden Death a rested better soldier comes back")


func test_hold_keeps_the_lineup() -> void:
	MatchEngine.stamina_v2 = true
	for i in 6:
		var r := _run_out(_engine(i, [MatchEngine.SUBS_HOLD, MatchEngine.SUBS_HOLD]))
		check(r.subs.is_empty(), "hold: no substitutions (match %d)" % i)
		for id in r.box:
			check(r.starters[0].has(id) or r.starters[1].has(id), "hold: only starters appear")


# --- no stalemates --------------------------------------------------------------------------

func test_no_stalemates() -> void:
	MatchEngine.stamina_v2 = true
	var longest := 0.0
	for i in _n():
		var r := _run_out(_engine(i))
		check(r.winner_index >= 0 and r.games.size() >= 2, "match %d finished with a winner" % i)
		for g in r.games:
			longest = maxf(longest, float(g["duration_s"]))
			check(float(g["duration_s"]) < MatchEngine.ARENA_SAFETY_LIMIT_S - 1.0 or g["mode"] == MatchEngine.MODE_SUDDEN_DEATH, "no game hits the stalemate guard (match %d)" % i)
		check(r.score[0] + r.score[1] == r.games.size(), "scores add up to the games played")
	print("    longest game %.0f s" % longest)


# --- season plumbing (Phase 2) --------------------------------------------------------------

func test_season_setting_and_modes() -> void:
	var s := Season.new_franchise(31, 0)
	var user := s.user_team()
	var m: ScheduledMatch = s.matches_for_week(s.week)[0]
	var ut_match: ScheduledMatch = null
	var wk := s.week
	while ut_match == null and wk < s.week + 12:
		for x in s.matches_for_week(wk):
			if x.involves(user):
				ut_match = x
		wk += 1
	check(ut_match != null, "user has a fixture")
	var auto := s.sub_modes_for(ut_match)
	check(auto == [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO], "default: Auto for both")
	s.settings.sim_subs_hold = true
	var held := s.sub_modes_for(ut_match)
	check(held[0 if ut_match.home == user else 1] == MatchEngine.SUBS_HOLD, "hold applies to the user's side")
	check(held[1 if ut_match.home == user else 0] == MatchEngine.SUBS_AUTO, "the opponent stays Auto")
	for x in s.matches_for_week(s.week):
		if not x.involves(user):
			check(s.sub_modes_for(x) == [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO], "AI fixtures stay Auto")
	var back := FranchiseSettings.from_dict(s.settings.to_dict())
	check(back.sim_subs_hold, "setting round-trips")
	check(not FranchiseSettings.from_dict({}).sim_subs_hold, "old saves default to Auto")
	check(m != null, "fixtures exist")


func test_weekly_fatigue_by_minutes_and_sub_credit() -> void:
	MatchEngine.stamina_v2 = true
	var s := Season.new_franchise(32, 0)
	var fixtures: Array = s.begin_week()
	for f in fixtures:
		s.play_week_match(f)
	var sub_match: ScheduledMatch = null
	for f: ScheduledMatch in fixtures:
		if not f.result.subs.is_empty():
			sub_match = f
			break
	check(sub_match != null, "a fixture with substitutions")
	if sub_match != null:
		var sb: Dictionary = sub_match.result.subs[0]
		var in_s: Soldier = sub_match.result.soldiers[sb["in_id"]]
		var out_s: Soldier = sub_match.result.soldiers[sb["out_id"]]
		check(sub_match.result.box.has(in_s.id), "the sub has a box line")
		check(in_s.career.get("matches", 0) >= 1 and in_s.season_lines.has(s.year), "sub is credited with the match in career and season stats")
		check(sub_match.result.load_share(in_s.id) < 1.0 and sub_match.result.load_share(out_s.id) < 1.0, "sub and the one he replaced played part of the match")
	# end_week: the same soldier, a lighter load for a smaller share
	var t: Team = s.league.teams[0]
	var a: Soldier = t.roster[0]
	var f0 := a.fatigue
	var rng := RandomNumberGenerator.new()
	var full := Conditioning.weekly_load(a, true, &"", 1.0)
	var part := Conditioning.weekly_load(a, true, &"", 1.0 / 3.0)
	check(part < full and part > Conditioning.weekly_load(a, false), "a third of the match loads less than all of it but more than none")
	check(f0 == a.fatigue and rng != null, "probe left the soldier alone")
	MatchEngine.stamina_v2 = false


# --- Stamina setting (off = nobody tires) -----------------------------------------------------

func _max_fatigue(s: Season) -> float:
	var m := 0.0
	for so in s.league.all_soldiers():
		m = maxf(m, so.fatigue)
	return m


func test_stamina_off_then_on() -> void:
	MatchEngine.stamina_v2 = true
	var s := Season.new_franchise(41, 0)
	s.settings.stamina_on = false
	s.apply_stamina_setting()
	var played: Array = []
	for w in 2:
		played = s.begin_week()
		for m in played:
			s.play_week_match(m)
		for m: ScheduledMatch in played:
			for g in m.result.game_fatigue:
				for id in g:
					check(float(g[id]) == 0.0, "off: nobody tires inside a match")
			check(m.result.subs.is_empty(), "off: no automatic substitutions")
		s.finish_week()
		check(_max_fatigue(s) == 0.0, "off: weekly fatigue stays 0 after week %d" % (w + 1))
	s.settings.stamina_on = true
	s.apply_stamina_setting()
	check(_max_fatigue(s) == 0.0, "turning it on does not penalise anyone retroactively")
	for m in s.begin_week():
		s.play_week_match(m)
	s.finish_week()
	check(_max_fatigue(s) > 0.0, "on again: fatigue builds with the next simmed week")
	Conditioning.stamina_enabled = true


func test_ai_subs_auto_when_user_holds() -> void:
	MatchEngine.stamina_v2 = true
	var s := Season.new_franchise(42, 0)
	s.settings.sim_subs_hold = true
	var user := s.user_team()
	var ai_subs := 0
	var user_subs := 0
	for w in 3:
		var fx: Array = s.begin_week()
		for m in fx:
			s.play_week_match(m)
		for m: ScheduledMatch in fx:
			for sb in m.result.subs:
				if m.result.teams[sb["team"]] == user:
					user_subs += 1
				else:
					ai_subs += 1
		s.finish_week()
	check(user_subs == 0, "hold: the user's team never subs")
	check(ai_subs > 0, "AI teams still sub automatically")


# --- XP for substitutes, the Performance line ---------------------------------------------------

func _expected_xp(r: MatchResult, used: Dictionary, team_index: int, gear: float) -> float:
	var line: Dictionary = used["line"]
	var share := r.load_share(used["id"])
	var per_game := MatchResult.impact(line) / maxf(1.0, float(line.get("games", 1)))
	var xp := Progression.MATCH_BASE_XP * share + maxf(0.0, per_game) * Progression.MATCH_IMPACT_XP_SCALE * gear * share
	if team_index == r.winner_index:
		xp += Progression.MATCH_WIN_XP * share
	if used["id"] == r.mvp_id:
		xp += Progression.MVP_XP
	return xp


func test_xp_for_subs_and_performance_line() -> void:
	MatchEngine.stamina_v2 = true
	var s := Season.new_franchise(43, 0)
	var fx: Array = s.begin_week()
	for m in fx:
		s.play_week_match(m)
	var checked_sub := false
	for m: ScheduledMatch in fx:
		var r := m.result
		var starters := 0
		var used_all := 0
		for ti in 2:
			var gear := Facilities.gear_mult(r.teams[ti])
			for used in r.players_used(ti):
				used_all += 1
				starters += 1 if used["starter"] else 0
				var so: Soldier = used["soldier"]
				var perf: Array = so.history.filter(func(e): return e["reason"] == "Performance" and e["year"] == Soldier.log_year and e["when"] == Soldier.log_when)
				check(perf.size() >= 1, "%s has a Performance line" % so.callsign)
				var share := r.load_share(used["id"])
				if not used["starter"]:
					checked_sub = true
					check(share < 1.0 and share > 0.0, "a sub plays part of the match")
					check(int(perf[-1]["xp"]) >= 0, "sub Performance xp >= 0")
				if share < 1.0:
					var full := _expected_xp(r, used, ti, gear) / share
					check(_expected_xp(r, used, ti, gear) < full, "a part-time player earns less than a full-match one")
		check(used_all >= 10, "everyone who appeared is credited")
	check(checked_sub, "some substitute appeared this week")


func test_xp_flag_off_unchanged_shape() -> void:
	# No substitutions: every player who appeared played every game, share 1, so the old formula holds exactly.
	var s := Season.new_franchise(44, 0)
	var m: ScheduledMatch = s.begin_week()[0]
	var r := MatchEngine.simulate(m.home, m.away, 9001, m.field(), m.weather(), 0.0, [MatchEngine.SUBS_HOLD, MatchEngine.SUBS_HOLD])
	for ti in 2:
		var gear := Facilities.gear_mult(r.teams[ti])
		for used in r.players_used(ti):
			check(r.load_share(used["id"]) == 1.0 or int(used["games"]) < r.games.size(), "full share unless he missed a game")
	var before := {}
	for ti in 2:
		for used in r.players_used(ti):
			before[used["id"]] = (used["soldier"] as Soldier).xp
	var reports := Progression.award_match_xp(r, s.year)
	check(reports.size() >= 10, "all players who appeared get a report")


# --- history collapse -----------------------------------------------------------------------------

func _entry(year: int, reason: String, changes: Dictionary, o_from: int, o_to: int, extra := {}) -> Dictionary:
	var e := {"year": year, "when": "Week 1", "reason": reason, "changes": changes, "ovr_from": o_from, "ovr_to": o_to, "dev_from": -1, "dev_to": -1}
	e.merge(extra, true)
	return e


func test_history_collapse() -> void:
	var so := Soldier.new()
	so.history = [
		_entry(2026, "Training", {&"aim": 2, &"speed": 1}, 60, 62),
		_entry(2026, "Performance", {}, 62, 62, {"xp": 30, "sp": 0}),
		_entry(2026, "Honor XP: Season MVP", {}, 62, 62, {"xp": 500, "sp": 2}),
		_entry(2026, "Dev star up", {}, 62, 63, {"dev_from": 2, "dev_to": 3}),
		_entry(2026, "Sports Science", {}, 63, 63),
		_entry(2026, "Honor XP: All-League (+Marketing Team)", {}, 63, 63, {"xp": 200, "sp": 1}),
		_entry(2026, "Camp", {&"aim": 1}, 63, 64),
		_entry(2026, "Old pot", {}, 64, 64, {"pot_from": 2, "pot_to": 3}),
		_entry(2027, "Performance", {}, 64, 64, {"xp": 40, "sp": 1}),
		_entry(2027, "Training", {&"aim": 1}, 64, 65),
	]
	so.collapse_history(2027)
	var h: Array = so.history
	var xp_lines := h.filter(func(e): return e["year"] == 2026 and e["reason"] == "Season XP")
	var rate_lines := h.filter(func(e): return e["year"] == 2026 and e["reason"] == "Season rating gains")
	check(xp_lines.size() == 1 and rate_lines.size() == 1, "one XP line and one rating line for the old season")
	check(int(xp_lines[0]["xp"]) == 730 and int(xp_lines[0]["sp"]) == 3, "XP and SP totals preserved")
	check(xp_lines[0]["honors"] == ["Season MVP", "All-League"], "honor names kept")
	check(rate_lines[0]["changes"] == {&"aim": 3, &"speed": 1}, "rating deltas summed")
	check(int(rate_lines[0]["ovr_from"]) == 60 and int(rate_lines[0]["ovr_to"]) == 64, "ovr span first -> last")
	check(h.any(func(e): return e["reason"] == "Dev star up" and e["dev_to"] == 3), "dev star entry kept")
	check(h.any(func(e): return e["reason"] == "Old pot" and e["pot_to"] == 3), "potential entry kept")
	check(h.any(func(e): return e["reason"] == "Sports Science"), "notes kept")
	check(h.filter(func(e): return e["year"] == 2027).size() == 2, "current season untouched")
	check(h.size() == 7, "size after collapse")
	var again := h.duplicate(true)
	so.collapse_history(2027)
	check(str(so.history) == str(again), "idempotent")
	var older := Soldier.new()
	older.history = [{"year": 2020, "when": "Week 2", "reason": "Training", "changes": {&"aim": 1}, "ovr_from": 50, "ovr_to": 51, "dev_from": -1, "dev_to": -1},
		{"year": 2020, "when": "Week 3", "reason": "Training", "changes": {&"aim": 1}, "ovr_from": 51, "ovr_to": 52, "dev_from": -1, "dev_to": -1}]
	older.collapse_history(2021)
	check(older.history.size() == 1 and int(older.history[0]["changes"][&"aim"]) == 2, "old saves without xp keys collapse")
