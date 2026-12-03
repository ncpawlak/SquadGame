class_name LoadingScreen
extends Control
## Full-screen loading screen for blocking work (week sims, new season, new franchise, loading a
## save): the user's team colours and logo, a title, a progress bar and a line saying what is
## being worked on. Opaque and input-blocking; callers hide what's behind it so focus can't wander.
##
##   var ls := LoadingScreen.make(team, "WEEK 5")
##   add_child(ls)
##   await ls.step("Playing ARL vs BOS", 3, 9)

var _title: Label
var _reason: Label
var _count: Label
var _bar: ProgressBar
var _t0 := Time.get_ticks_msec()
## Matches the caller has played behind this screen (it counts them; used for the finished-in line).
var matches_played := 0


## `team` sets the colours and logo (null = neutral gold); `abbrev` picks a logo when the team
## isn't loaded yet (loading a save).
static func make(team: Team, title: String, abbrev := "") -> LoadingScreen:
	var ls := LoadingScreen.new()
	ls._build(team, title, abbrev)
	return ls


func _build(team: Team, title: String, abbrev: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var accent := UiKit.accent_of(team) if team else UiKit.GOLD
	var banner := UiKit.banner_of(team) if team else UiKit.PANEL_HI
	var bg := UiKit.backdrop(banner.darkened(0.35), UiKit.BG, true, accent)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)

	var logo: Control = null
	if team:
		logo = UiKit.logo_disc(team, 220)
	elif abbrev != "" and UiKit.logo_tex(abbrev) != null:
		logo = _abbrev_disc(abbrev, 220, accent)
	if logo:
		v.add_child(logo)
		UiKit.pulse(logo, 0.75, 1.6)

	_title = UiKit.display(title.to_upper(), 44, Color.WHITE, true)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_title)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(560, 22)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.add_theme_stylebox_override("background", UiKit.flat(Color(0, 0, 0, 0.5), 6, 1, Color(accent, 0.4)))
	_bar.add_theme_stylebox_override("fill", UiKit.flat(accent, 6))
	v.add_child(_bar)

	var line := HBoxContainer.new()
	line.custom_minimum_size.x = 560
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(line)
	_reason = UiKit.label("", 18, UiKit.TEXT)
	_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reason.clip_text = true
	line.add_child(_reason)
	_count = UiKit.label("", 16, UiKit.MUTED)
	line.add_child(_count)


func _abbrev_disc(abbrev: String, size: int, accent: Color) -> Control:
	var p := PanelContainer.new()
	var sb := UiKit.flat(Color(0.02, 0.03, 0.06, 0.85), size, maxi(2, size / 50), accent)
	var inner := int(size * 0.76)
	sb.set_content_margin_all((size - inner) / 2.0)
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r := TextureRect.new()
	r.texture = UiKit.logo_tex(abbrev)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(inner, inner)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(r)
	return p


## Seconds since this screen was made.
func elapsed() -> float:
	return float(Time.get_ticks_msec() - _t0) / 1000.0


static func _fmt(secs: float) -> String:
	var s := int(round(secs))
	return "%d:%02d" % [s / 60, s % 60] if s >= 60 else "%d s" % s


## What was done and how long it took, for a toast: "Simmed 24 matches in 31 s (1.3 s a match)".
func summary() -> String:
	var el := elapsed()
	if matches_played <= 0:
		return "Done in %s" % _fmt(el)
	return "Simmed %d match%s in %s (%.1f s a match)" % [matches_played, "" if matches_played == 1 else "es", _fmt(el), el / float(matches_played)]


## Show what's being worked on and how far along (`done` of `total` finished), then wait two
## frames so it draws before the caller's next blocking chunk.
func step(reason: String, done: float, total: float) -> void:
	_reason.text = reason
	_bar.max_value = maxf(total, 0.001)
	_bar.value = done
	var frac := clampf(done / _bar.max_value, 0.0, 1.0)
	var line := "%d%%" % roundi(100.0 * frac)
	# elapsed time, and once there is enough progress to extrapolate from, how long is left
	var el := elapsed()
	if el >= 2.0:
		line += "   %s" % _fmt(el)
		if frac >= 0.05 and frac < 0.98:
			line += "   ~%s left" % _fmt(el * (1.0 - frac) / frac)
	_count.text = line
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
