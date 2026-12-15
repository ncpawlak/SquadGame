class_name CombineLabHud
extends Control
## The Weapons Lab call-outs (signed-off mockups lab 1-3), over the facility HUD:
## - ReloadCard: the active-reload bar, bottom centre, while a reload runs. The bar sweeps with the reload clip; three
##   numbered green marks sit at random spots (the next one brightest), each turns solid green (clean), amber (close) or
##   red (missed) when pressed; pips show each reload (green 3/3, amber some, red none).
## - GroupCard: the paper the trolley brought up, its holes and extreme spread, the grade and "E send it back".
## - SwayRing + BreathCard: the hold ring round the crosshair (green in, grey out) and the breath / steady card.
## The lab controller (CombineLabStation) feeds it; nothing here knows the rules.

const GREEN := Color("#3ecf5a")
const RED := Color("#e0533d")
const GREY := Color("#9aa3b5")
const TEXT := Color("#d9e6ff")
const MUTED := Color(0.85, 0.9, 1.0, 0.6)
const PAPER := Color("#efe6cf")
const SPREAD_C := Color("#f5a524")
## Paper drawing scale: the outer ring (r 170 px) is 0.25 m.
const PX_PER_M := 680.0
const BAR_W := 486.0
const AMBER := Color("#f5a524")

var reload_card: PanelContainer
var reload_bar: Control
var reload_secs: Label
var reload_pips: HBoxContainer
var perfect_label: Label
var group_dim: ColorRect
var group_card: PanelContainer
var group_paper: Control
var group_rows: VBoxContainer
var group_grade: Label
var group_of: Label
var paper_tag: Label
var sway_ring: Control
var breath_card: PanelContainer
var breath_state: Label
var breath_bar: Control
var steady_text: Label
var steady_bar: Control

var _progress := 0.0
var _marks: Array = []
var _taps: Array = []
var _pips: Array = []
var _perfect_t := 0.0
var _holes: Array = []
var _earlier: Array = []
var _spread := 0.0
var _breath := 1.0
var _winded := false
var _steady := 0.0
var _ring_in := false


func _init() -> void:
	name = "LabHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_reload()
	_build_group()
	_build_sway()
	hide_all()


func hide_all() -> void:
	show_reload(false)
	show_group(false)
	show_sway(false)


# --- 1) Active reload ----------------------------------------------------------------------------------------------

func _build_reload() -> void:
	reload_card = _card("ReloadCard", 520)
	var v := _vbox(reload_card, 6)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := _rich("Reloading · [b]tap R on all three marks[/b]")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	reload_secs = UiKit.label("", 13, MUTED)
	head.add_child(reload_secs)
	reload_bar = Control.new()
	reload_bar.name = "Bar"
	reload_bar.custom_minimum_size = Vector2(BAR_W, 40)
	reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reload_bar.draw.connect(_draw_reload_bar)
	v.add_child(reload_bar)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	v.add_child(foot)
	foot.add_child(CombineHudKit.key_cap("R"))
	var ft := UiKit.label("one tap a mark, in order  ·  all three = instant reload", 13, TEXT)
	ft.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(ft)
	reload_pips = HBoxContainer.new()
	reload_pips.name = "Pips"
	reload_pips.add_theme_constant_override("separation", 4)
	foot.add_child(reload_pips)
	for i in FpsReloadDrill.RELOADS:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(12, 12)
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		reload_pips.add_child(p)
	perfect_label = UiKit.label("PERFECT +", 30, GREEN)
	perfect_label.name = "Perfect"
	perfect_label.add_theme_color_override("font_outline_color", Color.BLACK)
	perfect_label.add_theme_constant_override("outline_size", 6)
	perfect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	perfect_label.visible = false
	add_child(perfect_label)


## Shows or hides the reload card. `progress` 0..1 through the reload, `secs` its length, `marks` the green marks (Vector2
## fractions of the reload), `taps` each mark's result so far (-1 open, 1 clean, less close / missed).
func show_reload(on: bool, progress := 0.0, secs := 0.0, marks: Array = [], taps: Array = []) -> void:
	reload_card.visible = on
	if not on:
		return
	_progress = progress
	_marks = marks.duplicate()
	_taps = taps.duplicate()
	reload_secs.text = "%.1f s" % secs
	reload_bar.queue_redraw()
	_place(reload_card, 598)


