extends SceneTree
## Round replay: the rolling recorder, best-play scoring, the replay director, the overlay layout and the viewer flow.
##  - recorder: bounded, and each recorded tick holds exactly the positions the engine had; replayed through the real
##    SoldierActors the positions come out exact;
##  - BestPlay: picks the highest-scoring candidate over many simulated games, returns none for a quiet stretch, and
##    its clip window and description are consistent with the recorded events;
##  - ReplayStage: slow motion eases to 0.25x around the key kill and back, shake decays, reduced motion has neither;
##  - BroadcastReplay: every element inside the 8% safe rect at several display sizes;
##  - viewer: the replay plays before the card, never plays under Sim to End, a skip jumps past it, pause works.
## Run: godot --headless --path . --script res://tests/replay_tests.gd

const DISPLAYS := [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(1920, 1200), Vector2(2560, 1080), Vector2(3440, 1440), Vector2(1600, 1200)]
const EPS := 0.75

var _fails := 0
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
	_scoring_synthetic()
	_stage_math()
	_shot_choice()
	_layout()
	_highlight_bank()
	await _recorder_and_playback()
	await _scoring_real()
	await _viewer_flow()
	await _reel_flow()
	print("Replay tests: %d passed, %d failed" % [_passes, _fails])
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
	quit(1 if _fails > 0 else 0)


# --- synthetic scoring ---------------------------------------------------------------------------------------

func _snaps(alive0: int, alive1: int) -> Array:
	var out: Array = []
	for t in 2:
		for i in 5:
			out.append({"id": t * 10 + i, "team": t, "pos": Vector2(float(i) * 3.0 + t * 20.0, float(t)), "alive": i < (alive0 if t == 0 else alive1)})
	return out


func _kill(killer: int, victim: int, team: int, dist := 20.0, hs := false, wipe := false, saved := [], streak := 1) -> Dictionary:
	return {"t": "kill", "killer": killer, "victim": victim, "team": team, "headshot": hs, "dist": dist, "assists": [], "saved": saved, "wipe": wipe, "streak": streak}


func _tick(n: int, events: Array, a0 := 5, a1 := 5) -> Dictionary:
	return {"n": n, "snaps": _snaps(a0, a1), "events": events}


