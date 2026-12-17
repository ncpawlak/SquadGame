## Phase 10 probe: how much the ratings decide live-fire fights on the Live-Fire Lab field (every round physical,
## WatchLive). One bare game per run (the lab's single-game mode), abilities off, morale neutral, every rating of every
## soldier set by the experiment, so only the ratings differ.
##   godot --headless --path . --script res://tools/probe_ratings_live.gd -- <experiment> [seeds] [first seed] [mode]
## Experiments:
##   hl              home all HI against away all LO, then the sides swapped, on each seed: who wins
##   even            both sides all BASE (the noise floor)
##   sweep:<stat>    both sides all BASE, the home side's <stat> at each of SWEEP: the home side's live stats
##   sweepall        every rating's sweep in turn (the summary rows only)
## mode: tdm (default), koth, sd. A 5th argument "fat" turns fatigue on.
extends SceneTree

const DT := 1.0 / 30.0
const BASE := 60
const HI := 75
const LO := 45
const SWEEP := [15, 45, 75, 99]
const MODES := {"tdm": &"tdm", "koth": &"koth", "sd": &"sudden_death"}
## The live stat each sweep is judged on (the column the summary prints first).
const KEY := {&"short_acc": "hit", &"medium_acc": "hit", &"long_acc": "hit", &"grouping": "hit", &"sway": "hit",
	&"reload": "reload_s", &"speed": "sprint_pace", &"agility": "move_pace", &"strength": "hits_per_death",
	&"endurance": "fatigue", &"awareness": "ttfs", &"composure": "press", &"toughness": "press",
	&"teamwork": "kd", &"obj_iq": "hill", &"anchor": "hill", &"breach": "hill", &"injury": "kd"}

var _mode: StringName = &"tdm"
## "fat" as the 5th argument: fatigue on (the lab is a scrimmage, where nobody tires).
var _fatigue := false


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	Abilities.effects_enabled = false
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var exp := String(args[0]) if args.size() > 0 else "hl"
	var n := int(args[1]) if args.size() > 1 else 6
	var first := int(args[2]) if args.size() > 2 else 100
	_mode = MODES.get(String(args[3]) if args.size() > 3 else "tdm", &"tdm")
	_fatigue = args.size() > 4 and String(args[4]) == "fat"
	print("experiment %s  mode %s  seeds %d from %d" % [exp, _mode, n, first])
	if exp == "hl":
		await _hl(n, first)
	elif exp == "even":
		await _even(n, first)
	elif exp.begins_with("sweep:"):
		await _sweep(StringName(exp.substr(6)), n, first, true)
	elif exp == "sweepall":
		for s: StringName in Stats.ALL:
			await _sweep(s, n, first, false)
	quit(0)


func _hl(n: int, first: int) -> void:
	var hi_wins := 0
	var games := 0
	var tot := {"hi": _zero(), "lo": _zero()}
	for k in n:
		var seed := first + k
		for hi_home in [true, false]:
			var r := await _run(seed, _uniform(HI if hi_home else LO), _uniform(LO if hi_home else HI))
			var hi := 0 if hi_home else 1
			hi_wins += 1 if int(r["winner"]) == hi else 0
			games += 1
			_add(tot["hi"], r["teams"][hi])
			_add(tot["lo"], r["teams"][1 - hi])
			print("seed %d  HI %s  winner %s  score %s   HI %s   LO %s" % [seed, "home" if hi_home else "away",
				"HI" if int(r["winner"]) == hi else "LO", r["score"], _fmt(r["teams"][hi]), _fmt(r["teams"][1 - hi])])
	print("\nHI (%d) beat LO (%d) in %d of %d games" % [HI, LO, hi_wins, games])
	print("HI  %s" % _fmt(_mean(tot["hi"])))
	print("LO  %s" % _fmt(_mean(tot["lo"])))


func _even(n: int, first: int) -> void:
	var home := 0
	var tot := {"home": _zero(), "away": _zero()}
	for k in n:
		var r := await _run(first + k, _uniform(BASE), _uniform(BASE))
		home += 1 if int(r["winner"]) == 0 else 0
		_add(tot["home"], r["teams"][0])
		_add(tot["away"], r["teams"][1])
		print("seed %d  winner %d %s  home %s  away %s" % [first + k, r["winner"], r["score"], _fmt(r["teams"][0]),
			_fmt(r["teams"][1])])
	print("\nhome won %d of %d" % [home, n])
	print("HOME %s" % _fmt(_mean(tot["home"])))
	print("AWAY %s" % _fmt(_mean(tot["away"])))
	for t: Dictionary in [tot["home"], tot["away"]]:
		print("  world: floor %d near %d cover %d of %d rounds" % [t.get("w_floor", 0), t.get("w_near", 0),
			t.get("w_cover", 0), t.get("r_n", 0)])


