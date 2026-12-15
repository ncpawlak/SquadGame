class_name CombineMingle
extends RefCounted
## The concourse recruits milling about between drills: pure seeded logic (no nodes) that CombineNpcCrowd plays on the
## mingling_prospect anchors. Each agent wanders between random free spots, or stands in a loose group of 2-4 on a
## ring facing its middle. Groups form (an idle recruit starts one, walkers join it) and break up (each member drifts
## off when his own timer runs out) at random. The same seed and steps give the same moves.
## A free spot (is_free_spot) keeps clear of the station doorways (DOOR_R around every gate), the walls, the concourse
## boxes and mats, the static NPCs, the player's path from his spawn to the Range and the player himself; a walk is
## only taken when its whole line is free, and walkers keep SEPARATION from everyone. A walker steers around the
## recruits ahead of him (veering to his own right, so two meeting head-on pass instead of locking up) and, if he
## still makes under STUCK_MOVE of headway in STUCK_TIME, gives up on his spot (or group) and picks a fresh one.

enum State { IDLE, WALK, GROUP }

const SPEED := 1.4
const SEPARATION := 0.8
const DOOR_R := 3.5
const DOOR_IN := 1.0
const WALL_MARGIN := 2.0
const STATIC_R := 1.2
const OBSTACLE_PAD := 0.7
const PATH_HALF := 1.6
const PLAYER_R := 1.8
const RING := Vector2(0.9, 1.2)
const MAX_GROUP := 4
const GROUP_STAY := Vector2(10.0, 24.0)
const IDLE_STAY := Vector2(2.0, 6.0)
const AVOID_R := 1.8
const STUCK_TIME := 1.0
const STUCK_MOVE := 0.3
## A walker held up this long stands (the idle plays) instead of treading on the spot.
const HALT := 0.3
## Detour headings tried when the straight step is blocked (radians off the steered heading; his right first).
const DETOURS := [0.0, -0.5, 0.5, -1.0, 1.0, -1.57, 1.57]
const SAMPLE := 0.4

static var _door_cache: Array[Vector2] = []

## {pos, yaw, state, target, group, slot, timer, blocked, speed, since, check}
var agents: Array[Dictionary] = []
## id -> {center, radius, base, members: Array}
var groups := {}
## The player on the floor (x, z); far away when unknown.
var player_pos := Vector2(INF, INF)
## Extra keep-outs on the floor (CombineNpcCrowd: the floor the other NPCs' clips sweep): func(p: Vector2) -> bool.
var keep_out: Callable
## Times a stuck walker gave up and picked a new spot.
var repicks := 0
## Recruits who walked over to join a group.
var joins := 0
var _rng := RandomNumberGenerator.new()
var _rects: Array[Rect2] = []
var _points: Array[Vector2] = []
var _path: Array = []
var _next_id := 0


## `count` minglers from `seed_value`: about two thirds start in groups of 2-3, the rest walking. `statics` are the
## other NPCs' floor spots, which minglers keep clear of.
func _init(seed_value: int, count: int, statics: Array[Vector2] = []) -> void:
	_rng.seed = seed_value
	_build_blockers(statics)
	for i in count:
		agents.append({"pos": Vector2(INF, INF), "yaw": 0.0, "state": State.IDLE, "target": Vector2(INF, INF),
				"group": -1, "slot": -1, "timer": 0.0, "blocked": 0.0, "speed": 0.0, "since": 0.0,
				"check": Vector2.ZERO})
	var i := 0
	while i < count:
		var left := count - i
		var size := 1 if left == 1 or _rng.randf() < 0.3 else mini(left, _rng.randi_range(2, 3))
		if size == 1 or not _seed_group(i, size):
			size = 1
			var p := _random_spot(i, 1.2)
			agents[i]["pos"] = p if p != Vector2.INF else Vector2(10, -2 + i)
			agents[i]["target"] = agents[i]["pos"]
			_wander(i)
		i += size


