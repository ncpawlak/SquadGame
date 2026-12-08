class_name LineupPages
extends RefCounted
## LineupPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func lineup() -> Control:
	var team := pages._season().user_team()
	var refresh := func(): pages.hub.page_refresh("Lineup", lineup)
	var h := pages._row(22)
	var field := Panel.new()
	var fsb := UiKit.flat(Color("#0d1a14"), 14, 1, UiKit.LINE)
	field.add_theme_stylebox_override("panel", fsb)
	field.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(field)

	var side := pages._vbox(12)
	side.custom_minimum_size.x = 280
	var p := UiKit.panel(UiKit.PANEL_HI, 10)
	# Fixed size so hovering schemes never shifts the list below it.
	p.custom_minimum_size = Vector2(280, 190)
	p.clip_contents = true
	var pb := pages._vbox(4)
	var shead := UiKit.label("SCHEME", 12, UiKit.MUTED)
	pb.add_child(shead)
	var sname := UiKit.label(team.scheme.display_name.to_upper(), 30, Color.WHITE)
	sname.clip_text = true
	sname.custom_minimum_size.x = 1
	pb.add_child(sname)
	var sshape := UiKit.label(team.scheme.shape_text(), 14, UiKit.MUTED)
	pb.add_child(sshape)
	# The scheme's blurb paragraph is stashed (Scheme.blurb(), also still the tooltip on each scheme row).
	p.add_child(pb)
	side.add_child(p)
	var show := func(sch: Scheme, preview: bool):
		_fill_lineup_field(field, team, sch, team.lineup if not preview else team.lineup_for(sch), preview, refresh)
		sname.text = sch.display_name.to_upper()
		sname.add_theme_color_override("font_color", UiKit.ACCENT if preview else Color.WHITE)
		shead.text = "PREVIEW" if preview else "SCHEME"
		shead.add_theme_color_override("font_color", UiKit.ACCENT if preview else UiKit.MUTED)
		sshape.text = sch.shape_text()
	show.call(team.scheme, false)
	side.add_child(UiKit.button(("Change Scheme  ▲" if pages._scheme_open else "Change Scheme  ▼"), func():
		pages._scheme_open = not pages._scheme_open
		refresh.call(), 15))
	if pages._scheme_open:
		var list := pages._vbox(4)
		for sch in Scheme.all():
			var fit := team.scheme_fit(sch)
			var cur := sch.id == team.scheme.id
			var row := UiKit.button("%s%s   ·   fit %.1f" % [sch.display_name, "  (current)" if cur else "", fit], func():
				if sch.id != team.scheme.id:
					team.set_scheme(sch)
					pages._lineup_slot = &""
					pages._lineup_bench = null
					pages.hub.app.toast("Scheme set to %s; best lineup filled in." % sch.display_name)
				pages._scheme_open = false
				refresh.call(), 14)
			row.tooltip_text = sch.blurb()
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if cur:
				UiKit.style_button(row, UiKit.ACCENT.darkened(0.55), UiKit.ACCENT, 8)
			row.mouse_entered.connect(func(): show.call(sch, sch.id != team.scheme.id))
			row.mouse_exited.connect(func():
				if is_instance_valid(field):
					show.call(team.scheme, false))
			list.add_child(row)
		side.add_child(list)
	var best := UiKit.button("Generate Best Lineup", func():
		team.auto_lineup()
		pages._lineup_slot = &""
		pages._lineup_bench = null
		pages.hub.app.toast("Best lineup set.")
		refresh.call(), 16)
	best.custom_minimum_size.y = 48
	side.add_child(best)
	# The idle "pick a slot or bench player" hint is stashed in HelpText; only the live selection state shows.
	var hint := ""
	if pages._lineup_slot != &"":
		hint = "Swapping %s" % team.scheme.label_for_slot(pages._lineup_slot)
	elif pages._lineup_bench != null:
		hint = "Placing %s" % pages._lineup_bench.tag()
	if hint != "":
		var hl := UiKit.label(hint, 16, UiKit.ACCENT)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		side.add_child(hl)
	if pages._lineup_slot != &"" or pages._lineup_bench != null:
		side.add_child(UiKit.button("Cancel", func():
			pages._lineup_slot = &""
			pages._lineup_bench = null
			refresh.call(), 15))
	h.add_child(side)

	var v := pages._vbox(8)
	v.add_child(h)
	v.add_child(pages._section("BENCH"))
	var bench := HFlowContainer.new()
	bench.add_theme_constant_override("h_separation", 10)
	bench.add_theme_constant_override("v_separation", 8)
	for s in team.bench():
		bench.add_child(_bench_chip(team, s, refresh))
	if team.bench().is_empty():
		bench.add_child(FrontEnd.empty_note("No bench players."))
	v.add_child(bench)
	return v


