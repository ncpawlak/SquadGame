## UI and season-layer cost (the sim engine itself is perf_sim.gd's business).
##   godot --headless --path . --script res://tools/perf_ui.gd -- [season|ui|all]
## season: week sim time over one full seeded season plus the per-call cost of the read helpers the UI hits every refresh
##         (standings, matches_for, regular_matches, record_text, news, storylines), then a checksum of every result so a
##         refactor can be shown to leave the season identical.
## ui:     builds the hub for a seeded franchise and times each tab, each sub-view, the heaviest pages and the tab-switch loop
##         (cold first build vs warm repeat, plus the node count), at mid-season so tables are populated.
## Headless has no renderer, so this is script + node-construction cost, not draw cost.
extends SceneTree

var _mode := "all"
var _rows: Array = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_mode = args[0]
	_run.call_deferred()


func _time(label: String, f: Callable, reps := 1) -> float:
	var t0 := Time.get_ticks_usec()
	for i in reps:
		f.call()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / reps
	print("  %-46s %9.3f ms%s" % [label, ms, "" if reps == 1 else "  (x%d avg)" % reps])
	return ms


func _count_nodes(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count_nodes(ch)
	return c


func _run() -> void:
	if _mode == "season" or _mode == "all":
		_season_part()
	if _mode == "ui" or _mode == "all":
		await _ui_part()
	quit(0)


func _season_part() -> void:
	print("== season layer ==")
	var s := Season.new_franchise(2026, 0)
	var check := 0
	var week_ms := 0.0
	var read_check := 0
	var weeks := 0
	var user := s.user_team()
	while s.phase != Season.PHASE_OFFSEASON and weeks < 60:
		weeks += 1
		var t0 := Time.get_ticks_usec()
		s.sim_week()
		week_ms += (Time.get_ticks_usec() - t0) / 1000.0
	print("  season sim: %d weeks, %.0f ms total, %.0f ms/week" % [weeks, week_ms, week_ms / maxf(weeks, 1)])
	for m in s.regular_matches():
		if m.is_played():
			check = hash([check, m.home.abbrev, m.away.abbrev, m.points_for(m.home), m.points_for(m.away), m.games_for(m.home)])
	for r in s.standings():
		check = hash([check, r.team.abbrev, r.wins, r.losses, r.rank, r.streak, r.last5, r.points_for])
	check = hash([check, s.champion.abbrev if s.champion else "", s.news.size() if "news" in s and s.news != null and s.news.has_method("size") else 0])
	print("  season results checksum: %d" % check)
	_time("standings()", func(): s.standings(), 200)
	_time("regular_matches()", func(): s.regular_matches(), 2000)
	_time("matches_for(user)", func(): s.matches_for(user), 2000)
	_time("record_text(user)", func(): s.record_text(user), 200)
	_time("matches_for_week(w)", func(): s.matches_for_week(5), 5000)
	_time("division_standings(div)", func(): s.division_standings(s.divisions()[0]), 200) if s.has_divisions() else null
	var o0 := Time.get_ticks_usec()
	var steps := 0
	while s.phase == Season.PHASE_OFFSEASON and steps < 40:
		steps += 1
		s.advance_offseason()
	print("  offseason (%d steps): %.0f ms" % [steps, (Time.get_ticks_usec() - o0) / 1000.0])


func _hub() -> Control:
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	await process_frame
	return app.screen


func _frame_ms(hub: Control, f: Callable) -> Array:
	var t0 := Time.get_ticks_usec()
	f.call()
	var t1 := Time.get_ticks_usec()
	await process_frame
	await process_frame
	return [(t1 - t0) / 1000.0, (Time.get_ticks_usec() - t0) / 1000.0, _count_nodes(hub)]


func _ui_part() -> void:
	print("== UI ==")
	var hub = await _hub()
	# mid-season: close camp, play a few weeks so tables, feeds and stories have content
	var s: Season = hub.season
	s.close_preseason_camp()
	for i in 6:
		s.sim_week()
	hub.refresh()
	await process_frame
	await process_frame
	print("  nodes in hub after refresh: %d" % _count_nodes(hub))
	for i in hub.TABS.size():
		var cold: Array = await _frame_ms(hub, func(): hub.select_tab(i))
		var warm: Array = await _frame_ms(hub, func(): hub.select_tab(i))
		print("  tab %-10s first %7.2f ms (+frames %7.2f)  repeat %7.2f ms (+frames %7.2f)  nodes %d" % [hub.TABS[i], cold[0], cold[1], warm[0], warm[1], warm[2]])
	# sub-views
	for pair in [[hub.Tab.TEAM, "TEAM_VIEWS", "_pick_team_view"], [hub.Tab.LEAGUE, "LEAGUE_VIEWS", "_pick_league_view"], [hub.Tab.PERSONNEL, "PERS_VIEWS", "_pick_personnel_view"]]:
		hub.select_tab(pair[0])
		await process_frame
		var views: Array = hub.get(pair[1])
		for v in views.size():
			var r: Array = await _frame_ms(hub, func(): hub.call(pair[2], v))
			print("  %-9s view %-14s %7.2f ms (+frames %7.2f)  nodes %d" % [hub.TABS[pair[0]], str(views[v]), r[0], r[1], r[2]])
	# tab switching loop: the churn the user sees paging through tabs
	var t0 := Time.get_ticks_usec()
	for k in 3:
		for i in hub.TABS.size():
			hub.select_tab(i)
			await process_frame
	print("  tab-switch loop (3 rounds x 6 tabs, incl. frames): %.1f ms" % [(Time.get_ticks_usec() - t0) / 1000.0])
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	# whole-hub rebuild
	var rr: Array = await _frame_ms(hub, func(): hub.refresh())
	print("  hub.refresh(): %7.2f ms (+frames %7.2f)" % [rr[0], rr[1]])
	var rr2: Array = await _frame_ms(hub, func(): hub.refresh())
	print("  hub.refresh() again: %7.2f ms (+frames %7.2f)" % [rr2[0], rr2[1]])
	# pages
	var team: Team = s.user_team()
	var p: Soldier = team.roster[0]
	var list := [
		["Finances", hub.club.finances], ["Market & Buzz", hub.club.market_buzz], ["Facilities", hub.club.facilities],
		["Player", func(): return hub.pages.player(p)],
	]
	for pg in list:
		var r: Array = await _frame_ms(hub, func(): hub.open(pg[0], pg[1]))
		hub.go_back()
		await process_frame
		print("  page %-26s %7.2f ms (+frames %7.2f)  nodes %d" % [pg[0], r[0], r[1], r[2]])
	hub.app.queue_free()
