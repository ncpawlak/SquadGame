class_name Progression
extends RefCounted
## XP -> skill points (SP), spent on stat GROUPS (MLB The Show / CFB27 style).
## - XP comes from matches (performance-based) and weekly training (scaled by intensity).
## - XP gain scales with age AND dev stars (AGE_DEV_XP): a young 4-star soldier grows several
##   OVR a season, a veteran barely moves; age decline still applies on top.
## - Every xp_to_next() XP (scales with the soldier's OVR) grants SKILL_POINTS_PER_LEVEL SP (levels are internal, not shown).
## - Upgrading a group raises its rating (the average of its stats) by 1: the group's N stats
##   receive N points, handed out one at a time at random (max +2 per stat per upgrade, 99 max;
##   stats already 94+ are much less likely to get them, so 99s stay rare).
## - Cost scales with the group's current rating. A group can't be upgraded past its cap.

const SKILL_POINTS_PER_LEVEL := 3
## Max points one stat can get from a single group upgrade.
const MAX_STAT_GAIN_PER_UPGRADE := 2

const MATCH_BASE_XP := 150.0
const MATCH_WIN_XP := 100.0
const MATCH_IMPACT_XP_SCALE := 0.25
## One-off lump for the match MVP (before the age/dev multiplier), itemised on the post-game screen. A typical winner is paid ~450
## (150 base + 100 win + ~200 impact), so this is ~17%. NOTE: tests/engine_golden.txt simulates whole seasons, so any change here moves it.
const MVP_XP := 75.0


## XP multiplier by age band (max age of the band) then dev stars (1..4). Calibrated for season
## OVR gains of roughly: 19-22 4* +5-7 / 3* +3-4 / 2* +1-2 / 1* 0-1; 23-26 4* +3-4 / 3* +2-3 /
## 2* +1; 27-30 4* +1-2 / 3* +1; 31-33 4* +1-3 / 3* 0-1; 34+ 4* 0-1. Growth still stops at the caps.
const AGE_DEV_XP := [
	[22, [0.25, 0.75, 2.6, 7.5]],
	[26, [0.12, 0.5, 1.7, 2.5]],
	[30, [0.07, 0.2, 0.5, 1.0]],
	[33, [0.05, 0.1, 0.25, 0.5]],
	[99, [0.05, 0.05, 0.1, 0.25]],
]


## Career mode only (the league table is untouched): how fast the XP per level grows, and what a group upgrade costs
## at 90+ (the league pays 4 up to 95 and 6 above). The tuning tool overrides both.
static var career_level_step := 42
static var career_cost_90 := 3
static var career_cost_95 := 4


## XP per level depends only on the soldier's current OVR and age (never on level): 500 at OVR 50 or below, plus
## `step` per OVR point above, times an age factor. Level is just a counter.
static func xp_for_ovr(ovr: int, career := false, age := 25) -> int:
	var step := career_level_step if career else 60
	return roundi((500 + step * maxi(0, ovr - 50)) * age_cost_factor(age))


## Younger soldiers level up cheaper, veterans pay more (on top of the age/dev XP gain multiplier).
static func age_cost_factor(age: int) -> float:
	if age <= 22:
		return 0.85
	if age <= 26:
		return 1.0
	if age <= 30:
		return 1.08
	return 1.15


static func xp_to_next(soldier: Soldier) -> int:
	return xp_for_ovr(soldier.best_ovr(), soldier.player_controlled, soldier.age)


static func xp_multiplier(soldier: Soldier) -> float:
	var m := dev_xp_multiplier(soldier.age, soldier.dev)
	if soldier.player_controlled:
		m *= WeeklyPlan.xp_boost  # career mode only: the league table is untouched
		m *= Assets.xp_mult(soldier)
	return m


