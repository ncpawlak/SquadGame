class_name PilotFire
extends RefCounted
## PLAY's live fire: the AI's rounds fly as real projectiles (BulletPool) in the 3D match. The engine still decides who
## shoots at whom and when (MatchPilot.may_fire: every tick at the person's pace, full auto), and hands each burst here
## (MatchPilot.queue_volley) instead of rolling dice. Each round then leaves the shooter's muzzle at 600 rpm toward the
## target's chest, off by a random cone set by the burst's hit chance (his ratings, the target's evasion, the range; the
## recoil walk from the first round to the follow-ups), flies at the rifle's speed, and hits whatever is really there when
## it gets there: a crate, a wall, the floor, or a bone hitbox (PilotHitboxes) of whoever is in the way. It goes through a
## hedge losing some punch, and stops on a teammate without hurting him. Damage is the rifle's at the range it flew by body
## region, the same rifle the person carries, so the AI kills as fast as he does. Every round is its own tracer and draws
## its impact, a hit flinches the body and a kill drops it where it stands. At him: the hit shakes his aim and flashes the
## screen, a near miss rattles him, and both show where they came from.

const RPM_GAP := 0.1   # s between rounds (600 rpm)
const ROUND_MASK := CombatLayers.WORLD_SOLID | CombatLayers.WORLD_SOFT | CombatLayers.HITBOX | CombatLayers.SELF
## Radius (m) of the body around the chest that counts as "a hit" for the burst's hit chance.
const BODY_R := 0.45
const RANGE_PAD := 40.0
## A round passing this close to his head (m) rattles him.
const NEAR_MISS_M := 1.5
const NEAR_SUPPRESS := 0.15
const FOLLOW_ROUNDS := 4.0
const BLOOD := Color(0.55, 0.04, 0.03)
const DUST := Color(0.72, 0.69, 0.62)

var mode: PilotMode
var hitboxes: PilotHitboxes
var rng := RandomNumberGenerator.new()
var _q: Array[Dictionary] = []
var _clock := 0.0
## Rounds fired and where they went (tools, tests): rounds, at_pilot, body, pilot_hit, world, air (+ friendly,
## through_soft, world_near when they happen).
var tally := {&"rounds": 0, &"at_pilot": 0, &"body": 0, &"pilot_hit": 0, &"world": 0, &"air": 0}


func _init(p_mode: PilotMode, p_hitboxes: PilotHitboxes) -> void:
	mode = p_mode
	hitboxes = p_hitboxes
	rng.randomize()


## MatchPilot.queue_volley: `shots` rounds from `c` at `target`; first-round hit chance `aim`, later rounds `follow`, the
## cone widened by `k` (the difficulty, at him).
func volley(c: MatchEngine.Combatant, target: MatchEngine.Combatant, shots: int, aim: float, follow: float, k: float) -> void:
	for v in _q:
		if v["from"] == c.soldier.id:   # a burst still in the air: the new one carries on from it
			v["to"] = target.soldier.id
			v["left"] = int(v["left"]) + shots
			v["aim"] = aim
			v["follow"] = follow
			v["k"] = k
			return
	_q.append({"from": c.soldier.id, "to": target.soldier.id, "left": shots, "n": 0, "at": _clock, "aim": aim,
		"follow": follow, "k": k})


func pending() -> int:
	var n := 0
	for v in _q:
		n += int(v["left"])
	return n


## Every frame (PilotMode.frame): the rounds due now. `live`: the match is on (at a break, paused or held, nothing flies and
## the bursts in the air are dropped).
func update(delta: float, live: bool) -> void:
	if not live:
		_q.clear()
		return
	_clock += delta
	var i := 0
	while i < _q.size():
		var v := _q[i]
		while int(v["left"]) > 0 and _clock >= float(v["at"]):
			if not round_from(v):
				v["left"] = 0
				break
			v["left"] = int(v["left"]) - 1
			v["n"] = int(v["n"]) + 1
			v["at"] = float(v["at"]) + RPM_GAP
		if int(v["left"]) <= 0:
			_q.remove_at(i)
		else:
			i += 1


## Spread (m, at the target) for hit chance `p` on a body of radius BODY_R: 2D normal, P(r < R) = p.
static func sigma(p: float) -> float:
	return BODY_R / sqrt(-2.0 * log(1.0 - clampf(p, 0.02, 0.98)))


