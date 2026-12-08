class_name HubHeader
extends RefCounted
## HubHeader: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## Broadcast banner: team-colour backdrop with an accent stripe, logo, big team name and a
## score-bug chip (season + phase). Advancing lives on Home (Play / Sim To) and the Space key.
func _build_header() -> void:
	for c in hub._header.get_children():
		c.queue_free()
	var team := hub.season.user_team()
	hub._header.add_child(UiKit.backdrop(UiKit.TEAM_DARK, Color(UiKit.PANEL, 0.7), true, UiKit.ACCENT))
	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 28)
	mc.add_theme_constant_override("margin_right", 34)
	mc.add_theme_constant_override("margin_top", 6)
	mc.add_theme_constant_override("margin_bottom", 8)
	hub._header.add_child(mc)
	if hub.season.player_mode:
		mc.add_child(hub.player_ui.header_row(_score_bug()))
		return
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 20)
	mc.add_child(hb)

	hb.add_child(UiKit.logo_disc(team, 64))

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_child(info)
	info.add_child(UiKit.display(team.name.to_upper(), 36, Color.WHITE, true))
	var rank := _rank_of(team)
	var where := "%s in %s" % [UiKit.ordinal(rank), Season.DIVISION_NAME]
	if hub.season.has_divisions():
		var div := hub.season.division_of(team)
		var drank := 0
		var drows: Array = hub.season.division_standings(div)
		for i in drows.size():
			if (drows[i] as StandingRow).team == team:
				drank = i + 1
		where = "%s in the %s   ·   %s in the league" % [UiKit.ordinal(drank), div, UiKit.ordinal(rank)]
	info.add_child(UiKit.label("%s   ·   %s" % [
		hub.season.record_text(team), where], 15, Color(1, 1, 1, 0.72)))
	hb.add_child(_ovr_dial(team.team_ovr(), "Team OVR"))
	hb.add_child(UiKit.market_meters(team, 13, 110))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(gap)
	hb.add_child(_score_bug())


## The overall as a ring dial with the number inside (no caption; the tooltip names it).
func _ovr_dial(ovr: int, tip: String, diameter := 60) -> Control:
	var dial := RingGauge.new(float(ovr), 100.0, UiKit.ovr_color(ovr), str(ovr), diameter, 6.0)
	dial.tooltip_text = tip
	dial.mouse_filter = Control.MOUSE_FILTER_STOP
	dial.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return dial


## "2026 | WEEK 3 of 12" status read-out: plain text with an accent rule, deliberately not button-shaped.
func _score_bug() -> Control:
	var bug := HBoxContainer.new()
	bug.add_theme_constant_override("separation", 0)
	bug.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge := FrontEnd.league_emblem(46)
	badge.custom_minimum_size.x = 52
	bug.add_child(badge)
	# Plain text, no plate or border: a status read-out, so it cannot be mistaken for a button.
	var gap := Control.new()
	gap.custom_minimum_size.x = 14
	bug.add_child(gap)
	var yr := UiKit.display("%d" % hub.season.year, 22, Color(1, 1, 1, 0.7))
	yr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bug.add_child(yr)
	var rule := ColorRect.new()
	rule.color = Color(UiKit.ACCENT, 0.85)
	rule.custom_minimum_size = Vector2(2, 26)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule_wrap := MarginContainer.new()
	rule_wrap.add_theme_constant_override("margin_left", 14)
	rule_wrap.add_theme_constant_override("margin_right", 14)
	rule_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_wrap.add_child(rule)
	bug.add_child(rule_wrap)
	var ph := UiKit.display(_phase_text(), 22, Color.WHITE)
	ph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bug.add_child(ph)
	return bug


