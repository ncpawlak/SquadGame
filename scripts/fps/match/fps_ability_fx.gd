class_name FpsAbilityFx
extends RefCounted
## The 25 abilities (scripts/core/abilities.gd) in the first-person match, as the sim applies them (MatchEngine._ability_hit_mult,
## _fire, _start_reload, _score_hill): always-positive effects, situational effects that only apply while the situation holds,
## the shooter's combined bonus capped at Abilities.HIT_CAP and the target's combined cut floored at Abilities.GUARD_CAP, per shot.
##
## No random rolls here. The 3D weapon has no hit chance to roll, so a hit-chance multiplier m shrinks the spread cone by 1/m
## (see spread_mult); the other effects map to the weapon's own knobs (reload time, headshot chance, fatigue, moving aim).
## All tiers come from Abilities.active_tiers (empty while Abilities.effects_enabled is false).


## Seconds, from the sim's tick constants.
static func opening_s() -> float:
	return float(MatchEngine.OPENING_TICKS) * MatchEngine.TICK_SECONDS


static func retake_s() -> float:
	return float(MatchEngine.RETAKE_TICKS) * MatchEngine.TICK_SECONDS


static func save_window_s() -> float:
	return float(MatchEngine.SAVE_WINDOW_TICKS) * MatchEngine.TICK_SECONDS


static func t(tiers: Dictionary, id: StringName) -> int:
	return int(tiers.get(id, 0))


## The shooter's bonus times the target's cut for one shot (the sim's _ability_hit_mult).
## ctx (all optional, default false/0/far):
##   shooter, target: tier dictionaries ({id: tier}); band (&"short"/&"medium"/&"long");
##   since_spawn_s, fresh (first burst after spawn or reload), flanked, outnumbered;
##   koth, on_point, goes_point, target_on_point, since_hill_lost_s; late;
##   leader (best Field General tier among living squadmates), backed (a squadmate has the same target),
##   saves (a squadmate was nearly killed by this target a moment ago);
##   target_moving, target_in_cover, target_reloading.
static func hit_mult(ctx: Dictionary) -> float:
	var sh: Dictionary = ctx.get("shooter", {})
	var tg: Dictionary = ctx.get("target", {})
	if sh.is_empty() and tg.is_empty() and int(ctx.get("leader", 0)) == 0:
		return 1.0
	var up := 1.0
	var band: StringName = ctx.get("band", &"medium")
	if band != &"long":
		up *= 1.0 + Abilities.POWER[t(sh, &"frontline_warrior")]
	else:
		up *= 1.0 + Abilities.POWER[t(sh, &"marksman")]
	if float(ctx.get("since_spawn_s", 999.0)) <= opening_s():
		up *= 1.0 + Abilities.POWER[t(sh, &"opening_strike")]
	if ctx.get("fresh", false):
		up *= 1.0 + Abilities.POWER[t(sh, &"gunslinger")] * 1.5
	var flanked: bool = ctx.get("flanked", false)
	if flanked:
		up *= 1.0 + Abilities.POWER[t(sh, &"flanker")]
	if ctx.get("outnumbered", false):
		up *= 1.0 + Abilities.POWER[t(sh, &"clutch")] * 1.5
	if ctx.get("koth", false):
		if ctx.get("on_point", false):
			up *= 1.0 + Abilities.POWER[t(sh, &"king_of_the_hill")]
		elif ctx.get("goes_point", false) and ctx.get("target_on_point", false):
			up *= 1.0 + Abilities.POWER[t(sh, &"hill_breaker")]
		if float(ctx.get("since_hill_lost_s", 999.0)) <= retake_s():
			up *= 1.0 + Abilities.POWER[t(sh, &"retaker")]
	if ctx.get("late", false):
		up *= 1.0 + Abilities.POWER[t(sh, &"closer")]
	up *= 1.0 + Abilities.POWER[maxi(t(sh, &"field_general"), int(ctx.get("leader", 0)))] * 0.4
	if ctx.get("backed", false):
		up *= 1.0 + Abilities.POWER[t(sh, &"crossfire_partner")]
	if ctx.get("saves", false):
		up *= 1.0 + Abilities.POWER[t(sh, &"guardian_angel")]
	var guard := 1.0
	if ctx.get("target_moving", false):
		guard *= 1.0 - Abilities.GUARD[t(tg, &"ghost")]
	if ctx.get("target_in_cover", false):
		guard *= 1.0 - Abilities.GUARD[t(tg, &"cover_specialist")]
	var sense := t(tg, &"sixth_sense")
	if sense > 0:
		if ctx.get("target_reloading", false):
			guard *= 1.0 - 0.2 * Abilities.FRAC[sense]
		if flanked:
			guard *= 1.0 - (MatchEngine.FLANK_ACC_MULT - 1.0) * Abilities.FRAC[sense]
	if flanked:
		guard *= 1.0 - Abilities.GUARD[t(tg, &"flanker")] * 0.7
	return clampf(up, 1.0, Abilities.HIT_CAP) * clampf(guard, Abilities.GUARD_CAP, 1.0)


## Follow-up bullets of a burst (the sim's follow_mult factor).
static func follow_mult(sh: Dictionary) -> float:
	return 1.0 + Abilities.POWER[t(sh, &"suppressor")]


## Spread-cone multiplier for a hit-chance multiplier `m` (m > 1 = a tighter cone).
static func spread_mult(m: float) -> float:
	return 1.0 / maxf(m, 0.01)


## Reload time multiplier (Quick Hands).
static func reload_mult(sh: Dictionary) -> float:
	return 1.0 - Abilities.RELOAD_CUT[t(sh, &"quick_hands")]


## Extra headshot chance per hit (Headhunter), scaled like the sim's per-bullet roll.
static func headshot_bonus(sh: Dictionary) -> float:
	return Abilities.HEADSHOT[t(sh, &"headhunter")] * MatchEngine.BULLET_DAMAGE_SCALE


## Share of the movement spread he shrugs off (Run & Gun).
static func move_cut(sh: Dictionary) -> float:
	return Abilities.FRAC[t(sh, &"run_and_gun")]


## Share of the fatigue penalty he shrugs off (Marathoner).
static func fatigue_cut(sh: Dictionary) -> float:
	return Abilities.FRAC[t(sh, &"marathoner")]


## Damage taken multiplier below half health (Stand Fast).
static func damage_taken_mult(sh: Dictionary, hp: float) -> float:
	if hp < 50.0:
		return 1.0 - Abilities.GUARD[t(sh, &"stand_fast")]
	return 1.0


## Extra hold time banked per second on the point (Point Controller): the best of the soldiers on it.
static func hold_pressure(on_point_tiers: Array) -> float:
	var p := 0.0
	for tiers: Dictionary in on_point_tiers:
		p = maxf(p, Abilities.POWER[t(tiers, &"point_controller")])
	return p
