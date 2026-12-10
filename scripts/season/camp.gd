class_name Camp
extends RefCounted
## Offseason training camp (after the draft and roster review, before Week 1): a focus camp.
## Every player in the org (roster and Green Team) trains ONE rating group, picked once and confirmed once.
## Players without a pick get Auto-Set (the group that moves their OVR most, weighted by room to max). The rating points a player earns depend on his
## dev stars, age, potential grade, the Drill Rooms and whether he is on the Green Team; they are
## spread at random over the group's stats (max MAX_STAT_GAIN per stat, 99 max, group caps respected).
## Camp hands out rating points only. Dev stars come from the scrimmage (see Scrimmage), never from the focus plan.
## Injury/Toughness have no focus (the Medical Center lifts them). Every constant below is tuned in tools/camp_probe.gd (Set C).

## The five focus groups, with the names and blurbs the UI and the combine use as labels.
const DRILLS := {
	Stats.ACCURACY: {"name": "Marksmanship Range", "blurb": "Live-fire lanes at every distance."},
	Stats.HANDLING: {"name": "Weapons Lab", "blurb": "Reload and recoil-control reps under the clock."},
	Stats.PHYSICALITY: {"name": "Combine Gauntlet", "blurb": "Sprints, cone drills, sled pushes and the ruck march."},
	Stats.MENTALITY: {"name": "War Room", "blurb": "Film, comms and high-pressure decision drills."},
	Stats.OBJECTIVE: {"name": "Hill Assault", "blurb": "Capture, hold and retake reps on a live point."},
}
## Camp points = round(M x f), where M = POOL_BASE x age x grade x star x green x rehab x facility and f (0..1) is the roll.
const POOL_BASE := 13.0
## [max age, multiplier] bands, youngest first.
const AGE_MAX := [[22, 1.00], [25, 0.85], [28, 0.65], [30, 0.45], [32, 0.25], [999, 0.10]]
## Potential grade (F, D, C, B, A) multiplier.
const GRADE_MULT := [0.80, 0.85, 0.92, 1.00, 1.10]
## Dev star (1..4) multiplier.
const STAR_MULT := [0.65, 0.85, 1.10, 1.50]
## Roll fraction f: bin edges and, per dev star, the chance of each bin (f is uniform inside the chosen bin).
const FRAC_EDGES := [0.0, 0.25, 0.5, 0.75, 0.95, 1.0]
const FRAC_BINS := [[0.35, 0.35, 0.18, 0.07, 0.05], [0.20, 0.28, 0.27, 0.17, 0.08], [0.11, 0.20, 0.31, 0.27, 0.11], [0.05, 0.15, 0.30, 0.35, 0.15]]
const GREEN_MULT := 1.25
## Injured players still train, at this share of the points.
const REHAB_MULT := 0.5
const MAX_STAT_GAIN := 6
## A player's points are capped at this share over the group's room (room x stats in the group).
const ROOM_OVERFLOW := 1.25
## Auto-Set: a group with this much room (or more) counts as fully open; less room scales its score down.
const ROOM_FULL := 12.0

var year := 0
## Soldier id -> focus group picked so far (Auto-Set fills the rest when the camp is confirmed).
var focus := {}
## Team -> { soldier id -> {soldier, group, auto, gains (stat -> points), before (stat -> rating), points, rolled,
## ovr_before, ovr_after, dev_up, dev_from, dev_to} }
var results := {}
## Teams whose focus plan is confirmed.
var confirmed := {}
## The user's played scrimmage (see Scrimmage.finish), {} until it is played. Camp has one scrimmage.
var scrimmage := {}
## Breakouts earned in the scrimmage (or by its AI stand-in): Team -> {soldier, from, to, group_cat, quote, standout, note}.
var breakouts := {}


## Saves from the one-drill-per-group camp keep their results keyed by drill group, with no plan: treat that camp as done for
## every team that already ran it (the ratings are already in), so nothing is trained twice.
func normalize() -> void:
	for team in results.keys():
		var by_key: Dictionary = results[team]
		for k in by_key:
			if DRILLS.has(k):
				results[team] = {}
				confirmed[team] = true
				break


static func make(camp_year: int) -> Camp:
	var c := Camp.new()
	c.year = camp_year
	return c


static func drill_name(group: StringName) -> String:
	return DRILLS[group]["name"]


static func focus_groups() -> Array:
	return DRILLS.keys()


static func star_mult(dev: int) -> float:
	return STAR_MULT[clampi(dev, Soldier.DEV_MIN, Soldier.DEV_MAX) - Soldier.DEV_MIN]


static func grade_mult(grade: int) -> float:
	return GRADE_MULT[clampi(grade, 0, GRADE_MULT.size() - 1)]


static func age_mult(s: Soldier) -> float:
	for band in AGE_MAX:
		if s.age <= band[0]:
			return band[1]
	return AGE_MAX[-1][1]


static func is_green(team: Team, s: Soldier) -> bool:
	return team.green_team.has(s)


