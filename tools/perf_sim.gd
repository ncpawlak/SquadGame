## Simulation time: how long the match engine and the season loop take, so "sim ahead over several weeks" can be budgeted.
##   godot --headless --path . --script res://tools/perf_sim.gd -- [seasons]
## Prints: single-match time (median / p95 / max), then per season each week's wall time, the playoffs, the offseason steps and
## totals, with the number of matches played, and projects the time for 1, 4 and 10 weeks and a full season.
extends SceneTree


func _init() -> void:
	_run.call_deferred()


func _pct(a: Array, p: float) -> float:
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(float(s.size() - 1) * p), 0, s.size() - 1)]


func _run() -> void:
	var seasons := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 2
	var t_boot := Time.get_ticks_msec()
	var season := Season.new_franchise(2026, 0)
	print("league: %d teams, season built in %d ms" % [season.league.teams.size(), Time.get_ticks_msec() - t_boot])
	# single matches on the real schedule's fields, different seeds
	var times: Array = []
	var teams: Array = season.league.teams
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 40:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[(rng.randi() % (teams.size() - 1) + 1 + teams.find(a)) % teams.size()]
		var t0 := Time.get_ticks_usec()
		MatchEngine.simulate(a, b, 1000 + i)
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
	print("single match (engine only): median %.1f ms, p95 %.1f ms, max %.1f ms (n=%d)" % [_pct(times, 0.5), _pct(times, 0.95), _pct(times, 1.0), times.size()])
	var all_weeks: Array = []
	for sn in seasons:
		var week_ms: Array = []
		var matches := 0
		var s_start := Time.get_ticks_msec()
		var guard := 0
		while season.phase != Season.PHASE_OFFSEASON and guard < 60:
			guard += 1
			var label := season.week_label(season.week)
			var n := season.matches_for_week(season.week).size()
			var t0 := Time.get_ticks_msec()
			season.sim_week()
			var dt := Time.get_ticks_msec() - t0
			week_ms.append(dt)
			matches += n
			print("  season %d  %-14s %2d matches  %6d ms  (%.0f ms/match)" % [sn + 1, label, n, dt, float(dt) / maxf(n, 1)])
		var played_ms := Time.get_ticks_msec() - s_start
		var o0 := Time.get_ticks_msec()
		var steps := 0
		while season.phase == Season.PHASE_OFFSEASON and steps < 40:
			steps += 1
			season.advance_offseason()
		var off_ms := Time.get_ticks_msec() - o0
		print("season %d: %d matches, %d weeks, %.1f s played + %.1f s offseason (%d steps)" % [sn + 1, matches, week_ms.size(), played_ms / 1000.0, off_ms / 1000.0, steps])
		all_weeks.append_array(week_ms)
		if season.phase == Season.PHASE_OFFSEASON:
			season.start_next_season()
	var avg := 0.0
	for w in all_weeks:
		avg += w
	avg /= maxf(all_weeks.size(), 1)
	print("average week %.0f ms (worst %.0f ms): 1 week ~%.1f s, 4 weeks ~%.1f s, 10 weeks ~%.1f s" % [avg, _pct(all_weeks, 1.0), avg / 1000.0, avg * 4 / 1000.0, avg * 10 / 1000.0])
	quit(0)
