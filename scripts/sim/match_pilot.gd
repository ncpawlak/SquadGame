class_name MatchPilot
extends RefCounted
## Player mode: a person drives one soldier of a live MatchEngine in place of the AI. Everybody else (his teammates and
## the opponents) is the same AI as in a watched match, on the same 0.5 s ticks, maps, rules and respawns.
##
## The controller (PilotMode) writes where he is, which way he faces, whether he sprints or reloads and his magazine every
## frame; on each tick the engine hands his Combatant to tick() instead of running its AI (MatchEngine.pilot). So the AI
## sees, targets and shoots him with the ordinary dice (his Agility, Speed, reload state and cover modify their hit chance
## exactly as for an AI soldier), and his own bullets land the moment they hit through land() -> MatchHits.land, so the
## target's Strength, Stand Fast and Anchor soak them once, and the box score, kill feed, assists and wipes all count.
##
## Ratings split (no double counting): his aim (spread, bloom, recoil, sway, reload time) and his movement come from his
## ratings through FpsWeapon / FpsPlayer.derive_movement on the controller; damage he takes is decided by the engine.
## What the engine's dice would have added on top of a perfect aim becomes his spread cone (hit_mult, the old
## first-person match's rule: PilotMode shrinks the cone by 1/m): the target's evasion (Agility, a strafe,
## hugging cover, caught reloading) and every situational ability (MatchEngine._ability_hit_mult, the same function the
## AI uses). His own ability knobs (Quick Hands, Headhunter, Run & Gun, Marathoner) go on his rifle (ability_tiers()).
## Rating growth: his bursts, reloads and hits credit the same usage the AI's would (_fire, _start_reload), and his
## strafes, kneeling behind cover and reloads change the AI's dice on him exactly as an AI soldier's do.
##
## A piloted match is no longer a pure function of its seed (the person's choices move the shared random stream).

## Kneeling within this of a cover spot is hugging it (MatchEngine.COVER_REACHED_SQ).
const COVER_REACH_M := 1.5
## Ticks after his last shot that he still counts as peeking out of cover / on that target.
const PEEK_TICKS := 2

var engine: MatchEngine
var soldier_id := -1
## Written by the controller every frame, applied on the next tick. pos = Vector2.INF: stay where the engine has him.
var pos := Vector2.INF
var facing := Vector2.RIGHT
var sprinting := false
var reloading := false
var mag := MatchEngine.mag_size()
## Moving sideways to his aim (his Agility's strafe dodge against the AI).
var strafing := false
var kneeling := false
var _last_shot_tick := -100
var _aim_target: MatchEngine.Combatant = null


## Puts a person in control of soldier `soldier_id` of `eng`.
static func attach(eng: MatchEngine, p_soldier_id: int) -> MatchPilot:
	var p := MatchPilot.new()
	p.engine = eng
	p.soldier_id = p_soldier_id
	eng.pilot = p
	return p


func detach() -> void:
	if engine != null and engine.pilot == self:
		engine.pilot = null


## His Combatant now (a game break builds new ones), or null when he is not on the floor.
func combatant() -> MatchEngine.Combatant:
	for squad in engine.squads:
		for c: MatchEngine.Combatant in squad:
			if c.soldier.id == soldier_id:
				return c
	return null


## Called by the engine for every living soldier each tick: for him it applies the controller's state and returns true
## (the engine then skips its AI for him); false for everybody else.
func tick(c: MatchEngine.Combatant) -> bool:
	if c.soldier.id != soldier_id:
		return false
	if pos.x < INF and c.pos.distance_squared_to(pos) < 64.0:   # (a stale spot from before a respawn is ignored)
		c.pos = pos
	c.facing = facing
	c.sprinting = sprinting
	c.reload_ticks = 1 if reloading else 0
	c.mag = mag
	if strafing:
		c.strafe_tick = engine._tick
	# Cover the AI's dice know about: kneeling at a cover spot is hugging it (ducked, or peeking while he shoots).
	c.cover_spot = _cover_at(c.pos) if kneeling else Vector2.INF
	c.peeking = engine._tick - _last_shot_tick <= PEEK_TICKS
	c.target = _aim_target if c.peeking and _aim_target != null and _aim_target.alive else null
	c.posture = MatchEngine.POSTURE_ADVANCE
	if engine.stamina_v2:
		engine._stamina_tick(c)
	return true


func _cover_at(p: Vector2) -> Vector2:
	var best := Vector2.INF
	var best_d := COVER_REACH_M * COVER_REACH_M
	for s: Vector2 in engine.arena.cover_spots:
		var d := p.distance_squared_to(s)
		if d < best_d:
			best = s
			best_d = d
	return p if best != Vector2.INF else Vector2.INF


## His soldier's active ability tiers (PilotMode puts the knobs on his rifle, as the old first-person match did).
func ability_tiers() -> Dictionary:
	var c := combatant()
	return Abilities.active_tiers(c.soldier) if c != null else {}


