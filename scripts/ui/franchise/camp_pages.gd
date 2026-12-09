class_name CampPages
extends RefCounted
## CampPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func _camp_refresh() -> void:
	if pages._camp_scroll_node != null and is_instance_valid(pages._camp_scroll_node):
		pages._camp_scroll = pages._camp_scroll_node.scroll_vertical
	pages.hub.replace("Training Camp", training_camp)


func _camp_text_btn(text: String, cb: Callable, size := 16) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", UiKit.ACCENT.lightened(0.3))
	b.add_theme_color_override("font_disabled_color", UiKit.MUTED.darkened(0.3))
	b.add_theme_font_override("font", UiKit.font_heavy)
	b.pressed.connect(cb)
	return b


## One focus-plan cell: the group rating with its ceiling beside it, a thin bar, and the gold fill when picked.
func _camp_group_cell(s: Season, so: Soldier, g: StringName, picked: bool, can_pick: bool) -> Control:
	var rating := so.group_rating(g)
	var maxed := Camp.is_maxed(so, g)
	var b := Button.new()
	b.name = "Focus_%s_%d" % [g, so.id]
	b.custom_minimum_size = Vector2(90, 54)
	UiKit.style_button(b, UiKit.ACCENT.darkened(0.6) if picked else Color.TRANSPARENT, UiKit.ACCENT if picked else UiKit.LINE, 4)
	b.disabled = maxed or not can_pick
	if picked:
		for state in ["disabled"]:
			b.add_theme_stylebox_override(state, UiKit.flat(UiKit.ACCENT.darkened(0.6), 4, 2, UiKit.ACCENT))
	else:
		b.add_theme_stylebox_override("disabled", UiKit.flat(Color.TRANSPARENT, 4))
	var v := pages._vbox(3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.offset_left = 8
	v.offset_right = -8
	var top := pages._row(3)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	var color := UiKit.MUTED.darkened(0.25) if maxed else UiKit.ovr_color(rating)
	var rl := UiKit.label(str(rating), 18, color)
	rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(rl)
	var sl := UiKit.label("MAX" if maxed else "/%d" % Camp.ceiling(so, g), 12, UiKit.MUTED.darkened(0.25) if maxed else UiKit.MUTED)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sl.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(sl)
	v.add_child(top)
	var bar := pages._row(0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var full := 66.0
	var lit := ColorRect.new()
	lit.color = UiKit.MUTED.darkened(0.4) if maxed else UiKit.ovr_color(rating)
	lit.custom_minimum_size = Vector2(maxf(1.0, full * rating / 99.0), 4)
	lit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(lit)
	var rest := ColorRect.new()
	rest.color = UiKit.LINE
	rest.custom_minimum_size = Vector2(maxf(0.0, full - lit.custom_minimum_size.x), 4)
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(rest)
	v.add_child(bar)
	b.add_child(v)
	b.tooltip_text = "%s: %d of %d" % [Stats.GROUP_LABELS[g], rating, Camp.ceiling(so, g)] if not maxed else "%s is maxed out" % Stats.GROUP_LABELS[g]
	b.pressed.connect(func():
		if picked:
			s.camp.clear_focus(so)
		else:
			var why := s.set_camp_focus(so, g)
			if why != "":
				pages.hub.app.toast(why)
		_camp_refresh())
	return b


func _camp_plan_row(s: Season, so: Soldier, can_pick: bool) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var planned: StringName = camp.focus.get(so.id, &"")
	var auto := camp.group_for(user, so)
	var card := UiKit.panel(UiKit.PANEL, 4)
	card.custom_minimum_size.y = 64
	var hb := pages._row(10)
	hb.name = "CampRow_%d" % so.id
	var por := Portrait.new(so, 46, user.color, user)
	por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(por)
	hb.add_child(pages._two_lines(so.display_name(), Color.WHITE, "%s  ·  age %d%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age,
		"  ·  REHAB" if so.is_injured() else ""], 210, 17))
	var ovr := so.best_ovr()
	var ol := pages._big_cell(str(ovr), UiKit.ovr_color(ovr), 60, 30)
	ol.add_theme_font_override("font", UiKit.font_heavy)
	hb.add_child(ol)
	hb.add_child(pages._pot_cell(so, 76, 26))
	for g in Stats.GROUP_ORDER:
		if Camp.DRILLS.has(g):
			hb.add_child(_camp_group_cell(s, so, g, planned == g, can_pick))
	if planned != &"":
		hb.add_child(pages._big_cell("★ " + Stats.GROUP_LABELS[planned], UiKit.ACCENT.lightened(0.35), 130, 16))
	elif auto != &"":
		hb.add_child(pages._big_cell("Auto: " + Stats.GROUP_LABELS[auto], UiKit.MUTED, 130, 15))
	else:
		hb.add_child(pages._big_cell("Capped", UiKit.BAD, 130, 15))
	var r := Camp.known_range(user, so) if auto != &"" else [0, 0]
	hb.add_child(pages._big_cell(("up to +%d" % r[1]) if auto != &"" else "-", UiKit.GOOD if auto != &"" else UiKit.MUTED, 100, 16))
	card.add_child(hb)
	return card


func _camp_heading(text: String, width: int) -> Control:
	var l := UiKit.label(text, 13, UiKit.MUTED)
	l.custom_minimum_size.x = width
	return l


func _camp_tab_button(text: String, key: StringName, active: bool, tail := "", locked := false) -> Control:
	var b := Button.new()
	b.name = "CampTab_%s" % key
	b.flat = true
	b.text = text + tail
	b.disabled = locked
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_font_override("font", UiKit.font_heavy)
	b.add_theme_color_override("font_color", Color.WHITE if active else UiKit.MUTED)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", UiKit.MUTED.darkened(0.3))
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var f := UiKit.flat(UiKit.PANEL_HI if active else Color.TRANSPARENT, 4)
		f.content_margin_left = 22
		f.content_margin_right = 22
		f.content_margin_top = 8
		f.content_margin_bottom = 8
		if active:
			f.border_width_bottom = 3
			f.border_color = UiKit.ACCENT
		b.add_theme_stylebox_override(state, f)
	b.pressed.connect(func():
		pages._camp_tab = key
		pages._camp_scroll = 0
		_camp_refresh())
	return b


func _camp_chip(text: String, accent := Color.WHITE) -> Control:
	var chip := UiKit.panel(UiKit.PANEL, 4)
	chip.get_theme_stylebox("panel").set_content_margin_all(7)
	var l := UiKit.label(text, 14, accent)
	chip.add_child(l)
	return chip


func training_camp() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var camp := s.camp
	var v := pages._vbox(14)
	if camp == null:
		return v
	var open := s.camp_open()
	var done := camp.is_confirmed(user)
	var played := not camp.scrimmage.is_empty()
	# Flow: plan -> scrimmage -> report. A confirmed plan can't be reopened; the scrimmage is next until it is played.
	var tab: StringName = pages._camp_tab
	if tab == &"" or (done and tab == &"plan"):
		tab = &"plan" if not done else (&"scr" if (not played and open and s.scrimmage_block() == "") else &"report")
	if tab == &"report" and not done:
		tab = &"plan"
	v.set_meta(&"fixed_page", true)
	var camp_head := _camp_header(s, open, done, tab)
	v.add_child(camp_head)
	var tabs := pages._row(6)
	tabs.add_child(_camp_tab_button("FOCUS PLAN", &"plan", tab == &"plan", "  ✓" if done else "", done))
	tabs.add_child(_camp_tab_button("SCRIMMAGE", &"scr", tab == &"scr", "  ✓" if played and tab != &"scr" else ""))
	tabs.add_child(_camp_tab_button("CAMP REPORT", &"report", tab == &"report", "" if done else "  LOCKED", not done))
	v.add_child(tabs)
	if tab == &"plan":
		v.add_child(_camp_plan_table(s, open and not done))
	elif tab == &"scr":
		v.add_child(pages._scr_tab(s))
	else:
		v.add_child(_camp_report_tab(s))
	v.get_child(v.get_child_count() - 1).size_flags_vertical = Control.SIZE_EXPAND_FILL
	if camp_head.has_meta(&"camp_go"):
		UiKit.dock_footer(v, UiKit.nav_footer(camp_head.get_meta(&"camp_go")))
	return v


func _camp_header(s: Season, open: bool, done: bool, tab: StringName) -> Control:
	if tab == &"scr":
		return pages._scr_header(s)
	var camp := s.camp
	var user := s.user_team()
	var h := pages._row(22)
	var title := pages._vbox(2)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.add_child(UiKit.display("CAMP COMPLETE" if done else "%d TRAINING CAMP" % (camp.year + 1), 30, Color.WHITE, true))
	if not open and not done:
		title.add_child(UiKit.label("Opens after the roster review." if s.phase == Season.PHASE_OFFSEASON and s.offseason_stage != Season.OFF_DONE else "Camp is closed.", 14, UiKit.MUTED))
	h.add_child(title)
	if done:
		var res := camp.team_results(user)
		var pts := 0
		var ovr_d := 0.0
		var stars := 0
		for id in res:
			pts += int(res[id]["points"])
			ovr_d += float(res[id]["ovr_after"] - res[id]["ovr_before"])
			stars += 1 if res[id].get("dev_up", false) else 0
		h.add_child(_camp_big_stat(str(stars), "BREAKOUT\nTHIS CAMP", UiKit.GOLD))
		h.add_child(_camp_big_stat("+%d" % pts, "RATING\nPOINTS", UiKit.GOOD))
		h.add_child(_camp_big_stat("%+.1f" % (ovr_d / maxf(1.0, float(res.size()))), "AVG\nOVR", Color.WHITE))
	else:
		var eligible := user.org().filter(func(so: Soldier): return not Camp.is_maxed_all(so)).size()
		var focused := user.org().filter(func(so: Soldier): return camp.focus.has(so.id)).size()
		h.add_child(_camp_big_stat(str(focused), "OF %d\nFOCUSED" % eligible, UiKit.ACCENT.lightened(0.15)))
		var chips := pages._row(8)
		chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var dl := Facilities.level(user, Facilities.DRILL)
		chips.add_child(_camp_chip("Drill Rooms  L%d  ×%.2f points" % [dl, Facilities.camp_mult(user)]))
		chips.add_child(_camp_chip("Green Team  ×%.2f" % Camp.GREEN_MULT))
		h.add_child(chips)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	var btns := pages._row(10)
	btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if open and not done and tab == &"plan":
		btns.add_child(_camp_text_btn("Auto-Set", func():
			for so in user.org():
				if not camp.focus.has(so.id) and Camp.auto_group(user, so) != &"":
					camp.set_focus(user, so, Camp.auto_group(user, so))
			_camp_refresh()))
		btns.add_child(_camp_text_btn("Set all...", func(): _camp_set_all_menu(s)))
		var clear := _camp_text_btn("Clear", func():
			camp.focus.clear()
			_camp_refresh())
		clear.disabled = camp.focus.is_empty()
		btns.add_child(clear)
		var go := UiKit.action_button("Confirm Camp  (%d)" % user.org().filter(func(so: Soldier): return camp.group_for(user, so) != &"").size(), func():
			pages._confirm_modal(_camp_confirm_card(s), "Run Camp", func():
				s.confirm_camp()
				pages._camp_tab = &""   # on to the scrimmage
				pages._camp_scroll = 0
				pages.hub.app.toast("Focus plan confirmed.")
				_camp_refresh()), 18)
		go.name = "ConfirmCampButton"
		h.set_meta(&"camp_go", go)   # the page docks it bottom-right (UI button standard)
	h.add_child(btns)
	return h


func _camp_set_all_menu(s: Season) -> void:
	var user := s.user_team()
	var menu := PopupMenu.new()
	var groups: Array = Camp.focus_groups()
	for i in groups.size():
		menu.add_item(Stats.GROUP_LABELS[groups[i]], i)
	menu.id_pressed.connect(func(id: int):
		for so in user.org():
			if not Camp.is_maxed(so, groups[id]):
				s.camp.set_focus(user, so, groups[id])
		menu.queue_free()
		_camp_refresh())
	menu.popup_hide.connect(func(): menu.queue_free.call_deferred())
	pages.hub.add_child(menu)
	menu.popup(Rect2i(Vector2i(DisplayServer.mouse_get_position()), Vector2i(180, 0)))


func _camp_big_stat(big: String, caption: String, color: Color) -> Control:
	var h := pages._row(8)
	h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := UiKit.label(big, 44, color)
	l.add_theme_font_override("font", UiKit.font_heavy)
	h.add_child(l)
	var c := UiKit.label(caption, 13, UiKit.MUTED)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(c)
	return h


func _camp_scroller(content: Control) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size.y = 200
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(content)
	pages._camp_scroll_node = sc
	var keep := pages._camp_scroll
	sc.set_deferred("scroll_vertical", keep)
	sc.get_v_scroll_bar().value_changed.connect(func(val: float): pages._camp_scroll = int(val))
	return sc


func _camp_plan_table(s: Season, can_pick: bool) -> Control:
	var user := s.user_team()
	var v := pages._vbox(8)
	var head := pages._row(10)
	var lead := Control.new()
	lead.custom_minimum_size.x = 56 + 210 + 10
	head.add_child(lead)
	head.add_child(_camp_heading("OVR", 60))
	head.add_child(_camp_heading("POT", 76))
	for g in Stats.GROUP_ORDER:
		if Camp.DRILLS.has(g):
			head.add_child(_camp_heading(Stats.GROUP_LABELS[g].to_upper(), 90))
	head.add_child(_camp_heading("CAMP FOCUS", 130))
	head.add_child(_camp_heading("EXPECTED", 100))
	v.add_child(head)
	var rows := pages._vbox(8)
	rows.add_child(pages._section("ROSTER"))
	for so in user.roster:
		rows.add_child(_camp_plan_row(s, so, can_pick))
	if not user.green_team.is_empty():
		rows.add_child(pages._section("GREEN TEAM"))
		for so in user.green_team:
			rows.add_child(_camp_plan_row(s, so, can_pick))
	v.add_child(_camp_scroller(rows))
	return v


## "Run camp?" summary: how many players per group, the points to expect, and a sample of the plan.
func _camp_confirm_card(s: Season) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var v := pages._vbox(14)
	v.add_child(UiKit.display("CONFIRM TRAINING CAMP?", 26, Color.WHITE, true))
	var counts := {}
	var hi := 0
	var sample: Array = []
	for so in user.org():
		var g := camp.group_for(user, so)
		if g == &"":
			continue
		counts[g] = int(counts.get(g, 0)) + 1
		var r := Camp.known_range(user, so)
		hi += r[1]
		sample.append([so, g, r])
	var tiles := pages._row(8)
	for g in Camp.focus_groups():
		var t := UiKit.panel(UiKit.PANEL_HI, 4)
		var tv := pages._vbox(0)
		var n := UiKit.label(str(counts.get(g, 0)), 34, Color.WHITE)
		n.add_theme_font_override("font", UiKit.font_heavy)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tv.add_child(n)
		var c := UiKit.label(Stats.GROUP_LABELS[g].to_upper(), 12, UiKit.MUTED)
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tv.add_child(c)
		t.add_child(tv)
		t.custom_minimum_size.x = 104
		tiles.add_child(t)
	var tot := UiKit.panel(UiKit.PANEL_HI, 4)
	var tv2 := pages._vbox(0)
	tv2.add_child(UiKit.label("TOTAL, UP TO", 12, UiKit.MUTED))
	tv2.add_child(UiKit.label("+%d pts" % hi, 28, UiKit.GOOD))
	tot.add_child(tv2)
	tiles.add_child(tot)
	v.add_child(tiles)
	sample.sort_custom(func(a, b): return a[2][1] > b[2][1])
	v.add_child(UiKit.label("A SAMPLE OF YOUR PLAN  ·  %d PLAYERS IN TOTAL" % sample.size(), 13, UiKit.MUTED))
	for i in mini(5, sample.size()):
		var e: Array = sample[i]
		var so: Soldier = e[0]
		var h := pages._row(14)
		h.add_child(Portrait.new(so, 34, user.color, user))
		h.add_child(pages._big_cell(so.display_name(), Color.WHITE, 280, 16))
		h.add_child(pages._big_cell(("★ " if camp.focus.has(so.id) else "") + Stats.GROUP_LABELS[e[1]], UiKit.ACCENT.lightened(0.35), 150, 16))
		var r: Array = e[2]
		h.add_child(pages._big_cell("up to +%d" % r[1], UiKit.GOOD, 110, 16))
		v.add_child(h)
	v.add_child(UiKit.label("Focus is locked in once you confirm.", 14, UiKit.GOLD))
	return v


func _camp_report_tab(s: Season) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var v := pages._vbox(12)
	var res := camp.team_results(user)
	for id in res:
		if res[id].get("dev_up", false):
			v.add_child(_camp_breakout_card(res[id], true))
	var list: Array = res.values()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.get("dev_up", false) != b.get("dev_up", false):
			return a.get("dev_up", false)
		var da: int = a["ovr_after"] - a["ovr_before"]
		var db: int = b["ovr_after"] - b["ovr_before"]
		return da > db or (da == db and a["points"] > b["points"]))
	var rows := pages._vbox(6)
	rows.add_child(pages._section("CAMP REPORT"))
	for r in list:
		rows.add_child(_camp_report_row(user, r))
	var around: Array = []
	for t in s.league.teams:
		if t == user:
			continue
		for id in camp.team_results(t):
			var rr: Dictionary = camp.team_results(t)[id]
			if rr.get("dev_up", false):
				around.append([t, rr])
	if not around.is_empty():
		rows.add_child(pages._section("AROUND THE LEAGUE"))
		for e in around:
			var so: Soldier = e[1]["soldier"]
			var t: Team = e[0]
			rows.add_child(UiKit.rich("[color=%s]%s[/color]   %s  ·  [color=#f5c542]★ breakout[/color]  %s → %s" % [
				UiKit.hex(UiKit.MUTED), t.abbrev, UiKit.esc(so.display_name()), "★".repeat(int(e[1]["dev_from"])), "★".repeat(int(e[1]["dev_to"]))], 16))
	v.add_child(_camp_scroller(rows))
	return v