static func dev_xp_multiplier(age: int, dev: int) -> float:
	var i := clampi(dev, Soldier.DEV_MIN, Soldier.DEV_MAX) - Soldier.DEV_MIN
	for band in AGE_DEV_XP:
		if age <= band[0]:
			return band[1][i]
	return AGE_DEV_XP[-1][1][i]


## Progress toward the next batch of skill points: [xp, needed].
static func xp_progress(soldier: Soldier) -> Array:
	return [soldier.xp, xp_to_next(soldier)]


## SP needed to upgrade a group by 1 from its current rating.
static func group_cost(group_rating: int) -> int:
	if group_rating < 60:
		return 1
	if group_rating < 80:
		return 2
	if group_rating < 90:
		return 3
	if group_rating < 95:
		return 4
	return 6


static func upgrade_cost(soldier: Soldier, group: StringName) -> int:
	return cost_at(soldier, soldier.group_rating(group))


## SP to raise a group by 1 from `rating` (his career prices above 90, else group_cost).
static func cost_at(soldier: Soldier, rating: int) -> int:
	if soldier.player_controlled and rating >= 90:
		return career_cost_95 if rating >= 95 else career_cost_90
	return group_cost(rating)


## SP for `upgrades` group upgrades in a row (each step priced at the rating it starts from).
static func upgrade_cost_for(soldier: Soldier, group: StringName, upgrades: int) -> int:
	var rating := soldier.group_rating(group)
	var total := 0
	for i in maxi(upgrades, 0):
		total += cost_at(soldier, rating + i)
	return total


## Most group upgrades he could place in one go right now: affordable, within the group's headroom and the stats' room.
static func max_upgrades(soldier: Soldier, group: StringName) -> int:
	if is_capped(soldier, group):
		return 0
	var n := placement_total(group)
	var limit := mini(soldier.group_headroom(group), placement_room(soldier, group) / n)
	var k := 0
	while k < limit and upgrade_cost_for(soldier, group, k + 1) <= soldier.skill_points:
		k += 1
	return k


## His stats as they would be with `alloc` (stat -> points) added: feed it to Stats.group_rating / Scheme for previews.
static func preview_stats(soldier: Soldier, alloc: Dictionary) -> Dictionary:
	var out := soldier.stats.duplicate()
	for s in alloc:
		out[s] = int(out[s]) + int(alloc[s])
	return out


## Best OVR (any role) of a stat dictionary, as Soldier.best_ovr does for his own.
static func best_ovr_of(stats: Dictionary) -> int:
	return Scheme.ovr_for_role(stats, Scheme.best_role(stats))


## Adds XP (after the dev multiplier). Returns a report: { xp, levels, points, xp_before, level_before }
## (the last two let the UI replay the bar filling).
static func gain_xp(soldier: Soldier, base_xp: float) -> Dictionary:
	var amount := roundi(base_xp * xp_multiplier(soldier))
	var report := {"xp": amount, "levels": 0, "points": 0, "xp_before": soldier.xp, "level_before": soldier.level}
	soldier.xp += amount
	var need := xp_to_next(soldier)  # OVR only changes when points are spent, so it's constant across this loop
	while soldier.xp >= need:
		soldier.xp -= need
		soldier.level += 1
		soldier.skill_points += SKILL_POINTS_PER_LEVEL
		report["levels"] += 1
		report["points"] += SKILL_POINTS_PER_LEVEL
		# Usage decays so recent play matters most.
		for s in Stats.ALL:
			soldier.usage[s] *= 0.5
	return report


static func is_capped(soldier: Soldier, group: StringName) -> bool:
	if not Stats.UPGRADABLE_GROUPS.has(group):
		return true
	if soldier.group_headroom(group) <= 0:
		return true
	for s in Stats.group_stats(group):
		if soldier.base_stat(s) < soldier.stat_cap(s):
			return false
	return true


static func can_upgrade(soldier: Soldier, group: StringName) -> bool:
	return not is_capped(soldier, group) and soldier.skill_points >= upgrade_cost(soldier, group)


