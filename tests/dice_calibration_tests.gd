extends SceneTree
## Phase 9 calibration regression: the dice sim (MatchEngine's DICE_* tuning) must keep matching the fully physical game
## measured in tests/baselines/live_calibration.json: per mode the hit rate, headshot share, hits and rounds per kill on
## league rosters across fields, and for a few ratings the direction and size of their effect on K/D (99 vs 15).
## Run: godot --headless --path . --script res://tests/dice_calibration_tests.gd
## Re-fit / re-measure: tools/calibrate_dice.gd (the same games, both sides).

const BASELINE := "res://tests/baselines/live_calibration.json"
## The live baseline's sample: seeds 100-111, league pair (seed - 100) % 4 (tools/calibrate_dice.gd mix, n=4 from 100/104/108).
const SEEDS := [100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111]
const FIELDS := ["lab", "ATL", "DET", "NYE"]
const MODES := [&"tdm", &"koth", &"sudden_death"]
## Absolute tolerance on rates, relative on per-kill counts.
const TOL_HIT := 0.02
const TOL_HEAD := 0.025
const TOL_HPK := 0.12
const TOL_SPK := 0.15
## The ratings whose effect is checked (the strongest live ones and one the dice used to overstate), and how far the
## dice's ln(K/D@99 / K/D@15) may sit from the live one.
const SWEEP_STATS := [&"medium_acc", &"awareness", &"teamwork", &"composure"]
const SWEEP_SEEDS := [100, 101, 102]
const SWEEP_MODES := [&"tdm", &"koth"]
const SWEEP_FIELDS := ["lab", "ATL"]
const TOL_LN_KD := 0.3

var _fails := 0


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	Abilities.effects_enabled = false
	var live: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	_check_modes(live["modes"])
	_check_ratings(live["kd_ratio"])
	print("dice_calibration_tests: %s" % ("PASS" if _fails == 0 else "%d FAILED" % _fails))
	quit(0 if _fails == 0 else 1)


func _check_modes(live: Dictionary) -> void:
	for mode: StringName in MODES:
		var t := {}
		for field: String in FIELDS:
			for sd: int in SEEDS:
				var r := _game(sd, mode, field, {}, {}, (sd - SEEDS[0]) % 4)
				for k in r["teams"][0]:
					t[k] = float(t.get(k, 0.0)) + float(r["teams"][0][k]) + float(r["teams"][1][k])
		var kills := maxf(1.0, t["kills"])
		var got := {"hit": t["hits"] / maxf(1.0, t["shots"]), "head": t["heads"] / maxf(1.0, t["hits"]),
			"hits_per_kill": t["hits"] / kills, "shots_per_kill": t["shots"] / kills}
		var want: Dictionary = live[String(mode)]
		_expect(absf(got["hit"] - want["hit"]) <= TOL_HIT, "%s hit %.3f vs live %.3f" % [mode, got["hit"], want["hit"]])
		_expect(absf(got["head"] - want["head"]) <= TOL_HEAD, "%s head %.3f vs live %.3f" % [mode, got["head"], want["head"]])
		for k in ["hits_per_kill", "shots_per_kill"]:
			var tol := TOL_HPK if k == "hits_per_kill" else TOL_SPK
			_expect(absf(got[k] / float(want[k]) - 1.0) <= tol, "%s %s %.1f vs live %.1f" % [mode, k, got[k], want[k]])


func _check_ratings(live: Dictionary) -> void:
	for stat: StringName in SWEEP_STATS:
		var kd := []
		for v in [15, 99]:
			var mine := Stats.make_uniform(60)
			mine[stat] = v
			var k := 0.0
			var d := 0.0
			for mode: StringName in SWEEP_MODES:
				for field: String in SWEEP_FIELDS:
					for sd: int in SWEEP_SEEDS:
						for home in [0, 1]:
							var r := _game(sd, mode, field, mine if home == 0 else Stats.make_uniform(60),
								Stats.make_uniform(60) if home == 0 else mine, -1)
							k += float(r["teams"][home]["kills"])
							d += float(r["teams"][home]["deaths"])
			kd.append(k / maxf(1.0, d))
		var got := log(kd[1] / maxf(0.01, kd[0]))
		var want := log(float(live[String(stat)]))
		_expect(absf(got - want) <= TOL_LN_KD and (absf(want) < 0.1 or signf(got) == signf(want)),
			"%s K/D 99/15 %.2f vs live %.2f" % [stat, exp(got), exp(want)])


## One bare dice game on Season 81's league (pair >= 0: teams 2*pair, 2*pair+1 as they are; -1: every soldier given
## the stats), the same setup as tools/calibrate_dice.gd. Returns {teams: [{kills, deaths, shots, hits, heads}] x2}.
func _game(sd: int, mode: StringName, field: String, home_stats: Dictionary, away_stats: Dictionary, pair: int) -> Dictionary:
	var s := Season.new_franchise(81, 0)
	var nt := s.league.teams.size()
	var a: Team = s.league.teams[(2 * maxi(pair, 0)) % nt]
	var b: Team = s.league.teams[(2 * maxi(pair, 0) + 1) % nt]
	for t in [[a, home_stats], [b, away_stats]]:
		if (t[1] as Dictionary).is_empty():
			continue
		for so: Soldier in (t[0] as Team).roster:
			so.stats = (t[1] as Dictionary).duplicate()
			so.morale = Soldier.MORALE_NEUTRAL
	a.auto_lineup()
	b.auto_lineup()
	var m := LiveFireLab.make_match(a, b, sd)
	if field != "lab":
		m.field_abbrev = field
	var eng := MatchEngine.new()
	eng.start(m.home, m.away, sd, m.field(), m.weather(), 0.0)
	eng._game_number = MatchEngine.GAME_ORDER.find(mode)
	eng.single_game = true
	var guard := 0
	while eng.step() and guard < 100000:
		guard += 1
	var teams := [{}, {}]
	for team in 2:
		var d := {"kills": 0, "deaths": 0, "shots": 0, "hits": 0, "heads": 0}
		for id in eng._result.box:
			var bx: Dictionary = eng._result.box[id]
			if int(bx["team"]) != team:
				continue
			d["kills"] += int(bx["kills"])
			d["deaths"] += int(bx["deaths"])
			d["shots"] += int(bx["shots"])
			d["hits"] += int(bx["hits"])
			d["heads"] += int(bx["headshots"])
		teams[team] = d
	return {"teams": teams}


func _expect(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1
