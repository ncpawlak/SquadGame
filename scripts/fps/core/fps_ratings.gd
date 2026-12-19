class_name FpsRatings
extends RefCounted
## The rating map for the 3D game: every rating's effect in one place, as plain static functions so tests and the HUD need no
## scene. Ratings are 0-99. A rating never aims for you: it shrinks the penalty for human mistakes (spread, climb, flinch).
## Each function returns a multiplier or a small number; the callers (FpsWeapon, FpsPlayer, FpsBot, FpsHud) apply them.
##
##   Accuracy   short/medium/long -> base spread by distance      (FpsWeapon.base_spread)
##   Grouping   how fast the crosshair opens and how slowly it closes      expand_mult, recover_mult
##   Sway       how far the crosshair climbs while firing                  climb_mult (and idle sway, moving spread)
##   Reload     reload time, shown as the ring around the crosshair        FpsWeapon.reload_time
##   Speed      walk and, more, sprint speed; fast movers are slightly harder to hurt   graze_mult
##   Agility    acceleration: how soon he is back to pace after a turn, a stop or a start   accel
##   Strength   his health pool: 200 + Strength (every round does flat damage)   max_health
##   Endurance  stamina; lingering fatigue that opens the crosshair         fatigue_gain, fatigue_spread_mult
##   Awareness  how far you sense enemies (edge ticks), hit direction      awareness_radius
##   Composure  how much being shot at shakes the crosshair                flinch_scale, suppress_spread_mult
##   Teamwork   better stats near teammates                                team_bonus
##   Anchor     holding the hill: less damage taken, steadier             anchor_damage_mult, anchor_spread_mult
##   Breach     attacking a held hill: better aim and damage              breach_spread_mult, breach_damage_mult
##   Obj IQ     how much the hill readout tells you                       intel_level
## The live AI under physical fire (watch, PLAY) gets the same map through Shooter's live cone (PilotFire.skill_mult).

const HILL_NEAR_M := 14.0  ## a teammate this close counts for the teamwork bonus


static func norm(stats: Dictionary, id: StringName) -> float:
	return clampf(float(stats.get(id, 50)) / 99.0, 0.0, 1.0)


# --- handling ------------------------------------------------------------------------------

## Bloom added per shot: the worse the grouping, the quicker the crosshair opens. 1.6x at 0, 0.6x at 99.
static func expand_mult(stats: Dictionary) -> float:
	return lerpf(1.6, 0.6, norm(stats, Stats.GROUPING))


## How fast the crosshair closes again: the worse the grouping, the slower. 0.5x at 0, 1.5x at 99.
static func recover_mult(stats: Dictionary) -> float:
	return lerpf(0.5, 1.5, norm(stats, Stats.GROUPING))


## Muzzle climb while firing: the worse the sway, the more the crosshair rises. 1.8x at 0, 0.3x at 99.
static func climb_mult(stats: Dictionary) -> float:
	return lerpf(1.8, 0.3, norm(stats, Stats.SWAY))


# --- physicality ---------------------------------------------------------------------------

## Walk speed (m/s) from Speed: 3.8 at 0, 5.0 at 99 (FpsPlayer.WALK_SPEED is Speed 50's).
static func walk_speed(stats: Dictionary) -> float:
	return lerpf(3.8, 5.0, norm(stats, Stats.SPEED))


## Sprint speed (m/s) from Speed: 5.6 at 0, 8.8 at 99.
static func sprint_speed(stats: Dictionary) -> float:
	return lerpf(5.6, 8.8, norm(stats, Stats.SPEED))


## Acceleration (m/s^2 toward the wanted velocity) from Agility: 6 at 0, 26 at 99. A turn, a reversal or a start costs
## pace until he has accelerated back to it, about four times sooner at 99 than at 0.
static func accel(stats: Dictionary) -> float:
	return lerpf(6.0, 26.0, norm(stats, Stats.AGILITY))


const HP_BASE := LivePace.HP_BASE
const DAMAGE_MULT := LivePace.DAMAGE_MULT

