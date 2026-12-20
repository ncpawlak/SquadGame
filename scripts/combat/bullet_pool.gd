class_name BulletPool
extends Node3D
## Rounds in flight: real projectiles that leave the muzzle, travel at their speed (no drop; the arenas are short) and hit
## whatever is really in the way at the moment they get there. Each step sweeps every live round's path since the last
## step with one ray (several when it passes through something soft), so a round never tunnels through a thin limb however
## long the frame. Stored as parallel arrays (no node or object per round) and drawn by one BulletVisual MultiMesh, so
## hundreds can be in the air at once, including on the web build.
##
## Materials (CombatMaterial): solid stops a round; soft (foliage, chain-link, cloth) lets it through at a share of its
## damage. Hitboxes (CombatHitbox): a round stops at the first body; a teammate's stops it without damage (friendly).
##
## spawn(...) hands a round over with a Callable; when it ends (a hit, or out of range) that Callable gets one Dictionary:
##   hit (bool), collider, position, normal, origin, dir, distance (m flown to the end), share (damage share left after
##   soft things), penetrated (int), passed (PackedVector3Array: where it went through soft things), friendly (bool: it
##   stopped on a teammate), team, data (the spawn's `data`).
## Nothing here is random: the shooter's scatter decides the direction, the world decides the rest.
##
## Budget (LiveFireBudget, by `tier`): past the tier's live rounds, or on Low / Web for a round whose path stays far from
## the camera, a new round is instant: at the next step one ray goes down its whole path (through soft things as above)
## against the same geometry, and it ends there. Still physical, only without a flight.

## m/s when the weapon def has no "muzzle_velocity": game speed (real rifle rounds are ~3x this), so a round can be seen.
const DEFAULT_SPEED := 300.0
const MAX_PASSES := 4
const DEFAULT_CAPACITY := 512
## How far down a round's path the camera check looks (m).
const FAR_LOOK := 120.0

var capacity := DEFAULT_CAPACITY
## Draws the rounds (null: none drawn, e.g. tests and the dedicated sim).
var visual: BulletVisual
## LiveFireBudget tier (-1: LiveFireBudget.tier() for the build).
var tier := -1
## Called with (from, to) before the rays down a round's path this step (lazy hitbox sync: PilotHitboxes.touch).
var before_ray := Callable()
## Rounds that went instant (the budget) since the pool was made.
var instant := 0

var _n := 0
var _pos := PackedVector3Array()
var _dir := PackedVector3Array()
var _origin := PackedVector3Array()
var _speed := PackedFloat32Array()
var _left := PackedFloat32Array()
var _flown := PackedFloat32Array()
var _share := PackedFloat32Array()
var _team := PackedInt32Array()
var _mask := PackedInt32Array()
var _pen := PackedInt32Array()
var _excl: Array = []
var _passed: Array = []
var _cb: Array = []
var _data: Array = []
var _look: Array[Basis] = []
var _inst := PackedByteArray()
var _pend := 0   # instant rounds waiting for the next step
var _q := PhysicsRayQueryParameters3D.new()
## Rays cast since the pool was made (perf checks).
var rays := 0


func _init() -> void:
	_q.hit_from_inside = true   # a body that walked onto a round between steps is still hit


static func speed_of(weapon_def: Dictionary) -> float:
	return float(weapon_def.get("muzzle_velocity", DEFAULT_SPEED))


## Draws its rounds with a BulletVisual child (call once, in the tree).
func with_visual() -> BulletPool:
	if visual == null:
		visual = BulletVisual.new(capacity)
		add_child(visual)
	return self


## Rounds in flight (not counting the instant ones waiting for the next step).
func live() -> int:
	return _n - _pend


func budget_tier() -> int:
	return tier if tier >= 0 else LiveFireBudget.tier()


## A round from `from` along `dir` (normalised here), flying `speed` m/s for at most `max_range` m, seeing `mask` but
## never the colliders in `exclude` (the shooter's own body). `team` < 0: no team (it hits everyone). `done` gets the
## result Dictionary once. Returns the round's slot (-1: no world to fly in).
func spawn(from: Vector3, dir: Vector3, speed: float, max_range: float, mask: int, exclude: Array[RID], team: int,
		done: Callable, data = null) -> int:
	if _n >= capacity:
		if _inst[0] == 1:
			_pend -= 1
		_finish(0, _end(0, false, {}))   # full: the oldest lands where it is
		_remove(0)
	var d := dir.normalized()
	var t := budget_tier()
	var inst := _n - _pend >= LiveFireBudget.max_live(t) or _far(from, d, max_range, LiveFireBudget.far_m(t))
	var i := _n
	_n += 1
	_grow(_n)
	_inst[i] = 1 if inst else 0
	if inst:
		_pend += 1
		instant += 1
	_pos[i] = from
	_dir[i] = d
	_look[i] = Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT)
	_origin[i] = from
	_speed[i] = maxf(speed, 1.0)
	_left[i] = maxf(max_range, 0.0)
	_flown[i] = 0.0
	_share[i] = 1.0
	_team[i] = team
	_mask[i] = mask
	_pen[i] = 0
	_excl[i] = exclude.duplicate()
	_passed[i] = PackedVector3Array()
	_cb[i] = done
	_data[i] = data
	return i


