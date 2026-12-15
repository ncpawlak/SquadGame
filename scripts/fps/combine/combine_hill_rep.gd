class_name CombineHillRep
extends RefCounted
## One Hill rep of Combine 2.0: one continuous sequence on the berm, three scored phases. Pure logic with no nodes,
## seeded, so the same seed, steps and shots give the same rep. The slice feeds in the recruit (feet position, health,
## low/standing), his shots and his hits on OPFOR, and his going down; it draws the OPFOR (CombineOpfor) and turns
## their `fire` events into PilotBody.apply_damage.
##   BREACH   5 defenders hold A. Put them all down, then stand in ring A for CAPTURE_SECS. Out of time or downed ends it
##            uncaptured.
##   CALL     the coach calls the counter-attack (CALL_SECS)
##   ANCHOR   the counter-attack never lets up: ANCHOR_FIRST come up the 3 lanes at the bell, then a fresh one every
##            ANCHOR_EVERY s while fewer than ANCHOR_MAX_ALIVE are up; hold for ANCHOR_SECS, scored on seconds in ring A and kills.
##            Downed ends it early.
##   RADIO    "B is falling, flank left!" (RADIO_SECS)
##   RETAKE   B's 2 defenders; pick a route (open lane, trench, long flank), arrive before B's clock, contest from cover,
##            put them down and stand in ring B for CAPTURE_SECS.
##   DOWNED   the recruit is down (DOWNED_SECS), then up and on to the next phase
##   DONE     raws() holds one CombineScoring raw per task (breach, anchor, retake)
## advance() returns the events of the step, in order, as {"type": ...} dictionaries:
##   phase {phase}   spawn {opfor}   fire {opfor, hit, damage, from}   move/reposition {opfor, to}   kill {opfor}
##   captured {ring}   route {route}   arrived {}   revive {}   done {}

enum Phase { READY, BREACH, CALL, ANCHOR, RADIO, RETAKE, DOWNED, DONE }

const TASKS: Array[StringName] = [&"breach", &"anchor", &"retake"]
const RING_A_R := 4.0
const RING_B_R := 3.5
const CAPTURE_SECS := 3.0
const CALL_SECS := 2.5
const RADIO_SECS := 3.0
const DOWNED_SECS := 3.0
## The hold's continuous waves: ANCHOR_FIRST at the bell (one per lane), then one every ANCHOR_EVERY s (seeded lane)
## while fewer than ANCHOR_MAX_ALIVE are up, until ANCHOR_LAST_SPAWN s before the end.
const ANCHOR_FIRST := 3
const ANCHOR_EVERY := 3.5
const ANCHOR_MAX_ALIVE := 5
const ANCHOR_LAST_SPAWN := 6.0
const B_DEFENDERS := 2
const B_CLOCK := 30.0
## Within this of B the recruit has arrived: exposure stops and contesting (from cover or not) starts.
const ARRIVE_M := 12.0
## A route locks once the recruit is this close to its painted lane and this far along it.
const ROUTE_NEAR := 2.5
const ROUTE_LOCK_M := 5.0
## The recruit counts as in cover within this of plywood or a cover wall.
const COVER_M := 1.4
const EYE_UP := 1.55
const EYE_LOW := 1.0
const SIGHT_STEP := 0.4

var seed_value := 0
var practice := false
var phase := Phase.READY
## Seconds since the current phase started.
var t := 0.0
var opfor: Array[CombineOpfor] = []
var player := Vector3.ZERO
var player_low := false
var player_hp := 100.0

# breach
var b_kills := 0
var b_hits := 0
var b_shots := 0
var b_secs := 0.0
var b_health := 0.0
var b_captured := false
# anchor
var a_held := 0.0
var a_kills := 0
var a_downed := false
var a_spawned := 0
var _a_next := 0.0
# retake
var route: StringName = &""
var arrive_secs := -1.0
var exposure := 0.0
var contest_secs := 0.0
var cover_secs := 0.0
var retaken := false
## Seconds the recruit has stood in the live ring with the ring clear (resets on leaving).
var capture := 0.0

var _rng := RandomNumberGenerator.new()
var _after_down := Phase.DONE
var _ended: Dictionary = {}
var _next_id := 0

static var _blockers: Array = []


func _init(seed_v := 0, is_practice := false) -> void:
	seed_value = seed_v
	practice = is_practice
	_rng.seed = seed_v * 2654435761 + 11


