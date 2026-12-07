class_name FpsFight
extends RefCounted
## The sim's fight behaviours (docs/advanced-soldier-ai.md, MatchEngine `fight_*`) for the career match, as pure functions: the
## per-soldier constants from the same ratings through the same curve (Combatant.setup_fight), the shot chance (shot_chance),
## the team mood (_update_mood). FpsRoleBrain holds the per-bot state and FpsBot acts on it.
##
## Every constant is read from MatchEngine (static vars the tuning tools set), never copied. `flags()` honours the sim's switches
## (`legacy_fight` / `legacy_combat` turn them all off).

## Reference shot chance a settle pause is scaled against: a steady mover at mid range (about 0.17) rounded up. A soldier whose
## chance is higher than this pauses less between bursts, one whose chance is lower pauses more (settle_scale).
const REF_CHANCE := 0.2
const SETTLE_MIN := 0.3
const SETTLE_MAX := 3.0


## Which behaviours are on, with the sim's names.
static func flags() -> Dictionary:
	var on := not MatchEngine.legacy_fight and not MatchEngine.legacy_combat
	return {
		"states": on and MatchEngine.fight_states, "rate": on and MatchEngine.fight_rate,
		"strafe": on and MatchEngine.fight_strafe, "cq": on and MatchEngine.fight_cq,
		"mood": on and MatchEngine.fight_mood, "health": on and MatchEngine.fight_health,
		"react": on and MatchEngine.fight_react, "cover": on and MatchEngine.fight_cover,
	}


## 0 (weak) .. 1 (elite): the smooth rating curve every fight constant goes through.
static func curve(rating: float) -> float:
	return smoothstep(MatchEngine.FIGHT_CURVE_LO, MatchEngine.FIGHT_CURVE_HI, rating / 100.0)


static func _r(stats: Dictionary, id: StringName) -> float:
	return float(stats.get(id, 50))


## Combatant.setup_fight for a soldier's ratings: Dictionary of the derived constants.
static func derive(stats: Dictionary, role: int) -> Dictionary:
	var co := curve(_r(stats, Stats.COMPOSURE))
	var fire := curve(_r(stats, Stats.RELOAD)) * 0.4 + curve(_r(stats, Stats.GROUPING)) * 0.3 + co * 0.3
	var ag := curve(_r(stats, Stats.AGILITY))
	var aw := curve(_r(stats, Stats.AWARENESS))
	var cq_skill := co * 0.5 + curve(_r(stats, Stats.STRENGTH)) * 0.3 + ag * 0.2
	var d := {
		"rate_mult": lerpf(MatchEngine.RATE_SKILL_MIN, MatchEngine.RATE_SKILL_MAX, fire),
		"close_gain": lerpf(MatchEngine.CLOSE_GAIN_MIN, MatchEngine.CLOSE_GAIN_MAX, fire),
		"react_floor": lerpf(MatchEngine.REACT_FLOOR_MIN, MatchEngine.REACT_FLOOR_MAX, fire),
		"commit_ticks": roundi(lerpf(MatchEngine.COMMIT_MIN_TICKS, MatchEngine.COMMIT_MAX_TICKS, co)),
		"strafe_duty": lerpf(MatchEngine.STRAFE_DUTY_MIN, MatchEngine.STRAFE_DUTY_MAX, curve(_r(stats, Stats.SWAY)) * 0.6 + ag * 0.4),
		"strafe_speed": MatchEngine.STRAFE_SPEED_MULT * (0.8 + 0.4 * ag),
		"cq_break_hp": lerpf(MatchEngine.CQ_BREAK_HP_HIGH, MatchEngine.CQ_BREAK_HP_LOW, cq_skill),
		"cq_target": 1.0 + (MatchEngine.CQ_TARGET_MULT - 1.0) * (0.4 + 0.6 * co),
		"mood_iq": curve(_r(stats, Stats.OBJ_IQ)),
		"retreat_hp": lerpf(MatchEngine.HEALTH_RETREAT_HIGH, MatchEngine.HEALTH_RETREAT_LOW, co),
		"ammo_call": roundi(MatchEngine.AMMO_CALL_MAX * aw * (1.0 - 0.5 * curve(_r(stats, Stats.RELOAD)))),
		"react_delay": roundi(MatchEngine.REACT_DELAY_MAX * (1.0 - aw)),
		"surprise_ticks": roundi(MatchEngine.SURPRISE_TICKS * (1.0 - 0.7 * aw)),
		"cover_sense": 0.5 * aw + 0.3 * curve(_r(stats, Stats.OBJ_IQ)) + 0.2 * co,
		"plant": 0.6 + 0.8 * curve(_r(stats, Stats.SWAY)),
		"aw_rating": _r(stats, Stats.AWARENESS),
		"engage_mod": float(Scheme.ROLE_BEHAVIOUR[role]["engage_mod"]),
	}
	return d