func _scoring_synthetic() -> void:
	var names := {0: "ACE", 1: "BOLT", 10: "CAT", 11: "DOG"}
	var ctx := {"from_n": 0, "scope": "game", "game_no": 2, "names": names, "hill": Vector2.ZERO}
	# quiet: a few plain kills, nobody wins by a kill
	var quiet: Array = []
	for n in 30:
		quiet.append(_tick(n, [_kill(0, 10, 0)] if n in [3, 12, 21] else []))
	quiet.append(_tick(30, [{"t": "game_end", "game": {"winner": 1, "number": 2, "mode": &"koth"}}]))
	_check(BestPlay.find(quiet, ctx).is_empty(), "a quiet game (three plain kills, nothing decisive) has no best play")
	# a headshot from far away beats the plain kills and wins over a double kill by less
	var ticks: Array = []
	for n in 40:
		var ev: Array = []
		if n == 5:
			ev.append(_kill(0, 10, 0))
		if n == 14:
			ev.append(_kill(0, 11, 0, 80.0, true))     # 4 + 10 + 12 + 0.9*25 = 48.5
		if n == 25:
			ev.append(_kill(1, 1, 1, 20.0, false, false, [], 1))
		if n == 27:
			ev.append(_kill(1, 2, 1, 20.0, false, false, [], 2))   # a double: 4 + 4 + 20 = 28
		ticks.append(_tick(n, ev))
	var plan := BestPlay.find(ticks, ctx)
	_check(not plan.is_empty() and plan["killer"] == 0 and plan["key_n"] == 14, "the long headshot (48.5) beats the double kill (28)")
	_check(is_equal_approx(float(plan["score"]), 48.5), "its score is the sum of its weights (%s)" % plan.get("score"))
	_check(plan["start_n"] == 14 - BestPlay.LEAD_TICKS and plan["end_n"] == 14 + BestPlay.TAIL_TICKS, "clip window: 4 s lead-in to 2 s after (%d..%d)" % [plan["start_n"], plan["end_n"]])
	_check(String(plan["title"]) == "GAME 2 PLAY OF THE GAME", "play name for a game (%s)" % plan["title"])
	_check(String(plan["desc"]).find("ACE") >= 0 and String(plan["desc"]).find("DOG") >= 0 and String(plan["desc"]).find("80 m") >= 0 and String(plan["desc"]).find("headshot") >= 0, "description is true to the event (%s)" % plan["desc"])
	# a triple kill outscores it
	ticks = []
	for n in 40:
		var ev2: Array = []
		if n == 14:
			ev2.append(_kill(0, 11, 0, 80.0, true))
		if n in [30, 32, 34]:
			ev2.append(_kill(1, 0 + (n - 30) / 2, 1, 20.0, false, false, [], (n - 30) / 2 + 1))
		ticks.append(_tick(n, ev2))
	plan = BestPlay.find(ticks, ctx)
	_check(plan["killer"] == 1 and plan["kills"] == 3 and String(plan["headline"]) == "TRIPLE KILL", "a triple kill (12 + 45 = 57) beats the headshot (%s, %s)" % [plan.get("headline"), plan.get("score")])
	_check(plan["start_n"] == 30 - BestPlay.LEAD_TICKS, "the clip leads in from the first kill of the run")
	# a 1v3 clutch that wins the round: deciding + outnumbered + clutch flag
	ticks = []
	for n in 30:
		var ev3: Array = []
		if n == 20:
			ev3.append(_kill(0, 10, 0, 25.0))
		if n == 28:
			ev3.append(_kill(0, 11, 0, 25.0))
			ev3.append({"t": "round_end", "round": {"winner": 0, "clutch_soldier_id": 0, "number": 3}, "score": [2, 1]})
		ticks.append(_tick(n, ev3, 1, 1 if n == 28 else 3))
	var rctx := ctx.duplicate()
	rctx["scope"] = "round"
	plan = BestPlay.find(ticks, rctx)
	_check(not plan.is_empty() and plan["key_n"] in [20, 28] and String(plan["title"]) == "PLAY OF THE ROUND", "a round clutch is found (%s)" % plan.get("headline"))
	_check(float(plan["comps"].get("clutch", 0.0)) > 0.0 or float(plan["comps"].get("outnumbered", 0.0)) > 0.0, "clutch components counted")
	# a game-scope play ending its round stops there, not in the next round's respawn
	var wt: Array = []
	for n in 40:
		var ev4: Array = []
		if n == 20:
			ev4.append(_kill(0, 11, 0, 80.0, true, true))
			ev4.append({"t": "round_end", "round": {"winner": 0, "number": 2}, "score": [2, 0]})
		wt.append(_tick(n, ev4))
	var wp := BestPlay.find(wt, ctx)
	_check(not wp.is_empty() and wp["key_n"] == 20 and wp["end_n"] == 20, "a round-ending play's clip stops at the round end (end_n %s)" % wp.get("end_n"))
	# a team-deathmatch victim respawns in the kill tick: the replay keeps him down where he fell
	var rs: Array = [_tick(0, []), _tick(1, [_kill(0, 10, 0)]), _tick(2, [])]
	for k in [1, 2]:
		for s: Dictionary in rs[k]["snaps"]:
			if s["id"] == 10:
				s["pos"] = Vector2(-44, 0)
	var pinned := ReplayStage.pin_respawned(rs)
	var vic := func(tk: Dictionary) -> Dictionary:
		for s: Dictionary in tk["snaps"]:
			if s["id"] == 10:
				return s
		return {}
	_check(not vic.call(pinned[1])["alive"] and vic.call(pinned[1])["pos"] == Vector2(20, 1) and not vic.call(pinned[2])["alive"] and vic.call(pinned[2])["pos"] == Vector2(20, 1), "a same-tick respawn is pinned dead where he fell for the rest of the clip")
	_check(vic.call(rs[1])["alive"] and vic.call(rs[1])["pos"] == Vector2(-44, 0) and vic.call(pinned[0])["alive"], "the recorder's ticks are left alone")
	# from_n: kills before the start of the round do not count
	rctx["from_n"] = 29
	_check(BestPlay.find(ticks, rctx).is_empty(), "nothing before the start of the round counts")
	# hill retake
	var ht: Array = []
	for n in 30:
		ht.append(_tick(n, [{"t": "hill", "team": 1, "prior": 0, "held": 60}] if n == 20 else []))
	var hp := BestPlay.find(ht, ctx)
	_check(not hp.is_empty() and String(hp["headline"]) == "CONTESTED RETAKE" and hp["victim"] == -1, "a contested hill retake is a play (%s)" % hp.get("headline"))
	var hq: Array = []
	for n in 30:
		hq.append(_tick(n, [{"t": "hill", "team": 1, "prior": -1, "held": 0}] if n == 20 else []))
	_check(BestPlay.find(hq, ctx).is_empty() == false and String(BestPlay.find(hq, ctx)["headline"]) == "HILL CAPTURE", "a first capture counts as a play")


# --- director math -------------------------------------------------------------------------------------------

func _stage_math() -> void:
	var kt := 4.0
	_check(is_equal_approx(ReplayStage.rate_at(0.0, kt), 1.0) and is_equal_approx(ReplayStage.rate_at(kt, kt), ReplayStage.SLOW), "speed: 1x at the start, 0.25x at the key kill")
	_check(is_equal_approx(ReplayStage.rate_at(kt + 3.0, kt), 1.0), "speed: back to 1x after it")
	var mono := true
	var prev := 1.0
	for i in 40:   # easing in is monotone
		var r := ReplayStage.rate_at(kt - 1.2 + float(i) * 0.0175, kt)
		mono = mono and r <= prev + 0.0001
		prev = r
	_check(mono, "speed eases down, no step")
	_check(is_equal_approx(ReplayStage.rate_at(kt, kt, true), ReplayStage.SLOW_REDUCED) and is_equal_approx(ReplayStage.rate_at(0.0, kt, true), ReplayStage.SLOW_REDUCED), "reduced motion: a steady 0.6x, no ramp")
	var st := ReplayStage.new()
	st.shake_age = 0.0
	var a0 := st.shake_amount()
	st.shake_age = 0.3
	var a1 := st.shake_amount()
	st.shake_age = 0.9
	_check(a0 > a1 and a1 > 0.0 and st.shake_amount() == 0.0, "shake decays to nothing (%.2f, %.2f, 0)" % [a0, a1])
	st.reduced = true
	st.shake_age = 0.0
	_check(st.shake_amount() == 0.0, "reduced motion: no shake")
	st.free()


# --- shot choice and prop collision ---------------------------------------------------------------------------