## The doorway keep-outs: a DOOR_R disc DOOR_IN m inside every station gate.
static func doorway_clear(p: Vector2) -> bool:
	if _door_cache.is_empty():
		for s in CombineStations.all():
			for g: Vector2 in [s["entry"], s["exit"]]:
				_door_cache.append(g + CombineStations.inward(g) * DOOR_IN)
	for d in _door_cache:
		if p.distance_to(d) < DOOR_R:
			return false
	return true


## The yaw that faces floor direction `d` (models look down -Z).
static func yaw_to(d: Vector2) -> float:
	return atan2(-d.x, -d.y)


func is_free_spot(p: Vector2) -> bool:
	var h := CombineStations.CONCOURSE_HALF - WALL_MARGIN
	if absf(p.x) > h or absf(p.y) > h or not doorway_clear(p) or p.distance_to(player_pos) < PLAYER_R:
		return false
	for r in _rects:
		if r.has_point(p):
			return false
	if keep_out.is_valid() and keep_out.call(p):
		return false
	for q in _points:
		if p.distance_to(q) < STATIC_R:
			return false
	for s in _path:
		if Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_to(p) < PATH_HALF:
			return false
	return true


func position(i: int) -> Vector2:
	return agents[i]["pos"]


func yaw(i: int) -> float:
	return agents[i]["yaw"]


## Walking and making headway (a walker held up for HALT stands still meanwhile).
func is_walking(i: int) -> bool:
	return agents[i]["state"] == State.WALK and agents[i]["blocked"] < HALT


## His ground speed over the last step (m/s).
func speed(i: int) -> float:
	return agents[i]["speed"]


## Standing in a group with at least one other member (chats) rather than alone.
func is_grouped(i: int) -> bool:
	var a: Dictionary = agents[i]
	return a["state"] == State.GROUP and groups.has(a["group"]) and (groups[a["group"]]["members"] as Array).size() >= 2


## Groups with at least two members standing in them now.
func formed_groups() -> int:
	var n := 0
	for id in groups:
		var standing := 0
		for m in groups[id]["members"]:
			if agents[m]["state"] == State.GROUP:
				standing += 1
		if standing >= 2:
			n += 1
	return n


func step(dt: float) -> void:
	for i in agents.size():
		var a := agents[i]
		a["speed"] = 0.0
		match a["state"]:
			State.WALK:
				_walk(i, dt)
			State.IDLE:
				a["timer"] -= dt
				if a["timer"] <= 0.0:
					_decide(i)
			State.GROUP:
				a["timer"] -= dt
				if a["timer"] <= 0.0:
					_leave(i)
					_wander(i)
				else:
					a["yaw"] = yaw_to(groups[a["group"]]["center"] - a["pos"])


func _build_blockers(statics: Array[Vector2]) -> void:
	var c := CombineStations.concourse()
	for b in c["boxes"]:
		var pos: Vector3 = b["pos"]
		var size: Vector3 = b["size"]
		_rects.append(Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z).grow(OBSTACLE_PAD))
	for m in c["marks"]:
		var pos: Vector2 = m["pos"]
		var size: Vector2 = m["size"]
		_rects.append(Rect2(pos - size * 0.5, size).grow(OBSTACLE_PAD))
	_points = statics.duplicate()
	if statics.is_empty():
		for n in c["npc"]:
			if n["role"] != CombineStations.ROLE_MINGLING:
				_points.append(n["pos"])
	var range_entry: Vector2 = CombineStations.find(&"range")["entry"]
	_path = [[c["anchors"]["player_spawn"], range_entry]]


