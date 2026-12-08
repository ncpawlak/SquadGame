class_name HubTeam
extends RefCounted
## HubTeam: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## The Team tab is a custom layout (see _tab_view): the Roster / Lineup pane, live cards, a
## coming-soon strip. No tile sections.
func _team_sections() -> Array:
	return []


## Top of the Team tab: one big pane whose sub-tabs switch between the full Roster and Lineup screens.
func _team_top() -> Control:
	hub._team_box = VBoxContainer.new()
	hub._team_box.name = "TeamPane"
	hub._team_box.add_theme_constant_override("separation", 4)
	_fill_team_box()
	return hub._team_box


func _pick_team_view(i: int) -> void:
	hub.team_view = i
	_fill_team_box()


## Sub-tab badges: "!" on Roster when it isn't legal to play, on Lineup when a starter is hurt,
## on Green Team when it breaks a Week 1 rule or a prospect wants out.
func _team_badges(team: Team) -> Array:
	var green_alert := GreenTeam.user_error(team) != "" or team.green_team.any(func(x: Soldier): return x.trade_request)
	return ["!" if not hub._roster_status(team).is_empty() else "",
		"!" if team.starters().any(func(x: Soldier): return x.is_injured()) else "",
		"!" if green_alert else ""]


## `keep`: an in-place refresh (sort, swap, scheme change) - keep the pane's scroll and focus.
func _fill_team_box(keep := false) -> void:
	var scroll_pos := 0
	var focus_index := -1
	if keep:
		if hub._scroll and is_instance_valid(hub._scroll):
			scroll_pos = hub._scroll.scroll_vertical
		focus_index = hub.app.focusables(hub._team_box).find(hub.get_viewport().gui_get_focus_owner())
	for c in hub._team_box.get_children():
		hub._team_box.remove_child(c)
		c.queue_free()
	var team := hub.season.user_team()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(hub._subtab_bar(hub.TEAM_VIEWS, hub.team_view, _team_badges(team), _pick_team_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _team_pane_info(team), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.custom_minimum_size.x = 640
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	hub._team_box.add_child(head)
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	sb.border_width_top = 3
	sb.border_color = UiKit.ACCENT
	sb.set_content_margin_all(12)
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hub._team_box.add_child(frame)
	var sc := ScrollContainer.new()
	sc.name = "TeamPaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(sc)
	hub._scroll = sc
	var body: Control
	match hub.team_view:
		1: body = hub.pages.lineup()
		2: body = hub.pages.green_team()
		3: body = hub.pages.team_stats()
		_: body = hub.pages.roster()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(hub._pad_scroll_body(body))
	if keep and hub._scroll and is_instance_valid(hub._scroll):
		_restore_pane(hub._scroll, scroll_pos, focus_index, hub._team_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)
		sc.follow_focus = true


func _restore_pane(sc: ScrollContainer, pos: int, focus_index: int, box: Control) -> void:
	for i in 2:
		await hub.get_tree().process_frame
		if not is_instance_valid(sc):
			return
		sc.scroll_vertical = pos
	if not is_instance_valid(box):
		return
	var list: Array[Control] = hub.app.focusables(box)
	if not hub.app.mouse_mode and focus_index >= 0 and focus_index < list.size():
		list[focus_index].grab_focus()
	sc.scroll_vertical = pos
	sc.follow_focus = true


func _team_pane_info(team: Team) -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	if hub.team_view == 1:
		return "[color=#8b97ab]SCHEME[/color] %s%s[color=#8b97ab]TEAM OVR[/color] [color=%s]%d[/color]" % [
			team.scheme.display_name, dot, UiKit.hex(UiKit.ovr_color(team.team_ovr())), team.team_ovr()]
	var group: Array[Soldier] = team.green_team if hub.team_view == 2 else team.roster
	var age := 0.0
	for s in group:
		age += s.age
	var n := team.roster_count()
	var g := team.green_team.size()
	var covers := team.covers().size()
	return "[color=#8b97ab]ROSTER[/color] [color=%s]%d/%d[/color]%s%s[color=#8b97ab]GREEN[/color] [color=%s]%d/%d[/color]%s[color=#8b97ab]AVG AGE[/color] %.1f%s[color=#8b97ab]PAYROLL[/color] %s" % [
		"#ef4444" if n > Team.ROSTER_SIZE else "white", n, Team.ROSTER_SIZE, " [color=#8b97ab]+%d INJ REPL[/color]" % covers if covers > 0 else "", dot,
		"#ef4444" if g > Team.GREEN_SIZE else "white", g, Team.GREEN_SIZE, dot, age / maxi(1, group.size()), dot,
		Contracts.money(Contracts.payroll(team, hub.season.cap_year()))]


func _stat_card(title: String, big: String, caption: String, detail: String, accent: Color, cb: Callable, alert := "") -> Button:
	# Every card wears the team trim; colour only means something on the alert chip.
	var chip_color := UiKit.GOLD
	accent = UiKit.MUTED if accent == UiKit.MUTED else UiKit.TRIM
	var b := UiKit.tile(title, "", Vector2(0, 146), accent, cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot := HBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_left = 18
	foot.offset_right = -18
	foot.offset_top = -96
	foot.offset_bottom = -12
	foot.add_theme_constant_override("separation", 10)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(foot)
	var d := UiKit.rich(detail, 14)
	d.add_theme_color_override("default_color", UiKit.MUTED)
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.size_flags_vertical = Control.SIZE_SHRINK_END
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(d)
	var num := VBoxContainer.new()
	num.add_theme_constant_override("separation", -6)
	num.size_flags_vertical = Control.SIZE_SHRINK_END
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl := UiKit.display(big, 48, accent.lightened(0.15), true)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if big.is_valid_int():
		Fx.count_memo(bl, "card:" + title, int(big))
	num.add_child(bl)
	var cl := UiKit.label(caption, 12, UiKit.MUTED)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num.add_child(cl)
	foot.add_child(num)
	if alert != "":
		var chip := PanelContainer.new()
		var cs := UiKit.flat(chip_color, 4)
		cs.content_margin_left = 10
		cs.content_margin_right = 10
		cs.content_margin_top = 2
		cs.content_margin_bottom = 2
		cs.skew = Vector2(UiKit.SKEW, 0)
		chip.add_theme_stylebox_override("panel", cs)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(UiKit.display(alert, 14, Color(0.03, 0.04, 0.08), true))
		chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		chip.offset_right = -14
		chip.offset_top = 16
		b.add_child(chip)
		UiKit.pulse(chip)
	return b