## Everything that scales a player's roll, for the UI's "how the points were worked out" and for the probe.
static func multipliers(team: Team, s: Soldier) -> Dictionary:
	return {"age": age_mult(s), "grade": grade_mult(s.potential_grade()), "star": star_mult(s.dev),
		"green": GREEN_MULT if is_green(team, s) else 1.0, "rehab": REHAB_MULT if s.is_injured() else 1.0,
		"facility": Facilities.camp_mult(team)}


## M: the most points `s` could roll (the roll is a fraction f of it).
static func max_pool(team: Team, s: Soldier) -> float:
	var m := multipliers(team, s)
	return POOL_BASE * m["age"] * m["grade"] * m["star"] * m["green"] * m["rehab"] * m["facility"]


## The fewest and most points `s` can earn (before the group's room limits them).
static func expected_range(team: Team, s: Soldier) -> Array:
	return [0, roundi(max_pool(team, s))]


## Like expected_range, but only from what the club can know: a player whose potential is still hidden gets the widest
## max across his scouted grade range and the stars it allows (never his true grade).
static func known_range(team: Team, s: Soldier) -> Array:
	return [0, roundi(known_pool(team, s))]


## The widest M across the grades and dev stars the club's scouting leaves open.
static func known_pool(team: Team, s: Soldier) -> float:
	if s.potential_known():
		return max_pool(team, s)
	var r := s.potential_range()
	var hi_star := maxi(int(Soldier.LEGACY_GRADE_TO_DEV[r[1]]), s.dev)
	var m := multipliers(team, s)
	return POOL_BASE * m["age"] * grade_mult(r[1]) * star_mult(hi_star) * m["green"] * m["rehab"] * m["facility"]


## The roll fraction f (0..1) for `star` from one uniform draw `u` (0..1): u picks the bin, its remainder gives the position.
static func sample_fraction(star: int, u: float) -> float:
	var shares: Array = FRAC_BINS[clampi(star, Soldier.DEV_MIN, Soldier.DEV_MAX) - Soldier.DEV_MIN]
	var lo := 0.0
	for i in shares.size():
		var hi: float = lo + shares[i]
		if u < hi or i == shares.size() - 1:
			var pos := clampf((u - lo) / float(shares[i]), 0.0, 1.0)
			return lerpf(FRAC_EDGES[i], FRAC_EDGES[i + 1], pos)
		lo = hi
	return 1.0


## One player's roll: round(M x f) with a single rng.randf() draw. With a `group`, capped at ROOM_OVERFLOW x room x stats.
static func roll_points(team: Team, s: Soldier, rng: RandomNumberGenerator, group := &"") -> int:
	var f := sample_fraction(s.dev, rng.randf())
	var points := maxi(0, roundi(max_pool(team, s) * f))
	if group != &"":
		points = mini(points, int(ROOM_OVERFLOW * room(s, group) * Stats.group_stats(group).size()))
	return points


## The highest rating `group` can reach for `s` (his cap if he has one, else the maximum).
static func ceiling(s: Soldier, group: StringName) -> int:
	return int(s.group_caps.get(group, Stats.MAX_RATING))


## True when `group` cannot take another point: at its ceiling, or every stat in it is at 99.
static func is_maxed(s: Soldier, group: StringName) -> bool:
	if s.group_caps.has(group) and s.group_headroom(group) <= 0:
		return true
	for st in Stats.group_stats(group):
		if int(s.stats[st]) < Stats.MAX_RATING and int(s.stats[st]) < s.stat_cap(st):
			return false
	return true


## Rating points left in `group` before it stops growing: the lower of the group ceiling and the average room under the
## stats' own caps (0 = maxed).
static func room(s: Soldier, group: StringName) -> float:
	var members: Array = Stats.group_stats(group)
	var stat_room := 0.0
	for st in members:
		stat_room += maxi(0, mini(Stats.MAX_RATING, s.stat_cap(st)) - int(s.stats[st]))
	stat_room /= members.size()
	var cap_room := float(ceiling(s, group) - s.group_rating(group))
	return maxf(0.0, minf(stat_room, cap_room))


## How much a camp point in `group` is worth to the player's OVR: the group's share of his role's rating weight per stat
## (camp points are spread over the stats), scaled by how much of ROOM_FULL the group still has left.
static func auto_score(role: Scheme.Role, s: Soldier, group: StringName) -> float:
	var drive := Progression.group_value(role, group) / float(Stats.group_stats(group).size())
	return drive * clampf(room(s, group) / ROOM_FULL, 0.0, 1.0)


## Auto-Set: the group whose points move his role's OVR most, weighted by its room to max. Groups at their ceiling are
## excluded (&"" if every group is maxed).
static func auto_group(team: Team, s: Soldier) -> StringName:
	var slot := team.slot_of(s)
	var role := team.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(s.stats)
	var best: StringName = &""
	var best_v := -INF
	for g in DRILLS:
		if is_maxed(s, g):
			continue
		var v := auto_score(role, s, g)
		if v > best_v:
			best_v = v
			best = g
	return best


