class_name Shooter
extends RefCounted
## How a soldier shoots, from his ratings and the moment. Shared by every live-fire AI (PLAY's PilotFire, the career and
## combine FpsBot) and, for the composure pressure, by the person's own rifle (FpsWeapon.suppression), so being shot at
## works the same on everyone. Plain static functions: no scene, no state (the callers keep the meter and the walk).
##
## Fire policy (policy()): a man close, panicked or rattled holds the trigger down (AUTO); at mid range he fires bursts of
## 3-5 rounds (BURST, longer with better Grouping and Sway, the rest between them shorter with Awareness); at long range,
## or when he groups well and is calm, he taps controlled pairs (TAP; a loose grouper taps threes).
## Recoil walk (recoil_step()): every round of a string climbs and wanders a little more off the first, by his Sway.
## Target point (pick_point()): he shoots what he can see of the target: the chest, else the head over the crate, else the
## elbow past the wall. He never fires through a teammate.
## Composure pressure (add_pressure(), decay()): 0..MAX_PRESSURE. Rounds near his head (< NEAR_MISS_M) and hits build it,
## it ebbs over time; Composure and Toughness resist it. It widens his cone (cone_mult()), pushes him to spray (policy())
## or to duck (duck_chance()), and for the person shakes the crosshair and closes the screen edges (FpsWeapon, the HUDs).
## The live AI cone (aim_mult() .. team_mult(); PilotFire.skill_mult): on top of the engine's hit chance, his Accuracy for
## the range, his Grouping through a string (and a marksman's head aim), his Sway firing on the move, his Toughness hurt,
## the target's Agility and Speed on the move and his Teamwork with friends close widen or tighten each round's cone, so
## every rating shows up where the rounds land. His Injury sets the limp a leg wound leaves (limp_rate()).

const AUTO := &"auto"
const BURST := &"burst"
const TAP := &"tap"

## Close (m): inside it everyone sprays. Long (m): beyond it everyone taps. (FpsWeaponDefs' short and medium bands.)
const CLOSE_M := 12.0
const LONG_M := 35.0
## Rounds of a full-auto string before the policy is looked at again (the walk carries on through it).
const AUTO_ROUNDS := 5
## Composure (0..1, after the pressure) below which he sprays; Grouping and Composure at or above which he taps at mid range.
const LOW_COMPOSURE := 0.25
const DISCIPLINED := 0.75
## Seconds between bursts (min, max) and between taps.
const BURST_REST := Vector2(0.25, 0.45)
const TAP_REST := Vector2(0.25, 0.45)

## Recoil walk per round (radians at climb_mult 1): the climb, the sideways wander (sd), and the most it can add up to.
## The burst's follow-up hit chance carries part of the recoil; this is the drift of a string that Sway controls (at Sway 15
## a 5-round string has climbed about 0.6 m at 30 m, at Sway 99 about 0.1 m).
const CLIMB_RAD := 0.003
const WANDER_RAD := 0.002
const WALK_MAX_RAD := 0.05
## A pause this long (s) between rounds lets the muzzle settle: the next round starts a new walk.
const WALK_RESET_S := 0.2
## aim_mult: the range bands blend over this many metres either side of each edge.
const BAND_BLEND_M := 5.0
## team_mult: how hard Teamwork's bonus moves the cone.
const TEAM_GAIN := 4.0

const MAX_PRESSURE := 1.5
## Pressure at which he panics and sprays whatever his ratings.
const PANIC := 1.0
## A round passing this close (m) to his head rattles him: NEAR_PRESSURE at a graze, half that at the edge.
const NEAR_MISS_M := 1.5
const NEAR_PRESSURE := 0.2
## A hit of this much damage is a full point of pressure.
const HIT_FULL_DMG := 25.0
## Pressure ebbs at this rate (per s) at Composure 0 and 99.
const DECAY := Vector2(0.6, 1.0)
## Above this pressure a rattled man may duck instead of firing.
const DUCK_FROM := 0.7
const DUCK_MAX := 0.5


static func _n(stats: Dictionary, id: StringName) -> float:
	return FpsRatings.norm(stats, id)


# --- composure pressure -------------------------------------------------------------------------

## How much of an incoming rattle sticks: 1.35x at Composure and Toughness 0, 1.0x at 50, 0.65x at 99.
static func resist(stats: Dictionary) -> float:
	return lerpf(1.35, 0.65, _n(stats, Stats.COMPOSURE) * 0.6 + _n(stats, Stats.TOUGHNESS) * 0.4)