## The pip row: one entry per reload so far, "perfect" (all marks), "partial" or "fumble" (none).
func set_pips(results: Array) -> void:
	_pips = results.duplicate()
	for i in reload_pips.get_child_count():
		var c := Color(1, 1, 1, 0.12)
		if i < results.size():
			c = GREEN if results[i] == "perfect" else AMBER if results[i] == "partial" else RED
		(reload_pips.get_child(i) as Panel).add_theme_stylebox_override("panel", UiKit.flat(c, 2))


func pop_perfect() -> void:
	_perfect_t = 0.9
	perfect_label.visible = true
	perfect_label.reset_size()
	var view := _view()
	perfect_label.position = Vector2((view.x - perfect_label.size.x) * 0.5, 545)


func _draw_reload_bar() -> void:
	var w := reload_bar.size.x
	var bar := Rect2(0, 0, w, 22)
	reload_bar.draw_rect(bar, Color(1, 1, 1, 0.08))
	reload_bar.draw_rect(Rect2(0, 0, w * _progress, 22), Color(0.85, 0.9, 1.0, 0.28))
	var font := get_theme_default_font()
	var next := _taps.find(-1.0)
	for i in _marks.size():
		var m: Vector2 = _marks[i]
		var win := Rect2(w * m.x, 0, w * (m.y - m.x), 22)
		var q := float(_taps[i]) if i < _taps.size() else -1.0
		var col := GREEN if q >= 1.0 else AMBER if q >= 0.25 else RED if q >= 0.0 else GREEN
		var fill := 0.85 if q >= 0.0 else 0.55 if i == next else 0.22
		reload_bar.draw_rect(win, Color(col, fill))
		reload_bar.draw_rect(win, col, false, 2.0 if i == next or q >= 0.0 else 1.0)
		var label := str(i + 1)
		var sw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		reload_bar.draw_string(font, Vector2(win.get_center().x - sw * 0.5, 37), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
			col if q >= 0.0 or i == next else MUTED)
	reload_bar.draw_rect(bar, Color(1, 1, 1, 0.16), false, 1.0)
	var x := w * _progress
	reload_bar.draw_rect(Rect2(x - 1.5, -4, 3, 30), Color.WHITE)


# --- 2) Group reveal -----------------------------------------------------------------------------------------------

