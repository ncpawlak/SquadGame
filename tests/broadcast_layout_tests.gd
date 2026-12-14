extends SceneTree
## Safe-area layout of the presentation screens: for several display sizes (as the project's canvas_items / expand
## stretch turns them into viewports) every element of every beat of the broadcast intro (opening, matchup, starting
## fives, each fact-card template, finish) and of the victory screen (FINAL, celebration, MVP, leaders, Continue button,
## skip hints) is measured through the overlays' `measure()` hook and must sit inside the 8% safe rect, with each beat's
## group roughly centred. Also checks the in-match HUD rect keeps a 3% margin.
## Run: godot --headless --path . --script res://tests/broadcast_layout_tests.gd

const DISPLAYS := [Vector2(1280, 720), Vector2(1600, 900), Vector2(1920, 1080), Vector2(1920, 1200), Vector2(2560, 1080), Vector2(3440, 1440), Vector2(1600, 1200)]
const EPS := 0.75
## How far the group of elements of a beat may be off the middle of the safe rect (share of its width / height).
const CENTRE_X := 0.14
const CENTRE_Y := 0.2

var _fails := 0
var _passes := 0
var _season: Season
var _match: ScheduledMatch


func _init() -> void:
	Season.backfill_careers = false
	_season = Season.new_franchise(2026, 3)
	_run.call_deferred()


## The viewport the project's stretch settings give a display (canvas_items, expand, 1600x900 design).
static func canvas_for(display: Vector2) -> Vector2:
	var a := display.x / display.y
	if a > 16.0 / 9.0:
		return Vector2(900.0 * a, 900.0).round()
	return Vector2(1600.0, 1600.0 / a).round()


func _run() -> void:
	var by := {}
	for t: Team in _season.league.teams:
		by[t.abbrev] = t
	_match = ScheduledMatch.new()
	_match.home = by["LOU"]
	_match.away = by["IND"]
	_match.week = 1
	_match.match_seed = 5
	_check_intro()
	_check_victory()
	_check_hud()
	print("Broadcast layout tests: %d passed, %d failed" % [_passes, _fails])
	quit(1 if _fails > 0 else 0)


func _soldiers() -> Dictionary:
	var d := {}
	for t: Team in [_match.home, _match.away]:
		for so: Soldier in t.roster:
			d[so.id] = so
	return d


