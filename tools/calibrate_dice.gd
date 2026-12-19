## Phase 9 calibration harness: the same bare games played fully physical (WatchLive: every round a real ray on the animated
## bone hitboxes, headless, nothing drawn) and rolled by the dice (MatchEngine on the same field, seed, weather and fatigue
## rule), measured the same way, so the dice's static tuning (DiceCalibration.DICE_*) can be fitted to the physical game.
##   godot --headless --path . --script res://tools/calibrate_dice.gd -- <experiment> <side> [options]
## side: live | dice. Options (key=value): n (seeds, default 4 live / 60 dice), first (first seed, 100), modes (tdm,koth,sd),
##   fields (lab,ATL,DET,NYE), fat (1: fatigue on, the default; 0: a scrimmage), out (a JSON file to write the totals to),
##   set (NAME=value;NAME=value: DiceCalibration static vars, e.g. set=DICE_FIRE_MULT=1.2;DICE_HIT_MULT=0.8),
##   legacy (1: MatchEngine.legacy_combat, the pre-Phase 9 dice).
## Experiments:
##   mix           league pairs (Season 81's rosters as they are): per mode x field the tempo, accuracy, lethality and
##                 "fav", how often the higher team_ovr wins. Only 10 fixed pairs (teams 2p/2p+1, 2p at home), 4 of them
##                 2+ OVR apart, so fav there is a 4-matchup, home-only sample: use the fav experiment for the favourite
##   fav           n random league pairs (seeded by first), each played from both sides: the higher team_ovr's win share
##                 per mode, by side and by OVR gap
##   sweep:<stat>  both sides all BASE, one side's <stat> at each of SWEEP (from both ends): the swept side's win share,
##                 K/D and hit rate (the rating's effect); sweepall: every rating in turn
##   report <a.json> <b.json> ...: side-by-side table of saved totals (mix: per mode; sweep: per rating)
extends SceneTree

const DT := 1.0 / 30.0
const BASE := 60
const SWEEP := [15, 45, 75, 99]
const MODES := {"tdm": &"tdm", "koth": &"koth", "sd": &"sudden_death"}
const FIELDS := ["lab", "ATL", "DET", "NYE"]

