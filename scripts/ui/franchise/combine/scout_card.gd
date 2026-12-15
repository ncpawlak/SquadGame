class_name ScoutCard
extends Control
## Combine 2.0 scout card: the 2D overlay shown after a station rep (mockup 3). One row per task with its score,
## raw numbers and the projected range band sliding from band_before to band_after, the scout's line, the draft
## stock moving from draft_round_before to draft_round_after, and the way out: "Rep again (N left)" while tries are
## left, "Practice (unscored)", and "Back to concourse" (the primary button once no scored tries are left).
##
## Feed it the scoring core's rep result dictionaries (see CombineBoard) for one run of one station:
##   var card := ScoutCard.new(); add_child(card); card.show_reps(reps)
## Buttons follow docs/ui-button-standard.md: the forward action is bottom-right, the rest to its left.

signal again_pressed
signal practice_pressed
signal concourse_pressed

const WIDTH := 700.0
const ANIM_SECS := 1.8
## When, in the 0..1 animation, the draft stock flips from before to after.
const STOCK_AT := 0.72

## Who is talking; the scorer's contract has no scout, so the facility sets these.
var scout_name := "Scout Reyes"
var scout_team := "Ravens"
var show_practice := true
## Dim the scene behind the card (off when the card is embedded in another panel).
var dim_background := true

## The reps on show (contract dictionaries that passed CombineBoard.is_rep).
var reps: Array = []
var tries_left := 0
var rep_number := 0
var new_best := false
## The run was practice (the core's "practice" flag): nothing is kept, so the title says PRACTICE.
var practice := false
var anim_t := 1.0:
	set(v):
		anim_t = clampf(v, 0.0, 1.0)
		_apply()

# Built controls, kept for the tests and the animation.
var card: PanelContainer
var title_label: Label
var subtitle_label: Label
var best_label: Label
var rows: Array = []
var quote_label: RichTextLabel
var scout_label: Label
var stock_label: Label
var stock_delta: Label
var again_button: Button
var practice_button: Button
var concourse_button: Button
var footer: HBoxContainer

var _dim: ColorRect
var _rows_box: VBoxContainer
var _scout_box: Control
var _stock_shown := -1
var _tween: Tween


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiKit.theme()
	_build()


## Show one station run: one rep result per task. Reps that break the contract are dropped with a warning.
func show_reps(list: Array, animate := true) -> void:
	reps = []
	for r in list:
		if r is Dictionary and CombineBoard.is_rep(r):
			reps.append(r)
		else:
			push_warning("ScoutCard: not a rep result: %s" % [r])
	_fill()
	if animate and not Fx.is_reduced() and not reps.is_empty():
		_start_anim()
	else:
		finish_animation()


func show_rep(rep: Dictionary, animate := true) -> void:
	show_reps([rep], animate)


## Jump to the end state (tests, reduced motion, a click while it plays).
func finish_animation() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	anim_t = 1.0


func is_animating() -> bool:
	return _tween != null and _tween.is_valid() and _tween.is_running()


func _start_anim() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	anim_t = 0.0
	if not is_inside_tree():
		tree_entered.connect(_start_anim, CONNECT_ONE_SHOT)
		return
	_tween = create_tween()
	_tween.tween_property(self, "anim_t", 1.0, ANIM_SECS).set_delay(0.25)


# --- build -----------------------------------------------------------------------------------------

func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.01, 0.02, 0.05, 0.62)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	card = PanelContainer.new()
	card.custom_minimum_size = Vector2(WIDTH, 0)
	var sb := UiKit.flat(UiKit.PANEL, 14, 2, UiKit.INFO)
	sb.set_content_margin_all(28)
	sb.shadow_color = Color(UiKit.INFO, 0.18)
	sb.shadow_size = 18
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)
	v.add_child(_build_header())
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 14)
	v.add_child(_rows_box)
	_scout_box = _build_scout()
	v.add_child(_scout_box)
	v.add_child(_build_stock())
	footer = HBoxContainer.new()
	v.add_child(footer)


func _build_header() -> Control:
	var h := HBoxContainer.new()
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label = UiKit.display("", 30, UiKit.TEXT, true)
	subtitle_label = UiKit.label("", 15, UiKit.MUTED)
	left.add_child(title_label)
	left.add_child(subtitle_label)
	h.add_child(left)
	best_label = UiKit.display("NEW BEST", 22, CombineBoard.ORANGE)
	best_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(best_label)
	return h


func _build_scout() -> Control:
	var p := PanelContainer.new()
	var sb := UiKit.flat(Color("#0b1220"), 10, 1, UiKit.LINE)
	sb.set_content_margin_all(16)
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	p.add_child(h)
	var face := Panel.new()
	face.custom_minimum_size = Vector2(48, 48)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.add_theme_stylebox_override("panel", UiKit.flat(CombineBoard.OLIVE, 24))
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(face)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	scout_label = UiKit.label("", 16, UiKit.TEXT)
	UiKit.install_fonts()
	scout_label.add_theme_font_override("font", UiKit.font_bold)
	quote_label = UiKit.rich("", 16)
	quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(scout_label)
	v.add_child(quote_label)
	h.add_child(v)
	return p


func _build_stock() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var cap := UiKit.label("PROJECTED DRAFT", 14, UiKit.MUTED)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(cap)
	stock_label = UiKit.display("", 24, UiKit.TEXT)
	h.add_child(stock_label)
	stock_delta = UiKit.display("", 20, UiKit.GOOD)
	stock_delta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(stock_delta)
	return h


