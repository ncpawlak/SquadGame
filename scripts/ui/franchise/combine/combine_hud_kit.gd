class_name CombineHudKit
extends RefCounted
## Shared look of the Combine 2.0 facility HUD (mockups 6a-6c): dark translucent cards, amber accents, key caps.

const AMBER := Color("#f5a524")
const CARD_BG := Color(0.06, 0.08, 0.12, 0.92)


## A small outlined key cap ("E", "Tab", "Hold E").
static func key_cap(key: String, color := Color(0.9, 0.92, 0.95)) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Key"
	var sb := UiKit.flat(Color(0, 0, 0, 0.35), 3, 1, color)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(UiKit.label(key, 12, color))
	return p


## A key cap followed by its action: "[E] Pick up rifle".
static func prompt(key: String, text: String, color := Color.WHITE, size := 16) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "Prompt"
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 6)
	h.add_child(key_cap(key, color))
	var l := UiKit.label(text, size, color)
	l.name = "Text"
	h.add_child(l)
	return h


## The card style: dark, rounded, a thin border (amber for the RO / coach card).
static func card_style(border := Color(1, 1, 1, 0.1), margin := 16) -> StyleBoxFlat:
	var sb := UiKit.flat(CARD_BG, 10, 1, border)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin - 4
	sb.content_margin_bottom = margin - 4
	return sb