func _camp_report_row(user: Team, res: Dictionary) -> Control:
	var so: Soldier = res["soldier"]
	var g: StringName = res["group"]
	var row := Button.new()
	row.name = "CampReport_%d" % so.id
	var up: bool = res.get("dev_up", false)
	UiKit.style_button(row, UiKit.ACCENT.darkened(0.6) if up else UiKit.PANEL, UiKit.ACCENT, 4)
	row.custom_minimum_size.y = 50
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.pressed.connect(func(): pages.hub.open("Camp Result", func(): return camp_result(so)))
	var hb := pages._row(14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	row.add_child(hb)
	hb.add_child(pages._big_cell(Stats.GROUP_LABELS[g].to_upper(), UiKit.ACCENT.lightened(0.4) if up else UiKit.TRIM, 130, 15))
	var por := Portrait.new(so, 34, user.color, user)
	por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	por.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(por)
	var name_row := pages._row(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.custom_minimum_size.x = 380
	name_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(pages._big_cell(so.display_name(), Color.WHITE, 0, 17))
	if user.green_team.has(so):
		name_row.add_child(pages._big_cell("GREEN TEAM", UiKit.GOOD, 0, 12))
	if up:
		name_row.add_child(pages._big_cell("★ BREAKOUT", UiKit.GOLD, 0, 12))
	hb.add_child(name_row)
	hb.add_child(pages._big_cell("+%d PTS" % res["points"], UiKit.GOOD, 80, 17))
	var d: int = res["ovr_after"] - res["ovr_before"]
	hb.add_child(pages._big_cell("OVR %d > %d%s" % [res["ovr_before"], res["ovr_after"], ("  (+%d)" % d) if d > 0 else ""], UiKit.ovr_color(res["ovr_after"]), 170, 17))
	var gains: PackedStringArray = []
	for st in res["gains"]:
		if res["gains"][st] > 0:
			gains.append("%s %d>%d" % [Stats.ABBREV[st], res["before"][st], res["before"][st] + res["gains"][st]])
	var gl := pages._big_cell("  ·  ".join(gains) if not gains.is_empty() else "no gains (at the ceiling)", UiKit.MUTED, 0, 15)
	gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(gl)
	return row


## The gold spotlight for a player whose dev stars rose (the scrimmage standout). `res` may carry "quote" and "standout".
func _camp_breakout_card(res: Dictionary, big := false) -> Control:
	var so: Soldier = res["soldier"]
	var user := pages._season().user_team()
	var card := UiKit.panel(UiKit.ACCENT.darkened(0.7), 8)
	card.add_theme_stylebox_override("panel", UiKit.flat(UiKit.ACCENT.darkened(0.7), 8, 2, UiKit.ACCENT))
	var h := pages._row(22)
	if big:
		var por := Portrait.new(so, 96, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(por)
	var mid := pages._vbox(4)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(UiKit.label("★ BREAKOUT  ·  STOOD OUT IN THE SCRIMMAGE", 15, UiKit.GOLD))
	if big:
		mid.add_child(UiKit.display(so.full_name(), 30, Color.WHITE, true))
		mid.add_child(UiKit.label("%s  ·  age %d  ·  %s focus%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, Stats.GROUP_LABELS[res["group"]],
			"  ·  Green Team" if user.green_team.has(so) else ""], 14, UiKit.MUTED))
	var quote := String(res.get("quote", ""))
	if quote != "":
		var q := UiKit.label("“%s”" % quote, 16, Color("#e8ecf3"))
		q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		q.custom_minimum_size.x = 560
		mid.add_child(q)
	h.add_child(mid)
	var side := pages._vbox(8)
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dev := UiKit.panel(UiKit.PANEL, 4)
	var dv := pages._vbox(2)
	dv.add_child(UiKit.label("DEVELOPMENT", 12, UiKit.MUTED))
	var stars := pages._row(12)
	stars.add_child(DevInsignia.make(res["dev_from"], 20.0))
	stars.add_child(UiKit.label("→", 18, UiKit.MUTED))
	stars.add_child(DevInsignia.make(res["dev_to"], 20.0))
	dv.add_child(stars)
	dev.add_child(dv)
	side.add_child(dev)
	var standout := String(res.get("standout", ""))
	if standout != "":
		var so_panel := UiKit.panel(UiKit.PANEL, 4)
		var sv := pages._vbox(2)
		sv.add_child(UiKit.label("WHAT STOOD OUT", 12, UiKit.MUTED))
		sv.add_child(UiKit.label(standout, 16, UiKit.GOLD))
		if String(res.get("note", "")) != "":
			sv.add_child(UiKit.label(String(res["note"]), 13, UiKit.MUTED))
		so_panel.add_child(sv)
		side.add_child(so_panel)
	h.add_child(side)
	card.add_child(h)
	return card


## One player's camp: points, stat bars, the breakout card if he earned one, and how the points were worked out.
func camp_result(so: Soldier) -> Control:
	var s := pages._season()
	var user := s.user_team()
	var res := s.camp.result_for(user, so) if s.camp != null else {}
	var v := pages._vbox(14)
	if res.is_empty():
		v.add_child(UiKit.label("%s has no camp result yet." % so.display_name(), 20))
		return v
	var g: StringName = res["group"]
	var card := UiKit.panel(UiKit.PANEL, 12)
	var h := pages._row(24)
	h.add_child(Portrait.new(so, 130, user.color, user))
	var info := pages._vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(UiKit.rich("[font_size=14][color=#8b97ab]%s  -  FOCUS COMPLETE[/color][/font_size]\n[font_size=32][color=white]%s[/color][/font_size]\n%s  -  age %d  -  %s potential" % [
		Stats.GROUP_LABELS[g].to_upper(), UiKit.esc(so.full_name()), Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, pages.pot_dev_bb(so)], 16))
	var ovr_delta: int = res["ovr_after"] - res["ovr_before"]
	info.add_child(UiKit.rich("[font_size=26][color=#22c55e]+%d rating points[/color][/font_size]     OVR [color=white]%d[/color] -> [color=%s]%d[/color]%s" % [
		res["points"], res["ovr_before"], UiKit.hex(UiKit.ovr_color(res["ovr_after"])), res["ovr_after"],
		("  [color=#22c55e](+%d)[/color]" % ovr_delta) if ovr_delta > 0 else ""], 18))
	h.add_child(info)
	card.add_child(h)
	v.add_child(card)
	if res.get("dev_up", false):
		v.add_child(_camp_breakout_card(res))
	v.add_child(pages._section("RATINGS BOOST  -  %s" % Stats.GROUP_LABELS[g].to_upper()))
	for st in res["gains"]:
		var before: int = res["before"][st]
		var gain: int = res["gains"][st]
		var line := pages._row(14)
		line.add_child(pages._big_cell(Stats.LABELS[st], Color.WHITE, 220, 18))
		line.add_child(pages._big_cell(str(before), UiKit.ovr_color(before), 50, 22))
		line.add_child(pages._big_cell("->", UiKit.MUTED, 30, 18))
		line.add_child(pages._big_cell(str(before + gain), UiKit.ovr_color(before + gain), 50, 22))
		line.add_child(pages._big_cell(("+%d" % gain) if gain > 0 else "-", UiKit.GOOD if gain > 0 else UiKit.MUTED, 50, 22))
		var bar := pages._row(0)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var base := ColorRect.new()
		base.color = UiKit.ovr_color(before).darkened(0.3)
		base.custom_minimum_size = Vector2(4.0 * before, 12)
		bar.add_child(base)
		var up := ColorRect.new()
		up.color = UiKit.GOOD
		up.custom_minimum_size = Vector2(4.0 * gain, 12)
		bar.add_child(up)
		line.add_child(bar)
		v.add_child(line)
	var m: Dictionary = res["mult"]
	v.add_child(UiKit.label("HOW THE POINTS WERE WORKED OUT", 13, UiKit.MUTED))
	var chips := pages._row(8)
	var left := maxi(0, int(res["ceiling"]) - so.group_rating(g))
	# Results saved before Set C have no grade/star multipliers: fall back to today's tables so they still render.
	var star_m: float = float(m.get("star", Camp.star_mult(so.dev)))
	var grade_m: float = float(m.get("grade", Camp.grade_mult(so.potential_grade())))
	chips.add_child(_camp_chip("Dev %s  ×%.2f" % [so.dev_text(), star_m]))
	chips.add_child(_camp_chip("Age %d  ×%.2f" % [so.age, m["age"]]))
	if so.potential_known():
		chips.add_child(_camp_chip("Potential %s  ×%.2f" % [so.potential_letter(), grade_m]))
	else:
		chips.add_child(_camp_chip("Potential  ?"))
	if float(m["green"]) > 1.0:
		chips.add_child(_camp_chip("Green Team  ×%.2f" % m["green"]))
	if float(m["rehab"]) < 1.0:
		chips.add_child(_camp_chip("Rehab  ×%.2f" % m["rehab"]))
	if m.has("grade") and float(m["facility"]) > 1.0:
		chips.add_child(_camp_chip("Drill Rooms  ×%.2f" % float(m["facility"])))
	chips.add_child(_camp_chip("Rolled  +%d" % res["rolled"]))
	chips.add_child(_camp_chip("%s ceiling  %d  ·  %d left" % [Stats.GROUP_LABELS[g], res["ceiling"], left]))
	v.add_child(chips)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Camp", func():
		pages.hub.go_back()
		if pages.hub.page_stack.is_empty() or pages.hub.page_stack[-1]["title"] != "Training Camp":
			pages.hub.open("Training Camp", training_camp)
		else:
			pages.hub.replace("Training Camp", training_camp), 18),
		[UiKit.button("View player", func(): pages.open_player(so), 18)]))
	return v