func _long_cards() -> Array:
	var h := _match.home
	var a := _match.away
	var star: Soldier = h.starters()[0]
	var star2: Soldier = a.starters()[0]
	var long_line := "Longest text a card could plausibly carry across more than one line of the panel"
	return [
		{"kind": &"story", "template": "banner", "title": "STORYLINE", "lines": [long_line, long_line, "Third line"], "team": 0, "soldier_id": -1, "name": "", "data": {}},
		{"kind": &"record", "template": "spotlight", "title": "RECORD WATCH", "lines": ["12 kills so far this season", "Season record: 99, Somebody Withaverylongname (2026)", "88 more to break it"], "team": 1, "soldier_id": star2.id, "name": "A VERY LONG CALLSIGN", "data": {"have": 12, "goal": 99}},
		{"kind": &"prospect", "template": "spotlight", "title": "PROSPECT TO WATCH", "lines": ["Age 19  -  OVR 80", "Potential: A"], "team": 0, "soldier_id": star.id, "name": star.tag(), "data": {"stars": 4}},
		{"kind": &"injury", "template": "spotlight", "title": "INJURY REPORT", "lines": ["Out: torn something", "3 more weeks", "80 OVR"], "team": 1, "soldier_id": star2.id, "name": star2.tag(), "data": {"injury": true}},
		{"kind": &"tape", "template": "tape", "title": "TALE OF THE TAPE", "lines": ["Starters' average group ratings", "Biggest edge: LOU by 12 in physicality"], "team": -1, "soldier_id": -1, "name": "",
			"data": {"rows": [{"label": "ACCURACY", "home": 99, "away": 40}, {"label": "HANDLING", "home": 70, "away": 71}, {"label": "PHYSICALITY", "home": 88, "away": 76}, {"label": "MENTALITY", "home": 60, "away": 99}, {"label": "OBJECTIVE", "home": 50, "away": 51}]}},
		{"kind": &"duel", "template": "duel", "title": "POSITION DUEL", "lines": ["x"], "team": -1, "soldier_id": star.id, "name": "",
			"data": {"role": "Left Flex", "home": {"id": star.id, "tag": "LONGESTCALLSIGN", "ovr": 99, "note": "9.99 K/D"}, "away": {"id": star2.id, "tag": "ANOTHERLONGONE", "ovr": 88, "note": "0.53 K/D"}}, "away_id": star2.id},
		{"kind": &"form", "template": "form", "title": "RECENT FORM", "lines": ["x"], "team": -1, "soldier_id": -1, "name": "", "data": {"home": "WLWWL", "away": "LLLLL", "home_streak": "L12", "away_streak": "W10"}},
		{"kind": &"history", "template": "timeline", "title": "HEAD TO HEAD", "lines": ["IND lead the series 12-9, and have won 4 straight"], "team": -1, "soldier_id": -1, "name": "",
			"data": {"home": "LOU", "away": "IND", "wins_home": 9, "wins_away": 12, "n": 21, "meetings": [{"year": 2030, "week": 12, "stage": "regular", "winner": "IND", "score": "2-1"}, {"year": 2029, "week": 3, "stage": "semifinal", "winner": "LOU", "score": "2-0"}, {"year": 2029, "week": 1, "stage": "regular", "winner": "IND", "score": "2-1"}, {"year": 2028, "week": 9, "stage": "quarterfinal", "winner": "LOU", "score": "2-1"}, {"year": 2028, "week": 2, "stage": "regular", "winner": "IND", "score": "2-0"}]}},
		{"kind": &"rivalry", "template": "gauge", "title": "RIVALRY", "lines": ["x"], "team": -1, "soldier_id": -1, "name": "", "data": {"title": "Battle of the Coastal Powerhouses and Friends", "intensity": 100.0, "series": "IND lead the series 12-9, and have won 4 straight"}},
		{"kind": &"venue", "template": "venue", "title": "THE VENUE", "lines": ["x"], "team": 0, "soldier_id": -1, "name": "", "data": {"venue": "The Longest Venue Name In The League", "surface": "concrete", "crowd": 9.9, "weather": "Inclement Snow"}},
		{"kind": &"lastseason", "template": "versus", "title": "LAST SEASON (2030)", "lines": ["x"], "team": -1, "soldier_id": -1, "name": "",
			"data": {"away": {"abbrev": "IND", "top": "14-2", "sub": "Lost in the Quarterfinals and a very long explanation of that"}, "home": {"abbrev": "LOU", "top": "3-13", "sub": "Missed the playoffs"}}},
		{"kind": &"projection", "template": "versus", "title": "PROJECTION", "lines": ["x", "A model estimate from team OVR, not a result"], "team": -1, "soldier_id": -1, "name": "",
			"data": {"projection": true, "away": {"abbrev": "IND", "top": "11-5", "sub": "OVR 78  (#12)"}, "home": {"abbrev": "LOU", "top": "8-8", "sub": "OVR 73  (#18)"}}},
		{"kind": &"awards", "template": "list", "title": "2030 AWARD WINNERS", "lines": ["x"], "team": -1, "soldier_id": -1, "name": "",
			"data": {"rows": [{"award": "Rookie of the Year", "id": star.id, "tag": "LONGESTCALLSIGN", "team": 0}, {"award": "Best Frontman", "id": star2.id, "tag": "ANOTHERLONG", "team": 1}, {"award": "All-League", "id": star.id, "tag": "SHORT", "team": 0}, {"award": "Season MVP", "id": star2.id, "tag": "X", "team": 1}]}},
	]


func _check_intro() -> void:
	var facts := IntroFacts.build(_season, _match)
	facts["cards"] = _long_cards()
	facts["matchup"]["rivalry"] = "Battle of the Coastal Powerhouses"
	facts["matchup"]["series"] = "IND lead the series 12-9, and have won 4 straight"
	facts["matchup"]["last_meeting"] = "IND won 2-1 in the 2030 Week 12"
	var h_star: Soldier = _match.home.starters()[0]
	var a_star: Soldier = _match.away.starters()[0]
	var long_stat := "9.99 K/D this season: 321 kills, 32 deaths in 20 matches and then some more words to wrap"
	facts["stars"] = [
		{"id": a_star.id, "team": 1, "tag": "ANOTHERLONGONE", "name": "Alexander Longestfirstnameinleague-Hyphenated", "role": "Right Flex Anchor", "reason": &"watch", "title": "PLAYER TO WATCH", "ovr": 99, "pot": "B/A", "dev": 4, "age": 19,
			"lines": [long_stat, "Last 3: 30 kills, 3 deaths, 12 assists", "495 career kills, 5 from 500 career kills", "Highest-rated starter on IND"]},
		{"id": h_star.id, "team": 0, "tag": "X", "name": "Al Li", "role": "Anchor", "reason": &"top", "title": "STAR OF THE NIGHT", "ovr": 61, "pot": "?", "dev": 1, "age": 35,
			"lines": ["Plays Anchor in the Balanced scheme", "Age 35, 61 OVR at his best role", "Final year of his contract"]},
	]
	var teams := [_match.home, _match.away]
	var it := BroadcastIntro.new()
	it.setup(facts, teams, [Color("#1669a4"), Color("#d97732")], _soldiers())
	var ba: Array = it._beat_at
	var B := BroadcastIntro.Beat
	var beats: Array = [["open", ba[B.OPEN] + 2.45], ["clash", ba[B.CLASH] + 2.0], ["matchup", ba[B.MATCHUP] + 3.0], ["home line-up", ba[B.HOME] + 3.0],
		["away line-up", ba[B.AWAY] + 3.0], ["finish bar", ba[B.FINISH] + BroadcastIntro.FINISH_S - 0.5]]
	for si in it.star_count():
		beats.append(["star %d early" % si, it.star_start(si) + 0.9])
		beats.append(["star %d" % si, it.star_start(si) + 2.9])
	for i in it._cards.size():
		beats.append(["card %s (%s)" % [it._cards[i]["kind"], it._cards[i]["template"]], it.card_start(i) + minf(it.card_duration(i) * 0.5, 2.0)])
	_run_beats("intro", it, beats)
	it.free()