static func add_pressure(pressure: float, amount: float, stats: Dictionary) -> float:
	return clampf(pressure + maxf(amount, 0.0) * resist(stats), 0.0, MAX_PRESSURE)


## The meter `delta` seconds later: a calm man settles faster (0.8/s at Composure 50).
static func decay(pressure: float, delta: float, stats: Dictionary) -> float:
	return maxf(0.0, pressure - lerpf(DECAY.x, DECAY.y, _n(stats, Stats.COMPOSURE)) * delta)


## Pressure from a round passing `d` m from his head (0 beyond NEAR_MISS_M).
static func near_amount(d: float) -> float:
	if d >= NEAR_MISS_M:
		return 0.0
	return NEAR_PRESSURE * (1.0 - 0.5 * maxf(d, 0.0) / NEAR_MISS_M)


## Pressure from a hit of `dmg`.
static func hit_amount(dmg: float) -> float:
	return minf(1.0, maxf(dmg, 0.0) / HIT_FULL_DMG)


## His cone under `pressure`: the same widening the person's rifle gets (FpsRatings.suppress_spread_mult).
static func cone_mult(pressure: float, stats: Dictionary) -> float:
	return FpsRatings.suppress_spread_mult(stats, pressure)


## His composure right now, 0..1: the rating, shaken by the pressure (less for a composed man).
static func composure_now(stats: Dictionary, pressure: float) -> float:
	return clampf(_n(stats, Stats.COMPOSURE) - pressure * 0.5 * FpsRatings.flinch_scale(stats), 0.0, 1.0)


## The chance he keeps his head down instead of firing this moment.
static func duck_chance(pressure: float, stats: Dictionary) -> float:
	return clampf((pressure - DUCK_FROM) * 0.6 * FpsRatings.flinch_scale(stats), 0.0, DUCK_MAX)


# --- the live AI cone (PilotFire) ---------------------------------------------------------------
# The engine's burst hit chance sets each round's cone (PilotFire.sigma). These multiply that cone (below 1: tighter) for
# what the hands and the moment decide once the round is real. Neutral-ish at 60 so a squad of 60s fires as before.

## Accuracy for the range (the engine's bands, blended BAND_BLEND_M either side of each edge): 1.35x at 0, 0.7x at 99.
static func aim_mult(stats: Dictionary, dist: float) -> float:
	var a := lerpf(_n(stats, Stats.SHORT_ACC), _n(stats, Stats.MEDIUM_ACC),
		smoothstep(MatchEngine.SHORT_RANGE_MAX - BAND_BLEND_M, MatchEngine.SHORT_RANGE_MAX + BAND_BLEND_M, dist))
	a = lerpf(a, _n(stats, Stats.LONG_ACC),
		smoothstep(MatchEngine.MEDIUM_RANGE_MAX - BAND_BLEND_M, MatchEngine.MEDIUM_RANGE_MAX + BAND_BLEND_M, dist))
	return lerpf(1.35, 0.7, a)


## Grouping holds a string together: by the `run` (0 first round .. 1 FOLLOW_ROUNDS in) 1.4x at 0, 0.7x at 99.
static func follow_mult(stats: Dictionary, run: float) -> float:
	return lerpf(1.0, lerpf(1.4, 0.7, _n(stats, Stats.GROUPING)), clampf(run, 0.0, 1.0))


## Firing on the move (`moving` 0..1 of a full run): Sway steadies it, +60% at 0, +5% at 99.
static func move_fire_mult(stats: Dictionary, moving: float) -> float:
	return 1.0 + clampf(moving, 0.0, 1.0) * lerpf(0.6, 0.05, _n(stats, Stats.SWAY))


## Shooting hurt (`hp_frac` of his health left): Toughness plays through it, up to +120% at 0, +10% at 99.
static func wound_mult(stats: Dictionary, hp_frac: float) -> float:
	return 1.0 + (1.0 - clampf(hp_frac, 0.0, 1.0)) * lerpf(1.2, 0.1, _n(stats, Stats.TOUGHNESS))


## A target on the move (`moving` 0..1 of the fastest run, so Speed counts too) is harder to track; Agility jinks: up to
## +15% at Agility 0, +50% at 99.
static func track_mult(target_stats: Dictionary, moving: float) -> float:
	return 1.0 + clampf(moving, 0.0, 1.0) * lerpf(0.15, 0.5, _n(target_stats, Stats.AGILITY))


