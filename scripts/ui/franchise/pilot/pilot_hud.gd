class_name PilotHud
extends Control
## Player mode HUD over the broadcast HUD: a crosshair that opens with the live spread (his ratings, movement, bloom),
## hit / kill markers, and his health and ammo. Spike-level; the Foundation phase dresses it.

var mode: PilotMode
var _marker := 0.0
var _marker_col := Color.WHITE
var _info: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info = UiKit.label("", 26, Color.WHITE)
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_info.add_theme_constant_override("outline_size", 6)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_info.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_info.offset_left = -420
	_info.offset_top = -150
	_info.offset_right = -36
	_info.offset_bottom = -96
	add_child(_info)


func hit_marker(head: bool, kill: bool) -> void:
	_marker = 0.35 if kill else 0.18
	_marker_col = Color(1.0, 0.25, 0.2) if kill else (Color(1.0, 0.85, 0.2) if head else Color.WHITE)


func _process(delta: float) -> void:
	_marker = maxf(_marker - delta, 0.0)
	var c := mode.pilot.combatant()
	if c != null:
		var w := mode.weapon
		_info.text = "HP %d     %s %d / %d" % [roundi(c.hp), "RELOADING" if w.reloading else "AMMO", w.ammo, w.mag_size()]
	queue_redraw()


func _draw() -> void:
	var c := mode.pilot.combatant()
	if c == null or not c.alive:
		return
	var mid := size * 0.5
	# Spread (degrees) -> pixels at the camera's field of view.
	var w := mode.weapon
	var px := tan(deg_to_rad(w.current_spread(30.0))) / tan(deg_to_rad(mode.camera.fov * 0.5)) * size.y * 0.5
	var gap := clampf(px, 4.0, 120.0)
	var col := Color(1, 1, 1, 0.9)
	for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(mid + d * gap, mid + d * (gap + 10.0), Color(0, 0, 0, 0.6), 4.0)
		draw_line(mid + d * gap, mid + d * (gap + 10.0), col, 2.0)
	draw_circle(mid, 1.6, col)
	if _marker > 0.0:
		var m := _marker_col
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(mid + d * 6.0, mid + d * 14.0, m, 2.5)
