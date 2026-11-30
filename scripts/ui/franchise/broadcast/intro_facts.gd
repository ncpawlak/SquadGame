class_name IntroFacts
extends RefCounted
## Plain data for the pre-match broadcast intro (BroadcastIntro): who is playing, where, what is at stake and who to
## watch. Everything is read from real league state (standings, the stat ledger, head-to-head, rivalries, storylines,
## the record books, last season's snapshot and awards, soldiers' lines and the played box scores); nothing is invented.
## A card whose data is missing is not eligible, so with no season there are no cards at all. The one estimate, the
## preseason PROJECTION, is labelled as a model and only used when there is little current-season data.
##
## build(season, match) returns:
##   opening: {brand, when, phase, venue, title, weather}
##   teams:   [home, away] each {abbrev, name, nickname, record, table_rank, division, div_rank, seed, ovr, ovr_rank, streak, games}
##   matchup: {series, last_meeting, rivalry}
##   fives:   [home rows, away rows], rows {id, tag, role, ovr, note}
##   cards:   2 to 3 of {kind, template, title, lines, team (0 home / 1 away / -1 both), soldier_id, name, data, source}
##
## CARD POOL (kind | data source | eligible when | base weight | template in BroadcastIntro)
##   story      Storylines.active (its own title and status text)            | an active spotlight story names this match   | 9.0 | banner
##   stakes     Season.standings / playoff_seeds / playoff_field              | playoffs, division game, 3+ game streak, or the run-in | 4.0 (forced in the playoffs) | banner
##   rivalry    Rivalries.title / intensity + StatLedger series               | the pair is a rivalry                        | 5.0 | gauge
##   history    StatLedger.head_to_head (series, last 5 meetings)             | they have met                                | 4.0 (x2 early) | timeline
##   record     Records.player_seasons + Soldier.season_lines                 | a starter has 60% of a season record        | 6.0 | spotlight + meter
##   milestone  PlayerLegacy.MILESTONES + Soldier.career (kills, matches)     | a starter is within reach of a target        | 4.0 | spotlight + meter
##   watch      Soldier.season_lines + played box scores                      | 3+ games played (best K/D)                   | 5.0 (x0.2 early) | spotlight
##   form       StandingRow.last5 / streak                                    | both teams have played                       | 3.0 (x0.3 early) | form
##   tape       Soldier.group_rating averaged over the starters               | always                                       | 3.0 | tape
##   duel       Team.ovr_in_slot, same role on both sides                     | always                                       | 3.0 | duel
##   scheme     Scheme.edge_vs                                                | always                                       | 2.5 | versus
##   venue      ArenaMap venue/surface, Market.crowd_edge, Weather            | always (weather line only when wet or snowy) | 2.0 (x2 in bad weather) | venue
##   injury     Soldier.injury_weeks                                          | a top-10 player is injured                   | 2.5 | spotlight
##   prospect   Soldier.age / dev / potential                                 | a 23-or-younger 3+ star player on a roster   | 2.5 | spotlight + stars
##   contract   Soldier.contract.years                                        | a starter in the last year of his deal       | 2.0 | spotlight
##   lastseason SeasonSnapshot (record, seed, playoff result)                 | both clubs are in last season's table        | 4.0 (x2.5 early) | versus
##   awards     SeasonReview.awards / all_league                              | last season's award winners are on either roster | 4.0 (x2 early) | list
##   projection Team.team_ovr model over the regular schedule (a PROJECTION)  | fewer than 3 games played by either club  | 5.0 early only | versus
## Not built (the data is not there or would not be true): hometown hero, new faces (no acquisition log by season),
## franchise pedigree, roster fun fact, star returns.
##
## Selection: weighted sampling without replacement from the eligible cards, weights adjusted for early season, then
## multiplied by a freshness factor from `recent` (the last MEMORY intros this session: x0.1 if the kind was in the previous
## intro, x0.3 per earlier appearance). At least one team-specific card; playoff stakes always come first. Seeded from the
## match with a visual-only RNG, and cached per match so a match always shows the same intro.

const MAX_CARDS := 3
## Cards kept when the intro also plays both star spotlights.
const STAR_CARD_CAP := 2
const MEMORY := 8
## Lines on a star's spotlight.
const STAR_MAX_LINES := 4
const STAR_REASON_WATCH := &"watch"
const STAR_REASON_TOP := &"top"
const STAR_TITLES := {&"watch": "PLAYER TO WATCH", &"top": "STAR OF THE NIGHT"}
const KIND_WATCH := &"watch"
const KIND_RECORD := &"record"
const KIND_STAKES := &"stakes"
const KIND_STORY := &"story"
const KIND_MILESTONE := &"milestone"
const KIND_TAPE := &"tape"
const KIND_DUEL := &"duel"
const KIND_SCHEME := &"scheme"
const KIND_FORM := &"form"
const KIND_HISTORY := &"history"
const KIND_RIVALRY := &"rivalry"
const KIND_VENUE := &"venue"
const KIND_INJURY := &"injury"
const KIND_PROSPECT := &"prospect"
const KIND_CONTRACT := &"contract"
const KIND_LASTSEASON := &"lastseason"
const KIND_AWARDS := &"awards"
const KIND_PROJECTION := &"projection"
const WEIGHTS := {
	&"story": 9.0, &"stakes": 4.0, &"rivalry": 5.0, &"history": 4.0, &"record": 6.0, &"milestone": 4.0, &"watch": 3.5,
	&"form": 2.5, &"tape": 3.0, &"duel": 3.0, &"scheme": 2.5, &"venue": 2.0, &"injury": 2.5, &"prospect": 2.5, &"contract": 2.0,
	&"lastseason": 4.0, &"awards": 4.0, &"projection": 5.0}
