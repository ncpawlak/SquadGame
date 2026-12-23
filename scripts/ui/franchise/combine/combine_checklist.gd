class_name CombineChecklist
extends PanelContainer
## Combine 2.0 left-hand objectives widget (mockups 6a / 6c). In the concourse it is the "COMBINE DAY" checklist:
## one row per station with its number badge, name, best score and attempts as used/3 (always shown, also once the
## row is struck through after its first scored try); the tracked row is amber with its tasks and distance. Inside a
## station it lists the drill steps, ticking them off live.
##   list.show_day(objectives.rows(), "Proj Rd 2-3  ·  14th of 32", distance_m)
##   list.show_steps("MARKSMANSHIP RANGE", "Try 1 of 3  ·  door sealed until you finish", objectives.step_rows(), bests)

const WIDTH := 340.0
const AMBER := Color("#f5a524")
const AMBER_BG := Color(0.96, 0.65, 0.14, 0.16)

## Plain text of each row, for tests: "1  Marksmanship Range  1/3" / "Pick up a rifle from the rack".
var row_texts: Array[String] = []
var mode := ""
var _box: VBoxContainer


func _init() -> void:
	name = "Checklist"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(22, 70)
	custom_minimum_size = Vector2(WIDTH, 0)
	var sb := UiKit.flat(Color(0.06, 0.08, 0.12, 0.88), 10, 1, Color(1, 1, 1, 0.08))
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 14
	sb.content_margin_bottom = 12
	add_theme_stylebox_override("panel", sb)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 4)
	add_child(_box)


## The concourse checklist. `rows` from CombineObjectives.rows(); `dist_m` is the tracked station's distance (< 0 none),
## or the check-out kiosk's once every row is struck (then a "Check out at the kiosk" row is tracked instead).
func show_day(rows: Array, footer: String, dist_m := -1.0) -> void:
	_clear("day")
	var done := rows.filter(func(r: Dictionary) -> bool: return r["struck"]).size()
	var head := "%d of %d stations complete" % [done, rows.size()]
	if done == rows.size():
		head = "All drills done  ·  CHECK OUT at the kiosk"
	_title("COMBINE DAY", head)
	for r in rows:
		var tracked: bool = r["tracked"] and done < rows.size()
		var state := "done" if r["struck"] else ("tracked" if tracked else "idle")
		var attempts := "%d/%d" % [int(r["used"]), int(r["tries"])]
		var right_top := "" if float(r["best"]) < 0.0 else "%d" % roundi(float(r["best"]))
		var sub := ""
		if tracked or r["id"] == &"ruck":
			sub = r["sub"]
		var right_mid := "%d m" % roundi(dist_m) if tracked and dist_m >= 0.0 else ""
		_row(r["badge"], r["name"], sub, state, r["struck"], tracked, right_top, right_mid, attempts)
		row_texts.append("%s  %s  %s" % [r["badge"], r["name"], attempts])
	if done == rows.size() and rows.size() > 0:
		_row("", "Check out at the kiosk", "Middle of the concourse  ·  talk to any desk", "tracked", false, true, "",
			"%d m" % roundi(dist_m) if dist_m >= 0.0 else "", "")
		row_texts.append("Check out at the kiosk")
	_footer(footer, "Tab", "track next")


## The drill steps of the station being run. `bests` maps a step id to a "best 91" note.
func show_steps(title: String, sub: String, steps: Array, bests := {}) -> void:
	_clear("steps")
	_title(title, sub)
	for s in steps:
		var st: String = s["state"]
		_row("", s["text"], "", "done" if st == "done" else ("current" if st == "current" else "todo"), st == "done",
			st == "current", "", "", bests.get(s["id"], ""))
		row_texts.append(String(s["text"]))
	_footer("", "Esc", "pause / abort rep")


func _clear(m: String) -> void:
	mode = m
	row_texts = []
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()


func _title(t: String, sub: String) -> void:
	var title := UiKit.label(t, 15, AMBER)
	title.add_theme_constant_override("outline_size", 0)
	_box.add_child(title)
	var s := UiKit.label(sub, 12, UiKit.MUTED)
	_box.add_child(s)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	_box.add_child(gap)


func _row(badge: String, text: String, sub: String, state: String, struck: bool, highlight: bool, right_top: String,
		right_mid: String, right_low: String) -> void:
	var panel := PanelContainer.new()
	panel.name = "Row"
	var sb := StyleBoxFlat.new()
	sb.bg_color = AMBER_BG if highlight else Color(0, 0, 0, 0)
	sb.border_width_left = 3 if highlight else 0
	sb.border_color = AMBER
	sb.corner_radius_top_left = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	panel.add_child(h)
	var icon := Badge.new()
	icon.text = badge
	icon.state = state
	h.add_child(icon)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(mid)
	var name_color := UiKit.MUTED if struck else Color.WHITE
	var nl := UiKit.rich(("[s]%s[/s]" if struck else "%s") % text, 15)
	nl.name = "Name"
	nl.fit_content = true
	nl.autowrap_mode = TextServer.AUTOWRAP_OFF
	nl.add_theme_color_override("default_color", name_color)
	mid.add_child(nl)
	if sub != "":
		mid.add_child(UiKit.label(sub, 11, AMBER.lerp(Color.WHITE, 0.35) if highlight else UiKit.MUTED))
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(right)
	if right_top != "":
		right.add_child(_right(right_top, 15, UiKit.GOOD))
	if right_mid != "":
		right.add_child(_right(right_mid, 12, Color.WHITE))
	if right_low != "":
		var low := _right(right_low, 13, AMBER if highlight else Color(0.85, 0.88, 0.92))
		low.name = "Attempts"
		right.add_child(low)
	_box.add_child(panel)


static func _right(t: String, size: int, color: Color) -> Label:
	var l := UiKit.label(t, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


func _footer(left: String, key: String, hint: String) -> void:
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.08)
	line.custom_minimum_size = Vector2(0, 1)
	_box.add_child(line)
	var h := HBoxContainer.new()
	h.add_child(UiKit.label(left, 12, UiKit.MUTED))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(gap)
	h.add_child(CombineHudKit.key_cap(key))
	h.add_child(UiKit.label(" " + hint, 12, UiKit.MUTED))
	_box.add_child(h)


## A round status badge: green check (done), amber ring with its number (tracked / current), white ring (idle / todo).
class Badge extends Control:
	var text := ""
	var state := "idle"

	func _init() -> void:
		custom_minimum_size = Vector2(22, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c := size * 0.5
		var r := 9.5
		match state:
			"done":
				draw_circle(c, r, UiKit.GOOD)
				draw_polyline(PackedVector2Array([c + Vector2(-4.5, 0), c + Vector2(-1.2, 3.5), c + Vector2(5, -3.5)]),
					Color.WHITE, 2.2, true)
				return
			"tracked", "current":
				draw_arc(c, r, 0, TAU, 32, CombineChecklist.AMBER, 2.0, true)
			_:
				draw_arc(c, r, 0, TAU, 32, Color(0.85, 0.88, 0.92), 1.6, true)
		if text != "":
			var f := ThemeDB.fallback_font
			var sz := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var col := CombineChecklist.AMBER if state == "tracked" else Color.WHITE
			draw_string(f, c + Vector2(-sz.x * 0.5, sz.y * 0.32), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		elif state == "current":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-2.5, -4), c + Vector2(4, 0), c + Vector2(-2.5, 4)]),
				CombineChecklist.AMBER)