func _walk(i: int, dt: float) -> void:
	var a := agents[i]
	var p: Vector2 = a["pos"]
	var d: Vector2 = a["target"] - p
	if d.length() < 0.02:
		_arrive(i)
		return
	a["since"] += dt
	if a["since"] >= STUCK_TIME:
		var stuck: bool = p.distance_to(a["check"]) < STUCK_MOVE
		a["since"] = 0.0
		a["check"] = p
		if stuck:
			repicks += 1
			_leave(i)
			_wander(i)
			return
	var step := minf(SPEED * dt, d.length())
	var nxt := Vector2.INF
	var heading := _steer(i, p, d.normalized())
	for off: float in DETOURS:
		var q := p + heading.rotated(off) * step
		if _step_ok(i, p, q):
			nxt = q
			break
	if nxt == Vector2.INF:
		a["blocked"] += dt
		return
	a["blocked"] = 0.0
	a["speed"] = p.distance_to(nxt) / dt if dt > 0.0 else 0.0
	a["pos"] = nxt
	a["yaw"] = lerp_angle(a["yaw"], yaw_to(nxt - p), minf(1.0, dt * 8.0))
	if nxt.distance_to(a["target"]) < 0.02:
		_arrive(i)


## His heading toward `want`, pushed off the recruits close ahead and veered to his right past them.
func _steer(i: int, p: Vector2, want: Vector2) -> Vector2:
	var push := Vector2.ZERO
	var right := Vector2(-want.y, want.x)
	for j in agents.size():
		if j == i:
			continue
		var off: Vector2 = p - agents[j]["pos"]
		var dist := off.length()
		if dist < 0.001 or dist > AVOID_R or want.dot(-off / dist) < 0.0:
			continue
		var w := (AVOID_R - dist) / AVOID_R
		push += (off / dist + right) * w
	return (want + push).normalized() if (want + push).length() > 0.01 else right


## A step from `p` to `q` keeps clear of everyone and stays on free floor (or leaves a spot gone bad, e.g. the player
## walked up to him).
func _step_ok(i: int, p: Vector2, q: Vector2) -> bool:
	if _crowded(p, q, i):
		return false
	return is_free_spot(q) or (not is_free_spot(p) and _in_bounds(q))


func _in_bounds(p: Vector2) -> bool:
	var h := CombineStations.CONCOURSE_HALF - WALL_MARGIN
	return absf(p.x) <= h and absf(p.y) <= h and not _rects.any(func(r: Rect2) -> bool: return r.has_point(p))


## Moving from `p` to `nxt` would close in on another recruit within SEPARATION, or on the player.
func _crowded(p: Vector2, nxt: Vector2, i: int) -> bool:
	if nxt.distance_to(player_pos) < PLAYER_R * 0.7 and nxt.distance_to(player_pos) < p.distance_to(player_pos):
		return true
	for j in agents.size():
		if j != i:
			var q: Vector2 = agents[j]["pos"]
			if nxt.distance_to(q) < SEPARATION and nxt.distance_to(q) < p.distance_to(q):
				return true
	return false


func _arrive(i: int) -> void:
	var a := agents[i]
	a["blocked"] = 0.0
	if a["group"] >= 0:
		a["state"] = State.GROUP
		a["timer"] = _roll(GROUP_STAY)
		a["yaw"] = yaw_to(groups[a["group"]]["center"] - a["pos"])
	else:
		a["state"] = State.IDLE
		a["timer"] = _roll(IDLE_STAY)


func _decide(i: int) -> void:
	var open: Array = []
	for id in groups:
		if groups[id]["members"].size() < MAX_GROUP:
			open.append(id)
	var r := _rng.randf()
	if not open.is_empty() and r < 0.55 and _join(i, open[_rng.randi() % open.size()]):
		return
	if r < 0.8 and _start_group(i):
		return
	_wander(i)


func _join(i: int, id: int) -> bool:
	var g: Dictionary = groups[id]
	for k in MAX_GROUP:
		if g["members"].any(func(m: int) -> bool: return agents[m]["slot"] == k):
			continue
		var t := _slot_pos(g, k)
		if not _path_clear(agents[i]["pos"], t, id):
			continue
		g["members"].append(i)
		_go(i, t, id, k)
		joins += 1
		return true
	return false


func _start_group(i: int) -> bool:
	var g := _new_group(i)
	if g.is_empty() or not _path_clear(agents[i]["pos"], _slot_pos(g, 0), -1):
		return false
	var id := _add_group(g, [i])
	_go(i, _slot_pos(g, 0), id, 0)
	return true