func start() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if phase == Phase.READY:
		_enter(Phase.BREACH, ev)
	return ev


func is_done() -> bool:
	return phase == Phase.DONE


## The scored task of the phase (or the one coming next in CALL / RADIO / DOWNED).
func task() -> StringName:
	match phase:
		Phase.READY, Phase.BREACH:
			return &"breach"
		Phase.CALL, Phase.ANCHOR:
			return &"anchor"
		Phase.DOWNED:
			return &"anchor" if _after_down == Phase.RADIO else (&"breach" if _after_down == Phase.CALL else &"retake")
	return &"retake"


static func ring_a() -> Vector2:
	return CombineStations.HILL_BERM["pos"]


static func ring_b() -> Vector2:
	return CombineStations.find(&"hill")["anchors"]["hill_ring_b"]


func player2() -> Vector2:
	return Vector2(player.x, player.z)


func player_eye() -> Vector3:
	return player + Vector3.UP * (EYE_LOW if player_low else EYE_UP)


func in_ring_a() -> bool:
	return player2().distance_to(ring_a()) <= RING_A_R


func in_ring_b() -> bool:
	return player2().distance_to(ring_b()) <= RING_B_R


func alive_opfor() -> int:
	var n := 0
	for o in opfor:
		n += 1 if o.alive else 0
	return n


## Seconds left in the phase (breach: to the limit; anchor: the hold; retake: B's clock).
func time_left() -> float:
	match phase:
		Phase.BREACH:
			return maxf(CombineScoring.BREACH_PAR * CombineScoring.BREACH_LIMIT_MULT - t, 0.0)
		Phase.ANCHOR:
			return maxf(CombineScoring.ANCHOR_SECS - t, 0.0)
		Phase.RETAKE:
			return maxf(B_CLOCK - t, 0.0)
	return 0.0


func capture_frac() -> float:
	return clampf(capture / CAPTURE_SECS, 0.0, 1.0)


func cover_share() -> float:
	return cover_secs / contest_secs if contest_secs > 0.0 else 0.0


## The recruit takes a shot; `hit_opfor` is the OPFOR id it hit (-1 for a miss).
func player_shot(hit_opfor := -1) -> void:
	if phase != Phase.BREACH:
		return
	b_shots += 1
	if hit_opfor >= 0:
		b_hits += 1


## Damage from the recruit on OPFOR `id`. True when it puts him down.
func damage_opfor(id: int, amount: float) -> bool:
	var o := find_opfor(id)
	if o == null or not o.take_damage(amount):
		return false
	match phase:
		Phase.BREACH:
			b_kills += 1
		Phase.ANCHOR:
			a_kills += 1
	return true


func find_opfor(id: int) -> CombineOpfor:
	for o in opfor:
		if o.id == id:
			return o
	return null


## The recruit went down (PilotBody.downed).
func player_downed() -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	match phase:
		Phase.BREACH:
			_end_breach()
			_after_down = Phase.CALL
		Phase.ANCHOR:
			a_downed = true
			_after_down = Phase.RADIO
		Phase.RETAKE:
			_after_down = Phase.DONE
		_:
			return ev
	_enter(Phase.DOWNED, ev)
	return ev


## One step with the recruit at `feet` (world), `hp` health left and `low` (kneeling / crouched).
func advance(dt: float, feet: Vector3, hp := 100.0, low := false) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	player = feet
	player_hp = hp
	player_low = low
	if phase == Phase.READY or phase == Phase.DONE:
		return ev
	t += dt
	var fighting := phase in [Phase.BREACH, Phase.ANCHOR, Phase.RETAKE]
	if fighting:
		var eye := player_eye()
		for o in opfor:
			ev.append_array(o.tick(dt, eye, sight))
	match phase:
		Phase.BREACH:
			if alive_opfor() == 0 and in_ring_a():
				capture += dt
			else:
				capture = 0.0
			if capture >= CAPTURE_SECS:
				b_captured = true
				_end_breach()
				ev.append({"type": "captured", "ring": &"a"})
				_enter(Phase.CALL, ev)
			elif time_left() <= 0.0:
				_end_breach()
				_enter(Phase.CALL, ev)
		Phase.CALL:
			if t >= CALL_SECS:
				_enter(Phase.ANCHOR, ev)
		Phase.ANCHOR:
			if a_spawned == 0:
				for i in ANCHOR_FIRST:
					_spawn_attacker(ev, i)
				_a_next = ANCHOR_EVERY
			elif t >= _a_next and time_left() > ANCHOR_LAST_SPAWN:
				_a_next = t + ANCHOR_EVERY
				if alive_opfor() < ANCHOR_MAX_ALIVE:
					_spawn_attacker(ev)
			if in_ring_a():
				a_held += dt
			if time_left() <= 0.0:
				_enter(Phase.RADIO, ev)
		Phase.RADIO:
			if t >= RADIO_SECS:
				_enter(Phase.RETAKE, ev)
		Phase.RETAKE:
			_retake_step(dt, ev)
		Phase.DOWNED:
			if t >= DOWNED_SECS:
				ev.append({"type": "revive"})
				_enter(_after_down, ev)
	return ev


