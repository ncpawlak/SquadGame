class_name PilotFire
extends RefCounted
## PLAY's live fire: the AI's rounds fly as real projectiles (BulletPool) in the 3D match. The engine still decides who
## shoots at whom (MatchPilot.may_fire: every tick at the person's pace once he has reacted) and hands each tick's rounds
## here (MatchPilot.queue_volley) instead of rolling dice. Here each soldier fires them his way (Shooter):
## - fire discipline (Shooter.policy, from his Composure, Grouping, Sway and Awareness, the range and how rattled he is):
##   full auto close or panicked, bursts of 3-5 at mid range, taps at long range or when he is calm and groups well; the
##   rounds the tick had that his discipline holds back go back in his magazine (volley returns what it fires);
## - each round leaves his muzzle at 600 rpm toward the part of the target he can see (Shooter.pick_point over the bone
##   hitboxes: the chest, else the head over the crate, the elbow past the wall; a marksman (Grouping) goes for the head
##   when he can see it), off by a random cone set by the burst's hit chance (his ratings, the target's evasion, the
##   range; the first round to the follow-ups) widened by his composure pressure and shaped by his hands and the moment
##   (skill_mult: Accuracy for the range, Grouping through the string, Sway on the move, Toughness when hurt, the
##   target's Agility on the move, Teamwork with friends close, Anchor / Breach on the hill), plus the recoil walk of the
##   string (Shooter.recoil_step, by his Sway);
## - he never fires through a teammate: with one in the line and nothing else of the target in sight he holds the round.
## Each round flies at the rifle's speed and hits whatever is really there when it gets there: a crate, a wall, the floor,
## or a bone hitbox (PilotHitboxes) of whoever is in the way. It goes through a hedge losing some punch, and stops on a
## teammate without hurting him. Damage is the rifle's at the range it flew by body region, the same rifle the person
## carries, so the AI kills as fast as he does. Every round is its own tracer and draws its impact, a hit flinches the body
## and a kill drops it where it stands.
## Composure pressure: a round past a soldier's head (Shooter.NEAR_MISS_M) or into him rattles him, the AI and the person
## alike (his meter is his rifle's suppression: the aim shake, the screen edges); the person's own rounds rattle the AI too
## (on_pilot_round). At him: the hit shakes his aim and flashes the screen, a near miss rattles him, both show where they
## came from.

const RPM_GAP := 0.1   # s between rounds (600 rpm)
const ROUND_MASK := CombatLayers.WORLD_SOLID | CombatLayers.WORLD_SOFT | CombatLayers.HITBOX | CombatLayers.SELF
## Radius (m) of the body around the chest that counts as "a hit" for the burst's hit chance.
const BODY_R := 0.45
const RANGE_PAD := 40.0
const NEAR_MISS_M := Shooter.NEAR_MISS_M
const FOLLOW_ROUNDS := 4.0
## How long (s) a shooter keeps the body part he picked before looking again.
const PICK_S := 0.15
## Metres a tick that count as a full run (Speed 99 on open ground, so a faster man counts as more on the move) for
## firing on the move and tracking a mover.
const RUN_M := 1.35
const BLOOD := Color(0.55, 0.04, 0.03)
const DUST := Color(0.72, 0.69, 0.62)

## The host: PilotMode (franchise PLAY) or WatchLive (the franchise watch, nobody piloted). Both give viewer, pilot (a
## MatchPilot), bullets, weapon / body / hud / spectate (null when watching; only touched for the piloted soldier).
var mode
## The rifle every AI round is (the person's in PLAY, the stock rifle when watching).
var def: Dictionary
## Event log (the watch): every round as it ends, in order (see _on_round). Off in PLAY.
var log_rounds := false
var log: Array[Dictionary] = []
var hitboxes: PilotHitboxes
var rng := RandomNumberGenerator.new()
var _q: Array[Dictionary] = []   # per shooter: {from, to, times (clock s of his rounds still to go), aim, follow, k}
var _clock := 0.0
var _press := {}   # AI soldier id -> composure pressure (Shooter); the person's is his rifle's suppression
var _cad := {}     # soldier id -> {to, left (rounds of his string), rest, mode, next (s), walk, last (s), run}
var _pick := {}    # shooter id -> {to, at, index, ally}
var _stats := {}   # soldier id -> effective stats
## Rounds fired and where they went (tools, tests): rounds, at_pilot, body, pilot_hit, world, air, held (rounds of a
## tick his discipline kept), auto/burst/tap (strings by fire mode) (+ friendly, through_soft, world_near, held_ally,
## ducked when they happen).
var tally := {&"rounds": 0, &"at_pilot": 0, &"body": 0, &"pilot_hit": 0, &"world": 0, &"air": 0, &"held": 0,
	Shooter.AUTO: 0, Shooter.BURST: 0, Shooter.TAP: 0}


