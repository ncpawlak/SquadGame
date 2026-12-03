extends SceneTree
## Victory screen numbers (BroadcastVictory): for several simulated matches (home and away winners, two- and
## three-game series with and without sudden death) every stat row, bar fraction, the "why he won" line, the MVP and the
## match-leaders rows are checked against `MatchResult.box`. Read-only on the engine.
## Run: godot --headless --path . --script res://tests/victory_stats_tests.gd

var _fails := 0
var _passes := 0
var _seen := {}


func _init() -> void:
	Season.fixture_teams = 5
	Season.backfill_careers = false
	Season.seed_records = false
	var season := Season.new_franchise(11, 0)
	var teams: Array = []
	for wk: Array in season.schedule:
		for m: ScheduledMatch in wk:
			for t in [m.home, m.away]:
				if not teams.has(t):
					teams.append(t)
	var checked := 0
	var want := ["h2", "a2", "h3", "a3"]   # home/away winner x two/three games
	var sd := 0
	while checked < 12 and sd < 400:
		sd += 1
		var home: Team = teams[sd % teams.size()]
		var away: Team = teams[(sd + 1 + sd / teams.size()) % teams.size()]
		if home == away:
			continue
		var m := ScheduledMatch.new()
		m.home = home
		m.away = away
		m.match_seed = sd
		var engine := m.live_engine()
		engine.record = false
		while engine.step():
			pass
		var r := engine.result()
		var kind := "%s%d" % ["h" if r.winner_index == 0 else "a", r.games.size()]
		# collect a spread: up to 3 of each kind
		if _seen.get(kind, 0) >= 3:
			m.set_live_result(r)
			continue
		_seen[kind] = _seen.get(kind, 0) + 1
		_check_match(r, engine, kind, sd)
		m.set_live_result(r)
		checked += 1
	for k in want:
		_check(_seen.get(k, 0) > 0, "covered a %s match" % k)
	print("Victory stats tests: %d passed, %d failed (%d matches: %s)" % [_passes, _fails, checked, _seen])
	quit(1 if _fails > 0 else 0)