## Moves every round on by `delta` seconds of flight and ends those that hit something or ran out of range.
func step(delta: float) -> void:
	if _n == 0:
		if visual != null:
			visual.draw(self, 0)
		return
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	var i := _n - 1
	while i >= 0:
		if i < _n:
			var inst := _inst[i] == 1
			var r := _advance(i, INF if inst else delta, space)
			if inst:
				_pend -= 1
				if r.is_empty():
					r = _end(i, false, {})
			if not r.is_empty():
				_remove(i)
				_finish_cb(r)
		i -= 1
	if visual != null:
		visual.draw(self, _n)


## Drops every round in the air (a break, a pause): none of them lands.
func clear() -> void:
	_n = 0
	_pend = 0
	if visual != null:
		visual.draw(self, 0)


## Where round `i` is and which way it flies (BulletVisual).
func round_pos(i: int) -> Vector3:
	return _pos[i]


func round_dir(i: int) -> Vector3:
	return _dir[i]


## Round `i` nose first (-Z along its flight), kept from its spawn.
func round_basis(i: int) -> Basis:
	return _look[i]


func round_speed(i: int) -> float:
	return _speed[i]


# Whether the round's path (its first FAR_LOOK m) stays beyond `far` of the camera.
func _far(from: Vector3, dir: Vector3, max_range: float, far: float) -> bool:
	if far == INF or not is_inside_tree():
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var c := cam.global_position
	var to := from + dir * minf(max_range, FAR_LOOK)
	return Geometry3D.get_closest_point_to_segment(c, from, to).distance_squared_to(c) > far * far


# Empty: still flying. Otherwise the result (the round is done).
func _advance(i: int, delta: float, space: PhysicsDirectSpaceState3D) -> Dictionary:
	var seg := minf(_speed[i] * delta, _left[i])
	var from := _pos[i]
	var dir := _dir[i]
	if before_ray.is_valid() and space != null and seg > 0.0:
		before_ray.call(from, from + dir * seg)
	for _pass in MAX_PASSES + 1:
		var to := from + dir * seg
		var h := {}
		if space != null and seg > 0.0:
			_q.from = from
			_q.to = to
			_q.collision_mask = _mask[i]
			_q.exclude = _excl[i]
			h = space.intersect_ray(_q)
			rays += 1
		if h.is_empty():
			_pos[i] = to
			_flown[i] += seg
			_left[i] -= seg
			if _left[i] <= 0.0005:
				return _end(i, false, {})
			return {}
		var at: Vector3 = h["position"]
		var d := from.distance_to(at)
		_flown[i] += d
		_left[i] -= d
		seg -= d
		_pos[i] = at
		var col: Object = h["collider"]
		if col is CombatHitbox:
			return _end(i, true, h, (col as CombatHitbox).friendly_to(_team[i]))
		var share := CombatMaterial.pass_share(col)
		if share <= 0.0 or _pen[i] >= MAX_PASSES:
			return _end(i, true, h)
		_share[i] *= share
		_pen[i] += 1
		var pa: PackedVector3Array = _passed[i]
		pa.append(at)
		_passed[i] = pa
		var ex: Array[RID] = _excl[i]
		ex.append(h["rid"])
		from = at
	return {}


func _end(i: int, hit: bool, h: Dictionary, friendly := false) -> Dictionary:
	return {"hit": hit, "collider": h.get("collider"), "position": h.get("position", _pos[i]),
		"normal": h.get("normal", Vector3.ZERO), "origin": _origin[i], "dir": _dir[i], "distance": _flown[i],
		"share": _share[i], "penetrated": _pen[i], "passed": _passed[i], "friendly": friendly, "team": _team[i],
		"data": _data[i], "_cb": _cb[i]}


func _finish(i: int, r: Dictionary) -> void:
	r["_cb"] = _cb[i]
	_finish_cb(r)


func _finish_cb(r: Dictionary) -> void:
	var cb: Callable = r["_cb"]
	r.erase("_cb")
	if cb.is_valid():
		cb.call(r)


# Swap-remove: the last round takes slot i.
func _remove(i: int) -> void:
	var last := _n - 1
	if i != last:
		_pos[i] = _pos[last]
		_dir[i] = _dir[last]
		_origin[i] = _origin[last]
		_speed[i] = _speed[last]
		_left[i] = _left[last]
		_flown[i] = _flown[last]
		_share[i] = _share[last]
		_team[i] = _team[last]
		_mask[i] = _mask[last]
		_pen[i] = _pen[last]
		_excl[i] = _excl[last]
		_passed[i] = _passed[last]
		_cb[i] = _cb[last]
		_data[i] = _data[last]
		_look[i] = _look[last]
		_inst[i] = _inst[last]
	_excl[last] = null
	_passed[last] = null
	_cb[last] = Callable()
	_data[last] = null
	_n = last


func _grow(n: int) -> void:
	if _pos.size() >= n:
		return
	var m := maxi(n, maxi(16, _pos.size() * 2))
	_pos.resize(m)
	_dir.resize(m)
	_origin.resize(m)
	_speed.resize(m)
	_left.resize(m)
	_flown.resize(m)
	_share.resize(m)
	_team.resize(m)
	_mask.resize(m)
	_pen.resize(m)
	_excl.resize(m)
	_passed.resize(m)
	_cb.resize(m)
	_data.resize(m)
	_look.resize(m)
	_inst.resize(m)
