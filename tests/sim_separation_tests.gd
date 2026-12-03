extends SceneTree
## Soldier separation and teammate awareness in the match engine.
##  - no two live soldiers closer than MatchEngine.SEPARATION_M at any tick, none inside a prop, on every field,
##    in all three game modes, over many seeds; and every game finishes before the stalemate guard;
##  - respawns never overlap a live soldier;
##  - friendly-lane crossings (a mover inside a teammate's firing corridor) drop sharply versus legacy movement;
##  - the new movement is deterministic, and the legacy switch still moves soldiers through each other.
## Run: godot --headless --path . --script res://tests/sim_separation_tests.gd
## SEEDS=<n> seeds per field and mode (default 3); prints the game-length distribution for legacy and new movement.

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
	var seeds := int(OS.get_environment("SEEDS")) if OS.get_environment("SEEDS") != "" else 3
	_spawn_checks()
	if OS.get_environment("SKIP_SWEEP") != "1":
		_separation_sweep(seeds)
	_lane_crossings()
	_determinism()
	print("Sim separation tests: %d passed, %d failed" % [_passes, _failures])
	quit(1 if _failures > 0 else 0)


func _pair(i: int) -> Array:
	var a: Team = _teams[(i * 7) % _teams.size()]
	var b: Team = _teams[(i * 7 + 3) % _teams.size()]
	if a == b:
		b = _teams[(i * 7 + 4) % _teams.size()]
	return [a, b]


## Plays exactly one game of `mode_idx` (0 TDM, 1 KOTH, 2 sudden death) and calls `per_tick(engine)` after each step.
func _play_game(a: Team, b: Team, seed_value: int, field: ArenaMap, mode_idx: int, per_tick: Callable) -> MatchEngine:
	var e := MatchEngine.new()
	e.start_from(a, b, seed_value, field, Weather.roll(seed_value, a.abbrev), 0.0, mode_idx, 0, 0)
	while e.step():
		per_tick.call(e)
		if e.game_number() > mode_idx + 1:
			break
		if e.result().games.size() > 0:
			break
	return e


func _min_pair_distance(e: MatchEngine) -> float:
	var best := INF
	var all: Array = e.squads[0] + e.squads[1]
	for i in all.size():
		var p: MatchEngine.Combatant = all[i]
		if not p.alive:
			continue
		for j in range(i + 1, all.size()):
			var q: MatchEngine.Combatant = all[j]
			if q.alive:
				best = minf(best, p.pos.distance_to(q.pos))
	return best


func _separation_sweep(seeds: int) -> void:
	var fields: Array = [""] + ArenaMap.authored()
	var modes := ["TDM", "KOTH", "SD"]
	var worst := INF
	var blocked_ticks := 0
	var games := 0
	var stalled := 0
	var lengths := {true: [], false: []}
	var n := 0
	for legacy in [false, true]:
		MatchEngine.legacy_movement = legacy
		for f in fields:
			var field := ArenaMap.legacy() if f == "" else ArenaMap.for_team(f)
			for mi in 3:
				for k in seeds:
					n += 1
					var pr := _pair(n)
					var tracker := {"min": INF, "blocked": 0}
					var e := _play_game(pr[0], pr[1], 5000 + n * 13 + k, field, mi, func(eng: MatchEngine):
						tracker["min"] = minf(tracker["min"], _min_pair_distance(eng))
						for sq in eng.squads:
							for c: MatchEngine.Combatant in sq:
								if c.alive and eng.arena.blocked(c.pos):
									tracker["blocked"] += 1)
					var g: Array = e.result().games
					if g.is_empty():
						_check(false, "%s %s seed %d finished (legacy %s)" % [f, modes[mi], k, legacy])
						continue
					var dur: float = g[0]["duration_s"]
					lengths[legacy].append(dur)
					if not legacy:
						games += 1
						worst = minf(worst, tracker["min"])
						blocked_ticks += tracker["blocked"]
						if dur >= MatchEngine.ARENA_SAFETY_LIMIT_S - 1.0:
							stalled += 1
							printerr("  stalled: field '%s' %s seed %d" % [f, modes[mi], k])
	MatchEngine.legacy_movement = false
	_check(worst >= MatchEngine.SEPARATION_M - 0.001, "no two live soldiers closer than %.2f m in %d games (closest %.3f)" % [MatchEngine.SEPARATION_M, games, worst])
	_check(blocked_ticks == 0, "no live soldier inside a prop or off the field (%d soldier-ticks)" % blocked_ticks)
	_check(stalled == 0, "every game finishes before the stalemate guard (%d stalled)" % stalled)
	for legacy in [true, false]:
		var a: Array = lengths[legacy]
		a.sort()
		var tot := 0.0
		for v in a:
			tot += v
		print("game length (s), %s movement: n=%d mean %.0f p50 %.0f p90 %.0f max %.0f" % [
			"legacy" if legacy else "new   ", a.size(), tot / maxf(a.size(), 1), a[a.size() / 2], a[int(a.size() * 0.9)], a[a.size() - 1]])