var _side := "live"
var _opt := {}


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	Abilities.effects_enabled = false
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var exp := String(args[0]) if args.size() > 0 else "mix"
	if exp == "report":
		_report(args.slice(1))
		quit(0)
		return
	_side = String(args[1]) if args.size() > 1 else "live"
	for a: String in args.slice(2):
		var kv := a.split("=", true, 1)
		_opt[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for pair: String in String(_opt.get("set", "")).split(";", false):
		var kv := pair.split("=")
		var scr: Script = load("res://scripts/sim/dice_calibration.gd")
		var name := kv[0].get_slice(".", 0)
		if kv[0].contains("."):
			var d: Dictionary = scr.get(name)
			d[StringName(kv[0].get_slice(".", 1))] = float(kv[1])
		else:
			scr.set(name, float(kv[1]))
		print("set %s = %s" % [name, scr.get(name)])
	MatchEngine.legacy_combat = String(_opt.get("legacy", "0")) == "1"
	var n := int(_opt.get("n", 4 if _side == "live" else 60))
	var first := int(_opt.get("first", 100))
	var modes: Array = Array(String(_opt.get("modes", "tdm,koth,sd")).split(",")).map(func(m): return MODES[m])
	var fields: Array = Array(String(_opt.get("fields", ",".join(FIELDS))).split(","))
	var out := {"side": _side, "exp": exp, "n": n}
	if exp == "mix":
		out["rows"] = await _mix(n, first, modes, fields)
	elif exp == "fav":
		out["rows"] = await _fav(n, first, modes, fields)
	elif exp.begins_with("sweep"):
		var stats: Array = Stats.ALL if exp == "sweepall" else [StringName(exp.substr(6))]
		out["rows"] = {}
		for s: StringName in stats:
			out["rows"][String(s)] = await _sweep(s, n, first, modes, fields)
	if _opt.has("out"):
		var f := FileAccess.open(String(_opt["out"]), FileAccess.WRITE)
		f.store_string(JSON.stringify(out, " "))
		f.close()
	quit(0)


# ---- experiments ---------------------------------------------------------------------------------------------------------

func _mix(n: int, first: int, modes: Array, fields: Array) -> Dictionary:
	var rows := {}
	for mode: StringName in modes:
		var tot := {}
		for field: String in fields:
			var ft := {}
			for k in n:
				var seed := first + k
				var g := await _game(seed, mode, field, {}, {}, k)
				_add(ft, g)
				_add(tot, g)
			print("%-6s %-4s %s" % [MatchEngine.MODE_SHORT[mode], field, _fmt(_derive(ft))])
			rows["%s/%s" % [mode, field]] = ft
		rows[String(mode)] = tot
		print("%-6s ALL  %s" % [MatchEngine.MODE_SHORT[mode], _fmt(_derive(tot))])
	return rows


const FAV_GAPS := [[1, 2], [3, 5], [6, 9], [10, 99]]


## Per mode: [wins, games] of the higher team_ovr, "home"/"away" by its side and "gap a-b" by the OVR gap (level pairs skipped).
func _fav(n: int, first: int, modes: Array, fields: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = first
	var nt := Season.new_franchise(81, 0).league.teams.size()
	var rows := {}
	for k in n:
		var i := rng.randi() % nt
		var j := (i + 1 + rng.randi() % (nt - 1)) % nt
		for mode: StringName in modes:
			var tot: Dictionary = rows.get(String(mode), {})
			for field: String in fields:
				for home in [Vector2i(i, j), Vector2i(j, i)]:
					var g := await _game(first + k, mode, field, {}, {}, -1, home)
					var ovr: Array = g["ovr"]
					if ovr[0] == ovr[1]:
						continue
					var fav := 0 if ovr[0] > ovr[1] else 1
					var won := 1 if int(g["winner"]) == fav else 0
					var gap := absi(ovr[0] - ovr[1])
					var keys := ["all", "home" if fav == 0 else "away"]
					for b: Array in FAV_GAPS:
						if gap >= b[0] and gap <= b[1]:
							keys.append("gap %d-%d" % b)
					for key: String in keys:
						var c: Array = tot.get(key, [0, 0])
						tot[key] = [c[0] + won, c[1] + 1]
			rows[String(mode)] = tot
		if k % 10 == 9:
			print("%d pairs" % (k + 1))
	for mode: String in rows:
		print("%-6s %s" % [MatchEngine.MODE_SHORT[StringName(mode)], _fmt_fav(rows[mode])])
	return rows


func _fmt_fav(tot: Dictionary) -> String:
	var line := ""
	for key: String in ["all", "home", "away"] + FAV_GAPS.map(func(b): return "gap %d-%d" % b):
		var c: Array = tot.get(key, [0, 0])
		var p := float(c[0]) / maxf(1.0, float(c[1]))
		line += "  %s %4.1f%%±%.1f (%d)" % [key, 100.0 * p, 196.0 * sqrt(p * (1.0 - p) / maxf(1.0, float(c[1]))), c[1]]
	return line


func _sweep(stat: StringName, n: int, first: int, modes: Array, fields: Array) -> Dictionary:
	var rows := {}
	for v: int in SWEEP:
		var mine := Stats.make_uniform(BASE)
		mine[stat] = v
		var tot := {}
		var k := 0
		for mode: StringName in modes:
			for field: String in fields:
				for j in n:
					for home in [true, false]:
						var g := await _game(first + j, mode, field, mine if home else Stats.make_uniform(BASE),
							Stats.make_uniform(BASE) if home else mine, -1)
						_add(tot, _as_side(g, 0 if home else 1))
						k += 1
		rows[str(v)] = tot
	var line := "SWEEP %-10s" % stat
	for v: int in SWEEP:
		var d: Dictionary = _derive(rows[str(v)])
		line += "  %2d: win %3.0f%% kd %.2f hit %4.1f%%" % [v, 100.0 * d["win"], d["kd"], 100.0 * d["hit"]]
	print(line)
	return rows


## Team `side` of game `g` as "mine" (wins, kills and deaths, shots and hits of that side only).
func _as_side(g: Dictionary, side: int) -> Dictionary:
	var t: Dictionary = g["teams"][side]
	return {"games": 1, "secs": g["secs"], "win": 1 if int(g["winner"]) == side else 0, "kills": t["kills"],
		"deaths": t["deaths"], "shots": t["shots"], "hits": t["hits"], "heads": t["heads"], "damage": t["damage"]}


# ---- one game ------------------------------------------------------------------------------------------------------------

func _teams(home_stats: Dictionary, away_stats: Dictionary, pair: int, idx := Vector2i(-1, -1)) -> Array:
	var s := Season.new_franchise(81, 0)
	var nt := s.league.teams.size()
	var a: Team = s.league.teams[(2 * maxi(pair, 0)) % nt]
	var b: Team = s.league.teams[(2 * maxi(pair, 0) + 1) % nt]
	if idx.x >= 0:
		a = s.league.teams[idx.x]
		b = s.league.teams[idx.y]
	for t in [[a, home_stats], [b, away_stats]]:
		if (t[1] as Dictionary).is_empty():
			continue
		for so: Soldier in (t[0] as Team).roster:
			so.stats = (t[1] as Dictionary).duplicate()
			so.morale = Soldier.MORALE_NEUTRAL
	a.auto_lineup()
	b.auto_lineup()
	return [s, a, b]


func _match(t: Array, seed: int, field: String) -> ScheduledMatch:
	var m := LiveFireLab.make_match(t[1], t[2], seed)
	if field != "lab":
		m.field_abbrev = field
	return m


## One bare game of `mode` on `field`: {winner, secs, ovr (both team_ovr), fav (the better-rated side, -1 even), teams: [per team],
## regions, fire}. pair >= 0: league teams 2*pair and 2*pair+1 as they are; -1: the stats given (league teams idx.x home and idx.y
## away when idx is set, else pair 0).
func _game(seed: int, mode: StringName, field: String, home_stats: Dictionary, away_stats: Dictionary, pair: int,
		idx := Vector2i(-1, -1)) -> Dictionary:
	var t := _teams(home_stats, away_stats, pair, idx)
	var m := _match(t, seed, field)
	var fat := String(_opt.get("fat", "1")) == "1"
	var eng: MatchEngine
	var g := {"regions": {}, "fire": {}}
	var ttk := [{}, [0.0, 0], {}, {}]   # per id: tick first hurt this life; [sum s, n]; per id [shots, hits]; per band
	if _side == "live":
		MatchViewer3D.live_fire_default = true
		var v: MatchViewer3D
		if field == "lab":
			v = LiveFireLab.open_viewer(m, t[0], false, mode)
		else:
			v = MatchViewer3D.new()
			v.season = t[0]
			v.user_team = m.home
			v.bare = true
			v.setup(m)
			v.engine._game_number = MatchEngine.GAME_ORDER.find(mode)
			v.engine.single_game = true
			v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.gm_play = false
		v.low_quality = true
		root.add_child(v)
		await process_frame
		v.set_process(false)
		v.engine.fatigue_free = not fat
		v.set_speed(5.0)
		var guard := 0
		var fire_obj: Object = null
		while not v.engine.finished and guard < 400000:
			guard += 1
			if fire_obj == null and v._live != null:
				fire_obj = v._live.fire
			if v._hold:
				if v.subs != null:
					v.subs.confirm()
				if v.hud.card.visible:
					v.continue_from_card()
				elif guard % 600 == 0 and v.intro == null:
					v.continue_from_card()
				v._process(DT)
				await process_frame
				continue
			var tick := v.engine._tick
			v._process(DT)
			if v.engine._tick != tick:
				_ttk_sample(v.engine, ttk)
			if guard % 16 == 0:
				await process_frame
		eng = v.engine
		for e: Dictionary in v.live_log:
			if int(e["hit_id"]) >= 0 and not bool(e["friendly"]):
				g["regions"][String(e["region"])] = int(g["regions"].get(String(e["region"]), 0)) + 1
		if fire_obj != null and is_instance_valid(fire_obj):
			var tally: Dictionary = fire_obj.tally
			for k in [Shooter.AUTO, Shooter.BURST, Shooter.TAP]:
				g["fire"][String(k)] = int(tally.get(k, 0))
		_finish(g, eng, ttk, t)
		v.queue_free()
		await process_frame
	else:
		eng = MatchEngine.new()
		eng.fatigue_free = not fat
		eng.start(m.home, m.away, seed, m.field(), m.weather(), 0.0)
		eng._game_number = MatchEngine.GAME_ORDER.find(mode)
		eng.single_game = true
		var guard := 0
		while eng.step() and guard < 100000:
			guard += 1
			_ttk_sample(eng, ttk)
		_ttk_sample(eng, ttk)
		_finish(g, eng, ttk, t)
	return g


## Once per tick: a soldier's life's first wound starts his clock, his death stops it (time to kill from the first hit).
func _ttk_sample(eng: MatchEngine, ttk: Array) -> void:
	var first: Dictionary = ttk[0]
	for squad in eng.squads:
		for c: MatchEngine.Combatant in squad:
			var id := c.soldier.id
			if c.alive and c.hp < 99.99 and not first.has(id):
				first[id] = eng._tick
			elif not c.alive and first.has(id):
				ttk[1][0] += (eng._tick - int(first[id])) * MatchEngine.TICK_SECONDS
				ttk[1][1] += 1
				first.erase(id)
			elif c.alive and c.hp >= 99.99:
				first.erase(id)
			# Rounds and hits this tick, banded by the range to the man he is on (the same measure on both sides).
			var b: Dictionary = eng._result.box.get(id, {})
			if b.is_empty():
				continue
			var was: Array = ttk[2].get(id, [0, 0])
			var ds := int(b["shots"]) - int(was[0])
			var dh := int(b["hits"]) - int(was[1])
			ttk[2][id] = [int(b["shots"]), int(b["hits"])]
			if (ds != 0 or dh != 0) and c.target != null:
				var band := String(eng._band(c.pos.distance_to(c.target.pos)))
				ttk[3]["s_" + band] = int(ttk[3].get("s_" + band, 0)) + ds
				ttk[3]["h_" + band] = int(ttk[3].get("h_" + band, 0)) + dh


func _finish(g: Dictionary, eng: MatchEngine, ttk: Array, t: Array) -> void:
	var res: MatchResult = eng._result
	var winner := res.winner_index
	if not res.games.is_empty():
		winner = int(res.games[0].get("winner", winner))
	g["winner"] = winner
	g["secs"] = eng._tick * MatchEngine.TICK_SECONDS
	var ovr := [(t[1] as Team).team_ovr(), (t[2] as Team).team_ovr()]
	g["ovr"] = ovr
	g["fav"] = -1 if absi(ovr[0] - ovr[1]) < 2 else (0 if ovr[0] > ovr[1] else 1)
	g["ttk_s"] = ttk[1][0]
	g["ttk_n"] = ttk[1][1]
	g["bands"] = ttk[3]
	g["teams"] = [{}, {}]
	for team in 2:
		var d := {"kills": 0, "deaths": 0, "shots": 0, "hits": 0, "heads": 0, "damage": 0.0, "hill": 0.0}
		for id in res.box:
			var b: Dictionary = res.box[id]
			if int(b["team"]) != team:
				continue
			d["kills"] += int(b["kills"])
			d["deaths"] += int(b["deaths"])
			d["shots"] += int(b["shots"])
			d["hits"] += int(b["hits"])
			d["heads"] += int(b["headshots"])
			d["damage"] += float(b["damage"])
			d["hill"] += float(b.get("hill_s", 0.0))
		g["teams"][team] = d


# ---- totals --------------------------------------------------------------------------------------------------------------

func _add(tot: Dictionary, g: Dictionary) -> void:
	if g.has("teams"):   # a whole game
		tot["games"] = int(tot.get("games", 0)) + 1
		tot["secs"] = float(tot.get("secs", 0.0)) + float(g["secs"])
		for k in ["ttk_s", "ttk_n"]:
			tot[k] = float(tot.get(k, 0.0)) + float(g[k])
		for team in 2:
			for k in g["teams"][team]:
				tot[k] = float(tot.get(k, 0.0)) + float(g["teams"][team][k])
		if int(g["fav"]) >= 0:
			tot["fav_n"] = int(tot.get("fav_n", 0)) + 1
			tot["fav_w"] = int(tot.get("fav_w", 0)) + (1 if int(g["fav"]) == int(g["winner"]) else 0)
		for grp in ["regions", "fire", "bands"]:
			var d: Dictionary = tot.get(grp, {})
			for k in g[grp]:
				d[k] = int(d.get(k, 0)) + int(g[grp][k])
			tot[grp] = d
		return
	for k in g:
		tot[k] = float(tot.get(k, 0.0)) + float(g[k])


func _derive(t: Dictionary) -> Dictionary:
	var games := maxf(1.0, float(t.get("games", 0)))
	var kills := maxf(1.0, float(t.get("kills", 0)))
	var d := {"games": games, "secs": float(t.get("secs", 0.0)) / games,
		"kills": float(t.get("kills", 0)) / games, "shots": float(t.get("shots", 0)) / games,
		"kpm": float(t.get("kills", 0)) / maxf(1.0, float(t.get("secs", 0.0))) * 60.0,
		"hit": float(t.get("hits", 0)) / maxf(1.0, float(t.get("shots", 0))),
		"head": float(t.get("heads", 0)) / maxf(1.0, float(t.get("hits", 0))),
		"spk": float(t.get("shots", 0)) / kills, "hpk": float(t.get("hits", 0)) / kills,
		"ttk": float(t.get("ttk_s", 0.0)) / maxf(1.0, float(t.get("ttk_n", 0))),
		"kd": float(t.get("kills", 0)) / maxf(1.0, float(t.get("deaths", 0))),
		"win": float(t.get("win", 0)) / games,
		"fav": float(t.get("fav_w", 0)) / maxf(1.0, float(t.get("fav_n", 0))), "fav_n": int(t.get("fav_n", 0)),
		"hill": float(t.get("hill", 0.0)) / games}
	var bands: Dictionary = t.get("bands", {})
	var bs := 0.0
	for b in ["short", "medium", "long"]:
		bs += float(bands.get("s_" + b, 0))
	d["bands"] = {}
	for b in ["short", "medium", "long"]:
		d["bands"][b] = [float(bands.get("s_" + b, 0)) / maxf(1.0, bs),
			float(bands.get("h_" + b, 0)) / maxf(1.0, float(bands.get("s_" + b, 0)))]
	var reg: Dictionary = t.get("regions", {})
	var rn := 0
	for k in reg:
		rn += int(reg[k])
	d["regions"] = {}
	for k in reg:
		d["regions"][k] = float(reg[k]) / maxf(1.0, rn)
	var fire: Dictionary = t.get("fire", {})
	var fn := 0
	for k in fire:
		fn += int(fire[k])
	d["fire"] = {}
	for k in fire:
		d["fire"][k] = float(fire[k]) / maxf(1.0, fn)
	return d


func _fmt(d: Dictionary) -> String:
	var s := "len %5.1fs kills %5.1f kpm %4.1f shots %5.0f hit %4.1f%% head %4.1f%% shots/K %5.1f hits/K %4.1f ttk %.2fs fav %3.0f%% (%d) hill %5.1f" % [
		d["secs"], d["kills"], d["kpm"], d["shots"], 100.0 * d["hit"], 100.0 * d["head"], d["spk"], d["hpk"], d["ttk"],
		100.0 * d["fav"], d["fav_n"], d["hill"]]
	s += "  band(share/hit)" + "".join(["short", "medium", "long"].map(func(b): return " %s %.0f%%/%.1f%%" % [b.substr(0, 1),
		100.0 * d["bands"][b][0], 100.0 * d["bands"][b][1]]))
	if not (d["regions"] as Dictionary).is_empty():
		s += "  reg " + " ".join((d["regions"] as Dictionary).keys().map(func(k): return "%s %.0f%%" % [k, 100.0 * d["regions"][k]]))
	if not (d["fire"] as Dictionary).is_empty():
		s += "  fire " + " ".join((d["fire"] as Dictionary).keys().map(func(k): return "%s %.0f%%" % [k, 100.0 * d["fire"][k]]))
	return s


# ---- report --------------------------------------------------------------------------------------------------------------

## args: label=a.json,b.json ... (each label's files are shards of one run: their totals are summed). Prints every row
## (mix: mode/field and mode; sweeps: per rating) once per label, side by side.
func _report(args: Array) -> void:
	var labels := []
	var docs := {}
	for a: String in args:
		var kv := a.split("=", true, 1)
		var merged := {}
		var exp := "mix"
		for p: String in kv[1].split(",", false):
			var j = JSON.parse_string(FileAccess.get_file_as_string(p))
			if j is Dictionary:
				exp = String(j["exp"])
				_merge(merged, j["rows"])
		labels.append(kv[0])
		docs[kv[0]] = {"exp": exp, "rows": merged}
	if labels.is_empty():
		return
	var keys: Array = (docs[labels[0]]["rows"] as Dictionary).keys()
	keys.sort()
	for key in keys:
		for label: String in labels:
			var row = docs[label]["rows"].get(key)
			if row == null:
				continue
			if docs[label]["exp"] == "mix":
				print("%-18s %-8s %s" % [key, label, _fmt(_derive(row))])
			elif docs[label]["exp"] == "fav":
				print("%-18s %-8s%s" % [key, label, _fmt_fav(row)])
			else:
				var line := ""
				for v: int in SWEEP:
					var d: Dictionary = _derive(row[str(v)])
					line += "  %2d: win %3.0f%% kd %.2f hit %4.1f%% K %4.1f" % [v, 100.0 * d["win"], d["kd"], 100.0 * d["hit"],
						d["kills"]]
				print("%-10s %-8s%s" % [key, label, line])


## Sums `b` into `a` (numbers added, dictionaries merged key by key, arrays element by element).
func _merge(a: Dictionary, b: Dictionary) -> void:
	for k in b:
		if b[k] is Dictionary:
			if not a.has(k):
				a[k] = {}
			_merge(a[k], b[k])
		elif b[k] is Array:
			var arr: Array = a.get(k, [])
			arr.resize(maxi(arr.size(), (b[k] as Array).size()))
			for i in (b[k] as Array).size():
				arr[i] = float(arr[i] if arr[i] != null else 0.0) + float(b[k][i])
			a[k] = arr
		else:
			a[k] = float(a.get(k, 0.0)) + float(b[k])