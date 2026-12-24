extends RefCounted
## Animation QA: drives an AI soldier (SoldierActor) through a scenario's phases the way the match viewer does - one
## engine snapshot per tick (SoldierActor.ENGINE_TICK), plus PLAY's live rounds (PilotFire.round_from's rules) - and
## records what each frame should look like in rig.context for the checks.

const Rig := preload("res://tools/anim_qa/rig.gd")
## Where the enemy stands (world xz) and the point his rounds go at (world).
const ENEMY := Vector2(0, -25)
const ENEMY_POINT := Vector3(0, 1.4, -25)
const COVER := Rect2(-0.6, -1.0, 1.2, 0.4)
## Gait velocities (m/s, world; he starts facing -Z).
const MOVES := {"walk": Vector2(0, -1.3), "walk_aim": Vector2(1.4, 0), "run": Vector2(0, -3.3),
	"sprint": Vector2(0, -6.0), "crouch_walk": Vector2(0, -1.0), "retreat": Vector2(0, 3.6)}
## How often (s) a live-fire phase looses a round.
const SHOT_EVERY := 0.35

var rig
var pos := Vector2.ZERO
var alive := true
var base := "idle"
var _since := 99.0
var _hit_next := false
var _shot_left := 0.0
var _shot_at := Vector3.INF
var _shot_t := -INF
var _shot_state := ""
var _snap_t := -INF
var _fire_t := -1.0   # when the phase's first "firing" snapshot went in
var _phase_t := 0.0
var _phase := {}


func _init(p_rig) -> void:
	rig = p_rig


## Runs `phases` ([{name, dur, base | event, ...}]) and returns the rig's frames.
func run(phases: Array) -> Array:
	start(phases)
	while tick():
		pass
	return rig.frames


var _plan := []   # [phase, frame i] per frame still to play
var _at := 0


## Stepwise play (the windowed shots tool renders between frames): start(phases), then tick() until it returns false.
func start(phases: Array) -> void:
	_plan = []
	_at = 0
	for p: Dictionary in phases:
		for i in int(round(float(p.get("dur", 1.0)) / Rig.DT)):
			_plan.append([p, i])


func tick() -> bool:
	if _at >= _plan.size():
		return false
	var e: Array = _plan[_at]
	_at += 1
	if e[1] == 0:
		_enter(e[0])
	_frame()
	return true


func _enter(p: Dictionary) -> void:
	_phase = p
	_phase_t = 0.0
	_fire_t = -1.0
	if p.has("base"):
		base = p["base"]
		rig.actor.celebrating = base == "celebrate"
	match String(p.get("event", "")):
		"hit":
			_hit_next = true
		"headshot":
			rig.actor.notify_headshot(Vector3(0, 0, 1))
		"death", "death_head":
			rig.actor.notify_kill(ENEMY, p["event"] == "death_head")
			alive = false


func _frame() -> void:
	var tick: float = rig.actor.tick_seconds
	if _since >= tick - 0.0001:
		_since = 0.0
		_push()
	_live_fire()
	rig.context = _context()
	rig.step()
	_since += Rig.DT
	_phase_t += Rig.DT


func _push() -> void:
	var v: Vector2 = MOVES.get(base, Vector2.ZERO) if alive else Vector2.ZERO
	if base == "sweep":
		var d: Vector2 = _phase["dir"]
		v = d.normalized() * (1.3 if _phase["gait"] == "walk" else 3.3)
	var nxt := pos + v * SoldierActor.ENGINE_TICK
	var s := {"pos": nxt, "prev_pos": pos, "posture": &"advancing", "alive": alive, "hit_recently": _hit_next}
	_hit_next = false
	if base == "sweep":
		s["aim_pos"] = pos + ENEMY   # engaged: the enemy stays straight ahead while his legs go every way
		s["target_pos"] = pos + ENEMY
		if _phase["gait"] == "run":
			s["posture"] = &"bounding"
	if base in ["aim", "fire", "walk_aim", "live_fire", "live_fire_retreat", "live_fire_sprint"]:
		s["aim_pos"] = ENEMY
		s["target_pos"] = ENEMY
	if base == "fire":
		s["firing"] = true
		if _fire_t < 0.0:
			_fire_t = rig.t + Rig.DT
		s["target_point"] = ENEMY_POINT
	if base in ["run", "live_fire_retreat"]:
		s["posture"] = &"bounding"
	if base in ["sprint", "live_fire_sprint"]:
		s["posture"] = &"bounding"
		s["sprinting"] = true
	if base in ["crouch", "crouch_walk", "reload_crouched", "peek"]:
		s["posture"] = &"ducked" if base != "peek" else &"peeking"
		s["threat_pos"] = ENEMY
	if base == "peek":
		s["cover_rect"] = COVER
		s["cover_h"] = 1.2
	if base in ["reload", "reload_crouched"]:
		s["reload_ticks"] = 4
		s["reload_secs"] = 2.2
	if base.begins_with("live_fire") and base != "live_fire":
		var mv: Vector2 = MOVES["retreat"] if base == "live_fire_retreat" else MOVES["sprint"]
		nxt = pos + mv * SoldierActor.ENGINE_TICK
		s["pos"] = nxt
	rig.actor.push_snapshot(s)
	pos = nxt


## PLAY's live fire (PilotFire.round_from): out of a sprint he only brings the rifle up (no round); otherwise he squares
## up to the point (SoldierActor.aim_shot) and the round goes there. Older builds without those rules just fire.
func _live_fire() -> void:
	_shot_left -= Rig.DT
	if not base.begins_with("live_fire") or not alive or _shot_left > 0.0:
		return
	_shot_left = SHOT_EVERY
	var a: SoldierActor = rig.actor
	var at := ENEMY_POINT + Vector3(6.0, -0.6, 0.0)   # his round goes at an enemy off to his right, low
	if a.has_method(&"can_fire") and not a.can_fire(0.5):
		if a.has_method(&"aim_shot"):
			a.aim_shot(at, false)
		return
	if a.has_method(&"aim_shot"):
		a.aim_shot(at)
		_snap_t = rig.t + Rig.DT
	_shot_at = at
	_shot_t = rig.t + Rig.DT
	_shot_state = String(a.state)


func _context() -> Dictionary:
	var c := {"phase": String(_phase.get("name", base)), "phase_t": _phase_t, "who": "ai", "base": base}
	if base == "fire" and alive and _fire_t >= 0.0:
		c["aim_at"] = ENEMY_POINT
		c["aim_since"] = _fire_t
	elif _shot_at.x < INF and rig.t - _shot_t < 0.45:
		c["aim_at"] = _shot_at
		c["aim_since"] = _shot_t
		c["aim_settle"] = 0.1
		c["shot_state"] = _shot_state
	if rig.t + Rig.DT - _snap_t < 0.07:
		c["snap"] = true   # aim_shot squares him up at once, by design
	if _phase.has("expect"):
		c["expect"] = _phase["expect"]
	return c
