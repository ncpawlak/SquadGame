class_name ScrimmagePages
extends RefCounted
## ScrimmagePages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func _scr_sync(s: Season) -> void:
	if s.camp == null:
		return
	if pages._scr_camp_id != s.camp.get_instance_id():
		pages._scr_camp_id = s.camp.get_instance_id()
		_scr_balance(s)


func _scr_by_id(user: Team, id: int) -> Soldier:
	for so in user.org():
		if so.id == id:
			return so
	return null


func _scr_set(blue: Array, red: Array) -> void:
	pages._scr_target = -1
	pages._scr_blue = blue.map(func(x: Soldier): return x.id)
	pages._scr_red = red.map(func(x: Soldier): return x.id)


func _scr_balance(s: Season) -> void:
	var split := Scrimmage.balanced_split(s.user_team())
	_scr_set(split[0], split[1])


## Starters (the lineup) against the bench and the Green Team, as evenly split as the healthy players allow.
func _scr_starters_vs_rest(s: Season) -> void:
	var user := s.user_team()
	var starters: Array = user.starters().filter(func(x: Soldier): return not x.is_injured())
	var rest: Array = Scrimmage.healthy_pool(user).filter(func(x: Soldier): return not starters.has(x))
	_scr_set(starters.slice(0, 5), rest.slice(0, 5))