func _init(p_mode: Node, p_hitboxes: PilotHitboxes) -> void:
	mode = p_mode
	hitboxes = p_hitboxes
	def = mode.weapon.def if mode.weapon != null else FpsWeaponDefs.get_def(&"rifle")
	rng.randomize()


## MatchPilot.queue_volley: up to `shots` rounds from `c` at `target` this tick; first-round hit chance `aim`, later rounds
## `follow`, the cone widened by `k` (the difficulty, at him). Spaces them by his fire discipline over the tick and returns
## how many he fires (the rest go back in his magazine).
func volley(c: MatchEngine.Combatant, target: MatchEngine.Combatant, shots: int, aim: float, follow: float, k: float) -> int:
	var id := c.soldier.id
	var v: Dictionary = {}
	for e in _q:
		if e["from"] == id:   # rounds still to go: the new ones carry on after them
			v = e
			break
	if v.is_empty():
		v = {"from": id, "times": []}
		_q.append(v)
	v["to"] = target.soldier.id
	v["aim"] = aim
	v["follow"] = follow
	v["k"] = k
	var cad := _cad_of(id)
	if int(cad["to"]) != target.soldier.id:
		cad["to"] = target.soldier.id
		cad["left"] = 0
	var st := stats_of(id)
	var dist := c.pos.distance_to(target.pos)
	var times: Array = v["times"]
	var t := maxf(_clock, float(cad["next"]))
	var end := _clock + MatchEngine.TICK_SECONDS
	var used := 0
	while used < shots and t < end:
		if int(cad["left"]) <= 0:
			var pol := Shooter.policy(st, dist, pressure(id), rng)
			cad["left"] = int(pol["rounds"])
			cad["rest"] = float(pol["rest"])
			cad["mode"] = pol["mode"]
			tally[pol["mode"]] = int(tally.get(pol["mode"], 0)) + 1
		times.append(t)
		used += 1
		cad["left"] = int(cad["left"]) - 1
		t += RPM_GAP
		if int(cad["left"]) <= 0:
			t += float(cad["rest"])
	cad["next"] = t
	tally[&"held"] += shots - used
	if times.is_empty():
		_q.erase(v)
	return used


## MatchPilot.may_fire: whether rattled AI soldier `c` keeps his head down this tick instead of firing.
func ducks(c: MatchEngine.Combatant) -> bool:
	var ch := Shooter.duck_chance(pressure(c.soldier.id), stats_of(c.soldier.id))
	if ch <= 0.0 or rng.randf() >= ch:
		return false
	tally[&"ducked"] = int(tally.get(&"ducked", 0)) + 1
	return true


## Soldier `id`'s composure pressure (0..Shooter.MAX_PRESSURE): the person's is his rifle's suppression.
func pressure(id: int) -> float:
	if id == mode.pilot.soldier_id:
		return mode.weapon.suppression if mode.weapon != null else 0.0
	return float(_press.get(id, 0.0))


## Rattles soldier `id` by `amount` (Shooter.near_amount, Shooter.hit_amount): his Composure and Toughness resist it.
func press(id: int, amount: float) -> void:
	if amount <= 0.0:
		return
	if id == mode.pilot.soldier_id:
		mode.body.suppress(amount)
		return
	_press[id] = Shooter.add_pressure(float(_press.get(id, 0.0)), amount, stats_of(id))


