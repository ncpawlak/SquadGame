class_name BroadcastKillFeed
extends Control
## Bottom-left kill feed: newest entry at the bottom, fades after LIFE_S. Rows read
## [KILLER] [HS / x chip] [VICTIM] [distance] [tags]. Text is 17px.

const ROW_H := 34.0
const ROW_GAP := 5.0
const MAX_ROWS := 6
const LIFE_S := 8.0
const FADE_S := 1.0
const SLANT := 8.0
const NAVY := Color("#070b14")
const AMBER := Color("#f59e0b")

var _rows: Array = []  # {killer, kcol, victim, vcol, hs, dist, tags: Array[String], born}
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(560, MAX_ROWS * (ROW_H + ROW_GAP))
	UiKit.install_fonts()


func add_kill(e: Dictionary) -> void:
	e["born"] = _t
	_rows.append(e)
	while _rows.size() > MAX_ROWS:
		_rows.pop_front()
	queue_redraw()


func clear() -> void:
	_rows.clear()
	queue_redraw()


func tick(dt: float) -> void:
	_t += dt
	var before := _rows.size()
	_rows = _rows.filter(func(r): return _t - float(r["born"]) < LIFE_S)
	if before > 0:
		queue_redraw()


func _draw() -> void:
	var font_h: Font = UiKit.font_display
	var y := size.y - ROW_H
	for i in range(_rows.size() - 1, -1, -1):
		var r: Dictionary = _rows[i]
		var age := _t - float(r["born"])
		var a := clampf((LIFE_S - age) / FADE_S, 0.0, 1.0) * clampf(age / 0.12 + 0.2, 0.0, 1.0)
		var kill_s: String = r["killer"]
		var vic_s: String = r["victim"]
		var kw := font_h.get_string_size(kill_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var vw := font_h.get_string_size(vic_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var mid_s := "HS" if r["hs"] else ">"
		var mw := 40.0 if r["hs"] else 24.0
		var dist_s := "%dm" % roundi(float(r["dist"]))
		var dw := UiKit.font_bold.get_string_size(dist_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var tag_s := "  ".join(r["tags"])
		var tw := 0.0 if tag_s == "" else UiKit.font_bold.get_string_size(tag_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 14.0
		var w := 16.0 + kw + 10.0 + mw + 10.0 + vw + 12.0 + dw + 16.0 + tw
		var x := 0.0
		draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT, y), Vector2(x + w + SLANT, y), Vector2(x + w, y + ROW_H), Vector2(x, y + ROW_H)]), Color(NAVY, 0.88 * a))
		var kc: Color = r["kcol"]
		draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT, y), Vector2(x + SLANT + 5.0, y), Vector2(x + 5.0, y + ROW_H), Vector2(x, y + ROW_H)]), Color(kc, a))
		var bx := x + 18.0
		var by := y + 24.0
		draw_string(font_h, Vector2(bx, by), kill_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(kc.lightened(0.15), a))
		bx += kw + 10.0
		if r["hs"]:
			draw_colored_polygon(PackedVector2Array([Vector2(bx + 5.0, y + 7.0), Vector2(bx + mw + 5.0, y + 7.0), Vector2(bx + mw, y + ROW_H - 7.0), Vector2(bx, y + ROW_H - 7.0)]), Color(AMBER, a))
			draw_string(font_h, Vector2(bx + 3.0, by - 1.0), mid_s, HORIZONTAL_ALIGNMENT_CENTER, mw, 17, Color(0.1, 0.07, 0.01, a))
		else:
			draw_string(font_h, Vector2(bx, by), mid_s, HORIZONTAL_ALIGNMENT_CENTER, mw, 20, Color(1, 1, 1, 0.55 * a))
		bx += mw + 10.0
		var vc: Color = r["vcol"]
		draw_string(font_h, Vector2(bx, by), vic_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(vc.lightened(0.15), a))
		bx += vw + 12.0
		draw_string(UiKit.font_bold, Vector2(bx, by - 1.0), dist_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.62, 0.68, 0.78, a))
		bx += dw + 16.0
		for tg in r["tags"]:
			var tcol := UiKit.GOOD.lightened(0.1) if tg == "SAVE" else AMBER
			draw_string(UiKit.font_bold, Vector2(bx, by - 1.0), tg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(tcol, a))
			bx += UiKit.font_bold.get_string_size(tg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 12.0
		y -= ROW_H + ROW_GAP