## The hit-chance multiplier the engine would roll for his shot at `target` (null: nobody in the crosshair) `dist`
## metres away, beyond his own aim; PilotMode turns it into his spread cone (1/m). `fresh`: first burst after a spawn or
## reload; `follow_up`: a later bullet of a burst (Suppressor).
func hit_mult(target: MatchEngine.Combatant, dist: float, fresh := false, follow_up := false) -> float:
	var c := combatant()
	if c == null or target == null or not target.alive or target.team == c.team:
		return 1.0
	var m := 1.0
	var agility := target.stat(Stats.AGILITY) * engine.weather.slow_at(target.pos)
	m *= 1.0 - agility / 100.0 * 0.15 * (1.0 - target.fatigue * 0.5)
	if engine._tick - target.strafe_tick <= 1:
		m *= 1.0 - MatchEngine.STRAFE_DODGE * clampf(target.stat(Stats.AGILITY) / 100.0, 0.2, 1.0)
	if target.reload_ticks > 0:
		m *= 1.25
	if target.in_cover():
		m *= MatchEngine.PEEKING_HIT_MULT if target.peeking else MatchEngine.DUCKED_HIT_MULT
	m *= engine._ability_hit_mult(c, target, engine.squads[c.team], engine.squads[1 - c.team], engine._band(dist), fresh)
	if follow_up and Abilities.effects_enabled:
		m *= 1.0 + Abilities.POWER[c.ab(&"suppressor")]
	return m


## He fired one round at `target` (the enemy in his crosshair, or null) `dist` metres away; `follow_up`: not the first
## round of a burst. Box score (shots, bursts, range, time to first shot), the usage the AI's burst would credit, and
## the target's reaction (pinned, suppressed, caught out, looking for cover) once per burst.
func fired(target: MatchEngine.Combatant = null, dist := 30.0, follow_up := false) -> void:
	var c := combatant()
	if c == null or not c.alive:
		return
	var box: Dictionary = engine._result.box[c.soldier.id]
	box["shots"] += 1
	_last_shot_tick = engine._tick
	if target != null and (not target.alive or target.team == c.team):
		target = null
	if target != null:
		_aim_target = target
		dist = c.pos.distance_to(target.pos)
	var band := engine._band(dist)
	c.soldier.add_usage(MatchEngine.RANGE_STAT[band], 0.5)
	if follow_up:
		c.soldier.add_usage(Stats.GROUPING, 0.3)
		return
	box["bursts"] += 1
	box["fire_dist"] += dist
	c.soldier.add_usage(Stats.STRENGTH, 0.1)
	if not c.engaged:
		c.engaged = true
		box["first_shot_s"] += (engine._tick - c.spawn_tick) * MatchEngine.TICK_SECONDS
		box["first_shot_n"] += 1
	var allies: Array = engine.squads[c.team]
	var enemies: Array = engine.squads[1 - c.team]
	var unsteady := c.fatigue * 0.3
	if c.pos.distance_squared_to(c.prev_pos) > 0.01:
		unsteady += 0.25 * (1.0 - Abilities.FRAC[c.ab(&"run_and_gun")])
	if band == &"long":
		unsteady += 0.2 * (1.0 - Abilities.FRAC[c.ab(&"marksman")])
	if unsteady > 0.0:
		c.soldier.add_usage(Stats.SWAY, unsteady)
	if engine._alive_count(allies) < engine._alive_count(enemies):
		c.soldier.add_usage(Stats.COMPOSURE, 0.3)
	if target == null:
		return
	if engine._mode == MatchEngine.MODE_KOTH:
		if c.on_point():
			c.soldier.add_usage(Stats.ANCHOR, 0.2)
		elif target.on_point():
			c.soldier.add_usage(Stats.BREACH, 0.2)
	target.pinned_tick = engine._tick
	if engine._f_suppress:
		engine._suppress(c, target)
	if engine._f_react and engine._tick >= target.surprise_until and not target.visible.has(c):
		target.surprise_until = engine._tick + target.surprise_ticks
		target.facing = (c.pos - target.pos).normalized()
	engine._seek_cover(target, c)


## He started a reload (the usage the AI's reload credits).
func reload_started() -> void:
	var c := combatant()
	if c != null and c.alive:
		c.soldier.add_usage(Stats.RELOAD, 1.0)


## One of his bullets hit `target` for `dmg` raw damage (headshot multiplier applied). Resolved now, between ticks, so the
## kill lands when the person sees it. False when the hit does not count (dead, a teammate, spawn protection).
func land(target: MatchEngine.Combatant, dmg: float, headshot: bool) -> bool:
	var c := combatant()
	if c == null or engine.finished or not c.alive or target == null or not target.alive or target.team == c.team:
		return false
	if target.spawn_safe() or (engine._f_zones and c.in_zone()):
		return false
	var box: Dictionary = engine._result.box[c.soldier.id]
	box["hits"] += 1
	if headshot:
		box["headshots"] += 1
	var dist := c.pos.distance_to(target.pos)
	target.pinned_tick = engine._tick
	MatchHits.land(engine, c, target, engine.squads[c.team], engine.squads[1 - c.team], engine._band(dist), dist, dmg, headshot)
	return true