func _build_group() -> void:
	group_dim = ColorRect.new()
	group_dim.name = "GroupDim"
	group_dim.color = Color(0, 0, 0, 0.35)
	group_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	group_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(group_dim)
	group_card = _card("GroupCard", 640)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	group_card.add_child(h)
	group_paper = Control.new()
	group_paper.name = "Paper"
	group_paper.custom_minimum_size = Vector2(360, 400)
	group_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group_paper.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	group_paper.draw.connect(_draw_paper)
	h.add_child(group_paper)
	paper_tag = UiKit.label("", 12, Color(0.2, 0.2, 0.2))
	paper_tag.position = Vector2(10, 8)
	group_paper.add_child(paper_tag)
	var v := _vbox(h, 6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UiKit.label("BENCH · %d m" % CombineLabRep.BENCH_M, 15, CombineHudKit.AMBER))
	var sub := UiKit.label("Target trolley brought your paper up the rail", 12, MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(230, 0)   # a width, or the wrap measures one word a line and the card runs off-screen
	v.add_child(sub)
	group_rows = VBoxContainer.new()
	group_rows.name = "Rows"
	group_rows.add_theme_constant_override("separation", 4)
	v.add_child(group_rows)
	var g := HBoxContainer.new()
	g.add_theme_constant_override("separation", 8)
	v.add_child(g)
	group_grade = UiKit.label("", 40, GREEN)
	group_grade.name = "Grade"
	g.add_child(group_grade)
	group_of = UiKit.label("", 13, MUTED)
	group_of.size_flags_vertical = Control.SIZE_SHRINK_END
	g.add_child(group_of)
	var send := CombineHudKit.prompt("E", "send it back · next string", TEXT, 13)
	send.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(send)


## The reveal: this group's `holes` (metres from the centre, Vector2), the `earlier` groups (Arrays of holes), group
## `index` (0-based). The grade and spread come from CombineLabRep.
func show_group(on: bool, holes: Array = [], earlier: Array = [], index := 0, shots := 0) -> void:
	group_dim.visible = on
	group_card.visible = on
	if not on:
		return
	_holes = holes.duplicate()
	_earlier = earlier.duplicate(true)
	_spread = CombineLabRep.extreme_spread(holes)
	paper_tag.text = "%d m · GROUP %d" % [CombineLabRep.BENCH_M, index + 1]
	for c in group_rows.get_children():
		group_rows.remove_child(c)
		c.queue_free()
	_row("Shots", "%d / %d" % [shots, CombineLabRep.GROUP_SHOTS])
	_row("Group (extreme spread)", _cm(_spread, holes.size()))
	var best := _spread if holes.size() >= 2 else INF
	for e in earlier:
		if (e as Array).size() >= 2:
			best = minf(best, CombineLabRep.extreme_spread(e))
	_row("Best so far", "—" if best == INF else "%.1f cm" % (best * 100.0))
	for i in earlier.size():
		_row("Group %d" % (i + 1), _cm(CombineLabRep.extreme_spread(earlier[i]), (earlier[i] as Array).size()))
	var grade := CombineLabRep.group_grade(holes)
	group_grade.text = grade
	group_grade.add_theme_color_override("font_color",
		GREEN if grade == "TIGHT" else CombineHudKit.AMBER if grade == "FAIR" else RED)
	group_of.text = "group %d of %d" % [index + 1, CombineLabRep.GROUPS]
	group_paper.queue_redraw()
	_place(group_card, 205)


func group_shown() -> bool:
	return group_card.visible


static func _cm(spread: float, n: int) -> String:
	return "—" if n < 2 else "%.1f cm" % (spread * 100.0)


func _row(k: String, val: String) -> void:
	var h := HBoxContainer.new()
	var a := UiKit.label(k, 14, MUTED)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(a)
	h.add_child(UiKit.label(val, 14, TEXT))
	group_rows.add_child(h)


func _draw_paper() -> void:
	var s := group_paper.size
	group_paper.draw_rect(Rect2(Vector2.ZERO, s), PAPER)
	var c := Vector2(s.x * 0.5, s.y * 0.5 + 10)
	group_paper.draw_arc(c, 170, 0, TAU, 96, Color(0.1, 0.1, 0.1), 1.5)
	group_paper.draw_arc(c, 120, 0, TAU, 96, Color(0.1, 0.1, 0.1), 1.5)
	group_paper.draw_circle(c, 70, Color(0.12, 0.12, 0.12))
	group_paper.draw_arc(c, 30, 0, TAU, 64, Color(0.85, 0.85, 0.85), 1.0)
	for g in _earlier:
		for p in g:
			group_paper.draw_circle(_paper_pt(c, p), 4.0, Color(0.33, 0.33, 0.33, 0.5))
	for p in _holes:
		group_paper.draw_circle(_paper_pt(c, p), 5.0, Color("#1a1a1a"))
		group_paper.draw_arc(_paper_pt(c, p), 5.0, 0, TAU, 16, Color(0.8, 0.8, 0.8, 0.6), 1.0)
	if _holes.size() < 2:
		return
	var a: Vector2 = _holes[0]
	var b: Vector2 = _holes[1]
	for i in _holes.size():
		for j in range(i + 1, _holes.size()):
			if (_holes[i] as Vector2).distance_to(_holes[j]) >= a.distance_to(b):
				a = _holes[i]
				b = _holes[j]
	var pa := _paper_pt(c, a)
	var pb := _paper_pt(c, b)
	var mid := (pa + pb) * 0.5
	var r := maxf(pa.distance_to(pb) * 0.5 + 6.0, 10.0)
	var segs := 28
	for i in segs:
		if i % 2 == 0:
			group_paper.draw_arc(mid, r, TAU * i / segs, TAU * (i + 1) / segs, 4, SPREAD_C, 2.5)
	group_paper.draw_line(pa, pb, SPREAD_C, 2.0)
	var font := get_theme_default_font()
	group_paper.draw_string(font, mid + Vector2(r + 4, -r * 0.5), "%.1f cm" % (_spread * 100.0),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#c77d00"))


static func _paper_pt(c: Vector2, p: Vector2) -> Vector2:
	return c + Vector2(p.x, -p.y) * PX_PER_M


# --- 3) Breath / sway ----------------------------------------------------------------------------------------------

func _build_sway() -> void:
	sway_ring = Control.new()
	sway_ring.name = "SwayRing"
	sway_ring.set_anchors_preset(Control.PRESET_CENTER)
	sway_ring.custom_minimum_size = Vector2(64, 64)
	sway_ring.size = Vector2(64, 64)
	sway_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sway_ring.draw.connect(func() -> void:
		sway_ring.draw_arc(Vector2(32, 32), 30, 0, TAU, 64, GREEN if _ring_in else GREY, 2.0))
	add_child(sway_ring)
	breath_card = _card("BreathCard", 300)
	var v := _vbox(breath_card, 6)
	var h := HBoxContainer.new()
	v.add_child(h)
	var b := UiKit.label("Breath", 13, MUTED)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(b)
	breath_state = UiKit.label("", 13, Color.WHITE)
	breath_state.name = "BreathState"
	h.add_child(breath_state)
	breath_bar = _meter("BreathBar", func() -> Color: return RED if _winded else TEXT,
		func() -> float: return _breath, CombineLabRep.WINDED_MARK)
	v.add_child(breath_bar)
	var h2 := HBoxContainer.new()
	v.add_child(h2)
	var s := UiKit.label("Steady on plate", 13, MUTED)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h2.add_child(s)
	steady_text = UiKit.label("", 13, Color.WHITE)
	steady_text.name = "SteadyText"
	h2.add_child(steady_text)
	steady_bar = _meter("SteadyBar", func() -> Color: return GREEN, func() -> float: return _steady, -1.0)
	v.add_child(steady_bar)
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 5)
	v.add_child(keys)
	keys.add_child(CombineHudKit.key_cap("Shift"))
	keys.add_child(UiKit.label("/", 12, MUTED))
	keys.add_child(CombineHudKit.key_cap("RMB"))
	keys.add_child(UiKit.label("hold breath", 12, TEXT))
	keys.add_child(CombineHudKit.key_cap("LMB"))
	keys.add_child(UiKit.label("take the shot", 12, TEXT))


## The sway widgets: `ring_in` the aim is inside the plate's ring, `breath` 0..1, `winded`, `held` (breath held now),
## `steady` seconds on the plate this hold.
func show_sway(on: bool, ring_in := false, breath := 1.0, winded := false, held := false, steady := 0.0) -> void:
	sway_ring.visible = on
	breath_card.visible = on
	if not on:
		return
	_ring_in = ring_in
	_breath = breath
	_winded = winded
	_steady = clampf(steady / FpsSwayDrill.HOLD, 0.0, 1.0)
	breath_state.text = "WINDED" if winded else "HOLDING" if held else "BREATHING"
	breath_state.add_theme_color_override("font_color", RED if winded else Color.WHITE)
	steady_text.text = "%.1f / %.1f s" % [steady, FpsSwayDrill.HOLD]
	sway_ring.queue_redraw()
	breath_bar.queue_redraw()
	steady_bar.queue_redraw()
	var view := _view()
	sway_ring.position = view * 0.5 - Vector2(32, 32)
	_place(breath_card, 520)


func _meter(n: String, col: Callable, val: Callable, mark: float) -> Control:
	var c := Control.new()
	c.name = n
	c.custom_minimum_size = Vector2(268, 10)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func() -> void:
		var w := c.size.x
		c.draw_rect(Rect2(0, 0, w, 10), Color(1, 1, 1, 0.1))
		c.draw_rect(Rect2(0, 0, w * clampf(float(val.call()), 0.0, 1.0), 10), col.call())
		if mark >= 0.0:
			c.draw_rect(Rect2(w * mark - 1, -2, 2, 14), RED))
	return c


