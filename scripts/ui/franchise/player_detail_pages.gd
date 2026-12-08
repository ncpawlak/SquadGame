class_name PlayerDetailPages
extends RefCounted
## PlayerDetailPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func open_player(s: Soldier, tab := 0) -> void:
	pages._player_tab = tab
	pages.hub.open(s.full_name(), func(): return player(s))


func _player_refresh(s: Soldier, tab := -1) -> void:
	if tab >= 0:
		pages._player_tab = tab
	pages.hub.replace(s.full_name(), func(): return player(s))


func player(s: Soldier) -> Control:
	return _player_build(s)


func _player_build(s: Soldier) -> Control:
	var team := pages._team_of(s)
	var v := pages._vbox(4)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_player_header(s, team))
	var tabs := pages._row(4)
	for i in FranchisePages.PLAYER_TABS.size():
		var idx := i
		var b := Button.new()
		b.text = FranchisePages.PLAYER_TABS[i].to_upper()
		b.custom_minimum_size = Vector2(150, 36)
		UiKit.style_tab(b, i == pages._player_tab, 20)
		b.pressed.connect(func(): _player_refresh(s, idx))
		tabs.add_child(b)
	v.add_child(tabs)
	# Header and tabs stay put; only this body scrolls, inside its own frame.
	var body := pages._vbox(10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match pages._player_tab:
		1: body.add_child(_player_ratings(s, team))
		2: body.add_child(_player_contract(s, team))
		3: body.add_child(_player_stats(s))
		4: body.add_child(_player_dna(s, team))
		5: body.add_child(_player_progression(s))
		_:
			body.add_child(_player_overview(s, team))
			_player_stories(body, s)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.follow_focus = true
	sc.add_child(body)
	v.add_child(sc)
	return v


## League-wire stories written about `s` (newest first), under the overview.
func _player_stories(v: VBoxContainer, s: Soldier) -> void:
	var list := pages._season().news.for_soldier(s.id)
	if list.is_empty():
		return
	v.add_child(pages._section("STORIES"))
	for n in list.slice(0, FranchisePages.PLAYER_STORIES):
		v.add_child(pages._wire_panel(n, false))


func _player_header(s: Soldier, team: Team) -> Control:
	var color := team.color if team != null else UiKit.MUTED
	var pane := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL, 2, 1, Color(1, 1, 1, 0.1))
	sb.set_content_margin_all(0)
	pane.add_theme_stylebox_override("panel", sb)
	pane.clip_contents = true
	pane.add_child(UiKit.backdrop(UiKit.banner_of(team) if team != null else UiKit.PANEL_HI, UiKit.PANEL.darkened(0.2), true,
		UiKit.accent_of(team) if team != null else UiKit.MUTED))
	var pm := MarginContainer.new()
	pm.add_theme_constant_override("margin_left", 22)
	pm.add_theme_constant_override("margin_right", 22)
	pm.add_theme_constant_override("margin_top", 6)
	pm.add_theme_constant_override("margin_bottom", 6)
	pane.add_child(pm)
	var h := pages._row(18)
	h.add_child(Portrait.new(s, 100, color, team))
	var mid := pages._vbox(2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# (the full-name line was dropped: the page title above already carries it)
	var big := ("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper()
	mid.add_child(UiKit.display(big, 38, Color.WHITE, true))
	var where := "Free agent"
	if s.retired_year > 0:
		where = "Retired %d" % s.retired_year
	elif team != null:
		var slot := team.slot_of(s)
		where = "%s  ·  %s" % [team.name, "Green Team" if team.green_team.has(s) else (("Starting " + team.scheme.label_for_slot(slot)) if slot != &"" else "Bench")]
	var yrs_in := maxi(1, pages._season().year - s.draft_year + 1) if s.draft_year > 0 else 0
	mid.add_child(UiKit.label("%s   ·   AGE %d   ·   %s%s" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age, where.to_upper(),
		("   ·   YEAR %d" % yrs_in) if yrs_in > 0 else ""], 15, UiKit.MUTED))
	if s.home_state != "":
		var home := "FROM %s  (%s REGION)" % [LeagueData.state_name(s.home_state).to_upper(), LeagueData.region_of(s.home_state).to_upper()]
		if team != null and team.home_state == s.home_state:
			home += "   ·   HOMETOWN TEAM"
		mid.add_child(UiKit.label(home, 14, UiKit.MUTED))
	if s.trade_request and team != null and s.retired_year == 0:
		mid.add_child(UiKit.label("⚑ TRADE REQUESTED", 15, UiKit.ACCENT))
	var awards := _awards_of(s)
	if not awards.is_empty():
		var a := UiKit.label("★ " + "   ★ ".join(awards.slice(0, 4)), 14, UiKit.ACCENT)
		a.clip_text = true
		a.custom_minimum_size.x = 400
		mid.add_child(a)
	var chips := pages._row(8)
	chips.add_theme_constant_override("separation", 8)
	if s.contract != null and s.retired_year == 0:
		chips.add_child(_header_chip("CONTRACT", "%s × %d" % [Contracts.money(s.contract.salary), s.contract.years]))
	var line: Dictionary = s.season_lines.get(pages._season().year, {})
	if not line.is_empty():
		var k := int(line.get("kills", 0))
		chips.add_child(_header_chip("%d SEASON" % pages._season().year, "%d GP  ·  %d K  ·  %.2f K/D" % [int(line.get("matches", 0)), k, float(k) / maxi(1, int(line.get("deaths", 0)))]))
	if int(s.career.get("matches", 0)) > 0:
		chips.add_child(_header_chip("CAREER", "%d GP  ·  %d K" % [int(s.career.get("matches", 0)), int(s.career.get("kills", 0))]))
	if chips.get_child_count() > 0:
		mid.add_child(chips)
	h.add_child(mid)
	var role := pages._row_role(team, s)
	var ovr := team.ovr_in_slot(s, team.slot_of(s)) if team != null and team.slot_of(s) != &"" else s.best_ovr()
	h.add_child(_big_badge("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, pages.delta_bb(s.morale_ovr_delta(role), 18)]))
	h.add_child(_big_badge("POT", pages.pot_bb(s)))
	h.add_child(_dev_badge(s))
	pm.add_child(h)
	return pane


## A _fact_box holding any control (e.g. the dev insignia) instead of text.
func _fact_box_ctrl(title: String, ctrl: Control, boxed := true) -> Control:
	var p: Control = UiKit.panel(UiKit.PANEL_HI, 8) if boxed else MarginContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := pages._vbox(2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(UiKit.label(title, 12, UiKit.MUTED))
	ctrl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(ctrl)
	p.add_child(box)
	return p


## Header badge with the dev-star insignia (same frame as _big_badge).
func _dev_badge(s: Soldier) -> Control:
	var p := _big_badge("DEV", "")
	var box: VBoxContainer = p.get_child(0)
	var r: Control = box.get_child(1)
	r.queue_free()
	box.remove_child(r)
	var c := CenterContainer.new()
	c.custom_minimum_size = Vector2(72, 42)
	c.add_child(DevInsignia.make(s.dev, 16.0))
	box.add_child(c)
	return p


func _big_badge(title: String, value_bb: String) -> Control:
	var p := PanelContainer.new()
	var sb := UiKit.flat(Color(0, 0, 0, 0.55), 3, 2, UiKit.TRIM)
	sb.skew = Vector2(UiKit.SKEW, 0)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.shadow_color = Color(UiKit.TRIM, 0.18)
	sb.shadow_size = 8
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := pages._vbox(0)
	var t := UiKit.display(title, 13, UiKit.TRIM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var r := UiKit.rich("[center][font_size=34]%s[/font_size][/center]" % value_bb, 18)
	r.add_theme_font_override("normal_font", UiKit.font_heavy)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = 72
	box.add_child(r)
	p.add_child(box)
	return p


## A slanted label/value chip for the player header strip.
func _header_chip(title: String, value: String) -> Control:
	var p := PanelContainer.new()
	var sb := UiKit.flat(Color(0, 0, 0, 0.4), 2, 1, Color(UiKit.TRIM, 0.5))
	sb.skew = Vector2(UiKit.SKEW, 0)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := pages._row(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(UiKit.display(title, 13, UiKit.TRIM))
	h.add_child(UiKit.label(value, 15, Color.WHITE))
	p.add_child(h)
	return p


## Lets a label wrap inside a narrow column instead of widening it.
func _wrapped(l: Label, min_width := 150) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = min_width
	return l


## A boxed panel used by the Overview's right column.
func _side_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	sb.border_width_top = 3
	sb.border_color = UiKit.TRIM
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 14
	sb.content_margin_bottom = 16
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return p


## Overview right column: his four abilities as emblems with names (descriptions are on the Ratings tab),
## then his OVR at each position.
func _player_snapshot(s: Soldier, team: Team) -> Control:
	var col := pages._vbox(8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p := _side_panel()
	var v := pages._vbox(2)
	p.add_child(v)
	v.add_child(UiKit.heading("Abilities", 20))
	for i in Abilities.MAX_SLOTS:
		v.add_child(_ability_medal(s.abilities[i] if i < s.abilities.size() else {}))
	var more := UiKit.button("Ability details", func(): _player_refresh(s, 1), 14)
	more.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(more)
	col.add_child(p)
	col.add_child(_position_panel(s, team))
	return col


func _position_panel(s: Soldier, team: Team) -> Control:
	var p := _side_panel()
	var v := pages._vbox(6)
	p.add_child(v)
	var cur_role := pages._row_role(team, s)
	var ovrs := pages._row(8)
	for r in Scheme.ROLE_NAMES:
		var o := s.ovr_at_role(r)
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var psb := UiKit.flat(UiKit.ACCENT.darkened(0.6) if r == cur_role else UiKit.PANEL_HI, 6, 2 if r == cur_role else 0, UiKit.TRIM)
		psb.skew = Vector2(UiKit.SKEW, 0)
		psb.content_margin_left = 16
		tile.add_theme_stylebox_override("panel", psb)
		var box := pages._vbox(0)
		box.add_child(UiKit.label(Scheme.ROLE_NAMES[r].to_upper(), 13, UiKit.MUTED))
		var rt := UiKit.rich("[font_size=24][color=%s]%d[/color][/font_size]%s" % [UiKit.hex(UiKit.ovr_color(o)), o, pages.delta_bb(s.morale_ovr_delta(r), 16)], 16)
		rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		rt.custom_minimum_size.x = 100
		box.add_child(rt)
		tile.add_child(box)
		ovrs.add_child(tile)
	v.add_child(ovrs)
	return p


## One rating-group chip: its name, rating and a bar. The stats behind it are on the Ratings tab.
func _group_chip(s: Soldier, g: StringName) -> Control:
	var rating := s.group_rating(g)
	var p := UiKit.panel(UiKit.PANEL_HI, 8)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.x = 150
	var box := pages._vbox(1)
	box.add_child(UiKit.label(Stats.GROUP_LABELS[g].to_upper(), 12, UiKit.MUTED))
	var r := UiKit.rich("[font_size=24][color=%s]%d[/color][/font_size]" % [UiKit.hex(UiKit.ovr_color(rating)), rating], 16)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(r)
	var bar := ProgressBar.new()
	bar.max_value = 99
	bar.value = rating
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(70, 5)
	bar.add_theme_stylebox_override("background", _bar_style(UiKit.LINE))
	bar.add_theme_stylebox_override("fill", _bar_style(UiKit.ovr_color(rating)))
	box.add_child(bar)
	p.add_child(box)
	return p


func _player_overview(s: Soldier, team: Team) -> Control:
	var editable := team != null and team.user_controlled
	var h := pages._row(22)
	# Left action rail.
	var rail := pages._vbox(4)
	rail.custom_minimum_size.x = 210
	var add_action := func(text: String, cb: Callable, enabled := true):
		var b := UiKit.button(text, cb, 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 38
		b.disabled = not enabled
		rail.add_child(b)
	if editable:
		var season := pages._season()
		var back := func(): _player_refresh(s, 0)
		if team.green_team.has(s):
			var cerr := GreenTeam.call_up_error(season, team, s)
			add_action.call("Call Up to Roster", func(): pages.confirm_call_up(s, back), cerr == "")
		else:
			add_action.call("View in Lineup", func(): pages.hub.open("Lineup", pages.lineup))
			if s.injury_cover_for != 0:
				add_action.call("Keep Up for Good", func(): pages.confirm_convert(s, back), GreenTeam.convert_error(season, team, s) == "")
			else:
				add_action.call("Send Down", func(): pages.confirm_send_down(s, back),
					GreenTeam.send_down_error(season, team, s) == "")
		add_action.call("Upgrade Ratings (%d SP)" % s.skill_points, func(): _player_refresh(s, 1))
		var tr := pages._season().trades
		add_action.call("★ On the Block" if tr.block.has(s.id) else "Put on Trade Block", func():
			if tr.block.has(s.id):
				tr.block.erase(s.id)
			else:
				tr.block[s.id] = true
			_player_refresh(s, 0), Trades.tradeable(s))
		add_action.call("Shop in Trade Center", func(): pages.open_trade(null, {}, Trades.player_asset(s)), Trades.tradeable(s))
	elif team == null and s.retired_year == 0:
		add_action.call("Make Offer", func(): pages.open_offer(s))
		add_action.call("Sign to Green Team", func(): pages.confirm_green_sign(s, func(): _player_refresh(s, 0)), GreenTeam.sign_error(pages._season(), pages._season().user_team(), s) == "")
	else:
		if team != null and s.retired_year == 0:
			add_action.call("Trade for Him", func(): pages.open_trade(team, Trades.player_asset(s)), Trades.tradeable(s))
	h.add_child(rail)

	var body := pages._vbox(16)
	# Both columns share the width evenly whatever the soldier's text, so the boxes never shift between players.
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gauges := pages._row(18)
	gauges.add_child(pages._ring_block("MORALE", s.morale, 100.0, pages.morale_color(s.morale), str(roundi(s.morale)), Soldier.morale_label(s.morale), 76))
	if s.is_injured():
		gauges.add_child(pages._ring_block("HEALTH", 0.0, 100.0, UiKit.BAD, "OUT", "%s, %d wk%s" % [s.injury_name, s.injury_weeks, "" if s.injury_weeks == 1 else "s"], 76))
	else:
		gauges.add_child(pages._ring_block("HEALTH", 100.0, 100.0, UiKit.GOOD, "100", "Healthy", 76))
	gauges.add_child(pages._ring_block("ENERGY", 100.0 - s.fatigue, 100.0, pages.fatigue_color(s.fatigue), str(roundi(100.0 - s.fatigue)), Conditioning.status(s.fatigue), 76))
	var xp: Array = Progression.xp_progress(s)
	gauges.add_child(pages._ring_block("NEXT LEVEL", float(xp[0]), float(xp[1]), UiKit.INFO, "%d%%" % roundi(100.0 * xp[0] / maxf(1.0, xp[1])), "%sx XP" % str(Progression.xp_multiplier(s)), 76))
	var factors := pages._vbox(4)
	factors.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	factors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	factors.add_child(UiKit.label("MORALE FACTORS", 12, UiKit.MUTED))
	var reasons := Morale.factors(s, team)
	if reasons.is_empty():
		reasons.append("Nothing in particular")
	for r in reasons:
		factors.add_child(_wrapped(UiKit.label(r, 15, UiKit.GOOD if r.ends_with("(+)") else (UiKit.BAD if r.ends_with("(-)") else UiKit.TEXT))))
	var steps := s.morale_steps()
	factors.add_child(_wrapped(UiKit.label("Morale effect: %s" % ("none (75-85 is neutral)" if steps == 0 else "%d stat%s %s" % [absi(steps), "" if absi(steps) == 1 else "s",
		"boosted" if steps > 0 else "lowered"]), 14, UiKit.MUTED)))
	gauges.add_child(factors)
	body.add_child(gauges)

	var chips := GridContainer.new()
	chips.columns = 3
	chips.add_theme_constant_override("h_separation", 8)
	chips.add_theme_constant_override("v_separation", 8)
	for g in Stats.GROUP_ORDER:
		chips.add_child(_group_chip(s, g))
	body.add_child(chips)
	h.add_child(body)
	h.add_child(_player_snapshot(s, team))
	return h


## One compact row: a round tier emblem and the ability's name ({} = an open slot).
func _ability_medal(e: Dictionary) -> Control:
	var h := pages._row(14)
	h.custom_minimum_size.y = 40
	var tier := int(e.get("tier", 0))
	h.add_child(AbilityEmblem.new(tier, 34.0, e.is_empty()))
	var name_label: Label
	if e.is_empty():
		name_label = UiKit.display("OPEN SLOT", 20, UiKit.MUTED)
	else:
		name_label = UiKit.display(Abilities.ability_name(e["id"]).to_upper(), 22, Color.WHITE if tier > 0 else UiKit.MUTED)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(name_label)
	return h


## The Ratings tab's ability cards: up to four in one row, locked ones greyed, open slots empty.
func _abilities_section(s: Soldier) -> Control:
	var v := pages._vbox(6)
	v.add_child(pages._section("ABILITIES"))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	for i in Abilities.MAX_SLOTS:
		grid.add_child(_ability_card(s, s.abilities[i]) if i < s.abilities.size() else _ability_empty())
	v.add_child(grid)
	return v


func _ability_card(s: Soldier, e: Dictionary) -> Control:
	var d := Abilities.def(e["id"])
	var tier := int(e["tier"])
	var col: Color = FranchisePages.ABILITY_TIER_COLORS[tier]
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.x = 100
	p.tooltip_text = String(d["blurb"])
	var sb := UiKit.flat(UiKit.PANEL_HI if tier > 0 else UiKit.PANEL, 8, 0)
	sb.border_width_left = 5
	sb.border_color = col
	sb.content_margin_left = 10
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	p.add_theme_stylebox_override("panel", sb)
	var h := pages._row(8)
	h.add_child(AbilityEmblem.new(tier, 32.0))
	var box := pages._vbox(0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := UiKit.display(String(d["name"]).to_upper(), 17, Color.WHITE if tier > 0 else UiKit.MUTED)
	title.clip_text = true
	title.custom_minimum_size.x = 1
	box.add_child(title)
	var parts: Array = []
	for st in d["stats"]:
		var val := int(s.stats[st])
		var c: Color = UiKit.BAD if val < Abilities.CUTOFFS[0] else FranchisePages.ABILITY_TIER_COLORS[Abilities.tier_for_level(val)]
		parts.append("[color=%s]%s[/color] [color=%s]%d[/color]" % [UiKit.hex(UiKit.MUTED), Stats.ABBREV[st], UiKit.hex(c), val])
	var stat_line := UiKit.rich("  ".join(parts), 13)
	stat_line.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(stat_line)
	h.add_child(box)
	var fx := Abilities.effect_of(e["id"], tier)
	var chip := pages._vbox(-2)
	chip.custom_minimum_size.x = 84
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := UiKit.display(String(fx["value"]), 22, col if tier > 0 else UiKit.MUTED, true)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.add_child(val)
	var unit := UiKit.label(String(fx["unit"]), 11, UiKit.MUTED)
	unit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	unit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	unit.custom_minimum_size.x = 84
	chip.add_child(unit)
	h.add_child(chip)
	p.add_child(h)
	return p


func _ability_empty() -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.x = 100
	var sb := UiKit.flat(Color(0, 0, 0, 0), 8, 2, UiKit.LINE)
	sb.content_margin_left = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	p.add_theme_stylebox_override("panel", sb)
	var h := pages._row(8)
	h.add_child(AbilityEmblem.new(0, 32.0, true))
	var box := pages._vbox(0)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(UiKit.display("NO ABILITY YET", 17, UiKit.MUTED))
	h.add_child(box)
	p.add_child(h)
	return p


func _bar_style(c: Color) -> StyleBoxFlat:
	var sb := UiKit.flat(c, 3)
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	return sb


func _player_ratings(s: Soldier, team: Team) -> Control:
	var editable := team != null and team.user_controlled
	var role := pages._row_role(team, s)
	var v := pages._vbox(8)
	var bars := pages._row(24)
	var xp: Array = Progression.xp_progress(s)
	bars.add_child(_meter("XP", float(xp[0]), float(xp[1]), UiKit.INFO,
		"%d / %d  (+%d SP)  -  %sx XP from %d-star dev" % [xp[0], xp[1], Progression.SKILL_POINTS_PER_LEVEL, str(Progression.xp_multiplier(s)), s.dev], 36, 15))
	bars.add_child(UiKit.label("%d skill points   -   Training: %s" % [s.skill_points, Training.label(s.intensity)], 15, UiKit.INFO))
	v.add_child(bars)
	v.add_child(_abilities_section(s))
	v.add_child(pages._section("RATINGS BY GROUP"))
	var weights: Dictionary = Scheme.ROLE_WEIGHTS[role]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	for g in Stats.GROUP_ORDER:
		var box := pages._vbox(1)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var head_row := pages._row(10)
		var gr := s.group_rating(g)
		var upgradable := Stats.UPGRADABLE_GROUPS.has(g)
		var title := UiKit.rich("[font_size=17][color=white]%s[/color][/font_size]  [font_size=20][color=%s]%d[/color][/font_size]%s" % [
			Stats.GROUP_LABELS[g].to_upper(), UiKit.hex(UiKit.ovr_color(gr)), gr,
			("  [color=#8b97ab]cap %d[/color]" % s.group_cap(g)) if upgradable else "  [color=#8b97ab](age / injuries only)[/color]"], 15)
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_row.add_child(title)
		if not pages._stat_fx.is_empty() and pages._stat_fx["group"] == g and int(pages._stat_fx["sid"]) == s.id and int(pages._stat_fx["old_rating"]) < gr:
			Fx.rise_text(title, "+%d" % (gr - int(pages._stat_fx["old_rating"])), UiKit.GOOD, 22, Vector2(-40, -4), 0.1, 30.0, true)
			Fx.flash(title, 0.6, 0.6)
		if editable and upgradable:
			var group := g
			var up := UiKit.button("+1 (%d SP)" % Progression.upgrade_cost(s, g), func():
				var snap := {"sid": s.id, "group": group, "before": s.stats.duplicate(), "old_rating": s.group_rating(group)}
				Progression.upgrade_group(s, group)
				pages._stat_fx = snap
				_player_refresh(s), 13)
			up.custom_minimum_size.x = 96
			up.disabled = not Progression.can_upgrade(s, g)
			if Progression.is_capped(s, g):
				up.text = "CAPPED"
			head_row.add_child(up)
		box.add_child(head_row)
		for st in Stats.group_stats(g):
			box.add_child(_stat_row(s, st, weights.has(st)))
		grid.add_child(box)
	pages._stat_fx = {}
	v.add_child(grid)
	return v


func _player_contract(s: Soldier, team: Team) -> Control:
	var season := pages._season()
	var v := pages._vbox(14)
	if s.retired_year > 0:
		v.add_child(UiKit.label("Retired after the %d season." % s.retired_year, 20, UiKit.MUTED))
		return v
	var facts := pages._row(12)
	if team == null:
		var yrs := Contracts.preferred_years(s)
		for item in [["STATUS", "[color=#14b8a6]FREE AGENT[/color]"], ["ASKING", "%s / yr" % Contracts.money(Contracts.asking(s, yrs))],
				["WANTS", "%d yr%s" % [yrs, "" if yrs == 1 else "s"]], ["MARKET VALUE", Contracts.money(Contracts.market_value(s))],
				["BIDDERS", str(season.fa.offers_for(s).size())]]:
			facts.add_child(pages._fact_box(item[0], item[1]))
		v.add_child(facts)
		var actions := pages._row()
		actions.add_child(UiKit.action_button("Make Offer", func(): pages.open_offer(s), 16))
		var gerr := GreenTeam.sign_error(season, season.user_team(), s)
		var gb := UiKit.button("Sign to Green Team", func(): pages.confirm_green_sign(s, func(): _player_refresh(s, 2)), 16)
		gb.disabled = gerr != ""
		gb.tooltip_text = gerr
		actions.add_child(gb)
		v.add_child(actions)
		if gerr != "":
			v.add_child(UiKit.label("Green Team: " + gerr, 14, UiKit.MUTED))
		return v
	var c := s.contract
	if c == null:
		v.add_child(FrontEnd.empty_note("No contract."))
		return v
	var cy := season.cap_year()
	var dm := Contracts.dead_money_if_released(s)
	for item in [["SALARY", "%s / yr" % Contracts.money(c.salary)],
			["YEARS LEFT", "[color=#f59e0b]EXPIRING[/color]" if c.is_expiring() else str(c.years)],
			["REMAINING", Contracts.money(c.remaining_value())], ["SIGNED", str(c.signed_year)],
			["TYPE", "Green Team deal" if c.green else ("Rookie deal" if c.rookie else "Veteran")], ["MARKET VALUE", Contracts.money(Contracts.market_value(s))],
			["CAP SHARE", "%.1f%%" % (100.0 * c.salary / Contracts.SALARY_CAP)]]:
		facts.add_child(pages._fact_box(item[0], item[1]))
	v.add_child(facts)
	if s.has_extension():
		v.add_child(UiKit.rich("[color=%s]EXTENSION AGREED[/color]   %s, starting %d" % [UiKit.hex(UiKit.GOOD), pages._ext_text(s), season.year + 1], 16))
	var effect := Morale.contract_effect(s)
	v.add_child(UiKit.label("Contract morale: %s" % ("feels underpaid (morale drops weekly)" if effect < 0.0 else ("happy with his pay" if effect > 0.0 else
		("Green Team deal (no effect)" if c.green else ("rookie deal (no effect)" if c.rookie else "neutral")))), 15, UiKit.BAD if effect < 0.0 else (UiKit.GOOD if effect > 0.0 else UiKit.MUTED)))
	if not team.user_controlled:
		return v
	v.add_child(pages._section("ACTIONS"))
	var actions := pages._row(12)
	if c.is_expiring() and season.can_resign():
		actions.add_child(UiKit.button("Re-sign", pages.hub.open_resign, 16))
	if season.extension_error(team, s) == "":
		actions.add_child(UiKit.action_button("Negotiate Extension", func(): pages.open_negotiation(s), 16))
	var min_roster := team.scheme.slot_ids().size()
	var confirming := pages._confirm_release == s
	var rel := UiKit.button(("Confirm release: %s dead money" % Contracts.money(dm)) if confirming else "Release", func():
		if pages._confirm_release != s:
			pages._confirm_release = s
			_player_refresh(s)
			return
		pages._confirm_release = null
		var charged := season.release_player(team, s)
		pages.hub.app.toast("Released %s. %s dead money." % [s.full_name(), Contracts.money(charged)])
		pages.hub.go_back(), 16)
	rel.disabled = team.roster.has(s) and team.roster.size() <= min_roster
	if confirming:
		UiKit.style_button(rel, UiKit.BAD.darkened(0.5), Color.WHITE, 8)
	actions.add_child(rel)
	if confirming:
		actions.add_child(UiKit.button("Cancel", func():
			pages._confirm_release = null
			_player_refresh(s), 16))
	v.add_child(actions)
	v.add_child(UiKit.label("Releasing leaves %d%% of his remaining salary (%s) on your %d cap as dead money. He becomes a free agent." % [
		roundi(Contracts.DEAD_MONEY_SHARE * 100), Contracts.money(dm), cy], 14, UiKit.MUTED))
	if rel.disabled:
		v.add_child(UiKit.label("You need at least %d players to field a lineup." % min_roster, 14, UiKit.BAD))
	return v


func _player_stats(s: Soldier) -> Control:
	pages._stats_phase = StatRegistry.PHASE_COMBINED
	var v := pages._vbox(8)
	var toggle := pages._row(6)
	for opt in [["SEASON", true], ["CAREER", false]]:
		var on: bool = opt[1]
		var b := UiKit.button(opt[0], func():
			pages._stats_season = on
			_player_refresh(s), 15)
		b.custom_minimum_size = Vector2(120, 32)
		if on == pages._stats_season:
			UiKit.style_primary(b)
		toggle.add_child(b)
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	toggle.add_child(gap)
	toggle.add_child(UiKit.button("Analytics", func(): open_analytics(s), 15))
	v.add_child(toggle)
	v.add_child(_player_game_log(s) if pages._stats_season else _player_career(s))
	return v


func open_analytics(s: Soldier) -> void:
	pages.hub.open("Analytics: " + s.full_name(), func(): return analytics(s))


## Everything the stat line tracks for one player: Next Gen telemetry and weather / field splits, by scope and phase.
func analytics(s: Soldier) -> Control:
	var title := "Analytics: " + s.full_name()
	var v := pages._vbox(8)
	var toggle := pages._row(6)
	for opt in [["SEASON", true], ["CAREER", false]]:
		var on: bool = opt[1]
		var b := UiKit.button(opt[0], func():
			pages._an_season = on
			pages.hub.replace(title, func(): return analytics(s)), 15)
		b.custom_minimum_size = Vector2(120, 32)
		if on == pages._an_season:
			UiKit.style_primary(b)
		toggle.add_child(b)
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	toggle.add_child(gap)
	for opt in StatsPages.PHASES:
		var val: String = opt[0]
		var b := UiKit.button(opt[1], func():
			pages._an_phase = val
			pages.hub.replace(title, func(): return analytics(s)), 15)
		b.custom_minimum_size = Vector2(130, 32)
		if val == pages._an_phase:
			UiKit.style_primary(b)
		toggle.add_child(b)
	v.add_child(toggle)
	var cols := pages._row(24)
	var left := pages._vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_player_next_gen(s))
	cols.add_child(left)
	var right := pages._vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_player_conditions(s))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Next Gen telemetry for the selected scope and phase (totals and averages from the stat line).
func _player_next_gen(s: Soldier) -> Control:
	var v := pages._vbox(8)
	var scope := StatRegistry.SCOPE_SEASON if pages._an_season else StatRegistry.SCOPE_CAREER
	var line := StatRegistry.line_for(s, scope, pages._an_phase, pages.hub.season.year)
	v.add_child(pages._section("NEXT GEN  -  %s" % ("%d SEASON" % pages.hub.season.year if pages._an_season else "CAREER")))
	if int(line.get("matches", 0)) <= 0:
		v.add_child(FrontEnd.empty_note("No matches here yet."))
		return v
	v.add_child(UiKit.table(["STAT", "VALUE"], StatRegistry.telemetry_rows(line), [320, 120], {}, {}, Callable(), 30, 15))
	return v


## Career splits by weather, home or away, and the home field's surface, plus where he stands out.
func _player_conditions(s: Soldier) -> Control:
	var v := pages._vbox(8)
	v.add_child(pages._section("WEATHER AND FIELD  -  CAREER"))
	var rows: Array = []
	var add := func(label: String, line: Dictionary):
		if int(line.get("matches", 0)) > 0:
			var m := int(line["matches"])
			rows.append([label, m, line.get("kills", 0), line.get("deaths", 0), "%.2f" % (float(line.get("kills", 0)) / maxf(1.0, float(line.get("deaths", 0)))),
				roundi(float(line.get("damage", 0)) / m)])
	for c in StatRegistry.CONDITIONS:
		add.call(c[2], StatRegistry.weather_line(s, c[0], c[1]))
	add.call("At home", StatRegistry.weather_line(s, "", -1, "home"))
	add.call("Away", StatRegistry.weather_line(s, "", -1, "away"))
	for surface in ArenaMap.SURFACES:
		add.call("On %s" % surface, StatRegistry.surface_line(s, surface))
	if rows.is_empty():
		v.add_child(FrontEnd.empty_note("No matches recorded with weather yet."))
		return v
	v.add_child(UiKit.table(["CONDITION", "M", "K", "D", "K/D", "DMG/M"], rows, [180, 44, 56, 56, 64, 76], {}, {}, Callable(), 30, 15))
	for e: Dictionary in StatRegistry.weather_edges(s):
		var text := "%s %s in the %s: %.2f kills per death over %d matches, against %.2f in clear weather." % [
			s.display_name(), "plays well" if e["well"] else "struggles", e["kind"], e["kd"], e["matches"], e["base_kd"]]
		v.add_child(UiKit.label(text, 15, UiKit.GOOD if e["well"] else UiKit.BAD))
	return v


## This season's matches, one row each, with the season total underneath.
func _player_game_log(s: Soldier) -> Control:
	var v := pages._vbox(6)
	var season: Season = pages.hub.season
	var rows: Array = []
	var colors := {}
	for w in range(1, season.total_weeks() + 1):
		for m: ScheduledMatch in season.matches_for_week(w):
			if not m.is_played() or not m.result.box.has(s.id):
				continue
			var is_playoff := m.stage != Season.STAGE_REGULAR
			if (pages._stats_phase == StatRegistry.PHASE_PLAYOFFS and not is_playoff) or (pages._stats_phase == StatRegistry.PHASE_REGULAR and is_playoff):
				continue
			var r: MatchResult = m.result
			var line: Dictionary = r.box[s.id]
			var idx: int = line["team"]
			var mine: Team = r.teams[idx]
			var opp: Team = r.teams[1 - idx]
			var d := line.duplicate()
			d["damage"] = roundi(line.get("damage", 0))
			d["mvps"] = 1 if r.mvp_id == s.id else 0
			var cells := _stat_line_cells(season.week_label(w), ("vs " if m.home == mine else "@ ") + opp.abbrev, d)
			var won := r.winner_index == idx
			cells[2] = "%s %d-%d" % ["W" if won else "L", r.score[idx], r.score[1 - idx]]
			colors[rows.size()] = {2: UiKit.GOOD if won else UiKit.BAD}
			rows.append(cells)
	v.add_child(pages._section("%d SEASON  -  MATCH BY MATCH" % season.year))
	if rows.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played this season yet."))
		return v
	var hl := {}
	var tot := StatRegistry.line_for(s, StatRegistry.SCOPE_SEASON, pages._stats_phase, season.year)
	if not tot.is_empty():
		var cells := _stat_line_cells("SEASON", tot.get("team", ""), tot)
		cells[2] = "%d GP" % int(tot.get("matches", 0))
		rows.append(cells)
		hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
	v.add_child(UiKit.table(["MATCH", "OPP", "RESULT", "K", "D", "A", "K/D", "SAVES", "WIPES", "HILL", "CAPS", "DMG", "HS%", "ACC%", "MVP"], rows,
		[130, 80, 80, 50, 50, 50, 56, 60, 60, 70, 50, 80, 56, 60, 50], hl, colors, Callable(), 28, 15))
	return v


func _player_career(s: Soldier) -> Control:
	var v := pages._vbox(6)
	var years: Array = s.season_lines.keys()
	years.sort()
	years.reverse()
	var rows: Array = []
	for y in years:
		var line := StatRegistry.line_for(s, StatRegistry.SCOPE_SEASON, pages._stats_phase, y)
		if int(line.get("matches", 0)) > 0:
			rows.append(_stat_line_cells(str(y), s.season_lines[y].get("team", ""), line))
	var hl := {}
	var empty := rows.is_empty()
	rows.append(_stat_line_cells("CAREER", "", StatRegistry.line_for(s, StatRegistry.SCOPE_CAREER, pages._stats_phase)))
	hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
	v.add_child(pages._section("SEASON BY SEASON"))
	if empty:
		v.add_child(UiKit.label("No matches played yet." if pages._stats_phase == StatRegistry.PHASE_COMBINED else "No %s matches recorded." % pages._stats_phase, 16, UiKit.MUTED))
	v.add_child(UiKit.table(["SEASON", "TEAM", "GP", "K", "D", "A", "K/D", "SAVES", "WIPES", "HILL", "CAPS", "DMG", "HS%", "ACC%", "MVP"], rows,
		[80, 60, 44, 50, 50, 50, 56, 60, 60, 70, 50, 80, 56, 60, 50], hl, {}, Callable(), 28, 15))
	return v


func _stat_line_cells(label: String, team_abbrev: String, d: Dictionary) -> Array:
	var k := int(d.get("kills", 0))
	var de := int(d.get("deaths", 0))
	var hits := int(d.get("hits", 0))
	return [label, team_abbrev, d.get("matches", 0), k, de, d.get("assists", 0), "%.2f" % (float(k) / maxi(1, de)), d.get("saves", 0),
		d.get("wipes", 0), MatchEngine._fmt_secs(d.get("hill_s", 0)), d.get("caps", 0),
		d.get("damage", 0), "%d%%" % roundi(100.0 * int(d.get("headshots", 0)) / maxi(1, hits)),
		"%d%%" % roundi(100.0 * hits / maxi(1, int(d.get("shots", 0)))), d.get("mvps", 0)]


func _player_dna(s: Soldier, team: Team) -> Control:
	var v := pages._vbox(8)
	var facts := pages._row(8)
	facts.add_child(pages._fact_box("CALLSIGN", "\"%s\"" % s.callsign.to_upper() if s.callsign != "" else "-"))
	facts.add_child(pages._fact_box("ARCHETYPE", Stats.GROUP_LABELS[Callsigns.best_group(s)]))
	facts.add_child(pages._fact_box("POTENTIAL", "%s  [font_size=14][color=#8b97ab]peak %d[/color][/font_size]" % [pages.pot_bb(s), s.potential_ovr()]))
	facts.add_child(_fact_box_ctrl("DEV", DevInsignia.make(s.dev, 16.0)))
	facts.add_child(pages._fact_box("DRAFTED", str(s.draft_year) if s.draft_year > 0 else "Original roster"))
	facts.add_child(pages._fact_box("MORALE", "[color=%s]%s[/color]" % [UiKit.hex(pages.morale_color(s.morale)), Soldier.morale_label(s.morale)]))
	var hall := HallOfFame.entry_of(pages._season(), s)
	if not hall.is_empty():
		facts.add_child(pages._fact_box("HALL OF FAME", "Class of %d" % hall["year"]))
	var cols := pages._row(24)
	var left := pages._vbox(10)
	left.custom_minimum_size.x = 700
	left.add_child(facts)
	left.add_child(_dna_panel(s, team))
	cols.add_child(left)
	var right := pages._vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_chemistry_box(s, team))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Every teammate bond he has (any club, past or present), strongest first, in a fixed-height list.
func _chemistry_box(s: Soldier, team: Team) -> Control:
	var v := pages._vbox(8)
	var rel := pages._season().relationships
	var chem := s.chem_bonus()
	v.add_child(pages._section("CHEMISTRY  -  %s" % (("+%d MENTALITY IN TODAY'S LINEUP" % chem) if chem > 0 else "NO LINEUP BONUS RIGHT NOW")))
	var by_id := {}
	for so in pages._season().league.all_soldiers():
		by_id[so.id] = so
	for so in pages._season().league.free_agents:
		by_id[so.id] = so
	var rows := pages._vbox(4)
	var starters: Array = team.starters() if team != null else []
	for p in rel.partners_of(s):
		var o: Soldier = by_id.get(p["id"])
		if o != null:
			rows.add_child(_chemistry_row(s, o, p, starters))
	if rows.get_child_count() == 0:
		rows.add_child(FrontEnd.empty_note("No bonds yet."))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 450)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	v.add_child(scroll)
	return v


func _chemistry_row(s: Soldier, o: Soldier, p: Dictionary, starters: Array) -> Control:
	var ot := pages._team_of(o)
	var pts := float(p["pts"])
	var lvl := Relationships.level_for(pts)
	var pane := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL_HI, 8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pane.add_theme_stylebox_override("panel", sb)
	var h := pages._row(12)
	h.add_child(Portrait.new(o, 44, ot.color if ot != null else UiKit.MUTED, ot))
	var nm := UiKit.button(o.tag(), func(): open_player(o, 4), 15)
	nm.flat = true
	nm.alignment = HORIZONTAL_ALIGNMENT_LEFT
	nm.custom_minimum_size = Vector2(110, 0)
	nm.clip_text = true
	nm.tooltip_text = o.full_name()
	h.add_child(nm)
	var club := Control.new()
	club.custom_minimum_size = Vector2(44, 44)
	if ot != null:
		var lg := UiKit.team_logo(ot, 36)
		lg.position = Vector2(4, 4)
		club.add_child(lg)
		club.tooltip_text = ot.name
	else:
		var fa := UiKit.label("FA", 14, UiKit.MUTED)
		fa.position = Vector2(10, 12)
		club.add_child(fa)
		club.tooltip_text = "Free agent"
	h.add_child(club)
	var badge := UiKit.label(Relationships.LEVEL_NAMES[lvl].to_upper(), 13, Relationships.LEVEL_COLORS[lvl])
	badge.custom_minimum_size.x = 84
	h.add_child(badge)
	var lo: float = Relationships.LEVEL_POINTS[lvl]
	var hi: float = Relationships.LEVEL_POINTS[lvl + 1] if lvl + 1 < Relationships.LEVEL_POINTS.size() else Relationships.MAX_POINTS
	var bar := ProgressBar.new()
	bar.min_value = lo
	bar.max_value = hi
	bar.value = pts
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(90, 10)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
	var fill := UiKit.flat(Relationships.LEVEL_COLORS[lvl], 4)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	h.add_child(bar)
	var nxt := ("%d / %d to %s" % [roundi(pts), roundi(hi), Relationships.LEVEL_NAMES[lvl + 1]]) if lvl + 1 < Relationships.LEVEL_NAMES.size() else ("%d / %d" % [roundi(pts), roundi(hi)])
	var nl := UiKit.label("%d/%d" % [roundi(pts), roundi(hi)], 13, UiKit.MUTED)
	nl.tooltip_text = nxt
	nl.mouse_filter = Control.MOUSE_FILTER_PASS
	nl.custom_minimum_size.x = 62
	h.add_child(nl)
	var gp := UiKit.label("%d GP" % int(p["m"]), 14, UiKit.TEXT)
	gp.tooltip_text = "games played together"
	gp.mouse_filter = Control.MOUSE_FILTER_PASS
	gp.custom_minimum_size.x = 56
	h.add_child(gp)
	var d := float(p["d"])
	var trend := UiKit.label("▲ Rising" if d > 0.01 else ("▼ Fading" if d < -0.01 else "■ Steady"), 14, UiKit.GOOD if d > 0.01 else (UiKit.BAD if d < -0.01 else UiKit.MUTED))
	trend.custom_minimum_size.x = 76
	h.add_child(trend)
	if lvl > 0 and starters.has(s) and starters.has(o):
		h.add_child(UiKit.label("+%d" % Relationships.LEVEL_BONUS[lvl], 14, UiKit.GOOD))
	pane.add_child(h)
	return pane


## Motivations (strongest first), personality and relationship with his club.
func _dna_panel(s: Soldier, team: Team) -> Control:
	var d := s.get_dna()
	var v := pages._vbox(4)
	v.add_child(pages._section("WHAT DRIVES HIM  -  %s" % d.headline().to_upper()))
	for m in d.ranked():
		var blurb: String = Dna.BLURBS[m]
		if m == &"hometown" and s.home_state != "":
			blurb += " (%s, %s region)" % [LeagueData.state_name(s.home_state), LeagueData.region_of(s.home_state)]
		v.add_child(_meter(String(Dna.LABELS[m]).to_upper(), d.value(m), 99, UiKit.ACCENT if d.value(m) >= 60 else UiKit.ACCENT.darkened(0.45), "%d  -  %s" % [d.value(m), blurb], 130, 14))
	v.add_child(pages._section("TEMPERAMENT AND SAVVY"))
	v.add_child(_meter("TEMPERAMENT", d.temperament, 99, UiKit.INFO, "%d  -  %s" % [d.temperament, d.temperament_label()], 130, 14))
	v.add_child(_meter("SAVVY", d.savvy, 99, UiKit.INFO, "%d  -  %s" % [d.savvy, d.savvy_label()], 130, 14))
	v.add_child(pages._section("CLUB TRUST"))
	v.add_child(_meter("TRUST", s.trust, 100, _dna_color(s.trust), "%d  -  %s%s" % [roundi(s.trust), Soldier.trust_label(s.trust),
		(" with " + team.name) if team != null else ""], 130, 14))
	if not s.promise.is_empty():
		var g := int(s.promise["games"])
		v.add_child(UiKit.rich("[color=%s]STARTER PROMISE[/color]  -  %d season, with %s: started %d of %d games (needs %d%%)" % [UiKit.hex(UiKit.ACCENT),
			int(s.promise["year"]), s.promise["team"], int(s.promise["started"]), g, roundi(Soldier.PROMISE_SHARE * 100)], 16))
	if s.trade_request:
		v.add_child(UiKit.rich("[color=%s]TRADE REQUESTED[/color]  -  he wants out after a broken promise." % UiKit.hex(UiKit.BAD), 16))
	return v


func _dna_color(v: float) -> Color:
	if v >= 70:
		return UiKit.GOOD
	if v >= 45:
		return Color("#84cc16")
	if v >= 30:
		return UiKit.ACCENT
	return UiKit.BAD


## Every rating / dev star change, newest first, grouped by season, with the reason.
func _player_progression(s: Soldier) -> Control:
	var v := pages._vbox(4)
	if s.history.is_empty():
		v.add_child(FrontEnd.empty_note("No rating changes yet."))
		return v
	var shown_year := -1
	for i in range(s.history.size() - 1, -1, -1):
		var e: Dictionary = s.history[i]
		if int(e["year"]) != shown_year:
			shown_year = int(e["year"])
			v.add_child(pages._section("%d SEASON" % shown_year))
		v.add_child(_progress_entry(e))
	return v


func _progress_entry(e: Dictionary) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 6)
	var psb: StyleBoxFlat = p.get_theme_stylebox("panel")
	psb.content_margin_top = 3
	psb.content_margin_bottom = 3
	var h := pages._row(14)
	p.add_child(h)
	var when := UiKit.label(String(e["when"]), 13, UiKit.MUTED)
	when.custom_minimum_size.x = 110
	h.add_child(when)
	var reason := UiKit.label(String(e["reason"]), 14, UiKit.TEXT)
	reason.custom_minimum_size.x = 250
	h.add_child(reason)
	var bits: PackedStringArray = []
	var changes: Dictionary = e["changes"]
	for st in Stats.ALL:
		var d := int(changes.get(st, 0))
		if d != 0:
			bits.append("[color=%s]%s %+d[/color]" % [UiKit.hex(UiKit.GOOD if d > 0 else UiKit.BAD), Stats.ABBREV[st], d])
	var df := int(e.get("dev_from", -1))
	var dt := int(e.get("dev_to", -1))
	if df != dt and df > 0 and dt > 0:
		bits.append("DEV [color=%s]%s[/color] -> [color=%s]%s[/color]" % [UiKit.hex(UiKit.MUTED), Soldier.dev_stars(df),
			UiKit.hex(UiKit.GOOD if dt > df else UiKit.BAD), Soldier.dev_stars(dt)])
	var caps: Dictionary = e.get("caps", {})
	for g in caps:
		var c: Array = caps[g]
		bits.append("%s CAP %d -> [color=%s]%d[/color]" % [String(Stats.GROUP_LABELS.get(StringName(g), String(g))).to_upper(), int(c[0]),
			UiKit.hex(UiKit.GOOD if int(c[1]) > int(c[0]) else UiKit.BAD), int(c[1])])
	# The F..A potential grade: a cap change, or the retired grade in old saves.
	var pf := int(e.get("pot_from", -1))
	var pt := int(e.get("pot_to", -1))
	if pf != pt and pf >= 0 and pt >= 0:
		bits.append("POT [color=%s]%s[/color] -> [color=%s]%s[/color]" % [UiKit.hex(pages.potential_color(pf)), Soldier.POTENTIAL_LETTERS[pf],
			UiKit.hex(pages.potential_color(pt)), Soldier.POTENTIAL_LETTERS[pt]])
	var xp := int(e.get("xp", 0))
	if xp > 0:
		var honors: Array = e.get("honors", [])
		bits.append("[color=%s]+%d XP[/color]%s" % [UiKit.hex(UiKit.GOOD), xp,
			(" (%s)" % ", ".join(PackedStringArray(honors))) if not honors.is_empty() else ""])
	var sp := int(e.get("sp", 0))
	if sp > 0:
		bits.append("[color=%s]+%d SP[/color]" % [UiKit.hex(UiKit.GOOD), sp])
	var chips := UiKit.rich("   ".join(bits), 14)
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(chips)
	var of := int(e["ovr_from"])
	var ot := int(e["ovr_to"])
	var ovr_col := UiKit.GOOD if ot > of else (UiKit.BAD if ot < of else UiKit.MUTED)
	var ovr := UiKit.rich("OVR %d -> [color=%s]%d[/color]" % [of, UiKit.hex(ovr_col), ot], 14)
	ovr.custom_minimum_size.x = 120
	h.add_child(ovr)
	return p


## A labelled bar: "LABEL  [=====-----]  detail".
func _meter(label: String, value: float, max_value: float, color: Color, detail: String, label_w := 76, font := 15) -> Control:
	var h := pages._row(10)
	var l := UiKit.label(label, font, UiKit.MUTED)
	l.custom_minimum_size.x = label_w
	h.add_child(l)
	var bar := ProgressBar.new()
	bar.max_value = max_value
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(220, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
	var fill := UiKit.flat(color, 4)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	h.add_child(bar)
	var detail_l := UiKit.label(detail, font, UiKit.TEXT)
	h.add_child(detail_l)
	h.set_meta(&"bar", bar)
	h.set_meta(&"detail", detail_l)
	return h


## Every award a soldier has won, newest first, e.g. "2026 Season MVP".
func _awards_of(s: Soldier) -> Array:
	var out: Array = []
	var history: Array = pages._season().review_history
	for i in range(history.size() - 1, -1, -1):
		var rev: SeasonReview = history[i]
		for a in rev.award_for(s):
			out.append("%d %s" % [rev.year, a])
	return out


func _stat_row(s: Soldier, st: StringName, counts: bool) -> Control:
	var cell := pages._row(10)
	var name_l := UiKit.label("  " + Stats.LABELS[st], 14, Color.WHITE if counts else UiKit.MUTED)
	name_l.custom_minimum_size.x = 150
	cell.add_child(name_l)
	var bar := ProgressBar.new()
	bar.max_value = 99
	bar.value = s.stats[st]
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(120, 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
	var fill := UiKit.flat(UiKit.ovr_color(s.stats[st]), 4)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	cell.add_child(bar)
	var val := UiKit.rich("[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(s.stats[st])), s.stats[st], pages.delta_bb(int(s.stat_mods().get(st, 0)), 13)], 15)
	val.autowrap_mode = TextServer.AUTOWRAP_OFF
	val.custom_minimum_size.x = 64
	cell.add_child(val)
	# Just upgraded: the gain floats up beside the bar.
	if not pages._stat_fx.is_empty() and int(pages._stat_fx["sid"]) == s.id and pages._stat_fx["before"].has(st) and int(pages._stat_fx["before"][st]) < s.stats[st]:
		var was := int(pages._stat_fx["before"][st])
		var now: int = s.stats[st]
		Fx.rise_text(bar, "+%d" % (now - was), UiKit.GOOD, 17, Vector2(-34, -6), 0.55, 24.0, true)
	return cell
