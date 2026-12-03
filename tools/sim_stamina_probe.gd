extends SceneTree
## Phase 0 / tuning probe for stamina and substitutions: sims the same 240 matches as tools/sim_baseline.gd and prints
## the distribution of in-match fatigue (0 = fresh, 1 = spent) at the end of each game, by game mode and by Endurance
## band, plus game lengths. With STAMINA=1 it turns MatchEngine.stamina_v2 on (and the tunables below can be set with
## SET=name=value,...), so the two can be compared.
##   godot --headless --path . --script res://tools/sim_stamina_probe.gd
##   STAMINA=1 SET=walk_cost=0.0006 MATCHES=120 godot ... (env vars)

func _init() -> void:
	_run.call_deferred()


func _band(end: float) -> String:
	if end < 55.0:
		return "End<55"
	if end < 70.0:
		return "End55-69"
	if end < 85.0:
		return "End70-84"
	return "End85+"


func _run() -> void:
	var n := int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 240
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	var v2 := OS.get_environment("STAMINA") == "1"
	if v2:
		MatchEngine.stamina_v2 = true
	for kv in OS.get_environment("SET").split(",", false):
		var p := kv.split("=")
		if p.size() == 2:
			MatchEngine.set_stamina_tunable(p[0], float(p[1]))
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# mode -> band -> [fatigue values]
	var data := {}
	var dur := {}
	var all_end := {}
	var subs_total := 0
	var subs_matches := 0
	var fav_wins := 0
	var fav_n := 0
	var margin_sum := 0.0
	var min_games := {}
	for i in n:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		while b == a:
			b = teams[rng.randi() % teams.size()]
		var sd := 5000 + i * 7
		var legacy := i % 3 == 2
		MatchEngine.legacy_movement = legacy
		MatchEngine.legacy_combat = legacy
		Abilities.effects_enabled = i % 6 != 5
		var home: Team = teams[rng.randi() % teams.size()] if i % 4 == 3 else a
		var field := ArenaMap.for_team(home.abbrev)
		var wx := Weather.roll(sd, home.abbrev)
		if i % 5 == 4:
			wx = Weather.new()
			wx.kind = Weather.RAIN if i % 2 == 0 else Weather.SNOW
			wx.level = 1 + (i / 5) % 2
			wx.coverage = 0.5
			wx._seed = sd
		if legacy:
			continue  # the legacy movement has no stamina rework; probe the game's own movement
		var e := MatchEngine.new()
		e.start(a, b, sd, field, wx, float(i % 3))
		var seen := 0
		var more := true
		while more:
			more = e.step()
			var r := e.result()
			if r.games.size() > seen:
				seen = r.games.size()
				var g: Dictionary = r.games[seen - 1]
				var mode: String = g["mode"]
				dur[mode] = dur.get(mode, []) + [float(g["duration_s"])]
				var ends: Dictionary = r.game_fatigue[seen - 1] if v2 else {}
				if not v2:
					for squad in e.squads:
						for c in squad:
							ends[c.soldier.id] = c.fatigue
				for id in ends:
					var so: Soldier = r.soldiers[id]
					var band := _band(so.stats[Stats.ENDURANCE])
					data[mode] = data.get(mode, {})
					data[mode][band] = data[mode].get(band, []) + [ends[id]]
					data[mode]["all"] = data[mode].get("all", []) + [ends[id]]
		var r2 := e.result()
		if a.team_ovr() != b.team_ovr():
			fav_n += 1
			if (a.team_ovr() > b.team_ovr()) == (r2.winner_index == 0):
				fav_wins += 1
		min_games[r2.games.size()] = min_games.get(r2.games.size(), 0) + 1
		if r2.has_method("subs_count") or "subs" in r2:
			var sc: int = r2.subs.size()
			subs_total += sc
			if sc > 0:
				subs_matches += 1
	MatchEngine.legacy_movement = false
	MatchEngine.legacy_combat = false
	Abilities.effects_enabled = true
	print("stamina_v2=%s  matches=%d (non-legacy only)" % [v2, n])
	for mode in data:
		var d: Array = dur[mode]
		d.sort()
		print("== %s: n_games=%d duration median %.0fs p10 %.0fs p90 %.0fs" % [mode, d.size() , d[d.size() / 2], d[d.size() / 10], d[d.size() * 9 / 10]])
		for band in ["End<55", "End55-69", "End70-84", "End85+", "all"]:
			if not data[mode].has(band):
				continue
			var f: Array = data[mode][band]
			f.sort()
			var sum := 0.0
			for x in f:
				sum += x
			print("   %-9s n=%4d  mean %.2f  p10 %.2f  p50 %.2f  p90 %.2f  max %.2f  >0.75: %2.0f%%  >0.65: %2.0f%%" % [
				band, f.size(), sum / f.size(), f[f.size() / 10], f[f.size() / 2], f[f.size() * 9 / 10], f[-1],
				100.0 * f.filter(func(x): return x > 0.75).size() / f.size(),
				100.0 * f.filter(func(x): return x > 0.65).size() / f.size()])
	print("games per match: ", min_games)
	print("favourite (higher team OVR) wins %d of %d (%.0f%%)" % [fav_wins, fav_n, 100.0 * fav_wins / maxf(1.0, fav_n)])
	print("subs: %d total in %d matches" % [subs_total, subs_matches])
	quit(0)