func _sweep(stat: StringName, n: int, first: int, verbose: bool) -> void:
	var rows := []
	for v: int in SWEEP:
		var mine := _uniform(BASE)
		mine[stat] = v
		var tot := _zero()
		var opp := _zero()
		var wins := 0
		for k in n:
			for home in [true, false]:   # the swept team plays each seed from both ends
				var r := await _run(first + k, mine if home else _uniform(BASE), _uniform(BASE) if home else mine)
				var me := 0 if home else 1
				wins += 1 if int(r["winner"]) == me else 0
				_add(tot, r["teams"][me])
				_add(opp, r["teams"][1 - me])
				if verbose:
					print("  %s %2d seed %d %s  %s" % [stat, v, first + k, "home" if home else "away", _fmt(r["teams"][me])])
		var m := _mean(tot)
		m["wins"] = wins
		m["opp_hit"] = _mean(opp)["hit"]
		rows.append([v, m])
	var key: String = KEY.get(stat, "kd")
	print("SWEEP %-10s (%s)" % [stat, key])
	for row: Array in rows:
		var m: Dictionary = row[1]
		print("  %2d  %s %7.3f   wins %2d/%d  %s" % [row[0], key, float(m[key]), m["wins"], 2 * n, _fmt(m)])


func _uniform(v: int) -> Dictionary:
	return Stats.make_uniform(v)


func _teams(home_stats: Dictionary, away_stats: Dictionary) -> Array:
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	for pair in [[a, home_stats], [b, away_stats]]:
		for so: Soldier in (pair[0] as Team).roster:
			so.stats = (pair[1] as Dictionary).duplicate()
			so.morale = Soldier.MORALE_NEUTRAL
		(pair[0] as Team).auto_lineup()
	return [s, a, b]


## One bare lab game, watched live at speed 5: {winner, score, teams: [per-team stats]}.
func _run(seed: int, home_stats: Dictionary, away_stats: Dictionary) -> Dictionary:
	var t := _teams(home_stats, away_stats)
	MatchViewer3D.live_fire_default = true
	var v := LiveFireLab.open_viewer(LiveFireLab.make_match(t[1], t[2], seed), t[0], false, _mode)
	v.gm_play = false
	v.low_quality = true
	root.add_child(v)
	await process_frame
	v.set_process(false)
	if _fatigue:
		v.engine.fatigue_free = false
	v.set_speed(5.0)
	var acc := [_acc(), _acc()]
	var last := {}
	var guard := 0
	while not v.engine.finished and guard < 200000:
		guard += 1
		if v._hold:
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
			_sample(v, acc, last)
		if guard % 16 == 0:
			await process_frame
	var res: MatchResult = v.engine._result
	var out := {"winner": res.winner_index, "score": res.score.duplicate(), "teams": [{}, {}]}
	if not res.games.is_empty():
		out["winner"] = int(res.games[0].get("winner", res.winner_index))
		out["score"] = MatchResult.game_score_text(res.games[0])
	for team in 2:
		var d := {"games": 1, "win": 1 if int(out["winner"]) == team else 0, "kills": 0, "deaths": 0, "shots": 0,
			"hits": 0, "heads": 0, "damage": 0.0, "taken": 0.0, "ttfs_s": 0.0, "ttfs_n": 0, "hill": 0.0}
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
			d["ttfs_s"] += float(b.get("first_shot_s", 0.0))
			d["ttfs_n"] += int(b.get("first_shot_n", 0))
			d["hill"] += float(b.get("hill_s", 0.0))
		for k in acc[team]:
			d[k] = acc[team][k]
		out["teams"][team] = d
	for e: Dictionary in v.live_log:
		var sc: MatchEngine.Combatant = v._by_id.get(int(e["from_id"]))
		if sc == null:
			continue
		var d: Dictionary = out["teams"][sc.team]
		d["r_n"] = int(d.get("r_n", 0)) + 1
		var k := "r_air"
		if int(e["hit_id"]) >= 0:
			k = "r_friend" if bool(e["friendly"]) else "r_body"
		elif bool(e["hit"]):
			k = "r_world"
			var fr: Vector3 = e["from"]
			var en: Vector3 = e["end"]
			var w := "w_floor" if en.y < 0.08 else ("w_near" if fr.distance_to(en) < 2.0 else "w_cover")
			d[w] = int(d.get(w, 0)) + 1
		d[k] = int(d.get(k, 0)) + 1
	for team in 2:
		out["teams"][team]["taken"] = out["teams"][1 - team]["damage"]
		out["teams"][team]["hit_on_n"] = out["teams"][1 - team]["hits"]
		out["teams"][team]["shot_at_n"] = out["teams"][1 - team]["shots"]
	v.queue_free()
	await process_frame
	return out


func _acc() -> Dictionary:
	return {"alive_t": 0, "reload_t": 0, "reloads": 0, "dist": 0.0, "moving_t": 0, "sprint_d": 0.0, "sprint_t": 0, "walk_d": 0.0, "walk_t": 0, "press": 0.0, "fatigue": 0.0}


