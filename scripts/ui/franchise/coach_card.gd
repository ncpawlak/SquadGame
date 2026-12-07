class_name CoachCard
extends PanelContainer
## Career mode: the coach's card. A short quote in his own words (see CoachVoice), shown between games and on the
## post-game screen. `CoachCard.make(line)` builds it; the match flow passes `CoachVoice.sub_message(...)`.

const ACCENT := Color("#f59e0b")


## A coach card for `line`. `title` is the small caption (default "COACH"), `width` the card width (0 = fill).
static func make(line: String, title := "COACH", width := 0, accent := ACCENT) -> CoachCard:
	var c := CoachCard.new()
	c.name = "CoachCard"
	if width > 0:
		c.custom_minimum_size.x = width
	else:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL_HI, 8, 1, Color(accent, 0.6)))
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	c.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	m.add_child(v)
	v.add_child(UiKit.label(title, 12, accent))
	var q := UiKit.label("\"%s\"" % line, 17, UiKit.TEXT)
	q.name = "Quote"
	q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(q)
	return c
