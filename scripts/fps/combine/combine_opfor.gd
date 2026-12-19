class_name CombineOpfor
extends RefCounted
## One Hill OPFOR soldier: a light combat bot in the spirit of FpsBot, as pure seeded logic (no nodes). The Hill slice
## draws him (a PilotBody in red armband and helmet cover) from pos / crouched / alive and turns his `fire` events into
## PilotBody.apply_damage on the recruit. Every OPFOR is fixed at a 50 rating: same aim error, reaction and damage.
##   DEFEND  holds a cover spot: hides, then peeks and shoots in a burst on a timer; repositions to another spot when the
##           recruit gets around his cover (flanked).
##   ATTACK  advances along a lane from cover to cover (hide, peek, move on), then fights from the last spot.
## tick(dt, player, sight) returns the events of the step:
##   fire {opfor, hit, damage, from}   move {opfor, to}   reposition {opfor, to}

enum Kind { DEFEND, ATTACK }
enum State { HIDE, PEEK, MOVE, DOWN }

const RATING := 50
const MAX_HP := 100.0
## Sim round damage per hit on the recruit.
const DAMAGE := 10.0
## Hit chance per round at point blank and how it falls off with range (50-rated aim error).
const HIT_CLOSE := 0.34
const HIT_FAR := 0.09
const HIT_FAR_M := 45.0
## Seconds from seeing the recruit to the first round.
const REACTION := 0.8
## Full-auto: a peek empties a burst of BURST rounds every BURST_GAP; each later round climbs off (BURST_CLIMB per round).
const BURST := 5
const BURST_GAP := 0.13
const BURST_CLIMB := 0.82
## An attacker bounding between covers fires on the move when he can see the recruit (suppressing his advance):
## one round every MOVE_FIRE_GAP at MOVE_HIT_MULT his standing hit chance.
const MOVE_FIRE_GAP := 0.4
const MOVE_HIT_MULT := 0.4
const PEEK_SECS := Vector2(1.2, 2.0)
const HIDE_SECS := Vector2(1.8, 3.0)
## Staggered engagement: at most MAX_PEEKERS of a team peek at once (the rest wait behind cover PEEK_WAIT more), and
## each soldier's first peek is held back STAGGER s per id so a fresh team doesn't open up all together.
const MAX_PEEKERS := 2
const PEEK_WAIT := Vector2(0.5, 1.0)
const STAGGER := 0.6
const RUN_SPEED := 3.2
## Eye heights over the ground, standing (peek / move) and crouched behind 1 m cover.
const EYE_UP := 1.55
const EYE_DOWN := 0.85
## Peeks at each lane cover spot before moving to the next.
const PEEKS_PER_SPOT := 1
## A defender is flanked once the recruit is this far around from his cover's facing (degrees).
const FLANK_DEG := 75.0
const STAND_OFF := 1.0

var id := 0
var kind := Kind.DEFEND
var pos := Vector2.ZERO
var hp := MAX_HP
var alive := true
var state := State.HIDE
## The hilltop point his cover is laid out around: the defenders hold it (cover faces out from it), the attackers
## fight in toward it.
var face_from := Vector2.ZERO
## Cover spots: defenders' choices (by index) or the attacker's lane, in order.
var spots: Array = []
var spot := 0
## The team he fights with (the rep's own list): a defender won't move onto a spot a living mate holds.
var mates: Array = []
var rng := RandomNumberGenerator.new()

var _timer := 0.0
var _seen := 0.0
var _burst_left := 0
var _burst_t := 0.0
var _move_fire_t := 0.0
var _peeks := 0
var _goal := Vector2.INF
## His drawn rifle's muzzle (world), set each frame by his figure (CombineOpforFigure); INF without one.
var muzzle := Vector3.INF


func _init(p_id := 0, p_kind := Kind.DEFEND, p_spots: Array = [], first := 0, p_face_from := Vector2.ZERO, seed_v := 0) -> void:
	id = p_id
	kind = p_kind
	spots = p_spots
	spot = clampi(first, 0, maxi(spots.size() - 1, 0))
	face_from = p_face_from
	rng.seed = seed_v * 7919 + p_id * 104729 + 17
	pos = stand_spot(spot) if not spots.is_empty() else Vector2.ZERO
	_timer = rng.randf_range(HIDE_SECS.x, HIDE_SECS.y) * 0.5 + (p_id % 5) * STAGGER
	if kind == Kind.ATTACK and not spots.is_empty():
		# spots[0] is where he spawns; he runs straight for the first cover.
		pos = spots[0]
		spot = mini(1, spots.size() - 1)
		_advance()


## Where he stands for cover spot `i`: just behind it, on the side away from the threat (a defender keeps the cover
## between him and the slope; an attacker keeps it between him and the hilltop).
func stand_spot(i: int) -> Vector2:
	var c: Vector2 = spots[i]
	var out := c - face_from
	var n := out.normalized() if out.length() > 0.01 else Vector2.RIGHT
	return c + n * (STAND_OFF if kind == Kind.ATTACK else -STAND_OFF)


func crouched() -> bool:
	return alive and state == State.HIDE


func eye(p := pos) -> Vector3:
	return Vector3(p.x, CombineStations.ground_height(p.x, p.y) + (EYE_DOWN if crouched() else EYE_UP), p.y)


