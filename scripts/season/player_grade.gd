class_name PlayerGrade
extends RefCounted
## Player mode phase 4 (#100/#101): the letter grade for one match, and the game log it goes into.
##
## Everyone in the match gets an "impact" number from the box score, weighted a little by role. The player's
## impact is compared with the other nine players in the same match (so a low-scoring game isn't a bad grade for
## anyone), and a win helps. A positive K/D adds a little, and a win with K/D at or above 1 is never below a C-.
## That gives a 0-100 score and a letter.

## Score for an average showing, points per standard deviation above it, and the result swing.
const BASE := 75.0
const PER_Z := 12.0
const WIN_BONUS := 5.0
const LOSS_PENALTY := -2.0
## A positive K/D is never a bad game, even when teammates had a bigger one.
const POSITIVE_KD_BONUS := 2.0
## A win with a non-negative K/D is at least a C-.
const WIN_KD_FLOOR := 70.0
## Floor for the spread so one lopsided player does not make everyone else look the same.
const MIN_STD := 1.0
## Extra XP a good game earns, per grade point above BASE (none below it).
const XP_PER_POINT := 6.0
const MAX_BONUS_XP := 180.0

## (minimum score, letter) from best to worst.
const LETTERS := [
	[97, "A+"], [93, "A"], [90, "A-"], [87, "B+"], [83, "B"], [80, "B-"], [77, "C+"], [73, "C"], [70, "C-"],
	[67, "D+"], [63, "D"], [60, "D-"],
]


static func letter_for(score: float) -> String:
	for row in LETTERS:
		if score >= float(row[0]):
			return row[1]
	return "F"


## A grade's colour for the UI: green for A and B, amber for C, red below.
static func letter_color(letter: String) -> Color:
	match letter.left(1):
		"A": return UiKit.GOOD
		"B": return Color("#84cc16")
		"C": return UiKit.GOLD
		"D": return Color("#f97316")
	return UiKit.BAD


## One soldier's impact in a match from his box-score line and role.
static func impact(b: Dictionary, role: Scheme.Role) -> float:
	var v := float(b.get("kills", 0)) + 0.5 * float(b.get("assists", 0)) - 0.7 * float(b.get("deaths", 0))
	v += float(b.get("damage", 0.0)) / 100.0 * 0.6
	v += 2.0 * float(b.get("clutches", 0)) + 0.5 * float(b.get("saves", 0))
	v += 1.5 * float(b.get("caps", 0)) + float(b.get("hill_s", 0.0)) / 20.0 * 0.5
	v += 0.8 * float(b.get("opening_kills", 0))
	match role:
		Scheme.Role.FRONTMAN:
			v += 0.7 * float(b.get("opening_kills", 0)) + 0.2 * float(b.get("kills_short", 0))
		Scheme.Role.CENTER:
			v += 0.3 * float(b.get("kills_long", 0)) + 0.3 * float(b.get("assists", 0)) + 0.1 * float(b.get("rounds_survived", 0))
		Scheme.Role.FLEX:
			v += 0.7 * float(b.get("caps", 0)) + float(b.get("hill_s", 0.0)) / 20.0 * 0.3 + float(b.get("distance", 0.0)) / 1000.0 * 0.2
	return v


## The player's grade for a played match, or {} if he did not play. {score, letter, z, won, kills, deaths, assists,
## damage, mvp}. `role_of` maps a soldier id to the role he played (the lineup slot's role).
static func grade(result: MatchResult, player: Soldier, team: Team) -> Dictionary:
	if not result.box.has(player.id):
		return {}
	var role_for := func(sid: int, b: Dictionary) -> Scheme.Role:
		var t: Team = result.teams[int(b["team"])]
		return t.scheme.role_for_slot(StringName(b["slot"]))
	var impacts := {}
	var total := 0.0
	for sid in result.box:
		var b: Dictionary = result.box[sid]
		impacts[sid] = impact(b, role_for.call(sid, b))
		total += impacts[sid]
	var n := float(impacts.size())
	var mean := total / n
	var var_sum := 0.0
	for sid in impacts:
		var_sum += pow(impacts[sid] - mean, 2.0)
	var std := maxf(MIN_STD, sqrt(var_sum / n))
	var z: float = (float(impacts[player.id]) - mean) / std
	var mine: Dictionary = result.box[player.id]
	var won := result.winner() == team
	var tied := result.winner() == null
	var kills := int(mine.get("kills", 0))
	var deaths := int(mine.get("deaths", 0))
	var raw := BASE + PER_Z * z + (0.0 if tied else (WIN_BONUS if won else LOSS_PENALTY))
	if kills > deaths:
		raw += POSITIVE_KD_BONUS
	if won and kills >= deaths:
		raw = maxf(raw, WIN_KD_FLOOR)
	var score := clampf(raw, 0.0, 100.0)
	return {"score": score, "letter": letter_for(score), "z": z, "won": won,
		"kills": int(mine.get("kills", 0)), "deaths": int(mine.get("deaths", 0)), "assists": int(mine.get("assists", 0)),
		"damage": int(round(float(mine.get("damage", 0.0)))), "mvp": result.mvp_id == player.id}


## Bonus XP a graded game earns the player.
static func bonus_xp(score: float) -> float:
	return clampf((score - BASE) * XP_PER_POINT, 0.0, MAX_BONUS_XP)


## What the post-game screen compares against: his progression state at one moment.
static func snapshot(p: Soldier) -> Dictionary:
	return {"xp": p.xp, "level": p.level, "skill_points": p.skill_points, "brand": p.brand, "wear": p.wear,
		"fatigue": p.fatigue, "study": p.study_progress, "dev": p.dev, "ovr": p.best_ovr(), "games": p.wear_games,
		"meters": p.meters.duplicate()}


