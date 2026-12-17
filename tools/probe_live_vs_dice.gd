## Phase 4 probe: the same lab fixtures watched with live fire (every round physical, WatchLive) and rolled by the dice
## (MatchEngine.simulate on the same field, seed, weather and fatigue rule). Prints one line per seed and the totals.
##   godot --headless --path . --script res://tools/probe_live_vs_dice.gd -- [seeds] [first seed]
extends SceneTree

const DT := 1.0 / 30.0


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var n := int(args[0]) if args.size() > 0 else 8
	var first := int(args[1]) if args.size() > 1 else 100
	var tot := {"live": _zero(), "dice": _zero()}
	var agree := 0
	for k in n:
		var seed := first + k
		var live := await _live(seed)
		var dice := _dice(seed, bool(live["no_fatigue"]))
		agree += 1 if int(live["winner"]) == int(dice["winner"]) else 0
		print("seed %d  LIVE %s   DICE %s" % [seed, _fmt(live), _fmt(dice)])
		_add(tot["live"], live)
		_add(tot["dice"], dice)
	print("\nTOTAL over %d  LIVE %s" % [n, _fmt_tot(tot["live"])])
	print("TOTAL over %d  DICE %s" % [n, _fmt_tot(tot["dice"])])
	print("same winner in %d of %d" % [agree, n])
	quit(0)


func _teams() -> Array:
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	a.auto_lineup()
	b.auto_lineup()
	return [s, a, b]


func _live(seed: int) -> Dictionary:
	var t := _teams()
	MatchViewer3D.live_fire_default = true
	var v := LiveFireLab.open_viewer(LiveFireLab.make_match(t[1], t[2], seed), t[0], false)
	v.gm_play = false
	v.low_quality = true
	root.add_child(v)
	await process_frame
	v.set_process(false)
	v.set_speed(5.0)
	var guard := 0
	while not v.engine.finished and guard < 200000:
		guard += 1
		if v._hold:
			if v.subs != null:
				v.subs.confirm()   # keep the auto lineup at the break
			if v.hud.card.visible:
				v.continue_from_card()
			elif guard % 600 == 0 and v.intro == null:
				v.continue_from_card()   # a break with no card yet: move on
			v._process(DT)
			await process_frame   # the scrimmage title is a real-time tween
			continue
		v._process(DT)
		if guard % 16 == 0:
			await process_frame
	var r := _stats(v.engine._result, v.engine._tick)
	r["no_fatigue"] = v.engine.fatigue_free
	r["rounds_logged"] = v.live_log.size()
	v.queue_free()
	await process_frame
	return r


func _dice(seed: int, no_fatigue: bool) -> Dictionary:
	var t := _teams()
	var res := MatchEngine.simulate(t[1], t[2], seed, ArenaMap.meshy_lab(), Weather.clear(), 0.0,
		[MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO], no_fatigue)
	return _stats(res, -1)


func _stats(res: MatchResult, ticks: int) -> Dictionary:
	var d := {"winner": res.winner_index, "score": res.score.duplicate(), "kills": 0, "shots": 0, "hits": 0, "heads": 0,
		"games": res.games.size(), "ticks": ticks}
	for id in res.box:
		var b: Dictionary = res.box[id]
		d["kills"] += int(b["kills"])
		d["shots"] += int(b["shots"])
		d["hits"] += int(b["hits"])
		d["heads"] += int(b["headshots"])
	return d


func _zero() -> Dictionary:
	return {"n": 0, "kills": 0, "shots": 0, "hits": 0, "heads": 0, "games": 0, "home_wins": 0}


func _add(t: Dictionary, d: Dictionary) -> void:
	t["n"] += 1
	for k in ["kills", "shots", "hits", "heads", "games"]:
		t[k] += int(d[k])
	t["home_wins"] += 1 if int(d["winner"]) == 0 else 0


func _fmt(d: Dictionary) -> String:
	return "win %d %s games %d kills %3d shots %4d hits %3d (%.0f%%) heads %2d (%.0f%% of hits)" % [d["winner"], d["score"],
		d["games"], d["kills"], d["shots"], d["hits"], 100.0 * d["hits"] / maxf(1.0, d["shots"]), d["heads"],
		100.0 * d["heads"] / maxf(1.0, d["hits"])]


func _fmt_tot(t: Dictionary) -> String:
	var n := maxf(1.0, t["n"])
	return "home wins %d  per match: kills %.1f shots %.0f hit%% %.1f head%% %.1f  games %.1f  shots/kill %.1f" % [
		t["home_wins"], t["kills"] / n, t["shots"] / n, 100.0 * t["hits"] / maxf(1.0, t["shots"]),
		100.0 * t["heads"] / maxf(1.0, t["hits"]), t["games"] / n, float(t["shots"]) / maxf(1.0, t["kills"])]
