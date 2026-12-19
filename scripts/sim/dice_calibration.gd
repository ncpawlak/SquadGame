class_name DiceCalibration
extends RefCounted
## Dice calibration (Phase 9: tools/calibrate_dice.gd, tests/dice_calibration_tests.gd). Only the dice read these: a burst
## rolled here rather than flown in the 3D match (live fire never reads them, and legacy_combat keeps the old dice), fitted so a
## simulated game plays out like the same game watched fully physical (tempo, hit rate by range, headshot share, hits to kill).
## DICE_ENGAGE_MULT scales the shot chance; DICE_BAND_HIT the hit roll by range band; DICE_HEAD_MULT the headshot chance and
## DICE_HEAD_DMG what a headshot does (live: the head region's x2); DICE_DAMAGE_MULT every round's damage. DICE_MODE_* trim the hit
## roll and shot chance per mode. The DICE_TILT_* dicts (rating -> coefficient) re-weigh a rating's dice effect to its live size, as a
## factor 1 + coef * (rating - 60) / 100 (neutral at 60): _FIRE the shooter's shot chance, _HIT his hit roll, _DODGE the target's
## (positive: a higher rating is harder to hit), _HEAD the shooter's headshot chance.
## Fitted against tests/baselines/live_calibration.json (identity: 1.0 multipliers, empty tilts, DICE_HEAD_DMG 2.2): the old dice
## hit far too often up close (short band ~30% vs live ~13%), took too few heads (7.5% vs 13-15%) and killed in ~40% fewer rounds;
## and it overstated grouping, composure, speed, agility, reload and endurance while understating awareness and teamwork.
static var DICE_ENGAGE_MULT := 1.5
static var DICE_BAND_HIT := {&"short": 0.46, &"medium": 0.74, &"long": 1.12}
static var DICE_MODE_HIT := {&"tdm": 1.0, &"koth": 0.755, &"sudden_death": 0.975}
static var DICE_MODE_ENGAGE := {&"tdm": 0.8, &"koth": 1.0, &"sudden_death": 0.9}
static var DICE_HEAD_MULT := 1.95
static var DICE_HEAD_DMG := 2.0
static var DICE_DAMAGE_MULT := 0.76
static var DICE_TILT_FIRE := {}
static var DICE_TILT_HIT := {&"grouping": -0.38, &"short_acc": 0.2, &"long_acc": -0.07, &"sway": -0.06, &"reload": -0.22,
	&"strength": -0.1, &"endurance": -0.2, &"awareness": 0.25, &"composure": -0.42, &"teamwork": 0.3}
static var DICE_TILT_DODGE := {&"speed": -0.45, &"agility": -0.2, &"toughness": 0.15}
static var DICE_TILT_HEAD := {&"grouping": -0.46}

## One DICE_TILT_* dict's factor for combatant `c`'s ratings (1.0 when the dict is empty).
static func tilt(tilt_dict: Dictionary, c: MatchEngine.Combatant) -> float:
	var m := 1.0
	for s: StringName in tilt_dict:
		m *= 1.0 + float(tilt_dict[s]) * (c.stat(s) - 60.0) / 100.0
	return maxf(0.1, m)

## The dice's extra shot-chance factor for `c` (1.0 under legacy_combat).
static func engage_mult(c: MatchEngine.Combatant, mode: StringName, legacy: bool) -> float:
	return 1.0 if legacy else DICE_ENGAGE_MULT * DICE_MODE_ENGAGE[mode] * tilt(DICE_TILT_FIRE, c)


## One dice burst's factors from `c` at `target`: [hit roll, damage, headshot chance, headshot damage] (legacy: the old dice).
static func burst(c: MatchEngine.Combatant, target: MatchEngine.Combatant, band: StringName, mode: StringName, legacy: bool) -> PackedFloat64Array:
	if legacy:
		return PackedFloat64Array([1.0, 1.0, 1.0, 2.2])
	return PackedFloat64Array([DICE_BAND_HIT[band] * DICE_MODE_HIT[mode] * tilt(DICE_TILT_HIT, c) / tilt(DICE_TILT_DODGE, target), DICE_DAMAGE_MULT,
			DICE_HEAD_MULT * tilt(DICE_TILT_HEAD, c), DICE_HEAD_DMG])