## Season and career record stats looked at for the record watch.
const RECORD_STATS := ["kills", "assists", "damage", "headshots"]
## A player must have at least this share of a record, and be within MILESTONE_REACH of a milestone, to be news.
const RECORD_SHARE := 0.6
const MILESTONE_REACH := 25
const MILESTONE_GAMES_REACH := 3
const MIN_MATCHES_WATCH := 3
const EARLY_GAMES := 3
const SPOTLIGHT_STORIES := [&"revenge_game", &"derby_week", &"statement_game", &"must_win", &"milestone_chase", &"banner_night", &"rivalry_run"]

## Kinds of the last intros, newest first (each an Array of kinds). Session memory for the freshness penalty.
static var recent: Array = []
static var _cache := {}


static func reset_memory() -> void:
	recent = []
	_cache = {}


## `remember`: record the pick in the rotation memory and cache it per match (the viewer does; tests choose).
static func build(season: Season, m: ScheduledMatch, remember := false) -> Dictionary:
	var facts := {"opening": _opening(season, m), "teams": [], "matchup": {"series": "", "last_meeting": "", "rivalry": ""},
		"fives": [_five(season, m.home), _five(season, m.away)], "cards": [], "stars": []}
	var rows: Array = [null, null]
	if season != null:
		rows = _table_rows(season, [m.home, m.away])
	facts["teams"] = [_team(season, m.home, rows[0]), _team(season, m.away, rows[1])]
	if season != null:
		facts["matchup"] = _matchup(season, m)
		var key := _key(m)
		if remember and _cache.has(key):
			facts["cards"] = _cache[key]
		else:
			facts["cards"] = pick(candidates(season, m, facts), m, remember)
			if remember:
				_cache[key] = facts["cards"]
	facts["stars"] = stars(season, m)
	facts["cards"] = _fit_cards(facts["cards"], facts["stars"])
	return facts


## The star spotlight takes the time of a fact card: with two stars the intro keeps two cards, and a PLAYER TO WATCH card
## about a star the spotlight already shows is dropped first (never below two cards).
static func _fit_cards(cards: Array, star_list: Array) -> Array:
	var out: Array = cards.duplicate()
	var star_ids: Array = star_list.map(func(s): return s["id"])
	if out.size() > 2:
		var dup := -1
		for i in out.size():
			if out[i]["kind"] == KIND_WATCH and star_ids.has(out[i]["soldier_id"]):
				dup = i
		if dup >= 0 and _droppable(out, dup):
			out.remove_at(dup)
	var cap := STAR_CARD_CAP if star_list.size() >= 2 else MAX_CARDS
	while out.size() > cap:
		var drop := -1
		for i in range(out.size() - 1, -1, -1):
			if _droppable(out, i):
				drop = i
				break
		if drop < 0:
			break
		out.remove_at(drop)
	return out


## A card can go unless it is the leading playoff stakes or the only card about a particular team.
static func _droppable(cards: Array, i: int) -> bool:
	if i == 0 and cards[0]["kind"] == KIND_STAKES:
		return false
	var rest := cards.duplicate()
	rest.remove_at(i)
	return rest.any(func(c): return c["team"] >= 0) or not cards.any(func(c): return c["team"] >= 0)


static func _key(m: ScheduledMatch) -> String:
	return "%d|%d|%s|%s|%s" % [m.match_seed, m.week, m.home.abbrev, m.away.abbrev, m.stage]


# --- opening / teams / matchup / fives -----------------------------------------------------------

static func _opening(season: Season, m: ScheduledMatch) -> Dictionary:
	var when := ""
	var phase := ""
	if season != null:
		when = season.week_label(m.week).to_upper()
		phase = "REGULAR SEASON" if m.stage == Season.STAGE_REGULAR else "PLAYOFFS"
	var weather := m.weather()
	return {"brand": "PRO SQUAD LEAGUE", "when": when, "phase": phase, "venue": m.field().venue.to_upper(),
		"title": "%s AT %s" % [m.away.name.to_upper(), m.home.name.to_upper()],
		"weather": "" if weather.is_clear() else weather.label().to_upper()}


static func _table_rows(season: Season, teams: Array) -> Array:
	var out: Array = [null, null]
	for r in season.standings():
		for i in 2:
			if r.team == teams[i]:
				out[i] = r
	return out


static func ovr_rank(season: Season, t: Team) -> int:
	var ahead := 0
	for o: Team in season.league.teams:
		if o.team_ovr() > t.team_ovr():
			ahead += 1
	return ahead + 1


static func _team(season: Season, t: Team, row) -> Dictionary:
	var d := {"abbrev": t.abbrev, "name": t.name, "nickname": t.nickname, "record": "", "table_rank": 0, "division": t.division,
		"div_rank": 0, "seed": 0, "ovr": t.team_ovr(), "ovr_rank": 0, "streak": "", "games": 0, "last5": ""}
	if season == null:
		return d
	d["ovr_rank"] = ovr_rank(season, t)
	if row != null:
		d["record"] = "%d-%d" % [row.wins, row.losses]
		d["table_rank"] = row.rank
		d["streak"] = String(row.streak)
		d["last5"] = String(row.last5)
		d["games"] = row.wins + row.losses
		if t.division != "":
			var n := 0
			for r in season.division_standings(t.division):
				n += 1
				if r.team == t:
					d["div_rank"] = n
	d["seed"] = int(season.playoff_seeds.get(t, 0))
	return d


