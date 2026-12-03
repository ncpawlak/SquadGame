extends SceneTree
## Fight-behaviour probe for the soldier AI work (Phase 0 measures, Phase 1 re-measures). Pure observer: it
## watches the engine from outside after every tick and changes nothing.
##   godot --headless --path . --script res://tools/sim_ai_probe.gd
## MATCHES=<n> (default 100, spread over every field), SENS=<n> (matches per rating test, default 100, 0 = skip),
## FIGHT=legacy|new (default new; "legacy" sets MatchEngine.legacy_fight when that flag exists),
## SEED=<n> (default 9000).
## Reports: where soldier-time goes (shooting / reloading / moving / in cover / waiting / standing), bursts per
## soldier per game, fire rate by distance band, share of bursts fired by soldiers within 3 m of an enemy, how often
## a soldier walks while an enemy is within 3 m, match and game length, kills, accuracy, and how far five ratings move
## the win rate (95 vs 45 on an otherwise 45 team).

const BANDS := ["melee <3m", "short 3-15m", "medium 15-40m", "long 40m+"]
const STATS := [&"grouping", &"sway", &"reload", &"composure", &"awareness", &"teamwork", &"obj_iq"]


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_run.call_deferred()


static func band_of(d: float) -> int:
	if d < 3.0:
		return 0
	if d < MatchEngine.SHORT_RANGE_MAX:
		return 1
	if d < MatchEngine.MEDIUM_RANGE_MAX:
		return 2
	return 3


func _env(k: String, d: int) -> int:
	return int(OS.get_environment(k)) if OS.get_environment(k) != "" else d


