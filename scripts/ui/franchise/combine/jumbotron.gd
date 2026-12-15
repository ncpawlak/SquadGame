class_name Jumbotron
extends PanelContainer
## Combine 2.0 live board (mockup 4): every prospect's station scores, overall, overall percentile and projected
## draft round, the player's row highlighted, and a ticker. The same Control is the 2D overlay (Tab / pause menu)
## and, inside a JumbotronScreen SubViewport, the texture on the concourse's 3D screen.
##
## Feed it the scoring core's leaderboard rows (see CombineBoard) as-is:
##   board.set_rows(rows)                    # animates the player's draft round if it changed since last time
##   board.set_rows(rows, true, rep["draft_round_before"])   # or from an explicit round (a rep result's)

const TITLE := "PSL COMBINE - LIVE BOARD"
const ANIM_SECS := 1.4
const FLIP_AT := 0.45
const W_RANK := 44.0
const W_STATION := 84.0
const W_OVR := 70.0
const W_PCT := 76.0
const W_ARCH := 64.0
const W_PROJ := 190.0
const ROW_H := 38.0
const PLAYER_BG := Color("#12314a")

## Rows shown, including the player's row (which is always shown, after a "..." when he is further down).
var max_rows := 8
## The "how it's scored" line under the ticker (off on the 3D screen, where it is too small to read).
var show_footnote := true
var footnote := "Station score = average of its tasks' best rep. Projection uses visible bands only (hidden talent stays hidden)."

## Sorted copy of the last rows given (contract dictionaries that passed CombineBoard.is_row).
var rows: Array = []
var columns: Array[StringName] = []
## Whether the ARCH column is on (any row carries the core's archetype / arch_short).
var show_arch := false
## Indices into `rows` in display order; -1 is a "..." line.
var shown: Array[int] = []
var player_index := -1
var round_from := 0
var round_to := 0
var anim_t := 1.0:
	set(v):
		anim_t = clampf(v, 0.0, 1.0)
		_apply()

var title_label: Label
var subtitle_label: Label
var proj_label: Label
var proj_delta: Label
var player_row: PanelContainer
var ticker_box: VBoxContainer
var footnote_label: Label

var _table: VBoxContainer
var _round_shown := -999
var _last_player_round := -999
var _tween: Tween


func _init() -> void:
	theme = UiKit.theme()
	var sb := UiKit.flat(Color("#0a0f1a"), 12, 5, CombineBoard.ORANGE)
	sb.set_content_margin_all(26)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	title_label = UiKit.display(TITLE, 40, CombineBoard.ORANGE, true)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title_label)
	subtitle_label = UiKit.label("", 15, UiKit.MUTED)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(subtitle_label)
	_table = VBoxContainer.new()
	_table.add_theme_constant_override("separation", 2)
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_table)
	var tp := PanelContainer.new()
	var tsb := UiKit.flat(Color("#111827"), 8)
	tsb.set_content_margin_all(14)
	tp.add_theme_stylebox_override("panel", tsb)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 6)
	tp.add_child(tv)
	ticker_box = VBoxContainer.new()
	ticker_box.add_theme_constant_override("separation", 6)
	tv.add_child(ticker_box)
	footnote_label = UiKit.label(footnote, 14, UiKit.MUTED)
	tv.add_child(footnote_label)
	v.add_child(tp)


## Show a new board. `from_round` is where the player's draft round animates from; -1 means the last board's.
func set_rows(list: Array, animate := true, from_round := -1) -> void:
	rows = []
	for r in list:
		if r is Dictionary and CombineBoard.is_row(r):
			rows.append(r)
		else:
			push_warning("Jumbotron: not a leaderboard row: %s" % [r])
	if rows.all(func(r): return r.has("rank")):
		rows.sort_custom(func(a, b): return int(a["rank"]) < int(b["rank"]))
	else:
		rows.sort_custom(func(a, b): return float(a["overall"]) > float(b["overall"]))
	show_arch = rows.any(func(r): return CombineBoard.arch_text(r) != "")
	columns = CombineBoard.columns_for(rows)
	player_index = -1
	for i in rows.size():
		if bool(rows[i]["is_player"]):
			player_index = i
			break
	round_to = int(rows[player_index]["draft_round"]) if player_index >= 0 else 0
	if from_round >= 0:
		round_from = from_round
	elif _last_player_round != -999:
		round_from = _last_player_round
	else:
		round_from = round_to
	_last_player_round = round_to
	_pick_shown()
	_rebuild()
	if animate and round_from != round_to and player_index >= 0 and not Fx.is_reduced():
		_start_anim()
	else:
		finish_animation()


