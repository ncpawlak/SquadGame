class_name BroadcastPerformers
extends Control
## Right-hand "TOP PERFORMERS" panel: the five best box-score lines of the match so far (MatchResult.impact).

const W := 300.0
const ROW_H := 44.0
const HEAD_H := 36.0
const SLANT := 10.0
const NAVY := Color("#070b14")
const AMBER := Color("#f59e0b")
const ROWS := 5

var _rows: Array = []  # {tag, color, k, d, a, extra}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(W + SLANT, HEAD_H + ROWS * (ROW_H + 3.0))
	UiKit.install_fonts()


func set_rows(rows: Array) -> void:
	_rows = rows
	queue_redraw()


func _draw() -> void:
	var font_h: Font = UiKit.font_heavy
	var font_d: Font = UiKit.font_display
	# header
	draw_colored_polygon(PackedVector2Array([Vector2(SLANT, 0), Vector2(W + SLANT, 0), Vector2(W, HEAD_H), Vector2(0, HEAD_H)]), AMBER)
	draw_string(font_h, Vector2(18.0, 26.0), "TOP PERFORMERS", HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color("#1a1204"))
	var y := HEAD_H + 3.0
	for i in _rows.size():
		var r: Dictionary = _rows[i]
		var col: Color = r["color"]
		draw_colored_polygon(PackedVector2Array([Vector2(SLANT, y), Vector2(W + SLANT, y), Vector2(W, y + ROW_H), Vector2(0, y + ROW_H)]), Color(NAVY, 0.9))
		draw_colored_polygon(PackedVector2Array([Vector2(SLANT, y), Vector2(SLANT + 6.0, y), Vector2(6.0, y + ROW_H), Vector2(0, y + ROW_H)]), col)
		draw_string(font_h, Vector2(20.0, y + 30.0), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.4))
		draw_string(font_h, Vector2(46.0, y + 30.0), r["tag"], HORIZONTAL_ALIGNMENT_LEFT, 128.0, 23, Color.WHITE)
		var line := "%d-%d-%d" % [r["k"], r["d"], r["a"]]
		draw_string(UiKit.font_bold, Vector2(0.0, y + 29.0), line, HORIZONTAL_ALIGNMENT_RIGHT, W - 12.0, 17, Color("#d5dbe6"))
		y += ROW_H + 3.0
