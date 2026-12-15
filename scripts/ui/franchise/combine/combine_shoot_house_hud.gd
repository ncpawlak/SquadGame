class_name CombineShootHouseHud
extends Control
## The Shoot House's own HUD over the facility HUD (mockups shoot house 1-4): the room timer card (top right; R4 adds the
## alarm line, baseline vs live and a retention bar), the instructor's radio card with the LIT colour chip, chevrons at
## the screen edge for targets he can't see, the pop text (HIT / WRONG COLOUR / NO-SHOOT) and the strobe and hit
## flashes. The slice feeds it plain values; nothing here knows the drill.

const RED := Color(1.0, 0.3, 0.25)
const GREEN := Color(0.35, 0.95, 0.45)
const CHEVRONS := 6
const EDGE := 46.0

var timer_card: PanelContainer
var timer_title: Label
var timer_big: Label
var timer_rows: Array[Label] = []
var retention_bar: ProgressBar
var radio_card: PanelContainer
var radio_text: Label
var lit_chip: PanelContainer
var lit_label: Label
var pop_label: Label
var strobe_rect: ColorRect
var hit_rect: ColorRect
var chevrons: Array[Label] = []
var _pop_t := 0.0
var _hit_t := 0.0


func _init() -> void:
	name = "ShootHouseHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	strobe_rect = _rect(Color(1, 1, 1, 0))
	hit_rect = _rect(Color(0.8, 0.05, 0.02, 0))
	_build_timer()
	_build_radio()
	pop_label = UiKit.label("", 34, Color.WHITE)
	pop_label.add_theme_color_override("font_outline_color", Color.BLACK)
	pop_label.add_theme_constant_override("outline_size", 8)
	pop_label.set_anchors_preset(Control.PRESET_CENTER)
	pop_label.offset_left = -200
	pop_label.offset_right = 200
	pop_label.offset_top = 40
	pop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pop_label)
	for i in CHEVRONS:
		var c := UiKit.label("", 30, CombineHudKit.AMBER)
		c.add_theme_color_override("font_outline_color", Color.BLACK)
		c.add_theme_constant_override("outline_size", 6)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.visible = false
		add_child(c)
		chevrons.append(c)
	hide_room()


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _build_timer() -> void:
	timer_card = PanelContainer.new()
	timer_card.name = "TimerCard"
	timer_card.add_theme_stylebox_override("panel", CombineHudKit.card_style(CombineHudKit.AMBER, 14))
	timer_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	timer_card.offset_left = -270
	timer_card.offset_right = -20
	timer_card.offset_top = 20
	timer_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(timer_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	timer_card.add_child(v)
	timer_title = UiKit.label("", 13, CombineHudKit.AMBER)
	v.add_child(timer_title)
	timer_big = UiKit.label("", 40, Color.WHITE)
	v.add_child(timer_big)
	for i in 3:
		var l := UiKit.label("", 15, Color(0.85, 0.9, 1.0))
		v.add_child(l)
		timer_rows.append(l)
	retention_bar = ProgressBar.new()
	retention_bar.custom_minimum_size = Vector2(0, 10)
	retention_bar.show_percentage = false
	var fill := UiKit.flat(CombineHudKit.AMBER, 3, 0, Color.TRANSPARENT)
	retention_bar.add_theme_stylebox_override("fill", fill)
	retention_bar.add_theme_stylebox_override("background", UiKit.flat(Color(1, 1, 1, 0.12), 3, 0, Color.TRANSPARENT))
	retention_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(retention_bar)


func _build_radio() -> void:
	radio_card = PanelContainer.new()
	radio_card.name = "RadioCard"
	radio_card.add_theme_stylebox_override("panel", CombineHudKit.card_style(Color(1, 1, 1, 0.18), 12))
	radio_card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	radio_card.offset_left = -260
	radio_card.offset_right = 260
	radio_card.offset_top = 200
	radio_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(radio_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	radio_card.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	v.add_child(UiKit.label("INSTRUCTOR  ·  RADIO", 12, CombineHudKit.AMBER))
	radio_text = UiKit.label("", 17, Color.WHITE)
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(radio_text)
	lit_chip = PanelContainer.new()
	lit_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lit_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(lit_chip)
	lit_label = UiKit.label("", 18, Color.WHITE)
	lit_label.add_theme_color_override("font_outline_color", Color.BLACK)
	lit_label.add_theme_constant_override("outline_size", 4)
	lit_chip.add_child(lit_label)


## Timer card: `title` (amber), the big number and up to three rows; `retention` 0..1 shows the bar (< 0 hides it).
func show_room(title: String, big: String, rows: Array, retention := -1.0) -> void:
	timer_card.visible = true
	timer_title.text = title
	timer_big.text = big
	for i in timer_rows.size():
		timer_rows[i].text = String(rows[i]) if i < rows.size() else ""
		timer_rows[i].visible = i < rows.size()
	retention_bar.visible = retention >= 0.0
	retention_bar.value = clampf(retention, 0.0, 1.0) * 100.0


func hide_room() -> void:
	timer_card.visible = false
	show_radio("")
	set_strobe(0.0)
	for c in chevrons:
		c.visible = false


## The radio card (empty text hides it); `lit_name` / `lit_color` fill the LIT chip (empty name hides the chip).
func show_radio(text: String, lit_name := "", lit_color := Color.GRAY) -> void:
	radio_card.visible = text != ""
	radio_text.text = text
	lit_chip.visible = lit_name != ""
	lit_label.text = "  LIT: %s  " % lit_name
	lit_chip.add_theme_stylebox_override("panel", UiKit.flat(lit_color, 6, 2, Color.WHITE))


func pop_text(text: String, color: Color, secs := 0.8) -> void:
	pop_label.text = text
	pop_label.add_theme_color_override("font_color", color)
	_pop_t = secs


func set_strobe(alpha: float) -> void:
	strobe_rect.color.a = alpha


## A sim round hit him: a short red flash.
func hit_flash() -> void:
	_hit_t = 0.35


## Chevrons at the screen edge toward each world point he can't see (`points` in world space).
func update_chevrons(camera: Camera3D, points: Array) -> void:
	var n := 0
	if camera != null and camera.is_inside_tree():
		var vp := camera.get_viewport().get_visible_rect().size
		var mid := vp * 0.5
		for p: Vector3 in points:
			if n >= chevrons.size():
				break
			var behind := camera.is_position_behind(p)
			var s := camera.unproject_position(p)
			if not behind and Rect2(Vector2.ZERO, vp).grow(-EDGE).has_point(s):
				continue
			var dir := (s - mid) * (-1.0 if behind else 1.0)
			if dir.length() < 1.0:
				dir = Vector2(0, 1)
			var scale := minf((mid.x - EDGE) / maxf(absf(dir.x), 0.001), (mid.y - EDGE) / maxf(absf(dir.y), 0.001))
			var at := mid + dir * scale
			var c := chevrons[n]
			c.text = _arrow(dir)
			c.position = at - Vector2(12, 20)
			c.visible = true
			n += 1
	for i in range(n, chevrons.size()):
		chevrons[i].visible = false


static func _arrow(d: Vector2) -> String:
	if absf(d.x) > absf(d.y):
		return "▶" if d.x > 0 else "◀"
	return "▼" if d.y > 0 else "▲"


func visible_chevrons() -> int:
	return chevrons.filter(func(c: Label) -> bool: return c.visible).size()


func tick(delta: float) -> void:
	if _pop_t > 0.0:
		_pop_t -= delta
		pop_label.modulate.a = clampf(_pop_t / 0.3, 0.0, 1.0)
		if _pop_t <= 0.0:
			pop_label.text = ""
	if _hit_t > 0.0:
		_hit_t = maxf(_hit_t - delta, 0.0)
	hit_rect.color.a = 0.35 * _hit_t / 0.35