## "" if `s` can train `group` for `team`, otherwise the reason.
func check_focus(team: Team, s: Soldier, group: StringName) -> String:
	if not DRILLS.has(group):
		return "Unknown focus group."
	if confirmed.get(team, false):
		return "The camp plan is already confirmed."
	if not team.has_player(s):
		return "%s isn't on your roster or Green Team." % s.full_name()
	if is_maxed(s, group):
		return "%s is maxed out in %s." % [s.full_name(), Stats.GROUP_LABELS[group]]
	return ""


## Picks `group` for `s`. Returns the refusal reason ("" when it worked).
func set_focus(team: Team, s: Soldier, group: StringName) -> String:
	var why := check_focus(team, s, group)
	if why == "":
		focus[s.id] = group
	return why


func clear_focus(s: Soldier) -> void:
	focus.erase(s.id)


## The group `s` will train: his pick, otherwise what Auto-Set would choose.
func group_for(team: Team, s: Soldier) -> StringName:
	if focus.has(s.id) and not is_maxed(s, focus[s.id]):
		return focus[s.id]
	return auto_group(team, s)


func is_confirmed(team: Team) -> bool:
	return confirmed.get(team, false)


func team_results(team: Team) -> Dictionary:
	return results.get(team, {})


func result_for(team: Team, s: Soldier) -> Dictionary:
	return team_results(team).get(s.id, {})


## How many of `team`'s org players have no pick yet.
func unplanned(team: Team) -> int:
	var n := 0
	for s in team.org():
		if not focus.has(s.id) and not is_maxed_all(s):
			n += 1
	return n


static func is_maxed_all(s: Soldier) -> bool:
	for g in DRILLS:
		if not is_maxed(s, g):
			return false
	return true


## Trains one player on `group`. Returns the result dictionary.
func _train(team: Team, s: Soldier, group: StringName, auto: bool, rng: RandomNumberGenerator) -> Dictionary:
	var mult := multipliers(team, s)
	var pool := max_pool(team, s)
	var rolled := roll_points(team, s, rng, group)
	var points := 0
	var capped := s.group_caps.has(group)
	var cap := s.group_cap(group)
	var members: Array = Stats.group_stats(group)
	var before := {}
	var gains := {}
	for st in members:
		before[st] = s.stats[st]
		gains[st] = 0
	var ovr_before := s.best_ovr()
	var blocked := {}
	for i in rolled:
		var open: Array = []
		for st in members:
			if not blocked.has(st) and gains[st] < MAX_STAT_GAIN and s.stats[st] < Stats.MAX_RATING:
				open.append(st)
		if open.is_empty():
			break
		var pick := Progression.pick_gain_stat(open, func(st): return s.stats[st], rng)
		s.stats[pick] += 1
		if capped and s.group_rating(group) > cap:
			s.stats[pick] -= 1
			blocked[pick] = true
			continue
		gains[pick] += 1
		points += 1
	s.log_progress("Training camp: %s" % Stats.GROUP_LABELS[group], gains, ovr_before)
	return {"soldier": s, "group": group, "auto": auto, "gains": gains, "before": before, "points": points, "rolled": rolled,
		"ovr_before": ovr_before, "ovr_after": s.best_ovr(), "dev_up": false, "dev_from": s.dev, "dev_to": s.dev,
		"mult": mult, "max_pool": pool, "ceiling": ceiling(s, group)}


## Confirms the camp for `team`: everyone trains (their pick, or Auto-Set). Returns soldier id -> result.
## Soldiers with every group maxed (or `skip`) train nothing. One-way: a second call does nothing.
func run_all(team: Team, rng: RandomNumberGenerator, skip := Callable()) -> Dictionary:
	if is_confirmed(team):
		return team_results(team)
	var out := {}
	for s in team.org():
		if skip.is_valid() and skip.call(s):
			continue
		var group := group_for(team, s)
		if group == &"":
			continue
		out[s.id] = _train(team, s, group, not focus.has(s.id), rng)
	results[team] = out
	confirmed[team] = true
	_merge_breakout(team)
	return out


## Records a breakout (the soldier's dev star is already raised) and shows it on his camp result.
func apply_breakout(team: Team, info: Dictionary) -> void:
	breakouts[team] = info
	_merge_breakout(team)


func _merge_breakout(team: Team) -> void:
	if not breakouts.has(team) or not results.has(team):
		return
	var info: Dictionary = breakouts[team]
	var s: Soldier = info["soldier"]
	if not results[team].has(s.id):
		return
	var r: Dictionary = results[team][s.id]
	r["dev_up"] = true
	r["dev_from"] = info["from"]
	r["dev_to"] = info["to"]
	for k in ["quote", "standout", "note"]:
		r[k] = info.get(k, "")


## AI camp: Auto-Set for everyone. Career-mode players (the user's own soldier) are left to their camp plan.
func ai_run(team: Team, rng: RandomNumberGenerator) -> void:
	run_all(team, rng, func(s: Soldier) -> bool: return s.player_controlled)
