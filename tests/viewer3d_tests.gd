extends SceneTree
## 3D match viewer determinism (fast): a match played through MatchViewer3D's own driving loop (real-time
## accumulator, pauses, speed changes, intermission cards, Sim to End) must yield exactly the MatchResult that
## MatchEngine.simulate gives for the same seed. The viewer only reads the engine, so nothing may move.
## Run: godot --headless --path . --script res://tests/viewer3d_tests.gd

var _failures := 0
var _passes := 0
var _season: Season


func _init() -> void:
	Season.fixture_teams = 5
	Season.backfill_careers = false
	Season.seed_records = false
	_season = Season.new_franchise(7, 0)
	_run.call_deferred()


func _run() -> void:
	# A match that goes the distance (all three modes) plus a plain two-game one.
	var m: ScheduledMatch = _season.matches_for_week(1)[0]
	for want_games in [3, 2]:
		m.match_seed = _seed_with_games(m, want_games)
		var want := _signature(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
		for mode in ["watch_5x", "watch_mixed", "sim_to_end", "sim_after_card"]:
			var got := await _through_viewer(m, mode)
			_check(got == want, "%d-game match through viewer (%s) equals MatchEngine.simulate" % [want_games, mode])
			if got != want:
				printerr("  want %s\n  got  %s" % [want.left(160), got.left(160)])
	print("Viewer3D tests: %d passed, %d failed" % [_passes, _failures])
	quit(1 if _failures > 0 else 0)


func _seed_with_games(m: ScheduledMatch, games: int) -> int:
	for s in range(1, 400):
		var r := MatchEngine.simulate(m.home, m.away, s, m.field(), m.weather(), Market.crowd_edge(m.home))
		if r.games.size() == games:
			return s
	return m.match_seed


func _through_viewer(m: ScheduledMatch, mode: String) -> String:
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.setup(m)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	var out := {"r": null}
	v.finished.connect(func(r): out["r"] = r)
	root.add_child(v)
	await process_frame
	var dt := 1.0 / 60.0
	var frames := 0
	var guard := 0
	while out["r"] == null and guard < 400000:
		guard += 1
		match mode:
			"watch_5x":
				v.set_speed(5.0)
			"watch_mixed":
				if guard % 700 == 0:
					v.set_speed(MatchViewer3D.SPEEDS[(guard / 700) % 4])
				if guard % 500 == 100:
					v.toggle_pause()
				if guard % 500 == 160 and v.paused:
					v.toggle_pause()
				if guard % 900 == 0:
					v.set_view((guard / 900) % 4)
			"sim_to_end":
				if guard == 600:
					v.sim_to_end()
			"sim_after_card":
				v.set_speed(5.0)
				if v.engine.game_number() == 2 and guard % 50 == 0 and not v._hold:
					v.sim_to_end()
		v.advance(dt)
		if v._hold and v.hud.card.visible:
			frames += 1
			if frames > 3:  # let the card sit a moment, then press Continue
				frames = 0
				v.continue_from_card()
	var res: MatchResult = out["r"]
	m.set_live_result(res)  # the hub does this: takes the warm-up off again
	v.queue_free()
	await process_frame
	return _signature(res) if res != null else "NO RESULT"


func _signature(r: MatchResult) -> String:
	var parts: Array[String] = ["%d|%s|%s" % [r.winner_index, r.score, "".join(r.games.map(func(g): return str(g["score"])))]]
	parts.append("".join(r.events))
	var ids := r.box.keys()
	ids.sort()
	for id in ids:
		var line: Dictionary = r.box[id]
		var keys := line.keys()
		keys.sort()
		parts.append("%d:%s" % [id, ",".join(keys.map(func(k): return "%s=%s" % [k, str(line[k])]))])
	parts.append(str(r.mvp_id))
	return "\n".join(parts).md5_text()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
		print("  ok   ", what)
	else:
		_failures += 1
		printerr("  FAIL ", what)
