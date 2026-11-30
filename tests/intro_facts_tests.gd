extends SceneTree
## Broadcast intro facts (IntroFacts): for real season situations (a divisional rivalry, a named rivalry, a playoff game,
## a game with a player near a record, a plain game, an early-season game after a finished season, no season at all)
## every card the pool can offer is checked against the underlying data, early-season cards never claim current-season
## stats, and a 40-match rotation shows no kind back to back, no kind dominating and several distinct kinds.
## Run: godot --headless --path . --script res://tests/intro_facts_tests.gd

var _fails := 0
var _passes := 0
var _season: Season
var _kinds_checked := {}


func _init() -> void:
	Season.backfill_careers = false
	_season = Season.new_franchise(2026, 3)
	_run.call_deferred()


func _run() -> void:
	IntroFacts.reset_memory()
	# --- no season context
	var m0: ScheduledMatch = _season.matches_for_week(1)[0]
	var none := IntroFacts.build(null, m0)
	_check(none["cards"].is_empty(), "no season: no cards")
	_check(none["opening"]["when"] == "" and none["matchup"]["series"] == "" and none["matchup"]["rivalry"] == "", "no season: no week, series or rivalry")
	_check(none["fives"][0].size() == m0.home.scheme.slot_ids().size(), "no season: both fives are still there")
	# --- week 1 of the first season: nothing played, no last season
	var f1 := IntroFacts.build(_season, m0)
	var c1 := IntroFacts.candidates(_season, m0, f1)
	var kinds1 := c1.map(func(c): return c["kind"])
	for bad in [IntroFacts.KIND_WATCH, IntroFacts.KIND_FORM, IntroFacts.KIND_LASTSEASON, IntroFacts.KIND_AWARDS, IntroFacts.KIND_RECORD]:
		_check(not kinds1.has(bad), "first week of a new league: no %s card (no data behind it)" % bad)
	_check(kinds1.has(IntroFacts.KIND_PROJECTION), "first week: the labelled projection is offered")
	_check_all(_season, m0, f1)
	# --- mid season
	for i in 6:
		_season.sim_week()
	var week := _season.week
	var plain: ScheduledMatch = null
	for m: ScheduledMatch in _season.matches_for_week(week):
		_check_all(_season, m, IntroFacts.build(_season, m))
		if plain == null:
			plain = m
	var teams: Array = _season.league.teams
	var div_pair := _pair(teams, func(a: Team, b: Team): return a.division != "" and a.division == b.division and Rivalries.anchor_name(a.abbrev, b.abbrev) == "")
	var named := _pair(teams, func(a: Team, b: Team): return Rivalries.anchor_name(a.abbrev, b.abbrev) != "")
	for pair in [div_pair, named]:
		_check(pair.size() == 2, "found a pair for the situation")
		var fx := _fixture(pair[0], pair[1], week, Season.STAGE_REGULAR)
		_check_all(_season, fx, IntroFacts.build(_season, fx))
	var f_div := IntroFacts.build(_season, _fixture(div_pair[0], div_pair[1], week, Season.STAGE_REGULAR))
	_check(f_div["matchup"]["rivalry"].contains("Division Rivalry"), "divisional rivalry named: %s" % f_div["matchup"]["rivalry"])
	var named_m := _fixture(named[0], named[1], week, Season.STAGE_REGULAR)
	var f_named := IntroFacts.build(_season, named_m)
	_check(f_named["matchup"]["rivalry"] == Rivalries.anchor_name(named[0].abbrev, named[1].abbrev), "named rivalry: %s" % f_named["matchup"]["rivalry"])
	var rv: Array = IntroFacts.candidates(_season, named_m, f_named).filter(func(c): return c["kind"] == IntroFacts.KIND_RIVALRY)
	_check(rv.size() == 1 and rv[0]["lines"][0] == f_named["matchup"]["rivalry"], "rivalry card carries the rivalry's name")
	# a starter near the season kills record
	var star: Soldier = plain.home.starters()[0]
	var rec_val := float(Records.player_seasons(_season, StatRegistry.PLAYER[0])[0]["value"])
	star.season_lines[_season.year]["kills"] = int(rec_val) - 3
	var f_rec := IntroFacts.build(_season, plain)
	var rec_cards: Array = IntroFacts.candidates(_season, plain, f_rec).filter(func(c): return c["kind"] == IntroFacts.KIND_RECORD)
	_check(not rec_cards.is_empty(), "a starter 3 kills short of the season record produces a record card")
	if not rec_cards.is_empty():
		var c: Dictionary = rec_cards[0]
		_check(c["soldier_id"] == star.id and c["need"] == 4 and c["record"] == int(rec_val) and c["have"] == int(rec_val) - 3, "record card distance is exact (need %s, record %s)" % [c["need"], c["record"]])
	_check_all(_season, plain, f_rec)
	# a milestone: a starter 5 career kills short of 500
	var vet: Soldier = plain.away.starters()[0]
	vet.career["kills"] = 495
	var f_ms := IntroFacts.build(_season, plain)
	var ms_cards: Array = IntroFacts.candidates(_season, plain, f_ms).filter(func(c): return c["kind"] == IntroFacts.KIND_MILESTONE)
	_check(not ms_cards.is_empty() and ms_cards[0]["need"] == 5 and ms_cards[0]["record"] == 500, "milestone card: 5 career kills from 500")
	_check_all(_season, plain, f_ms)
	# a storyline that involves this match: its own text
	var story := {"id": 9001, "kind": &"derby_week", "team": plain.home.abbrev, "rival": plain.away.abbrev, "title": "Derby Week: test", "status": &"active", "start_week": week, "year": _season.year}
	_season.storylines.active.append(story)
	var f_story := IntroFacts.build(_season, plain)
	var st_cards: Array = IntroFacts.candidates(_season, plain, f_story).filter(func(c): return c["kind"] == IntroFacts.KIND_STORY)
	_check(st_cards.size() == 1 and st_cards[0]["lines"][0] == "Derby Week: test", "a storyline naming this match becomes a story card with its own text")
	_check_all(_season, plain, f_story)
	_season.storylines.active.erase(story)
	# --- rotation over 40 consecutive matches
	_rotation(teams, week)
	# --- playoffs
	_season.sim_to_end_of_regular_season()
	var po: Array = _season.matches_for_week(_season.regular_weeks + 1)
	_check(not po.is_empty(), "the playoff round exists")
	IntroFacts.reset_memory()
	for m: ScheduledMatch in po:
		var f := IntroFacts.build(_season, m, true)
		_check_all(_season, m, f)
		var stakes: Array = f["cards"].filter(func(c): return c["kind"] == IntroFacts.KIND_STAKES)
		_check(not stakes.is_empty() and f["cards"][0]["kind"] == IntroFacts.KIND_STAKES, "playoff game: the stakes card leads")
		if not stakes.is_empty():
			var lines: Array = stakes[0]["lines"]
			_check(String(lines[0]).contains("lose and the season is over"), "quarterfinal stakes line: %s" % lines[0])
			_check(String(lines[1]).contains("#%d seed" % _season.playoff_seeds[m.home]) and String(lines[1]).contains("#%d seed" % _season.playoff_seeds[m.away]), "playoff seeds are the real seeds (%s)" % lines[1])
	# --- early season after a finished season: last season and structure only
	_season.sim_to_end_of_season()
	_season.start_next_season()
	_check(_season.history.size() >= 1, "a finished season is on file")
	var early: ScheduledMatch = _season.matches_for_week(_season.week)[0]
	var fe := IntroFacts.build(_season, early)
	var ce := IntroFacts.candidates(_season, early, fe)
	var ek := ce.map(func(c): return c["kind"])
	_check(ek.has(IntroFacts.KIND_LASTSEASON) and ek.has(IntroFacts.KIND_PROJECTION), "early season: last season and the projection are offered (%s)" % [ek])
	for bad in [IntroFacts.KIND_WATCH, IntroFacts.KIND_FORM, IntroFacts.KIND_RECORD]:
		_check(not ek.has(bad), "early season: no current-season %s card" % bad)
	for c: Dictionary in ce:
		if c["kind"] != IntroFacts.KIND_PROJECTION:
			for l in c["lines"]:
				_check(not String(l).contains("this season"), "early season: no 'this season' claim (%s)" % l)
	_check_all(_season, early, fe)
	for pick in 6:
		var pk := IntroFacts.build(_season, _fixture(early.home, early.away, _season.week, Season.STAGE_REGULAR, pick + 1))
		for c: Dictionary in pk["cards"]:
			_check(c["kind"] not in [IntroFacts.KIND_WATCH, IntroFacts.KIND_FORM, IntroFacts.KIND_RECORD], "early season pick %d: %s is not a current-season card" % [pick, c["kind"]])
	var every := [IntroFacts.KIND_STORY, IntroFacts.KIND_STAKES, IntroFacts.KIND_RIVALRY, IntroFacts.KIND_HISTORY, IntroFacts.KIND_RECORD, IntroFacts.KIND_MILESTONE,
		IntroFacts.KIND_WATCH, IntroFacts.KIND_FORM, IntroFacts.KIND_TAPE, IntroFacts.KIND_DUEL, IntroFacts.KIND_SCHEME, IntroFacts.KIND_VENUE, IntroFacts.KIND_INJURY,
		IntroFacts.KIND_PROSPECT, IntroFacts.KIND_CONTRACT, IntroFacts.KIND_LASTSEASON, IntroFacts.KIND_AWARDS, IntroFacts.KIND_PROJECTION]
	print("card kinds with at least one verified card: %s" % [_kinds_checked.keys()])
	print("card kinds never produced in these situations: %s" % [every.filter(func(k): return not _kinds_checked.has(k))])
	print("Intro facts tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _rotation(teams: Array, week: int) -> void:
	IntroFacts.reset_memory()
	var ms: Array = _season.matches_for_week(week).duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	while ms.size() < 40:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[rng.randi() % teams.size()]
		if a != b:
			ms.append(_fixture(a, b, week, Season.STAGE_REGULAR, ms.size() + 11))
	var counts := {}
	var prev: Array = []
	var back_to_back := 0
	var sizes_ok := true
	for m: ScheduledMatch in ms:
		var f := IntroFacts.build(_season, m, true)
		var kinds: Array = f["cards"].map(func(c): return c["kind"])
		sizes_ok = sizes_ok and kinds.size() >= 2 and kinds.size() <= 3
		for k in kinds:
			counts[k] = int(counts.get(k, 0)) + 1
			if prev.has(k):
				back_to_back += 1
		prev = kinds
		_check(f["cards"].any(func(c): return c["team"] >= 0), "every intro has a team-specific card")
		var again := IntroFacts.build(_season, m, true)
		_check(again["cards"].map(func(c): return c["kind"]) == kinds, "a match always shows the same intro")
	_check(sizes_ok, "every intro has 2 to 3 cards")
	_check(back_to_back == 0, "no card kind in back-to-back intros (%d repeats)" % back_to_back)
	var worst := 0
	var worst_kind := ""
	for k in counts:
		if int(counts[k]) > worst:
			worst = int(counts[k])
			worst_kind = String(k)
	_check(float(worst) / float(ms.size()) <= 0.30, "no kind above 30%% of intros (%s: %d of %d)" % [worst_kind, worst, ms.size()])
	_check(counts.size() >= 6, "several distinct kinds used (%d)" % counts.size())
	print("rotation over %d intros: %s" % [ms.size(), counts])


func _pair(teams: Array, ok: Callable) -> Array:
	for a: Team in teams:
		for b: Team in teams:
			if a != b and ok.call(a, b):
				return [a, b]
	return []


func _fixture(home: Team, away: Team, week: int, stage: StringName, seed_value := 99) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.home = home
	m.away = away
	m.week = week
	m.stage = stage
	m.match_seed = seed_value
	return m


func _check_all(season: Season, m: ScheduledMatch, f: Dictionary) -> void:
	_check_opening(season, m, f)
	_check_matchup(season, m, f)
	_check_fives(season, m, f)
	_check_picked(f)
	for c: Dictionary in IntroFacts.candidates(season, m, f):
		_check_card(season, m, c)


func _check_picked(f: Dictionary) -> void:
	_check(f["cards"].size() <= IntroFacts.MAX_CARDS, "at most %d cards" % IntroFacts.MAX_CARDS)
	var seen := {}
	for c: Dictionary in f["cards"]:
		_check(not seen.has(c["kind"]), "one card per kind (%s)" % c["kind"])
		seen[c["kind"]] = true
		_check(not (c["lines"] as Array).is_empty() and String(c["template"]) != "", "card %s has lines and a template" % c["kind"])


func _check_opening(season: Season, m: ScheduledMatch, f: Dictionary) -> void:
	var o: Dictionary = f["opening"]
	_check(o["when"] == season.week_label(m.week).to_upper(), "opening: %s is the week label" % o["when"])
	_check(o["venue"] == m.field().venue.to_upper(), "opening: venue is the home field's")
	_check(o["title"] == "%s AT %s" % [m.away.name.to_upper(), m.home.name.to_upper()], "opening: away at home title")
	_check(o["phase"] == ("REGULAR SEASON" if m.stage == Season.STAGE_REGULAR else "PLAYOFFS"), "opening: phase")


func _check_matchup(season: Season, m: ScheduledMatch, f: Dictionary) -> void:
	var rows := {}
	for r in season.standings():
		rows[r.team] = r
	for i in 2:
		var t: Team = m.home if i == 0 else m.away
		var d: Dictionary = f["teams"][i]
		var r: StandingRow = rows[t]
		_check(d["record"] == "%d-%d" % [r.wins, r.losses] and d["table_rank"] == r.rank, "%s record %s and table rank %d match the standings" % [t.abbrev, d["record"], d["table_rank"]])
		_check(d["ovr"] == t.team_ovr(), "%s team OVR" % t.abbrev)
		var better := 0
		for o: Team in season.league.teams:
			if o.team_ovr() > t.team_ovr():
				better += 1
		_check(d["ovr_rank"] == better + 1, "%s OVR rank %d" % [t.abbrev, d["ovr_rank"]])
		_check(d["streak"] == String(r.streak) and d["last5"] == String(r.last5), "%s streak and last five" % t.abbrev)
	var h2h := season.ledger.head_to_head_of(m.home, m.away)
	var mu: Dictionary = f["matchup"]
	if h2h.is_empty():
		_check(mu["series"] == "" and mu["last_meeting"] == "", "no meetings: no series line")
	else:
		_check(mu["series"] == season.ledger.series_text(m.home, m.away), "series line is the ledger's")
		_check(mu["last_meeting"] == season.ledger.last_meeting_text(m.home, m.away), "last meeting is the ledger's")
	_check(mu["rivalry"] == season.rivalries.title(m.home, m.away), "rivalry title is Rivalries'")


func _check_fives(season: Season, m: ScheduledMatch, f: Dictionary) -> void:
	for i in 2:
		var t: Team = m.home if i == 0 else m.away
		var rows: Array = f["fives"][i]
		var ids: Array = t.scheme.slot_ids().filter(func(sid): return t.lineup.get(sid) != null)
		_check(rows.size() == ids.size(), "%s five has %d starters (the filled slots)" % [t.abbrev, ids.size()])
		for k in rows.size():
			var so: Soldier = t.lineup[ids[k]]
			var row: Dictionary = rows[k]
			_check(row["id"] == so.id and row["tag"] == so.tag() and row["ovr"] == t.ovr_in_slot(so, ids[k]) and row["role"] == t.scheme.label_for_slot(ids[k]), "%s starter %s row" % [t.abbrev, so.tag()])
			var line: Dictionary = so.season_lines.get(season.year, {})
			if int(line.get("matches", 0)) >= IntroFacts.MIN_MATCHES_WATCH:
				_check(row["note"] == "%.2f K/D" % (float(line["kills"]) / maxf(1.0, float(line["deaths"]))), "%s note is his season K/D" % so.tag())
			else:
				_check(row["note"] == "", "%s: no note without enough matches" % so.tag())


## Every line of one card against the data it claims to come from.
func _check_card(season: Season, m: ScheduledMatch, c: Dictionary) -> void:
	_kinds_checked[c["kind"]] = true
	var kind: StringName = c["kind"]
	match kind:
		IntroFacts.KIND_WATCH:
			var so := _soldier(m, c["soldier_id"])
			var line: Dictionary = so.season_lines.get(season.year, {})
			_check(int(line.get("matches", 0)) >= IntroFacts.MIN_MATCHES_WATCH, "watch: %s has played enough" % so.tag())
			var kd := float(line["kills"]) / maxf(1.0, float(line["deaths"]))
			_check(c["lines"][0] == "%.2f K/D this season" % kd, "watch: season K/D line")
			_check(c["lines"][1] == "%d kills, %d deaths in %d matches" % [line["kills"], line["deaths"], line["matches"]], "watch: totals line")
			var team: Team = m.home if c["team"] == 0 else m.away
			_check(so in team.starters(), "watch: a starter of the team named")
			var recent := IntroFacts.recent_lines(season, so, team, 3)
			if recent.size() > 0:
				var k := 0
				var d := 0
				var a := 0
				for b in recent:
					k += b["kills"]
					d += b["deaths"]
					a += b["assists"]
				_check(c["lines"][2] == "Last %d: %d kills, %d deaths, %d assists" % [recent.size(), k, d, a], "watch: last games line")
			for t: Team in [m.home, m.away]:
				for o: Soldier in t.starters():
					var ol: Dictionary = o.season_lines.get(season.year, {})
					if int(ol.get("matches", 0)) >= IntroFacts.MIN_MATCHES_WATCH:
						_check(float(ol["kills"]) / maxf(1.0, float(ol["deaths"])) <= kd + 0.00001, "watch: nobody has a better K/D than %s" % so.tag())
		IntroFacts.KIND_RECORD:
			var so2 := _soldier(m, c["soldier_id"])
			var stat := _stat(c["stat"])
			var rec: Dictionary = Records.player_seasons(season, stat)[0]
			_check(int(rec["value"]) == c["record"], "record: the book's season record is %d" % c["record"])
			_check(int(so2.season_lines[season.year][c["stat"]]) == c["have"], "record: his real season total")
			_check(c["need"] == c["record"] - c["have"] + 1 and c["need"] > 0, "record: distance to break it")
		IntroFacts.KIND_MILESTONE:
			var so3 := _soldier(m, c["soldier_id"])
			_check(int(so3.career[c["stat"]]) == c["have"] and c["need"] == c["record"] - c["have"] and c["need"] > 0, "milestone: career total and distance")
			_check(PlayerLegacy.MILESTONES.any(func(ms): return int(ms["target"]) == c["record"] and String(ms["kind"]) == String(c["stat"])), "milestone target is a PlayerLegacy milestone")
		IntroFacts.KIND_STAKES:
			if m.stage != Season.STAGE_REGULAR:
				_check(String(c["lines"][0]).contains(season.week_label(m.week).to_upper()), "stakes: playoff round named")
			for l: String in c["lines"]:
				if l.contains("current playoff field"):
					var abbr := l.substr(0, 3)
					var inside := season.playoff_field().has(season.league.team_by_abbrev(abbr))
					_check(l.contains("%s: in the current" % abbr) == inside, "stakes: %s playoff-field status is true" % abbr)
		IntroFacts.KIND_STORY:
			var st := {}
			for s in season.storylines.active:
				if s["id"] == c["story_id"]:
					st = s
			_check(not st.is_empty() and c["lines"][0] == st["title"] and c["lines"][1] == season.storylines.status_line(st, season), "story: the storyline's own text")
		IntroFacts.KIND_TAPE:
			for row in c["data"]["rows"]:
				var g: StringName = &""
				for gg in Stats.UPGRADABLE_GROUPS:
					if String(Stats.GROUP_LABELS[gg]).to_upper() == row["label"]:
						g = gg
				var hs := 0
				var as_ := 0
				for so4: Soldier in m.home.starters():
					hs += so4.group_rating(g)
				for so5: Soldier in m.away.starters():
					as_ += so5.group_rating(g)
				_check(row["home"] == roundi(float(hs) / float(m.home.starters().size())) and row["away"] == roundi(float(as_) / float(m.away.starters().size())), "tape: %s averages" % row["label"])
		IntroFacts.KIND_DUEL:
			var d2: Dictionary = c["data"]
			var hso := _soldier(m, d2["home"]["id"])
			var aso := _soldier(m, d2["away"]["id"])
			_check(hso in m.home.starters() and aso in m.away.starters(), "duel: both are starters")
			var hslot := _slot_of(m.home, hso)
			var aslot := _slot_of(m.away, aso)
			_check(m.home.scheme.label_for_slot(hslot) == m.away.scheme.label_for_slot(aslot), "duel: the same role")
			_check(d2["home"]["ovr"] == m.home.ovr_in_slot(hso, hslot) and d2["away"]["ovr"] == m.away.ovr_in_slot(aso, aslot), "duel: OVRs")
		IntroFacts.KIND_SCHEME:
			var e := m.home.scheme.edge_vs(m.away.scheme)
			_check(is_equal_approx(float(c["data"]["edge"]), e), "scheme: the sim's own edge")
			_check(c["data"]["home"]["top"] == m.home.scheme.display_name and c["data"]["away"]["top"] == m.away.scheme.display_name, "scheme: names")
			if e > 0.0:
				_check(String(c["lines"][0]).begins_with(m.home.abbrev), "scheme: the edge goes to the right side")
			elif e < 0.0:
				_check(String(c["lines"][0]).begins_with(m.away.abbrev), "scheme: the edge goes to the right side")
		IntroFacts.KIND_FORM:
			var rows := {}
			for r in season.standings():
				rows[r.team] = r
			_check(c["data"]["home"] == String(rows[m.home].last5) and c["data"]["away"] == String(rows[m.away].last5), "form: last five")
			_check(String(rows[m.home].last5) != "" and String(rows[m.away].last5) != "", "form: both teams have played")
		IntroFacts.KIND_HISTORY:
			var rec2 := season.ledger.head_to_head_of(m.home, m.away)
			_check(not rec2.is_empty() and c["data"]["n"] == int(rec2["n"]), "history: meetings count")
			_check(c["data"]["wins_home"] == int(rec2["w"][m.home.abbrev]) and c["data"]["wins_away"] == int(rec2["w"][m.away.abbrev]), "history: all-time wins")
			var ms: Array = rec2["meetings"]
			_check(c["data"]["meetings"].size() == mini(5, ms.size()) and c["data"]["meetings"][0]["score"] == ms[-1]["score"], "history: the latest meetings, newest first")
		IntroFacts.KIND_RIVALRY:
			_check(c["data"]["title"] == season.rivalries.title(m.home, m.away) and is_equal_approx(float(c["data"]["intensity"]), season.rivalries.intensity(m.home, m.away)), "rivalry: title and intensity")
		IntroFacts.KIND_VENUE:
			_check(c["data"]["venue"] == m.field().venue and c["data"]["surface"] == m.field().surface, "venue: field and surface")
			_check(is_equal_approx(float(c["data"]["crowd"]), Market.crowd_edge(m.home)), "venue: the home crowd edge")
			_check((String(c["data"]["weather"]) == "") == m.weather().is_clear(), "venue: a forecast only when it is not clear")
		IntroFacts.KIND_INJURY:
			var so6 := _soldier(m, c["soldier_id"])
			_check(so6.injury_weeks > 0 and String(c["lines"][1]).begins_with("%d more" % so6.injury_weeks), "injury: he is really injured for that long")
		IntroFacts.KIND_PROSPECT:
			var so7 := _soldier(m, c["soldier_id"])
			_check(so7.age <= 23 and so7.dev >= 3 and String(c["lines"][0]) == "Age %d  -  OVR %d" % [so7.age, so7.best_ovr()], "prospect: age, OVR and dev stars")
		IntroFacts.KIND_CONTRACT:
			var so8 := _soldier(m, c["soldier_id"])
			_check(so8.contract != null and so8.contract.years <= 1 and so8 in (m.home if c["team"] == 0 else m.away).starters(), "contract: a starter in the last year of his deal")
		IntroFacts.KIND_LASTSEASON:
			var snap: SeasonSnapshot = null
			for sn: SeasonSnapshot in season.history:
				if sn.year == season.year - 1:
					snap = sn
			_check(snap != null, "last season: a snapshot of last year exists")
			for side in ["away", "home"]:
				var t: Team = m.away if side == "away" else m.home
				var rec3 := ""
				for row in snap.standings:
					if row["team"] == t:
						rec3 = "%d-%d" % [row["wins"], row["losses"]]
				_check(c["data"][side]["top"] == rec3 and c["data"][side]["sub"] == IntroFacts.last_result(snap, t), "last season: %s record and result" % t.abbrev)
		IntroFacts.KIND_AWARDS:
			var review: SeasonReview = null
			for r in season.review_history:
				if r.year == season.year - 1:
					review = r
			_check(review != null and not c["data"]["rows"].is_empty(), "awards: last year's review exists")
			for row in c["data"]["rows"]:
				var so9 := _soldier(m, row["id"])
				_check(so9 != null, "awards: %s is on one of the two rosters" % row["tag"])
				var won := false
				for a in review.awards:
					if a["soldier"] == so9 and String(a["award"]) == row["award"]:
						won = true
				for a in review.all_league:
					if a["soldier"] == so9 and row["award"] == "All-League":
						won = true
				_check(won, "awards: %s really won %s" % [row["tag"], row["award"]])
		IntroFacts.KIND_PROJECTION:
			_check(c["data"]["projection"] == true and String(c["lines"][1]).contains("not a result"), "projection is labelled as a model")
			for side in ["away", "home"]:
				var t2: Team = m.away if side == "away" else m.home
				var w := roundi(IntroFacts.projected_wins(season, t2))
				var games := 0
				for mm in season.regular_matches():
					if mm.involves(t2):
						games += 1
				_check(c["data"][side]["top"] == "%d-%d" % [w, games - w], "projection: %s record follows the OVR model" % t2.abbrev)


func _slot_of(t: Team, so: Soldier) -> StringName:
	for sid in t.scheme.slot_ids():
		if t.lineup.get(sid) == so:
			return sid
	return &""


func _soldier(m: ScheduledMatch, id: int) -> Soldier:
	for t: Team in [m.home, m.away]:
		for so: Soldier in t.roster:
			if so.id == id:
				return so
	return null


func _stat(id: String) -> Dictionary:
	for s: Dictionary in StatRegistry.PLAYER:
		if s["id"] == id:
			return s
	return {}


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		printerr("  FAIL ", what)