func _scr_members(user: Team, ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		var so := _scr_by_id(user, id)
		if so != null and not so.is_injured():
			out.append(so)
	return out


func _scr_header(s: Season) -> Control:
	var h := pages._row(22)
	var title := pages._vbox(2)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.add_child(UiKit.display("OFFSEASON SCRIMMAGE", 30, Color.WHITE, true))
	h.add_child(title)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	if s.camp.scrimmage.is_empty() and s.camp_open():
		var btns := pages._row(10)
		btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btns.add_child(pages._camp_text_btn("Balance teams", func():
			_scr_balance(s)
			pages._camp_refresh()))
		btns.add_child(pages._camp_text_btn("Starters vs rest", func():
			_scr_starters_vs_rest(s)
			pages._camp_refresh()))
		btns.add_child(pages._camp_text_btn("Clear", func():
			pages._scr_blue = []
			pages._scr_red = []
			pages._camp_refresh()))
		h.add_child(btns)
	return h


func _scr_tab(s: Season) -> Control:
	var user := s.user_team()
	_scr_sync(s)
	var v := pages._vbox(12)
	if not s.camp.scrimmage.is_empty():
		v.add_child(_scr_played_card(s))
		return v
	var why := s.scrimmage_block()
	if why != "":
		v.add_child(UiKit.label(why, 18, UiKit.GOLD))
	var cols := pages._row(24)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The org pool.
	var left := pages._vbox(8)
	left.custom_minimum_size.x = 420
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(UiKit.rich("[font_size=22][color=white]YOUR ORG[/color][/font_size]  [font_size=13][color=#8b97ab]%d[/color][/font_size]" % user.org().size(), 16))
	var pool := pages._vbox(6)
	for so in user.org():
		pool.add_child(_scr_pool_row(s, so))
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 200
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pool.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(pool)
	left.add_child(sc)
	cols.add_child(left)
	# The two fives and the buttons.
	var right := pages._vbox(12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var teams := pages._row(18)
	teams.add_child(_scr_team_card(s, "Team Blue", _scr_members(user, pages._scr_blue), Scrimmage.BLUE_COLOR, 0))
	var vs := UiKit.label("VS", 26, UiKit.MUTED)
	vs.add_theme_font_override("font", UiKit.font_heavy)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	teams.add_child(vs)
	teams.add_child(_scr_team_card(s, "Team Red", _scr_members(user, pages._scr_red), Scrimmage.RED_COLOR, 1))
	right.add_child(teams)
	right.add_child(_scr_footer(s, why))
	cols.add_child(right)
	v.add_child(cols)
	return v


func _scr_pool_row(s: Season, so: Soldier) -> Control:
	var user := s.user_team()
	var in_blue := pages._scr_blue.has(so.id)
	var in_red := pages._scr_red.has(so.id)
	var hurt := so.is_injured()
	var row := Button.new()
	row.name = "ScrPool_%d" % so.id
	UiKit.style_button(row, UiKit.PANEL if not (in_blue or in_red) else UiKit.PANEL.darkened(0.3), UiKit.ACCENT, 4)
	row.custom_minimum_size.y = 50
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.disabled = hurt
	var hb := pages._row(10)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 10
	hb.offset_right = -12
	row.add_child(hb)
	var por := Portrait.new(so, 36, user.color, user)
	por.mouse_filter = Control.MOUSE_FILTER_IGNORE
	por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(por)
	var dim := Color.WHITE if not (in_blue or in_red or hurt) else UiKit.MUTED
	var sub := "%s  ·  %d%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, "  ·  Green Team" if user.green_team.has(so) else ""]
	hb.add_child(pages._two_lines(so.display_name(), dim, sub, 190, 16))
	var ovr := so.best_ovr()
	var ol := pages._big_cell(str(ovr), UiKit.ovr_color(ovr) if not (in_blue or in_red) else UiKit.ovr_color(ovr).darkened(0.4), 46, 24)
	ol.add_theme_font_override("font", UiKit.font_heavy)
	hb.add_child(ol)
	var tag := "INJURED" if hurt else ("BLUE" if in_blue else ("RED" if in_red else ""))
	var tag_c := UiKit.BAD if hurt else (Scrimmage.BLUE_COLOR if in_blue else Scrimmage.RED_COLOR)
	hb.add_child(pages._big_cell(tag, tag_c, 60, 13))
	row.pressed.connect(func():
		if in_blue:
			pages._scr_blue.erase(so.id)
		elif in_red:
			pages._scr_red.erase(so.id)
		elif pages._scr_target == 0 and pages._scr_blue.size() < Scrimmage.SIDE:
			pages._scr_blue.append(so.id)
			pages._scr_target = -1
		elif pages._scr_target == 1 and pages._scr_red.size() < Scrimmage.SIDE:
			pages._scr_red.append(so.id)
			pages._scr_target = -1
		elif pages._scr_blue.size() < Scrimmage.SIDE:
			pages._scr_blue.append(so.id)
		elif pages._scr_red.size() < Scrimmage.SIDE:
			pages._scr_red.append(so.id)
		else:
			pages.hub.app.toast("Both fives are full. Click a placed player to take them off.")
		pages._camp_refresh())
	return row


func _scr_team_card(s: Season, title: String, members: Array, color: Color, side: int) -> Control:
	var user := s.user_team()
	var v := pages._vbox(8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := pages._row(10)
	var bar := ColorRect.new()
	bar.color = color
	bar.custom_minimum_size = Vector2(4, 26)
	head.add_child(bar)
	head.add_child(UiKit.display(title, 28, Color.WHITE, true))
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(fill)
	var labels := {}
	var ovr_text := "-"
	if members.size() == Scrimmage.SIDE:
		var t := Scrimmage.build_team(user, members, title, "TMP", color, -1)
		ovr_text = str(t.team_ovr())
		for slot_id in t.lineup:
			labels[t.lineup[slot_id].id] = String(slot_id)
	var ovr_cap := UiKit.label("TEAM OVR", 13, UiKit.MUTED)
	ovr_cap.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(ovr_cap)
	head.add_child(UiKit.label(ovr_text, 26, Color.WHITE))
	v.add_child(head)
	for i in Scrimmage.SIDE:
		var card := UiKit.panel(UiKit.PANEL, 4)
		card.custom_minimum_size.y = 56
		var hb := pages._row(10)
		if i < members.size():
			var so: Soldier = members[i]
			hb.add_child(pages._big_cell(String(labels.get(so.id, "#%d" % (i + 1))), UiKit.MUTED, 44, 14))
			var por := Portrait.new(so, 40, user.color, user)
			por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(por)
			var sub := "%s  ·  age %d%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, "  ·  Green Team" if user.green_team.has(so) else ""]
			var tl := pages._two_lines(so.display_name(), Color.WHITE, sub, 0, 16)
			tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(tl)
			var ovr := so.best_ovr()
			var ol := pages._big_cell(str(ovr), UiKit.ovr_color(ovr), 50, 26)
			ol.add_theme_font_override("font", UiKit.font_heavy)
			hb.add_child(ol)
		else:
			var picked := pages._scr_target == side and i == members.size()
			hb.add_child(pages._big_cell("Now pick a player from your org" if picked else "Empty slot  ·  click to fill", UiKit.ACCENT if picked else UiKit.MUTED.darkened(0.2), 0, 15))
		card.add_child(hb)
		if i >= members.size():
			# An empty slot is a button: pick it, then pick the player in the pool.
			var slot := Button.new()
			slot.name = "ScrSlot_%d_%d" % [side, i]
			slot.flat = true
			slot.set_anchors_preset(Control.PRESET_FULL_RECT)
			var mark := pages._scr_target == side and i == members.size()
			for state in ["normal", "hover", "pressed", "focus"]:
				slot.add_theme_stylebox_override(state, UiKit.flat(Color(UiKit.ACCENT, 0.12) if state == "hover" else Color.TRANSPARENT, 4, 2 if mark else 0, UiKit.ACCENT))
			slot.pressed.connect(func():
				pages._scr_target = -1 if pages._scr_target == side else side
				pages._camp_refresh())
			card.add_child(slot)
		v.add_child(card)
	return v


func _scr_footer(s: Season, why: String) -> Control:
	var user := s.user_team()
	var panel := UiKit.panel(UiKit.PANEL, 4)
	var hb := pages._row(12)
	var ready := pages._scr_blue.size() == Scrimmage.SIDE and pages._scr_red.size() == Scrimmage.SIDE and why == ""
	var sit := user.org().size() - _scr_members(user, pages._scr_blue).size() - _scr_members(user, pages._scr_red).size()
	var note := pages._vbox(2)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.add_child(UiKit.label("%d sit out" % sit, 15, UiKit.MUTED))
	hb.add_child(note)
	var quick := UiKit.button("Quick Sim", func():
		_scr_finish(s, s.quick_sim_scrimmage()), 16)
	quick.name = "ScrQuickSim"
	quick.tooltip_text = "Auto teams, XP only"
	quick.disabled = why != ""
	hb.add_child(quick)
	var sim := UiKit.button("Sim scrimmage", func():
		var m := s.scrimmage_match(_scr_members(user, pages._scr_blue), _scr_members(user, pages._scr_red))
		var r := m.play()
		_scr_finish(s, s.finish_scrimmage(m, r)), 16)
	sim.name = "ScrSim"
	sim.disabled = not ready
	hb.add_child(sim)
	var watch := UiKit.action_button("Watch Scrimmage", func():
		var m := s.scrimmage_match(_scr_members(user, pages._scr_blue), _scr_members(user, pages._scr_red))
		pages.hub.watch_scrimmage(m), 18)
	watch.name = "ScrWatch"
	watch.custom_minimum_size = Vector2(240, 56)
	watch.disabled = not ready
	hb.add_child(watch)
	panel.add_child(hb)
	return panel


## Opens the result page after a scrimmage was played ({} means it was refused).
func _scr_finish(s: Season, report: Dictionary) -> void:
	if report.is_empty():
		pages.hub.app.toast(s.scrimmage_block())
		return
	pages._camp_tab = &"report"   # backing out of the result lands on the camp report
	pages.hub.open("Scrimmage Result", scrimmage_result, true)


func _scr_played_card(s: Season) -> Control:
	var report: Dictionary = s.camp.scrimmage
	var r: MatchResult = report["result"]
	var card := UiKit.panel(UiKit.PANEL, 8)
	var hb := pages._row(18)
	var pv := pages._vbox(0)
	pv.add_child(UiKit.label("SCRIMMAGE PLAYED", 14, UiKit.MUTED))
	pv.add_child(UiKit.label(r.score_line(), 30, Color.WHITE))
	hb.add_child(pv)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(fill)
	hb.add_child(UiKit.action_button("View result", func(): pages.hub.open("Scrimmage Result", scrimmage_result, true), 18))
	card.add_child(hb)
	return card


## The scrimmage's result page: score, MVP, the breakout card, XP per player with OVR/POT/dev and the Green Team bonus.
func scrimmage_result() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
	v.set_meta(&"fixed_page", true)
	if s.camp == null or s.camp.scrimmage.is_empty():
		v.add_child(UiKit.label("The scrimmage hasn't been played.", 20))
		return v
	var report: Dictionary = s.camp.scrimmage
	var r: MatchResult = report["result"]
	var band := UiKit.panel(UiKit.PANEL_HI, 8)
	var h := pages._row(18)
	var blue_win := r.winner_index == 0
	for part in [[UiKit.display("TEAM BLUE", 38, Scrimmage.BLUE_COLOR, true), UiKit.display(str(r.score[0]), 38, Color.WHITE, true)],
			[UiKit.label("FINAL", 13, UiKit.MUTED)],
			[UiKit.display(str(r.score[1]), 38, Color.WHITE, true), UiKit.display("TEAM RED", 38, Scrimmage.RED_COLOR, true)]]:
		for c in part:
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(c)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	var mvp: Soldier = r.soldiers.get(r.mvp_id)
	if mvp != null:
		var mv := pages._vbox(0)
		mv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mv.add_child(UiKit.label("SCRIMMAGE MVP", 12, UiKit.MUTED))
		mv.add_child(UiKit.label(mvp.display_name(), 22, Color.WHITE))
		h.add_child(mv)
	band.add_child(h)
	band.tooltip_text = "Blue won" if blue_win else "Red won"
	v.add_child(band)
	var b: Dictionary = report["breakout"]
	if not b.is_empty():
		var res := {"soldier": b["soldier"], "group": s.camp.group_for(user, b["soldier"]) if s.camp.group_for(user, b["soldier"]) != &"" else Stats.ACCURACY,
			"dev_from": b["from"], "dev_to": b["to"], "quote": b["quote"], "standout": b["standout"], "note": b["note"]}
		v.add_child(pages._camp_breakout_card(res, true))
	elif not report["allow_breakout"]:
		v.add_child(UiKit.label("Quick Sim: no breakouts.", 15, UiKit.MUTED))
	v.add_child(pages._section("XP EARNED"))
	var head := pages._row(10)
	var lead := Control.new()
	lead.custom_minimum_size.x = 6 + 38 + 250 + 20
	head.add_child(lead)
	head.add_child(pages._camp_heading("OVR", 56))
	head.add_child(pages._camp_heading("POT", 80))
	head.add_child(pages._camp_heading("K / D / A", 110))
	head.add_child(pages._camp_heading("HILL", 70))
	head.add_child(pages._camp_heading("CAPS", 60))
	head.add_child(pages._camp_heading("XP", 100))
	v.add_child(head)
	var rows := pages._vbox(4)
	var ids: Array = report["blue"] + report["red"]
	var total_xp := 0
	var total_sp := 0
	var entries: Array = []
	for id in ids:
		if report["xp"].has(id):
			entries.append(id)
			total_xp += int(report["xp"][id]["xp"])
			total_sp += int(report["xp"][id]["points"])
	entries.sort_custom(func(a, b): return report["xp"][a]["xp"] > report["xp"][b]["xp"])
	var top_xp := maxi(1, int(report["xp"][entries[0]]["xp"])) if not entries.is_empty() else 1
	for id in entries:
		var so := _scr_by_id(user, id)
		if so == null:
			continue
		var line: Dictionary = r.box[id]
		var blue: bool = report["blue"].has(id)
		var card := UiKit.panel(UiKit.PANEL, 4)
		card.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL, 4))
		card.custom_minimum_size.y = 46
		var hb := pages._row(10)
		var stripe := ColorRect.new()
		stripe.color = Scrimmage.BLUE_COLOR if blue else Scrimmage.RED_COLOR
		stripe.custom_minimum_size = Vector2(4, 30)
		hb.add_child(stripe)
		var por := Portrait.new(so, 34, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var name_row := pages._row(8)
		name_row.custom_minimum_size.x = 250
		name_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(pages._big_cell(so.display_name(), Color.WHITE, 0, 16))
		if id == r.mvp_id:
			name_row.add_child(pages._big_cell("MVP", UiKit.GOLD, 0, 12))
		elif user.green_team.has(so):
			name_row.add_child(pages._big_cell("GREEN TEAM", UiKit.GOOD, 0, 12))
		hb.add_child(name_row)
		var ovr := so.best_ovr()
		var ol := pages._big_cell(str(ovr), UiKit.ovr_color(ovr), 56, 24)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(pages._pot_cell(so, 80, 22))
		hb.add_child(pages._big_cell("%d / %d / %d" % [line["kills"], line["deaths"], line["assists"]], Color.WHITE, 110, 16))
		hb.add_child(pages._big_cell("%ds" % roundi(float(line.get("hill_s", 0.0))), Color.WHITE, 70, 16))
		hb.add_child(pages._big_cell(str(int(line.get("caps", 0))), Color.WHITE, 60, 16))
		var gained: int = report["xp"][id]["xp"]
		hb.add_child(pages._big_cell("+%d XP" % gained, UiKit.GOOD, 100, 16))
		if user.green_team.has(so):
			hb.add_child(pages._big_cell("incl. +%d GREEN BONUS" % roundi(report["green_bonus"] * Progression.xp_multiplier(so)), UiKit.GOLD, 190, 14))
		var meter := ColorRect.new()
		meter.color = UiKit.INFO
		meter.custom_minimum_size = Vector2(160.0 * gained / top_xp, 8)
		meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(meter)
		card.add_child(hb)
		rows.add_child(card)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 150
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(rows)
	v.add_child(sc)
	var foot := pages._row(10)
	foot.add_child(pages._camp_chip("Total XP awarded  %s" % _commas(total_xp), UiKit.GOLD))
	foot.add_child(pages._camp_chip("Skill points earned  +%d" % total_sp, UiKit.GOLD))
	var fill2 := Control.new()
	fill2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fill2)
	v.add_child(foot)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Continue", func():
		pages.hub.go_back()
		if pages.hub.page_stack.is_empty() or pages.hub.page_stack[-1]["title"] != "Training Camp":
			pages.hub.open("Training Camp", pages.training_camp)
		else:
			pages.hub.replace("Training Camp", pages.training_camp), 18)))
	return v


func _commas(n: int) -> String:
	var t := str(absi(n))
	var out := ""
	for i in t.length():
		if i > 0 and (t.length() - i) % 3 == 0:
			out += ","
		out += t[i]
	return ("-" if n < 0 else "") + out


func _confirm_modal(content: Control, confirm_text: String, on_confirm: Callable) -> Control:
	var overlay := Control.new()
	overlay.name = "ConfirmModal"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 50
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var panel := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL, 14, 2, UiKit.ACCENT)
	sb.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := pages._vbox(18)
	v.add_child(content)
	var buttons := pages._row(14)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	var cancel := UiKit.button("Cancel", func(): overlay.queue_free())
	var ok := UiKit.button(confirm_text, func():
		overlay.queue_free()
		on_confirm.call())
	ok.custom_minimum_size.x = 240
	buttons.add_child(cancel)
	buttons.add_child(ok)
	v.add_child(buttons)
	panel.add_child(v)
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			overlay.queue_free())
	pages.hub.add_child(overlay)
	ok.grab_focus.call_deferred()
	return overlay
