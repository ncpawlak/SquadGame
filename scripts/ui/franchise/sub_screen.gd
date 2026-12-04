class_name SubScreen
extends Control
## The substitution screen shown over the 3D viewer at a game break for a SUBS_MANUAL team: the starting five as cards with
## stamina bars on the left, the bench on the right. Click a starter, then a bench player (or the other way round) to swap
## them; any number of swaps; Confirm locks the lineup in (MatchEngine.confirm_lineup) and emits `confirmed`.
## Colour only for status: amber = selected, blue outline = what the auto rule would change, stamina bars green / amber / red.
##
## The state machine (pick_starter, pick_bench, use_auto, confirm) is plain methods, so tests drive it without a mouse.

signal confirmed

const CARD_W := 340.0
const CARD_H := 106.0
const GAP := 8.0
const SUGGEST := Color("#38bdf8")
const AMBER := Color("#f59e0b")

## Anything with the engine's sub API: a MatchEngine, or the career match's FpsLineups.
var engine
var team_index := 0
var team: Team
var accent := Color.WHITE
var selected_slot: StringName = &""
var selected_bench: Soldier = null
var locked := false
## Swaps made on this screen (each successful engine.substitute).
var swaps := 0
var info: Dictionary = {}

var _left: VBoxContainer
var _right: VBoxContainer
var _title: Label
var _auto_btn: Button
var _ok_btn: Button
var starter_cards := {}   # slot id -> SubCard
var bench_cards: Array = []


func setup(e, ti: int, accent_colour: Color) -> void:
	engine = e
	team_index = ti
	team = e.result().teams[ti]
	accent = accent_colour
	UiKit.install_fonts()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.07, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	centre.add_child(col)
	var head := HBoxContainer.new()
	_title = UiKit.label("SUBSTITUTIONS", 34, Color.WHITE)
	_title.add_theme_font_override("font", UiKit.font_heavy)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var mode := UiKit.label(String(MatchEngine.MODE_NAMES.get(engine.next_game_mode(), "")).to_upper(), 22, accent.lightened(0.3))
	mode.add_theme_font_override("font", UiKit.font_bold)
	head.add_child(mode)
	col.add_child(head)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	col.add_child(cols)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", GAP)
	lv.add_child(_section("ACTIVE"))
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", GAP)
	lv.add_child(_left)
	cols.add_child(lv)
	var arrows := SwapArrows.new()
	arrows.accent = accent
	arrows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cols.add_child(arrows)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", GAP)
	rv.add_child(_section("BENCH"))
	_right = VBoxContainer.new()
	_right.add_theme_constant_override("separation", GAP)
	rv.add_child(_right)
	cols.add_child(rv)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 12)
	_auto_btn = UiKit.button("Auto-Set", use_auto, 20)
	_auto_btn.custom_minimum_size = Vector2(120, 46)
	UiKit.style_button(_auto_btn, UiKit.PANEL_HI)
	foot.add_child(_auto_btn)
	_ok_btn = UiKit.primary_button("Confirm", confirm, 22)
	_ok_btn.custom_minimum_size = Vector2(200, 46)
	foot.add_child(_ok_btn)
	col.add_child(foot)
	refresh()


func _section(text: String) -> Label:
	var l := UiKit.label(text, 20, UiKit.MUTED)
	l.add_theme_font_override("font", UiKit.font_bold)
	return l


## Re-reads the engine's pending lineup and rebuilds the cards.
func refresh() -> void:
	info = engine.sub_info(team_index)
	for ch in _left.get_children():
		ch.queue_free()
	for ch in _right.get_children():
		ch.queue_free()
	starter_cards.clear()
	bench_cards.clear()
	var out_slots := {}
	var in_ids := {}
	for sg: Dictionary in info["suggested"]:
		out_slots[sg["slot"]] = true
		in_ids[sg["in"].id if sg["in"] is Soldier else int(sg["in"])] = true
	for row: Dictionary in info["floor"]:
		var c := SubCard.new()
		c.setup(row["soldier"], team, accent, row["stamina"], row["ovr"], String(Scheme.ROLE_NAMES.get(row["role"], "")))
		c.slot = row["slot"]
		c.selected = row["slot"] == selected_slot
		c.suggested = out_slots.has(row["slot"])
		c.locked = locked
		c.picked.connect(func(): pick_starter(c.slot))
		_left.add_child(c)
		starter_cards[row["slot"]] = c
	for row: Dictionary in info["bench"]:
		var c := SubCard.new()
		var ovr: int = row["ovr_at"].get(selected_slot, row["ovr"]) if selected_slot != &"" else row["ovr"]
		c.setup(row["soldier"], team, accent, row["stamina"], ovr, String(Scheme.ROLE_NAMES.get(Scheme.best_role(row["soldier"].stats), "")))
		c.selected = row["soldier"] == selected_bench
		c.suggested = in_ids.has(row["soldier"].id)
		c.locked = locked
		var so: Soldier = row["soldier"]
		c.picked.connect(func(): pick_bench(so))
		_right.add_child(c)
		bench_cards.append(c)
	_ok_btn.disabled = locked
	_auto_btn.disabled = locked


