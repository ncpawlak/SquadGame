class_name Scrimmage
extends RefCounted
## Offseason scrimmage: the user's whole org (roster + Green Team) split into two fives that play one full match.
## Nothing here touches the league: both sides are ephemeral Teams that borrow the user's Soldier objects, the match is a
## ScheduledMatch with stage &"scrimmage" (fatigue-free, clear weather, no crowd, no warm-up) and it is never added to the
## schedule. See docs/training-camp-rebuild/PLAN.md part B.

const BLUE_ABBREV := "BLU"
const RED_ABBREV := "RED"
const BLUE_COLOR := Color("#3b82f6")
const RED_COLOR := Color("#ef4444")
const SIDE := 5


## Org soldiers who can play: healthy ones, best first.
static func healthy_pool(user: Team) -> Array[Soldier]:
	var out: Array[Soldier] = []
	for s in user.org():
		if not s.is_injured():
			out.append(s)
	out.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr() if a.best_ovr() != b.best_ovr() else a.id < b.id)
	return out


## "" when the scrimmage can be played, otherwise why not.
static func block_reason(user: Team) -> String:
	var n := healthy_pool(user).size()
	if n < SIDE * 2:
		return "You need %d healthy players for a scrimmage (you have %d)." % [SIDE * 2, n]
	return ""


## Quick-sim / "Balance teams": the ten best healthy players snake-drafted into two fives by OVR. Returns [blue, red].
static func balanced_split(user: Team) -> Array:
	var pool := healthy_pool(user)
	var blue: Array[Soldier] = []
	var red: Array[Soldier] = []
	for i in mini(pool.size(), SIDE * 2):
		# Snake order: B R R B B R R B B R
		if (i % 4 == 0) or (i % 4 == 3):
			blue.append(pool[i])
		else:
			red.append(pool[i])
	return [blue, red]


## An ephemeral side: the five soldiers in the user's scheme, best lineup for it. The soldiers are shared, never copied.
static func build_team(user: Team, soldiers: Array, team_name: String, abbrev: String, color: Color, team_id: int) -> Team:
	var t := Team.new()
	t.id = team_id
	t.name = team_name
	t.abbrev = abbrev
	t.nickname = team_name
	t.color = color
	t.color2 = Color.WHITE
	t.scheme = user.scheme
	t.facility_levels = user.facility_levels.duplicate()
	for s in soldiers:
		t.roster.append(s)
	t.auto_lineup()
	return t


## The scrimmage fixture for two fives. `field_abbrev` is the user's club (its home field).
static func make_match(user: Team, blue: Array, red: Array, match_seed: int) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.stage = &"scrimmage"
	m.week = 0
	m.home = build_team(user, blue, "Team Blue", BLUE_ABBREV, BLUE_COLOR, -101)
	m.away = build_team(user, red, "Team Red", RED_ABBREV, RED_COLOR, -102)
	m.match_seed = match_seed
	m.field_abbrev = user.abbrev
	return m


# --- XP, breakouts and the AI stand-in (docs/training-camp-rebuild/PLAN.md, 3.3, 3.4 and 4.2) ---------------------

## Extra base XP a Green Team player earns for playing (before his dev multiplier), on top of the normal match XP.
const GREEN_BONUS_XP := 150.0
## What an AI soldier who "plays" the scrimmage earns on average beyond participation and half a win: the impact part.
## Measured by tools/scrimmage_probe.gd.
const AI_IMPACT_XP := 221.0
## Chance an AI team has a breakout in camp (the user-side rate measured by tools/scrimmage_probe.gd).
const AI_BREAKOUT_CHANCE := 0.15
## Breakout tuning (tools/scrimmage_probe.gd): the leader must beat the runner-up by this factor, and rank in this share of the
## floor from the bottom by OVR (0.5 = the bottom half of the ten).
static var lead_margin := 1.5
static var bottom_share := 0.5


static func _ordinal(n: int) -> String:
	var tail := n % 100
	if tail >= 11 and tail <= 13:
		return "%dth" % n
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]


## The breakout test on a finished scrimmage. The leader in kills and the leader in hill time (a tie for the lead gives
## nothing) each earn a breakout if they rank in the bottom half of the players on the floor by OVR and have dev < 4. If both
## qualify, the bigger OVR gap to the best player on the floor wins. Returns {} or {soldier, category, value, runner_up,
## ovr, rank, players, gap}.
static func find_breakout(result: MatchResult) -> Dictionary:
	var players: Array = []
	for i in 2:
		for u in result.players_used(i):
			if u["soldier"] != null:
				players.append(u)
	if players.size() < 4:
		return {}
	players.sort_custom(func(a, b): return a["soldier"].best_ovr() > b["soldier"].best_ovr() if a["soldier"].best_ovr() != b["soldier"].best_ovr() else a["soldier"].id < b["soldier"].id)
	var top_ovr: int = players[0]["soldier"].best_ovr()
	var best := {}
	for cat in [&"kills", &"hill"]:
		var key := "kills" if cat == &"kills" else "hill_s"
		var lead := -1.0
		var lead_i := -1
		var tied := false
		var second := 0.0
		for i in players.size():
			var v := float(players[i]["line"].get(key, 0.0))
			if v > lead:
				second = maxf(second, lead)
				lead = v
				lead_i = i
				tied = false
			elif v == lead:
				tied = true
			else:
				second = maxf(second, v)
		if tied or lead <= 0.0 or lead_i < 0:
			continue
		var s: Soldier = players[lead_i]["soldier"]
		if lead_i < roundi(players.size() * (1.0 - bottom_share)) or s.dev >= Soldier.DEV_MAX or lead < second * lead_margin:
			continue
		var gap := top_ovr - s.best_ovr()
		if best.is_empty() or gap > best["gap"]:
			best = {"soldier": s, "category": cat, "value": lead, "runner_up": maxf(0.0, second), "ovr": s.best_ovr(),
				"rank": lead_i + 1, "players": players.size(), "gap": gap}
	return best