static func _matchup(season: Season, m: ScheduledMatch) -> Dictionary:
	var series := ""
	var last := ""
	if not season.ledger.head_to_head_of(m.home, m.away).is_empty():
		series = season.ledger.series_text(m.home, m.away)
		last = season.ledger.last_meeting_text(m.home, m.away)
	return {"series": series, "last_meeting": last, "rivalry": season.rivalries.title(m.home, m.away)}


static func _five(season: Season, t: Team) -> Array:
	var out: Array = []
	for sid in t.scheme.slot_ids():
		var so: Soldier = t.lineup.get(sid)
		if so == null:
			continue
		out.append({"id": so.id, "tag": so.tag(), "role": t.scheme.label_for_slot(sid), "ovr": t.ovr_in_slot(so, sid), "note": _note(season, so)})
	return out


## One short tag: this season's kills per death once he has played a few matches; "" otherwise.
static func _note(season: Season, so: Soldier) -> String:
	if season == null:
		return ""
	var line: Dictionary = so.season_lines.get(season.year, {})
	if int(line.get("matches", 0)) < MIN_MATCHES_WATCH:
		return ""
	return "%.2f K/D" % (float(line["kills"]) / maxf(1.0, float(line["deaths"])))


# --- selection ----------------------------------------------------------------------------------------

## All eligible cards for this match, each with a "weight" (before freshness).
static func candidates(season: Season, m: ScheduledMatch, facts: Dictionary) -> Array:
	var games := mini(int(facts["teams"][0]["games"]), int(facts["teams"][1]["games"]))
	var early := games < EARLY_GAMES
	var all: Array = [
		_story(season, m), _stakes(season, m, facts), _rivalry(season, m, facts), _history(season, m), _record_watch(season, m),
		_milestone(season, m), _player_to_watch(season, m), _form(season, m, facts), _tape(m), _duel(season, m), _scheme(m),
		_venue(m), _injury(m), _prospect(m), _contract_year(season, m), _last_season(season, m), _awards(season, m)]
	if early:
		all.append(_projection(season, m, facts))
	var out: Array = []
	for c: Dictionary in all:
		if c.is_empty():
			continue
		var w: float = WEIGHTS[c["kind"]]
		match c["kind"]:
			KIND_WATCH, KIND_FORM:
				w *= 0.2 if early else 1.0
			KIND_HISTORY, KIND_AWARDS:
				w *= 2.0 if early else 1.0
			KIND_LASTSEASON:
				w *= 2.5 if early else 0.5
			KIND_VENUE:
				w *= 2.0 if not m.weather().is_clear() else 1.0
			KIND_STAKES:
				w *= 3.0 if m.stage != Season.STAGE_REGULAR else 1.0
		c["weight"] = w
		out.append(c)
	return out


## 2 to 3 cards by weighted sampling with the freshness penalty, seeded from the match (visual RNG only).
static func pick(cands: Array, m: ScheduledMatch, remember: bool) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_key(m))
	var n := mini(3 if rng.randf() < 0.6 else 2, cands.size())
	# a kind shown in the previous intro is left out whenever enough other kinds are eligible (never back to back)
	var prev: Array = recent[0] if not recent.is_empty() else []
	var pool: Array = cands.filter(func(c): return not prev.has(c["kind"]) or (m.stage != Season.STAGE_REGULAR and c["kind"] == KIND_STAKES))
	if pool.size() < n:
		pool = cands.duplicate()
	var picks: Array = []
	# knockout stakes always lead
	if m.stage != Season.STAGE_REGULAR:
		for c in pool:
			if c["kind"] == KIND_STAKES:
				picks.append(c)
				pool.erase(c)
				break
	while picks.size() < n and not pool.is_empty():
		var total := 0.0
		var ws: Array = []
		for c in pool:
			var w := float(c["weight"]) * _freshness(c["kind"])
			ws.append(w)
			total += w
		var roll := rng.randf() * total
		var idx := 0
		for i in ws.size():
			roll -= ws[i]
			if roll <= 0.0:
				idx = i
				break
			idx = i
		picks.append(pool[idx])
		pool.remove_at(idx)
	# at least one card about a particular team
	if not picks.is_empty() and picks.all(func(c): return c["team"] < 0):
		var best_i := -1
		var best_w := 0.0
		for i in pool.size():
			var w2 := float(pool[i]["weight"]) * _freshness(pool[i]["kind"])
			if pool[i]["team"] >= 0 and w2 > best_w:
				best_w = w2
				best_i = i
		if best_i >= 0:
			picks[picks.size() - 1] = pool[best_i]
	if remember:
		recent.push_front(picks.map(func(c): return c["kind"]))
		if recent.size() > MEMORY:
			recent.resize(MEMORY)
	return picks


static func _freshness(kind: StringName) -> float:
	var f := 1.0
	for i in recent.size():
		if (recent[i] as Array).has(kind):
			f *= 0.1 if i == 0 else 0.3
	return f


static func _card(kind: StringName, template: String, title: String, lines: Array, team := -1, soldier_id := -1, name := "", data := {}, source := "") -> Dictionary:
	return {"kind": kind, "template": template, "title": title, "lines": lines, "team": team, "soldier_id": soldier_id, "name": name, "data": data, "source": source}