## One CombineScoring raw per task played so far (all three once DONE).
func raws() -> Dictionary:
	var out := {}
	if _ended.has(&"breach"):
		out[&"breach"] = {"opfor": CombineScoring.BREACH_OPFOR, "kills": b_kills, "hits": b_hits, "shots": b_shots,
			"par": CombineScoring.BREACH_PAR, "secs": b_secs, "health": b_health, "captured": b_captured}
	if _ended.has(&"anchor"):
		out[&"anchor"] = {"hold_secs": CombineScoring.ANCHOR_SECS, "held": a_held, "kills": a_kills,
			"attackers": a_spawned, "downed": a_downed, "downs": 1 if a_downed else 0}
	if _ended.has(&"retake"):
		out[&"retake"] = {"clock": B_CLOCK, "arrive_secs": arrive_secs if arrive_secs >= 0.0 else B_CLOCK * 2.0,
			"exposure": exposure, "cover_share": cover_share(), "retaken": retaken,
			"route": String(route) if route != &"" else "direct"}
	return out


## The 0..100 score of each finished task (CombineScoring.score_task).
func task_scores() -> Dictionary:
	var out := {}
	var r := raws()
	for k in r:
		out[k] = float(CombineScoring.score_task(k, r[k])["score"])
	return out


# ---- phases ---------------------------------------------------------------------------------------------------------

func _enter(p: Phase, ev: Array[Dictionary]) -> void:
	if phase == Phase.ANCHOR and p != Phase.ANCHOR:
		_ended[&"anchor"] = true
	if phase == Phase.RETAKE or (phase == Phase.DOWNED and p == Phase.DONE):
		_ended[&"retake"] = true
	phase = p
	t = 0.0
	capture = 0.0
	if p in [Phase.CALL, Phase.RADIO, Phase.DONE]:
		opfor.clear()
	match p:
		Phase.BREACH:
			for i in CombineScoring.BREACH_OPFOR:
				var spots: Array = []
				for k in CombineScoring.BREACH_OPFOR:
					spots.append(CombineStations.find(&"hill")["anchors"]["opfor_defend_%d" % k])
				_add(CombineOpfor.new(_next_id, CombineOpfor.Kind.DEFEND, spots, i, ring_a(), seed_value), ev)
		Phase.RETAKE:
			var cover: Array = CombineStations.HILL_B_COVER.duplicate()
			var skip := _rng.randi_range(0, cover.size() - 1)
			for i in cover.size():
				if i != skip and opfor.size() < B_DEFENDERS:
					_add(CombineOpfor.new(_next_id, CombineOpfor.Kind.DEFEND, cover, i, ring_b(), seed_value), ev)
		Phase.DONE:
			_ended[&"retake"] = true
			ev.append({"type": "phase", "phase": p})
			ev.append({"type": "done"})
			return
	ev.append({"type": "phase", "phase": p})


func _add(o: CombineOpfor, ev: Array[Dictionary]) -> void:
	o.mates = opfor
	opfor.append(o)
	_next_id += 1
	ev.append({"type": "spawn", "opfor": o.id})


func _end_breach() -> void:
	if _ended.has(&"breach"):
		return
	_ended[&"breach"] = true
	b_secs = t
	b_health = player_hp


func _spawn_attacker(ev: Array[Dictionary], lane_i := -1) -> void:
	var lanes: Array = CombineStations.HILL_LANES
	var lane: Array = lanes[lane_i if lane_i >= 0 else _rng.randi_range(0, lanes.size() - 1)]
	_add(CombineOpfor.new(_next_id, CombineOpfor.Kind.ATTACK, lane.duplicate(), 0, ring_a(), seed_value), ev)
	a_spawned += 1


