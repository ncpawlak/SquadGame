extends SceneTree
## Offseason scrimmage tests (logic and XP; the screens are covered by franchise_smoke):
##   godot --headless --path . --script res://tests/scrimmage_tests.gd
## Exits with code 0 if all tests pass, 1 otherwise. ONLY=test_a,test_b runs a subset.

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	Season.fixture_teams = 5
	Season.backfill_careers = false
	Season.seed_records = false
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
		call(t)
		print("  %s  %s" % ["PASS" if _failures == before else "FAIL", t])
		if _failures == before:
			_passes += 1
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _camp_season(seed_value := 4101) -> Season:
	return Season.new_franchise(seed_value, 0, 2026, true)


## A played scrimmage between the balanced fives, with the box lines the caller can rewrite.
func _played(s: Season) -> Array:
	var split := Scrimmage.balanced_split(s.user_team())
	var m := s.scrimmage_match(split[0], split[1])
	return [m, m.play()]


## Sets one stat of every player's line, then the given ones.
func _set_lines(r: MatchResult, key: String, base: float, special := {}) -> void:
	for id in r.box:
		r.box[id][key] = special.get(id, base)


func _sorted_ids(r: MatchResult) -> Array:
	var all: Array = []
	for i in 2:
		for u in r.players_used(i):
			all.append(u["soldier"])
	all.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr() if a.best_ovr() != b.best_ovr() else a.id < b.id)
	return all.map(func(x: Soldier): return x.id)


func test_breakout_rules() -> void:
	var s := _camp_season()
	var r: MatchResult = _played(s)[1]
	var order := _sorted_ids(r)
	check(order.size() == 10, "ten players played")
	var low: int = order[7]   # 8th of 10 by OVR: bottom half
	var high: int = order[1]  # 2nd of 10: top half
	for id in order:
		r.soldiers[id].dev = 2
	# A bottom-half kill leader with a clear lead breaks out.
	_set_lines(r, "kills", 2.0, {low: 9.0})
	_set_lines(r, "hill_s", 0.0)
	var hit := Scrimmage.find_breakout(r)
	check(not hit.is_empty() and hit["soldier"].id == low and hit["category"] == &"kills", "bottom-half kill leader breaks out")
	check(hit["rank"] == 8 and hit["players"] == 10 and int(hit["value"]) == 9 and int(hit["runner_up"]) == 2, "rank, value and runner-up are reported")
	# A top-half leader does not.
	_set_lines(r, "kills", 2.0, {high: 9.0})
	check(Scrimmage.find_breakout(r).is_empty(), "a top-OVR leader is just doing his job")
	# A tie for the lead gives nothing.
	_set_lines(r, "kills", 2.0, {low: 9.0, order[8]: 9.0})
	check(Scrimmage.find_breakout(r).is_empty(), "a tie gives no breakout")
	# A narrow lead gives nothing.
	_set_lines(r, "kills", 8.0, {low: 9.0})
	check(Scrimmage.find_breakout(r).is_empty(), "the lead has to be clear")
	# dev 4 has no room.
	_set_lines(r, "kills", 2.0, {low: 9.0})
	r.soldiers[low].dev = Soldier.DEV_MAX
	check(Scrimmage.find_breakout(r).is_empty(), "a 4-star player has no room")
	r.soldiers[low].dev = 2
	# Hill time counts too, and the bigger OVR gap wins when both qualify.
	_set_lines(r, "kills", 2.0, {order[6]: 9.0})
	_set_lines(r, "hill_s", 5.0, {order[9]: 40.0})
	hit = Scrimmage.find_breakout(r)
	check(not hit.is_empty() and hit["soldier"].id == order[9] and hit["category"] == &"hill", "the bigger OVR gap wins (%s)" % str(hit.get("category")))
	_set_lines(r, "kills", 0.0)
	_set_lines(r, "hill_s", 0.0)
	check(Scrimmage.find_breakout(r).is_empty(), "nobody led anything: no breakout")