func _run() -> void:
	var n := _env("MATCHES", 100)
	var sens := _env("SENS", 100)
	var base := _env("SEED", 9000)
	# FIGHT=legacy switches every fight behaviour off; FLAGS=states,rate,strafe,cq switches on just those.
	if OS.get_environment("FIGHT") == "legacy":
		MatchEngine.legacy_fight = true
	if OS.get_environment("FLAGS") != "":
		var on := OS.get_environment("FLAGS").split(",")
		MatchEngine.fight_states = on.has("states")
		MatchEngine.fight_rate = on.has("rate")
		MatchEngine.fight_strafe = on.has("strafe")
		MatchEngine.fight_cq = on.has("cq")
		MatchEngine.fight_sprint = on.has("sprint")
		MatchEngine.fight_koth = on.has("koth")
		MatchEngine.fight_focus = on.has("focus")
		MatchEngine.fight_suppress = on.has("suppress")
		MatchEngine.fight_leap = on.has("leap")
		MatchEngine.fight_trade = on.has("trade")
		MatchEngine.fight_mood = on.has("mood")
		MatchEngine.fight_health = on.has("health")
		MatchEngine.fight_react = on.has("react")
	# SET=NAME=value,NAME=value overrides fight tuning variables (numbers; FIGHT_HOLD_M as FRONT:FLEX:CENTER).
	for kv in OS.get_environment("SET").split(",", false):
		var parts := kv.split("=")
		if parts[0] == "FIGHT_HOLD_M":
			var h := parts[1].split(":")
			MatchEngine.FIGHT_HOLD_M = {Scheme.Role.FRONTMAN: float(h[0]), Scheme.Role.FLEX: float(h[1]), Scheme.Role.CENTER: float(h[2])}
		else:
			var sc: GDScript = MatchEngine
			sc.set(parts[0], int(parts[1]) if parts[1].is_valid_int() else float(parts[1]))
			print("  set ", parts[0], " = ", sc.get(parts[0]))
	print("== AI probe: %d matches, fight %s, flags %s ==" % [n, OS.get_environment("FIGHT") if OS.get_environment("FIGHT") != "" else "new", OS.get_environment("FLAGS") if OS.get_environment("FLAGS") != "" else "all"])
	var t0 := Time.get_ticks_msec()
	measure(n, base)
	print("(measure wall %.0f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if sens > 0:
		sensitivity(sens)
	quit(0)


func measure(n: int, base: int) -> void:
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var fields: Array = [""] + ArenaMap.authored()
	var rng := RandomNumberGenerator.new()
	rng.seed = base
	# soldier-tick states
	var st := {"shooting": 0, "reloading": 0, "moving": 0, "strafing": 0, "cover": 0, "waiting": 0, "standing": 0}
	var alive_ticks := 0
	# per game mode: state ticks and alive ticks (the walking / shooting split asked for per mode)
	var by_mode := {}
	var empty_by_age := [0, 0, 0, 0, 0]  # empty hill ticks by seconds since the game began: <20, <40, <80, <160, later
	var hill_ticks := {"team 0": 0, "team 1": 0, "contested": 0, "empty": 0}
	var fight_ticks := 0
	var fight_st := {"shooting": 0, "reloading": 0, "moving": 0, "strafing": 0, "cover": 0, "waiting": 0, "standing": 0}
	var bursts := [0, 0, 0, 0]
	var band_secs := [0.0, 0.0, 0.0, 0.0]
	# the same, counting only ticks he could fire (not reloading, not ducked behind cover): bursts per second of that
	var ready_secs := [0.0, 0.0, 0.0, 0.0]
	var ready_bursts := [0, 0, 0, 0]
	var near_ticks := 0  # soldier-ticks with an enemy within 3 m
	var near_walking := 0
	var near_idle_no_shot := 0
	var bursts_total := 0
	# where the walking happens: by the nearest enemy in sight (none / band), [ticks, moving ticks]
	var by_post := {}
	var by_ctx := {"no contact": [0, 0], "melee <3m": [0, 0], "short": [0, 0], "medium": [0, 0], "long": [0, 0]}
	var bursts_near := 0
	var soldier_games := 0
	var match_s: Array = []
	var game_s := {"tdm": [], "koth": [], "sudden_death": []}
	var kills := []
	var shots := 0.0
	var hits := 0.0
	var long_games := 0
	var games_total := 0
	var kill_bands := [0.0, 0.0, 0.0]
	for i in n:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		while b == a:
			b = teams[rng.randi() % teams.size()]
		var sd := base + i * 13
		var f: String = fields[i % fields.size()]
		var field := ArenaMap.legacy() if f == "" else ArenaMap.for_team(f)
		var e := MatchEngine.new()
		e.start(a, b, sd, field, Weather.roll(sd, a.abbrev), 0.0)
		var last_mag := {}
		while e.step():
			if e.mode() == MatchEngine.MODE_KOTH:
				if e.hill_state() < 0:
					empty_by_age[0 if e._tick < 40 else (1 if e._tick < 80 else (2 if e._tick < 160 else (3 if e._tick < 320 else 4)))] += 1
				hill_ticks[["team 0", "team 1", "contested"][e.hill_state()] if e.hill_state() >= 0 else "empty"] += 1
			for sq in e.squads:
				var foes: Array = e.squads[1 - e.squads.find(sq)]
				for c: MatchEngine.Combatant in sq:
					if not c.alive:
						last_mag.erase(c)
						continue
					var fired: bool = last_mag.has(c) and c.mag < last_mag[c]
					last_mag[c] = c.mag
					# nearest live enemy that is allowed to be shot (not in his own spawn zone)
					var nd := INF
					var near_enemy: MatchEngine.Combatant = null
					for o: MatchEngine.Combatant in foes:
						if o.alive and not o.spawn_safe():
							var d := c.pos.distance_to(o.pos)
							if d < nd:
								nd = d
								near_enemy = o
					var moving := c.pos.distance_squared_to(c.prev_pos) > 0.01
					var strafing: bool = c.strafe_tick == e._tick
					if strafing:
						moving = false  # a side step while fighting is not walking
					var key := "standing"
					if fired:
						key = "shooting"
					elif c.reload_ticks > 0:
						key = "reloading"
					elif strafing:
						key = "strafing"
					elif moving:
						key = "moving"
					elif c.in_cover():
						key = "cover"
					elif c.jam_ticks > 0 or c.lane_wait > 0.0 or c.nudge_until >= e._tick:
						key = "waiting"
					st[key] += 1
					alive_ticks += 1
					var mk := String(e.mode())
					if not by_mode.has(mk):
						by_mode[mk] = {"alive": 0, "shooting": 0, "reloading": 0, "moving": 0, "strafing": 0, "cover": 0, "waiting": 0, "standing": 0}
					by_mode[mk]["alive"] += 1
					by_mode[mk][key] += 1
					var fighting := not c.visible.is_empty() or e._tick - c.last_contact_tick <= MatchEngine.CONTACT_MEMORY
					if fighting:
						fight_ticks += 1
						fight_st[key] += 1
					var ctx := "no contact"
					if not c.visible.is_empty():
						var cd := INF
						for v: MatchEngine.Combatant in c.visible:
							cd = minf(cd, c.pos.distance_to(v.pos))
						ctx = ["melee <3m", "short", "medium", "long"][band_of(cd)]
					by_ctx[ctx][0] += 1
					if ctx != "no contact":
						var pk := "%s/%s" % [String(c.posture), ["F", "C", "X"][c.role] if c.role < 3 else "?"]
						if not by_post.has(pk):
							by_post[pk] = [0, 0]
						by_post[pk][0] += 1
						if moving:
							by_post[pk][1] += 1
					if moving:
						by_ctx[ctx][1] += 1
					if not c.visible.is_empty() and near_enemy != null:
						# fire-rate denominator: soldier-time with an enemy in sight, by the nearest enemy's band
						var vd := INF
						for v: MatchEngine.Combatant in c.visible:
							vd = minf(vd, c.pos.distance_to(v.pos))
						band_secs[band_of(vd)] += MatchEngine.TICK_SECONDS
						if c.reload_ticks == 0 or fired:
							if not c.ducked():
								ready_secs[band_of(vd)] += MatchEngine.TICK_SECONDS
								if fired:
									ready_bursts[band_of(c.pos.distance_to(c.target.pos)) if c.target != null else band_of(vd)] += 1
						if fired:
							var td: float = c.pos.distance_to(c.target.pos) if c.target != null else vd
							bursts[band_of(td)] += 1
					if fired:
						bursts_total += 1
						if nd < 3.0:
							bursts_near += 1
					if nd < 3.0:
						near_ticks += 1
						if moving and not fired:
							near_walking += 1
						if not moving and not fired and c.reload_ticks == 0:
							near_idle_no_shot += 1
		var r := e.result()
		var k := 0.0
		for id in r.box:
			var bx: Dictionary = r.box[id]
			shots += float(bx["shots"])
			hits += float(bx["hits"])
			k += float(bx["kills"])
			soldier_games += int(bx["games"])
			kill_bands[0] += float(bx["kills_short"])
			kill_bands[1] += float(bx["kills_medium"])
			kill_bands[2] += float(bx["kills_long"])
		kills.append(k)
		var total := 0.0
		for g: Dictionary in r.games:
			total += float(g["duration_s"])
			game_s[String(g["mode"])].append(float(g["duration_s"]))
			games_total += 1
			if float(g["duration_s"]) >= 0.9 * MatchEngine.ARENA_SAFETY_LIMIT_S:
				long_games += 1
		match_s.append(total)
	print("\n-- Soldier-time (share of alive soldier-ticks; 'in fight' = enemy in sight or seen within %d ticks) --" % MatchEngine.CONTACT_MEMORY)
	for key in st:
		print("  %-10s all %5.1f%%   in fight %5.1f%%" % [key, 100.0 * st[key] / maxf(alive_ticks, 1), 100.0 * fight_st[key] / maxf(fight_ticks, 1)])
	print("  in-fight share of all alive time: %.1f%%" % (100.0 * fight_ticks / maxf(alive_ticks, 1)))
	print("  walking by what he sees (share of that context's ticks spent moving; share of all alive time):")
	for k in by_ctx:
		print("    %-10s moving %5.1f%%  context is %5.1f%% of alive time" % [k, 100.0 * by_ctx[k][1] / maxf(by_ctx[k][0], 1), 100.0 * by_ctx[k][0] / maxf(alive_ticks, 1)])
	var walk_c := 0
	var walk_n := 0
	for k in by_ctx:
		if k == "no contact":
			walk_n += by_ctx[k][1]
		else:
			walk_c += by_ctx[k][1]
	print("  WALKING (any step that is not a fighting side step, firing or not): %.1f%% of alive time = %.1f%% with no enemy in sight (approach, respawn) + %.1f%% with an enemy in sight" % [
		100.0 * (walk_c + walk_n) / maxf(alive_ticks, 1), 100.0 * walk_n / maxf(alive_ticks, 1), 100.0 * walk_c / maxf(alive_ticks, 1)])
	var pk_sorted: Array = by_post.keys()
	pk_sorted.sort_custom(func(x, y): return by_post[x][0] > by_post[y][0])
	print("  with an enemy in sight, by posture/role (F front, C centre, X flex; share of alive time, moving share):")
	for k in pk_sorted:
		print("    %-18s %5.1f%% of alive time, moving %5.1f%%" % [k, 100.0 * by_post[k][0] / maxf(alive_ticks, 1), 100.0 * by_post[k][1] / maxf(by_post[k][0], 1)])
	print("  per game mode (share of alive soldier-ticks): ")
	for mk in by_mode:
		var bm: Dictionary = by_mode[mk]
		var line := "    %-13s" % mk
		for key in ["shooting", "reloading", "moving", "strafing", "cover", "waiting", "standing"]:
			line += " %s %4.1f%%" % [key, 100.0 * bm[key] / maxf(bm["alive"], 1)]
		print(line)
	var ht := 0
	for k in hill_ticks:
		ht += hill_ticks[k]
	print("  KOTH hill empty ticks by game age (<20 s, <40, <80, <160, later): ", empty_by_age)
	print("  KOTH hill: " + ", ".join(hill_ticks.keys().map(func(k): return "%s %.1f%%" % [k, 100.0 * hill_ticks[k] / maxf(ht, 1)])))
	print("\n-- Bursts --")
	print("  bursts per soldier per game: %.1f   per soldier-minute alive: %.2f" % [
		float(bursts_total) / maxf(soldier_games, 1), bursts_total / maxf(alive_ticks * MatchEngine.TICK_SECONDS / 60.0, 1.0)])
	for i in 4:
		print("  %-14s fire rate %.3f bursts/s (while able to fire %.3f)  (%d bursts over %.0f soldier-s with an enemy this close as the nearest)" % [
			BANDS[i], bursts[i] / maxf(band_secs[i], 1.0), ready_bursts[i] / maxf(ready_secs[i], 1.0), bursts[i], band_secs[i]])
	print("  share of bursts fired by soldiers within 3 m of an enemy: %.1f%%" % (100.0 * bursts_near / maxf(bursts_total, 1)))
	print("  soldier-ticks with an enemy within 3 m: %d (%.2f%% of alive); of those walking without firing %.0f%%, standing without firing %.0f%%" % [
		near_ticks, 100.0 * near_ticks / maxf(alive_ticks, 1), 100.0 * near_walking / maxf(near_ticks, 1), 100.0 * near_idle_no_shot / maxf(near_ticks, 1)])
	print("\n-- Matches --")
	print("  match length s: mean %.0f p50 %.0f p90 %.0f max %.0f" % [_mean(match_s), _pct(match_s, 0.5), _pct(match_s, 0.9), _pct(match_s, 1.0)])
	for m in game_s:
		var g: Array = game_s[m]
		print("  game %-13s n %3d mean %5.0f p50 %5.0f p90 %5.0f max %5.0f" % [m, g.size(), _mean(g), _pct(g, 0.5), _pct(g, 0.9), _pct(g, 1.0)])
	print("  games within 10%% of the %.0f s guard: %d of %d" % [MatchEngine.ARENA_SAFETY_LIMIT_S, long_games, games_total])
	print("  kills per match %.1f (short/medium/long kills %.0f%% / %.0f%% / %.0f%%)   accuracy %.1f%%   rounds per match %.0f" % [
		_mean(kills), 100.0 * kill_bands[0] / maxf(kill_bands[0] + kill_bands[1] + kill_bands[2], 1.0),
		100.0 * kill_bands[1] / maxf(kill_bands[0] + kill_bands[1] + kill_bands[2], 1.0),
		100.0 * kill_bands[2] / maxf(kill_bands[0] + kill_bands[1] + kill_bands[2], 1.0), 100.0 * hits / maxf(shots, 1.0), shots / n])


func sensitivity(n: int) -> void:
	print("\n-- Rating sensitivity: win rate of a team with the stat at 95 against an all-45 team (%d matches, alternating sides) --" % n)
	var parts: PackedStringArray = []
	var plain := _team(2, {})
	var picks: PackedStringArray = OS.get_environment("STATS").split(",", false)
	for s in STATS:
		if not picks.is_empty() and not picks.has(String(s)):
			continue
		var wr := _win_rate(_team(1, {s: 95}), plain, n, 5000)
		parts.append("%s %.2f" % [s, wr])
		print("  %-10s %.2f" % [s, wr])


func _soldier(id: int, v: int, over: Dictionary) -> Soldier:
	var s := Soldier.new()
	s.id = id
	s.first_name = "Test"
	s.last_name = "S%d" % id
	s.age = 26
	s.stats = Stats.make_uniform(v)
	for k in over:
		s.stats[k] = over[k]
	for g in Stats.UPGRADABLE_GROUPS:
		s.group_caps[g] = 99
	return s


func _team(id: int, over: Dictionary) -> Team:
	var t := Team.new()
	t.id = id
	t.name = "Team %d" % id
	t.abbrev = "T%d" % id
	for i in Team.ROSTER_SIZE:
		t.roster.append(_soldier(id * 100 + i, 45, over))
	t.auto_lineup()
	return t


func _win_rate(a: Team, b: Team, matches: int, seed_base: int) -> float:
	var wins := 0
	for i in matches:
		if i % 2 == 0:
			wins += 1 if MatchEngine.simulate(a, b, seed_base + i).winner_index == 0 else 0
		else:
			wins += 1 if MatchEngine.simulate(b, a, seed_base + i).winner_index == 1 else 0
	return float(wins) / matches


static func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v in a:
		t += float(v)
	return t / a.size()


static func _pct(a: Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return float(b[mini(b.size() - 1, int(q * b.size()))])