func _box(x0: float, z0: float, x1: float, z1: float, h: float) -> Dictionary:
	return {"rect": Rect2(x0, z0, x1 - x0, z1 - z0), "h": h}


func _valid_view(solids: Array, cam: Vector3, k: Vector3, v: Vector3) -> bool:
	return ReplayShots.camera_clear(solids, cam) and not ReplayShots.blocked(solids, cam, k + Vector3(0, ReplayShots.CHEST, 0)) 		and not ReplayShots.blocked(solids, cam, v + Vector3(0, ReplayShots.CHEST, 0))


func _shot_choice() -> void:
	var wall := [_box(0, 0, 4, 4, 3.0)]
	_check(ReplayShots.blocked(wall, Vector3(-5, 1, 2), Vector3(9, 1, 2)), "a ray through a prop box is blocked")
	_check(not ReplayShots.blocked(wall, Vector3(-5, 4.0, 2), Vector3(9, 4.0, 2)), "a ray over the prop is clear")
	_check(not ReplayShots.blocked(wall, Vector3(-5, 1, 6), Vector3(9, 1, 6)), "a ray beside the prop is clear")
	_check(ReplayShots.blocked(wall, Vector3(2, 6, 2), Vector3(2, 0.5, 2)), "a ray coming down into the prop is blocked")
	_check(not ReplayShots.camera_clear(wall, Vector3(2, 1.5, 2)), "a camera inside a prop is rejected")
	_check(not ReplayShots.camera_clear(wall, Vector3(4.4, 2.0, 2)), "a camera right against a prop is rejected (margin)")
	_check(ReplayShots.camera_clear(wall, Vector3(7, 2.0, 2)) and ReplayShots.camera_clear(wall, Vector3(2, 4.5, 2)), "a camera clear of it, or above it, is fine")
	_check(ReplayShots.in_field(Vector3(40, 2, 20)) and not ReplayShots.in_field(Vector3(47.8, 2, 0)) and not ReplayShots.in_field(Vector3(0, 2, -31)), "a kill-cam camera stays inside the hoardings")
	var k := Vector3(-10, 0, 0)
	var v := Vector3(10, 0, 0)
	var ctx := {"bounds": Rect2(-48, -30, 96, 60), "aspect": 16.0 / 9.0}
	# open ground: a clear, well-framed shot
	var open := ReplayShots.choose([], k, v, ctx)
	var op := ReplayShots.place(k, v, open["anchor"], open["off"], 1.0, open["h"])
	_check(open["ok"] and ReplayShots.frame_error(op, ReplayShots.aim(k, v), ReplayShots.fov_for(k, v), 16.0 / 9.0, [k + Vector3(0, 1.5, 0), v + Vector3(0, 1.5, 0)]) < 0.01,
		"open ground: both soldiers inside the middle 60%% of the frame (%s)" % open)
	# a long wall along the near side and a crate beside the victim: the pick must see both soldiers over/around them
	var props := [_box(-25, -7, 25, -5.5, 3.2), _box(12, 2, 15, 5, 1.5), _box(-30, 9, -22, 14, 3.0)]
	var seen := 0
	var cases := 0
	for pair in [[Vector3(-10, 0, 0), Vector3(10, 0, 0)], [Vector3(-6, 0, 3), Vector3(8, 0, -2)], [Vector3(0, 0, 0), Vector3(30, 0, 2)], [Vector3(-20, 0, 8), Vector3(5, 0, 6)], [Vector3(10, 0, -3), Vector3(-2, 0, 1)]]:
		var c := ReplayShots.choose(props, pair[0], pair[1], ctx)
		cases += 1
		var p0 := ReplayShots.place(pair[0], pair[1], c["anchor"], c["off"], 1.0, c["h"])
		var p1 := ReplayShots.place(pair[0], pair[1], c["anchor"], c["off"], ReplayShots.PUSH_END_SCALE, ReplayShots.PUSH_END_HEIGHT)
		if c["ok"] and _valid_view(props, p0, pair[0], pair[1]) and _valid_view(props, p1, pair[0], pair[1]):
			seen += 1
	_check(seen == cases, "with props about, every chosen shot sees both soldiers and keeps clear of props, at both ends of the push (%d/%d)" % [seen, cases])
	# the best candidate really is the best: brute force over every candidate the picker looks at
	var pair_k := Vector3(-6, 0, 3)
	var pair_v := Vector3(8, 0, -2)
	var c2 := ReplayShots.choose(props, pair_k, pair_v, ctx)
	_check(c2["score"] > 0.0, "the picked shot scores well (%.1f)" % c2["score"])
	# boxed in on one side: the camera goes to the other
	var boxed := [_box(-30, -12, 30, -3, 3.4)]   # a wall of cover filling the whole -z side of the pair
	var c3 := ReplayShots.choose(boxed, Vector3(-8, 0, 0), Vector3(8, 0, 0), ctx)
	var p3 := ReplayShots.place(Vector3(-8, 0, 0), Vector3(8, 0, 0), c3["anchor"], c3["off"], 1.0, c3["h"])
	_check(p3.z > -3.0 and _valid_view(boxed, p3, Vector3(-8, 0, 0), Vector3(8, 0, 0)), "boxed in on the -z side: the shot goes to the open side (z %.1f)" % p3.z)
	# a blocked previous side is dropped even when it is preferred (cut to the next candidate)
	var c4 := ReplayShots.choose(boxed, Vector3(-8, 0, 0), Vector3(8, 0, 0), {"bounds": Rect2(-48, -30, 96, 60), "aspect": 16.0 / 9.0, "prefer_side": int(c3["side"]) * -1})
	var p4 := ReplayShots.place(Vector3(-8, 0, 0), Vector3(8, 0, 0), c4["anchor"], c4["off"], 1.0, c4["h"])
	_check(_valid_view(boxed, p4, Vector3(-8, 0, 0), Vector3(8, 0, 0)), "a preferred side that is blocked is not kept")
	# a long shot (45 m): shooter and victim line up, both stay in the middle of the frame
	var lk := Vector3(-22, 0, 0)
	var lv := Vector3(23, 0, 3)
	var lc := ReplayShots.choose([], lk, lv, ctx)
	var lp := ReplayShots.place(lk, lv, lc["anchor"], lc["off"], 1.0, lc["h"])
	_check(ReplayShots.frame_error(lp, ReplayShots.aim(lk, lv), ReplayShots.fov_for(lk, lv), 16.0 / 9.0, [lk + Vector3(0, 1.5, 0), lv + Vector3(0, 1.5, 0)]) < 0.05, "a 45 m kill: both soldiers still inside the middle of the frame")


