class_name FpsBenchMenu
extends Control
## What the person sees when he is not on the floor: the coach's card and three ways to carry on. Emits `chosen` with WATCH (the
## match through the franchise 3D viewer, broadcast style), SIM_RETURN (play on until the coach brings him back) or SIM_END.

signal chosen(kind: StringName)

const WATCH := &"watch"
const SIM_RETURN := &"sim_return"
const SIM_END := &"sim_end"

var _buttons := {}


static func make(context: Dictionary, accent := Color(0.95, 0.75, 0.2)) -> FpsBenchMenu:
	var m := FpsBenchMenu.new()
	m.name = "BenchMenu"
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_child(centre)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	centre.add_child(v)
	v.add_child(FpsCoachCard.make(context, accent))
	for entry in [[WATCH, "WATCH THE MATCH"], [SIM_RETURN, "SIM UNTIL YOUR NEXT APPEARANCE"], [SIM_END, "SIM TO END"]]:
		var b := Button.new()
		b.name = String(entry[0])
		b.text = entry[1]
		b.custom_minimum_size = Vector2(520, 48)
		b.pressed.connect(func(): m.chosen.emit(entry[0]))
		v.add_child(b)
		m._buttons[entry[0]] = b
	return m


func button(kind: StringName) -> Button:
	return _buttons.get(kind)