## Lays the formation for `sch` out on the field: `assigned` is slot_id -> Soldier. Preview cards
## (a scheme hovered in the list) are display-only.
func _fill_lineup_field(field: Panel, team: Team, sch: Scheme, assigned: Dictionary, preview: bool, refresh: Callable) -> void:
	for ch in field.get_children():
		field.remove_child(ch)
		ch.queue_free()
	var height := 0.0
	for sid in sch.slot_ids():
		height = maxf(height, sch.ui_pos(sid).y + FranchisePages.CARD.y + 12.0)
	field.custom_minimum_size = Vector2(1030, maxf(480.0, height))
	var mid := ColorRect.new()
	mid.color = Color(1, 1, 1, 0.06)
	mid.position = Vector2(0, field.custom_minimum_size.y / 2.0 - 4.0)
	mid.size = Vector2(1030, 2)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field.add_child(mid)
	var front := UiKit.label("ENEMY SIDE  ▲", 12, Color(1, 1, 1, 0.25))
	front.position = Vector2(910, 12)
	field.add_child(front)
	_chemistry_lines(field, sch, assigned)
	for sid in sch.slot_ids():
		var card := _lineup_card(team, assigned.get(sid), sid, refresh)
		card.position = sch.ui_pos(sid)
		if preview:
			card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.modulate = Color(1, 1, 1, 0.85)
		field.add_child(card)


## Lines between bonded starters (Familiar and up), colored and thickened by level, under the cards.
func _chemistry_lines(field: Panel, sch: Scheme, assigned: Dictionary) -> void:
	var rel := pages._season().relationships
	var ids := sch.slot_ids()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Soldier = assigned.get(ids[i])
			var b: Soldier = assigned.get(ids[j])
			if a == null or b == null:
				continue
			var lvl := rel.level(a, b)
			if lvl == 0:
				continue
			var line := Line2D.new()
			line.add_point(sch.ui_pos(ids[i]) + FranchisePages.CARD / 2.0)
			line.add_point(sch.ui_pos(ids[j]) + FranchisePages.CARD / 2.0)
			line.width = 2.0 + 2.0 * lvl
			line.default_color = Relationships.LEVEL_COLORS[lvl]
			line.default_color.a = 0.75
			line.antialiased = true
			line.begin_cap_mode = Line2D.LINE_CAP_ROUND
			line.end_cap_mode = Line2D.LINE_CAP_ROUND
			field.add_child(line)