## Where his rounds leave: his rifle's muzzle, his eye when he has no figure. A muzzle behind the plywood has no shot.
func shot_from() -> Vector3:
	var e := eye()
	return muzzle if alive and muzzle.x < INF and muzzle.distance_squared_to(e) < 2.25 else e


func is_moving() -> bool:
	return alive and state == State.MOVE


## 50-rated hit chance for one round at `dist` m.
static func hit_chance(dist: float) -> float:
	return lerpf(HIT_CLOSE, HIT_FAR, clampf(dist / HIT_FAR_M, 0.0, 1.0))


## Takes `amount` damage; true when it puts him down.
func take_damage(amount: float) -> bool:
	if not alive or amount <= 0.0:
		return false
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		alive = false
		state = State.DOWN
		return true
	# Hit while peeking: duck back behind cover.
	if state == State.PEEK:
		_hide()
	return false


## True when the recruit at `player` has got around this defender's cover.
func flanked(player: Vector2) -> bool:
	if kind != Kind.DEFEND or spots.is_empty():
		return false
	var facing: Vector2 = (spots[spot] - face_from)
	var to_p := player - pos
	if facing.length() < 0.01 or to_p.length() < 0.01:
		return false
	return absf(rad_to_deg(facing.angle_to(to_p))) > FLANK_DEG


## One step. `sight` is Callable(from: Vector3, to: Vector3) -> bool; `player_eye` is the recruit's eye point and
## `player_alive` false stops him firing (recruit downed).
func tick(dt: float, player_eye: Vector3, sight: Callable, player_alive := true) -> Array[Dictionary]:
	var ev: Array[Dictionary] = []
	if not alive:
		return ev
	var p2 := Vector2(player_eye.x, player_eye.z)
	match state:
		State.MOVE:
			if kind == Kind.ATTACK and player_alive:
				_move_fire_t -= dt
				if _move_fire_t <= 0.0:
					_move_fire_t = MOVE_FIRE_GAP
					if bool(sight.call(shot_from(), player_eye)):
						ev.append(_round(p2, MOVE_HIT_MULT))
			var step := RUN_SPEED * dt
			if pos.distance_to(_goal) <= step:
				pos = _goal
				_hide()
			else:
				pos += (_goal - pos).normalized() * step
		State.HIDE:
			_timer -= dt
			if kind == Kind.DEFEND and flanked(p2):
				var better := _best_spot(p2)
				if better != spot:
					spot = better
					_goal = stand_spot(spot)
					state = State.MOVE
					ev.append({"type": "reposition", "opfor": id, "to": _goal})
					return ev
			if _timer <= 0.0:
				if kind == Kind.ATTACK and _peeks >= PEEKS_PER_SPOT and spot < spots.size() - 1:
					spot += 1
					_advance()
					ev.append({"type": "move", "opfor": id, "to": _goal})
				elif _peekers() >= MAX_PEEKERS:
					_timer = rng.randf_range(PEEK_WAIT.x, PEEK_WAIT.y)
				else:
					state = State.PEEK
					_timer = rng.randf_range(PEEK_SECS.x, PEEK_SECS.y)
					_seen = 0.0
					_burst_left = BURST
					_burst_t = 0.0
					_peeks += 1
		State.PEEK:
			_timer -= dt
			var sees: bool = player_alive and bool(sight.call(shot_from(), player_eye))
			_seen = _seen + dt if sees else 0.0
			if sees and _seen >= REACTION and _burst_left > 0:
				_burst_t -= dt
				if _burst_t <= 0.0:
					_burst_t = BURST_GAP
					ev.append(_round(p2, pow(BURST_CLIMB, BURST - _burst_left)))
					_burst_left -= 1
			if _timer <= 0.0:
				_hide()
	return ev


## One round at the recruit at p2, mult times the 50-rated hit chance at that range.
func _round(p2: Vector2, mult: float) -> Dictionary:
	var from := shot_from()
	var d := Vector2(from.x, from.z).distance_to(p2)
	var hit := rng.randf() < hit_chance(d) * mult
	return {"type": "fire", "opfor": id, "hit": hit, "damage": DAMAGE if hit else 0.0, "from": from}


func _hide() -> void:
	state = State.HIDE
	_timer = rng.randf_range(HIDE_SECS.x, HIDE_SECS.y)


func _advance() -> void:
	_peeks = 0
	_goal = stand_spot(spot)
	state = State.MOVE


## The defender spot whose cover best faces the recruit (smallest angle between its facing and him).
func _best_spot(player: Vector2) -> int:
	var best := spot
	var best_a := INF
	for i in spots.size():
		if i != spot and _held(i):
			continue
		var facing: Vector2 = spots[i] - face_from
		var a := absf(facing.angle_to(player - face_from))
		if a < best_a:
			best_a = a
			best = i
	return best


func _held(i: int) -> bool:
	for m in mates:
		var o := m as CombineOpfor
		if o != self and o.alive and o.spots == spots and o.spot == i:
			return true
	return false


## Living mates out peeking right now.
func _peekers() -> int:
	var n := 0
	for m in mates:
		var o := m as CombineOpfor
		if o != self and o.alive and o.state == State.PEEK:
			n += 1
	return n
