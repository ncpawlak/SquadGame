class_name PilotInput
extends RefCounted
## Player mode's controls beyond the keyboard and mouse: the gamepad map and the look settings (the career settings rows;
## the hub pushes them in with apply()). One per PilotBody, which asks it for this frame's pad state and pad look.
##
## Gamepad (Xbox names): left stick move, right stick look, RT fire, LT aim down sights, X reload, L3 sprint (stays on
## until the stick is let go), B kneel (toggle), RB swap shoulder (and next teammate while down, LB the previous one),
## A interact, Start the menu.
##
## Aim assist is a slowdown only: pad look turns slower while the crosshair is over an enemy. It never moves the aim.

## Pad look at full stick and sensitivity 1 (rad/s).
const PAD_LOOK_RAD := 3.0
const PAD_PITCH_RATIO := 0.65
const STICK_DEADZONE := 0.18
## Pad look speed while the crosshair is on an enemy (aim assist).
const AIM_SLOW := 0.45
## The steps the settings rows cycle through.
const SENS_STEPS := [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

## Mouse look multiplier on PilotBody.MOUSE_SENS.
static var mouse_sens := 1.0
static var pad_sens := 1.0
## Pushing up looks down (mouse and stick).
static var invert_y := false
static var aim_assist := true
## PLAY difficulty (MatchPilot.difficulty: how fast and how well the enemies shoot at him). Cycled in the Esc menu; this run only.
static var difficulty := 1
const DIFFICULTIES := ["RECRUIT", "REGULAR", "VETERAN"]

var _sprint_latch := false
var _kneel_latch := false


## Takes the look settings from a FranchiseSettings (read by name so the season code needs nothing from here).
static func apply(settings: Object) -> void:
	if settings == null:
		return
	mouse_sens = float(settings.get("look_sensitivity"))
	pad_sens = float(settings.get("pad_sensitivity"))
	invert_y = bool(settings.get("invert_look"))
	aim_assist = bool(settings.get("aim_assist"))


## The next step after `v` in SENS_STEPS (wraps).
static func next_sens(v: float) -> float:
	for s: float in SENS_STEPS:
		if s > v + 0.001:
			return s
	return SENS_STEPS[0]


## The keyboard actions (FpsPlayer's, plus fps_interact and combine_practice) with pad events added, and the pad-only ones.
static func ensure_actions() -> void:
	FpsPlayer.ensure_input_actions()
	_add_key(&"fps_interact", KEY_E)
	_add_key(&"combine_practice", KEY_P)
	_add_axis(&"fps_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_axis(&"fps_back", JOY_AXIS_LEFT_Y, 1.0)
	_add_axis(&"fps_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis(&"fps_right", JOY_AXIS_LEFT_X, 1.0)
	_add_button(&"fps_reload", JOY_BUTTON_X)
	_add_button(&"fps_interact", JOY_BUTTON_A)
	_add_button(&"combine_practice", JOY_BUTTON_Y)
	_add_axis(&"pad_look_left", JOY_AXIS_RIGHT_X, -1.0)
	_add_axis(&"pad_look_right", JOY_AXIS_RIGHT_X, 1.0)
	_add_axis(&"pad_look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_add_axis(&"pad_look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_add_axis(&"pad_fire", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_axis(&"pad_ads", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_button(&"pad_sprint", JOY_BUTTON_LEFT_STICK)
	_add_button(&"pad_kneel", JOY_BUTTON_B)
	_add_button(&"pad_shoulder", JOY_BUTTON_RIGHT_SHOULDER)
	_add_button(&"pad_prev", JOY_BUTTON_LEFT_SHOULDER)
	_add_button(&"pad_menu", JOY_BUTTON_START)
	_add_button(&"pad_take_over", JOY_BUTTON_Y)


static func _action(a: StringName) -> void:
	if not InputMap.has_action(a):
		InputMap.add_action(a, STICK_DEADZONE)


static func _add_key(a: StringName, key: Key) -> void:
	_action(a)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	_add(a, ev)


static func _add_axis(a: StringName, axis: JoyAxis, dir: float) -> void:
	_action(a)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = dir
	_add(a, ev)


static func _add_button(a: StringName, button: JoyButton) -> void:
	_action(a)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	_add(a, ev)


static func _add(a: StringName, ev: InputEvent) -> void:
	if not InputMap.action_has_event(a, ev):
		InputMap.action_add_event(a, ev)


## A pad button event that is one of player mode's (`a`, pressed, not a repeat).
static func pressed(event: InputEvent, a: StringName) -> bool:
	return event is InputEventJoypadButton and event.pressed and InputMap.has_action(a) and event.is_action(a)


## Folds this frame's pad into the keyboard / mouse state from PilotBody.input_state (move already includes the stick,
## since its events sit on the same actions).
func merge(state: Dictionary) -> Dictionary:
	if not InputMap.has_action(&"pad_fire"):
		return state
	var mv: Vector2 = state.get("move", Vector2.ZERO)
	if Input.is_action_just_pressed(&"pad_sprint"):
		_sprint_latch = not _sprint_latch
		_kneel_latch = false
	if Input.is_action_just_pressed(&"pad_kneel"):
		_kneel_latch = not _kneel_latch
		_sprint_latch = false
	if mv.length() < 0.2:
		_sprint_latch = false
	var ads := bool(state.get("ads", false)) or Input.is_action_pressed(&"pad_ads")
	var sprint := bool(state.get("sprint", false)) or _sprint_latch
	state["fire"] = bool(state.get("fire", false)) or Input.is_action_pressed(&"pad_fire")
	state["ads"] = ads
	state["sprint"] = sprint
	state["kneel"] = bool(state.get("kneel", false)) or _kneel_latch
	state["breath"] = bool(state.get("breath", false)) or ads or sprint
	return state


## Yaw / pitch change (radians, + = turn left / look up) from the right stick this frame. `ads` 0..1 slows it like the
## mouse; `on_target` is the aim-assist test (only asked while the stick is pushed).
func look_delta(delta: float, ads: float, on_target: Callable = Callable()) -> Vector2:
	if not InputMap.has_action(&"pad_look_left"):
		return Vector2.ZERO
	var s := Input.get_vector(&"pad_look_left", &"pad_look_right", &"pad_look_up", &"pad_look_down")
	return stick_to_look(s, delta, ads, aim_assist and on_target.is_valid() and s != Vector2.ZERO and bool(on_target.call()))


## The look for stick deflection `s` (a curve, so small pushes aim finely).
static func stick_to_look(s: Vector2, delta: float, ads: float, slowed: bool) -> Vector2:
	if s == Vector2.ZERO:
		return Vector2.ZERO
	var k := PAD_LOOK_RAD * pad_sens * lerpf(1.0, 0.55, ads) * (AIM_SLOW if slowed else 1.0) * delta * s.length()
	return Vector2(-s.x * k, -s.y * k * PAD_PITCH_RATIO * (-1.0 if invert_y else 1.0))