## Counts mover-ticks spent inside a teammate's firing lane over a batch of matches.
func _crossings(legacy: bool, matches: int) -> Dictionary:
	MatchEngine.legacy_movement = legacy
	var crossed := 0
	var patient := 0
	var sustained := 0
	var in_lane_before := {}
	var moves := 0
	var ticks := 0
	for i in matches:
		var pr := _pair(i + 100)
		var e := MatchEngine.new()
		var seed_value := 9000 + i
		e.start(pr[0], pr[1], seed_value, ArenaMap.for_team(pr[0].abbrev), Weather.roll(seed_value, pr[0].abbrev), 0.0)
		while e.step():
			ticks += 1
			for sq in e.squads:
				for c: MatchEngine.Combatant in sq:
					if not c.alive or c.pos.distance_to(c.prev_pos) < 0.05:
						in_lane_before[c] = false
						continue
					moves += 1
					if e.friendly_lane_owner(c, c.pos) != null:
						crossed += 1
						if in_lane_before.get(c, false):
							sustained += 1
						if c.lane_ignore_until > e._tick:
							patient += 1
						in_lane_before[c] = true
					else:
						in_lane_before[c] = false
	MatchEngine.legacy_movement = false
	return {"crossed": crossed, "moves": moves, "ticks": ticks, "patience": patient, "sustained": sustained}


func _lane_crossings() -> void:
	var matches := 8
	var old := _crossings(true, matches)
	var neu := _crossings(false, matches)
	var r_old := float(old["crossed"]) / maxf(old["moves"], 1)
	var r_new := float(neu["crossed"]) / maxf(neu["moves"], 1)
	print("friendly-lane crossings over %d matches: legacy %d of %d moving soldier-ticks (%.2f%%), new %d of %d (%.2f%%)" % [
		matches, old["crossed"], old["moves"], 100.0 * r_old, neu["crossed"], neu["moves"], 100.0 * r_new])
	print("  of the new crossings, %d were deliberate (patience ran out) and %d lasted two ticks or more (legacy: %d)" % [neu["patience"], neu["sustained"], old["sustained"]])
	_check(old["crossed"] > 200, "legacy movement crosses lanes often enough to measure (%d)" % old["crossed"])
	_check(float(neu["sustained"]) < float(old["sustained"]) * 0.3, "new movement cuts sustained lane crossings (2+ ticks in a row) by more than 70%% (%d -> %d)" % [old["sustained"], neu["sustained"]])
	_check(r_new < r_old * 0.4, "new movement cuts friendly-lane crossings by more than 60%% (%.2f%% -> %.2f%%)" % [100.0 * r_old, 100.0 * r_new])


func _signature(r: MatchResult) -> String:
	var parts: Array[String] = [str(r.winner_index), str(r.score), "".join(r.events)]
	var ids := r.box.keys()
	ids.sort()
	for id in ids:
		parts.append(str(r.box[id]["distance"]))
	return "".join(parts).sha256_text()


func _determinism() -> void:
	var pr := _pair(3)
	var f := ArenaMap.for_team(pr[0].abbrev)
	var a := _signature(MatchEngine.simulate(pr[0], pr[1], 4242, f))
	var b := _signature(MatchEngine.simulate(pr[0], pr[1], 4242, f))
	_check(a == b, "new movement: same seed, same match")
	MatchEngine.legacy_movement = true
	var c := _signature(MatchEngine.simulate(pr[0], pr[1], 4242, f))
	MatchEngine.legacy_movement = false
	_check(a != c, "legacy switch really runs the old movement")


## A team that respawns on top of an enemy survivor is moved clear of him (and never into a prop).
func _spawn_checks() -> void:
	var pr := _pair(1)
	var e := MatchEngine.new()
	e.start(pr[0], pr[1], 77, ArenaMap.for_team(pr[0].abbrev), Weather.clear(), 0.0)
	e.step()
	var squad: Array = e.squads[0]
	for c: MatchEngine.Combatant in squad:
		c.alive = false
	# Park every enemy on a respawn spot of team 0.
	var enemies: Array = e.squads[1]
	for i in enemies.size():
		var en: MatchEngine.Combatant = enemies[i]
		en.pos = ArenaMap.world(0, pr[0].scheme.spawn_of(squad[i % squad.size()].slot_id)) + Vector2(0.1, 0.0)
	e._spawn(squad, false)
	_check(_min_pair_distance(e) >= MatchEngine.SEPARATION_M - 0.001, "respawning team never overlaps live enemies (%.2f)" % _min_pair_distance(e))
	var bad := 0
	for c: MatchEngine.Combatant in squad:
		if e.arena.blocked(c.pos):
			bad += 1
	_check(bad == 0, "respawned soldiers are not inside props")
