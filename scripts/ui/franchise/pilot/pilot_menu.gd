class_name PilotMenu
extends Control
## Player mode's Esc / Start menu: pauses the match and frees the mouse. Resume (or Esc / Start / B again) goes back in; Hand
## over to AI lets the match AI play him and goes back to watching; Sim to End does that and finishes the match at once. Lists
## his controls, keyboard and gamepad. DIFFICULTY cycles Recruit / Regular / Veteran (the enemies' reaction and aim at him).

const CONTROLS := [
	["WASD", "L stick", "Move"], ["Mouse", "R stick", "Look"], ["Shift", "L3", "Sprint  ·  hold breath while aiming"],
	["Ctrl", "B", "Kneel"], ["RMB", "LT", "Aim down sights"], ["LMB", "RT", "Fire"], ["R", "X", "Reload"],
	["Q", "RB", "Swap shoulder"], ["LMB / RMB", "RB / LB", "Switch teammate while down"], ["Esc", "Start", "This menu"],
]

var mode: PilotMode
var _resume: Button
var _diff: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.06, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var panel := UiKit.panel(Color(UiKit.PANEL, 0.96), 6)
	panel.custom_minimum_size = Vector2(460, 0)
	centre.add_child(panel)
	var m := MarginContainer.new()
	for k in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + k, 28)
	panel.add_child(m)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	m.add_child(col)
	col.add_child(UiKit.heading("Paused", 34))
	var c := mode.pilot.combatant()
	if c != null:
		col.add_child(UiKit.label("You are %s" % c.soldier.tag(), 15, UiKit.MUTED))
	col.add_child(_gap(6))
	_resume = UiKit.action_button("RESUME", close, 20)
	col.add_child(_resume)
	col.add_child(UiKit.button("HAND OVER TO AI  ·  watch the rest", _hand_over, 16))
	col.add_child(UiKit.button("SIM TO END", _sim_to_end, 16))
	_diff = UiKit.button(_diff_text(), _cycle_difficulty, 16)
	_diff.name = "Difficulty"
	col.add_child(_diff)
	col.add_child(_gap(10))
	col.add_child(UiKit.display("CONTROLS", 15, UiKit.MUTED))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	col.add_child(grid)
	for row: Array in CONTROLS:
		grid.add_child(UiKit.display(row[0], 15, UiKit.GOLD))
		grid.add_child(UiKit.display(row[1], 15, UiKit.ACCENT))
		grid.add_child(UiKit.label(row[2], 14, UiKit.TEXT))
	_resume.grab_focus.call_deferred()


func _gap(h: float) -> Control:
	var g := Control.new()
	g.custom_minimum_size = Vector2(0, h)
	return g


## Opens the menu over `m`'s match and pauses it.
static func open(m: PilotMode) -> PilotMenu:
	var menu := PilotMenu.new()
	menu.name = "PilotMenu"
	menu.mode = m
	m.viewer.paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	m.viewer.add_child(menu)
	return menu


func _unhandled_input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_ESCAPE) or PilotInput.pressed(event, &"pad_menu") \
			or PilotInput.pressed(event, &"pad_kneel"):
		close()
	get_viewport().set_input_as_handled()   # nothing reaches the match or the body while it is open


## Back into the match.
func close() -> void:
	if mode.menu == self:
		mode.menu = null
	mode.viewer.paused = false
	if not mode.viewer.engine.finished:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()


func _hand_over() -> void:
	close()
	mode.release()


func _sim_to_end() -> void:
	var v := mode.viewer
	close()
	mode.release()
	v.sim_to_end()


func _diff_text() -> String:
	return "DIFFICULTY  ·  %s" % PilotInput.DIFFICULTIES[PilotInput.difficulty]


func _cycle_difficulty() -> void:
	PilotInput.difficulty = (PilotInput.difficulty + 1) % PilotInput.DIFFICULTIES.size()
	mode.pilot.difficulty = PilotInput.difficulty
	_diff.text = _diff_text()
