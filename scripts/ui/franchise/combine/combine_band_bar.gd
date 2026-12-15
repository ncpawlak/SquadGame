class_name CombineBandBar
extends Control
## The scout card's range bar: a dark track from Archetypes.FLOOR to 99 with the projected band drawn on it.
## `t` (0..1) slides the band from `before` to `after`; the old band stays as a faint outline while it moves.

const LO := float(Archetypes.FLOOR)
const HI := float(Stats.MAX_RATING)
const TRACK := Color("#1e293b")

var before := Vector2i(50, 60)
var after := Vector2i(50, 60)
var t := 1.0:
	set(v):
		t = clampf(v, 0.0, 1.0)
		queue_redraw()
## Caption drawn under the band and following it ("projected range 62-70").
var caption := ""
var bar_h := 14.0


func _init() -> void:
	custom_minimum_size = Vector2(0, 38)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(b: Vector2i, a: Vector2i) -> void:
	before = b
	after = a
	queue_redraw()


## The band currently drawn, in rating units.
func current() -> Vector2:
	return Vector2(before).lerp(Vector2(after), t)


func _x(v: float) -> float:
	return clampf((v - LO) / (HI - LO), 0.0, 1.0) * size.x


func _draw() -> void:
	var h := bar_h
	draw_style_box(_box(TRACK, Color.TRANSPARENT, h), Rect2(0, 0, size.x, h))
	if before != after and t < 1.0:
		var g := Rect2(_x(before.x), 0, maxf(h, _x(before.y) - _x(before.x)), h)
		draw_style_box(_box(Color.TRANSPARENT, Color(UiKit.INFO, 0.45 * (1.0 - t)), h), g)
	var c := current()
	var r := Rect2(_x(c.x), 0, maxf(h, _x(c.y) - _x(c.x)), h)
	draw_style_box(_box(Color("#1f5f84"), UiKit.INFO.darkened(0.15), h), r)
	if caption == "":
		return
	UiKit.install_fonts()
	var f: Font = UiKit.font_body
	var fsz := UiKit.fs(13)
	var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	var x := clampf(r.get_center().x - w / 2.0, 0.0, maxf(0.0, size.x - w))
	draw_string(f, Vector2(x, h + 6 + f.get_ascent(fsz)), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, UiKit.INFO)


func _box(fill: Color, border: Color, h: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(int(h / 2.0))
	if border.a > 0.0:
		s.set_border_width_all(1)
		s.border_color = border
	return s
