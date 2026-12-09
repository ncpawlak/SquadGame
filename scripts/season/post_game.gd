class_name PostGame
extends RefCounted
## Career mode: the data behind the post-game screen. It only READS what `PlayerGrade.record` wrote into the game log
## (the grade, the XP split, the meters, the coach's note), so the screen can never disagree with the log or the
## player's stats. The few live reads (injury, today's lineup gap, Hall of Fame pace) are named in `build`.
##
## One builder serves a played, a watched and a simmed match: they all end in the same log entry.

## The log entry for the user's match `m` (this season), or {} if there is none (bye week, not recorded).
static func entry_for(season: Season, m: ScheduledMatch) -> Dictionary:
	if m == null:
		return {}
	var key := PlayerGrade.key_of(season, m)
	for e in season.player_log:
		if String(e.get("key", "")) == key:
			return e
	return {}


## Score points of one grade, split into the parts PlayerGrade adds up. The rows always sum to the score.
static func grade_rows(e: Dictionary) -> Array:
	var z := float(e.get("z", 0.0))
	var won := bool(e.get("won", false))
	var tied := String(e.get("score_line", "")) != "" and not won and _is_tie(e)
	var perf := PlayerGrade.PER_Z * z
	var result := 0.0 if tied else (PlayerGrade.WIN_BONUS if won else PlayerGrade.LOSS_PENALTY)
	var kd := PlayerGrade.POSITIVE_KD_BONUS if int(e.get("kills", 0)) > int(e.get("deaths", 0)) else 0.0
	var score := float(e.get("score", 0.0))
	var rows := [
		{"label": "Starting point", "value": PlayerGrade.BASE},
		{"label": "How you played vs the other nine", "value": perf},
		{"label": "Result: %s" % ("won" if won else ("tied" if tied else "lost")), "value": result},
	]
	if kd != 0.0:
		rows.append({"label": "Positive K/D", "value": kd})
	var sum := PlayerGrade.BASE + perf + result + kd
	var rest := score - sum
	if absf(rest) >= 0.5:
		rows.append({"label": "Adjustment (a win with a good K/D is never below a C-)" if rest > 0.0 else "Adjustment (capped at 0-100)", "value": rest})
	return rows


static func _is_tie(e: Dictionary) -> bool:
	var parts := String(e.get("score_line", "")).split("-")
	return parts.size() == 2 and parts[0].strip_edges() == parts[1].strip_edges()


## Average grade of his played entries other than `e`, over `entries`: {games, avg (0 when none), letter}.
static func average_without(entries: Array, e: Dictionary) -> Dictionary:
	var total := 0.0
	var n := 0
	for x in entries:
		if x == e or not bool(x.get("played", false)):
			continue
		total += float(x["score"])
		n += 1
	var avg := total / float(n) if n > 0 else 0.0
	return {"games": n, "avg": avg, "letter": PlayerGrade.letter_for(avg) if n > 0 else "-"}