func test_xp_matches_a_normal_match_plus_green_bonus() -> void:
	var s := _camp_season(4102)
	var user := s.user_team()
	var pair := _played(s)
	var m: ScheduledMatch = pair[0]
	var r: MatchResult = pair[1]
	var green_playing: Soldier = null
	for u in r.players_used(0) + r.players_used(1):
		if user.green_team.has(u["soldier"]):
			green_playing = u["soldier"]
	# Force at least one Green Team player into the ten by rebuilding the fives if needed.
	if green_playing == null:
		var pool := Scrimmage.healthy_pool(user)
		var five_a: Array = pool.slice(0, 4) + [user.green_team[0]]
		var five_b: Array = pool.slice(4, 9)
		m = s.scrimmage_match(five_a, five_b)
		r = m.play()
		green_playing = user.green_team[0]
	var plain: Soldier = null
	for u in r.players_used(0) + r.players_used(1):
		if not user.green_team.has(u["soldier"]):
			plain = u["soldier"]
	var snap := {}
	for id in r.soldiers:
		snap[id] = [r.soldiers[id].xp, r.soldiers[id].level]
	var report := s.finish_scrimmage(m, r)
	check(not report.is_empty() and s.camp.scrimmage == report, "the report is kept on the camp")
	for who in [plain, green_playing]:
		var idx := 0 if r.starters[0].has(who.id) else 1
		var line: Dictionary = r.box[who.id]
		var impact := maxf(0.0, MatchResult.impact(line) / maxf(1.0, float(line.get("games", 1)))) * Progression.MATCH_IMPACT_XP_SCALE * Facilities.gear_mult(r.teams[idx])
		var want := Progression.MATCH_BASE_XP + impact + (Progression.MATCH_WIN_XP if idx == r.winner_index else 0.0) + (Progression.MVP_XP if who.id == r.mvp_id else 0.0)
		if who == green_playing:
			want += Scrimmage.GREEN_BONUS_XP
		var got: int = report["xp"][who.id]["xp"]
		check(got == roundi(want * Progression.xp_multiplier(who)), "%s earned %d, expected %d" % [who.short_name(), got, roundi(want * Progression.xp_multiplier(who))])
	check(report["xp"].size() == 10, "only the ten who played get XP")
	var sat_out := user.org().filter(func(x: Soldier): return not r.soldiers.has(x.id))
	check(sat_out.size() == 6 and sat_out.all(func(x: Soldier): return not report["xp"].has(x.id)), "the six who sat out get nothing")


func test_nothing_is_recorded() -> void:
	var s := _camp_season(4103)
	var user := s.user_team()
	var before := {}
	for x in user.org():
		before[x.id] = [var_to_str(x.career), x.season_lines.size(), x.split_career.size(), x.fatigue, x.injury_weeks]
	var played_before := 0
	for wk in s.schedule:
		for m in (wk if wk is Array else [wk]):
			if m is ScheduledMatch and m.is_played():
				played_before += 1
	var report := s.quick_sim_scrimmage()
	check(not report.is_empty(), "quick sim ran")
	for x in user.org():
		var now: Array = [var_to_str(x.career), x.season_lines.size(), x.split_career.size(), x.fatigue, x.injury_weeks]
		check(now == before[x.id], "%s: no career, season or split lines, no fatigue, no injury" % x.short_name())
	var played_after := 0
	for wk in s.schedule:
		for m in (wk if wk is Array else [wk]):
			if m is ScheduledMatch and m.is_played():
				played_after += 1
	check(played_after == played_before, "no league fixture recorded")
	var any_scrimmage_log := false
	for x in user.org():
		if not x.history.is_empty() and x.history[-1]["reason"] == "Scrimmage":
			any_scrimmage_log = true
	check(any_scrimmage_log, "the XP is logged as Scrimmage")


func test_quick_sim_never_breaks_out_and_is_once_per_camp() -> void:
	var s := _camp_season(4104)
	var user := s.user_team()
	check(s.scrimmage_block() == "", "scrimmage is available in camp")
	var devs := {}
	for x in user.org():
		devs[x.id] = x.dev
	var report := s.quick_sim_scrimmage()
	check(report["breakout"].is_empty() and report["allow_breakout"] == false, "quick sim: no breakout")
	check(user.org().all(func(x: Soldier): return x.dev == devs[x.id]), "quick sim: nobody's dev stars moved")
	check(s.scrimmage_block() != "" and s.quick_sim_scrimmage().is_empty(), "one scrimmage per camp")
	var hurt := Season.new_franchise(4105, 0, 2026, true)
	var u2 := hurt.user_team()
	for i in 8:
		u2.org()[i].injury_weeks = 3
	check(hurt.scrimmage_block().contains("healthy") and hurt.quick_sim_scrimmage().is_empty(), "fewer than 10 healthy players: refused")
	var closed := Season.new_franchise(4106)
	check(closed.scrimmage_block() != "", "no scrimmage outside camp")