func _check_victory() -> void:
	var engine := _match.live_engine()
	engine.record = false
	while engine.step():
		pass
	var r := engine.result()
	var v := BroadcastVictory.new()
	v.setup(r, engine, [Color("#1669a4"), Color("#d97732")])
	var ba := BroadcastVictory.BEAT_AT
	_run_beats("victory", v, [["final slam", 2.0], ["celebration", ba[1] + 2.0], ["mvp", ba[2] + 3.6], ["leaders", ba[3] + 2.4]])
	_match.set_live_result(r)
	v.free()


func _run_beats(kind: String, node: Control, beats: Array) -> void:
	for d in DISPLAYS:
		var canvas := canvas_for(d)
		node.size = canvas
		var safe := BroadcastSafe.present_rect(canvas)
		for b in beats:
			var rects: Array = node.call("measure", b[1])
			_check(not rects.is_empty(), "%s %s: has measurable elements" % [kind, b[0]])
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			var bad := 0
			for e in rects:
				var r: Rect2 = e["rect"]
				if r.size.x <= 0.0 or r.size.y <= 0.0:
					continue
				var p0 := BroadcastSafe.present_to_px(canvas, r.position)
				var p1 := BroadcastSafe.present_to_px(canvas, r.end)
				if p0.x < safe.position.x - EPS or p0.y < safe.position.y - EPS or p1.x > safe.end.x + EPS or p1.y > safe.end.y + EPS:
					bad += 1
					if bad <= 3:
						printerr("    outside the safe rect: %s %s %s at %s px (safe %s)" % [b[0], e["kind"], r, Rect2(p0, p1 - p0), safe])
				lo = Vector2(minf(lo.x, p0.x), minf(lo.y, p0.y))
				hi = Vector2(maxf(hi.x, p1.x), maxf(hi.y, p1.y))
			_check(bad == 0, "%s %s @ %s (canvas %s): all %d elements inside the 8%% safe rect (%d outside)" % [kind, b[0], d, canvas, rects.size(), bad])
			var centre := (lo + hi) * 0.5
			var safe_c := safe.get_center()
			# the celebration beat is a lower-third over the 3D scene: centred across, but sitting low by design
			var y_tol := safe.size.y * (0.5 if String(b[0]) == "celebration" else CENTRE_Y)
			_check(absf(centre.x - safe_c.x) <= safe.size.x * CENTRE_X and absf(centre.y - safe_c.y) <= y_tol,
				"%s %s @ %s: the group is centred in the safe rect (offset %s)" % [kind, b[0], d, (centre - safe_c).round()])


func _check_hud() -> void:
	for d in DISPLAYS:
		var canvas := canvas_for(d)
		var r := BroadcastSafe.hud_rect(canvas)
		_check(r.position.x >= canvas.x * BroadcastSafe.HUD_MARGIN - EPS and r.position.y >= canvas.y * BroadcastSafe.HUD_MARGIN - EPS \
			and r.end.x <= canvas.x * (1.0 - BroadcastSafe.HUD_MARGIN) + EPS and r.end.y <= canvas.y * (1.0 - BroadcastSafe.HUD_MARGIN) + EPS, "HUD rect keeps a 3%% margin at %s (%s)" % [d, r])
		_check(absf(r.get_center().x - canvas.x * 0.5) < 1.5 and absf(r.get_center().y - canvas.y * 0.5) < 1.5, "HUD rect is centred at %s" % d)


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
		printerr("  FAIL ", what)