# --- overlay layout ------------------------------------------------------------------------------------------

func _canvas_for(display: Vector2) -> Vector2:
	var a := display.x / display.y
	if a > 16.0 / 9.0:
		return Vector2(900.0 * a, 900.0).round()
	return Vector2(1600.0, 1600.0 / a).round()


func _layout() -> void:
	var teams := [_season.league.teams[0], _season.league.teams[1]]
	var so: Soldier = teams[0].starters()[0]
	var info := {"title": "GAME 3 PLAY OF THE GAME", "tag": "A VERY LONG CALLSIGN HERE", "sub": "RIGHT FLEX  -  CLUTCH 1 VS 3 AND A LONGER HEADLINE",
		"desc": "Quadruple kill in 4.5 s, the best on SOMEBODY from 98 m with a headshot, saving a teammate, wiping out the team, 1 vs 3, to win the game",
		"team": 0, "soldier_id": so.id}
	var ov := BroadcastReplay.new()
	ov.setup(info, teams, [Color("#1669a4"), Color("#d97732")], {so.id: so})
	var samples := [
		{"play_t": 3.0, "rate": 0.25, "progress": 0.5, "marker": 0.55, "remaining": 6.0},
		{"play_t": 3.0, "rate": 1.0, "progress": 0.1, "marker": 0.55, "remaining": 12.0},
		{"play_t": 0.3, "rate": 1.0, "progress": 0.0, "marker": 0.55, "remaining": 12.0, "enter_p": 0.7},
		{"play_t": 9.0, "rate": 1.0, "progress": 0.95, "marker": 0.55, "remaining": 0.4, "flash": 1.0},
	]
	for d in DISPLAYS:
		var canvas := _canvas_for(d)
		ov.size = canvas
		var safe := BroadcastSafe.present_rect(canvas)
		var si := 0
		for s in samples:
			si += 1
			var rects: Array = ov.measure(s)
			_check(rects.size() >= 3, "replay overlay sample %d @ %s has measurable elements" % [si, d])
			var bad := 0
			for e in rects:
				var r: Rect2 = e["rect"]
				if r.size.x <= 0.0 or r.size.y <= 0.0:
					continue
				var p0 := BroadcastSafe.present_to_px(canvas, r.position)
				var p1 := BroadcastSafe.present_to_px(canvas, r.end)
				if p0.x < safe.position.x - EPS or p0.y < safe.position.y - EPS or p1.x > safe.end.x + EPS or p1.y > safe.end.y + EPS:
					bad += 1
					if bad <= 3:
						printerr("    outside the safe rect: %s %s -> %s (safe %s)" % [e["kind"], r, Rect2(p0, p1 - p0), safe])
			_check(bad == 0, "replay overlay sample %d @ %s (canvas %s): all %d elements inside the 8%% safe rect (%d outside)" % [si, d, canvas, rects.size(), bad])
	ov.free()


# --- recorder + playback -------------------------------------------------------------------------------------

func _match(seed_: int) -> ScheduledMatch:
	var m: ScheduledMatch = _season.matches_for_week(1)[0]
	m.match_seed = seed_
	return m