func stats_of(id: int) -> Dictionary:
	if not _stats.has(id):
		var c: MatchEngine.Combatant = mode.viewer._by_id.get(id) if mode.viewer != null else null
		# His match ratings (the engine's: morale, chemistry, fatigue at kick-off), the same the hit chance uses.
		_stats[id] = (c._stats if not c._stats.is_empty() else c.soldier.effective_stats()) if c != null else {}
	return _stats[id]


func pending() -> int:
	var n := 0
	for v in _q:
		n += (v["times"] as Array).size()
	return n


## Every frame (PilotMode.frame): the AI's pressure ebbs, the rounds due now fly. `live`: the match is on (at a break,
## paused or held, nothing flies and the rounds still to go are dropped).
func update(delta: float, live: bool) -> void:
	if not live:
		_q.clear()
		return
	_clock += delta
	for id: int in _press.keys():
		var p := Shooter.decay(float(_press[id]), delta, stats_of(id))
		if p <= 0.0:
			_press.erase(id)
		else:
			_press[id] = p
	var i := 0
	while i < _q.size():
		var v := _q[i]
		var times: Array = v["times"]
		while not times.is_empty() and _clock >= float(times[0]):
			if not round_from(v, float(times.pop_front())):
				times.clear()
				break
		if times.is_empty():
			_q.remove_at(i)
		else:
			i += 1


## Spread (m, at the target) for hit chance `p` on a body of radius BODY_R: 2D normal, P(r < R) = p.
static func sigma(p: float) -> float:
	return BODY_R / sqrt(-2.0 * log(1.0 - clampf(p, 0.02, 0.98)))


## What the hands and the moment do to `sc`'s cone at `tc` (Shooter's live cone, on top of the engine's hit chance; below
## 1 tighter): his Accuracy for the range, his Grouping `run` (0..1) into a string, his Sway firing on the move, his
## Toughness when hurt, the target's Agility on the move, his Teamwork with friends close, his Anchor on the hill or his
## Breach onto a held one (KOTH).
func skill_mult(sc: MatchEngine.Combatant, tc: MatchEngine.Combatant, st: Dictionary, run: float) -> float:
	var m := Shooter.aim_mult(st, sc.pos.distance_to(tc.pos)) * Shooter.follow_mult(st, run)
	m *= Shooter.move_fire_mult(st, moving(sc)) * Shooter.wound_mult(st, sc.hp / 100.0)
	m *= Shooter.track_mult(stats_of(tc.soldier.id), moving(tc))
	var eng: MatchEngine = mode.viewer.engine if mode.viewer != null else null
	if eng == null:
		return m
	var near := []
	for a: MatchEngine.Combatant in eng.squads[sc.team]:
		if a != sc and a.alive:
			near.append(a.pos.distance_to(sc.pos))
	m *= Shooter.team_mult(st, near)
	if eng.mode() == MatchEngine.MODE_KOTH:
		if sc.on_point():
			m *= FpsRatings.anchor_spread_mult(st)
		elif tc.on_point():
			m *= FpsRatings.breach_spread_mult(st)
	return m


## How much of a full run (RUN_M a tick) `c` moved in the last engine tick, 0..1.
static func moving(c: MatchEngine.Combatant) -> float:
	return clampf(c.pos.distance_to(c.prev_pos) / RUN_M, 0.0, 1.0)


