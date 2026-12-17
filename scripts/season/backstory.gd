class_name Backstory
extends RefCounted
## Career-mode starting stories (#141): chosen at creation, each trades one thing for another. A story sets the starting dev
## stars, a cap offset on every group, the cost of earning
## stars, the starting brand and sponsor interest, and a few starting extras. Nobody picks "4 stars"; the story is the pick.

const PHENOM := &"phenom"
const BALANCED := &"balanced"
const LATE := &"late"
const WALKON := &"walkon"
const ORDER: Array[StringName] = [PHENOM, BALANCED, LATE, WALKON]
const DEFAULT := BALANCED
## The highest star count a story can start at (stars above this are earned).
const MAX_START := 3
## Starting-interest bonuses fade by this much each season in the league (like a prospect's draft slot).
const HEAT_FADE := 0.25

const DEFS := {
	PHENOM: {"name": "Phenom", "stars": 3, "caps": -6, "cost": 1.0, "brand": 15.0, "heat": 14.0, "points": 0, "morale": 0.0,
		"blurb": "A can't-miss name before you ever play a game. You grow fast and the sponsors call early, but your ceiling is lower, so you peak sooner and lower."},
	BALANCED: {"name": "Graduated Class", "stars": 2, "caps": 0, "cost": 1.0, "brand": 0.0, "heat": 0.0, "points": 0, "morale": 0.0,
		"blurb": "An ordinary route in: solid prospect, normal ceilings, normal costs. The baseline everything else is measured against."},
	LATE: {"name": "Late bloomer", "stars": 1, "caps": 5, "cost": 0.75, "brand": 0.0, "heat": 0.0, "points": 0, "morale": 0.0,
		"blurb": "Slow out of the gate, with the highest ceilings and cheaper stars. A long road: you get there late, and only if you keep at it."},
	WALKON: {"name": "Walk-on", "stars": 1, "caps": 0, "cost": 1.0, "brand": 0.0, "heat": -10.0, "points": 6, "morale": 8.0,
		"blurb": "Nobody's idea of a prospect. Few sponsors early, but you arrive with extra skill points and a chip on your shoulder."},
}


## The start-pick and create screens' short scenario: where this start puts you and what the league expects of you.
const SCENARIO := {
	PHENOM: "Five-star recruit. Scouts have filmed you since you were fifteen and every front office already has a file. You'll go early, the cameras follow you, and anything short of a starring role is a bust.",
	BALANCED: "Graduated with your academy class. Solid tape, honest coaches' reports, a name some scouts circle. Expect a mid-round call and a real fight for minutes.",
	LATE: "You grew into your frame late. Raw today, but nobody knows how high the ceiling goes. Cheaper to develop; teams gamble on you in the later rounds.",
	WALKON: "No academy, no agent, no film. You paid your own way into the combine. Nobody expects you to be drafted. Prove them wrong, or fight for a spot in free agency.",
}
## Where the scouts project each start to go on draft night (flavour only; the draft itself decides).
const PROJECTION := {PHENOM: "Projected: Round 1", BALANCED: "Projected: Rounds 2-3", LATE: "Projected: Rounds 3-5", WALKON: "Projected: Undrafted"}


static func find(id: StringName) -> Dictionary:
	return DEFS.get(id, DEFS[DEFAULT])


static func story_name(id: StringName) -> String:
	return String(find(id)["name"])


static func scenario(id: StringName) -> String:
	return String(SCENARIO.get(id, SCENARIO[DEFAULT]))


static func projection(id: StringName) -> String:
	return String(PROJECTION.get(id, PROJECTION[DEFAULT]))


## The effect lines shown on the creation screen: Array of [text, tone] with tone +1 good, -1 bad, 0 neutral.
static func effects(id: StringName) -> Array:
	var d := find(id)
	var out: Array = []
	out.append(["Starts with %d dev star%s" % [int(d["stars"]), "" if int(d["stars"]) == 1 else "s"], 1 if int(d["stars"]) >= 2 else -1])
	var caps := int(d["caps"])
	out.append(["Ratings ceilings %s" % ("normal" if caps == 0 else "%+d on every group" % caps), 0 if caps == 0 else (1 if caps > 0 else -1)])
	var cost := float(d["cost"])
	out.append(["Stars cost %s" % ("the normal study points" if is_equal_approx(cost, 1.0) else "%d%% fewer study points" % roundi((1.0 - cost) * 100.0)), 0 if is_equal_approx(cost, 1.0) else 1])
	if float(d["brand"]) > 0.0:
		out.append(["Starts with %d brand and early sponsor interest" % roundi(float(d["brand"])), 1])
	if float(d["heat"]) < 0.0:
		out.append(["Sponsors are slow to notice you at first", -1])
	if int(d["points"]) > 0:
		out.append(["+%d starting skill points" % int(d["points"]), 1])
	if float(d["morale"]) > 0.0:
		out.append(["Starts hungry: morale +%d" % roundi(float(d["morale"])), 1])
	return out


## Starting dev stars: exactly the story's number (1..MAX_START). The hidden talent shows up in where he lands inside his
## combine bands and in his ceilings, never in the star count, so the story's promise is what you start with.
static func start_stars(id: StringName, _talent: int = 0) -> int:
	return clampi(int(find(id)["stars"]), Soldier.DEV_MIN, MAX_START)


## Cap points added to every group's rolled room.
static func cap_offset(id: StringName) -> int:
	return int(find(id)["caps"])


## Multiplier on the study points a star costs.
static func cost_mult(s: Soldier) -> float:
	if s == null or s.backstory == &"":
		return 1.0
	return float(find(s.backstory)["cost"])


## Sponsor interest from the story, fading each season in the league.
static func heat_bonus(s: Soldier, seasons_in: int) -> float:
	if s == null or s.backstory == &"":
		return 0.0
	return float(find(s.backstory)["heat"]) * maxf(0.0, 1.0 - HEAT_FADE * float(seasons_in))


## One-time extras, applied once when the combine locks in (after the caps are rolled).
static func apply_start(s: Soldier) -> void:
	if s.backstory == &"":
		return
	var d := find(s.backstory)
	s.brand = minf(WeeklyPlan.BRAND_MAX, s.brand + float(d["brand"]))
	s.skill_points += int(d["points"])
	if float(d["morale"]) > 0.0:
		s.add_morale(float(d["morale"]))