## The log key of one fixture (one entry per match).
static func key_of(season: Season, m: ScheduledMatch) -> String:
	return "%d:%d:%d" % [season.year, m.week, m.stage.hash()]


## Called by Season.play_week_match just before the XP is paid: remembers where he stood (and the XP the match
## itself paid him, `base_xp`, once known) so `record` can write the difference into the log entry.
static func note_before(season: Season, m: ScheduledMatch) -> void:
	season.player_pre = {}
	if season.player_mode and season.player != null:
		season.player_pre = {"key": key_of(season, m), "before": snapshot(season.player), "base_xp": 0}


## The XP the match paid him (from Progression.award_match_xp's reports); pairs with `note_before`.
static func note_base_xp(season: Season, reports: Dictionary) -> void:
	if season.player_pre.is_empty() or season.player == null:
		return
	var rep: Dictionary = reports.get(season.player.id, {})
	season.player_pre["mvp_xp"] = int(rep.get("mvp_xp", 0))
	season.player_pre["base_xp"] = int(rep.get("xp", 0)) - int(rep.get("mvp_xp", 0))


## Adds this match to the season's player log (once) and pays the XP. Called when the match has been played.
## Entry: {year, week, stage, opp (Team), home (bool), played (bool), reason, score_line, won, + the grade's fields, and
## for a played match `prog` (what it did for him) and `coach` (the coach's note), written here so the post-game
## screen reads what was recorded and never recomputes it}. Recording the same match again changes nothing.
static func record(season: Season, m: ScheduledMatch) -> void:
	if not season.player_mode or season.player == null or m.result == null or PlayerLegacy.retired(season):
		return
	var team := season.user_team()
	if team == null or not m.involves(team):
		return
	var key := key_of(season, m)
	for e in season.player_log:
		if e.get("key", "") == key:
			return
	var entry := {"key": key, "year": season.year, "week": m.week, "stage": m.stage, "opp": m.away if m.home == team else m.home,
		"home": m.home == team, "score_line": m.result.score_line(), "played": false, "reason": ""}
	var p := season.player
	var pre: Dictionary = season.player_pre if season.player_pre.get("key", "") == key else {}
	var before: Dictionary = pre.get("before", snapshot(p))
	var g := grade(m.result, p, team)
	var seed_value := PlayerCoach.voice_seed(season) + m.week * 31
	var st_where := PlayerCoach.WHERE_BENCH
	var st := {}
	if g.is_empty():
		entry["reason"] = PlayerCoach.reason_for_absence(season)
		st = PlayerCoach.status(season)
		st_where = st["where"]
	else:
		entry["played"] = true
		entry.merge(g, true)
		var mine: Dictionary = m.result.box[p.id]
		entry["minutes"] = m.result.minutes_of(p.id)
		entry["shots"] = int(mine.get("shots", 0))
		entry["hits"] = int(mine.get("hits", 0))
		entry["hill_s"] = float(mine.get("hill_s", 0.0))
		entry["caps"] = int(mine.get("caps", 0))
		entry["games"] = int(mine.get("games", 0))
		var bonus_rep := Progression.gain_xp(p, bonus_xp(float(g["score"])))
		var brand_gain := WeeklyPlan.apply_brand(season, float(g["score"]))
		Wear.record_game(p)
		Sponsors.after_match(season, entry)
		CapMeters.after_match(season, mine, float(g["score"]))
		entry["brand"] = brand_gain
		var meters := {}
		for grp in Stats.UPGRADABLE_GROUPS:
			var d := CapMeters.value(p, grp) - float(before["meters"].get(grp, 0.0))
			if d > 0.0:
				meters[grp] = d
		entry["prog"] = {"xp_base": int(pre.get("base_xp", 0)), "xp_mvp": int(pre.get("mvp_xp", 0)), "xp_bonus": int(bonus_rep["xp"]),
			"level_before": int(before["level"]), "level_after": p.level, "xp_before": int(before["xp"]), "xp_after": p.xp,
			"points": p.skill_points - int(before["skill_points"]), "meters": meters, "brand_gain": brand_gain,
			"brand_after": p.brand, "study_before": float(before["study"]), "study_after": p.study_progress,
			"fatigue_after": p.fatigue, "wear_games": p.wear_games, "wear_tier": Wear.tier_of(p.wear)}
		st = {"where": PlayerCoach.WHERE_STARTER}
	entry["seed"] = seed_value
	season.player_log.append(entry)
	Stories.after_match(season, entry, m.winner() == team)
	var fresh := PlayerLegacy.update(season)
	entry["milestones"] = fresh.map(func(e: Dictionary) -> String: return String(e["name"]))
	entry["coach"] = CoachVoice.postgame_note({"played": entry["played"], "started": true, "score": float(entry.get("score", 0.0)),
		"where": st_where, "holder": st.get("holder"), "gap": st.get("gap", 0), "fatigue": p.fatigue, "seed": seed_value})
	season.player_pre = {}


## The log entries for one season (default the current), oldest first.
static func log_for(season: Season, year := 0) -> Array:
	var y := year if year != 0 else season.year
	return season.player_log.filter(func(e: Dictionary) -> bool: return int(e["year"]) == y)


## Games played, average score and the best/worst letter-bearing entries for a list of log entries.
static func summary(entries: Array) -> Dictionary:
	var played := entries.filter(func(e: Dictionary) -> bool: return bool(e["played"]))
	var total := 0.0
	for e in played:
		total += float(e["score"])
	var avg := total / float(played.size()) if not played.is_empty() else 0.0
	return {"games": played.size(), "missed": entries.size() - played.size(),
		"avg": avg, "letter": letter_for(avg) if not played.is_empty() else "-"}
