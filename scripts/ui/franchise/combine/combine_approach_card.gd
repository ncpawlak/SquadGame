class_name CombineApproachCard
extends PanelContainer
## Combine 2.0 approach card (mockup 6b): shown near a station's entry. The station's number and name, a COMPLETED
## badge once a scored try is spent, its tasks, a table of the tries so far (one score per task, the best starred) and
## the way in: "E Enter - uses try n of 3" and "P Practice (unscored)"; with no tries left only practice.
##   card.show_card(objectives.approach(&"range")); card.hold = 0.4   # 0..1 progress bar (unused: P is practice)

const WIDTH := 460.0

var data := {}
## Plain-text table rows for tests: "Try 1  80  71  64  72 *".
var table_texts: Array[String] = []
var hold := 0.0:
	set(v):
		hold = clampf(v, 0.0, 1.0)
		if _hold_bar != null:
			_hold_bar.value = hold * 100.0
			_hold_bar.visible = hold > 0.0
var title_label: Label
var badge_label: Label
var enter_prompt: Control
var practice_prompt: Control
var _box: VBoxContainer
var _hold_bar: ProgressBar


func _init() -> void:
	name = "ApproachCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, 0)
	add_theme_stylebox_override("panel", CombineHudKit.card_style(Color(1, 1, 1, 0.12), 18))
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)


func show_card(d: Dictionary) -> void:
	data = d
	table_texts = []
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var num := CombineChecklist.Badge.new()
	num.text = d.get("badge", "")
	num.state = "tracked"
	head.add_child(num)
	title_label = UiKit.display(String(d.get("name", "")).to_upper(), 20, Color.WHITE, true)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_label)
	badge_label = UiKit.label(" COMPLETED ", 11, Color.WHITE)
	badge_label.add_theme_stylebox_override("normal", UiKit.flat(UiKit.GOOD.darkened(0.15), 3))
	badge_label.visible = d.get("completed", false)
	badge_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(badge_label)
	_box.add_child(head)
	_box.add_child(UiKit.label(d.get("sub", ""), 12, UiKit.MUTED))
	_table(d)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.08)
	line.custom_minimum_size = Vector2(0, 1)
	_box.add_child(line)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	var practice_only: bool = d.get("practice_only", false)
	practice_prompt = CombineHudKit.prompt("E" if practice_only else "P", "Practice (unscored)",
		Color(0.85, 0.88, 0.92), 14)
	foot.add_child(practice_prompt)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	enter_prompt = null
	if not practice_only:
		var used := Combine.TRIES - int(d.get("tries_left", 0))
		enter_prompt = CombineHudKit.prompt("E", "Enter  —  uses try %d of %d" % [used + 1, Combine.TRIES],
			CombineHudKit.AMBER, 15)
		foot.add_child(enter_prompt)
	else:
		foot.add_child(UiKit.label("No tries left", 13, UiKit.MUTED))
	_box.add_child(foot)
	_hold_bar = ProgressBar.new()
	_hold_bar.show_percentage = false
	_hold_bar.custom_minimum_size = Vector2(0, 4)
	_hold_bar.add_theme_stylebox_override("fill", UiKit.flat(CombineHudKit.AMBER, 2))
	_hold_bar.add_theme_stylebox_override("background", UiKit.flat(Color(1, 1, 1, 0.1), 2))
	_box.add_child(_hold_bar)
	hold = hold


func _table(d: Dictionary) -> void:
	var tasks: Array = d.get("tasks", [])
	var grid := GridContainer.new()
	grid.columns = tasks.size() + 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	var heads: Array = ["RUN"]
	for t in tasks:
		heads.append(_short(String(t)))
	heads.append("SCORE")
	for h in heads:
		grid.add_child(_cell(h, 11, UiKit.MUTED))
	var runs: Array = d.get("runs", [])
	var best_i := -1
	var best_v := -1.0
	for i in runs.size():
		if runs[i]["state"] == "done" and float(runs[i]["mean"]) > best_v:
			best_v = float(runs[i]["mean"])
			best_i = i
	for i in runs.size():
		var r: Dictionary = runs[i]
		var st: String = r["state"]
		var is_best := i == best_i
		var color := UiKit.GOOD if is_best else (Color.WHITE if st == "done" else UiKit.MUTED)
		var cells: Array = ["Try %d" % int(r["rep"])]
		for s in r["scores"]:
			cells.append("—" if float(s) < 0.0 else "%d" % roundi(float(s)))
		match st:
			"done":
				cells.append("%d%s" % [roundi(float(r["mean"])), "  ★" if is_best else ""])
			"forfeit":
				cells.append("forfeit")
			"live":
				cells.append("live")
			_:
				cells.append("open")
		for c in cells:
			grid.add_child(_cell(c, 14, color))
		table_texts.append(" ".join(cells))
	_box.add_child(grid)


static func _short(label: String) -> String:
	var l := label.to_lower()
	for k in [["short", "10 m"], ["med", "25 m"], ["long", "50 m"]]:
		if l.begins_with(k[0]):
			return k[1]
	return label.to_upper()


static func _cell(t: String, size: int, color: Color) -> Label:
	return UiKit.label(t, size, color)


## The RO / coach briefing (mockup 6c): what to do, dismissed with E or by moving.
class Briefing extends PanelContainer:
	var title_label: Label
	var body_label: Label

	func _init() -> void:
		name = "Briefing"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(520, 0)
		add_theme_stylebox_override("panel", CombineHudKit.card_style(CombineHudKit.AMBER.darkened(0.2), 16))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		add_child(v)
		title_label = UiKit.label("", 13, CombineHudKit.AMBER)
		v.add_child(title_label)
		body_label = UiKit.label("", 15, Color.WHITE)
		body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_label.custom_minimum_size = Vector2(488, 0)
		v.add_child(body_label)
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_END
		h.add_child(CombineHudKit.prompt("E", "got it  (hides when you move)", UiKit.MUTED, 12))
		v.add_child(h)

	func brief(who: String, text: String) -> void:
		title_label.text = who.to_upper()
		body_label.text = text
		visible = true