## Click on a starter: swaps with the picked bench player, else selects him (again = deselect).
func pick_starter(slot: StringName) -> void:
	if locked or not starter_cards.has(slot):
		return
	if selected_bench != null:
		_swap(slot, selected_bench)
		return
	selected_slot = &"" if selected_slot == slot else slot
	refresh()


## Click on a bench player: swaps into the picked starter's slot, else selects him (again = deselect).
func pick_bench(so: Soldier) -> void:
	if locked:
		return
	if selected_slot != &"":
		_swap(selected_slot, so)
		return
	selected_bench = null if selected_bench == so else so
	refresh()


func _swap(slot: StringName, so: Soldier) -> void:
	var ok: bool = engine.substitute(team_index, slot, so)
	if ok:
		swaps += 1
	selected_slot = &""
	selected_bench = null
	refresh()


## The auto rule's swaps on top of the pending lineup (you still confirm).
func use_auto() -> void:
	if locked:
		return
	engine.use_auto_subs(team_index)
	selected_slot = &""
	selected_bench = null
	refresh()


## Locks the lineup in; the screen is done.
func confirm() -> void:
	if locked:
		return
	locked = true
	selected_slot = &""
	selected_bench = null
	engine.confirm_lineup(team_index)
	confirmed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if locked or not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		confirm()
		accept_event()


## One player card: portrait, callsign, slot role (starters), ovr and a stamina bar. Click emits `picked`.
class SubCard extends Control:
	signal picked
	var tag := ""
	var role := ""
	var meta := ""
	var dev := ""
	var ovr := 0
	var stamina := 1.0
	var colour := Color.WHITE
	var slot: StringName = &""
	var selected := false
	var suggested := false
	var locked := false

	func setup(so: Soldier, t: Team, accent: Color, st: float, o: int, role_name: String) -> void:
		tag = so.tag()
		role = role_name
		meta = "AGE %d     POT %s" % [so.age, so.potential_text()]
		dev = so.dev_text()
		ovr = o
		stamina = st
		colour = accent
		custom_minimum_size = Vector2(CARD_W, CARD_H)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var p := Portrait.new(so, 54, accent, t)
		p.position = Vector2(14, 12)
		p.size = Vector2(54, 54)
		add_child(p)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			picked.emit()
			accept_event()

	func _draw() -> void:
		var a := 0.6 if locked else 1.0
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.05, 0.08, 0.14, 0.94 * a))
		draw_rect(Rect2(0, 0, 6, size.y), Color(colour, a))
		if suggested:
			draw_rect(r.grow(-1.0), Color(SUGGEST, a), false, 2.0)
		if selected:
			draw_rect(r, AMBER, false, 3.0)
		draw_string(UiKit.font_heavy, Vector2(80, 32), tag, HORIZONTAL_ALIGNMENT_LEFT, 150, 24, Color(1, 1, 1, a))
		draw_string(UiKit.font_bold, Vector2(80, 54), role.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, 150, 15, Color(0.6, 0.66, 0.76, a))
		draw_string(UiKit.font_heavy, Vector2(size.x - 82, 46), str(ovr), HORIZONTAL_ALIGNMENT_RIGHT, 68, 38, Color(UiKit.ovr_color(ovr), a))
		draw_string(UiKit.font_bold, Vector2(14, 84), meta, HORIZONTAL_ALIGNMENT_LEFT, 200, 15, Color(0.84, 0.86, 0.9, a))
		draw_string(UiKit.font_bold, Vector2(size.x - 100, 84), dev, HORIZONTAL_ALIGNMENT_RIGHT, 86, 16, Color(AMBER, a))
		var bx := 14.0
		var bw := size.x - bx - 14.0
		draw_rect(Rect2(bx, 92, bw, 8), Color(0, 0, 0, 0.7))
		var col := UiKit.GOOD if stamina > 0.5 else (AMBER if stamina > 0.25 else UiKit.BAD)
		draw_rect(Rect2(bx, 92, bw * clampf(stamina, 0.0, 1.0), 8), Color(col, a))


## The graphic between the columns: two offset arrows pointing both ways (active colour one way, bench colour the other).
class SwapArrows extends Control:
	var accent := Color.WHITE

	func _init() -> void:
		custom_minimum_size = Vector2(92, 120)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var up := PackedVector2Array([Vector2(34, 8), Vector2(8, 34), Vector2(34, 60), Vector2(34, 46), Vector2(58, 46)])
		var down := PackedVector2Array([Vector2(58, 60), Vector2(84, 86), Vector2(58, 112), Vector2(58, 98), Vector2(34, 98)])
		_stroke(up, SubScreen.AMBER)
		_stroke(down, SubScreen.SUGGEST)

	func _stroke(pts: PackedVector2Array, c: Color) -> void:
		draw_polyline(pts, c, 7.0, true)
		for q in pts:
			draw_circle(q, 3.5, c)
