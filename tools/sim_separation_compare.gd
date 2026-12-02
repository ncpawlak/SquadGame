extends SceneTree
## Balance comparison of the new soldier movement (separation + teammate awareness) against the legacy movement:
## sims the same matches (same teams, seeds, fields and weather) in both modes and prints the deltas in win rate by
## team OVR gap, kills per match, match duration, hill time and TDM score spread, plus the game-length distribution.
##   godot --headless --path . --script res://tools/sim_separation_compare.gd
## MATCHES=<n> (default 300), SEED=<n> (default 31337).

const GAP_BUCKETS := [[0, 3], [4, 8], [9, 15], [16, 999]]


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	# HOLD=front:flex:center overrides the fight hold distances (MatchEngine.FIGHT_HOLD_M) for the "all" config.
	if OS.get_environment("HOLD") != "":
		var h := OS.get_environment("HOLD").split(":")
		MatchEngine.FIGHT_HOLD_M = {Scheme.Role.FRONTMAN: float(h[0]), Scheme.Role.FLEX: float(h[1]), Scheme.Role.CENTER: float(h[2])}
	var n := int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 300
	var base := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 31337
	var s := Season.new_franchise(777, 0)
	var teams: Array = s.league.teams
	var rng := RandomNumberGenerator.new()
	rng.seed = base
	var pairs: Array = []
	while pairs.size() < n:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		if a != b:
			pairs.append([a, b, base + pairs.size()])
	# legacy = old movement and old combat; movement = new movement only; all = new movement and new combat
	# (line of sight at the trigger, 20-round magazines with 5-round bursts, reload tactics).
	var stats := {}
	# "fightoff" = everything new except the Phase 1 fight behaviours (the state before the advanced AI work).
	var cfgs := ["legacy", "movement", "fightoff", "phase1", "phase2", "phase3", "cover", "zones", "all"] if OS.get_environment("FULL") != "" else ["legacy", "phase3", "cover", "zones", "all"]
	# Process-parallel mode (tools/sim_compare_par.py): SHARD=i/N CFG=<cfg> OUT=<file> sims every N-th match of one config and
	# writes the partial statistics; MERGE=<dir> reads those files back and reports.
	if OS.get_environment("SHARD") != "":
		var sh := OS.get_environment("SHARD").split("/")
		var sub: Array = []
		for k in pairs.size():
			if k % int(sh[1]) == int(sh[0]):
				sub.append(pairs[k])
		_set_cfg(OS.get_environment("CFG"))
		var part := _batch(sub)
		var f := FileAccess.open(OS.get_environment("OUT"), FileAccess.WRITE)
		f.store_string(JSON.stringify(part))
		f.close()
		quit(0)
		return
	var merge_dir := OS.get_environment("MERGE")
	for cfg in cfgs:
		var t0 := Time.get_ticks_msec()
		if merge_dir != "":
			stats[cfg] = _merge(merge_dir, cfg)
			continue
		_set_cfg(cfg)
		stats[cfg] = _batch(pairs)
		stats[cfg]["wall_s"] = (Time.get_ticks_msec() - t0) / 1000.0
	MatchEngine.legacy_movement = false
	MatchEngine.legacy_combat = false
	MatchEngine.legacy_fight = false
	MatchEngine.fight_focus = true
	MatchEngine.fight_suppress = true
	MatchEngine.fight_leap = true
	MatchEngine.fight_trade = true
	MatchEngine.fight_mood = true
	MatchEngine.fight_health = true
	MatchEngine.fight_react = true
	MatchEngine.fight_cover = true
	MatchEngine.fight_zones = true
	MatchEngine.fight_hill = true
	if OS.get_environment("FULL") != "":
		_report(stats["legacy"], stats["movement"], n, "separation only")
		_report(stats["legacy"], stats["fightoff"], n, "separation + line of sight + ammo")
		_report(stats["fightoff"], stats["phase1"], n, "phase 1 + 1b", "off", "on")
		_report(stats["phase1"], stats["phase2"], n, "phase 2 teamwork (off -> on)", "phase 1", "phase 2")
		_report(stats["phase2"], stats["phase3"], n, "phase 3 decisions (off -> on)", "phase 2", "phase 3")
	_report(stats["phase3"], stats["cover"], n, "cover before the fight (off -> on)", "phase 3", "+ cover")
	_report(stats["cover"], stats["zones"], n, "spawn zones off limits, with exit (off -> on)", "+ cover", "+ zones")
	_report(stats["zones"], stats["all"], n, "hill tightening (off -> on)", "+ zones", "+ hill")
	_report(stats["legacy"], stats["all"], n, "everything new (legacy -> now)")
	quit(0)


func _set_cfg(cfg: String) -> void:
	MatchEngine.legacy_movement = cfg == "legacy"
	MatchEngine.legacy_combat = cfg == "legacy" or cfg == "movement"
	MatchEngine.legacy_fight = cfg == "fightoff"
	# "phase1" = phases 1 and 1b on, the teamwork and decision behaviours (phases 2 and 3) off.
	var later: bool = cfg in ["phase3", "cover", "zones", "all"]
	MatchEngine.fight_cover = cfg in ["cover", "all"]
	MatchEngine.fight_zones = cfg in ["zones", "all"]
	MatchEngine.fight_hill = cfg == "all"
	MatchEngine.fight_mood = later
	MatchEngine.fight_health = later
	MatchEngine.fight_react = later
	var p2: bool = cfg != "phase1"
	MatchEngine.fight_focus = p2
	MatchEngine.fight_suppress = p2
	MatchEngine.fight_leap = p2
	MatchEngine.fight_trade = p2


