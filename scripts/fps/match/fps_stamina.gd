class_name FpsStamina
extends RefCounted
## The sim's stamina v2 model (MatchEngine `stamina_v2`, ST_* constants) as pure functions for the career match. Fatigue is 0 (fresh)
## .. 1 (spent); stamina shown to the player is 1 - fatigue. Costs are per 0.5 s sim tick of movement, so the career match converts
## real seconds with TICK_SECONDS and every constant keeps its MatchEngine value (never copied: tuning the sim tunes career).
##
## Movement: standing is free, walking costs ST_WALK, sprinting ST_SPRINT, a burst fired on the move ST_FIRE_MOVE (per ROUNDS_PER_BURST
## shots here), a death ST_DEATH, all times (1 - Endurance / 110). A respawn keeps ST_RESPAWN of it, a Sudden Death round 0.6.
## At a game break those who played keep ST_PLAYED_RECOVERY, those on the bench ST_BENCH_RECOVERY.


## Everything is off when stamina v2 or the franchise Stamina setting is off (nobody tires, nothing to swap for).
static func enabled() -> bool:
	return MatchEngine.stamina_v2 and Conditioning.stamina_enabled


## (1 - Endurance / 110): how much of a cost he pays. `endurance` is his rating.
static func endurance_scale(endurance: float) -> float:
	return maxf(0.0, 1.0 - endurance / 110.0)


## Fatigue added by moving for `seconds` (walking, or sprinting).
static func move_cost(endurance: float, seconds: float, sprinting: bool) -> float:
	return (MatchEngine.ST_SPRINT if sprinting else MatchEngine.ST_WALK) * endurance_scale(endurance) * seconds / MatchEngine.TICK_SECONDS


## Fatigue added by one shot fired while moving (the sim charges a burst of ROUNDS_PER_BURST rounds once).
static func fire_move_cost(endurance: float) -> float:
	return MatchEngine.ST_FIRE_MOVE * endurance_scale(endurance) / float(MatchEngine.ROUNDS_PER_BURST)


static func death_cost(endurance: float) -> float:
	return MatchEngine.ST_DEATH * endurance_scale(endurance)


static func after_respawn(fatigue: float) -> float:
	return fatigue * MatchEngine.ST_RESPAWN


## Between Sudden Death rounds (the sim's 0.6, "partial recovery").
static func after_round(fatigue: float) -> float:
	return fatigue * 0.6


## At a game break: `played` = he was on the floor for the game that just ended.
static func after_break(fatigue: float, played: bool) -> float:
	return fatigue * (MatchEngine.ST_PLAYED_RECOVERY if played else MatchEngine.ST_BENCH_RECOVERY)


## No sprinting at or above ST_SPRINT_CAP fatigue.
static func sprint_locked(fatigue: float) -> bool:
	return fatigue >= MatchEngine.ST_SPRINT_CAP


## Pace multiplier (the sim's _step_rate: 1 - 0.3 x fatigue).
static func pace_mult(fatigue: float) -> float:
	return 1.0 - fatigue * 0.3


## The sim's Combatant.condition for a game: his weekly condition, less ST_STAT_PENALTY x the fatigue he starts it with.
static func game_condition(soldier: Soldier, fatigue: float) -> float:
	return (1.0 - Conditioning.penalty(soldier.fatigue)) * (1.0 - MatchEngine.ST_STAT_PENALTY * fatigue)


## His ratings for one game: effective stats, with the stats fatigue touches (MatchEngine.FATIGUE_STATS) scaled by the condition.
static func game_stats(soldier: Soldier, fatigue: float) -> Dictionary:
	var out: Dictionary = soldier.effective_stats().duplicate()
	if not enabled():
		return out
	var cond := game_condition(soldier, fatigue)
	if cond < 1.0:
		for st in MatchEngine.FATIGUE_STATS:
			out[st] = clampi(roundi(float(out[st]) * cond), 1, 110)
	return out