## Once per engine tick: per team, alive soldier-ticks, reloading ticks, reloads started, distance moved, pressure, fatigue.
func _sample(v: MatchViewer3D, acc: Array, last: Dictionary) -> void:
	var fire: PilotFire = v._live.fire if v._live != null else null
	for team in 2:
		var a: Dictionary = acc[team]
		for c: MatchEngine.Combatant in v.engine.squads[team]:
			if not c.alive:
				last.erase(c.soldier.id)
				continue
			var id := c.soldier.id
			a["alive_t"] += 1
			if c.reload_ticks > 0:
				a["reload_t"] += 1
				if int(last.get(id, {}).get("rl", 0)) == 0:
					a["reloads"] += 1
			var prev: Vector2 = last.get(id, {}).get("pos", c.pos)
			var step := prev.distance_to(c.pos)
			if step < 4.0:
				a["dist"] += step
				if step > 0.05:
					a["moving_t"] += 1
					var k := "sprint" if c.sprinting else "walk"
					a[k + "_d"] += step
					a[k + "_t"] += 1
			a["press"] += fire.pressure(id) if fire != null else 0.0
			a["fatigue"] += c.fatigue
			last[id] = {"pos": c.pos, "rl": c.reload_ticks}


func _zero() -> Dictionary:
	return {}


func _add(t: Dictionary, d: Dictionary) -> void:
	for k in d:
		if d[k] is int or d[k] is float:
			t[k] = t.get(k, 0.0) + float(d[k])


## Per game averages and the derived rates.
func _mean(t: Dictionary) -> Dictionary:
	var m := {}
	var g := maxf(1.0, float(t.get("games", 1.0)))
	for k in t:
		m[k] = float(t[k]) / g
	var alive := maxf(1.0, float(t.get("alive_t", 0.0)))
	m["hit"] = float(t.get("hits", 0.0)) / maxf(1.0, float(t.get("shots", 0.0)))
	m["head"] = float(t.get("heads", 0.0)) / maxf(1.0, float(t.get("hits", 0.0)))
	m["kd"] = float(t.get("kills", 0.0)) / maxf(1.0, float(t.get("deaths", 0.0)))
	m["hit_on"] = float(t.get("hit_on_n", 0.0)) / maxf(1.0, float(t.get("shot_at_n", 0.0)))
	m["dmg_per_death"] = float(t.get("taken", 0.0)) / maxf(1.0, float(t.get("deaths", 0.0)))
	m["ttfs"] = float(t.get("ttfs_s", 0.0)) / maxf(1.0, float(t.get("ttfs_n", 0.0)))
	m["reload_s"] = float(t.get("reload_t", 0.0)) / maxf(1.0, float(t.get("reloads", 0.0))) * MatchEngine.TICK_SECONDS
	m["speed"] = float(t.get("dist", 0.0)) / (alive * MatchEngine.TICK_SECONDS)
	m["sprint_pace"] = float(t.get("sprint_d", 0.0)) / (maxf(1.0, float(t.get("sprint_t", 0.0))) * MatchEngine.TICK_SECONDS)
	m["move_pace"] = float(t.get("walk_d", 0.0)) / (maxf(1.0, float(t.get("walk_t", 0.0))) * MatchEngine.TICK_SECONDS)
	m["press"] = float(t.get("press", 0.0)) / alive
	m["fatigue"] = float(t.get("fatigue", 0.0)) / alive
	var rn := maxf(1.0, float(t.get("r_n", 0.0)))
	m["r_body"] = float(t.get("r_body", 0.0)) / rn
	m["r_world"] = float(t.get("r_world", 0.0)) / rn
	m["r_air"] = float(t.get("r_air", 0.0)) / rn
	m["hits_per_death"] = float(t.get("hit_on_n", 0.0)) / maxf(1.0, float(t.get("deaths", 0.0)))
	m["win"] = float(t.get("win", 0.0)) / g
	return m


func _fmt(d: Dictionary) -> String:
	var m := d if d.has("hit") else _mean(d)
	return "K %5.1f D %5.1f kd %.2f hit %4.1f%% head %4.1f%% hitOn %4.1f%% h/D %4.1f ttfs %.2f rl %.2fs spd %.2f press %.2f fat %.2f hill %5.1f rnd b/w/a %2.0f/%2.0f/%2.0f%%" % [
		m.get("kills", 0.0), m.get("deaths", 0.0), m["kd"], 100.0 * m["hit"], 100.0 * m["head"], 100.0 * m["hit_on"],
		m["hits_per_death"], m["ttfs"], m["reload_s"], m["speed"], m["press"], m["fatigue"], m.get("hill", 0.0),
		100.0 * m["r_body"], 100.0 * m["r_world"], 100.0 * m["r_air"]]