# --- shared --------------------------------------------------------------------------------------------------------

func tick(delta: float) -> void:
	if _perfect_t > 0.0:
		_perfect_t -= delta
		perfect_label.modulate.a = clampf(_perfect_t / 0.4, 0.0, 1.0)
		perfect_label.position.y -= 20.0 * delta
		if _perfect_t <= 0.0:
			perfect_label.visible = false


func _card(n: String, w: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = n
	p.theme = UiKit.theme()
	var sb := UiKit.flat(Color(15 / 255.0, 20 / 255.0, 31 / 255.0, 0.92), 10, 1, Color(1, 1, 1, 0.16))
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(w, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	return p


func _vbox(parent: Control, sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(v)
	return v


func _rich(bb: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.text = bb
	r.add_theme_font_size_override("normal_font_size", 13)
	r.add_theme_font_size_override("bold_font_size", 13)
	r.add_theme_color_override("default_color", TEXT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Centres card `c` horizontally with its top at `top` (on a 900-high view; scaled to the real height).
func _place(c: Control, top: float) -> void:
	c.reset_size()
	var view := _view()
	c.position = Vector2((view.x - c.size.x) * 0.5, top * view.y / 900.0)


func _view() -> Vector2:
	var vp := get_viewport()
	return vp.get_visible_rect().size if vp != null else Vector2(1600, 900)