## Friends close (FpsRatings.team_bonus over `near`, metres to living teammates): Teamwork tightens or loosens the cone
## against a Teamwork-50 squad's, about 0.82x at 99 and 1.12x at 0 when packed; alone, 1.
static func team_mult(stats: Dictionary, near: Array) -> float:
	var mid := FpsRatings.team_bonus({Stats.TEAMWORK: 50}, near)
	return 1.0 - TEAM_GAIN * (FpsRatings.team_bonus(stats, near) - mid)


## The chance he goes for the head when he can see it: Grouping (a marksman's habit) from 30 up, at most 55%; halved
## past LONG_M.
static func head_aim_chance(stats: Dictionary, dist: float) -> float:
	var c := clampf((_n(stats, Stats.GROUPING) - 0.3) / 0.7, 0.0, 1.0) * 0.55
	return c * 0.5 if dist >= LONG_M else c


## A wound to the leg he survives: the share of his pace he keeps. Injury (a sound body) 0.35 at 0, 0.85 at 99.
static func limp_rate(stats: Dictionary) -> float:
	return lerpf(0.35, 0.85, _n(stats, Stats.INJURY))


# --- fire discipline ----------------------------------------------------------------------------

## How he fires his next string at a target `dist` m away under `pressure`: {mode, rounds, rest (s after the string)}.
static func policy(stats: Dictionary, dist: float, pressure: float, rng: RandomNumberGenerator) -> Dictionary:
	var comp := composure_now(stats, pressure)
	var g := _n(stats, Stats.GROUPING)
	var quick := lerpf(1.2, 0.8, _n(stats, Stats.AWARENESS))
	if dist < CLOSE_M or pressure >= PANIC or comp < LOW_COMPOSURE:
		return {"mode": AUTO, "rounds": AUTO_ROUNDS, "rest": 0.0}
	if dist >= LONG_M or (g >= DISCIPLINED and comp >= DISCIPLINED):
		return {"mode": TAP, "rounds": 2 if g >= 0.5 else 3, "rest": lerpf(TAP_REST.x, TAP_REST.y, rng.randf()) * quick}
	var control := g * 0.5 + _n(stats, Stats.SWAY) * 0.5
	return {"mode": BURST, "rounds": 3 + roundi(control * 2.0),
		"rest": lerpf(BURST_REST.x, BURST_REST.y, rng.randf()) * quick}


## The walk after one more round of a string: (sideways, up) radians off the first round's line, by his Sway.
static func recoil_step(walk: Vector2, stats: Dictionary, rng: RandomNumberGenerator) -> Vector2:
	var climb := FpsRatings.climb_mult(stats)
	var w := walk + Vector2(rng.randfn(0.0, WANDER_RAD) * climb, CLIMB_RAD * climb)
	return w.limit_length(WALK_MAX_RAD)


## Turns `dir` (from the muzzle) by `walk`: sideways, then up.
static func walk_dir(dir: Vector3, walk: Vector2) -> Vector3:
	if walk == Vector2.ZERO:
		return dir
	var side := dir.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(dir).normalized()
	return (dir + side * tan(walk.x) + up * tan(walk.y)).normalized()


# --- the target point ---------------------------------------------------------------------------

## The first of `points` (most wanted first) he can see from `from`: a ray that reaches it, or stops on the target
## (`is_target(collider)`). {point, index (into points), clear (he sees it), ally (a teammate (`is_ally(collider)`) stands
## in the line to the first point and nothing else can be seen: hold fire)}. Nothing seen and no teammate: the first point
## (the rounds go into whatever is in the way).
static func pick_point(space: PhysicsDirectSpaceState3D, from: Vector3, points: Array, mask: int, exclude: Array[RID],
		is_target: Callable, is_ally: Callable) -> Dictionary:
	if points.is_empty():
		return {"point": from, "index": -1, "clear": false, "ally": false}
	if space == null:
		return {"point": points[0], "index": 0, "clear": true, "ally": false}
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = mask
	q.exclude = exclude
	q.hit_from_inside = false
	var ally := false
	for i in points.size():
		var p: Vector3 = points[i]
		q.from = from
		q.to = p
		var h := space.intersect_ray(q)
		if h.is_empty() or is_target.call(h["collider"]):
			return {"point": p, "index": i, "clear": true, "ally": false}
		if i == 0 and is_ally.call(h["collider"]):
			ally = true
	return {"point": points[0], "index": 0, "clear": false, "ally": ally}