## The breakout card text for a hit from find_breakout (or the AI stand-in): the quote, the "what stood out" line and the rank note.
static func breakout_info(hit: Dictionary, from_dev: int, to_dev: int) -> Dictionary:
	var s: Soldier = hit["soldier"]
	var kills: bool = hit["category"] == &"kills"
	var led := "led everyone in kills" if kills else "owned the hill, with more time on it than anyone"
	var standout := ""
	if hit.has("value"):
		standout = ("Most kills  ·  %d (next best %d)" % [int(hit["value"]), int(hit["runner_up"])]) if kills else (
			"Most hill time  ·  %ds (next best %ds)" % [roundi(hit["value"]), roundi(hit["runner_up"])])
	var note := ("%d OVR  ·  %s of the %d players on the floor" % [hit["ovr"], _ordinal(int(hit["rank"])), int(hit["players"])]) if hit.has("rank") else ""
	return {"soldier": s, "from": from_dev, "to": to_dev, "category": hit["category"],
		"quote": "%s stood out in the scrimmage. The %d OVR %s, and the staff have raised the development path to a %d-star ceiling." % [
			s.short_name(), s.best_ovr(), led, to_dev],
		"standout": standout, "note": note}


## Everything that happens when the user's scrimmage ends: the match XP (with the Green Team bonus and no stat lines), the
## breakout test (skipped for Quick Sim) and the record on the camp. Returns the report the result page shows.
static func finish(season: Season, m: ScheduledMatch, result: MatchResult, allow_breakout := true) -> Dictionary:
	var user := season.user_team()
	var bonus := {}
	for s in user.green_team:
		bonus[s.id] = GREEN_BONUS_XP
	var reports := Progression.award_match_xp(result, 0, {"scrimmage": true, "bonus_xp": bonus})
	var report := {"result": result, "xp": reports, "breakout": {}, "allow_breakout": allow_breakout, "green_bonus": GREEN_BONUS_XP,
		"blue": m.home.roster.map(func(s: Soldier): return s.id), "red": m.away.roster.map(func(s: Soldier): return s.id)}
	if allow_breakout and season.camp != null:
		var hit := find_breakout(result)
		if not hit.is_empty():
			var s: Soldier = hit["soldier"]
			var from_dev := s.dev
			if s.change_dev(1, season.camp.year) != 0:
				var info := breakout_info(hit, from_dev, s.dev)
				season.camp.apply_breakout(user, info)
				season.news.camp_star(season, user, s, "scrimmage")
				report["breakout"] = info
	if season.camp != null:
		result.events.clear()   # the result page never reads the play-by-play, and it would bloat every save
		season.camp.scrimmage = report
	return report


## AI organisations do not play: each AI team's ten best healthy players get the average-case scrimmage XP in one call
## and the team has AI_BREAKOUT_CHANCE of one breakout, landing on a bottom-half-OVR player with dev < 4. Deterministic in `rng`.
static func ai_equivalent(season: Season, team: Team, rng: RandomNumberGenerator) -> void:
	var split := balanced_split(team)
	var players: Array = split[0] + split[1]
	if players.size() < SIDE * 2:
		return
	var base := Progression.MATCH_BASE_XP + Progression.MATCH_WIN_XP * 0.5 + AI_IMPACT_XP
	for s: Soldier in players:
		Progression.gain_xp(s, base + (GREEN_BONUS_XP if team.green_team.has(s) else 0.0))
	if season.camp == null or rng.randf() >= AI_BREAKOUT_CHANCE:
		return
	players.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr() if a.best_ovr() != b.best_ovr() else a.id < b.id)
	var pool: Array = players.slice(players.size() / 2).filter(func(s: Soldier): return s.dev < Soldier.DEV_MAX)
	if pool.is_empty():
		return
	var pick: Soldier = pool[rng.randi_range(0, pool.size() - 1)]
	var from_dev := pick.dev
	if pick.change_dev(1, season.camp.year) != 0:
		season.camp.apply_breakout(team, breakout_info({"soldier": pick, "category": &"kills"}, from_dev, pick.dev))