func _task_row(rep: Dictionary) -> Dictionary:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	var name_l := UiKit.label(CombineBoard.task_title(rep), 18, UiKit.TEXT)
	name_l.add_theme_font_override("font", UiKit.font_bold)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	var score := float(rep["score"])
	var score_l := UiKit.display(CombineBoard.pct_text(score), 22, CombineBoard.score_color(score))
	top.add_child(score_l)
	v.add_child(top)
	var raw_l := UiKit.label(CombineBoard.detail_text(rep), 14, UiKit.MUTED)
	v.add_child(raw_l)
	var bar := CombineBandBar.new()
	bar.setup(rep["band_before"], rep["band_after"])
	bar.caption = CombineBoard.band_text(rep["band_before"], rep["band_after"])
	v.add_child(bar)
	_rows_box.add_child(v)
	return {"box": v, "name": name_l, "score": score_l, "raw": raw_l, "bar": bar, "rep": rep}


# --- fill & animate ---------------------------------------------------------------------------------

func _fill() -> void:
	_dim.visible = dim_background
	for r in rows:
		(r["box"] as Control).queue_free()
	rows = []
	_stock_shown = -1
	if reps.is_empty():
		tries_left = 0
		rep_number = 0
		new_best = false
		practice = false
		title_label.text = "NO REP RECORDED"
		subtitle_label.text = "Nothing was scored on this run."
		best_label.visible = false
		_scout_box.visible = false
		stock_label.get_parent().visible = false
		_build_footer()
		return
	var last: Dictionary = reps[reps.size() - 1]
	tries_left = maxi(0, int(last["tries_left"]))
	rep_number = clampi(int(last.get("rep", Combine.TRIES - tries_left)), 1, Combine.TRIES)
	practice = bool(last.get("practice", false))
	var what := "PRACTICE" if practice else "REP %d" % rep_number
	title_label.text = "%s - %s" % [CombineBoard.station_title(last["station"]).to_upper(), what]
	var names: Array[String] = []
	new_best = false
	for r in reps:
		names.append(CombineBoard.task_title(r))
		rows.append(_task_row(r))
		if CombineBoard.is_new_best(r):
			new_best = true
	subtitle_label.text = " / ".join(names) + ("  (unscored)" if practice else "")
	best_label.visible = new_best
	var line := ""
	for r in reps:
		if String(r["scout_line"]) != "":
			line = String(r["scout_line"])
	_scout_box.visible = line != ""
	scout_label.text = "%s - %s" % [scout_name, scout_team] if scout_team != "" else scout_name
	quote_label.text = "[i]\"%s\"[/i]" % UiKit.esc(line)
	stock_label.get_parent().visible = true
	_build_footer()


func _build_footer() -> void:
	for c in footer.get_children():
		footer.remove_child(c)
		c.queue_free()
	again_button = null
	practice_button = UiKit.button("Practice (unscored)", func(): practice_pressed.emit(), 18)
	UiKit.style_button(practice_button, UiKit.PANEL, UiKit.INFO)
	practice_button.visible = show_practice
	concourse_button = UiKit.button("Back to concourse", func(): concourse_pressed.emit(), 18)
	UiKit.style_button(concourse_button, UiKit.PANEL_HI, UiKit.INFO)
	var primary: Button
	var secondary: Array = []
	if tries_left > 0:
		again_button = UiKit.primary_button("Rep again (%d left)" % tries_left, func(): again_pressed.emit(), 20)
		UiKit.style_primary(again_button, UiKit.INFO)
		primary = again_button
		secondary = [concourse_button, practice_button]
	else:
		UiKit.style_primary(concourse_button, UiKit.INFO)
		concourse_button.add_theme_font_size_override("font_size", 20)
		primary = concourse_button
		secondary = [practice_button]
	var nav := UiKit.nav_footer(primary, secondary)
	nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(nav)
	if is_inside_tree():
		primary.call_deferred("grab_focus")


func _ready() -> void:
	var p := primary_button()
	if p != null:
		p.call_deferred("grab_focus")


## The bottom-right button: Rep again while tries are left, else Back to concourse.
func primary_button() -> Button:
	return again_button if again_button != null else concourse_button


func _apply() -> void:
	for i in rows.size():
		var r: Dictionary = rows[i]
		var k := _ease(clampf((anim_t - 0.08 * i) / 0.6, 0.0, 1.0))
		var score := float(r["rep"]["score"])
		(r["score"] as Label).text = CombineBoard.pct_text(score * k)
		(r["bar"] as CombineBandBar).t = _ease(clampf((anim_t - 0.2 - 0.1 * i) / 0.5, 0.0, 1.0))
	if reps.is_empty():
		return
	var last: Dictionary = reps[reps.size() - 1]
	var before := int(last["draft_round_before"])
	var after := int(last["draft_round_after"])
	var shown := after if anim_t >= STOCK_AT else before
	if shown == _stock_shown:
		return
	var flipped := _stock_shown != -1 and shown != _stock_shown
	_stock_shown = shown
	var rng: Variant = last.get("draft_range_after")
	stock_label.text = CombineBoard.range_text(rng) if shown == after and rng is Vector2i else CombineBoard.round_text(shown)
	var d := CombineBoard.round_delta(before, after) if shown == after else 0
	stock_delta.text = CombineBoard.delta_text(d)
	stock_delta.add_theme_color_override("font_color", CombineBoard.delta_color(d))
	stock_label.add_theme_color_override("font_color", CombineBoard.delta_color(d) if d != 0 else UiKit.TEXT)
	if flipped and is_inside_tree():
		Fx.pop(stock_label, 1.4, 0.35)
		Fx.flash(stock_label, 0.6)


static func _ease(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


func _gui_input(e: InputEvent) -> void:
	if is_animating() and e is InputEventMouseButton and e.pressed:
		finish_animation()
		accept_event()


func _unhandled_input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		concourse_pressed.emit()
	elif is_animating() and e.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		finish_animation()