# --- current-season cards ----------------------------------------------------------------------------

## A starter's played box lines this season, in order (regular season and playoffs).
static func recent_lines(season: Season, so: Soldier, team: Team, count: int) -> Array:
	var played: Array = []
	for mm in season.regular_matches():
		if mm.is_played() and mm.involves(team):
			played.append(mm)
	for mm in season.playoff_matches:
		if mm.is_played() and mm.involves(team):
			played.append(mm)
	var lines: Array = []
	for mm: ScheduledMatch in played:
		var b: Dictionary = mm.result.box.get(so.id, {})
		if not b.is_empty():
			lines.append(b)
	return lines.slice(maxi(0, lines.size() - count))


static func _player_to_watch(season: Season, m: ScheduledMatch) -> Dictionary:
	var best: Soldier = null
	var best_team := -1
	var best_kd := -1.0
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		for so: Soldier in t.starters():
			var line: Dictionary = so.season_lines.get(season.year, {})
			if int(line.get("matches", 0)) < MIN_MATCHES_WATCH:
				continue
			var kd := float(line["kills"]) / maxf(1.0, float(line["deaths"]))
			if kd > best_kd:
				best_kd = kd
				best = so
				best_team = ti
	if best == null:
		return {}
	var line: Dictionary = best.season_lines[season.year]
	var lines: Array = [
		"%.2f K/D this season" % best_kd,
		"%d kills, %d deaths in %d matches" % [line["kills"], line["deaths"], line["matches"]]]
	var team: Team = m.home if best_team == 0 else m.away
	var recent_l := recent_lines(season, best, team, 3)
	if not recent_l.is_empty():
		var k := 0
		var d := 0
		var a := 0
		for b in recent_l:
			k += int(b["kills"])
			d += int(b["deaths"])
			a += int(b["assists"])
		lines.append("Last %d: %d kills, %d deaths, %d assists" % [recent_l.size(), k, d, a])
	return _card(KIND_WATCH, "spotlight", "PLAYER TO WATCH", lines, best_team, best.id, best.tag(), {}, "Soldier.season_lines + played box scores")


static func _record_watch(season: Season, m: ScheduledMatch) -> Dictionary:
	var best := {}
	var best_ratio := 0.0
	var year := season.year
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		for so: Soldier in t.starters():
			var line: Dictionary = so.season_lines.get(year, {})
			if line.is_empty():
				continue
			for stat: Dictionary in StatRegistry.PLAYER:
				if stat["id"] not in RECORD_STATS:
					continue
				var cur := float(line.get(stat["id"], 0))
				var seasons := Records.player_seasons(season, stat)
				if seasons.is_empty() or cur <= 0.0:
					continue
				var rec: Dictionary = seasons[0]
				var rv := float(rec["value"])
				if cur < rv and cur >= rv * RECORD_SHARE and cur / rv > best_ratio:
					best_ratio = cur / rv
					best = _card(KIND_RECORD, "spotlight", "RECORD WATCH",
						["%d %s so far this season" % [int(cur), String(stat["label"]).to_lower()],
							"Season record: %d, %s (%d)" % [int(rv), Records.holder_name(rec), int(rec["year"])],
							"%d more to break it" % (int(rv) - int(cur) + 1)],
						ti, so.id, so.tag(), {"have": int(cur), "goal": int(rv)}, "Records.player_seasons + Soldier.season_lines")
					best["stat"] = stat["id"]
					best["have"] = int(cur)
					best["record"] = int(rv)
					best["need"] = int(rv) - int(cur) + 1
	return best


## A starter a few kills or games short of a PlayerLegacy milestone (career totals).
static func _milestone(season: Season, m: ScheduledMatch) -> Dictionary:
	var best := {}
	var best_ratio := 0.0
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		for so: Soldier in t.starters():
			for ms: Dictionary in PlayerLegacy.MILESTONES:
				var kind: StringName = ms["kind"]
				if kind != &"kills" and kind != &"matches":
					continue
				var have := int(so.career.get(String(kind), 0))
				var target := int(ms["target"])
				var away := target - have
				var reach := MILESTONE_REACH if kind == &"kills" else MILESTONE_GAMES_REACH
				if away > 0 and away <= reach and target >= 30 and 1.0 - float(away) / float(target) > best_ratio:
					best_ratio = 1.0 - float(away) / float(target)
					var noun := "career kills" if kind == &"kills" else "career games"
					best = _card(KIND_MILESTONE, "spotlight", "MILESTONE WATCH",
						["%d %s" % [have, noun], "%d from %s" % [away, String(ms["name"])]], ti, so.id, so.tag(),
						{"have": have, "goal": target}, "PlayerLegacy.MILESTONES + Soldier.career")
					best["stat"] = String(kind)
					best["have"] = have
					best["record"] = target
					best["need"] = away
	return best