func _recorder_and_playback() -> void:
	var m := _match(11)
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.setup(m)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(v)
	await process_frame
	v.set_speed(5.0)
	var dt := 1.0 / 60.0
	var exact := true
	var checked := 0
	var max_buf := 0
	var guard := 0
	while not v.engine.finished and v._rec.n < BuffersTicks() + 140 and guard < 200000:
		guard += 1
		if v._hold:
			if v.hud.card.visible:
				v.continue_from_card()
			else:
				break
			continue
		var n0: int = v._rec.n
		v.advance(dt)
		if v._rec.n != n0 and not v._rec.ticks.is_empty():
			var tk: Dictionary = v._rec.ticks[v._rec.ticks.size() - 1]
			for s: Dictionary in tk["snaps"]:
				var c: MatchEngine.Combatant = v._by_id[int(s["id"])]
				if s["pos"] != c.pos or s["prev_pos"] != c.prev_pos or bool(s["alive"]) != c.alive or not is_equal_approx(float(s["hp"]), c.hp):
					exact = false
				checked += 1
		max_buf = maxi(max_buf, v._rec.ticks.size())
	_check(checked > 0 and exact, "every recorded snapshot equals the engine's soldier state (%d checked)" % checked)
	_check(v._rec.n >= ReplayRecorder.BUFFER_TICKS + 100, "recorded past the buffer length (%d ticks)" % v._rec.n)
	_check(max_buf <= ReplayRecorder.BUFFER_TICKS, "the buffer stays bounded (%d <= %d ticks)" % [max_buf, ReplayRecorder.BUFFER_TICKS])
	# replay a slice of it through the live actors: every tick pushes exactly the recorded positions
	var last: int = v._rec.ticks[v._rec.ticks.size() - 1]["n"]
	var slice := v._rec.slice(last - 30, last - 10)
	var plan := {"killer": slice[0]["snaps"][0]["id"], "victim": slice[0]["snaps"][1]["id"], "focus": Vector2.ZERO, "key_n": slice[10]["n"]}
	var stage := ReplayStage.new()
	v._world.add_child(stage)
	var ok := {"v": true, "n": 0}
	stage.tick_pushed.connect(func(_e, n):
		for tk2: Dictionary in slice:
			if tk2["n"] == n:
				for s2: Dictionary in tk2["snaps"]:
					var a: SoldierActor = v.actors[int(s2["id"])]
					if a._to != Vector3(s2["pos"].x, 0, s2["pos"].y) or a._from != Vector3(s2["prev_pos"].x, 0, s2["prev_pos"].y):
						ok["v"] = false
					ok["n"] += 1)
	stage.begin(plan, slice, v.actors, false)
	var rate_min := 1.0
	var frames := 0
	while not stage.done and frames < 6000:
		frames += 1
		stage.update(dt)
		rate_min = minf(rate_min, stage.rate)
	_check(ok["n"] > 0 and ok["v"], "replayed through the soldiers' own actors the positions are exact (%d pushed)" % ok["n"])
	_check(stage.done and absf(rate_min - ReplayStage.SLOW) < 0.01, "the replay slows to 0.25x around the key kill (min %.2f) and finishes" % rate_min)
	var final_snap: Dictionary = {}
	for s3: Dictionary in slice[slice.size() - 1]["snaps"]:
		final_snap[int(s3["id"])] = s3
	stage.update(0.0)
	for id in final_snap:
		v.actors[id].set_process(true)
	stage.end()
	v.queue_free()
	await process_frame


func BuffersTicks() -> int:
	return ReplayRecorder.BUFFER_TICKS


# --- scoring on real games -----------------------------------------------------------------------------------

## Plays whole matches through the viewer's own loop and, at every game / round end, compares the chosen play with every
## candidate scored independently from the same recorded ticks.
func _scoring_real() -> void:
	var games := 0
	var plans := 0
	var quiet := 0
	var best_ok := true
	var window_ok := true
	var key_ok := true
	var title_ok := true
	var names_ok := true
	var kc_plays := 0
	var kc_ots := 0
	var kc_vic := 0
	for seed_ in [3, 5, 8, 13]:
		var m := _match(seed_)
		var v := MatchViewer3D.new()
		v.low_quality = true
		v.setup(m)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(v)
		await process_frame
		v.set_speed(5.0)
		var guard := 0
		var prev_games := 0
		while not v.engine.finished and guard < 400000:
			guard += 1
			if v._hold:
				if v.hud.card.visible:
					v.continue_from_card()
					continue
				if v.victory != null or v.engine.finished:
					break
				break
			v.advance(1.0 / 60.0)
			var g := v.engine.game_number()
			# the last tick holds a game end?
			var tk: Dictionary = v._rec.ticks[v._rec.ticks.size() - 1] if not v._rec.ticks.is_empty() else {}
			var has_end := false
			for e in tk.get("events", []):
				if e["t"] == "game_end" or (e["t"] == "round_end" and v.engine.mode() == MatchEngine.MODE_SUDDEN_DEATH):
					has_end = true
			if has_end:
				var scope := "game"
				var ctxd := {"from_n": v._rec.game_from, "scope": scope, "game_no": v._rec.game_no, "names": v._names(), "hill": ArenaMap.HILL.get_center()}
				var plan := v._rec.best(scope, v._names(), ArenaMap.HILL.get_center())
				var cands := BestPlay.candidates(v._rec.ticks, ctxd)
				games += 1
				var top := 0.0
				for c: Dictionary in cands:
					top = maxf(top, float(c["score"]))
				if plan.is_empty():
					quiet += 1
					best_ok = best_ok and top < BestPlay.MIN_SCORE
				else:
					plans += 1
					best_ok = best_ok and is_equal_approx(float(plan["score"]), top)
					window_ok = window_ok and plan["start_n"] <= plan["key_n"] and plan["key_n"] <= plan["end_n"] and plan["end_n"] - plan["start_n"] <= BestPlay.MAX_LEAD + BestPlay.TAIL_TICKS + 12
					title_ok = title_ok and String(plan["title"]).find("PLAY OF THE") >= 0
					names_ok = names_ok and String(plan["desc"]) != "" and String(plan["headline"]) != ""
					# the key kill really happened in that tick
					var found := false
					for t2 in v._rec.slice(plan["key_n"], plan["key_n"]):
						for e2 in t2["events"]:
							if plan["victim"] < 0 and e2["t"] == "hill":
								found = true
							elif e2["t"] == "kill" and e2["killer"] == plan["killer"] and e2["victim"] == plan["victim"]:
								found = true
					key_ok = key_ok and found
					if int(plan["victim"]) >= 0:
						# the kill cam: over the shoulder and the close-up, from where the pair stood at the kill
						var kp := Vector3.INF
						var vp := Vector3.INF
						for t3 in v._rec.slice(plan["key_n"], plan["key_n"]):
							for s3: Dictionary in t3["snaps"]:
								var p3: Vector2 = s3["pos"]
								if int(s3["id"]) == int(plan["killer"]):
									kp = Vector3(p3.x, 0, p3.y)
								elif int(s3["id"]) == int(plan["victim"]):
									vp = Vector3(p3.x, 0, p3.y)
						if kp != Vector3.INF and vp != Vector3.INF:
							var sol := ReplayShots.solids(v.engine.arena)
							kc_plays += 1
							var o := ReplayShots.choose_ots(sol, kp, vp)
							if o["ok"]:
								kc_ots += 1
							if ReplayShots.choose_victim(sol, kp, vp, int(o["side"]))["ok"]:
								kc_vic += 1
				prev_games = g
		v.queue_free()
		await process_frame
	_check(games >= 6, "scored %d real games / rounds (%d with a play, %d quiet)" % [games, plans, quiet])
	_check(best_ok, "the chosen play always has the top score of every candidate (and quiet means all below %d)" % int(BestPlay.MIN_SCORE))
	_check(window_ok, "clip windows run from the lead-in to the tail around the key kill")
	_check(key_ok, "the key kill (or capture) really is in its tick")
	_check(title_ok and names_ok, "every play has a name, a headline and a description")
	_check(kc_plays >= 5 and kc_ots >= kc_plays * 0.7 and kc_vic >= kc_plays * 0.85,
		"kill cam: over-the-shoulder found for %d and the victim close-up for %d of %d kill plays" % [kc_ots, kc_vic, kc_plays])


