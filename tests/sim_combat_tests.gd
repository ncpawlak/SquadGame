extends SceneTree
## Line of sight at the trigger and the ammo model in the match engine.
##  - no shot (and no tracer end point) passes through a sight-blocking prop (tall kinds); the legacy combat model's
##    leak count is printed for comparison;
##  - every burst uses exactly ROUNDS_PER_BURST rounds, the magazine stays in 0..MAG_SIZE, nobody fires while
##    reloading, every reload ends with a full magazine, lives start with a full magazine;
##  - reports reloads per soldier per game and the share of fighting time spent reloading.
## Run: godot --headless --path . --script res://tests/sim_combat_tests.gd      MATCHES=<n> (default 40)

var _failures := 0
var _passes := 0
var _teams: Array = []


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_teams = Season.new_franchise(777, 0).league.teams
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		printerr("FAIL: ", what)


func _run() -> void:
	var n := int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 40
	var fields: Array = [""] + ArenaMap.authored()
	var legacy_res := _audit(true, n, fields)
	var new_res := _audit(false, n, fields)
	for r in [legacy_res, new_res]:
		print("%s combat: %d shots/bursts, %d through a sight-blocking prop, %d tracer ends short of the target, %d through a fence (see-through, not blocked)" % [
			r["name"], r["bursts"], r["through_wall"], r["end_short"], r["through_fence"]])
	_check(legacy_res["through_wall"] > 0, "baseline: the legacy combat model leaks shots through walls (%d)" % legacy_res["through_wall"])
	_check(new_res["through_wall"] == 0, "no shot passes through a sight-blocking prop (%d of %d)" % [new_res["through_wall"], new_res["bursts"]])
	_check(new_res["end_short"] == 0, "no tracer end point stops at a wall: every shot reaches its target (%d)" % new_res["end_short"])
	_check(new_res["bad_burst"] == 0, "every burst uses exactly %d rounds (%d bad)" % [MatchEngine.ROUNDS_PER_BURST, new_res["bad_burst"]])
	_check(new_res["mag_range"] == 0, "magazine always within 0..%d (%d bad)" % [MatchEngine.MAG_SIZE, new_res["mag_range"]])
	_check(new_res["fired_reloading"] == 0, "nobody fires while reloading (%d)" % new_res["fired_reloading"])
	_check(new_res["bad_reload_end"] == 0, "every reload ends with a full magazine (%d bad)" % new_res["bad_reload_end"])
	_check(new_res["bad_spawn"] == 0, "lives start with a full magazine (%d bad)" % new_res["bad_spawn"])
	_check(new_res["reloads"] > 0, "reloads happen")
	for r in [legacy_res, new_res]:
		print("%s: %.2f reloads per soldier per game, reloading %.1f%% of fighting time (%.1f%% of all alive time), accuracy %.1f%%, kills per match %.1f" % [
			r["name"], float(r["reloads"]) / maxf(r["soldier_games"], 1), 100.0 * r["reload_ticks"] / maxf(r["fight_ticks"], 1),
			100.0 * r["reload_ticks_all"] / maxf(r["alive_ticks"], 1), 100.0 * r["hits"] / maxf(r["shots"], 1), float(r["kills"]) / n])
	print("Sim combat tests: %d passed, %d failed" % [_passes, _failures])
	quit(1 if _failures > 0 else 0)


func _audit(legacy: bool, n: int, fields: Array) -> Dictionary:
	MatchEngine.legacy_movement = legacy
	MatchEngine.legacy_combat = legacy
	var out := {"name": "legacy" if legacy else "new   ", "bursts": 0, "through_wall": 0, "end_short": 0, "through_fence": 0,
		"bad_burst": 0, "mag_range": 0, "fired_reloading": 0, "bad_reload_end": 0, "bad_spawn": 0, "reloads": 0,
		"soldier_games": 0, "reload_ticks": 0, "fight_ticks": 0, "reload_ticks_all": 0, "alive_ticks": 0, "hits": 0,
		"shots": 0, "kills": 0}
	var mag_max := MatchEngine.mag_size()
	for i in n:
		var a: Team = _teams[(i * 7) % _teams.size()]
		var b: Team = _teams[(i * 7 + 3) % _teams.size()]
		if a == b:
			b = _teams[(i * 7 + 4) % _teams.size()]
		var f: String = fields[i % fields.size()]
		var field := ArenaMap.legacy() if f == "" else ArenaMap.for_team(f)
		var seed_value := 20000 + i * 17
		var e := MatchEngine.new()
		e.start(a, b, seed_value, field, Weather.roll(seed_value, a.abbrev), 0.0)
		e.record = true
		var fences: Array[Rect2] = []
		for p in field.props:
			if p["k"] == &"fence":
				fences.append(p["rect"])
		var prev := {}
		var games_seen := 0
		while e.step():
			for ev: Dictionary in e.visual_events:
				if ev["t"] == "shot":
					out["bursts"] += 1
					var from: Vector2 = ev["from"]
					var to: Vector2 = ev["to"]
					if not field.line_of_sight(from, to):
						out["through_wall"] += 1
					if ev.has("end") and not (ev["end"] as Vector2).is_equal_approx(to):
						out["end_short"] += 1
					for r in fences:
						if ArenaMap.seg_hits_rect(from, to, r):
							out["through_fence"] += 1
							break
					if not legacy and int(ev["shots"]) != MatchEngine.ROUNDS_PER_BURST:
						out["bad_burst"] += 1
				elif ev["t"] == "game_start":
					games_seen += 1
					out["soldier_games"] += 10
			e.visual_events.clear()
			for sq in e.squads:
				for c: MatchEngine.Combatant in sq:
					var st: Array = prev.get(c, [c.mag, 0])
					if c.mag < 0 or c.mag > mag_max:
						out["mag_range"] += 1
					if not legacy:
						var dm: int = st[0] - c.mag
						if dm != 0 and dm != MatchEngine.ROUNDS_PER_BURST and c.mag != mag_max and c.mag != mag_max - MatchEngine.ROUNDS_PER_BURST:
							out["bad_burst"] += 1
						if st[1] > 1 and dm > 0:
							out["fired_reloading"] += 1
						if st[1] > 0 and c.reload_ticks == 0 and c.mag < mag_max - MatchEngine.ROUNDS_PER_BURST:
							out["bad_reload_end"] += 1
					if c.reload_ticks > 0 and st[1] == 0:
						out["reloads"] += 1
					if c.alive:
						out["alive_ticks"] += 1
						var fighting := not c.visible.is_empty() or e._tick - c.last_contact_tick <= MatchEngine.CONTACT_MEMORY
						if fighting:
							out["fight_ticks"] += 1
						if c.reload_ticks > 0:
							out["reload_ticks_all"] += 1
							if fighting:
								out["reload_ticks"] += 1
					prev[c] = [c.mag, c.reload_ticks]
		out["fired_reloading"] += e.ammo_violations
		if not legacy:
			# A fresh life starts with a full magazine.
			var probe := MatchEngine.new()
			probe.start(a, b, seed_value, field, Weather.clear(), 0.0)
			probe.step()
			for sq in probe.squads:
				for c: MatchEngine.Combatant in sq:
					if c.mag != mag_max:
						out["bad_spawn"] += 1
		var r := e.result()
		for id in r.box:
			out["hits"] += int(r.box[id]["hits"])
			out["shots"] += int(r.box[id]["shots"])
			out["kills"] += int(r.box[id]["kills"])
	MatchEngine.legacy_movement = false
	MatchEngine.legacy_combat = false
	return out