static func _stakes(season: Season, m: ScheduledMatch, facts: Dictionary) -> Dictionary:
	var home: Dictionary = facts["teams"][0]
	var away: Dictionary = facts["teams"][1]
	var lines: Array = []
	var title := "WHAT'S AT STAKE"
	if m.stage != Season.STAGE_REGULAR:
		var label := season.week_label(m.week).to_upper()
		if season.total_weeks() == m.week:
			lines.append("%s: the title is on the line" % label)
		else:
			lines.append("%s: lose and the season is over" % label)
		if int(home["seed"]) > 0 and int(away["seed"]) > 0:
			lines.append("#%d seed %s  vs  #%d seed %s" % [away["seed"], away["abbrev"], home["seed"], home["abbrev"]])
		title = "PLAYOFF STAKES"
	else:
		if home["division"] != "" and home["division"] == away["division"] and int(home["div_rank"]) > 0 and int(home["games"]) > 0:
			lines.append("%s division game: %s are #%d in the division, %s #%d" % [home["division"], home["abbrev"], home["div_rank"], away["abbrev"], away["div_rank"]])
		for t in [home, away]:
			var st: String = t["streak"]
			if st.length() > 1 and int(st.substr(1)) >= 3:
				lines.append("%s on a %s streak: %s" % [t["abbrev"], "winning" if st[0] == "W" else "losing", st])
		if season.week >= season.regular_weeks - 3:
			var field := season.playoff_field()
			for t in [home, away]:
				var team := season.league.team_by_abbrev(t["abbrev"])
				var idx := field.find(team)
				lines.append("%s: %s the current playoff field%s" % [t["abbrev"], "in" if idx >= 0 else "outside", " (#%d seed)" % (idx + 1) if idx >= 0 else ""])
	if lines.is_empty():
		return {}
	return _card(KIND_STAKES, "banner", title, lines, -1, -1, "", {}, "Season.standings / playoff_seeds / playoff_field")


static func _story(season: Season, m: ScheduledMatch) -> Dictionary:
	for st: Dictionary in season.storylines.active:
		if st["kind"] not in SPOTLIGHT_STORIES:
			continue
		var rival := String(st.get("rival", ""))
		var mine := String(st.get("team", ""))
		var abbrevs: Array = [m.home.abbrev, m.away.abbrev]
		if rival == "" or not (rival in abbrevs and mine in abbrevs):
			continue
		var c := _card(KIND_STORY, "banner", "STORYLINE", [String(st["title"]), season.storylines.status_line(st, season)],
			0 if mine == m.home.abbrev else 1, int(st.get("soldier", -1)), "", {}, "Storylines.active")
		c["story_id"] = st["id"]
		return c
	return {}


static func _form(season: Season, m: ScheduledMatch, facts: Dictionary) -> Dictionary:
	var h: Dictionary = facts["teams"][0]
	var a: Dictionary = facts["teams"][1]
	if int(h["games"]) < 1 or int(a["games"]) < 1:
		return {}
	var lines: Array = []
	for d in [a, h]:
		lines.append("%s  %s   streak %s" % [d["abbrev"], d["last5"], d["streak"]])
	return _card(KIND_FORM, "form", "RECENT FORM", lines, -1, -1, "", {"home": h["last5"], "away": a["last5"], "home_streak": h["streak"], "away_streak": a["streak"]}, "StandingRow.last5 / streak")


# --- structural cards (always true) ------------------------------------------------------------------

static func _tape(m: ScheduledMatch) -> Dictionary:
	var rows: Array = []
	var biggest := {"gap": 0, "label": "", "team": -1}
	for g in Stats.UPGRADABLE_GROUPS:
		var hv := _team_group(m.home, g)
		var av := _team_group(m.away, g)
		rows.append({"label": String(Stats.GROUP_LABELS[g]).to_upper(), "home": hv, "away": av})
		if absi(hv - av) > int(biggest["gap"]):
			biggest = {"gap": absi(hv - av), "label": String(Stats.GROUP_LABELS[g]), "team": 0 if hv > av else 1}
	var lines: Array = ["Starters' average group ratings"]
	if int(biggest["gap"]) > 0:
		var lead: Team = m.home if biggest["team"] == 0 else m.away
		lines.append("Biggest edge: %s by %d in %s" % [lead.abbrev, biggest["gap"], String(biggest["label"]).to_lower()])
	return _card(KIND_TAPE, "tape", "TALE OF THE TAPE", lines, -1, -1, "", {"rows": rows}, "Soldier.group_rating over Team.starters")


static func _team_group(t: Team, g: StringName) -> int:
	var sum := 0
	var n := 0
	for so: Soldier in t.starters():
		sum += so.group_rating(g)
		n += 1
	return roundi(float(sum) / maxf(1.0, float(n)))


static func _duel(season: Season, m: ScheduledMatch) -> Dictionary:
	var best := {}
	var best_score := -1
	for hs in m.home.scheme.slot_ids():
		var hso: Soldier = m.home.lineup.get(hs)
		for as_id in m.away.scheme.slot_ids():
			if m.away.scheme.label_for_slot(as_id) != m.home.scheme.label_for_slot(hs):
				continue
			var aso: Soldier = m.away.lineup.get(as_id)
			if hso == null or aso == null:
				continue
			var ho := m.home.ovr_in_slot(hso, hs)
			var ao := m.away.ovr_in_slot(aso, as_id)
			if ho + ao > best_score:
				best_score = ho + ao
				best = {"role": m.home.scheme.label_for_slot(hs), "home": {"id": hso.id, "tag": hso.tag(), "ovr": ho, "note": _note(season, hso)},
					"away": {"id": aso.id, "tag": aso.tag(), "ovr": ao, "note": _note(season, aso)}}
	if best.is_empty():
		return {}
	var lines: Array = ["%s: %s (%d) vs %s (%d)" % [String(best["role"]).to_upper(), best["away"]["tag"], best["away"]["ovr"], best["home"]["tag"], best["home"]["ovr"]]]
	var c := _card(KIND_DUEL, "duel", "POSITION DUEL", lines, -1, int(best["home"]["id"]), "", best, "Team.ovr_in_slot, same role on both sides")
	c["away_id"] = best["away"]["id"]
	return c


