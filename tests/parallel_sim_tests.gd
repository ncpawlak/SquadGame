extends SceneTree
## Parallel week simulation (Season.begin_week hands fixtures to WorkerThreadPool) must change nothing:
##   godot --headless --path . --script res://tests/parallel_sim_tests.gd
## Env: SEEDS=<n> (default 3), WEEKS=<n> (weeks per extra seed, default 4). Seed 1 plays a whole season
## including the playoffs. Each seed is simmed twice from the same new franchise, once serially
## (Season.parallel_sim = false) and once on worker threads, and after every week the match results,
## box scores, standings, injuries, XP and a hash of the whole saved league state must be identical.
## Exits with code 0 if all tests pass, 1 otherwise.

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	Trades.difficulty_override = Trades.Difficulty.NORMAL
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
		var started := Time.get_ticks_msec()
		call(t)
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


## Everything a week changes that the user can see, as one comparable string.
func _digest(s: Season, fixtures: Array) -> String:
	var parts: Array[String] = []
	for m: ScheduledMatch in fixtures:
		var r := m.result
		parts.append("%s@%s %s seed=%d score=%s win=%d games=%s box=%s events=%s" % [
			m.away.abbrev, m.home.abbrev, m.stage, m.match_seed, str(r.score), r.winner_index,
			str(r.games).md5_text(), str(r.box).md5_text(), str(r.events).md5_text()])
	for row: StandingRow in s.standings():
		parts.append("%s %d-%d" % [row.team.abbrev, row.wins, row.losses])
	for inj in s.last_injuries:
		parts.append("inj %s %s %d" % [inj["team"].abbrev, inj["soldier"].id, int(inj["weeks"])])
	var xp: Array[String] = []
	for t in s.league.teams:
		for so in t.roster:
			xp.append("%d:%d:%d:%d" % [so.id, so.level, int(so.xp), so.skill_points])
	parts.append(",".join(xp).md5_text())
	parts.append(SaveSystem.to_text(s).md5_text())  # the whole league: ledger, grades, news, morale, relationships...
	return "\n".join(parts)


func _run(seed_value: int, weeks: int, parallel: bool) -> Array:
	Season.parallel_sim = parallel
	var s := Season.new_franchise(seed_value)
	var out: Array = []
	var ran_parallel := false
	var n := 0
	while s.phase != Season.PHASE_OFFSEASON and (weeks <= 0 or n < weeks):
		var fixtures: Array = s.begin_week()
		s.par_start()
		ran_parallel = ran_parallel or s.par_pending()
		for m in fixtures:
			s.play_week_match(m)
		s.finish_week()
		out.append(_digest(s, fixtures))
		n += 1
	check(ran_parallel == parallel, "seed %d: threaded=%s expected %s" % [seed_value, ran_parallel, parallel])
	return out


func _compare(seed_value: int, weeks: int) -> void:
	var t0 := Time.get_ticks_msec()
	var serial := _run(seed_value, weeks, false)
	var t1 := Time.get_ticks_msec()
	var par := _run(seed_value, weeks, true)
	var t2 := Time.get_ticks_msec()
	check(serial.size() == par.size() and serial.size() > 0, "seed %d: same number of weeks" % seed_value)
	for i in mini(serial.size(), par.size()):
		check(serial[i] == par[i], "seed %d week %d differs between serial and parallel" % [seed_value, i + 1])
	print("    seed %d: %d weeks, serial %d ms, parallel %d ms (%d cores)" % [seed_value, serial.size(), t1 - t0, t2 - t1, OS.get_processor_count()])


func test_full_season_identical() -> void:
	_compare(1, 0)


func test_other_seeds_identical() -> void:
	var seeds := int(OS.get_environment("SEEDS")) if OS.get_environment("SEEDS") != "" else 3
	var weeks := int(OS.get_environment("WEEKS")) if OS.get_environment("WEEKS") != "" else 4
	for i in range(1, seeds):
		_compare(100 + i * 37, weeks)


## The broadcast recap path: the user's fixture is kept out of the threaded batch (begin_week(serial_team)), played
## by a live engine and handed back with set_live_result; the league state must equal a plain week's. (The two
## franchises are simmed one after the other: Team/Relationships statics follow whichever season acts.)
func test_serial_team_recap_path() -> void:
	Season.parallel_sim = true
	var a := Season.new_franchise(7)
	var fa: Array = a.begin_week(a.user_team())
	a.par_start()
	check(a.par_pending(), "threaded week started")
	var mine: ScheduledMatch = null
	for m in fa:
		if m.involves(a.user_team()):
			mine = m
	check(mine != null, "user has a fixture in week 1")
	var e: MatchEngine = mine.live_engine()
	while e.step():
		pass
	mine.set_live_result(e.result())  # what the recap does: result now, XP owed
	for m in fa:
		a.play_week_match(m)
	a.finish_week()
	var ha := SaveSystem.to_text(a).md5_text()
	check(not a.par_pending(), "no threaded work left over")
	Season.parallel_sim = false
	var b := Season.new_franchise(7)
	for m in b.begin_week():
		b.play_week_match(m)
	b.finish_week()
	check(ha == SaveSystem.to_text(b).md5_text(), "recap path gives the same league state")


## A week that is begun twice (UI abandoned the first) must not leak workers or run a fixture twice.
func test_begin_twice() -> void:
	Season.parallel_sim = true
	var s := Season.new_franchise(9)
	s.begin_week()
	var fixtures: Array = s.begin_week()  # nothing runs on workers between the two prepares
	for m in fixtures:
		s.play_week_match(m)
	s.finish_week()
	var h := SaveSystem.to_text(s).md5_text()
	check(not s.par_pending(), "clean after a re-begun week")
	check(s.week == 2, "advanced one week")
	Season.parallel_sim = false
	var b := Season.new_franchise(9)
	b.begin_week()  # (begin_week prepares the week again, so the serial reference begins twice too)
	for m in b.begin_week():
		b.play_week_match(m)
	b.finish_week()
	check(h == SaveSystem.to_text(b).md5_text(), "a week begun twice equals the serial one")


## Stamina v2 on, user team on Hold lineup (then Auto): subs are decided inside the engine, so threaded weeks
## still match the serial ones, and the setting reaches only the user's team.
func _run_subs(hold: bool, parallel: bool) -> Array:
	MatchEngine.stamina_v2 = true
	Season.parallel_sim = parallel
	var s := Season.new_franchise(5)
	s.settings.sim_subs_hold = hold
	var out: Array = []
	var user := s.user_team()
	var user_subs := 0
	var all_subs := 0
	for w in 3:
		var fixtures: Array = s.begin_week()
		s.par_start()
		for m in fixtures:
			s.play_week_match(m)
		for m: ScheduledMatch in fixtures:
			for sb in m.result.subs:
				all_subs += 1
				if m.result.teams[sb["team"]] == user:
					user_subs += 1
		s.finish_week()
		out.append(_digest(s, fixtures))
	MatchEngine.stamina_v2 = false
	check(all_subs > 0, "AI teams made substitutions (hold=%s)" % hold)
	if hold:
		check(user_subs == 0, "hold lineup: the user's team never substituted")
	return out + [str(user_subs)]


func test_subs_serial_equals_parallel() -> void:
	for hold in [false, true]:
		var a := _run_subs(hold, false)
		var b := _run_subs(hold, true)
		check(a == b, "serial and parallel weeks identical with substitutions (hold=%s)" % hold)