## One round of volley `v` (due at clock `t`), out of the shooter's muzzle into the bullet pool. False: the shooter or his
## target is gone (the rest of his rounds are not fired). Where it lands is decided when it gets there (_on_round).
func round_from(v: Dictionary, t := -1.0) -> bool:
	if t < 0.0:
		t = _clock
	var vw: MatchViewer3D = mode.viewer
	var sc: MatchEngine.Combatant = vw._by_id.get(int(v["from"]))
	var tc: MatchEngine.Combatant = vw._by_id.get(int(v["to"]))
	var sa: SoldierActor = vw.actors.get(int(v["from"]))
	if sc == null or tc == null or sa == null or not sc.alive or not tc.alive or vw.engine.finished:
		return false
	if not vw.engine.squads[sc.team].has(sc) or not vw.engine.squads[tc.team].has(tc):
		return false
	var sid := sc.soldier.id
	var muzzle: Node3D = sa.model.get_muzzle() if sa.model != null else null
	var from := muzzle.global_position if muzzle != null else sa.position + Vector3(0.0, SoldierActor.CHEST, 0.0)
	var pk := _aim_at(sc, tc, from)
	if bool(pk["ally"]):   # a teammate in the line: the round stays in the magazine
		tally[&"held_ally"] = int(tally.get(&"held_ally", 0)) + 1
		mode.pilot.refund(sc, 1)
		return true
	var aim: Vector3 = pk["point"]
	if not sa.can_fire(FpsRatings.norm(stats_of(sid), Stats.AGILITY)):   # the player's rule: no rounds out of a sprint
		sa.aim_shot(aim, false)   # he brings the rifle up onto it; the round stays in his magazine
		tally[&"held_sprint"] = int(tally.get(&"held_sprint", 0)) + 1
		mode.pilot.refund(sc, 1)
		return true
	sa.aim_shot(aim)   # his body and rifle square up to where the round goes
	if muzzle != null:
		from = muzzle.global_position
	var dir := (aim - from)
	var dist := dir.length()
	if dist < 0.2:
		return false
	dir /= dist
	var cad := _cad_of(sid)
	if t - float(cad["last"]) > Shooter.WALK_RESET_S:   # a pause: the muzzle settled, a new string
		cad["walk"] = Vector2.ZERO
		cad["run"] = 0
	cad["last"] = t
	var st := stats_of(sid)
	var p := lerpf(float(v["aim"]), float(v["follow"]), minf(float(cad["run"]) / FOLLOW_ROUNDS, 1.0))
	var s := sigma(p) * float(v["k"]) * Shooter.cone_mult(pressure(sid), st) \
		* skill_mult(sc, tc, st, float(cad["run"]) / FOLLOW_ROUNDS)
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var off := side * rng.randfn(0.0, s) + up * rng.randfn(0.0, s)
	dir = Shooter.walk_dir((aim + off - from).normalized(), cad["walk"])
	cad["walk"] = Shooter.recoil_step(cad["walk"], st, rng)
	cad["run"] = int(cad["run"]) + 1
	if sa.fx != null and muzzle != null:
		sa.fx.fire(muzzle)   # the flash; the round itself is the tracer
	if sa.model != null:
		sa.model.kick()
	tally[&"rounds"] += 1
	if tc.soldier.id == mode.pilot.soldier_id:
		tally[&"at_pilot"] += 1
	mode.bullets.spawn(from, dir, BulletPool.speed_of(def), dist + RANGE_PAD, ROUND_MASK,
		hitboxes.rids(sid), sc.team, _on_round, sid)
	return true


