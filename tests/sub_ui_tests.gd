extends SceneTree
## Stamina UI (fast): the sub screen's state machine, the viewer rebuilding its actors after a break (watched == engine run with the
## same decisions, both flag states), the top-5 leaders and the all-players post-game rows.
## Run: godot --headless --path . --script res://tests/sub_ui_tests.gd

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
	MatchEngine.stamina_v2 = true
	var m: ScheduledMatch = _season.matches_for_week(1)[0]
	m.match_seed = _seed_with_games(m, 3)
	await _state_machine(m)
	# Same decisions through the viewer as through the bare engine, in both manual flavours.
	for mode in ["swap_two", "auto_pick"]:
		var want := _signature(_engine_run(m, mode))
		var got := await _viewer_run(m, mode, true)
		_check(got == want, "viewer (%s, user team manual) equals the engine run with the same decisions" % mode)
		if got != want:
			printerr("  want %s\n  got  %s" % [want, got])
	# User team unset: everyone auto, as a simmed match: must equal MatchEngine.simulate.
	var sim := _signature(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
	var got_auto := await _viewer_run(m, "none", false)
	_check(got_auto == sim, "viewer with no manual team equals MatchEngine.simulate (flag on)")
	# Sim to End while the sub screen is open: the rule decides, the result equals the auto sim.
	var got_sim := await _viewer_run(m, "sim_at_screen", true)
	_check(got_sim == sim, "Sim to End from the sub screen equals the auto sim")
	_result_checks(m)
	# Flag off: no sub screen, the viewer plays as before.
	MatchEngine.stamina_v2 = false
	var off_want := _signature(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
	var off_got := await _viewer_run(m, "none", true)
	_check(off_got == off_want, "flag off: viewer with a user team equals simulate and never shows the sub screen")
	MatchEngine.stamina_v2 = true
	print("Sub UI tests: %d passed, %d failed" % [_passes, _failures])
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
	quit(1 if _failures > 0 else 0)


# --- the screen ---------------------------------------------------------------------------------------

func _to_break(m: ScheduledMatch, modes: Array[int]) -> MatchEngine:
	var e := m.live_engine()
	e.team_sub_mode = modes
	var guard := 0
	while not e.awaiting_lineup() and e.step() and guard < 200000:
		guard += 1
	return e


func _state_machine(m: ScheduledMatch) -> void:
	var e := _to_break(m, [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO])
	_check(e.awaiting_team(0) and not e.awaiting_team(1), "engine waits at the break for the manual team only")
	var sc := SubScreen.new()
	root.add_child(sc)
	sc.setup(e, 0, Color("#38bdf8"))
	var fired := {"n": 0}
	sc.confirmed.connect(func(): fired["n"] += 1)
	await process_frame
	_check(sc.starter_cards.size() == 5, "screen shows the starting five (%d cards)" % sc.starter_cards.size())
	_check(sc.bench_cards.size() == sc.info["bench"].size() and sc.bench_cards.size() >= 1, "screen shows the bench (%d)" % sc.bench_cards.size())
	var slots: Array = sc.starter_cards.keys()
	# select starter, deselect, reselect
	sc.pick_starter(slots[0])
	_check(sc.selected_slot == slots[0], "click a starter: selected")
	sc.pick_starter(slots[0])
	_check(sc.selected_slot == &"", "click him again: deselected")
	# starter then bench: swap
	var bench0: Soldier = sc.info["bench"][0]["soldier"]
	var starter0: Soldier = sc.info["floor"][0]["soldier"]
	sc.pick_starter(slots[0])
	sc.pick_bench(bench0)
	_check(sc.swaps == 1 and sc.selected_slot == &"" and sc.selected_bench == null, "starter then bench: swapped, selection cleared")
	_check(sc.info["floor"][0]["soldier"] == bench0, "the bench player now starts in that slot")
	var bench_ids: Array = sc.info["bench"].map(func(r): return r["soldier"])
	_check(bench_ids.has(starter0), "the starter went to the bench")
	# bench first, then starter
	var b1: Soldier = sc.info["bench"][1]["soldier"]
	sc.pick_bench(b1)
	_check(sc.selected_bench == b1, "click a bench player: selected")
	sc.pick_starter(slots[1])
	_check(sc.swaps == 2 and sc.info["floor"][1]["soldier"] == b1, "bench then starter: swapped too")
	# a soldier moved out comes back (any number of swaps)
	sc.pick_starter(slots[0])
	sc.pick_bench(starter0)
	_check(sc.swaps == 3 and sc.info["floor"][0]["soldier"] == starter0, "a soldier moved out can come back (3 swaps)")
	# bench click without a starter does not swap
	sc.pick_bench(b1)
	sc.pick_bench(b1)
	_check(sc.swaps == 3 and sc.selected_bench == null, "bench click twice with no starter picked: no swap, deselected")
	sc.use_auto()
	_check(sc.swaps == 3, "Auto applies the rule without counting as a manual swap")
	# confirm locks
	var floor_before: Array = sc.info["floor"].map(func(r): return r["soldier"].id)
	sc.confirm()
	_check(fired["n"] == 1 and sc.locked and not e.awaiting_team(0), "Confirm locks the lineup in and releases the engine")
	sc.pick_starter(slots[2])
	sc.pick_bench(bench0)
	sc.use_auto()
	sc.confirm()
	_check(fired["n"] == 1 and sc.swaps == 3 and sc.selected_slot == &"", "locked: no more picks, swaps or a second confirm")
	_check(e.step(), "the engine carries on after the confirm")
	var now: Array = []
	for c: MatchEngine.Combatant in e.squads[0]:
		now.append(c.soldier.id)
	_check(now == floor_before, "the next game starts with the confirmed lineup")
	sc.queue_free()
	m.set_live_result(e.result())


# --- viewer ------------------------------------------------------------------------------------------

## The decision both paths use: swap the two most tired starters for the two most rested bench soldiers (ties by order).
func _plan(info: Dictionary) -> Array:
	var floor_rows: Array = info["floor"].duplicate()
	var bench_rows: Array = info["bench"].duplicate()
	floor_rows.sort_custom(func(a, b): return a["stamina"] < b["stamina"])
	bench_rows.sort_custom(func(a, b): return a["stamina"] > b["stamina"])
	var out := []
	for k in mini(2, mini(floor_rows.size(), bench_rows.size())):
		out.append([floor_rows[k]["slot"], bench_rows[k]["soldier"]])
	return out


func _engine_run(m: ScheduledMatch, mode: String) -> MatchResult:
	var e := m.live_engine()
	e.team_sub_mode = [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO]
	var guard := 0
	while e.step() and guard < 400000:
		guard += 1
		if e.awaiting_team(0):
			if mode == "swap_two":
				for pr in _plan(e.sub_info(0)):
					e.substitute(0, pr[0], pr[1])
			else:
				e.use_auto_subs(0)
			e.confirm_lineup(0)
	var r := e.result()
	m.set_live_result(r)
	return r


func _viewer_run(m: ScheduledMatch, mode: String, manual: bool) -> String:
	var v := MatchViewer3D.new()
	v.low_quality = true
	if manual:
		v.user_team = m.home
	v.setup(m)
	if manual and MatchEngine.stamina_v2:
		v.engine.team_sub_mode = [MatchEngine.SUBS_MANUAL, MatchEngine.SUBS_AUTO]
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	var out := {"r": null}
	v.finished.connect(func(r): out["r"] = r)
	root.add_child(v)
	await process_frame
	v.set_speed(5.0)
	var dt := 1.0 / 60.0
	var guard := 0
	var screens := 0
	var frames := 0
	while out["r"] == null and guard < 400000:
		guard += 1
		v.advance(dt)
		if v.subs != null:
			screens += 1
			if screens == 1 or v.subs.locked:
				pass
			var sc: SubScreen = v.subs
			if mode == "sim_at_screen":
				v.sim_to_end()
			elif mode == "swap_two":
				for pr in _plan(sc.info):
					sc.pick_starter(pr[0])
					sc.pick_bench(pr[1])
				sc.confirm()
			else:
				sc.use_auto()
				sc.confirm()
			continue
		if v.victory != null:
			frames += 1
			v.victory._process(dt)
			if v._vstage_live:
				v.vstage.update(dt)
			if frames == 20:
				v.victory._advance()
				v.victory._advance()
			elif frames == 120:
				v.victory._advance()
			continue
		if v._hold and v.hud.card.visible:
			v.continue_from_card()
	var r: MatchResult = out["r"]
	if manual and MatchEngine.stamina_v2:
		_check(screens >= 1, "%s: the sub screen opened at a break (%d times)" % [mode, screens])
		if mode != "sim_at_screen":
			_check(v.actors.size() == 10, "%s: ten soldier actors after the breaks (%d)" % [mode, v.actors.size()])
			for i in 2:
				for c: MatchEngine.Combatant in v.engine.squads[i]:
					_check(v.actors.has(c.soldier.id), "%s: an actor for %s on the floor" % [mode, c.soldier.tag()]) if i == 0 and c == v.engine.squads[0][0] else null
	elif not MatchEngine.stamina_v2:
		_check(screens == 0, "no sub screen with the flag off")
	m.set_live_result(r)
	v.queue_free()
	await process_frame
	return _signature(r) if r != null else "NO RESULT"


# --- result lists ------------------------------------------------------------------------------------

func _result_checks(m: ScheduledMatch) -> void:
	var r := _engine_run(m, "swap_two")
	_check(not r.subs.is_empty(), "the swap_two match has substitutions (%d)" % r.subs.size())
	for ti in 2:
		var used := r.players_used(ti)
		var rows := FranchisePages.box_rows(r, ti)
		_check(rows.size() == used.size(), "post-game list has every player who appeared (team %d: %d)" % [ti, rows.size()])
		var ids := rows.map(func(x): return x["id"])
		var all := true
		for sb in r.subs:
			if sb["team"] == ti and not ids.has(sb["in_id"]):
				all = false
		for sid in r.starters[ti]:
			if not ids.has(sid):
				all = false
		_check(all, "post-game list holds every starter and every sub (team %d)" % ti)
		var sorted := true
		for k in range(1, rows.size()):
			sorted = sorted and rows[k - 1]["impact"] >= rows[k]["impact"] - 0.0001
		_check(sorted, "post-game list is ranked by impact (team %d)" % ti)
		var top := r.top_performers(ti, 5)
		_check(top.size() == mini(5, used.size()), "top five: %d rows" % top.size())
		var tsorted := true
		for k in range(1, top.size()):
			tsorted = tsorted and top[k - 1]["impact"] >= top[k]["impact"] - 0.0001
		_check(tsorted, "top five is in impact order (team %d)" % ti)
		_check(top.map(func(x): return x["id"]) == ids.slice(0, top.size()), "top five is the head of the full list (team %d)" % ti)
	# The victory screen's leaders are exactly top_performers, subs included.
	var e := m.live_engine()
	var vic := BroadcastVictory.new()
	root.add_child(vic)
	vic.setup(r, e, [Color.RED, Color.BLUE])
	for ti in 2:
		var lead: Array = vic._leaders[ti]
		var want: Array = r.top_performers(ti, BroadcastVictory.LEADER_ROWS).map(func(x): return x["id"])
		_check(lead.map(func(x): return x["id"]) == want, "victory leaders = top_performers (team %d)" % ti)
	_check(vic.mvp != null, "victory screen finds the MVP even if he left the floor")
	vic.queue_free()
	WarmUp.end(m.home, m.away)


func _seed_with_games(m: ScheduledMatch, games: int) -> int:
	for s in range(1, 400):
		var r := MatchEngine.simulate(m.home, m.away, s, m.field(), m.weather(), Market.crowd_edge(m.home))
		if r.games.size() == games:
			return s
	return m.match_seed


func _signature(r: MatchResult) -> String:
	var parts: Array[String] = ["%d|%s|%s" % [r.winner_index, r.score, "".join(r.games.map(func(g): return str(g["score"])))]]
	parts.append("".join(r.events))
	parts.append(str(r.subs))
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