## One round of volley `v`, out of the shooter's muzzle into the bullet pool. False: the shooter or his target is gone
## (the rest of the burst is not fired). Where it lands is decided when it gets there (_on_round).
func round_from(v: Dictionary) -> bool:
	var vw := mode.viewer
	var sc: MatchEngine.Combatant = vw._by_id.get(int(v["from"]))
	var tc: MatchEngine.Combatant = vw._by_id.get(int(v["to"]))
	var sa: SoldierActor = vw.actors.get(int(v["from"]))
	if sc == null or tc == null or sa == null or not sc.alive or not tc.alive or vw.engine.finished:
		return false
	if not vw.engine.squads[sc.team].has(sc) or not vw.engine.squads[tc.team].has(tc):
		return false
	var muzzle: Node3D = sa.model.get_muzzle() if sa.model != null else null
	var from := muzzle.global_position if muzzle != null else sa.position + Vector3(0.0, SoldierActor.CHEST, 0.0)
	var aim := hitboxes.aim_point(tc.soldier.id)
	var dir := (aim - from)
	var dist := dir.length()
	if dist < 0.2:
		return false
	dir /= dist
	var p := lerpf(float(v["aim"]), float(v["follow"]), minf(float(v["n"]) / FOLLOW_ROUNDS, 1.0))
	var s := sigma(p) * float(v["k"])
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var off := side * rng.randfn(0.0, s) + up * rng.randfn(0.0, s)
	dir = (aim + off - from).normalized()
	if sa.fx != null and muzzle != null:
		sa.fx.fire(muzzle)   # the flash; the round itself is the tracer
	if sa.model != null:
		sa.model.kick()
	tally[&"rounds"] += 1
	if tc.soldier.id == mode.pilot.soldier_id:
		tally[&"at_pilot"] += 1
	mode.bullets.spawn(from, dir, BulletPool.speed_of(mode.weapon.def), dist + RANGE_PAD, ROUND_MASK,
		hitboxes.rids(sc.soldier.id), sc.team, _on_round, sc.soldier.id)
	return true


## A round of an AI soldier ended where it really went: into a body (damage by region at the range it flew), a teammate
## (stopped, no damage), the world, or the air.
func _on_round(r: Dictionary) -> void:
	var vw := mode.viewer
	if vw == null or not is_instance_valid(vw):
		return
	var sc: MatchEngine.Combatant = vw._by_id.get(int(r["data"]))
	var from: Vector3 = r["origin"]
	var end: Vector3 = r["position"]
	var box: Object = r["collider"] if r["hit"] and is_instance_valid(r["collider"]) else null
	var body := box as PilotHitboxes.Hitbox
	tally[&"body" if body != null else (&"world" if r["hit"] else &"air")] += 1
	if int(r["penetrated"]) > 0:
		tally[&"through_soft"] = int(tally.get(&"through_soft", 0)) + 1
	if r["hit"] and body == null and float(r["distance"]) < 2.0:
		tally[&"world_near"] = int(tally.get(&"world_near", 0)) + 1
	if body != null and r["friendly"]:
		tally[&"friendly"] = int(tally.get(&"friendly", 0)) + 1
		vw._burst(end, DUST, 1, 0.6)
		return
	if body != null and body.soldier_id == mode.pilot.soldier_id:
		tally[&"pilot_hit"] += 1
	if body != null:
		if sc != null:
			_land(sc, body, float(r["distance"]), from, float(r["share"]))
		vw._burst(end, BLOOD, 3, 1.4)
	else:
		if r["hit"]:
			vw._burst(end, DUST, 2, 1.0)
		if sc != null:
			_near_miss(sc, from, end)


## The round hit `box`: damage by region into the engine; the flinch, or the fall where he stands.
func _land(sc: MatchEngine.Combatant, box: PilotHitboxes.Hitbox, dist: float, from: Vector3, share := 1.0) -> void:
	var vw := mode.viewer
	var tc: MatchEngine.Combatant = vw._by_id.get(box.soldier_id)
	if tc == null:
		return
	var head := box.is_head()
	var dmg := FpsWeapon.damage_at(mode.weapon.def, dist) * box.mult() * share * MatchEngine.BULLET_DAMAGE_SCALE
	var r := mode.pilot.land_from(sc, tc, dmg, head)
	if r < 0:
		return
	if box.soldier_id == mode.pilot.soldier_id:
		mode.body.suppress(minf(1.0, dmg / 25.0))
		mode.hud.incoming(Vector2(from.x, from.z), true)
		mode.hud.flash(minf(1.0, dmg / 30.0))
		if head and mode.body.actor != null:
			mode.body.actor.notify_headshot()
		return
	var a: SoldierActor = vw.actors.get(box.soldier_id)
	if a == null:
		return
	if r == 0:
		if head:
			a.notify_headshot()
		else:
			a.notify_hit()
		return
	tc.pos = Vector2(a.position.x, a.position.z)
	tc.prev_pos = tc.pos
	vw._consume_events()
	a.push_snapshot({"id": tc.soldier.id, "team": tc.team, "pos": tc.pos, "prev_pos": tc.pos, "hp": 0.0, "alive": false})

## A round that missed everyone: past his head close enough, it rattles him and shows where it came from.
func _near_miss(sc: MatchEngine.Combatant, from: Vector3, end: Vector3) -> void:
	var me := mode.pilot.combatant()
	if me == null or not me.alive or sc.team == me.team or mode.spectate.dead:
		return
	var head := mode.body.global_position + Vector3(0.0, PilotMode.EYE, 0.0)
	var close := Geometry3D.get_closest_point_to_segment(head, from, end)
	if close.distance_to(head) < NEAR_MISS_M:
		mode.body.suppress(NEAR_SUPPRESS)
		mode.hud.incoming(Vector2(from.x, from.z), false)