## Compact bench entry: portrait, callsign, OVR and POT in one short tile.
func _bench_chip(team: Team, s: Soldier, refresh: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(272, 58)
	var selected := s == pages._lineup_bench
	UiKit.style_button(b, UiKit.ACCENT.darkened(0.55) if selected else UiKit.PANEL, UiKit.ACCENT, 10)
	b.pressed.connect(func(): _lineup_click(team, s, &"", refresh))
	var row := pages._row(8)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.offset_top = 4
	row.offset_bottom = -4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	row.add_child(Portrait.new(s, 44, UiKit.BAD if s.is_injured() else team.color, team))
	var col := pages._vbox(0)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(UiKit.label(s.tag(), 17, Color.WHITE))
	var role := Scheme.best_role(s.stats)
	var st := ("INJURED %dw" % s.injury_weeks) if s.is_injured() else "%s - FAT %d" % [Scheme.ROLE_NAMES[role].to_upper(), roundi(s.fatigue)]
	col.add_child(UiKit.label(st, 11, UiKit.BAD if s.is_injured() else pages.fatigue_color(s.fatigue)))
	row.add_child(col)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	var o := s.ovr_at_role(role)
	var nums := UiKit.rich("[color=%s]%d[/color]  %s" % [UiKit.hex(UiKit.ovr_color(o)), o, pages.pot_dev_bb(s, 14)], 20)
	nums.autowrap_mode = TextServer.AUTOWRAP_OFF
	nums.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nums.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(nums)
	return b


## Player card: portrait, callsign, name, OVR (at the slot, or best position on the bench), POT.
func _lineup_card(team: Team, s: Soldier, slot: StringName, refresh: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = FranchisePages.CARD
	b.size = FranchisePages.CARD
	b.clip_contents = true
	var selected := (slot != &"" and slot == pages._lineup_slot) or (slot == &"" and s != null and s == pages._lineup_bench)
	var base := UiKit.ACCENT.darkened(0.55) if selected else UiKit.PANEL
	UiKit.style_button(b, base, UiKit.ACCENT, 12)
	b.pressed.connect(func(): _lineup_click(team, s, slot, refresh))
	var box := pages._vbox(2)
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 8
	box.offset_right = -8
	box.offset_top = 8
	box.offset_bottom = -8
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var top := UiKit.label(team.scheme.label_for_slot(slot).to_upper() if slot != &"" else "BENCH", 12, UiKit.ACCENT if slot != &"" else UiKit.MUTED)
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(top)
	if s == null:
		var e := UiKit.label("EMPTY", 18, UiKit.MUTED)
		e.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(e)
		return b
	var portrait := Portrait.new(s, 72, UiKit.BAD if s.is_injured() else team.color, team)
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(portrait)
	var tag := UiKit.label(s.tag(), 17, Color.WHITE)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.clip_text = true
	box.add_child(tag)
	var nm := UiKit.label(s.short_name(), 12, UiKit.MUTED)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.clip_text = true
	box.add_child(nm)
	var role := team.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(s.stats)
	var o := s.ovr_at_role(role)
	var nums := UiKit.rich("[center][font_size=12][color=#8b97ab]OVR[/color][/font_size] [color=%s]%d[/color]%s   [font_size=12][color=#8b97ab]POT[/color][/font_size] %s[/center]" % [
		UiKit.hex(UiKit.ovr_color(o)), o, pages.delta_bb(s.morale_ovr_delta(role), 12), pages.pot_dev_bb(s, 13)], 18)
	nums.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(nums)
	var st := UiKit.label(("INJURED %dw" % s.injury_weeks) if s.is_injured() else ("%s · FAT %d" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), roundi(s.fatigue)]),
		11, UiKit.BAD if s.is_injured() else pages.fatigue_color(s.fatigue))
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.clip_text = true
	box.add_child(st)
	return b


func _lineup_click(team: Team, s: Soldier, slot: StringName, refresh: Callable) -> void:
	if slot != &"":
		if pages._lineup_bench != null:
			if pages._lineup_bench.is_injured():
				pages.hub.app.toast("%s is injured." % pages._lineup_bench.full_name())
			else:
				team.assign(slot, pages._lineup_bench)
			pages._lineup_bench = null
		elif pages._lineup_slot == &"":
			pages._lineup_slot = slot
		elif pages._lineup_slot == slot:
			pages._lineup_slot = &""
		else:
			var other: Soldier = team.lineup.get(pages._lineup_slot)
			if other != null:
				team.assign(slot, other)
			pages._lineup_slot = &""
	elif s != null:
		if pages._lineup_slot != &"":
			if s.is_injured():
				pages.hub.app.toast("%s is injured." % s.full_name())
			else:
				team.assign(pages._lineup_slot, s)
			pages._lineup_slot = &""
		else:
			pages._lineup_bench = null if pages._lineup_bench == s else s
	refresh.call()