static func _scheme(m: ScheduledMatch) -> Dictionary:
	var edge := m.home.scheme.edge_vs(m.away.scheme)
	var line := "Neither scheme has an accuracy edge"
	if edge > 0.0:
		line = "%s's scheme holds a %.1f%% accuracy edge" % [m.home.abbrev, edge * 100.0]
	elif edge < 0.0:
		line = "%s's scheme holds a %.1f%% accuracy edge" % [m.away.abbrev, -edge * 100.0]
	return _card(KIND_SCHEME, "versus", "SCHEME MATCHUP", [line], -1, -1, "",
		{"away": {"abbrev": m.away.abbrev, "top": m.away.scheme.display_name, "sub": m.away.scheme.blurb()},
			"home": {"abbrev": m.home.abbrev, "top": m.home.scheme.display_name, "sub": m.home.scheme.blurb()}, "edge": edge}, "Scheme.edge_vs")


static func _venue(m: ScheduledMatch) -> Dictionary:
	var f := m.field()
	var w := m.weather()
	var crowd := Market.crowd_edge(m.home)
	var lines: Array = [f.venue, "Surface: %s" % f.surface]
	if crowd > 0.0:
		lines.append("Home crowd worth +%.1f rating points to %s" % [crowd, m.home.abbrev])
	if not w.is_clear():
		lines.append("Forecast: %s" % w.label())
	return _card(KIND_VENUE, "venue", "THE VENUE", lines, 0, -1, "", {"venue": f.venue, "surface": f.surface, "crowd": crowd, "weather": "" if w.is_clear() else w.label()}, "ArenaMap + Market.crowd_edge + Weather")


static func _rivalry(season: Season, m: ScheduledMatch, facts: Dictionary) -> Dictionary:
	var title := season.rivalries.title(m.home, m.away)
	if title == "":
		return {}
	var inten := season.rivalries.intensity(m.home, m.away)
	var lines: Array = [title, "Rivalry intensity %d / 100" % int(inten)]
	var series: String = facts["matchup"]["series"]
	if series != "":
		lines.append(series)
	return _card(KIND_RIVALRY, "gauge", "RIVALRY", lines, -1, -1, "", {"title": title, "intensity": inten, "series": series}, "Rivalries.title / intensity + StatLedger")


static func _history(season: Season, m: ScheduledMatch) -> Dictionary:
	var rec := season.ledger.head_to_head_of(m.home, m.away)
	if rec.is_empty():
		return {}
	var meetings: Array = rec["meetings"]
	var rows: Array = []
	for i in range(meetings.size() - 1, -1, -1):
		if rows.size() >= 5:
			break
		var e: Dictionary = meetings[i]
		rows.append({"year": int(e["year"]), "week": int(e["week"]), "stage": String(e["stage"]), "winner": String(e["winner"]), "score": String(e["score"])})
	var lines: Array = [season.ledger.series_text(m.home, m.away)]
	var last := season.ledger.last_meeting_text(m.home, m.away)
	if last != "":
		lines.append(last)
	return _card(KIND_HISTORY, "timeline", "HEAD TO HEAD", lines, -1, -1, "",
		{"meetings": rows, "home": m.home.abbrev, "away": m.away.abbrev, "wins_home": int(rec["w"].get(m.home.abbrev, 0)), "wins_away": int(rec["w"].get(m.away.abbrev, 0)), "n": int(rec["n"])},
		"StatLedger.head_to_head")


## The most valuable injured player (top 10 of a roster by OVR).
static func _injury(m: ScheduledMatch) -> Dictionary:
	var best: Soldier = null
	var best_team := -1
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		var ranked: Array = t.roster.duplicate()
		ranked.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
		for so: Soldier in ranked.slice(0, 10):
			if so.injury_weeks > 0 and (best == null or so.best_ovr() > best.best_ovr()):
				best = so
				best_team = ti
	if best == null:
		return {}
	var what := best.injury_name if best.injury_name != "" else "injury"
	return _card(KIND_INJURY, "spotlight", "INJURY REPORT",
		["Out: %s" % what, "%d more %s" % [best.injury_weeks, "week" if best.injury_weeks == 1 else "weeks"], "%d OVR" % best.best_ovr()],
		best_team, best.id, best.tag(), {"injury": true}, "Soldier.injury_weeks")


static func _prospect(m: ScheduledMatch) -> Dictionary:
	var best: Soldier = null
	var best_team := -1
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		for so: Soldier in t.roster:
			if so.age <= 23 and so.dev >= 3 and (best == null or so.potential_ovr() > best.potential_ovr()):
				best = so
				best_team = ti
	if best == null:
		return {}
	return _card(KIND_PROSPECT, "spotlight", "PROSPECT TO WATCH",
		["Age %d  -  OVR %d" % [best.age, best.best_ovr()], "Potential: %s" % best.potential_text()],
		best_team, best.id, best.tag(), {"stars": best.dev}, "Soldier.age / dev / potential")


