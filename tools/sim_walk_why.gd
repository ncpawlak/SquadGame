extends SceneTree
## Where the walking goes: over 30 matches, every soldier-tick spent walking (not a fighting side step), grouped by why.
##   godot --headless --path . --script res://tools/sim_walk_why.gd      (FIGHT=legacy switches the fight behaviours off)
func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_run.call_deferred()
func _run() -> void:
	MatchEngine.legacy_fight = OS.get_environment("FIGHT") == "legacy"
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var fields: Array = [""] + ArenaMap.authored()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000
	var why := {}
	var total := 0
	var walk := 0
	for i in 30:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		while b == a:
			b = teams[rng.randi() % teams.size()]
		var f: String = fields[i % fields.size()]
		var field := ArenaMap.legacy() if f == "" else ArenaMap.for_team(f)
		var e := MatchEngine.new()
		e.start(a, b, 9000 + i * 13, field, Weather.roll(9000 + i * 13, a.abbrev), 0.0)
		while e.step():
			for c: MatchEngine.Combatant in e._everyone:
				if not c.alive:
					continue
				total += 1
				if c.pos.distance_squared_to(c.prev_pos) <= 0.01 or c.strafe_tick == e._tick:
					continue
				walk += 1
				var contact := not c.visible.is_empty()
				var k := "contact " if contact else "none    "
				if e._mode == MatchEngine.MODE_KOTH and c.goes_point:
					k += "koth goer"
				elif c.role == Scheme.Role.FLEX and c.flank_progress < 1.0:
					k += "flank run"
				elif c.hunting:
					k += "hunting"
				elif c.falling_back:
					k += "falling back"
				elif e._tick - c.spawn_tick < 40:
					k += "just spawned (<20s)"
				elif c.cover_spot != Vector2.INF:
					k += "to cover"
				elif e._tick < c.eng_until and not contact:
					k += "pushing contact"
				else:
					k += "open advance"
				why[k] = why.get(k, 0) + 1
	var keys: Array = why.keys()
	keys.sort_custom(func(x, y): return why[x] > why[y])
	print("walking ticks %d of %d alive (%.1f%%)" % [walk, total, 100.0 * walk / total])
	for k in keys:
		print("  %-32s %5.1f%% of alive time" % [k, 100.0 * why[k] / total])
	quit(0)
