class_name FpsSpawnRules
extends RefCounted
## The sim's spawn-zone rules (MatchEngine `fight_zones`) as pure functions in the 2D arena frame, so the career match and its
## tests need no scene:
##   - a soldier inside EITHER zone (|x| >= START_X) is protected for SPAWN_PROTECT_TICKS after (re)spawning, then he is fair game;
##   - nobody inside a zone fires out of it, and nobody is targeted inside it while protected (no firing in either);
##   - goals are clamped outside the zones for anyone outside them (nobody is led in to chase), and a soldier inside heads
##     for ZONE_EXIT_M beyond the edge and takes no cover inside it.
## Constants are read from MatchEngine, never copied.


static func protect_s() -> float:
	return float(MatchEngine.SPAWN_PROTECT_TICKS) * MatchEngine.TICK_SECONDS


## Inside either team's spawn zone.
static func in_any_zone(p: Vector2) -> bool:
	return ArenaMap.in_spawn_zone(0, p) or ArenaMap.in_spawn_zone(1, p)


## Untouchable: in a zone and still within the protection window (`age_s` = seconds since he spawned).
static func protected(p: Vector2, age_s: float) -> bool:
	return in_any_zone(p) and age_s <= protect_s()


## No firing out of a zone, whoever's it is.
static func may_fire(p: Vector2) -> bool:
	return not in_any_zone(p)


## Protection left, 0..1 (1 at the spawn, 0 once it has faded or he left the zone): for a fading shield effect.
static func protection_left(p: Vector2, age_s: float) -> float:
	if not in_any_zone(p):
		return 0.0
	return clampf(1.0 - age_s / protect_s(), 0.0, 1.0)


## MatchEngine._goal's zone clamp: inside a zone the goal never lies deeper than ZONE_EXIT_M outside the edge's inner side
## (he walks out); outside, it is kept ZONE_EDGE_M clear of both zones.
static func clamp_goal(pos: Vector2, goal: Vector2) -> Vector2:
	var g := goal
	if in_any_zone(pos):
		var out := ArenaMap.START_X - MatchEngine.ZONE_EXIT_M
		if absf(g.x) > out and signf(g.x) == signf(pos.x):
			g.x = signf(pos.x) * out
	else:
		var lim := ArenaMap.START_X - MatchEngine.ZONE_EDGE_M
		g.x = clampf(g.x, -lim, lim)
	return g


## A cover spot is only usable outside the zones.
static func cover_ok(spot: Vector2) -> bool:
	return spot != Vector2.INF and not in_any_zone(spot)