static func _contract_year(season: Season, m: ScheduledMatch) -> Dictionary:
	var best: Soldier = null
	var best_team := -1
	for ti in 2:
		var t: Team = m.home if ti == 0 else m.away
		for so: Soldier in t.starters():
			if so.contract != null and so.contract.years <= 1 and (best == null or so.best_ovr() > best.best_ovr()):
				best = so
				best_team = ti
	if best == null:
		return {}
	var lines: Array = ["Final year of his contract", "%d OVR" % best.best_ovr()]
	var line: Dictionary = best.season_lines.get(season.year, {})
	if int(line.get("matches", 0)) >= MIN_MATCHES_WATCH:
		lines.append("%d kills, %d deaths this season" % [line["kills"], line["deaths"]])
	return _card(KIND_CONTRACT, "spotlight", "CONTRACT YEAR", lines, best_team, best.id, best.tag(), {}, "Soldier.contract.years")


# --- last season and the preseason projection ------------------------------------------------------------

static func _last_snapshot(season: Season) -> SeasonSnapshot:
	for i in range(season.history.size() - 1, -1, -1):
		var s: SeasonSnapshot = season.history[i]
		if s.year == season.year - 1:
			return s
	return null


## "Champions" / "Runner-up" / "Lost in <round>" / "Missed the playoffs" for a club in a finished season.
static func last_result(snap: SeasonSnapshot, t: Team) -> String:
	if snap.champion == t:
		return "Champions"
	if snap.runner_up == t:
		return "Runner-up"
	var seed_n := 0
	for row in snap.standings:
		if row["team"] == t:
			seed_n = int(row["seed"])
	if seed_n == 0:
		return "Missed the playoffs"
	for b in snap.bracket:
		if b["winner"] != t and (b["home"] == t or b["away"] == t):
			return "Lost in the %s" % String(b["round"])
	return "Made the playoffs"


static func _last_season(season: Season, m: ScheduledMatch) -> Dictionary:
	var snap := _last_snapshot(season)
	if snap == null:
		return {}
	var rows: Array = []
	for t: Team in [m.away, m.home]:
		var rec := ""
		for row in snap.standings:
			if row["team"] == t:
				rec = "%d-%d" % [row["wins"], row["losses"]]
		if rec == "":
			return {}
		rows.append({"abbrev": t.abbrev, "top": rec, "sub": last_result(snap, t)})
	return _card(KIND_LASTSEASON, "versus", "LAST SEASON (%d)" % snap.year, ["%s %s: %s" % [rows[0]["abbrev"], rows[0]["top"], rows[0]["sub"]], "%s %s: %s" % [rows[1]["abbrev"], rows[1]["top"], rows[1]["sub"]]],
		-1, -1, "", {"away": rows[0], "home": rows[1]}, "SeasonSnapshot.standings / bracket")


static func _awards(season: Season, m: ScheduledMatch) -> Dictionary:
	var review: SeasonReview = null
	for i in range(season.review_history.size() - 1, -1, -1):
		var r: SeasonReview = season.review_history[i]
		if r.year == season.year - 1:
			review = r
			break
	if review == null:
		return {}
	var rows: Array = []
	for a in review.awards:
		var so: Soldier = a["soldier"]
		var ti := 0 if so in m.home.roster else (1 if so in m.away.roster else -1)
		if ti >= 0:
			rows.append({"award": String(a["award"]), "id": so.id, "tag": so.tag(), "team": ti})
	for a in review.all_league:
		var so2: Soldier = a["soldier"]
		var ti2 := 0 if so2 in m.home.roster else (1 if so2 in m.away.roster else -1)
		if ti2 >= 0 and rows.size() < 6:
			rows.append({"award": "All-League", "id": so2.id, "tag": so2.tag(), "team": ti2})
	if rows.is_empty():
		return {}
	rows = rows.slice(0, 4)
	var lines: Array = []
	for r in rows:
		lines.append("%s: %s" % [r["award"], r["tag"]])
	return _card(KIND_AWARDS, "list", "%d AWARD WINNERS" % (season.year - 1), lines, -1, -1, "", {"rows": rows}, "SeasonReview.awards / all_league")


## Preseason model: expected wins from team OVR over the regular schedule. A PROJECTION, not a fact.
static func projected_wins(season: Season, t: Team) -> float:
	var wins := 0.0
	for mm in season.regular_matches():
		if not mm.involves(t):
			continue
		var opp: Team = mm.opponent_of(t)
		wins += 1.0 / (1.0 + pow(10.0, -float(t.team_ovr() - opp.team_ovr()) / 20.0))
	return wins


static func _projection(season: Season, m: ScheduledMatch, facts: Dictionary) -> Dictionary:
	var rows: Array = []
	for t: Team in [m.away, m.home]:
		var games := 0
		for mm in season.regular_matches():
			if mm.involves(t):
				games += 1
		if games == 0:
			return {}
		var w := roundi(projected_wins(season, t))
		rows.append({"abbrev": t.abbrev, "top": "%d-%d" % [w, games - w], "sub": "OVR %d  (#%d)" % [t.team_ovr(), ovr_rank(season, t)]})
	return _card(KIND_PROJECTION, "versus", "PROJECTION", ["%s %s   vs   %s %s" % [rows[0]["abbrev"], rows[0]["top"], rows[1]["abbrev"], rows[1]["top"]], "A model estimate from team OVR, not a result"],
		-1, -1, "", {"away": rows[0], "home": rows[1], "projection": true}, "Team.team_ovr model over Season.regular_matches")


# --- star spotlight -------------------------------------------------------------------------------------