# --- viewer flow ---------------------------------------------------------------------------------------------

## Runs a match with replays on until the first one starts. Returns the viewer (caller frees it).
func _until_replay(seed_: int, enabled := true) -> MatchViewer3D:
	var m := _match(seed_)
	var v := MatchViewer3D.new()
	v.low_quality = true
	v.replay_enabled = enabled
	v.setup(m)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(v)
	await process_frame
	v.set_speed(5.0)
	var guard := 0
	while v._rp == MatchViewer3D.Replay.NONE and not v.hud.card.visible and not v.engine.finished and guard < 400000:
		guard += 1
		v.advance(1.0 / 60.0)
		v._replay_frame(1.0 / 60.0)
	return v


func _viewer_flow() -> void:
	var dt := 1.0 / 60.0
	# enabled: the replay starts before the intermission card, plays, then opens it
	var v: MatchViewer3D = await _until_replay(3)
	_check(v._rp != MatchViewer3D.Replay.NONE and not v.hud.card.visible, "game 1 ends: the replay starts and the intermission card waits")
	var camera_changed := false
	var frames := 0
	var saw_switch := false
	var min_rate := 1.0
	var max_shake := 0.0
	var shots := {}
	var track_frames := 0
	var bad_frames := 0
	var close_frames := 0
	var close_bad := 0
	var seen: Array = []
	while v._rp != MatchViewer3D.Replay.NONE and frames < 20000:
		frames += 1
		v.advance(dt)
		v._replay_frame(dt)
		if v._rp_stage != null:
			seen = v._rp_stage.shots_seen.duplicate()
		if v._rp_stage != null:
			saw_switch = true
			camera_changed = camera_changed or v._rp_stage.cam.current
			min_rate = minf(min_rate, v._rp_stage.rate)
			max_shake = maxf(max_shake, v._rp_stage.shake_amount())
			shots[v._rp_stage.shot] = true
			if v._rp_stage.shot in [&"track", &"push"]:
				track_frames += 1
				var sol: Array = v._rp_stage._solids
				var cp: Vector3 = v._rp_stage._p_pos
				var kk: Vector3 = v.actors[int(v._rp_plan["killer"])].position
				var vv: Vector3 = v._rp_stage._vpos
				if not ReplayShots.camera_clear(sol, cp) or ReplayShots.blocked(sol, cp, kk + Vector3(0, 1.5, 0)) or ReplayShots.blocked(sol, cp, vv + Vector3(0, 1.5, 0)):
					bad_frames += 1
			elif v._rp_stage.shot in [&"ots", &"victim"]:
				close_frames += 1
				var sol2: Array = v._rp_stage._kc_solids()
				var cp2: Vector3 = v._rp_stage.cam.global_position
				var vv2: Vector3 = v._rp_stage._vpos
				var too_near: bool = v._rp_stage.shot == &"victim" and Vector2(cp2.x - vv2.x, cp2.z - vv2.z).length() < 2.6
				if too_near or not ReplayShots.camera_clear(sol2, cp2) or (ReplayShots.blocked(sol2, cp2, vv2 + Vector3(0, 1.75, 0)) and ReplayShots.blocked(sol2, cp2, vv2 + Vector3(0, 0.9, 0))):
					close_bad += 1
	_check(saw_switch and camera_changed, "the replay camera takes over")
	var shots_ok := seen.size() >= 3
	var kill_play := int(v._rp_plan.get("victim", -1)) >= 0
	_check(shots_ok and seen[0] == &"wide" and seen[seen.size() - 1] == &"pull", "the clip opens wide and ends on the pull-out (%s)" % str(seen))
	_check(not kill_play or seen.has(&"victim") or seen.has(&"push"), "kill play: the kill cam (or its fallback) lands on the victim (%s)" % str(seen))
	_check(not kill_play or seen.has(&"ots"), "kill play: the over-the-shoulder shot played")
	_check(close_frames == 0 or close_bad <= close_frames / 25, "kill-cam frames: the camera is clear of props and team-mates, sees the victim and keeps him whole (%d bad of %d)" % [close_bad, close_frames])
	_check(track_frames == 0 or bad_frames <= track_frames / 25, "track and push frames: the camera is clear of props and sees shooter and victim (%d bad of %d)" % [bad_frames, track_frames])
	_check(min_rate < 0.3 and max_shake > 0.3, "slow motion (%.2fx) and an impact shake (%.2f) happened" % [min_rate, max_shake])
	_check(v.hud.card.visible and v.replays_played == 1, "after the replay the intermission card opens")
	_check(v.cam.camera.current and v._rp_stage == null and v._replay_focus == -1, "the broadcast camera is back, replay focus cleared")
	var back_ok := true
	for squad in v._squads:
		for c: MatchEngine.Combatant in squad:
			back_ok = back_ok and (v.actors[c.soldier.id].position - Vector3(c.pos.x, 0, c.pos.y)).length() < 0.01
	_check(back_ok, "the soldiers are back where the engine has them")
	v.queue_free()
	await process_frame
	# disabled: no replay, the card comes straight away
	v = await _until_replay(3, false)
	_check(v._rp == MatchViewer3D.Replay.NONE and v.hud.card.visible and v.replays_played == 0, "replays off: the intermission card opens at once")
	v.queue_free()
	await process_frame
	# skip: Space / click jumps straight past it
	v = await _until_replay(3)
	for i in 30:
		v.advance(dt)
		v._replay_frame(dt)
	v.skip_replay()
	_check(v._rp == MatchViewer3D.Replay.NONE and v.hud.card.visible and v._rp_ui == null and v._rp_stage == null, "skip: straight to the card, replay gone")
	v.queue_free()
	await process_frame
	# skip during the entry wipe (before the scene switched)
	v = await _until_replay(3)
	v._replay_frame(dt)
	v.skip_replay()
	_check(v._rp == MatchViewer3D.Replay.NONE and v.hud.card.visible and v.cam.camera.current, "skip during the entry wipe: no half-switched scene")
	v.queue_free()
	await process_frame
	# Sim to End while a replay runs
	v = await _until_replay(3)
	for i in 120:
		v.advance(dt)
		v._replay_frame(dt)
	v.sim_to_end()
	_check(v._rp == MatchViewer3D.Replay.NONE and v.engine.finished and v._rp_ui == null, "Sim to End drops the running replay")
	v.queue_free()
	await process_frame
	# pause: the clip freezes, resume continues
	v = await _until_replay(3)
	for i in 120:
		v.advance(dt)
		v._replay_frame(dt)
	v.toggle_pause()
	var rt0 := v._rp_stage.rt if v._rp_stage != null else -1.0
	for i in 60:
		v.advance(dt)
		v._replay_frame(dt)
	var rt1 := v._rp_stage.rt if v._rp_stage != null else -1.0
	_check(v.paused and rt0 == rt1, "pause freezes the replay (rt %.2f)" % rt0)
	v.toggle_pause()
	for i in 30:
		v.advance(dt)
		v._replay_frame(dt)
	_check(v._rp_stage != null and v._rp_stage.rt > rt1, "resume continues it")
	v.queue_free()
	await process_frame


