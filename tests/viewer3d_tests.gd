extends SceneTree
## 3D match viewer determinism (fast): a match played through MatchViewer3D's own driving loop (real-time
## accumulator, pauses, speed changes, intermission cards, Sim to End) must yield exactly the MatchResult that
## MatchEngine.simulate gives for the same seed. The viewer only reads the engine, so nothing may move.
## Run: godot --headless --path . --script res://tests/viewer3d_tests.gd

var _failures := 0
var _passes := 0
var _season: Season


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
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
		for mode in ["watch_5x", "watch_mixed", "sim_to_end", "sim_after_card", "intro_play", "intro_skip", "intro_sim", "replay_play", "replay_skip", "replay_sim"]:
			var got := await _through_viewer(m, mode)
			_check(got == want, "%d-game match through viewer (%s) equals MatchEngine.simulate" % [want_games, mode])
			if got != want:
				printerr("  want %s\n  got  %s" % [want.left(160), got.left(160)])
	_kit_checks()
	await _clutch_checks(m)
	print("Viewer3D tests: %d passed, %d failed" % [_passes, _failures])
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
	quit(1 if _failures > 0 else 0)


## Clutch moment: trigger rule, ease envelope, scale returns to 1.0, and the watched result is unchanged.
func _clutch_checks(m: ScheduledMatch) -> void:
	var S := MatchViewer3D
	_check(S.is_clutch_kill(true, 3, 0, false), "clutch: team wipe triggers")
	_check(S.is_clutch_kill(false, 1, 0, false), "clutch: 1vN win triggers")
	_check(S.is_clutch_kill(false, 4, 2, true), "clutch: match-ending kill triggers")
	_check(not S.is_clutch_kill(false, 4, 3, false), "clutch: an ordinary kill does not")
	_check(S.clutch_envelope(-1.0) == 0.0 and S.clutch_envelope(S.CLUTCH_S) == 0.0, "clutch: envelope off outside the window")
	_check(S.clutch_envelope(0.6) == 1.0 and S.clutch_envelope(0.1) > 0.0 and S.clutch_envelope(0.1) < 1.0, "clutch: envelope eases in and holds")
	m.match_seed = _seed_with_games(m, 3)
	var want := _signature(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.setup(m)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	var out := {"r": null}
	v.finished.connect(func(r): out["r"] = r)
	root.add_child(v)
	await process_frame
	v.set_speed(5.0)
	var min_scale := 1.0
	var guard := 0
	var ok_scale := true
	while out["r"] == null and guard < 400000:
		guard += 1
		v.advance(1.0 / 60.0)
		min_scale = minf(min_scale, v.clutch_time_scale())
		if not v.clutch_active() and v.clutch_time_scale() != 1.0:
			ok_scale = false
		if v.victory != null:
			v.victory._process(1.0 / 60.0)
			if v._vstage_live:
				v.vstage.update(1.0 / 60.0)
			if guard % 60 == 0:
				v.victory._advance()
		elif v._hold and v.hud.card.visible and guard % 8 == 0:
			v.continue_from_card()
	_check(v.clutch_count > 0, "clutch: triggered %d times in a full match" % v.clutch_count)
	_check(is_equal_approx(min_scale, S.CLUTCH_SCALE), "clutch: time scale reaches %.2f (min %.3f)" % [S.CLUTCH_SCALE, min_scale])
	_check(ok_scale and not v.clutch_active() and v.clutch_time_scale() == 1.0, "clutch: time scale returns to 1.0")
	_check(out["r"] != null and _signature(out["r"]) == want, "clutch: watched result equals the simmed result")
	m.set_live_result(out["r"])
	if is_instance_valid(v):
		v.queue_free()


## Kit colours: home keeps its primary, away wears its secondary, and a clash is nudged apart.
func _kit_checks() -> void:
	var h := Team.new()
	h.color = Color("#1669a4")
	h.color2 = Color("#f4f4f4")
	var a := Team.new()
	a.color = Color("#d97732")
	a.color2 = Color("#1a6fa8")   # secondary almost the same blue as home's primary
	var o := TeamKit.outfits(h, a)
	_check(o[0]["main"].is_equal_approx(TeamKit.kit(h.color)), "kit: home wears its primary colour")
	_check(TeamKit.delta_e(o[0]["main"], o[1]["main"]) >= TeamKit.MIN_DELTA_E, "kit: clashing away kit is nudged apart (dE %.1f)" % TeamKit.delta_e(o[0]["main"], o[1]["main"]))
	a.color2 = Color("#4b9d3a")
	o = TeamKit.outfits(h, a)
	var gap := absf(TeamKit._lab(o[0]["main"]).x - TeamKit._lab(o[1]["main"]).x)
	_check(TeamKit.delta_e(o[0]["main"], o[1]["main"]) >= TeamKit.MIN_DELTA_E and gap >= TeamKit.MIN_DELTA_L, "kit: away main differs in colour (dE) and lightness (L* gap %.0f)" % gap)
	_check(absf(o[1]["main"].h - TeamKit.kit(a.color2).h) < 0.02, "kit: the away secondary's hue is kept when only lightness is adjusted")
	_check(TeamKit.delta_e(o[1]["main"], o[1]["trim"]) >= TeamKit.MIN_TRIM_DELTA_E, "kit: trim stands out from the main kit")


func _seed_with_games(m: ScheduledMatch, games: int) -> int:
	for s in range(1, 400):
		var r := MatchEngine.simulate(m.home, m.away, s, m.field(), m.weather(), Market.crowd_edge(m.home))
		if r.games.size() == games:
			return s
	return m.match_seed


func _through_viewer(m: ScheduledMatch, mode: String) -> String:
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.intro_enabled = mode.begins_with("intro_")
	v.replay_enabled = mode.begins_with("replay_")
	v.setup(m)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	var out := {"r": null, "n": 0}
	v.finished.connect(func(r):
		out["r"] = r
		out["n"] += 1)
	root.add_child(v)
	await process_frame
	var dt := 1.0 / 60.0
	var frames := 0
	var intro_frames := 0
	var replay_frames := 0
	var guard := 0
	while out["r"] == null and guard < 400000:
		guard += 1
		if v.intro != null:
			# the broadcast intro: the engine must not step while it plays
			intro_frames += 1
			_check(v.engine.clock_s() == 0.0 and v.engine.game_number() == 0, "%s: engine untouched during the intro" % mode) if intro_frames % 100 == 1 else null
			if mode == "intro_sim" and intro_frames == 40:
				v.sim_to_end()
			elif mode == "intro_skip" and intro_frames == 30:
				v.intro._skip()
			v.advance(dt)   # held: must not step
			if v.intro != null:
				v.intro._process(dt)
				if v.intro != null and v.istage != null:
					v.istage.seek(v.intro.time())
			continue
		if v._rp != MatchViewer3D.Replay.NONE:
			# a round replay: the engine must not step while it plays
			replay_frames += 1
			var g0 := v.engine.game_number()
			var t0 := v.engine.clock_s()
			if mode == "replay_skip" and replay_frames % 40 == 5:
				v.skip_replay()
			elif mode == "replay_sim" and replay_frames == 100:
				v.sim_to_end()
			v.advance(dt)
			v._replay_frame(dt)
			if v._rp != MatchViewer3D.Replay.NONE:
				_check(v.engine.game_number() == g0 and v.engine.clock_s() == t0, "%s: engine untouched during a replay" % mode) if replay_frames % 100 == 1 else null
			continue
		match mode:
			"watch_5x", "intro_play", "intro_skip", "intro_sim", "replay_play", "replay_skip", "replay_sim":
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
		if v.victory != null:
			# the victory screen: run it (full length in watch_5x, skipped in the other modes), then Continue
			frames += 1
			v.victory._process(dt)
			if v._vstage_live:
				v.vstage.update(dt)
			if mode in ["watch_5x", "intro_play", "replay_play"] and frames == 900:
				v.victory._advance()   # past the end of the leaders slide: Continue
			elif mode not in ["watch_5x", "intro_play", "replay_play"] and frames == 20:
				v.victory._advance()   # first press skips to the leaders slide
				v.victory._advance()   # too early to continue: ignored
			elif mode not in ["watch_5x", "intro_play", "replay_play"] and frames == 120:
				v.victory._advance()
			if frames > 1000:
				break
			continue
		if v._hold and v.hud.card.visible:
			frames += 1
			if frames > 3:  # let the card sit a moment, then press Continue
				frames = 0
				v.continue_from_card()
	var res: MatchResult = out["r"]
	if v.victory != null:
		v.victory._advance()   # extra presses after Continue must not finish the match twice
		v.continue_from_card()
	_check(out["n"] == 1, "finished fired exactly once (%s, %d)" % [mode, out["n"]])
	var instant := mode == "sim_to_end" or mode == "sim_after_card" or mode == "intro_sim" or mode == "replay_sim"
	if mode.begins_with("replay_"):
		var played: int = v.replays_played
		if mode == "replay_play":
			_check(played >= 2, "replay_play: replays played before the cards (%d)" % played)
		elif mode == "replay_sim":
			_check(played == 0 and replay_frames >= 100, "replay_sim: Sim to End dropped the running replay (%d played)" % played)
	_check((v.victory == null) == instant, "%s: victory screen %s" % [mode, "skipped by Sim to End" if instant else "played"])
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
