class_name Shooter
extends RefCounted
## How a soldier shoots, from his ratings and the moment. Shared by every live-fire AI (PLAY's PilotFire, the career and
## combine FpsBot) and, for the composure pressure, by the person's own rifle (FpsWeapon.suppression), so being shot at
## works the same on everyone. Plain static functions: no scene, no state (the callers keep the meter and the walk).
##
## Fire policy (policy()): a man close, panicked or rattled holds the trigger down (AUTO); at mid range he fires bursts of
## 3-5 rounds (BURST, longer with better Grouping and Sway, the rest between them shorter with Awareness); at long range,
## or when he groups well and is calm, he taps single rounds (TAP).
## Recoil walk (recoil_step()): every round of a string climbs and wanders a little more off the first, by his Sway.
## Target point (pick_point()): he shoots what he can see of the target: the chest, else the head over the crate, else the
## elbow past the wall. He never fires through a teammate.
## Composure pressure (add_pressure(), decay()): 0..MAX_PRESSURE. Rounds near his head (< NEAR_MISS_M) and hits build it,
## it ebbs over time; Composure and Toughness resist it. It widens his cone (cone_mult()), pushes him to spray (policy())
## or to duck (duck_chance()), and for the person shakes the crosshair and closes the screen edges (FpsWeapon, the HUDs).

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
const TAP_REST := Vector2(0.35, 0.6)

## Recoil walk per round (radians at climb_mult 1): the climb, the sideways wander (sd), and the most it can add up to.
## Small: the burst's follow-up hit chance already carries most of the recoil; this is the visible drift of a string.
const CLIMB_RAD := 0.0015
const WANDER_RAD := 0.001
const WALK_MAX_RAD := 0.03
## A pause this long (s) between rounds lets the muzzle settle: the next round starts a new walk.
const WALK_RESET_S := 0.2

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


# --- fire discipline ----------------------------------------------------------------------------

## How he fires his next string at a target `dist` m away under `pressure`: {mode, rounds, rest (s after the string)}.
static func policy(stats: Dictionary, dist: float, pressure: float, rng: RandomNumberGenerator) -> Dictionary:
	var comp := composure_now(stats, pressure)
	var g := _n(stats, Stats.GROUPING)
	var quick := lerpf(1.2, 0.8, _n(stats, Stats.AWARENESS))
	if dist < CLOSE_M or pressure >= PANIC or comp < LOW_COMPOSURE:
		return {"mode": AUTO, "rounds": AUTO_ROUNDS, "rest": 0.0}
	if dist >= LONG_M or (g >= DISCIPLINED and comp >= DISCIPLINED):
		return {"mode": TAP, "rounds": 1 if g >= 0.5 else 2, "rest": lerpf(TAP_REST.x, TAP_REST.y, rng.randf()) * quick}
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