## His health pool: base plus his Strength rating. A round does the same damage to anyone.
static func max_health(stats: Dictionary) -> float:
	return LivePace.health_for(float(stats.get(Stats.STRENGTH, 50)))


## Fatigue (0..1) gained per second of sprinting; endurance slows it. About 0.045 at 0, 0.012 at 99.
static func fatigue_gain(stats: Dictionary) -> float:
	return lerpf(0.045, 0.012, norm(stats, Stats.ENDURANCE))


## Fatigue lost per second when not sprinting (endurance helps you recover): 0.03 at 0, 0.07 at 99.
static func fatigue_recover(stats: Dictionary) -> float:
	return lerpf(0.03, 0.07, norm(stats, Stats.ENDURANCE))


## A tired soldier's spread: up to +40% at full fatigue.
static func fatigue_spread_mult(fatigue: float) -> float:
	return 1.0 + clampf(fatigue, 0.0, 1.0) * 0.4


## A fast soldier is slightly harder to hurt: a damage multiplier of 1.0 down to 0.92, scaled by how fast he is moving.
static func graze_mult(stats: Dictionary, move_fraction: float) -> float:
	var s := norm(stats, Stats.SPEED)
	return 1.0 - clampf((s - 0.6) / 0.4, 0.0, 1.0) * 0.08 * clampf(move_fraction, 0.0, 1.0)


# --- mentality -----------------------------------------------------------------------------

## How far (metres) awareness lets you sense an enemy: 10 at 0, 32 at 99.
static func awareness_radius(stats: Dictionary) -> float:
	return lerpf(10.0, 32.0, norm(stats, Stats.AWARENESS))


## Scales the crosshair kick and shake when you take fire: 1.5x at 0, 0.4x at 99.
static func flinch_scale(stats: Dictionary) -> float:
	return lerpf(1.5, 0.4, norm(stats, Stats.COMPOSURE))


## Spread multiplier while under fire. `suppression` 0..1.5 builds when you are hit or shot near.
static func suppress_spread_mult(stats: Dictionary, suppression: float) -> float:
	return 1.0 + clampf(suppression, 0.0, 1.5) * 0.7 * flinch_scale(stats)


## Teamwork: stats get better the closer teammates are. `distances` are metres to living teammates.
## Returns 0 (alone) up to about 0.12 (two or more close, teamwork 99): a fractional bonus.
static func team_bonus(stats: Dictionary, distances: Array) -> float:
	var near := 0.0
	for d in distances:
		var dd := float(d)
		if dd <= HILL_NEAR_M:
			near += 1.0 - dd / (HILL_NEAR_M * 1.4)
	return clampf(near / 2.0, 0.0, 1.0) * lerpf(0.03, 0.12, norm(stats, Stats.TEAMWORK))


# --- objective -----------------------------------------------------------------------------

## On the hill: damage taken. 1.0 at 0, 0.65 at 99 (the sim's 35%).
static func anchor_damage_mult(stats: Dictionary) -> float:
	return 1.0 - norm(stats, Stats.ANCHOR) * 0.35


## On the hill: spread. 1.1 at 0 (shaky), 0.8 at 99.
static func anchor_spread_mult(stats: Dictionary) -> float:
	return lerpf(1.1, 0.8, norm(stats, Stats.ANCHOR))


## Attacking enemies that hold the hill (you are off it, they are on it): spread 1.05 at 0, 0.8 at 99.
static func breach_spread_mult(stats: Dictionary) -> float:
	return lerpf(1.05, 0.8, norm(stats, Stats.BREACH))


## ...and damage 0.95 at 0, up to 1.15 at 99.
static func breach_damage_mult(stats: Dictionary) -> float:
	return lerpf(0.95, 1.15, norm(stats, Stats.BREACH))


## What the hill readout shows: 0 a marker only, 1 plus who holds it, 2 plus the exact timers.
static func intel_level(stats: Dictionary) -> int:
	var iq := float(stats.get(Stats.OBJ_IQ, 50))
	if iq < 45.0:
		return 0
	if iq < 72.0:
		return 1
	return 2