## Seeds `size` recruits from `first` standing in a fresh group already.
func _seed_group(first: int, size: int) -> bool:
	var g := _new_group(-1)
	if g.is_empty():
		return false
	var members := range(first, first + size)
	var id := _add_group(g, members)
	for k in size:
		var a := agents[first + k]
		a["pos"] = _slot_pos(g, k)
		a["target"] = a["pos"]
		a["group"] = id
		a["slot"] = k
		a["state"] = State.GROUP
		a["timer"] = _roll(GROUP_STAY) * _rng.randf_range(0.3, 1.0)
		a["yaw"] = yaw_to(g["center"] - a["pos"])
	return true


## A free ring for a new group (every slot free, clear of the others), or {}.
func _new_group(i: int) -> Dictionary:
	for _t in 40:
		var radius := _rng.randf_range(RING.x, RING.y)
		var c := _random_spot(i, radius + 1.0)
		if c == Vector2.INF:
			return {}
		var g := {"center": c, "radius": radius, "base": _rng.randf() * TAU, "members": []}
		var ok := true
		for k in MAX_GROUP:
			ok = ok and is_free_spot(_slot_pos(g, k))
		if ok:
			return g
	return {}


func _add_group(g: Dictionary, members: Array) -> int:
	var id := _next_id
	_next_id += 1
	g["members"] = members
	groups[id] = g
	return id


func _leave(i: int) -> void:
	var a := agents[i]
	var id: int = a["group"]
	if id >= 0 and groups.has(id):
		groups[id]["members"].erase(i)
		if groups[id]["members"].is_empty():
			groups.erase(id)
	a["group"] = -1
	a["slot"] = -1


func _wander(i: int) -> void:
	for _t in 20:
		var t := _random_spot(i, 1.0)
		if t != Vector2.INF and _path_clear(agents[i]["pos"], t, -1):
			_go(i, t, -1, -1)
			return
	agents[i]["state"] = State.IDLE
	agents[i]["timer"] = 1.0


func _go(i: int, t: Vector2, group: int, slot: int) -> void:
	var a := agents[i]
	a["target"] = t
	a["group"] = group
	a["slot"] = slot
	a["state"] = State.WALK
	a["blocked"] = 0.0
	a["since"] = 0.0
	a["check"] = a["pos"]


func _slot_pos(g: Dictionary, k: int) -> Vector2:
	return g["center"] + Vector2.from_angle(g["base"] + k * TAU / MAX_GROUP) * g["radius"]


## A random free spot at least `clearance` from the other recruits, their targets and the groups' rings, or INF.
func _random_spot(i: int, clearance: float) -> Vector2:
	var h := CombineStations.CONCOURSE_HALF - WALL_MARGIN
	for _t in 60:
		var p := Vector2(_rng.randf_range(-h, h), _rng.randf_range(-h, h))
		if is_free_spot(p) and _room(p, i, clearance):
			return p
	return Vector2.INF


func _room(p: Vector2, i: int, d: float) -> bool:
	for j in agents.size():
		if j != i and (p.distance_to(agents[j]["pos"]) < d or p.distance_to(agents[j]["target"]) < d):
			return false
	for id in groups:
		if not i in groups[id]["members"] and p.distance_to(groups[id]["center"]) < groups[id]["radius"] + d:
			return false
	return true


## Every point of the line a-b is free and outside the other groups' rings (`own` is the group walked to; a ring the
## walk starts in is being left, so it doesn't count either).
func _path_clear(a: Vector2, b: Vector2, own: int) -> bool:
	var n := maxi(1, ceili(a.distance_to(b) / SAMPLE))
	for k in range(1, n + 1):
		var p := a.lerp(b, float(k) / n)
		if not is_free_spot(p):
			return false
		for id in groups:
			var c: Vector2 = groups[id]["center"]
			var r: float = groups[id]["radius"] + 0.6
			if id != own and p.distance_to(c) < r and a.distance_to(c) >= r:
				return false
	return true


func _roll(r: Vector2) -> float:
	return _rng.randf_range(r.x, r.y)