## The part of `tc` shooter `sc` aims at from `from`: {point, ally (hold fire)}. The pick (which bone point, or a
## teammate in the way) is kept PICK_S; the point follows the bone.
func _aim_at(sc: MatchEngine.Combatant, tc: MatchEngine.Combatant, from: Vector3) -> Dictionary:
	var sid := sc.soldier.id
	var tid := tc.soldier.id
	var pts := hitboxes.points(tid)
	var pk: Dictionary = _pick.get(sid, {})
	if pk.is_empty() or int(pk["to"]) != tid or _clock - float(pk["at"]) >= PICK_S or int(pk["index"]) >= pts.size():
		var team := sc.team
		var space: PhysicsDirectSpaceState3D = null
		if mode.bullets != null and mode.bullets.is_inside_tree():
			space = mode.bullets.get_world_3d().direct_space_state
		var is_target := func(col: Object) -> bool: return col is PilotHitboxes.Hitbox and (col as PilotHitboxes.Hitbox).soldier_id == tid
		var is_ally := func(col: Object) -> bool: return col is PilotHitboxes.Hitbox and (col as PilotHitboxes.Hitbox).team == team
		# A marksman (Grouping) goes for the head when he can see it.
		if not pts.is_empty() and rng.randf() < Shooter.head_aim_chance(stats_of(sid), sc.pos.distance_to(tc.pos)):
			var head := hitboxes.aim_point(tid, HitRegions.HEAD)
			hitboxes.touch(from, head)
			var hd := Shooter.pick_point(space, from, [head], ROUND_MASK,
				hitboxes.rids(sid), is_target, is_ally)
			if bool(hd["clear"]):
				pk = {"to": tid, "at": _clock, "index": 0, "ally": false, "head": true}
				_pick[sid] = pk
				return {"point": hitboxes.aim_point(tid, HitRegions.HEAD), "ally": false}
		for p: Vector3 in pts:
			hitboxes.touch(from, p)
		var got := Shooter.pick_point(space, from, pts, ROUND_MASK, hitboxes.rids(sid), is_target, is_ally)
		pk = {"to": tid, "at": _clock, "index": maxi(int(got["index"]), 0), "ally": bool(got["ally"])}
		_pick[sid] = pk
	if pk.get("head", false):
		return {"point": hitboxes.aim_point(tid, HitRegions.HEAD), "ally": false}
	if pts.is_empty():
		return {"point": hitboxes.aim_point(tid), "ally": bool(pk["ally"])}
	return {"point": pts[int(pk["index"])], "ally": bool(pk["ally"])}


func _cad_of(id: int) -> Dictionary:
	if not _cad.has(id):
		_cad[id] = {"to": -1, "left": 0, "rest": 0.0, "mode": Shooter.AUTO, "next": 0.0, "walk": Vector2.ZERO,
			"last": -10.0, "run": 0}
	return _cad[id]


## A round of an AI soldier ended where it really went: into a body (damage by region at the range it flew), a teammate
## (stopped, no damage), the world, or the air.
func _on_round(r: Dictionary) -> void:
	var vw: MatchViewer3D = mode.viewer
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
	if body == null or r["friendly"]:
		_log(r, sc, body, {})
	if body != null and r["friendly"]:
		tally[&"friendly"] = int(tally.get(&"friendly", 0)) + 1
		vw._burst(end, DUST, 1, 0.6)
		if sc != null:
			_near_miss(sc.team, from, end, sc.soldier.id)
		return
	if body != null and body.soldier_id == mode.pilot.soldier_id:
		tally[&"pilot_hit"] += 1
	if body != null:
		var got := {}
		if sc != null:
			got = _land(sc, body, float(r["distance"]), from, float(r["share"]))
		_log(r, sc, body, got)
		vw._burst(end, BLOOD, 3, 1.4)
	else:
		if r["hit"]:
			vw._burst(end, DUST, 2, 1.0)
		if sc != null:
			_near_miss(sc.team, from, end, sc.soldier.id)


## One event-log entry (log_rounds): the match clock (engine seconds, MatchEngine.TICK_SECONDS a tick), who fired, where
## from and where it ended, what it hit (hit_id, region; -1 the world or the air), the damage it did and the result
## (-1 no effect, 0 wound, 1 kill), the share of its punch left (soft cover it went through) and whether it was stopped by
## a teammate. Replay is this log played back, not a re-sim.
func _log(r: Dictionary, sc: MatchEngine.Combatant, body: PilotHitboxes.Hitbox, got: Dictionary) -> void:
	if not log_rounds:
		return
	var eng: MatchEngine = mode.viewer.engine
	log.append({"tick": eng._tick, "clock": snappedf(float(eng._tick) * MatchEngine.TICK_SECONDS + _clock_frac(), 0.001),
		"from_id": sc.soldier.id if sc != null else int(r["data"]),
		"from": r["origin"], "end": r["position"], "hit": bool(r["hit"]),
		"hit_id": body.soldier_id if body != null else -1, "region": body.region if body != null else &"",
		"dmg": float(got.get("dmg", 0.0)), "result": int(got.get("result", -1)), "share": float(r["share"]),
		"penetrated": int(r["penetrated"]), "friendly": body != null and bool(r["friendly"])})


func _clock_frac() -> float:
	return fmod(_clock, MatchEngine.TICK_SECONDS)