func _build_tabs() -> void:
	for c in hub._tab_bar.get_children():
		c.queue_free()
	var tsb := UiKit.flat(Color(0, 0, 0, 0.4), 0)
	tsb.border_width_bottom = 2
	tsb.border_color = Color(UiKit.ACCENT, 0.55)
	tsb.content_margin_top = 2
	tsb.content_margin_bottom = 2
	hub._tab_wrap.add_theme_stylebox_override("panel", tsb)
	hub._tab_bar.add_child(_key_hint(["LB", "Q"]))
	for i: int in hub.visible_tabs():
		var b := Button.new()
		b.text = hub.tab_label(i).to_upper()
		b.custom_minimum_size = Vector2(150, 40)
		UiKit.style_tab(b, i == hub.tab_index, 22)
		b.focus_mode = Control.FOCUS_NONE
		var idx := i
		b.pressed.connect(func(): hub.select_tab(idx))
		hub._tab_bar.add_child(b)
		if i == hub.tab_index:
			if hub._tab_popped != hub.tab_index:
				Fx.pop(b, 1.05, 0.2)
			hub._tab_popped = hub.tab_index
	hub._tab_bar.add_child(_key_hint(["RB", "E"]))
	var help := Button.new()
	help.text = "?"
	help.custom_minimum_size = Vector2(36, 34)
	UiKit.style_ghost(help, Color.TRANSPARENT, 20)
	help.focus_mode = Control.FOCUS_NONE
	help.tooltip_text = "Help (F1)"
	help.pressed.connect(hub.open_help)
	hub._tab_bar.add_child(help)


## Small keycaps showing which buttons switch tabs (the Q glyph is unreadable as plain 13 px text).
func _key_hint(keys: Array) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for k in keys:
		hb.add_child(FrontEnd.keycap(String(k)))
	return hb


func _phase_text() -> String:
	if hub.season.preseason_camp:
		return "PRESEASON - TRAINING CAMP"
	match hub.season.phase:
		Season.PHASE_OFFSEASON:
			match hub.season.offseason_stage:
				Season.OFF_RESIGN:
					return "OFFSEASON - RE-SIGN"
				Season.OFF_FREE_AGENCY:
					return "OFFSEASON - FREE AGENCY"
				Season.OFF_DRAFT:
					return "OFFSEASON - DRAFT"
				Season.OFF_REVIEW:
					return "OFFSEASON - ROSTER REVIEW"
				Season.OFF_CAMP:
					return "OFFSEASON - TRAINING CAMP"
			return "OFFSEASON - PRESEASON"
		Season.PHASE_PLAYOFFS:
			return "PLAYOFFS - %s" % hub.season.week_label(hub.season.week).to_upper()
	if hub.season.is_bye(hub.season.user_team(), hub.season.week):
		return "WEEK %d of %d - BYE" % [hub.season.week, hub.season.regular_weeks]
	return "WEEK %d of %d" % [hub.season.week, hub.season.regular_weeks]


func _advance_text() -> String:
	if hub.season.phase == Season.PHASE_OFFSEASON and hub.season.player_mode:
		return "START %d SEASON  >>" % (hub.season.year + 1)
	if hub.season.phase == Season.PHASE_OFFSEASON:
		match hub.season.offseason_stage:
			Season.OFF_RESIGN:
				return "FREE AGENCY  >>"
			Season.OFF_FREE_AGENCY:
				return "FA DAY %d of %d  >>" % [hub.season.fa_day, Season.FA_DAYS]
			Season.OFF_DRAFT:
				return "%d DRAFT  >>" % hub.season.year if not hub.season.draft.is_complete() else "ROSTER REVIEW  >>"
			Season.OFF_REVIEW:
				return "TRAINING CAMP  >>"
		return "START %d SEASON  >>" % (hub.season.year + 1)
	if hub.season.preseason_camp:
		return "START %d SEASON  >>" % hub.season.year
	var m := hub.season.next_match_for(hub.season.user_team())
	if m and m.week == hub.season.week:
		return "PLAY %s  >>" % hub.season.week_label(hub.season.week).to_upper()
	return "SIM %s  >>" % hub.season.week_label(hub.season.week).to_upper()


func _rank_of(team: Team) -> int:
	for row in hub.season.standings():
		if row.team == team:
			return row.rank
	return 0