## The stars of the intro's spotlight beat, in playing order: the away star first, the home star last (one per team that
## has a player). The PLAYER TO WATCH (best season K/D of either lineup, see _player_to_watch) is his team's star and
## carries that tag; every other star is the highest-rated starter of his club ("STAR OF THE NIGHT"). Rows:
##   {id, team (0 home / 1 away), tag, name, role, reason, title, ovr, pot, dev, age, lines (3 to 4), source}
## Every line is read from the data (season line, last games, record or milestone chase, last season, contract year,
## rating rank, role); a club with no season data yet gets last season's line and its ratings instead.
static func stars(season: Season, m: ScheduledMatch) -> Array:
	var ptw := {}
	var rec := {}
	var mile := {}
	if season != null:
		ptw = _player_to_watch(season, m)
		rec = _record_watch(season, m)
		mile = _milestone(season, m)
	var out: Array = []
	for ti in [1, 0]:
		var t: Team = m.home if ti == 0 else m.away
		var so: Soldier = null
		var reason := STAR_REASON_TOP
		if not ptw.is_empty() and int(ptw["team"]) == ti:
			for s: Soldier in t.starters():
				if s.id == int(ptw["soldier_id"]):
					so = s
					reason = STAR_REASON_WATCH
		if so == null:
			so = top_rated(t)
		if so == null:
			continue
		var slot := t.slot_of(so)
		var line_rec: Dictionary = rec if not rec.is_empty() and int(rec["soldier_id"]) == so.id else {}
		var line_ms: Dictionary = mile if not mile.is_empty() and int(mile["soldier_id"]) == so.id else {}
		out.append({"id": so.id, "team": ti, "tag": so.tag(), "name": so.full_name(), "role": t.scheme.label_for_slot(slot) if slot != &"" else "",
			"reason": reason, "title": STAR_TITLES[reason], "ovr": t.ovr_in_slot(so, slot) if slot != &"" else so.best_ovr(),
			"pot": so.potential_text(), "dev": so.dev, "age": so.age,
			"lines": _star_lines(season, so, t, slot, line_rec, line_ms), "source": "Soldier.season_lines + box scores + Records / PlayerLegacy + Team.lineup"})
	return out


## The highest-rated starter of a club (OVR in his slot; ties go to the better best-role OVR, then the lower id), or the best
## player on the roster when no lineup is set. null for an empty roster.
static func top_rated(t: Team) -> Soldier:
	var best: Soldier = null
	var best_key := Vector3i(-1, -1, 0)
	var pool: Array = t.starters()
	if pool.is_empty():
		pool = t.roster
	for so: Soldier in pool:
		var slot := t.slot_of(so)
		var key := Vector3i(t.ovr_in_slot(so, slot) if slot != &"" else so.best_ovr(), so.best_ovr(), -so.id)
		if best == null or key > best_key:
			best = so
			best_key = key
	return best


static func _stat_label(id: String) -> String:
	for stat: Dictionary in StatRegistry.PLAYER:
		if stat["id"] == id:
			return String(stat["label"]).to_lower()
	return id


static func _kd_text(line: Dictionary) -> String:
	return "%.2f" % (float(line["kills"]) / maxf(1.0, float(line["deaths"])))


static func _star_lines(season: Season, so: Soldier, t: Team, slot: StringName, rec: Dictionary, mile: Dictionary) -> Array:
	var lines: Array = []
	var cur: Dictionary = {}
	var prev: Dictionary = {}
	if season != null:
		cur = so.season_lines.get(season.year, {})
		prev = so.season_lines.get(season.year - 1, {})
	var n := int(cur.get("matches", 0))
	if n >= 1:
		lines.append("%s K/D this season: %d kills, %d deaths in %d %s" % [_kd_text(cur), cur["kills"], cur["deaths"], n, "match" if n == 1 else "matches"])
		var recent_l := recent_lines(season, so, t, 3)
		if not recent_l.is_empty():
			var k := 0
			var d := 0
			var a := 0
			for b in recent_l:
				k += int(b["kills"])
				d += int(b["deaths"])
				a += int(b["assists"])
			lines.append("Last %d: %d kills, %d deaths, %d assists" % [recent_l.size(), k, d, a])
	if not rec.is_empty():
		lines.append("%d more %s to break the season record (%d)" % [rec["need"], _stat_label(String(rec["stat"])), rec["record"]])
	elif not mile.is_empty():
		lines.append("%s, %s" % [mile["lines"][0], mile["lines"][1]])
	if n < 1 and int(prev.get("matches", 0)) >= 1:
		lines.append("Last season: %s K/D, %d kills in %d matches" % [_kd_text(prev), prev["kills"], prev["matches"]])
	if so.contract != null and so.contract.years <= 1:
		lines.append("Final year of his contract")
	if slot != &"":
		var ahead := 0
		for o: Soldier in t.starters():
			if t.ovr_in_slot(o, t.slot_of(o)) > t.ovr_in_slot(so, slot):
				ahead += 1
		lines.append("Highest-rated starter on %s" % t.abbrev if ahead == 0 else "#%d-rated starter on %s" % [ahead + 1, t.abbrev])
		lines.append("Plays %s in the %s scheme" % [t.scheme.label_for_slot(slot), t.scheme.display_name])
	lines.append("Age %d, %d OVR at his best role" % [so.age, so.best_ovr()])
	return lines.slice(0, STAR_MAX_LINES)
