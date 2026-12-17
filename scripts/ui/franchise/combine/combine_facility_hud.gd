class_name CombineFacilityHud
extends CanvasLayer
## Combine 2.0 facility HUD (mockups 6a-6c). It owns:
## - the objective markers (CombineMarkers), the left checklist / drill steps (CombineChecklist), the approach card,
##   the RO briefing and the pause menu (Resume / Abort rep);
## - the range call-outs: banner, string line, toast, key prompt, crosshair and controls help.
## The station flow (CombineRangeSlice) drives it; nothing here knows the rules.

signal resume_pressed
signal abort_pressed

const HELP := "WASD move   Shift sprint   Mouse look   RMB aim   LMB fire   Q shoulder   E interact   Tab track   Esc pause"

var markers: CombineMarkers
var checklist: CombineChecklist
var approach: CombineApproachCard
var briefing: CombineApproachCard.Briefing
var pause_menu: PanelContainer
var pause_dim: ColorRect
var pause_cost: Label
var abort_button: Button
var banner_label: Label
var string_label: Label
var toast_label: Label
var prompt: HBoxContainer
var crosshair: CombineCrosshair
## The controls line at the bottom left (stations without a rifle set their own).
var help_label: Label
## The Weapons Lab widgets (active reload, group reveal, breath / sway).
var lab: CombineLabHud
var _toast_t := 0.0


func _init() -> void:
	name = "Hud"
	markers = CombineMarkers.new()
	add_child(markers)
	checklist = CombineChecklist.new()
	add_child(checklist)
	banner_label = _label(44, Color(1.0, 0.18, 0.12))
	_centered(banner_label, 60, 60)
	string_label = _label(20, Color(0.85, 0.9, 1.0))
	_centered(string_label, 120, 30)
	toast_label = _label(20, Color(1, 0.9, 0.6))
	_centered(toast_label, 160, 30)
	briefing = CombineApproachCard.Briefing.new()
	add_child(briefing)
	briefing.visible = false
	approach = CombineApproachCard.new()
	add_child(approach)
	approach.visible = false
	prompt = CombineHudKit.prompt("E", "", CombineHudKit.AMBER, 20)
	add_child(prompt)
	prompt.visible = false
	var help := _label(14, Color(1, 1, 1, 0.7))
	help_label = help
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.offset_left = 16
	help.offset_top = -30
	help.text = HELP
	crosshair = CombineCrosshair.new()
	add_child(crosshair)
	lab = CombineLabHud.new()
	add_child(lab)
	_build_pause()


func _label(size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


static func _centered(l: Label, top: float, height: float) -> void:
	l.set_anchors_preset(Control.PRESET_TOP_WIDE)
	l.offset_top = top
	l.offset_bottom = top + height
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_pause() -> void:
	pause_dim = ColorRect.new()
	pause_dim.name = "PauseDim"
	pause_dim.color = Color(0, 0, 0, 0.55)
	pause_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_dim.visible = false
	add_child(pause_dim)
	pause_menu = PanelContainer.new()
	pause_menu.name = "PauseMenu"
	pause_menu.theme = UiKit.theme()
	pause_menu.add_theme_stylebox_override("panel", CombineHudKit.card_style(Color(1, 1, 1, 0.14), 22))
	pause_menu.custom_minimum_size = Vector2(380, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pause_menu.add_child(v)
	v.add_child(UiKit.display("PAUSED", 24, Color.WHITE, true))
	var resume := UiKit.button("Resume", func() -> void: resume_pressed.emit(), 18)
	resume.name = "Resume"
	v.add_child(resume)
	abort_button = UiKit.button("Abort rep", func() -> void: abort_pressed.emit(), 18)
	abort_button.name = "Abort"
	v.add_child(abort_button)
	pause_cost = UiKit.label("", 13, UiKit.MUTED)
	pause_cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pause_cost.custom_minimum_size = Vector2(336, 0)
	v.add_child(pause_cost)
	add_child(pause_menu)
	pause_menu.visible = false


## Opens the pause menu; `cost` says what aborting costs ("free" before range hot, the try after).
func show_pause(on: bool, cost := "") -> void:
	pause_menu.visible = on
	pause_dim.visible = on
	pause_cost.text = cost
	if on:
		pause_menu.reset_size()
		_center(pause_menu)


func is_paused() -> bool:
	return pause_menu.visible


func banner(text: String, color: Color) -> void:
	banner_label.text = text
	banner_label.add_theme_color_override("font_color", color)


func toast(text: String, secs := 3.5) -> void:
	toast_label.text = text
	_toast_t = secs


func toast_text() -> String:
	return toast_label.text


## The key prompt at the bottom centre ("E  Pick up rifle"); "" hides it. A leading "Hold E " / "E " is the key cap.
func set_prompt(text: String) -> void:
	prompt.visible = text != ""
	if text == "":
		return
	var key := ""
	var rest := text
	for k in ["Hold E", "E", "P", "Tab"]:
		if text.begins_with(k + "  "):
			key = k
			rest = text.substr(k.length() + 2)
			break
	(prompt.get_child(0).get_child(0) as Label).text = key
	prompt.get_child(0).visible = key != ""
	(prompt.get_node("Text") as Label).text = rest
	prompt.reset_size()
	var view := _view()
	prompt.position = Vector2((view.x - prompt.size.x) * 0.5, view.y - 150)


func prompt_text() -> String:
	if not prompt.visible:
		return ""
	var key := (prompt.get_child(0).get_child(0) as Label).text
	var rest := (prompt.get_node("Text") as Label).text
	return rest if key == "" else "%s  %s" % [key, rest]


func show_approach(data: Dictionary, hold := 0.0) -> void:
	if data.is_empty():
		approach.visible = false
		return
	if not approach.visible or approach.data != data:
		approach.show_card(data)
	approach.hold = hold
	approach.visible = true
	approach.reset_size()
	var view := _view()
	approach.position = Vector2((view.x - approach.size.x) * 0.5, view.y - approach.size.y - 120)


func show_briefing(who: String, text: String) -> void:
	briefing.brief(who, text)
	briefing.reset_size()
	briefing.position = Vector2((_view().x - briefing.size.x) * 0.5, 24)


func tick(delta: float) -> void:
	lab.tick(delta)
	_toast_t -= delta
	if _toast_t <= 0.0:
		toast_label.text = ""


func _center(c: Control) -> void:
	c.reset_size()
	c.position = (_view() - c.size) * 0.5


func _view() -> Vector2:
	var vp := get_viewport()
	return vp.get_visible_rect().size if vp != null else Vector2(1600, 900)
