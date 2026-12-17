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

## Live fire (franchise PLAY in the 3D viewer): while a resolver is set (PilotFire, with volley(shooter, target, shots,
## aim, follow, aim_k) -> rounds it fires, and ducks(shooter)), the AI fights at the person's pace and its rounds are real
## rays on the animated bodies:
## - every AI soldier with a target in sight may fire every tick once he has reacted (react_ticks: his Awareness) until
##   the magazine is dry; suppressed or surprised he hesitates, rattled he may duck; how he fires (full auto, bursts, taps)
##   is the resolver's fire discipline from his ratings and the range (Shooter.policy), the rounds he holds back are
##   refunded
## - MatchEngine._fire does the bookkeeping and hands the burst to the resolver (queue_volley) instead of rolling dice;
##   the burst's hit chance (all his ratings, the target's evasion) becomes the aim cone of each round, while cover and
##   kneeling are the geometry's job (the rounds hit the crate or fly over him)
## Null (headless, tests, Sim to End): the sim's dice, unchanged.
var resolver: Object = null
## PLAY difficulty for the enemies' fire at him only (0 Recruit, 1 Regular, 2 Veteran): their reaction and aim, never damage.
var difficulty := 1
const DIFF_REACT := [1.6, 1.0, 0.65]
const DIFF_AIM := [1.45, 1.0, 0.75]
## Ticks without seeing his target before a soldier has to react to it again.
const LOSE_TICKS := 2
var _acq := {}   # soldier id -> [target id, acquired tick, last seen tick]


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
	return land_from(combatant(), target, dmg, headshot) >= 0


## A round of shooter `c` (him or any AI soldier under live fire) hit `target` for `dmg` raw damage. -1: it does not count
## (dead, a teammate, spawn protection, the match over); 0: a hit; 1: it killed.
func land_from(c: MatchEngine.Combatant, target: MatchEngine.Combatant, dmg: float, headshot: bool) -> int:
	if c == null or engine.finished or not c.alive or target == null or not target.alive or target.team == c.team:
		return -1
	if target.spawn_safe() or (engine._f_zones and c.in_zone()):
		return -1
	var box: Dictionary = engine._result.box[c.soldier.id]
	box["hits"] += 1
	if headshot:
		box["headshots"] += 1
	var dist := c.pos.distance_to(target.pos)
	target.pinned_tick = engine._tick
	return 1 if MatchHits.land(engine, c, target, engine.squads[c.team], engine.squads[1 - c.team], engine._band(dist), dist,
		dmg, headshot) else 0


func is_live() -> bool:
	return resolver != null


## Live fire: whether AI soldier `c` fires at `target` (`dist` m) this tick. He reacts first (react_ticks after he picks the
## target up, again after losing him), then holds the trigger every tick (how many rounds go and when is the resolver's
## fire discipline: Shooter.policy). Suppressed or surprised he hesitates; rattled (the resolver's composure pressure) he
## may duck.
func may_fire(c: MatchEngine.Combatant, target: MatchEngine.Combatant, dist: float) -> bool:
	var id := c.soldier.id
	var t := engine._tick
	var a: Array = _acq.get(id, [])
	if a.is_empty() or int(a[0]) != target.soldier.id or t - int(a[2]) > LOSE_TICKS:
		a = [target.soldier.id, t, t]
		_acq[id] = a
	a[2] = t
	if t - int(a[1]) < react_ticks(c, target):
		return false
	if engine.is_suppressed(c) or engine.is_surprised(c):
		return engine._rng.randf() < 0.5
	if resolver != null and resolver.has_method(&"ducks") and resolver.ducks(c):
		return false
	return true


## Ticks AI soldier `c` takes to start shooting at `target`: about 0.35 s at Awareness 100 to 0.85 s at 0, slower at
## Recruit and faster at Veteran when `target` is the person.
func react_ticks(c: MatchEngine.Combatant, target: MatchEngine.Combatant) -> int:
	var s := 0.85 - c.stat(Stats.AWARENESS) / 100.0 * 0.5
	if target.soldier.id == soldier_id:
		s *= DIFF_REACT[clampi(difficulty, 0, 2)]
	return maxi(1, ceili(s / MatchEngine.TICK_SECONDS - 0.001))


## Live fire: hands an AI burst (`shots` rounds, first-round hit chance `p`, later rounds `p_follow`, `covered`: cover in the
## way) to the resolver as aim quality. The resolver answers how many of the rounds it will fire this tick (its fire
## discipline: a burst and a pause, a tap); the rest go back in his magazine. False (the engine rolls dice) when nothing
## resolves it.
func queue_volley(c: MatchEngine.Combatant, target: MatchEngine.Combatant, shots: int, p: float, p_follow: float,
		covered: bool) -> bool:
	if resolver == null:
		return false
	var cut := MatchEngine.COVER_HIT_MULT if covered else 1.0
	if target.in_cover():
		cut *= MatchEngine.PEEKING_HIT_MULT if target.peeking else MatchEngine.DUCKED_HIT_MULT
	var k: float = DIFF_AIM[clampi(difficulty, 0, 2)] if target.soldier.id == soldier_id else 1.0
	var used = resolver.volley(c, target, shots, clampf(p / cut, 0.02, 0.95), clampf(p_follow / cut, 0.02, 0.95), k)
	if used is int and int(used) < shots:
		refund(c, shots - maxi(int(used), 0))
	return true


## Live fire: `n` rounds the engine counted for AI soldier `c` were never fired (his fire discipline held them, or a
## teammate stood in the line): back in the magazine and off his box score.
func refund(c: MatchEngine.Combatant, n: int) -> void:
	if c == null or n <= 0:
		return
	c.mag = mini(c.mag + n, MatchEngine.mag_size())
	var box: Dictionary = engine._result.box.get(c.soldier.id, {})
	if box.has("shots"):
		box["shots"] = maxi(int(box["shots"]) - n, 0)