## A round of the person's (FpsWeapon.landed, PilotMode): one that missed the AI it passed rattles them as theirs rattle
## him (a hit presses through PilotMode._hit).
func on_pilot_round(result: Dictionary) -> void:
	if not result.has("origin") or not result.has("position"):
		return
	var me: MatchEngine.Combatant = mode.pilot.combatant()
	if me == null:
		return
	var hit_id := -1
	var col: Object = result.get("collider")
	if is_instance_valid(col) and col is PilotHitboxes.Hitbox:
		hit_id = (col as PilotHitboxes.Hitbox).soldier_id
	_near_miss(me.team, result["origin"], result["position"], hit_id)


## The round of AI soldier `sc` hit `box`: damage by region into the engine, pressure on the one hit; the flinch, or the
## fall where he stands.
## Returns {dmg, result (-1 nothing: he was already down or out, 0 wounded, 1 killed)} for the event log.
func _land(sc: MatchEngine.Combatant, box: PilotHitboxes.Hitbox, dist: float, from: Vector3, share := 1.0) -> Dictionary:
	var vw: MatchViewer3D = mode.viewer
	var tc: MatchEngine.Combatant = vw._by_id.get(box.soldier_id)
	if tc == null:
		return {}
	var head := box.is_head()
	var dmg := FpsWeapon.damage_at(def, dist) * box.mult() * share * MatchEngine.BULLET_DAMAGE_SCALE
	var r: int = mode.pilot.land_from(sc, tc, dmg, head)
	var out := {"dmg": dmg, "result": r}
	if r < 0:
		return out
	var dir := box.global_position - from
	if r == 0:
		CombatReactions.wound(tc, box.region)
	if box.soldier_id == mode.pilot.soldier_id:
		press(box.soldier_id, Shooter.hit_amount(dmg))
		mode.hud.incoming(Vector2(from.x, from.z), true)
		mode.hud.flash(minf(1.0, dmg / 30.0))
		if head and mode.body.actor != null:
			mode.body.actor.notify_headshot(dir)
		return out
	if r == 0:
		press(box.soldier_id, Shooter.hit_amount(dmg))
	var a: SoldierActor = vw.actors.get(box.soldier_id)
	if a == null:
		return out
	if r == 0:
		if head:
			a.notify_headshot(dir)
		else:
			a.notify_hit(box.region, dir, CombatReactions.big_hit(box.region, dmg), box.bone())
		return out
	tc.pos = Vector2(a.position.x, a.position.z)
	tc.prev_pos = tc.pos
	vw._consume_events()
	a.notify_kill(Vector2(from.x, from.z), head, box.region)
	a.push_snapshot({"id": tc.soldier.id, "team": tc.team, "pos": tc.pos, "prev_pos": tc.pos, "hp": 0.0, "alive": false})
	return out


## A round of a team-`team` rifle from `from` that ended at `end` without hurting anyone (`skip`: whoever it did hit):
## everyone of the other team it passed close to the head is rattled; him, it also shows where it came from.
func _near_miss(team: int, from: Vector3, end: Vector3, skip := -1) -> void:
	var vw: MatchViewer3D = mode.viewer
	for id: int in vw.actors:
		if id == skip:
			continue
		var c: MatchEngine.Combatant = vw._by_id.get(id)
		if c == null or not c.alive or c.team == team or not vw.engine.squads[c.team].has(c):
			continue
		var me: bool = id == mode.pilot.soldier_id
		if me and mode.spectate.dead:
			continue
		if not me and not hitboxes.near(id, from, end, NEAR_MISS_M):
			continue   # nowhere near his pose (lazy hitboxes: no need to pose him)
		var head: Vector3 = mode.body.global_position + Vector3(0.0, PilotMode.EYE, 0.0) if me \
			else hitboxes.aim_point(id, HitRegions.HEAD)
		var d := Geometry3D.get_closest_point_to_segment(head, from, end).distance_to(head)
		if d >= NEAR_MISS_M:
			continue
		press(id, Shooter.near_amount(d))
		if me:
			mode.hud.incoming(Vector2(from.x, from.z), false)
