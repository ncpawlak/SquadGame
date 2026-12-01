extends SceneTree
## Movement-quality probe for the soldier separation: over a batch of matches, per movement mode, how often a
## soldier reverses direction (vibrating / orbiting shows up as many reversals), how long soldiers sit held up by
## a neighbour, how many teammate pairs sit closer than 1.2 m, and how much ground they cover.
##   godot --headless --path . --script res://tools/sim_separation_probe.gd     (MATCHES=<n>, default 12)


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var n := int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 12
	for legacy in [true, false]:
		MatchEngine.legacy_movement = legacy
		var reversals := 0
		var vibrating := 0
		var causes := {}
		var moving := 0
		var idle := 0
		var close_pairs := 0
		var pair_ticks := 0
		var longest_jam := 0
		var nudges := 0
		var dist := 0.0
		var ticks := 0
		for i in n:
			var a: Team = teams[(i * 5) % teams.size()]
			var b: Team = teams[(i * 5 + 2) % teams.size()]
			var e := MatchEngine.new()
			e.start(a, b, 700 + i, ArenaMap.for_team(a.abbrev), Weather.roll(700 + i, a.abbrev), 0.0)
			var last_dir := {}
			var jam_run := {}
			var flip_run := {}
			while e.step():
				ticks += 1
				for sq in e.squads:
					for c: MatchEngine.Combatant in sq:
						if not c.alive:
							continue
						var step := c.pos - c.prev_pos
						if step.length() > 0.05:
							moving += 1
							dist += step.length()
							var dir := step.normalized()
							if last_dir.has(c) and last_dir[c].dot(dir) < -0.5:
								reversals += 1
								flip_run[c] = flip_run.get(c, 0) + 1
								if flip_run[c] == 3:
									vibrating += 1  # three flips in a row: going back and forth on the spot
									var why := "other"
									if c.nudge_until >= e._tick:
										why = "nudge"
									elif c.lane_wait > 0.0 or _near_lane(e, c):
										why = "lane"
									elif c.jam_with != null or c.jam_ticks > 0:
										why = "jam"
									elif c.cover_spot != Vector2.INF:
										why = "cover"
									elif c.hunting:
										why = "hunting"
									causes[why] = causes.get(why, 0) + 1
							else:
								flip_run[c] = 0
							last_dir[c] = dir
							jam_run[c] = 0
						else:
							idle += 1
							last_dir.erase(c)
							if c.jam_ticks > 0:
								jam_run[c] = jam_run.get(c, 0) + 1
								longest_jam = maxi(longest_jam, jam_run[c])
						if c.nudge_until == e._tick + MatchEngine.NUDGE_TICKS:
							nudges += 1
					for j in sq.size():
						for k in range(j + 1, sq.size()):
							if sq[j].alive and sq[k].alive:
								pair_ticks += 1
								if sq[j].pos.distance_to(sq[k].pos) < 1.2:
									close_pairs += 1
		print("%s: vibrating episodes (3+ consecutive reversals) %d; reversals %.2f%% of moving soldier-ticks, moving %.0f%% of alive ticks, teammate pairs under 1.2 m %.2f%% of pair-ticks, nudges %d, longest jam %d ticks, ground %.1f m/soldier-tick, vibrating causes %s" % [
			"legacy" if legacy else "new   ", vibrating, 100.0 * reversals / maxf(moving, 1), 100.0 * moving / maxf(moving + idle, 1),
			100.0 * close_pairs / maxf(pair_ticks, 1), nudges, longest_jam, dist / maxf(moving, 1), str(causes)])
	MatchEngine.legacy_movement = false
	quit(0)


func _near_lane(e: MatchEngine, c: MatchEngine.Combatant) -> bool:
	return e.friendly_lane_owner(c, c.pos, 1.2) != null
