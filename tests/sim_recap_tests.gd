extends SceneTree
## Sim recap: simming the week with your own match unplayed shows the broadcast recap (victory screens, recap mode) before the
## results; the match result is the same one the plain sim gives; with the setting off no recap appears.
## Run: godot --headless --path . --script res://tests/sim_recap_tests.gd

var _fail := 0
var _hub


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _recap_node() -> BroadcastVictory:
	for c in _hub.get_children():
		if c is BroadcastVictory:
			return c
	return null


func _run() -> void:
	Season.backfill_careers = false
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5:
		await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	_hub = app.screen
	for i in 10:
		await process_frame
	var season: Season = _hub.season
	if season.preseason_camp:
		season.close_preseason_camp()
	season.prepare_week()
	var m: ScheduledMatch = _hub.user_match_this_week()
	_check(m != null and not m.is_played(), "the user has a match to sim this week")
	# what the plain sim would give
	var want := MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home))

	season.settings.viewer_recap = true
	var week := season.week
	_hub.sim_week()
	var v: BroadcastVictory = null
	for i in 4000:
		await process_frame
		v = _recap_node()
		if v != null:
			break
	_check(v != null, "the recap appears when simming your own match")
	if v != null:
		_check(v.recap, "it is in recap mode (no celebration beat)")
		for i in 30:
			await process_frame
		v._continue()
	for i in 4000:
		await process_frame
		if not _hub.simming:
			break
	_check(not _hub.simming and season.week == week + 1, "the week finished after the recap")
	_check(m.is_played() and m.result.score == want.score and m.result.mvp_id == want.mvp_id, "the recap's match is the same result the plain sim gives")

	# next week with the setting off: no recap node ever shows
	season.settings.viewer_recap = false
	var m2: ScheduledMatch = _hub.user_match_this_week()
	_hub.sim_week()
	var saw := false
	for i in 4000:
		await process_frame
		if _recap_node() != null:
			saw = true
		if not _hub.simming and (m2 == null or m2.is_played()):
			break
	_check(not saw, "no recap with the setting off")
	print("sim_recap_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