func test_a_breakout_lands_on_the_camp_report() -> void:
	var s := _camp_season(4107)
	var user := s.user_team()
	var pair := _played(s)
	var m: ScheduledMatch = pair[0]
	var r: MatchResult = pair[1]
	var order := _sorted_ids(r)
	var lucky: Soldier = r.soldiers[order[8]]
	for id in order:
		r.soldiers[id].dev = 2
	_set_lines(r, "kills", 2.0, {lucky.id: 12.0})
	_set_lines(r, "hill_s", 0.0)
	var report := s.finish_scrimmage(m, r)
	var b: Dictionary = report["breakout"]
	check(not b.is_empty() and b["soldier"] == lucky and lucky.dev == 3 and b["from"] == 2 and b["to"] == 3, "the standout gains a dev star")
	check(String(b["quote"]).contains("stood out") and String(b["standout"]).contains("Most kills") and String(b["note"]).contains("9th"), "card text: %s | %s | %s" % [b["quote"], b["standout"], b["note"]])
	var before_pts := lucky.stats.duplicate()
	s.confirm_camp()
	var res := s.camp.result_for(user, lucky)
	check(res.get("dev_up", false) and res["dev_from"] == 2 and res["dev_to"] == 3 and String(res["quote"]) != "", "the camp report row carries the breakout")
	check(not s.camp.team_results(user).values().any(func(x: Dictionary): return x["soldier"] != lucky and x.get("dev_up", false)), "only one breakout per camp")
	var gained := 0
	for st in Stats.ALL:
		gained += lucky.stats[st] - before_pts[st]
	check(gained == res["points"], "the breakout adds no bonus rating points (%d vs %d)" % [gained, res["points"]])
	s.close_preseason_camp()
	check(s.camp.breakouts.has(user) and not s.preseason_camp, "closing camp keeps the breakout and runs the AI stand-ins")


func test_ai_stand_in_is_deterministic_and_rare() -> void:
	var s := _camp_season(4108)
	var ai := s.league.teams.filter(func(t: Team): return not t.user_controlled)
	var team: Team = ai[0]
	var a := Season.new_franchise(4108, 0, 2026, true)
	var ta: Team = a.league.teams.filter(func(t: Team): return t.abbrev == team.abbrev)[0]
	var rng1 := RandomNumberGenerator.new()
	rng1.seed = 5
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 5
	var xp_before := {}
	for x in team.org():
		xp_before[x.id] = [x.xp, x.level]
	Scrimmage.ai_equivalent(s, team, rng1)
	Scrimmage.ai_equivalent(a, ta, rng2)
	var same := true
	for i in team.org().size():
		same = same and team.org()[i].xp == ta.org()[i].xp and team.org()[i].level == ta.org()[i].level and team.org()[i].dev == ta.org()[i].dev
	check(same, "same seed, same stand-in")
	var played := 0
	for x in team.org():
		if [x.xp, x.level] != xp_before[x.id]:
			played += 1
	check(played == 10, "the ten best get XP (%d)" % played)
	# Across many draws the rate stays near the configured chance and only lands on bottom-half, dev < 4 players.
	var hits := 0
	var n := 400
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var sims: Array = [Season.new_franchise(4200, 0, 2026, true), Season.new_franchise(4201, 0, 2026, true), Season.new_franchise(4202, 0, 2026, true)]
	for i in n:
		var c := Camp.make(2026)
		var sim: Season = sims[i % 3]
		sim.camp = c
		var t: Team = sim.league.teams[1 + i % 4]
		for x in t.org():
			x.dev = 2
		Scrimmage.ai_equivalent(sim, t, rng)
		if c.breakouts.has(t):
			hits += 1
			var pick: Soldier = c.breakouts[t]["soldier"]
			var ranked := Scrimmage.balanced_split(t)
			var top: Array = (ranked[0] + ranked[1]).map(func(x: Soldier): return x.id)
			check(top.has(pick.id) and pick.dev == 3, "the stand-in's breakout is a player on the floor with a new star")
	var rate := float(hits) / float(n)
	check(rate > Scrimmage.AI_BREAKOUT_CHANCE * 0.5 and rate < Scrimmage.AI_BREAKOUT_CHANCE * 1.6, "stand-in rate %.3f is near %.2f" % [rate, Scrimmage.AI_BREAKOUT_CHANCE])
