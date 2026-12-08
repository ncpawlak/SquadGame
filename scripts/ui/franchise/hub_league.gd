class_name HubLeague
extends RefCounted
## HubLeague: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## The League tab is a custom layout (see _tab_view): the Standings / Scores / Leaders / Playoffs
## pane, live cards, a link strip. No tile sections.
func _league_sections() -> Array:
	return []


func _league_top() -> Control:
	hub._league_box = VBoxContainer.new()
	hub._league_box.name = "LeaguePane"
	hub._league_box.add_theme_constant_override("separation", 4)
	_fill_league_box()
	return hub._league_box


func _pick_league_view(i: int) -> void:
	hub.league_view = i
	_fill_league_box()


## What a League tab can show: [label, page title, builder] per mode (see _personnel_modes).
func _league_modes(view: int) -> Array:
	match view:
		0:
			return [["Standings", "Standings", _league_standings]]
		1:
			return [["Scores", "Scores", _league_scores]]
		2:
			return [["Leaders", "League Leaders", hub.stats_pages.leaders], ["All Players", "League Stats", hub.pages.league_stats], ["All Teams", "League Team Stats", hub.pages.league_team_stats]]
		3:
			return [["Playoffs", "Playoff Picture", _league_playoffs]]
		4:
			return [["Rankings", "Team Rankings", hub.pages.team_rankings], ["All Teams", "Teams", hub.pages.teams]]
		5:
			return [["League News", "League News", hub.pages.news], ["Weekly Paper", "News Archive", hub.pages.news_archive]]
	return [["Legacy", "Legacy", hub.legacy_pages.legacy], ["Season Awards", "Awards & Development", hub.pages.awards], ["Retirements", "Retirements", hub.pages.retirements]]


