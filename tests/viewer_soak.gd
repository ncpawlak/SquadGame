## 50-match soak test for the 3D viewer: plays match after match through MatchViewer3D (a different mode each time: full watch with
## intro and replay, fast watch, early Sim to End), High tier so ragdolls, effects and the stage are all in play. Checks every
## result equals MatchEngine.simulate for the same seed, and that nothing leaks: node, object and orphan counts after the first
## few matches must stay flat to the last one. Prints time per match.
##   godot --headless --path . --script res://tests/viewer_soak.gd            (50 matches)
##   SOAK_MATCHES=10 godot --headless --path . --script res://tests/viewer_soak.gd
extends SceneTree

const WARM := 5                # matches before the baseline counts are taken
const NODE_SLACK := 60         # nodes allowed above the baseline at the end
const OBJECTS_PER_MATCH := 15  # small caches and a few objects per match are tolerated (about 11 a match today); a real leak is far more
const MEM_SLACK_MB := 25.0
const ORPHAN_SLACK := 20

var _fail := 0
var _season: Season


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)


func _counts() -> Dictionary:
	return {"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), "objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), "mem": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0}


func _run() -> void:
	var n := int(OS.get_environment("SOAK_MATCHES")) if OS.get_environment("SOAK_MATCHES") != "" else 50
	Season.fixture_teams = 5
	Season.backfill_careers = false
	Season.seed_records = false
	_season = Season.new_franchise(7, 0)
	var pool: Array = []
	for w in range(1, 6):
		pool.append_array(_season.matches_for_week(w))
	print("soak: %d matches through the viewer (%d fixtures)" % [n, pool.size()])
	var base := {}
	var total_ms := 0
	var modes := ["watch_full", "watch_fast", "sim_early"]
	for i in n:
		var m: ScheduledMatch = pool[i % pool.size()]
		m.match_seed = 9000 + i * 7
		m.result = null
		var want := _signature(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
		var mode: String = modes[i % modes.size()]
		var t0 := Time.get_ticks_msec()
		var got := await _play(m, mode)
		var ms := Time.get_ticks_msec() - t0
		total_ms += ms
		_check(got == want, "match %d (%s): the viewer's result equals MatchEngine.simulate" % [i + 1, mode])
		for k in 4:
			await process_frame
		if OS.get_environment("SOAK_ORPHANS") != "" and i + 1 == int(OS.get_environment("SOAK_ORPHANS")):
			Node.print_orphan_nodes()   # debug: who leaks
		if i + 1 == WARM:
			base = _counts()
			print("  baseline after %d matches: %s" % [WARM, base])
		if (i + 1) % 10 == 0 or i + 1 == n:
			var c := _counts()
			print("  match %3d  %-10s %6d ms   nodes %d  objects %d  orphans %d  static %.0f MB" % [i + 1, mode, ms, c["nodes"], c["objects"], c["orphans"], c["mem"]])
	var end := _counts()
	if not base.is_empty():
		_check(end["nodes"] <= base["nodes"] + NODE_SLACK, "node count stays flat (%d -> %d)" % [base["nodes"], end["nodes"]])
		_check(end["objects"] <= base["objects"] + OBJECTS_PER_MATCH * maxi(n - WARM, 0), "object count grows by at most %d a match (%d -> %d)" % [OBJECTS_PER_MATCH, base["objects"], end["objects"]])
		_check(end["mem"] <= base["mem"] + MEM_SLACK_MB, "static memory stays within %.0f MB of the baseline (%.0f -> %.0f MB)" % [MEM_SLACK_MB, base["mem"], end["mem"]])
		_check(end["orphans"] <= base["orphans"] + ORPHAN_SLACK, "orphan nodes stay flat (%d -> %d)" % [base["orphans"], end["orphans"]])
	print("soak: %d matches in %.1f s (%.0f ms a match), %s" % [n, total_ms / 1000.0, float(total_ms) / maxf(n, 1), "PASS" if _fail == 0 else "%d FAIL" % _fail])
	quit(1 if _fail > 0 else 0)


func _play(m: ScheduledMatch, mode: String) -> String:
	var v := MatchViewer3D.new()
	v.low_quality = false
	v.intro_enabled = mode == "watch_full"
	v.replay_enabled = mode == "watch_full"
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
		if v.intro != null:
			v.advance(dt)
			if v.intro != null:
				v.intro._process(dt)
				if v.intro != null and v.istage != null:
					v.istage.seek(v.intro.time())
			if guard == 90 and mode != "watch_full":
				v.intro._skip()
			continue
		if v._rp != MatchViewer3D.Replay.NONE:
			v.advance(dt)
			v._replay_frame(dt)
			continue
		v.set_speed(5.0)
		if mode == "sim_early" and guard == 600:
			v.sim_to_end()
		v.advance(dt)
		if v.victory != null:
			frames += 1
			v.victory._process(dt)
			if v._vstage_live:
				v.vstage.update(dt)
			if frames == 900 or (mode == "sim_early" and frames == 30):
				v.victory._advance()
				v.victory._advance()
			if frames > 1000:
				break
			continue
		if v._hold and v.hud.card.visible:
			frames += 1
			if frames > 3:
				frames = 0
				v.continue_from_card()
	var res: MatchResult = out["r"]
	if v.victory != null:
		v.victory._advance()
		v.continue_from_card()
	if res != null:
		m.set_live_result(res)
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