## True when he has enough skill points for at least one group upgrade right now.
static func can_level_up(soldier: Soldier) -> bool:
	for g in Stats.UPGRADABLE_GROUPS:
		if can_upgrade(soldier, g):
			return true
	return false


## Spends SP to raise `group` by 1. Returns stat -> points gained (empty if refused).
static func upgrade_group(soldier: Soldier, group: StringName, rng: RandomNumberGenerator = null) -> Dictionary:
	if not can_upgrade(soldier, group):
		return {}
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	soldier.skill_points -= upgrade_cost(soldier, group)
	var members: Array = Stats.group_stats(group)
	var gains := {}
	for s in members:
		gains[s] = 0
	for i in members.size():
		var open: Array = []
		for s in members:
			if gains[s] < MAX_STAT_GAIN_PER_UPGRADE and soldier.base_stat(s) + gains[s] < soldier.stat_cap(s):
				open.append(s)
		if open.is_empty():
			break
		var pick := pick_gain_stat(open, func(s): return soldier.stats[s] + gains[s], rng)
		gains[pick] += 1
	var ovr_before := soldier.best_ovr()
	for s in members:
		soldier.stats[s] += gains[s]
	soldier.log_progress("Level up (skill points)", gains, ovr_before)
	return gains


## Hand placement (player mode): +1 to a group means the group average rises by 1, i.e. one stat point for every stat
## in it. The player places those points himself, up to each stat's cap (Soldier.stat_cap).
static func placement_total(group: StringName) -> int:
	return Stats.group_stats(group).size()


## Points the group can still take before every stat is at its cap.
static func placement_room(soldier: Soldier, group: StringName) -> int:
	var room := 0
	for s in Stats.group_stats(group):
		room += maxi(0, mini(Stats.MAX_RATING, soldier.stat_cap(s)) - soldier.base_stat(s))
	return room


## True when he could place a group upgrade now: not capped, enough skill points, room for all the points.
static func can_place(soldier: Soldier, group: StringName) -> bool:
	return can_upgrade(soldier, group) and placement_room(soldier, group) >= placement_total(group)


## "" if `alloc` (stat -> points) is a legal placement of `upgrades` group upgrades for `group`, else why not.
## Each upgrade is one point per stat in the group (placed anywhere in it, up to each stat's cap).
static func placement_error(soldier: Soldier, group: StringName, alloc: Dictionary, upgrades := 1) -> String:
	if not Stats.UPGRADABLE_GROUPS.has(group):
		return "That group cannot be upgraded."
	if upgrades < 1:
		return "Pick at least one upgrade."
	var members: Array = Stats.group_stats(group)
	var sum := 0
	for st in alloc:
		if not members.has(st):
			return "%s is not in that group." % st
		if int(alloc[st]) < 0:
			return "Points cannot be negative."
		if soldier.base_stat(st) + int(alloc[st]) > mini(Stats.MAX_RATING, soldier.stat_cap(st)):
			return "%s is at its cap (%d)." % [Stats.LABELS[st], mini(Stats.MAX_RATING, soldier.stat_cap(st))]
		sum += int(alloc[st])
	if sum != members.size() * upgrades:
		return "Place all %d points." % (members.size() * upgrades)
	if is_capped(soldier, group):
		return "That group is capped."
	if soldier.group_headroom(group) < upgrades:
		return "That group can only go up %d more." % soldier.group_headroom(group)
	var cost := upgrade_cost_for(soldier, group, upgrades)
	if soldier.skill_points < cost:
		return "Need %d skill points." % cost
	return ""


## Spends the skill points for `upgrades` group upgrades and applies `alloc`. Returns the gains (empty if refused).
static func place_group(soldier: Soldier, group: StringName, alloc: Dictionary, upgrades := 1) -> Dictionary:
	if placement_error(soldier, group, alloc, upgrades) != "":
		return {}
	soldier.skill_points -= upgrade_cost_for(soldier, group, upgrades)
	var gains := {}
	for s in Stats.group_stats(group):
		gains[s] = int(alloc.get(s, 0))
	var ovr_before := soldier.best_ovr()
	for s in gains:
		soldier.stats[s] += gains[s]
	soldier.log_progress("Level up (placed skill points)", gains, ovr_before)
	return gains