## Adds up the shard files of one config (lists are joined, counters summed).
func _merge(dir: String, cfg: String) -> Dictionary:
	var total := {}
	var wall := 0.0
	var dd := DirAccess.open(dir)
	for fn in dd.get_files():
		if not (fn.begins_with(cfg + "_") and fn.ends_with(".json")):
			continue
		var part: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + fn))
		for k in part:
			var v: Variant = part[k]
			if not total.has(k):
				total[k] = v.duplicate() if v is Array else v
			elif v is Array and k in ["fav_win", "fav_n"]:
				for i in v.size():
					total[k][i] += v[i]
			elif v is Array:
				total[k].append_array(v)
			else:
				total[k] += v
	total["wall_s"] = wall
	return total


func _batch(pairs: Array) -> Dictionary:
	var out := {"fav_win": [0, 0, 0, 0], "fav_n": [0, 0, 0, 0], "kills": [], "dur": [], "hill": [], "tdm_spread": [],
		"tdm_dur": [], "koth_dur": [], "sd_dur": [], "games3": 0, "home_wins": 0, "matches": 0, "koth_share": [],
		"games": 0, "acc": [], "shots": []}
	for p in pairs:
		var a: Team = p[0]
		var b: Team = p[1]
		var r := MatchEngine.simulate(a, b, p[2], ArenaMap.for_team(a.abbrev), Weather.roll(p[2], a.abbrev))
		out["matches"] += 1
		var gap := absi(a.team_ovr() - b.team_ovr())
		var fav := 0 if a.team_ovr() >= b.team_ovr() else 1
		for i in GAP_BUCKETS.size():
			if gap >= GAP_BUCKETS[i][0] and gap <= GAP_BUCKETS[i][1]:
				out["fav_n"][i] += 1
				if r.winner_index == fav:
					out["fav_win"][i] += 1
		if r.winner_index == 0:
			out["home_wins"] += 1
		var kills := 0.0
		var hill := 0.0
		var hits := 0.0
		var shots := 0.0
		for id in r.box:
			hits += float(r.box[id]["hits"])
			shots += float(r.box[id]["shots"])
			kills += float(r.box[id]["kills"])
			hill += float(r.box[id]["hill_s"])
		out["kills"].append(kills)
		out["acc"].append(100.0 * hits / maxf(shots, 1.0))
		out["shots"].append(shots)
		out["hill"].append(hill)
		var dur := 0.0
		for g: Dictionary in r.games:
			out["games"] += 1
			dur += float(g["duration_s"])
			match g["mode"]:
				&"tdm":
					out["tdm_dur"].append(float(g["duration_s"]))
					out["tdm_spread"].append(absf(float(g["score"][0]) - float(g["score"][1])))
				&"koth":
					out["koth_dur"].append(float(g["duration_s"]))
					var h0 := float(g["score"][0])
					var h1 := float(g["score"][1])
					if h0 + h1 > 0.0:
						out["koth_share"].append(maxf(h0, h1) / (h0 + h1))
				_:
					out["sd_dur"].append(float(g["duration_s"]))
		out["dur"].append(dur)
		if r.games.size() == 3:
			out["games3"] += 1
	return out


static func mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v in a:
		t += float(v)
	return t / a.size()


static func pct(a: Array, q: float) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return float(b[mini(b.size() - 1, int(q * b.size()))])


func _report(old: Dictionary, new: Dictionary, n: int, title: String, old_name := "legacy", new_name := "new") -> void:
	print("== %s vs %s: %d matches (%.0fs vs %.0fs wall) ==" % [old_name, title, n, old["wall_s"], new["wall_s"]])
	var rows := [
		["kills / match", mean(old["kills"]), mean(new["kills"])],
		["accuracy % (hits / rounds)", mean(old["acc"]), mean(new["acc"])],
		["rounds fired / match", mean(old["shots"]), mean(new["shots"])],
		["match duration s", mean(old["dur"]), mean(new["dur"])],
		["hill time / match s (both teams)", mean(old["hill"]), mean(new["hill"])],
		["TDM |score diff|", mean(old["tdm_spread"]), mean(new["tdm_spread"])],
		["KOTH winner share of hold", mean(old["koth_share"]), mean(new["koth_share"])],
		["share of matches going to 3 games", float(old["games3"]) / n, float(new["games3"]) / n],
		["home win rate", float(old["home_wins"]) / n, float(new["home_wins"]) / n],
	]
	for r in rows:
		var d: float = r[2] - r[1]
		print("%-36s old %8.3f  new %8.3f  delta %+8.3f (%+.1f%%)" % [r[0], r[1], r[2], d, 100.0 * d / maxf(absf(r[1]), 0.0001)])
	for i in GAP_BUCKETS.size():
		var no: int = old["fav_n"][i]
		var nn: int = new["fav_n"][i]
		print("favourite win rate, OVR gap %2d-%3d: legacy %5.1f%% (%d)  new %5.1f%% (%d)" % [
			GAP_BUCKETS[i][0], GAP_BUCKETS[i][1], 100.0 * old["fav_win"][i] / maxf(no, 1), no,
			100.0 * new["fav_win"][i] / maxf(nn, 1), nn])
	for key in ["tdm_dur", "koth_dur", "sd_dur"]:
		print("game length %-8s legacy mean %6.0f p50 %6.0f p90 %6.0f max %6.0f | new mean %6.0f p50 %6.0f p90 %6.0f max %6.0f" % [
			key, mean(old[key]), pct(old[key], 0.5), pct(old[key], 0.9), pct(old[key], 1.0),
			mean(new[key]), pct(new[key], 0.5), pct(new[key], 0.9), pct(new[key], 1.0)])