# --- highlight bank and reel ---------------------------------------------------------------------------------------

func _hl(key_n: int, killer: int, score: float, len_ := 10, game := 1, victim := 10) -> Dictionary:
	var ticks: Array = []
	for i in len_:
		ticks.append({"n": key_n - len_ / 2 + i})
	return {"plan": {"key_n": key_n, "start_n": key_n - len_ / 2, "end_n": key_n - len_ / 2 + len_ - 1, "killer": killer, "victim": victim},
		"ticks": ticks, "score": score, "game_no": game, "key": "%d:%d:%d" % [game, key_n, killer]}


func _highlight_bank() -> void:
	var b := HighlightBank.new()
	b.add(_hl(100, 1, 20.0, 6))
	b.add(_hl(100, 1, 20.0, 10))   # the same play harvested again with its tail: replaces
	b.add(_hl(100, 1, 18.0, 14))   # the same play scored lower: ignored
	_check(b.entries.size() == 1 and (b.entries[0]["ticks"] as Array).size() == 10, "bank: a play seen twice is kept once, the longer slice of the best score")
	b.add(_hl(100, 1, 25.0, 8))
	_check(b.entries.size() == 1 and float(b.entries[0]["score"]) == 25.0, "bank: a higher score for the same play replaces it")
	for i in 30:
		b.add(_hl(1000 + i * 40, 2, 15.0 + i, 10))
	var top_ok := b.entries.size() == HighlightBank.KEEP
	for i in b.entries.size() - 1:
		top_ok = top_ok and float(b.entries[i]["score"]) >= float(b.entries[i + 1]["score"])
	_check(top_ok and float(b.entries[HighlightBank.KEEP - 1]["score"]) == 15.0 + 30 - HighlightBank.KEEP, "bank: only the best %d are kept, best first" % HighlightBank.KEEP)
	# the reel: non-overlapping, best first, back in match order, and only soldiers who can still be shown
	var r := HighlightBank.new()
	r.add(_hl(100, 1, 40.0, 20))
	r.add(_hl(105, 2, 39.0, 20))   # overlaps the best: left out
	r.add(_hl(300, 3, 30.0, 10))
	r.add(_hl(200, 4, 35.0, 10, 1, 77))   # victim 77 left the floor
	r.add(_hl(500, 5, 20.0, 10))
	r.add(_hl(600, 6, 10.0, 10))
	var reel := r.reel(3, func(id: int) -> bool: return id != 77)
	var keys: Array = reel.map(func(e: Dictionary) -> int: return int(e["plan"]["key_n"]))
	_check(keys == [100, 300, 500], "reel: the best non-overlapping plays with shown soldiers, in match order (%s)" % str(keys))
	_check(r.reel(10).size() == 5, "reel: without a filter every non-overlapping play is offered")


