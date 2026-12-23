class_name BroadcastCard
extends Control
## Intermission ("GAME 1 FINAL") and match-final card in the broadcast style: dimmed backdrop, a team-coloured
## panel with the winner's logo, the score line, the series and a Continue button. Emits `continued`.

signal continued

## When > 0, Continue is dead for this long (s) after the card opens and until accept / left click / a pad face button are
## let go: a player still holding fire or jump does not skip the card the moment it shows (PilotMode.gate_card).
var arm_s := 0.0

var _panel: PanelContainer
var _button: Button
var _arm_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	_arm_left -= delta
	if _button == null or not is_instance_valid(_button) or not visible:
		set_process(false)
	elif _arm_left <= 0.0 and not held():
		_button.disabled = false
		_button.grab_focus()
		set_process(false)


## Something that would press Continue is still down (what he was holding when the card opened).
static func held() -> bool:
	if Input.is_action_pressed(&"ui_accept") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return true
	for pad in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_A) or Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.3:
			return true
	return false


## kind: "INTERMISSION" or "FINAL". lines: Array of [text, size, color]; winner: Team.
func open(kind: String, winner: Team, lines: Array, button_text: String) -> void:
	for c in get_children():
		c.queue_free()
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.07, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var acc := UiKit.accent_of(winner)
	_panel = PanelContainer.new()
	var sb := UiKit.flat(Color("#0b1220", 0.97), 6, 0)
	sb.border_width_top = 6
	sb.border_color = acc
	sb.skew = Vector2(0.0, 0.0)
	sb.content_margin_left = 56
	sb.content_margin_right = 56
	sb.content_margin_top = 28
	sb.content_margin_bottom = 32
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_panel.add_child(v)
	var chip := UiKit.label(kind, 22, Color("#1a1204"))
	var chip_box := PanelContainer.new()
	var csb := UiKit.flat(UiKit.GOLD, 3)
	csb.skew = Vector2(UiKit.SKEW, 0)
	csb.content_margin_top = 3
	csb.content_margin_bottom = 3
	chip_box.add_theme_stylebox_override("panel", csb)
	chip_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip_box.add_child(chip)
	v.add_child(chip_box)
	var logo := UiKit.logo_disc(winner, 150)
	v.add_child(logo)
	for ln in lines:
		var l := UiKit.label(ln[0], ln[1], ln[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	var b := UiKit.primary_button(button_text, func():
		visible = false
		continued.emit(), 22)
	b.custom_minimum_size = Vector2(300, 56)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	visible = true
	_button = b
	if arm_s > 0.0:
		b.disabled = true
		_arm_left = arm_s
		set_process(true)
	else:
		b.grab_focus()