## Picks which stat gets the next upgrade point: stats already 94+ are 4x less likely.
## `value_of(stat)` returns the stat's current value (including points handed out so far).
static func pick_gain_stat(open: Array, value_of: Callable, rng: RandomNumberGenerator) -> StringName:
	var total := 0.0
	for s in open:
		total += 1.0 if value_of.call(s) < 94 else 0.25
	var roll := rng.randf() * total
	for s in open:
		roll -= 1.0 if value_of.call(s) < 94 else 0.25
		if roll <= 0.0:
			return s
	return open[-1]


## How much a group matters to a role's OVR: the sum of the role's weights on its stats
## (an upgrade adds ~1 to each stat in the group).
static func group_value(role: Scheme.Role, group: StringName) -> float:
	var weights: Dictionary = Scheme.ROLE_WEIGHTS[role]
	var total := 0.0
	for s in Stats.group_stats(group):
		total += float(weights.get(s, 0.0))
	return total


## AI spending: best OVR gain per SP for the soldier's role, nudged by recent usage.
## Spends until nothing affordable remains. Returns the groups upgraded (in order).
static func auto_spend(soldier: Soldier, role: Scheme.Role, rng: RandomNumberGenerator = null) -> Array[StringName]:
	var raised: Array[StringName] = []
	var usage_total := 0.0
	for s in Stats.ALL:
		usage_total += soldier.usage[s]
	while true:
		var best: StringName = &""
		var best_score := -INF
		for g in Stats.UPGRADABLE_GROUPS:
			if not can_upgrade(soldier, g):
				continue
			var usage_share := 0.0
			if usage_total > 0.0:
				for s in Stats.group_stats(g):
					usage_share += soldier.usage[s] / usage_total
			var score: float = (group_value(role, g) + 0.2 + usage_share * 2.0) / upgrade_cost(soldier, g)
			if score > best_score:
				best_score = score
				best = g
		if best == &"":
			break
		upgrade_group(soldier, best, rng)
		raised.append(best)
	return raised


## Awards post-match XP to every soldier who played (a Gear Sponsor upgrade adds to the impact part).
## Returns soldier_id -> gain_xp report. `ctx` carries the fixture: {playoffs: bool}, and for the offseason scrimmage
## {scrimmage: true, bonus_xp: {soldier id -> extra base XP}}: a scrimmage pays the normal XP but records no career,
## season or split lines. Without a `year` nothing is added to the season lines.
static func award_match_xp(result: MatchResult, year := 0, ctx := {}) -> Dictionary:
	var reports := {}
	var scrimmage: bool = ctx.get("scrimmage", false)
	var bonus: Dictionary = ctx.get("bonus_xp", {})
	for team_index in 2:
		var team: Team = result.teams[team_index]
		var gear := Facilities.gear_mult(team)
		for used in result.players_used(team_index):  # starters and any substitute who came on
			var soldier: Soldier = used["soldier"]
			if soldier == null:
				continue
			var line: Dictionary = used["line"]
			# Impact per game played, so a 3-game match isn't worth more than a sweep.
			var per_game := MatchResult.impact(line) / maxf(1.0, float(line.get("games", 1)))
			# Participation (base and win bonus) and the impact part scale with the share of the match he played (1 for a
			# starter who played every game, so a match without substitutions pays exactly what it always did).
			var share := result.load_share(soldier.id)
			var impact_xp := maxf(0.0, per_game) * MATCH_IMPACT_XP_SCALE * gear * share
			var xp := MATCH_BASE_XP * share + impact_xp
			if team_index == result.winner_index:
				xp += MATCH_WIN_XP * share
			var is_mvp := soldier.id == result.mvp_id
			if is_mvp:
				xp += MVP_XP
			xp += float(bonus.get(soldier.id, 0.0))
			reports[soldier.id] = gain_xp(soldier, xp)
			# The MVP lump on its own (already inside "xp"), so post-game screens can itemise it.
			reports[soldier.id]["mvp_xp"] = roundi(MVP_XP * xp_multiplier(soldier)) if is_mvp else 0
			# One "Performance" line per player per match: the XP his play earned (the impact part).
			soldier.log_xp("Scrimmage" if scrimmage else "Performance", {"xp": roundi(impact_xp * xp_multiplier(soldier)), "points": reports[soldier.id]["points"]})
			if scrimmage:
				continue
			_record_career(soldier, line, soldier.id == result.mvp_id, year, team.abbrev, ctx.get("playoffs", false),
				_split_keys(result, team_index))
	return reports