func _retake_step(dt: float, ev: Array[Dictionary]) -> void:
	var p := player2()
	if route == &"":
		for k in CombineStations.HILL_ROUTES:
			if route_progress(k, p) >= ROUTE_LOCK_M:
				route = k
				ev.append({"type": "route", "route": k})
				break
	if arrive_secs < 0.0:
		if p.distance_to(ring_b()) <= ARRIVE_M:
			arrive_secs = t
			ev.append({"type": "arrived"})
		elif seen_by_opfor():
			exposure += dt
	elif alive_opfor() > 0:
		contest_secs += dt
		if near_cover(p):
			cover_secs += dt
	if alive_opfor() == 0 and in_ring_b():
		capture += dt
	else:
		capture = 0.0
	if capture >= CAPTURE_SECS:
		retaken = true
		ev.append({"type": "captured", "ring": &"b"})
		_enter(Phase.DONE, ev)
	elif time_left() <= 0.0:
		_enter(Phase.DONE, ev)


## How far along route `k` the recruit at `p` is (m), or -1 when he's not on its painted lane.
static func route_progress(k: StringName, p: Vector2) -> float:
	var pts: Array = CombineStations.HILL_ROUTES[k]
	var along := 0.0
	var best := -1.0
	var best_d := ROUTE_NEAR
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := q.distance_to(p)
		if d <= best_d:
			best_d = d
			best = along + a.distance_to(q)
		along += a.distance_to(b)
	return best


func seen_by_opfor() -> bool:
	var eye := player_eye()
	for o in opfor:
		if o.alive and sight(o.eye(), eye):
			return true
	return false


# ---- sight and cover on the Hill ------------------------------------------------------------------------------------

## Clear line of sight from `a` to `b` (world points) over the berm and past the Hill's plywood and cover walls.
static func sight(a: Vector3, b: Vector3) -> bool:
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var dist := a2.distance_to(b2)
	var box := Rect2(a2, Vector2.ZERO).expand(b2).grow(1.0)
	var near: Array = []
	for bl in blockers():
		if box.intersects(bl["aabb"]):
			near.append(bl)
	var n := maxi(1, ceili(dist / SIGHT_STEP))
	for k in range(1, n):
		var f := float(k) / n
		var p := a2.lerp(b2, f)
		var y := lerpf(a.y, b.y, f)
		if y < CombineStations.ground_height(p.x, p.y) + 0.05:
			return false
		for bl in near:
			if y < float(bl["top"]) and _inside(bl, p, 0.0):
				return false
	return true


## True within COVER_M of plywood or a cover wall.
static func near_cover(p: Vector2) -> bool:
	for bl in blockers():
		if bl["cover"] and _inside(bl, p, COVER_M):
			return true
	return false


## The Hill's sight blockers: plywood (boxes about a metre tall) and its walls, as {aabb, top, cover, a, b, half}.
static func blockers() -> Array:
	if not _blockers.is_empty():
		return _blockers
	var s := CombineStations.find(&"hill")
	for bx in s["boxes"]:
		var size: Vector3 = bx["size"]
		if size.y < 0.6:
			continue
		var c: Vector3 = bx["pos"]
		var r := Rect2(Vector2(c.x - size.x * 0.5, c.z - size.z * 0.5), Vector2(size.x, size.z))
		_blockers.append({"aabb": r, "top": c.y + size.y * 0.5, "cover": size.y <= 1.2, "rect": r})
	for w in s["walls"]:
		var a: Vector2 = w["a"]
		var b: Vector2 = w["b"]
		var half: float = float(w["t"]) * 0.5
		var r := Rect2(a, Vector2.ZERO).expand(b).grow(half)
		_blockers.append({"aabb": r, "top": float(w["h"]), "cover": float(w["h"]) <= 1.6, "a": a, "b": b, "half": half})
	return _blockers


static func _inside(bl: Dictionary, p: Vector2, pad: float) -> bool:
	if bl.has("rect"):
		return (bl["rect"] as Rect2).grow(pad).has_point(p)
	var q := Geometry2D.get_closest_point_to_segment(p, bl["a"], bl["b"])
	return q.distance_to(p) <= float(bl["half"]) + pad
