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
##
## A piloted match is no longer a pure function of its seed (the person's choices move the shared random stream).

var engine: MatchEngine
var soldier_id := -1
## Written by the controller every frame, applied on the next tick. pos = Vector2.INF: stay where the engine has him.
var pos := Vector2.INF
var facing := Vector2.RIGHT
var sprinting := false
var reloading := false
var mag := MatchEngine.mag_size()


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
	# No AI cover: the engine's cover bonus is for hugging a cover spot it chose; he gets his cover from the geometry.
	c.cover_spot = Vector2.INF
	c.peeking = false
	c.target = null
	c.posture = MatchEngine.POSTURE_ADVANCE
	if engine.stamina_v2:
		engine._stamina_tick(c)
	return true


## He fired `n` rounds (box score).
func fired(n := 1) -> void:
	var c := combatant()
	if c != null:
		engine._result.box[c.soldier.id]["shots"] += n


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