## Ticker lines: [{tag: String, color: Color, text: String}].
func set_ticker(lines: Array) -> void:
	for c in ticker_box.get_children():
		ticker_box.remove_child(c)
		c.queue_free()
	for l in lines:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		var tag := UiKit.label(String(l.get("tag", "")), 15, l.get("color", CombineBoard.ORANGE))
		tag.add_theme_font_override("font", UiKit.font_bold)
		tag.custom_minimum_size.x = 44
		h.add_child(tag)
		h.add_child(UiKit.label(String(l.get("text", "")), 15, UiKit.TEXT))
		ticker_box.add_child(h)
	ticker_box.get_parent().get_parent().visible = not lines.is_empty() or show_footnote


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
	_tween.tween_property(self, "anim_t", 1.0, ANIM_SECS).set_delay(0.3)


## How many of the player's stations are scored, of the columns on show.
func stations_done() -> int:
	if player_index < 0:
		return 0
	return (rows[player_index]["per_station"] as Dictionary).size()


func _pick_shown() -> void:
	shown = []
	var cap := maxi(1, max_rows)
	if player_index < 0 or player_index < cap:
		for i in mini(cap, rows.size()):
			shown.append(i)
	else:
		for i in maxi(0, cap - 1):
			shown.append(i)
		shown.append(-1)
		shown.append(player_index)
	if rows.size() > 0 and shown[shown.size() - 1] < rows.size() - 1 and shown[shown.size() - 1] != -1:
		shown.append(-1)
	# A "..." standing for a single row takes a line either way: show the row instead.
	for k in range(1, shown.size() - 1):
		if shown[k] == -1 and shown[k + 1] - shown[k - 1] == 2:
			shown[k] = shown[k - 1] + 1


# --- build -----------------------------------------------------------------------------------------