## The condition buckets a match counts toward for the side `team_index` (0 is the home side).
static func _split_keys(result: MatchResult, team_index: int) -> Array[String]:
	var site := "home" if team_index == 0 else "away"
	var keys: Array[String] = ["wx|%s|%d|%s" % [result.weather_kind, result.weather_level, site]]
	if result.surface != "":
		keys.append("sf|%s|%s" % [result.surface, site])
	return keys


static func _record_career(soldier: Soldier, line: Dictionary, mvp := false, year := 0, team_abbrev := "", playoffs := false,
		splits: Array[String] = []) -> void:
	var add := {"matches": 1, "rounds": line["rounds_played"], "kills": line["kills"], "deaths": line["deaths"],
		"assists": line["assists"], "damage": roundi(line["damage"]), "saves": line.get("saves", 0),
		"headshots": line["headshots"], "shots": line["shots"], "hits": line["hits"], "mvps": 1 if mvp else 0,
		"clutches": line["clutches"], "games": line.get("games", 0), "wipes": line.get("wipes", 0),
		"hill_s": roundi(line.get("hill_s", 0.0)), "caps": line.get("caps", 0)}
	# Next Gen telemetry: whole metres and seconds, so averages are sums of these over matches.
	for k in ["opening_kills", "kills_short", "kills_medium", "kills_long", "bursts", "first_shot_n"]:
		add[k] = line.get(k, 0)
	for k in ["kill_dist", "fire_dist", "distance", "cover_s", "first_shot_s", "contest_s"]:
		add[k] = roundi(line.get(k, 0.0))
	var targets: Array = [soldier.career]
	if year > 0:
		if not soldier.season_lines.has(year):
			var fresh := {"team": team_abbrev}
			for k in Soldier.STAT_LINE_KEYS:
				fresh[k] = 0
			soldier.season_lines[year] = fresh
		soldier.season_lines[year]["team"] = team_abbrev
		targets.append(soldier.season_lines[year])
	if playoffs:
		targets.append(soldier.playoff_career)
		if year > 0:
			if not soldier.playoff_season_lines.has(year):
				soldier.playoff_season_lines[year] = {"team": team_abbrev}
			soldier.playoff_season_lines[year]["team"] = team_abbrev
			targets.append(soldier.playoff_season_lines[year])
	for key in splits:
		if not soldier.split_career.has(key):
			soldier.split_career[key] = {}
		targets.append(soldier.split_career[key])
	for d: Dictionary in targets:
		for k in add:
			d[k] = int(d.get(k, 0)) + int(add[k])


## Runs auto_spend for every soldier on AI-controlled teams.
static func auto_spend_team(team: Team, rng: RandomNumberGenerator = null) -> void:
	if team.user_controlled:
		return
	for soldier in team.org():
		if soldier.player_controlled:
			continue  # the user spends his own skill points
		var slot := team.slot_of(soldier)
		var role := team.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(soldier.stats)
		auto_spend(soldier, role, rng)
