extends SceneTree
## Engine integrity proof. Sims N matches across every authored field, weather, seed and both movement modes and
## hashes the FULL MatchResult (scores, durations, games, rounds, events, every box counter, mvp).
##   godot --headless --path . --script res://tools/sim_baseline.gd -- write <file>      records a baseline
##   godot --headless --path . --script res://tools/sim_baseline.gd -- compare <file>    re-sims and reports differences
## MATCHES=<n> (default 240). Also re-runs every 5th match with `record = true` (watched) and requires the same hash.

func _init() -> void:
	_run.call_deferred()


func _ser(v: Variant) -> String:
	if v is Dictionary:
		var keys: Array = v.keys()
		keys.sort()
		var parts: PackedStringArray = []
		for k in keys:
			parts.append("%s=%s" % [_ser(k), _ser(v[k])])
		return "{" + ",".join(parts) + "}"
	if v is Array:
		var parts: PackedStringArray = []
		for e in v:
			parts.append(_ser(e))
		return "[" + ",".join(parts) + "]"
	if v is float:
		return "f%s" % var_to_str(v)
	return var_to_str(v)


func _hash(r: MatchResult) -> String:
	var s := "|".join([str(r.match_seed), str(r.weather_kind), str(r.weather_level), r.surface, _ser(r.crowd),
		_ser(r.score), str(r.winner_index), _ser(r.games), _ser(r.rounds), _ser(r.events), _ser(r.box), str(r.mvp_id)])
	return s.sha256_text()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := String(args[0]) if args.size() > 0 else "compare"
	var path := String(args[1]) if args.size() > 1 else "res://tests/baselines/engine_matches.txt"
	var n := int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 240
	# a MATCHES smaller than the baseline compares just that many from the start (quick check while working)
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lines: Array[String] = []
	var t_total := 0
	for i in n:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		while b == a:
			b = teams[rng.randi() % teams.size()]
		var sd := 5000 + i * 7
		# every 3rd match on the legacy movement, every 4th on a random other team's field, every 6th without ability effects
		var legacy := i % 3 == 2
		MatchEngine.legacy_movement = legacy
		MatchEngine.legacy_combat = legacy
		MatchEngine.stamina_v2 = MatchEngine.STAMINA_V2_DEFAULT and not legacy  # legacy entries predate stamina v2
		MatchEngine.legacy_fight = OS.get_environment("LEGACY_FIGHT") == "1"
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
		var t0 := Time.get_ticks_usec()
		var r := MatchEngine.simulate(a, b, sd, field, wx, float(i % 3))
		t_total += Time.get_ticks_usec() - t0
		var h := _hash(r)
		var line := "%d %s %s %s %s %d-%d g%d ev%d" % [i, h, a.abbrev, b.abbrev, field.surface, r.score[0], r.score[1], r.games.size(), r.events.size()]
		lines.append(line)
		if i % 5 == 0:
			# watched match: same engine with record on must give the identical result
			var e := MatchEngine.new()
			e.record = true
			e.start(a, b, sd, field, wx, float(i % 3))
			while e.step():
				pass
			if _hash(e.result()) != h:
				lines[lines.size() - 1] += " RECORD_MISMATCH"
	MatchEngine.legacy_movement = false
	MatchEngine.legacy_combat = false
	MatchEngine.legacy_fight = false
	Abilities.effects_enabled = true
	print("%d matches simmed, engine time %.2f s (%.0f ms/match)" % [n, t_total / 1e6, t_total / 1000.0 / n])
	if mode == "write":
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
		print("baseline written: ", path)
		quit(0)
		return
	var want: PackedStringArray = FileAccess.get_file_as_string(path).strip_edges().split("\n")
	var diffs := 0
	for i in lines.size():
		var w: String = want[i].strip_edges() if i < want.size() else "-"
		if w != lines[i]:
			diffs += 1
			printerr("DIFF match %d:\n  want %s\n  got  %s" % [i, w, lines[i]])
	if want.size() != lines.size() and n >= want.size():
		diffs += 1
		printerr("size differs: want %d got %d" % [want.size(), lines.size()])
	print("DIFFERENCES: %d of %d matches" % [diffs, lines.size()])
	quit(0 if diffs == 0 else 1)