## Everything the screen shows for log entry `e`. Keys:
## played, won, letter, score, rows, vs_season, vs_career, line, prog, consequences, milestones, hof, coach, team, dnp.
static func build(season: Season, e: Dictionary) -> Dictionary:
	var p := season.player
	var out := {"played": false, "empty": e.is_empty()}
	if e.is_empty() or p == null:
		return out
	var opp: Team = e["opp"]
	var mine := season.user_team()
	out["played"] = bool(e["played"])
	out["won"] = bool(e.get("won", false))
	out["coach"] = String(e.get("coach", ""))
	out["milestones"] = (e.get("milestones", []) as Array).duplicate()
	out["team"] = {"score_line": String(e["score_line"]), "opp": opp, "mine": mine, "home": bool(e["home"]), "won": out["won"],
		"stage": String(e["stage"]), "week": int(e["week"])}
	var tr := PlayerLegacy.trajectory(season)
	out["hof"] = {"score": float(tr["score"]), "threshold": float(tr["threshold"]),
		"pace": int(round(float(tr["pace"]))) if tr["has_pace"] else -1}
	if not out["played"]:
		out["dnp"] = _dnp(season, e)
		return out
	out["score"] = float(e["score"])
	out["letter"] = String(e["letter"])
	out["rows"] = grade_rows(e)
	out["mvp"] = bool(e.get("mvp", false))
	out["vs_season"] = average_without(PlayerGrade.log_for(season, int(e["year"])), e)
	out["vs_career"] = average_without(season.player_log, e)
	var kills := int(e.get("kills", 0))
	var deaths := int(e.get("deaths", 0))
	var shots := int(e.get("shots", 0))
	out["line"] = {"kills": kills, "deaths": deaths, "assists": int(e.get("assists", 0)),
		"kd": float(kills) / float(maxi(1, deaths)), "acc": float(e.get("hits", 0)) / float(shots) if shots > 0 else -1.0,
		"objective_s": float(e.get("hill_s", 0.0)), "caps": int(e.get("caps", 0)),
		"minutes": float(e.get("minutes", 0.0)), "damage": int(e.get("damage", 0))}
	out["prog"] = _prog(e)
	out["consequences"] = _consequences(season, e)
	return out


static func _prog(e: Dictionary) -> Dictionary:
	var pr: Dictionary = e.get("prog", {})
	var base := int(pr.get("xp_base", 0))
	var bonus := int(pr.get("xp_bonus", 0))
	var mvp := int(pr.get("xp_mvp", 0))
	var meters := {}
	for g in (pr.get("meters", {}) as Dictionary):
		meters[String(g)] = float(pr["meters"][g])
	return {"xp_base": base, "xp_mvp": mvp, "xp_bonus": bonus, "xp_total": base + mvp + bonus,
		"level_before": int(pr.get("level_before", 0)), "level_after": int(pr.get("level_after", 0)),
		"levels": int(pr.get("level_after", 0)) - int(pr.get("level_before", 0)),
		"xp_before": int(pr.get("xp_before", 0)), "xp_after": int(pr.get("xp_after", 0)),
		"points": int(pr.get("points", 0)), "meters": meters, "brand_gain": float(pr.get("brand_gain", 0.0)),
		"brand_after": float(pr.get("brand_after", 0.0)),
		"study_gain": float(pr.get("study_after", 0.0)) - float(pr.get("study_before", 0.0)),
		"study_after": float(pr.get("study_after", 0.0))}


## What the match cost him: the coach's words for fatigue (never a number), a new injury (live: injuries are rolled when
## the week ends, after the grade is recorded) and the Wear tier with the games on the clock.
static func _consequences(season: Season, e: Dictionary) -> Dictionary:
	var p := season.player
	var pr: Dictionary = e.get("prog", {})
	var fatigue := float(pr.get("fatigue_after", p.fatigue))
	return {"fatigue_band": CoachVoice.fatigue_band(fatigue), "fatigue_text": CoachVoice.rest_line(fatigue, int(e.get("seed", 0)) + 2),
		"injured": p.is_injured(), "injury": p.injury_name, "injury_weeks": p.injury_weeks,
		"wear_tier": int(pr.get("wear_tier", Wear.tier_of(p.wear))), "wear_games": int(pr.get("wear_games", p.wear_games))}


## He did not play: why, how far he is from the spot (the starter's name and the gap, from the live lineup) and the practice
## XP the weekly plan paid.
static func _dnp(season: Season, e: Dictionary) -> Dictionary:
	var st := PlayerCoach.status(season)
	var holder: Soldier = st.get("holder")
	return {"reason": String(e.get("reason", "")), "where": st["where"], "holder": holder.short_name() if holder != null else "",
		"gap": int(st["gap"]), "target": int(st["target"]), "ovr": int(st["ovr"]),
		"plan_xp": int(round(WeeklyPlan.week_xp(season.player.plan))) if season.player.plan_confirmed else 0}