## MatchEngine.shot_chance without the target's Agility factor (nothing to roll in 3D): the chance per tick that a soldier standing
## as he is gets a burst off at an enemy `dist` metres away. `still`: in cover or planted. `slowed`: reacting or surprised.
static func shot_chance(d: Dictionary, dist: float, still: bool, slowed := false, rate_on := true) -> float:
	var engage := MatchEngine.BASE_ENGAGE * (1.0 + float(d["engage_mod"])) * (1.0 + (float(d["aw_rating"]) - 60.0) * 0.006)
	if still:
		engage *= MatchEngine.PEEK_ENGAGE_MULT
	var long := dist >= MatchEngine.MEDIUM_RANGE_MAX
	if long:
		engage *= MatchEngine.LONG_RANGE_ENGAGE_MULT
	if rate_on:
		engage *= MatchEngine.RATE_BASE_MULT * float(d["rate_mult"])
		if long:
			engage *= MatchEngine.FAR_RATE_MULT
		if dist < MatchEngine.CLOSE_FADE_M:
			engage *= 1.0 + (MatchEngine.CLOSE_RANGE_MULT - 1.0) * float(d["close_gain"]) * (1.0 - smoothstep(0.0, MatchEngine.CLOSE_FADE_M, dist))
		if dist < MatchEngine.REACT_RANGE:
			engage = maxf(engage, float(d["react_floor"]))
	if slowed and rate_on:
		engage *= MatchEngine.REACT_FIRE_MULT
	return clampf(engage, 0.01, 0.90)


## Multiplier on the pause between bursts: a higher shot chance than REF_CHANCE shortens it, a lower one stretches it.
static func settle_scale(chance: float) -> float:
	return clampf(REF_CHANCE / maxf(chance, 0.01), SETTLE_MIN, SETTLE_MAX)


## Planted and aiming (in cover or standing his ground): the sim's accuracy bonus as a hit multiplier.
static func plant_mult(d: Dictionary) -> float:
	return 1.0 + MatchEngine.PLANT_ACC_BONUS * float(d["plant"])


## Hit multiplier against a target who side-stepped a moment ago (STRAFE_DODGE x his Agility).
static func strafe_dodge_mult(target_agility: float) -> float:
	return 1.0 - MatchEngine.STRAFE_DODGE * clampf(target_agility / 100.0, 0.2, 1.0)


## Each side leads (+) or trails (-) on what decides the game, -1..1, stronger as the game goes on (MatchEngine._update_mood).
## `scores`: TDM points, KOTH hold seconds, or Sudden Death rounds won.
static func mood(mode: StringName, scores: Array, team: int) -> float:
	var goal := 1.0
	match mode:
		MatchEngine.MODE_TDM:
			goal = float(MatchEngine.TDM_POINTS_TO_WIN)
		MatchEngine.MODE_KOTH:
			goal = MatchEngine.KOTH_HOLD_TO_WIN_S
		_:
			goal = float(MatchEngine.ROUNDS_TO_WIN)
	var progress := clampf(maxf(float(scores[0]), float(scores[1])) / goal, 0.0, 1.0)
	return clampf((float(scores[team]) - float(scores[1 - team])) / goal * MatchEngine.MOOD_SCALE, -1.0, 1.0) * (0.3 + 0.7 * progress)


## How far he closes before he stops and fights: his role standoff, scaled by the mood when he reads the score
## (Objective IQ), and for a soldier committed to the fight at least his FIGHT_HOLD_M.
static func hold_distance(role: int, standoff: float, committed: bool, mood_value: float, mood_iq: float, mood_on: bool) -> float:
	var s := standoff
	if mood_on and s > 0.0:
		s *= 1.0 + MatchEngine.MOOD_HOLD * mood_value * mood_iq
	if committed and s > 0.0:
		s = maxf(s, float(MatchEngine.FIGHT_HOLD_M[role]))
	return s