func _fill_league_box(keep := false) -> void:
	var scroll_pos := 0
	if keep:
		var old := hub._league_box.find_child("LeaguePaneScroll", true, false) as ScrollContainer
		if old:
			scroll_pos = old.scroll_vertical
	for c in hub._league_box.get_children():
		hub._league_box.remove_child(c)
		c.queue_free()
	hub.league_view = clampi(hub.league_view, 0, hub.LEAGUE_VIEWS.size() - 1)
	var modes := _league_modes(hub.league_view)
	var mode := clampi(int(hub._league_mode.get(hub.league_view, 0)), 0, modes.size() - 1)
	hub._league_mode[hub.league_view] = mode
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(hub._subtab_bar(hub.LEAGUE_VIEWS, hub.league_view, [], _pick_league_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _league_pane_info(), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	hub._league_box.add_child(head)
	var frame := hub._pane_frame()
	hub._league_box.add_child(frame)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	frame.add_child(inner)
	if modes.size() > 1:
		inner.add_child(hub._mode_bar(modes, mode, func(i: int):
			hub._league_mode[hub.league_view] = i
			_fill_league_box()))
	var sc := ScrollContainer.new()
	sc.name = "LeaguePaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.follow_focus = true
	inner.add_child(sc)
	hub._scroll = sc
	var body: Control = modes[mode][2].call()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(hub._pad_scroll_body(body))
	if keep:
		hub._restore_pane(sc, scroll_pos, -1, hub._league_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)


func _league_pane_info() -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	var team := hub.season.user_team()
	var field := hub.season.playoff_field() if hub.season.phase == Season.PHASE_REGULAR else []
	var seed := field.find(team)
	var where := ("[color=#22c55e]SEED %d[/color]" % (seed + 1)) if seed >= 0 else ("[color=#ef4444]OUTSIDE[/color]" if hub.season.phase == Season.PHASE_REGULAR else "-")
	return "[color=#8b97ab]%s[/color]%s[color=#8b97ab]YOU[/color] %s  %s%s[color=#8b97ab]PLAYOFF SPOTS[/color] %d" % [
		hub.season.week_label(clampi(hub.season.week, 1, hub.season.total_weeks())).to_upper(), dot, hub.season.record_text(team), where, dot, hub.season.playoff_teams]


## Standings: four division cards in a 2x2 grid (or one whole-league table).
func _league_standings() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	var field := hub.season.playoff_field()
	var seeds := {}
	for i in field.size():
		seeds[field[i]] = i + 1
	var n_div := hub.season.divisions().size() if hub.season.has_divisions() else 0
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	if n_div > 0:
		for o in [["div", "Divisions"], ["league", "Whole league"]]:
			var val: String = o[0]
			var b := hub.pages._seg(o[1], hub.pages.standings_view == val, func():
				hub.pages.standings_view = val
				_fill_league_box(), 15)
			b.custom_minimum_size.x = 150
			nav.add_child(b)
	var key := UiKit.rich("[color=%s]■[/color] [color=#8b97ab]division leader[/color]    [color=%s]■[/color] [color=#8b97ab]wild card[/color]" % [
		UiKit.hex(UiKit.ACCENT), UiKit.hex(UiKit.INFO)], 14)
	key.autowrap_mode = TextServer.AUTOWRAP_OFF
	key.fit_content = true
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nav.add_child(key)
	v.add_child(nav)
	if n_div == 0 or hub.pages.standings_view == "league":
		v.add_child(hub.pages._standings_table(hub.season.standings(), seeds, false))
		return v
	var grid := GridContainer.new()
	grid.name = "DivisionGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	for d in hub.season.divisions():
		grid.add_child(_division_card(d, seeds, n_div))
	v.add_child(grid)
	return v


func _division_card(div: String, seeds: Dictionary, n_div: int) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := UiKit.flat(Color(0, 0, 0, 0.28), 4, 1, Color(1, 1, 1, 0.06))
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	card.add_child(col)
	var cols := [["W-L", 70], ["GW-GL", 80], ["DIFF", 60], ["STRK", 60], ["SEED", 70]]
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var dl := UiKit.display(div.to_upper() + " DIVISION", 19, Color.WHITE, true)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(dl)
	for c in cols:
		var l := UiKit.label(c[0], 12, UiKit.MUTED)
		l.custom_minimum_size.x = c[1]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		head.add_child(l)
	col.add_child(head)
	var rows: Array = hub.season.division_standings(div)
	for i in rows.size():
		var r: StandingRow = rows[i]
		var t := r.team
		var seed := int(seeds.get(t, 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var bar := ColorRect.new()
		bar.color = t.color
		bar.custom_minimum_size = Vector2(4, 0)
		row.add_child(bar)
		var rk := UiKit.label(str(i + 1), 15, UiKit.MUTED)
		rk.custom_minimum_size.x = 18
		rk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rk.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(rk)
		var logo := UiKit.team_logo(t, 30)
		logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(logo)
		var nm := UiKit.label(t.name, 17, Color.WHITE if seed > 0 else UiKit.TEXT)
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(nm)
		var gd := r.game_diff()
		var seed_col := UiKit.ACCENT if seed > 0 and seed <= n_div else (UiKit.INFO if seed > 0 else UiKit.MUTED)
		var vals := [["%d-%d" % [r.wins, r.losses], Color.WHITE], ["%d-%d" % [r.games_won, r.games_lost], UiKit.TEXT],
			["%+d" % gd, UiKit.GOOD if gd > 0 else (UiKit.BAD if gd < 0 else UiKit.MUTED)],
			[r.streak, UiKit.GOOD if r.streak.begins_with("W") else (UiKit.BAD if r.streak.begins_with("L") else UiKit.MUTED)],
			[("%d %s" % [seed, "DIV" if seed <= n_div else "WC"]) if seed > 0 else "-", seed_col]]
		for k in vals.size():
			var l := UiKit.label(vals[k][0], 16, vals[k][1])
			l.custom_minimum_size.x = cols[k][1]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(l)
		var b := hub.pages._click_wrap(row, func(): hub.open(t.name, func(): return hub.pages.team_roster(t)), 42)
		b.name = "Div_%s_%d" % [div, i]
		if t.user_controlled:
			b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.MINE, 6, 2, UiKit.ACCENT.darkened(0.15)))
		col.add_child(b)
	return card


## Scores: one week of results (or fixtures) with week arrows.
func _league_scores() -> Control:
	var w := hub.league_week if hub.league_week > 0 else hub._last_week_with_results()
	w = clampi(w, 1, hub.season.total_weeks())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	for d in [["< Prev week", -1], ["Next week >", 1]]:
		var dir: int = d[1]
		var b := UiKit.button(d[0], func():
			hub.league_week = clampi(w + dir, 1, hub.season.total_weeks())
			_fill_league_box(), 15)
		UiKit.style_skewed(b)
		b.disabled = (w <= 1) if dir < 0 else (w >= hub.season.total_weeks())
		nav.add_child(b)
		if dir < 0:
			var lbl := UiKit.display(hub.season.week_label(w).to_upper(), 22, Color.WHITE, true)
			lbl.custom_minimum_size.x = 240
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			nav.add_child(lbl)
	v.add_child(nav)
	var matches: Array = hub.season.matches_for_week(w)
	for m in matches:
		v.add_child(hub.pages._score_line(m))
	var byes: Array = hub.season.bye_teams(w)
	if not byes.is_empty():
		v.add_child(UiKit.label("BYE: %s" % ", ".join(PackedStringArray(byes.map(func(t: Team): return t.name))), 15, UiKit.MUTED))
	return v


func _league_playoffs() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.add_child(hub.pages.bracket_view(false))
	var more := UiKit.button("Full playoff picture", func(): hub.open("Playoff Picture", hub.pages.playoffs), 14)
	UiKit.style_skewed(more)
	more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(more)
	return v


## A row of cards, padded with empty slots to `cols` so it lines up with the row above.
func _card_row(row_name: String, cards: Array, cols: int) -> Control:
	var row := HBoxContainer.new()
	row.name = row_name
	row.add_theme_constant_override("separation", 14)
	var n := 0
	for c in cards:
		row.add_child(c)
		UiKit.fade_in(c, 0.04 * n, 0.25)
		n += 1
	for i in range(cards.size(), cols):
		var pad := Control.new()
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pad)
	return row