func _rebuild() -> void:
	for c in _table.get_children():
		_table.remove_child(c)
		c.queue_free()
	proj_label = null
	proj_delta = null
	player_row = null
	_round_shown = -999
	var done := stations_done()
	subtitle_label.text = "%d prospects - %d of %d stations complete" % [rows.size(), done, columns.size()]
	footnote_label.visible = show_footnote
	_table.add_child(_header_row())
	var line := ColorRect.new()
	line.color = UiKit.LINE
	line.custom_minimum_size = Vector2(0, 2)
	_table.add_child(line)
	if rows.is_empty():
		var empty := UiKit.label("No scores yet. The board fills as prospects finish their reps.", 18, UiKit.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size.y = ROW_H * 2
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_table.add_child(empty)
		return
	for i in shown:
		if i < 0:
			var dots := UiKit.label("...", 18, UiKit.MUTED)
			dots.custom_minimum_size = Vector2(0, ROW_H * 0.7)
			var m := MarginContainer.new()
			m.add_theme_constant_override("margin_left", 12)
			m.add_child(dots)
			_table.add_child(m)
		else:
			_table.add_child(_row(i))


func _cell(text: String, w: float, color: Color, size := 20, bold := false) -> Label:
	var l := UiKit.label(text, size, color)
	l.custom_minimum_size = Vector2(w, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	if bold:
		l.add_theme_font_override("font", UiKit.font_bold)
	if w <= 0.0:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _header_row() -> Control:
	var h := HBoxContainer.new()
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_child(h)
	h.add_child(_cell("#", W_RANK, UiKit.MUTED, 15, true))
	h.add_child(_cell("PROSPECT", 0.0, UiKit.MUTED, 15, true))
	if show_arch:
		h.add_child(_cell("ARCH", W_ARCH, UiKit.MUTED, 15, true))
	for s in columns:
		h.add_child(_cell(CombineBoard.station_short(s), W_STATION, UiKit.MUTED, 15, true))
	h.add_child(_cell("OVR", W_OVR, UiKit.MUTED, 15, true))
	h.add_child(_cell("PCTL", W_PCT, UiKit.MUTED, 15, true))
	h.add_child(_cell("PROJ", W_PROJ, UiKit.MUTED, 15, true))
	return m


func _row(i: int) -> Control:
	var r: Dictionary = rows[i]
	var me := bool(r["is_player"])
	var p := PanelContainer.new()
	var sb := UiKit.flat(PLAYER_BG if me else Color.TRANSPARENT, 3, 2 if me else 0, UiKit.INFO)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.y = ROW_H
	var h := HBoxContainer.new()
	p.add_child(h)
	var ink := UiKit.INFO if me else UiKit.TEXT
	h.add_child(_cell(str(int(r.get("rank", i + 1))), W_RANK, ink, 20, me))
	h.add_child(_cell(("YOU - " if me else "") + String(r["name"]), 0.0, ink, 20, me))
	if show_arch:
		h.add_child(_cell(CombineBoard.arch_text(r), W_ARCH, UiKit.MUTED, 16))
	var per: Dictionary = r["per_station"]
	for s in columns:
		var has := per.has(s) or per.has(String(s))
		var v: float = float(per.get(s, per.get(String(s), 0.0)))
		h.add_child(_cell(str(roundi(v)) if has else "--", W_STATION, UiKit.TEXT if has else Color(UiKit.MUTED, 0.6)))
	h.add_child(_cell(str(roundi(float(r["overall"]))) if not per.is_empty() else "--", W_OVR, ink, 20, true))
	h.add_child(_cell(UiKit.ordinal(roundi(float(r["percentile"]))), W_PCT, UiKit.MUTED))
	var rd := int(r["draft_round"])
	var proj := HBoxContainer.new()
	proj.custom_minimum_size = Vector2(W_PROJ, 0)
	proj.add_theme_constant_override("separation", 8)
	var pl := UiKit.label(proj_text(r), 20, _round_color(rd, me))
	if me:
		pl.add_theme_font_override("font", UiKit.font_bold)
	proj.add_child(pl)
	h.add_child(proj)
	if me:
		player_row = p
		proj_label = pl
		proj_delta = UiKit.label("", 18, UiKit.GOOD)
		proj_delta.add_theme_font_override("font", UiKit.font_bold)
		proj.add_child(proj_delta)
	return p


## A row's projection: the core's draft_range ("Rd 1-2") when it has one, else its draft round.
static func proj_text(r: Dictionary) -> String:
	var rng: Variant = r.get("draft_range")
	return CombineBoard.range_text(rng) if rng is Vector2i else CombineBoard.round_text(int(r["draft_round"]))


static func _round_color(rd: int, me: bool) -> Color:
	if me:
		return CombineBoard.ORANGE
	if rd == 1:
		return UiKit.GOOD
	return UiKit.TEXT if CombineBoard.is_drafted(rd) else UiKit.MUTED


func _apply() -> void:
	if proj_label == null:
		return
	var rd := round_to if anim_t >= FLIP_AT else round_from
	if rd == _round_shown:
		return
	var flipped := _round_shown != -999
	_round_shown = rd
	proj_label.text = proj_text(rows[player_index]) if rd == round_to else CombineBoard.round_text(rd)
	var d := CombineBoard.round_delta(round_from, round_to) if rd == round_to else 0
	proj_delta.text = CombineBoard.delta_text(d)
	proj_delta.add_theme_color_override("font_color", CombineBoard.delta_color(d))
	if flipped and is_inside_tree():
		Fx.pop(proj_label, 1.5, 0.4)
		Fx.flash(player_row, 0.5, 0.8)