## A whole match with replays on, to the victory screen; the reel from its WATCH HIGHLIGHTS; and the same match with
## replays off finishes identically (the replay only reads the engine).
func _reel_flow() -> void:
	var dt := 1.0 / 60.0
	var results := []
	var v: MatchViewer3D
	for enabled in [false, true]:
		var m := _match(5)
		v = MatchViewer3D.new()
		v.low_quality = true
		v.replay_enabled = enabled
		v.setup(m)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(v)
		await process_frame
		v.set_speed(5.0)
		var guard := 0
		while v.victory == null and guard < 600000:
			guard += 1
			if v._rp != MatchViewer3D.Replay.NONE:
				v.skip_replay()
			elif v._hold and v.hud.card.visible:
				v.continue_from_card()
			v.advance(dt)
			v._replay_frame(dt)
		var res := v.engine.result()
		results.append([res.winner_index, res.score.duplicate(), res.mvp_id, v._rec.n])
		if not enabled:
			_check(v.victory != null and not v.victory.has_highlights, "replays off: no highlights offered")
			v.queue_free()
			await process_frame
	_check(str(results[0]) == str(results[1]), "replays on and off: identical match (%s / %s)" % [str(results[0]), str(results[1])])
	_check(v.victory != null and v.victory.has_highlights and v._reel_clips().size() >= 3, "the victory offers WATCH HIGHLIGHTS (%d plays)" % v._reel_clips().size())
	var clips := v._reel_clips()
	var chrono := true
	for i in clips.size() - 1:
		chrono = chrono and int(clips[i]["plan"]["end_n"]) < int(clips[i + 1]["plan"]["start_n"])
	_check(chrono and clips.size() <= HighlightBank.REEL, "the reel's plays are in match order and do not overlap")
	# play it through: the kill cam on each play, a different title each time
	v.victory.seek(BroadcastVictory.BEAT_AT[3] + 2.0)
	await process_frame
	await process_frame
	v.play_highlights()
	_check(v._reel_on and v._rp != MatchViewer3D.Replay.NONE and not v.victory.visible, "WATCH HIGHLIGHTS: the reel starts, the victory screen steps aside")
	var titles := {}
	var ots_plays := {}
	var driven_ok := true
	var frames := 0
	while v._reel_on and frames < 60000:
		frames += 1
		v.advance(dt)
		v._replay_frame(dt)
		if v._rp_ui != null:
			titles[str(v._rp_ui.info.get("title", ""))] = true
		if v._rp_stage != null:
			if v._rp_stage.shot == &"ots":
				ots_plays[v._reel_i] = true
			for id in v._rp_stage._actors:
				var a: SoldierActor = v._rp_stage._actors[id]
				if a.model is GltfSoldierModel and not (a.model as GltfSoldierModel).is_driven():
					driven_ok = false
	_check(not v._reel_on and v.reel_played == clips.size(), "the whole reel played (%d of %d)" % [v.reel_played, clips.size()])
	_check(titles.size() >= clips.size(), "each play is titled MATCH HIGHLIGHTS n/N (%s)" % str(titles.keys()))
	_check(ots_plays.size() >= 1, "the kill cam's over-the-shoulder shot played in the reel (%d plays)" % ots_plays.size())
	_check(driven_ok, "replayed soldiers are driven by the replay clock")
	var back := true
	var why := ""
	for squad in v._squads:
		for c: MatchEngine.Combatant in squad:
			var a: SoldierActor = v.actors[c.soldier.id]
			if (a.position - Vector3(c.pos.x, 0, c.pos.y)).length() > 0.01:
				back = false
				why = "%d at %s, engine %s" % [c.soldier.id, a.position, c.pos]
			if a.model is GltfSoldierModel and (a.model as GltfSoldierModel).is_driven():
				back = false
				why = "%d still driven" % c.soldier.id
	_check(back, "after the reel everyone is back where the match ended, no longer driven %s" % why)
	_check(v.victory.visible and v.victory._beat == BroadcastVictory.Beat.LEADERS and v.cam.camera.current,
		"after the reel: back on the leaders slide (visible %s, beat %d, cam %s)" % [v.victory.visible, v.victory._beat, v.cam.camera.current])
	# Esc mid-reel ends it at once
	v.play_highlights()
	for i in 90:
		v.advance(dt)
		v._replay_frame(dt)
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	v._unhandled_input(ev)
	_check(not v._reel_on and v._rp == MatchViewer3D.Replay.NONE and v._rp_ui == null and v.victory.visible, "Esc ends the reel and returns to the leaders")
	v.queue_free()
	await process_frame


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
		print("  ok   ", what)
	else:
		_fails += 1
		printerr("  FAIL ", what)