func _check_match(r: MatchResult, engine: MatchEngine, kind: String, sd: int) -> void:
	var tag := "%s seed %d" % [kind, sd]
	var v := BroadcastVictory.new()
	v.setup(r, engine, [Color.RED, Color.BLUE])
	# MVP: the engine's pick, on the winning side
	_check(v.mvp != null and v.mvp.soldier.id == r.mvp_id, "%s: the MVP shown is result.mvp_id" % tag)
	_check(v.mvp.team == r.winner_index, "%s: the MVP is on the winning side" % tag)
	var win_games := 0
	for g in r.games:
		if g["winner"] == r.winner_index:
			win_games += 1
	_check(win_games == r.score[r.winner_index] and r.score[r.winner_index] > r.score[1 - r.winner_index], "%s: series winner matches the game wins" % tag)
	var b: Dictionary = r.box[r.mvp_id]
	# match bests
	var maxes := {}
	for k in ["kills", "deaths", "assists", "damage", "headshots", "saves", "hill_s"]:
		var mx := 0.0
		for id in r.box:
			mx = maxf(mx, float(r.box[id].get(k, 0)))
		maxes[k] = mx
	var imp_max := -INF
	for id in r.box:
		imp_max = maxf(imp_max, MatchResult.impact(r.box[id]))
	var koth := not r.game_of(MatchEngine.MODE_KOTH).is_empty()
	var by_label := {}
	for st in v._stats:
		by_label[st["label"]] = st
	var acc_expect := roundi(100.0 * b["hits"] / maxf(1.0, b["shots"]))   # the league pages' formula
	var expect := {
		"KILLS": float(b["kills"]), "DEATHS": float(b["deaths"]), "ASSISTS": float(b["assists"]), "DAMAGE": float(b["damage"]),
		"HEADSHOTS": float(b["headshots"]), "SAVES": float(b["saves"]), "IMPACT": MatchResult.impact(b)}
	for label in expect:
		var st: Dictionary = by_label[label]
		_check(is_equal_approx(float(st["value"]), expect[label]), "%s: %s value %s == box %s" % [tag, label, st["value"], expect[label]])
		_check(v._fmt_stat(float(st["value"]), st) == str(roundi(expect[label])), "%s: %s text" % [tag, label])
	var hp: Dictionary = by_label["HIT %"]
	_check(v._fmt_stat(float(hp["value"]), hp) == "%d%%" % acc_expect, "%s: HIT %% text %s == league formula %d%%" % [tag, v._fmt_stat(float(hp["value"]), hp), acc_expect])
	_check(absf(float(hp["bar"]) - float(hp["value"]) / 100.0) < 0.0001, "%s: HIT %% bar is out of 100" % tag)
	_check(by_label.has("HILL TIME") == koth, "%s: HILL TIME row only when a KOTH game was played" % tag)
	if koth:
		var hs: Dictionary = by_label["HILL TIME"]
		_check(is_equal_approx(float(hs["value"]), float(b["hill_s"])), "%s: HILL TIME value" % tag)
	# bars: share of the best of all ten (deaths: share of the most deaths); a bar equal to the match best is full
	var bar_key := {"KILLS": "kills", "DEATHS": "deaths", "ASSISTS": "assists", "DAMAGE": "damage", "HEADSHOTS": "headshots", "SAVES": "saves", "HILL TIME": "hill_s"}
	for label in bar_key:
		if not by_label.has(label):
			continue
		var st: Dictionary = by_label[label]
		var mx: float = maxes[bar_key[label]]
		var want_bar := 0.0 if mx <= 0.0 else clampf(float(st["value"]) / mx, 0.0, 1.0)
		_check(absf(float(st["bar"]) - want_bar) < 0.0001, "%s: %s bar %.3f == %.3f" % [tag, label, st["bar"], want_bar])
		if mx > 0.0 and float(st["value"]) >= mx:
			_check(float(st["bar"]) >= 0.999, "%s: %s bar is full at the match best" % [tag, label])
	for label in bar_key:
		if by_label.has(label):
			var st2: Dictionary = by_label[label]
			var mx2: float = maxes[bar_key[label]]
			_check(bool(st2["led"]) == (label != "DEATHS" and float(st2["value"]) > 0.0 and float(st2["value"]) >= mx2), "%s: %s amber 'led' flag" % [tag, label])
	var imp: Dictionary = by_label["IMPACT"]
	_check(absf(float(imp["bar"]) - clampf(MatchResult.impact(b) / imp_max, 0.0, 1.0)) < 0.0001, "%s: IMPACT bar" % tag)
	# "why he won" is true: a stat he really led (or ties for), or his honest rank
	var key: String = v._best_key
	var val := float(b.get(key, 0))
	var ahead := 0
	var equal := 0
	for id in r.box:
		var o := float(r.box[id].get(key, 0))
		if o > val:
			ahead += 1
		if is_equal_approx(o, val):
			equal += 1
	if v._best_led:
		_check(ahead == 0 and val > 0.0, "%s: 'led' claim true for %s (%s)" % [tag, key, v._why])
		_check(v._why.contains("Tied") == (equal > 1) or v._why.contains("Joint") == (equal > 1), "%s: tie wording matches (%s)" % [tag, v._why])
	else:
		_check(v._best_rank == ahead + 1 and ahead > 0, "%s: rank claim %d == %d (%s)" % [tag, v._best_rank, ahead + 1, v._why])
		_check(not v._why.contains("Led") and not v._why.contains("Tied"), "%s: no 'led' wording when he did not lead (%s)" % [tag, v._why])
	_check(v._why.contains(str(int(val))) or key == "hill_s", "%s: the line quotes his real number (%s)" % [tag, v._why])
	_check(v._stats.any(func(st): return st["best"] and st["key"] == key), "%s: the highlighted row is the stat in the line" % tag)
	# leaders: per team, all five by impact, descending, values from the box score
	for ti in 2:
		var all: Array = []
		for id in r.box:
			if r.box[id]["team"] == ti:
				all.append(id)
		all.sort_custom(func(a, c): return MatchResult.impact(r.box[a]) > MatchResult.impact(r.box[c]))
		var rows: Array = v._leaders[ti]
		_check(rows.size() == 5, "%s: team %d lists all five players" % [tag, ti])
		var last := INF
		for i in rows.size():
			var row: Dictionary = rows[i]
			var bx: Dictionary = r.box[row["id"]]
			_check(row["id"] == all[i], "%s: team %d leader %d is the box-score #%d by impact" % [tag, ti, i + 1, i + 1])
			_check(bx["team"] == ti, "%s: leader on the right team" % tag)
			_check(row["k"] == bx["kills"] and row["d"] == bx["deaths"] and row["a"] == bx["assists"] and row["dmg"] == int(bx["damage"]) and row["impact"] == int(MatchResult.impact(bx)), "%s: team %d leader %d numbers" % [tag, ti, i + 1])
			_check(float(row["impact"]) <= last, "%s: leaders descend by impact" % tag)
			last = row["impact"]
			_check(row["mvp"] == (row["id"] == r.mvp_id), "%s: MVP flag" % tag)
	# team totals: one side's kills are the other's deaths
	var kills := [0, 0]
	var deaths := [0, 0]
	for id in r.box:
		kills[r.box[id]["team"]] += r.box[id]["kills"]
		deaths[r.box[id]["team"]] += r.box[id]["deaths"]
	_check(kills[0] == deaths[1] and kills[1] == deaths[0], "%s: team kills %s vs opposing deaths %s" % [tag, kills, deaths])
	v.free()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		printerr("  FAIL ", what)
