extends RefCounted
## Animation QA: drives the player (PilotBody, script_input) through a scenario's phases, frame by frame like PilotMode,
## and records what each frame should look like in rig.context for the checks.

const Rig := preload("res://tools/anim_qa/rig.gd")
## The controls each base holds (move is the stick: x right, y back). "reload" is pressed on the phase's first frame only.
const INPUTS := {"idle": {}, "ads": {"ads": true}, "fire": {"fire": true}, "walk": {"move": Vector2(0, -1)},
	"backpedal": {"move": Vector2(0, 1)}, "strafe": {"move": Vector2(1, 0)}, "sprint": {"move": Vector2(0, -1), "sprint": true},
	"kneel": {"kneel": true}, "kneel_walk": {"kneel": true, "move": Vector2(0, -1)}, "reload": {"reload": true},
	"reload_kneel": {"kneel": true, "reload": true}, "walk_fire": {"move": Vector2(1, 0), "fire": true}}

var rig
var body: PilotBody
var base := "idle"
var alive := true
var _phase := {}
var _phase_t := 0.0
var _fire_since := INF


func _init(p_rig) -> void:
	rig = p_rig
	body = rig.body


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
	_frame(e[1])
	return true


func _enter(p: Dictionary) -> void:
	_phase = p
	_phase_t = 0.0
	if p.has("base"):
		base = p["base"]
		if base.begins_with("reload"):
			body.weapon.ammo = mini(body.weapon.ammo, 3)   # a full magazine won't reload
	var from := Vector3(0, 1.4, -20)
	match String(p.get("event", "")):
		"hit":
			body.apply_damage(8.0, from)
		"headshot":
			body.apply_damage(8.0, from, true)
		"death":
			body.apply_damage(9999.0, from)
			alive = false
		"round_reset":
			_reset_round()


## A new round the way PilotMode.new_round does it (PilotBody.reset_round); older builds only had spawn().
func _reset_round() -> void:
	if body.has_method(&"reset_round"):
		body.reset_round(Vector3.ZERO, 0.0)
	else:
		body.spawn(Vector3.ZERO, 0.0)


func _frame(i: int) -> void:
	var inp: Dictionary = INPUTS.get(base, {}).duplicate()
	if base == "sweep":
		var g := String(_phase["gait"])
		inp = {"move": _phase["dir"], "sprint": g == "sprint", "kneel": g == "kneel_walk"}
	if i > 0:
		inp.erase("reload")
	body.script_input = inp if not inp.is_empty() else {"move": Vector2.ZERO}
	var firing := bool(inp.get("fire", false)) and alive
	_fire_since = (_fire_since if _fire_since < INF else rig.t) if firing else INF
	var c := {"phase": String(_phase.get("name", base)), "phase_t": _phase_t, "who": "player", "base": base}
	if firing and not body.sprinting and not body.weapon.reloading:
		c["aim_at"] = body.crosshair_point()
		c["aim_since"] = _fire_since
	if _phase.has("expect"):
		c["expect"] = _phase["expect"]
	rig.context = c
	rig.step()
	_phase_t += Rig.DT
