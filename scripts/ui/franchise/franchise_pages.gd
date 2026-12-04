class_name FranchisePages
extends RefCounted
## Detail page builders for the franchise hub. Each returns a Control that the hub wraps in a
## titled, scrollable frame. Pages read Season state fresh every time they are built.

var hub: Control  # hub.gd; a Node, so no RefCounted cycle


func _season() -> Season:
	return hub.season


func _vbox(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


## Section label: short titles ("EAST DIVISION") in the broadcast face, long notes as muted text.
func _section(text: String) -> Label:
	if text.length() <= 40 and not text.contains("  -  "):
		return UiKit.display(text.to_upper(), 21, UiKit.TEXT)
	return UiKit.label(text, 15, UiKit.MUTED)


## Segmented toggle button: the active option is the slanted accent button.
func _seg(text: String, active: bool, cb: Callable, size := 16) -> Button:
	var b := UiKit.button(text, cb, size)
	if active:
		UiKit.style_primary(b)
	else:
		UiKit.style_skewed(b)
	return b


func _row(sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


# --- standings / schedule / scores ------------------------------------------------

## "div" = one table per division, "league" = the whole league in one table.
var standings_view := "div"


func standings() -> Control:
	var s := _season()
	var v := _vbox()
	var field := s.playoff_field()
	var seeds := {}
	for i in field.size():
		seeds[field[i]] = i + 1
	var n_div := s.divisions().size()
	if s.has_divisions():
		var nav := _row()
		for o in [["div", "Divisions"], ["league", "Whole league"]]:
			var val: String = o[0]
			var b := _seg(o[1], standings_view == val, func():
				standings_view = val
				hub.replace("Standings", standings), 15)
			b.custom_minimum_size.x = 150
			nav.add_child(b)
		v.add_child(nav)
		v.add_child(_section("%d SEASON" % s.year))
		if standings_view == "div":
			for d in s.divisions():
				v.add_child(_section(d.to_upper() + " DIVISION"))
				v.add_child(_standings_table(s.division_standings(d), seeds, true))
		else:
			v.add_child(_standings_table(s.standings(), seeds, false))
	else:
		v.add_child(_section("%s  -  %d SEASON" % [Season.DIVISION_NAME.to_upper(), s.year]))
		v.add_child(_standings_table(s.standings(), seeds, false))
	return v


## One standings table. `div_rank`: number rows within the table instead of league rank.
func _standings_table(table_rows: Array, seeds: Dictionary, div_rank: bool) -> Control:
	var s := _season()
	var rows: Array = []
	var hl := {}
	var colors := {}
	var n_div := s.divisions().size() if s.has_divisions() else 0
	for i in table_rows.size():
		var r: StandingRow = table_rows[i]
		var seed := int(seeds.get(r.team, 0))
		var seed_text := "-"
		if seed > 0:
			seed_text = "%d%s" % [seed, (" DIV" if seed <= n_div else " WC") if n_div > 0 else ""]
		rows.append([i + 1 if div_rank else r.rank, r.team, r.wins, r.losses, "%.3f" % r.win_pct(),
			"%d-%d" % [r.div_wins, r.div_losses] if n_div > 0 else "-", r.games_won, r.games_lost,
			("%+d" % r.game_diff()), ("%+d" % r.point_diff()), r.streak, r.last5 if r.last5 != "" else "-", r.team.team_ovr(), seed_text])
		if r.team.user_controlled:
			hl[i] = UiKit.MINE
		colors[i] = {0: Color.WHITE if seed > 0 else UiKit.MUTED, 8: UiKit.GOOD if r.game_diff() > 0 else (UiKit.BAD if r.game_diff() < 0 else UiKit.TEXT),
			13: UiKit.ACCENT if seed > 0 and seed <= n_div else (UiKit.INFO if seed > 0 else UiKit.MUTED)}
	return UiKit.table(["#", "TEAM", "W", "L", "PCT", "DIV", "GW", "GL", "G DIFF", "PTS DIFF", "STRK", "LAST 5", "OVR", "SEED"], rows,
		[30, 250, 44, 44, 64, 56, 44, 44, 64, 76, 56, 80, 46, 70], hl, colors,
		func(i: int):
			var t: Team = (table_rows[i] as StandingRow).team
			hub.open(t.name, func(): return team_roster(t)))


func schedule() -> Control:
	var s := _season()
	var team := s.user_team()
	var v := _vbox()
	v.add_child(_section("%s  -  %d SCHEDULE" % [team.name.to_upper(), s.year]))
	var rows: Array = []
	var colors := {}
	var hl := {}
	var targets: Array = []
	for w in range(1, s.total_weeks() + 1):
		var m: ScheduledMatch = null
		for x in s.matches_for_week(w):
			if x.involves(team):
				m = x
		if m == null:
			if s.is_bye(team, w):
				rows.append([s.week_label(w), "BYE", "", "", ""])
				colors[rows.size() - 1] = {1: UiKit.MUTED}
				targets.append(null)
			continue
		var opp := m.opponent_of(team)
		var res := "-"
		if m.is_played():
			res = "%s %d-%d" % ["W" if m.winner() == team else "L", m.games_for(team), m.games_for(opp)]
			colors[rows.size()] = {4: UiKit.GOOD if m.winner() == team else UiKit.BAD}
		rows.append([s.week_label(w), ("vs " if m.home == team else "@ ") + opp.name, s.record_text(opp), opp.team_ovr(), res])
		if w == s.week:
			hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
		targets.append(m)
	v.add_child(UiKit.table(["WEEK", "OPPONENT", "OPP REC", "OPP OVR", "RESULT"], rows, [130, 300, 90, 90, 110], hl, colors,
		func(i: int):
			var m: ScheduledMatch = targets[i]
			if m == null:
				return
			if m.is_played():
				hub.open("Match Recap", func(): return recap(m))
			else:
				hub.open("Match Preview", func(): return preview(m))))
	return v


## The open page's own title (paging keeps it), or `fallback` when shown inline.
func _page_title(fallback: String) -> String:
	return hub.page_stack[-1]["title"] if not hub.page_stack.is_empty() else fallback


func scores(w: int) -> Control:
	var s := _season()
	w = clampi(w, 1, s.total_weeks())
	var v := _vbox()
	var nav := _row()
	var prev := UiKit.button("< Prev week", func(): hub.replace(_page_title("League Schedule"), func(): return scores(w - 1)))
	prev.disabled = w <= 1
	nav.add_child(prev)
	var lbl := UiKit.label(s.week_label(w).to_upper(), 24, Color.WHITE)
	lbl.custom_minimum_size.x = 220
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav.add_child(lbl)
	var next := UiKit.button("Next week >", func(): hub.replace(_page_title("League Schedule"), func(): return scores(w + 1)))
	next.disabled = w >= s.total_weeks()
	nav.add_child(next)
	v.add_child(nav)

	var matches: Array = s.matches_for_week(w)
	if matches.is_empty():
		v.add_child(UiKit.label("Matchups not set yet - decided by earlier playoff results.", 16, UiKit.MUTED))
	for m in matches:
		v.add_child(_score_card(m))
	var byes: Array = s.bye_teams(w)
	if not byes.is_empty():
		v.add_child(UiKit.label("BYE: %s" % ", ".join(PackedStringArray(byes.map(func(t: Team): return t.name))), 15, UiKit.MUTED))
	return v


func _score_card(m: ScheduledMatch) -> Button:
	var s := _season()
	var body := ""
	for t in [m.away, m.home]:
		var won: bool = m.is_played() and m.winner() == t
		body += "%s[color=%s]%s  %s[/color]   [color=%s]%s[/color]\n" % [UiKit.logo_bb(t, 26),
			"white" if (won or not m.is_played()) else "#8b97ab", t.abbrev, UiKit.esc(t.name), UiKit.hex(UiKit.ACCENT),
			str(m.games_for(t)) if m.is_played() else s.record_text(t)]
	if m.is_played():
		var mvp := _soldier(m.result.mvp_id)
		body += "Final  -  %s  -  MVP %s" % [_games_brief(m.result), UiKit.esc(mvp.short_name()) if mvp else "-"]
	else:
		body += "Upcoming  -  %s" % m.stage
	var accent := m.home.color if not m.is_played() else m.winner().color
	return UiKit.tile("%s @ %s" % [m.away.abbrev, m.home.abbrev], body, Vector2(560, 160), accent,
		func():
			if m.is_played():
				hub.open("Match Recap", func(): return recap(m))
			else:
				hub.open("Match Preview", func(): return preview(m)))


## "TDM 50-41, KOTH 1:12-2:00, SD 4-2" (home side first).
func _games_brief(r: MatchResult) -> String:
	var parts: Array[String] = []
	for g in r.games:
		parts.append("%s %s" % [MatchEngine.MODE_SHORT[g["mode"]], MatchResult.game_score_text(g)])
	return ", ".join(parts)


func week_results(label: String, played: Array) -> Control:
	var s := _season()
	var v := _vbox()
	var team := s.user_team()
	var mine: ScheduledMatch = null
	for m in played:
		if m.involves(team):
			mine = m
	if mine:
		v.add_child(match_summary(mine, team))
		var wp := _row(16)
		wp.alignment = BoxContainer.ALIGNMENT_CENTER
		wp.add_child(_box_pane(mine, mine.away, "AWAY"))
		wp.add_child(_box_pane(mine, mine.home, "HOME"))
		v.add_child(wp)
		v.add_child(_pbp_button(mine))
	elif played.is_empty():
		v.add_child(FrontEnd.empty_note("Nothing to play."))
	else:
		v.add_child(UiKit.label("Bye week - your squad trained.", 22, Color.WHITE))
	if not s.last_injuries.is_empty():
		v.add_child(_section("INJURIES THIS WEEK"))
		for inj in s.last_injuries:
			var so: Soldier = inj["soldier"]
			var t: Team = inj["team"]
			v.add_child(UiKit.label("%s  %s  -  %s, out %d wk" % [t.abbrev, so.full_name(), inj["name"], inj["weeks"]],
				17, UiKit.BAD if t.user_controlled else UiKit.TEXT))
	if not played.is_empty():
		var potw := SeasonReview.player_of_week(s, (played[0] as ScheduledMatch).week)
		if not potw.is_empty():
			v.add_child(_potw_banner(potw, label))
	v.add_child(_section("AROUND THE LEAGUE  -  %s" % label.to_upper()))
	for m in played:
		v.add_child(_score_line(m))
	if s.champion and s.phase == Season.PHASE_OFFSEASON:
		v.add_child(UiKit.rich("[font_size=30][color=#f59e0b]%s are the %d champions![/color][/font_size]" % [UiKit.esc(s.champion.name), s.year], 18))
		var ret := s.retirements_in(s.year)
		if not ret.is_empty():
			v.add_child(UiKit.button("%d retirement%s announced - view" % [ret.size(), "" if ret.size() == 1 else "s"], hub.open_retirements, 15))
		v.add_child(UiKit.button("Re-sign your expiring players", hub.open_resign, 15))
	if not s.last_signings.is_empty():
		v.add_child(_section("FREE-AGENT SIGNINGS"))
		v.add_child(_signings_table(s.last_signings))
	return v


## One-line result: away logo/name, the series score, home name/logo, then the game scores.
## The user's match is tinted. Click for the recap (or the preview when unplayed).
func _score_line(m: ScheduledMatch) -> Button:
	var played := m.is_played()
	var row := _row(10)
	var side := func(t: Team, right: bool) -> Control:
		var won: bool = played and m.winner() == t
		var l := UiKit.label(t.name, 17, Color.WHITE if (won or not played) else UiKit.MUTED)
		l.custom_minimum_size.x = 230
		l.clip_text = true
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if right else HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		return l
	row.add_child(UiKit.team_logo(m.away, 30))
	row.add_child(side.call(m.away, false))
	var mid := UiKit.label(("%d  -  %d" % [m.games_for(m.away), m.games_for(m.home)]) if played else "@", 20, UiKit.ACCENT)
	mid.custom_minimum_size.x = 80
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(mid)
	row.add_child(side.call(m.home, true))
	row.add_child(UiKit.team_logo(m.home, 30))
	var info := ""
	if played:
		var mvp := _soldier(m.result.mvp_id)
		info = "%s   -   MVP %s" % [_games_brief(m.result), mvp.short_name() if mvp else "-"]
	else:
		info = "%s  -  %s" % [_season().week_label(m.week), m.stage]
	var il := UiKit.label(info, 14, UiKit.MUTED)
	il.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(il)
	var b := _click_wrap(row, func():
		if m.is_played():
			hub.open("Match Recap", func(): return recap(m))
		else:
			hub.open("Match Preview", func(): return preview(m)), 42)
	b.custom_minimum_size.x = 1100
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var mine := m.involves(_season().user_team())
	b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.MINE if mine else UiKit.PANEL, 6, 2 if mine else 0, UiKit.ACCENT.darkened(0.15)))
	return b


# --- match preview / recap -----------------------------------------------------------

## The match's weather chip under a header line: this week's unplayed fixtures (the forecast is a
## surprise until match week) and played ones (what it was). Nothing when clear.
func _add_weather_chip(parent: Control, m: ScheduledMatch) -> void:
	if not m.is_played() and m.week != _season().week:
		return
	var chip := UiKit.weather_chip(m.shown_weather())
	if chip == null:
		return
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(chip)


## Pre-match screen for the user's fixture: both starting fives side by side, Watch or Sim.
func matchup(m: ScheduledMatch) -> Control:
	var s := _season()
	var v := _vbox(18)
	v.add_child(UiKit.label("%s  -  AT %s  -  BEST OF 3:  TDM  -  KING OF THE HILL  -  TDM SUDDEN DEATH" % [s.week_label(m.week).to_upper(), m.field().venue.to_upper()], 16, UiKit.MUTED))
	_add_weather_chip(v, m)
	var h := _row(20)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(_matchup_side(m.away, "AWAY"))
	var vs := UiKit.label("@", 54, UiKit.MUTED)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vs.custom_minimum_size.x = 90
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(vs)
	h.add_child(_matchup_side(m.home, "HOME"))
	v.add_child(h)
	var btns := _row(20)
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	var watch := UiKit.primary_button("WATCH", func(): hub.watch_match(m), 26)
	watch.custom_minimum_size = Vector2(260, 64)
	watch.tooltip_text = "Watch the match live (3D broadcast or tactical map, see Settings)."
	if s.player_mode:
		var why: String = hub.play_block_reason(m)
		var play := UiKit.primary_button("PLAY", func(): hub.play_match(m), 26)
		play.name = "PlayButton"
		play.custom_minimum_size = Vector2(260, 64)
		play.disabled = why != ""
		play.tooltip_text = why if why != "" else "Play your soldier first person in the 3D match. The result counts; Esc to pause or sim the rest."
		btns.add_child(play)
	btns.add_child(watch)
	var sim := UiKit.button("SIM", hub.sim_week, 26)
	UiKit.style_skewed(sim)
	sim.custom_minimum_size = Vector2(260, 64)
	sim.tooltip_text = "Simulate the match instantly and go to the week's results."
	btns.add_child(sim)
	v.add_child(btns)
	return v


func _matchup_side(t: Team, tag: String) -> Control:
	var s := _season()
	var p := UiKit.panel(UiKit.PANEL, 14)
	p.custom_minimum_size.x = 560
	var col := _vbox(8)
	p.add_child(col)
	var head := _row(12)
	var sw := ColorRect.new()
	sw.color = t.color
	sw.custom_minimum_size = Vector2(10, 64)
	head.add_child(sw)
	var names := _vbox(2)
	names.add_child(UiKit.label(tag, 13, UiKit.MUTED))
	names.add_child(UiKit.label(t.name, 28, Color.WHITE))
	names.add_child(UiKit.label("Record %s   -   OVR %d" % [s.record_text(t), t.team_ovr()], 15, UiKit.MUTED))
	head.add_child(names)
	col.add_child(head)
	for sid in t.scheme.slot_ids():
		var so: Soldier = t.lineup[sid]
		var r := _row(12)
		r.add_child(Portrait.new(so, 56, t.color, t))
		var nv := _vbox(0)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nv.add_child(UiKit.label(so.tag(), 20, Color.WHITE))
		nv.add_child(UiKit.label("%s  -  %s" % [t.scheme.label_for_slot(sid), so.full_name()], 14, UiKit.MUTED))
		r.add_child(nv)
		var ovr: int = t.ovr_in_slot(so, sid)
		var o := UiKit.label(str(ovr), 26, UiKit.ovr_color(ovr))
		o.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(o)
		var pick := so
		col.add_child(_click_wrap(r, func(): open_player(pick), 64))
	return p


## Wraps `content` in a flat button (content ignores the mouse) so the whole row is clickable.
func _click_wrap(content: Control, cb: Callable, height: float) -> Button:
	var b := Button.new()
	UiKit.style_button(b, Color(0, 0, 0, 0), UiKit.ACCENT, 6)
	b.add_theme_stylebox_override("normal", UiKit.flat(Color(0, 0, 0, 0), 6))
	b.add_theme_stylebox_override("hover", UiKit.flat(UiKit.PANEL_HI, 6, 2, UiKit.ACCENT.darkened(0.3)))
	b.custom_minimum_size.y = height
	UiKit._hook_pop(b)
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 4
	content.offset_right = -8
	_ignore_mouse(content)
	b.add_child(content)
	b.pressed.connect(cb)
	return b


func _ignore_mouse(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in c.get_children():
		if ch is Control:
			_ignore_mouse(ch)

func preview(m: ScheduledMatch) -> Control:
	var s := _season()
	var v := _vbox(8)
	var meta := _row(14)
	meta.add_child(UiKit.label("%s  -  %s" % [s.week_label(m.week).to_upper(), "at %s (%s)" % [m.field().venue, m.home.name]], 16, UiKit.MUTED))
	v.add_child(meta)
	_add_weather_chip(v, m)
	var h := _row(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var side := func(t: Team) -> Control:
		var col := _vbox(6)
		col.custom_minimum_size.x = 410
		var head := _row(12)
		head.add_child(UiKit.team_logo(t, 64))
		var hv := _vbox(0)
		hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hv.add_child(UiKit.display(t.name.to_upper(), 28, Color.WHITE))
		hv.add_child(UiKit.label("Record %s   -   OVR %d" % [s.record_text(t), t.team_ovr()], 15, UiKit.MUTED))
		var opp: Team = m.home if t == m.away else m.away
		var edge: float = t.scheme.edge_vs(opp.scheme)
		var sl := UiKit.label("Scheme: %s%s" % [t.scheme.display_name,
			("   (%s)" % ("edge" if edge > 0 else "disadvantage")) if edge != 0.0 else ""],
			15, UiKit.GOOD if edge > 0 else (UiKit.BAD if edge < 0 else UiKit.MUTED))
		sl.tooltip_text = "%s vs %s\n%s" % [t.scheme.display_name, opp.scheme.display_name, t.scheme.blurb()]
		sl.mouse_filter = Control.MOUSE_FILTER_PASS
		hv.add_child(sl)
		head.add_child(hv)
		col.add_child(head)
		var rows: Array = []
		var colors := {}
		var starters: Array = []
		for sid in t.scheme.slot_ids():
			var so: Soldier = t.lineup[sid]
			var ovr: int = t.ovr_in_slot(so, sid)
			colors[rows.size()] = {2: UiKit.ovr_color(ovr)}
			rows.append([sid, so.full_name(), ovr])
			starters.append(so)
		col.add_child(UiKit.table(["SLOT", "STARTER", "OVR"], rows, [56, 230, 56], {}, colors, func(i: int): open_player(starters[i])))
		return col
	h.add_child(side.call(m.away))
	var cmp := _vbox(8)
	cmp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cmp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cap := UiKit.label("%s  vs  %s  -  PER GAME (LEAGUE RANK)" % [m.away.abbrev, m.home.abbrev], 14, UiKit.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cmp.add_child(cap)
	for row in hub.compare_rows(m.away, m.home):
		cmp.add_child(hub.compare_bar(row, UiKit.accent_of(m.away), UiKit.accent_of(m.home)))
	h.add_child(cmp)
	h.add_child(side.call(m.home))
	v.add_child(h)
	if not m.is_played() and m.week == s.week and m.involves(s.user_team()):
		var play := UiKit.primary_button("Play %s  >>" % s.week_label(m.week), hub.advance, 22)
		UiKit.dock_footer(v, UiKit.nav_footer(play))
	return v


## Full recap: the summary (score, games, both fives), play-by-play button, then full box scores.
var _recap_full := false


func recap(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := _vbox(8)
	var user := _season().user_team()
	v.add_child(match_summary(m, user if m.involves(user) else null))
	_add_weather_chip(v, m)
	for rec: Dictionary in m.records:
		v.add_child(UiKit.label(_record_banner(rec), 16, UiKit.ACCENT))
	var modes := _row(6)
	for o in [[false, "Summary"], [true, "Full Box Score"]]:
		var want: bool = o[0]
		var b := Button.new()
		b.text = String(o[1]).to_upper()
		b.custom_minimum_size = Vector2(0, 32)
		UiKit.style_tab(b, _recap_full == want, 16)
		b.pressed.connect(func():
			_recap_full = want
			hub.refresh_current())
		modes.add_child(b)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_child(sp)
	modes.add_child(_pbp_button(m))
	v.add_child(modes)
	if not _recap_full:
		var panes := _row(16)
		panes.alignment = BoxContainer.ALIGNMENT_CENTER
		panes.add_child(_box_pane(m, m.away, "AWAY"))
		panes.add_child(_box_pane(m, m.home, "HOME"))
		v.add_child(panes)
		return v
	for t in [m.away, m.home]:
		v.add_child(_section("%s BOX SCORE" % t.name.to_upper()))
		var rows: Array = []
		var colors := {}
		var ids: Array = []
		var players: Array = []
		for sid in r.box:
			if r.box[sid]["team"] == r.teams.find(t):
				ids.append(sid)
		ids.sort_custom(func(a, b): return MatchResult.impact(r.box[a]) > MatchResult.impact(r.box[b]))
		for sid in ids:
			var line: Dictionary = r.box[sid]
			var so := _soldier(sid)
			var hit: float = 100.0 * line["hits"] / max(1, line["shots"])
			players.append(so)
			if sid == r.mvp_id:
				colors[rows.size()] = {1: UiKit.ACCENT}
			rows.append([line["slot"], (so.tag() if so else "?") + (" (MVP)" if sid == r.mvp_id else ""),
				line["kills"], line["deaths"], line["assists"], line.get("saves", 0), line.get("wipes", 0),
				MatchEngine._fmt_secs(line.get("hill_s", 0.0)), line.get("caps", 0), int(line["damage"]), "%d%%" % hit,
				line["headshots"], line["clutches"]])
		v.add_child(UiKit.table(["SLOT", "PLAYER", "K", "D", "A", "SAVES", "WIPES", "HILL", "CAPS", "DMG", "HIT%", "HS", "CLUTCH"], rows,
			[60, 220, 40, 40, 40, 56, 56, 56, 50, 60, 56, 40, 60], {}, colors, func(i: int):
				if players[i] != null:
					open_player(players[i])))
	return v


## One line for a league record broken in a match: who, how much, and what it passed.
func _record_banner(rec: Dictionary) -> String:
	var text := "LEAGUE RECORD  -  %s: %s %s" % [rec["name"], StatRegistry.format(rec, rec["value"]), rec["noun"]]
	if rec["phase"] == StatRegistry.PHASE_PLAYOFFS:
		text += "  (playoff record)"
	var prev: Dictionary = rec["previous"]
	if not prev.is_empty():
		text += "  -  previous %s" % StatRegistry.format(rec, prev["value"])
	return text


func _pbp_button(m: ScheduledMatch) -> Button:
	var b := UiKit.button("Play-by-Play  >>", func(): hub.open("Play-by-Play", func(): return play_by_play(m)), 17)
	b.custom_minimum_size = Vector2(220, 36)
	return b


## Score header (series score, game-by-game strip) over the two starting fives side by side,
## away on the left and home on the right. `persp` (the user's team) adds VICTORY / DEFEAT.
func match_summary(m: ScheduledMatch, persp: Team = null) -> Control:
	var r := m.result
	var s := _season()
	var v := _vbox(8)
	var top_text := "%s   -   FINAL" % s.week_label(m.week).to_upper()
	if persp != null:
		var won := m.winner() == persp
		top_text = "[color=%s][b]%s[/b][/color]   [color=#8b97ab]%s[/color]" % [UiKit.hex(UiKit.GOOD if won else UiKit.BAD), "VICTORY" if won else "DEFEAT", top_text]
	else:
		top_text = "[color=#8b97ab]%s[/color]" % top_text
	var verdict := UiKit.rich("[center][font_size=20]%s[/font_size][/center]" % top_text, 18)
	v.add_child(verdict)
	if persp != null:
		Fx.stamp(verdict, 0.9, 1.25)
	var card := PanelContainer.new()
	var csb := UiKit.flat(UiKit.PANEL, 2, 1, Color(1, 1, 1, 0.1))
	csb.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", csb)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	var bd := UiKit.backdrop(UiKit.banner_of(m.away), UiKit.banner_of(m.home), true, UiKit.ACCENT)
	bd.two_tone = true
	bd.mid = UiKit.PANEL.darkened(0.3)
	card.add_child(bd)
	var head := _row(26)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(_summary_side(m, m.away, "AWAY"))
	var sc := UiKit.display("%d  -  %d" % [m.games_for(m.away), m.games_for(m.home)], 60, Color.WHITE, true)
	sc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sc.size_flags_vertical = Control.SIZE_FILL
	sc.custom_minimum_size.x = 220
	sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Fx.count_pair(sc, m.games_for(m.away), m.games_for(m.home), "%d  -  %d", 0.7, 0.25)
	head.add_child(sc)
	head.add_child(_summary_side(m, m.home, "HOME"))
	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_top", 8)
	hm.add_theme_constant_override("margin_bottom", 8)
	hm.add_child(head)
	card.add_child(hm)
	v.add_child(card)

	# Game-by-game strip (sudden death also lists its rounds).
	var strip := _row(10)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	for g in r.games:
		var winner_team: Team = r.teams[g["winner"]]
		var p := UiKit.panel(winner_team.color.darkened(0.45), 10)
		Fx.reveal(p, 0.5 + 0.18 * float(g["number"] - 1))
		var col := _vbox(4)
		col.add_child(UiKit.label("GAME %d  -  %s" % [g["number"], MatchEngine.mode_name(g["mode"]).to_upper()], 13, UiKit.MUTED))
		col.add_child(UiKit.label("%s %s %s" % [m.away.abbrev, MatchResult.game_score_text(g, r.teams[0] != m.away), m.home.abbrev], 22, Color.WHITE))
		var sub := "%s win  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		if g["mode"] == MatchEngine.MODE_KOTH:
			sub = "%s win  -  hold time  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		col.add_child(UiKit.label(sub, 13, Color.WHITE))
		if not g["rounds"].is_empty():
			var rounds := _row(4)
			for rd in g["rounds"]:
				var rp := UiKit.panel(r.teams[rd["winner"]].color.darkened(0.2), 4)
				rp.add_child(UiKit.label("R%d %s" % [rd["number"], r.teams[rd["winner"]].abbrev], 12, Color.WHITE))
				rounds.add_child(rp)
			col.add_child(rounds)
		p.add_child(col)
		strip.add_child(p)
	v.add_child(strip)
	return v


func _summary_side(m: ScheduledMatch, t: Team, tag: String) -> Control:
	var col := _vbox(0)
	col.custom_minimum_size.x = 300
	var logo := UiKit.team_logo(t, 52)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(logo)
	var won := m.winner() == t
	var n := UiKit.display(t.name.to_upper(), 24, Color.WHITE if won else Color(1, 1, 1, 0.6))
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(n)
	var rec := UiKit.label("%s   ·   %s" % [tag, _season().record_text(t)], 15, Color(1, 1, 1, 0.7))
	rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(rec)
	return col


const _PANE_STATS := [["K", "kills"], ["D", "deaths"], ["K/D", "kd"], ["A", "assists"], ["DMG", "damage"], ["HIT%", "hit"], ["HS", "headshots"], ["HILL", "hill_s"]]

## One team's players in the match (by impact, MVP marked) with their key stats; rows open the card.
func _box_pane(m: ScheduledMatch, t: Team, tag: String) -> Control:
	var r := m.result
	var ti := r.teams.find(t)
	var won := m.winner() == t
	var p := PanelContainer.new()
	var sb := UiKit.flat(UiKit.MINE if t.user_controlled else UiKit.PANEL, 4, 2, (UiKit.ACCENT.darkened(0.15) if t.user_controlled else UiKit.LINE))
	sb.border_width_top = 5
	sb.border_color = UiKit.accent_of(t) if not t.user_controlled else UiKit.ACCENT
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = 650
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := _vbox(2)
	p.add_child(col)
	var head := _row(10)
	head.add_child(UiKit.team_logo(t, 32))
	var hv := _vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UiKit.display(t.name.to_upper(), 20, Color.WHITE))
	hv.add_child(UiKit.label("%s   -   %s" % [tag, "WIN" if won else "LOSS"], 13, UiKit.GOOD if won else UiKit.BAD))
	head.add_child(hv)
	var gw := UiKit.label(str(m.games_for(t)), 28, UiKit.GOOD if won else UiKit.MUTED)
	gw.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(gw)
	col.add_child(head)
	var hdr := _row(4)
	var pad := Control.new()
	pad.custom_minimum_size.x = 266
	hdr.add_child(pad)
	for c in _PANE_STATS:
		var hl := UiKit.label(c[0], 12, UiKit.MUTED)
		hl.custom_minimum_size.x = 50
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hdr.add_child(hl)
	col.add_child(hdr)
	# Every player who appeared (starters and substitutes), best impact first, in a scroll list of their own.
	var rows_box := _vbox(2)
	var scroll := ScrollContainer.new()
	scroll.name = "PlayersScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(float(box_rows(r, ti).size()), float(BOX_VISIBLE_ROWS)) * 44.0
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows_box)
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	for pu: Dictionary in box_rows(r, ti):
		var sid: int = pu["id"]
		var line: Dictionary = pu["line"]
		var so := _soldier(sid)
		var row := _row(4)
		if so != null:
			row.add_child(Portrait.new(so, 34, t.color, t))
		else:
			var gap := Control.new()
			gap.custom_minimum_size.x = 34
			row.add_child(gap)
		var nv := _vbox(0)
		nv.custom_minimum_size.x = 224
		nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var nl := UiKit.label(so.tag() if so else "?", 17, UiKit.ACCENT if sid == r.mvp_id else Color.WHITE)
		nl.clip_text = true
		nv.add_child(nl)
		nv.add_child(UiKit.label("%s%s%s" % [line["slot"], "   -   SUB" if not pu["starter"] else "", "   -   MVP" if sid == r.mvp_id else ""], 12, UiKit.ACCENT if sid == r.mvp_id else UiKit.MUTED))
		row.add_child(nv)
		for c in _PANE_STATS:
			var key: String = c[1]
			var txt := ""
			match key:
				"hit":
					txt = "%d%%" % roundi(100.0 * line["hits"] / maxf(1.0, line["shots"]))
				"damage":
					txt = str(int(line["damage"]))
				"kd":
					txt = "%.2f" % (float(line.get("kills", 0)) / maxf(1.0, float(line.get("deaths", 0))))
				"hill_s":
					txt = MatchEngine._fmt_secs(line.get("hill_s", 0.0))
				_:
					txt = str(int(line.get(key, 0)))
			var sl := UiKit.label(txt, 16, Color.WHITE)
			sl.custom_minimum_size.x = 50
			sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			sl.size_flags_vertical = Control.SIZE_FILL
			row.add_child(sl)
		if so != null:
			var pick := so
			rows_box.add_child(_click_wrap(row, func(): open_player(pick), 42))
		else:
			rows_box.add_child(row)
	return p


## Rows of a team's post-game list: every player who appeared (r.players_used), ranked by impact (r.top_performers).
## Each {id, soldier, slot, starter, games, minutes, impact, line}.
static func box_rows(r: MatchResult, ti: int) -> Array[Dictionary]:
	return r.top_performers(ti, 1000)


## Rows shown before the post-game list scrolls.
const BOX_VISIBLE_ROWS := 8


## The match event log, game by game.
func play_by_play(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := _vbox(12)
	v.add_child(UiKit.label("%s  -  %s %d  -  %d %s" % [_season().week_label(m.week).to_upper(), m.away.name, m.games_for(m.away), m.games_for(m.home), m.home.name], 18, UiKit.MUTED))
	var pbp := RichTextLabel.new()
	pbp.bbcode_enabled = true
	pbp.fit_content = true
	pbp.focus_mode = Control.FOCUS_ALL
	pbp.add_theme_font_size_override("normal_font_size", 16)
	var psb := UiKit.flat(UiKit.PANEL, 8)
	psb.content_margin_left = 14
	psb.content_margin_right = 14
	psb.content_margin_top = 10
	psb.content_margin_bottom = 10
	pbp.add_theme_stylebox_override("normal", psb)
	pbp.add_theme_stylebox_override("focus", UiKit.flat(Color.TRANSPARENT, 8, 2, UiKit.ACCENT))
	var lines: Array[String] = []
	for e in r.events:
		var t := UiKit.esc(e)
		if e.begins_with("---") or e.begins_with("==="):
			t = "[color=white][b]%s[/b][/color]" % t
		elif e.contains("HEADSHOT"):
			t = "[color=#f59e0b]%s[/color]" % t
		lines.append(t)
	pbp.text = "\n".join(lines)
	v.add_child(pbp)
	return v


# --- team pages --------------------------------------------------------------------

func roster() -> Control:
	return _roster_table(null, func(): hub.page_refresh("Roster", roster))


# --- green team --------------------------------------------------------------------

## Team > Green Team: the development roster (roster-style table) with Call Up buttons, the
## injured list's replacement options and active injury replacements.
func green_team() -> Control:
	var s := _season()
	var team := s.user_team()
	var rebuild := func(): hub.page_refresh("Green Team", green_team)
	var mode := &"green"
	var v := _vbox()
	# The intro paragraph that used to sit here is stashed in HelpText ("team.green_team.intro").
	var err := GreenTeam.user_error(team)
	if err != "":
		v.add_child(UiKit.label(err, 16, UiKit.BAD))
	# Injury list: replacements wanted / in place.
	if s.phase != Season.PHASE_OFFSEASON:
		for inj in GreenTeam.coverable(team):
			var row := _row(12)
			row.add_child(UiKit.rich("[color=#ef4444]INJURED[/color]  [color=white]%s[/color] (%s, %d wks) has no replacement." % [
				UiKit.esc(inj.display_name()), inj.injury_name, inj.injury_weeks], 16))
			var who: Soldier = inj
			var b := UiKit.button("Bring Up Injury Replacement", func(): confirm_cover(who, rebuild), 15)
			b.disabled = team.green_team.all(func(x: Soldier): return GreenTeam.cover_error(s, team, who, x) != "")
			if b.disabled:
				b.tooltip_text = "No Green Team player can cover (injured or send-down already used)."
			row.add_child(b)
			v.add_child(row)
		for c in team.covers():
			var row := _row(12)
			var inj := GreenTeam.covered(team, c)
			row.add_child(UiKit.rich("[color=#38bdf8]INJ REPLACEMENT[/color]  [color=white]%s[/color] is up for %s%s. He goes back down when %s returns (uses his send-down)." % [
				UiKit.esc(c.display_name()), UiKit.esc(inj.display_name()) if inj != null else "an injured teammate",
				" (%d wks left)" % inj.injury_weeks if inj != null else "", "he" if inj != null else "the player"], 16))
			var who: Soldier = c
			var b := UiKit.button("Keep Up for Good", func(): confirm_convert(who, rebuild), 15)
			var cerr := GreenTeam.convert_error(s, team, c)
			b.disabled = cerr != ""
			b.tooltip_text = cerr
			row.add_child(b)
			v.add_child(row)
	if team.green_team.is_empty():
		v.add_child(UiKit.label("The Green Team is empty. Draft picks land here.", 18, UiKit.MUTED))
		return v
	var list := _sorted(team.green_team, mode, team)
	var pane := _player_pane()
	v.add_child(pane)
	_fill_pane(pane, list[0], team)
	var table := _vbox(4)
	table.add_child(_sort_header(mode, _roster_cols(mode), rebuild))
	for so in list:
		var line := _row(8)
		line.add_child(_roster_row(team, so, mode, pane))
		var who: Soldier = so
		var b := UiKit.action_button("Call Up", func(): confirm_call_up(who, rebuild), 15)
		b.custom_minimum_size = Vector2(110, 54)
		var cerr := GreenTeam.call_up_error(s, team, so)
		b.disabled = cerr != ""
		b.tooltip_text = cerr
		line.add_child(b)
		table.add_child(line)
	v.add_child(table)
	return v


## "Call up X?" with what it means: his deal now, the end-of-season negotiation and his send-down.
func confirm_call_up(so: Soldier, after: Callable) -> void:
	var s := _season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	var ask := GreenTeam.projected_ask(so)
	var yrs := Contracts.preferred_years(so)
	if s.phase == Season.PHASE_OFFSEASON and so.contract != null and so.contract.green and not so.contract.is_expiring() and not so.callup_pending:
		lines.append("Offseason call-up: he signs his first pro contract now at [color=white]%s x %d yr%s[/color]." % [Contracts.money(ask), yrs, "" if yrs == 1 else "s"])
	elif so.contract != null and so.contract.green:
		lines.append("He keeps his [color=white]%s[/color] Green Team deal for the rest of this season." % Contracts.money(so.contract.salary))
		lines.append("At season's end he must be re-signed in the [color=white]Call-Ups[/color] section of Re-sign Players (projected ask [color=white]%s / yr[/color]) or he leaves in free agency. That applies even if you send him back down." % Contracts.money(ask))
	else:
		lines.append("He keeps his current contract.")
	if so.send_down_used:
		lines.append("[color=#f59e0b]He has already used his one send-down: once he's up, he can't go back to the Green Team.[/color]")
	elif GreenTeam.send_down_tag(s, team, so) == "AVAIL":
		lines.append("Sending him back down later uses his [color=white]one send-down[/color]. After that he can never go back.")
	lines.append("He takes a main-roster spot (%d / %d after this call-up)." % [team.roster_count() + 1, Team.ROSTER_SIZE])
	if s.phase == Season.PHASE_OFFSEASON and team.roster_count() + 1 > Team.ROSTER_SIZE:
		lines.append("[color=#f59e0b]No roster limit in the offseason, but you must be back to %d before Week 1.[/color]" % Team.ROSTER_SIZE)
	_confirm_modal(_confirm_body("CALL UP %s?" % so.full_name().to_upper(), lines), "Call Up", func():
		var err := GreenTeam.call_up(s, team, so)
		hub.app.toast(err if err != "" else "%s called up to the main roster." % so.full_name())
		if err == "":
			hub.app.stamp("Called up", so.full_name())
		after.call())


## "Send down X?": uses his one send-down; he keeps any call-up negotiation.
func confirm_send_down(so: Soldier, after: Callable) -> void:
	var s := _season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	lines.append("This uses his [color=white]one send-down[/color]. He can never be sent down again.")
	if so.callup_pending:
		lines.append("He was called up this season, so you still negotiate with him at season's end (Call-Ups) or he leaves in free agency.")
	lines.append("Being sent down costs him morale (%d)." % roundi(GreenTeam.SEND_DOWN_MORALE))
	if s.phase != Season.PHASE_OFFSEASON and team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]The Green Team will be over its limit (%d / %d) until you call someone up.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	elif team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]Your Green Team will have %d players. Get it back to %d (call up or release) before Week 1.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	_confirm_modal(_confirm_body("SEND DOWN %s?" % so.full_name().to_upper(), lines), "Send Down", func():
		var err := GreenTeam.send_down(s, team, so)
		hub.app.toast(err if err != "" else "%s sent down to the Green Team." % so.full_name())
		after.call())


## "Sign X to the Green Team?": a free agent joins on a Green Team deal at once (offseason only).
func confirm_green_sign(so: Soldier, after: Callable) -> void:
	var s := _season()
	var team := s.user_team()
	var lines: PackedStringArray = []
	lines.append("He signs a one-year [color=white]%s Green Team deal[/color] right away - no negotiation." % Contracts.money(Contracts.green_salary_for(so)))
	lines.append("He develops on the Green Team (%sx XP, weekly reps) and can be called up any time." % str(GreenTeam.XP_MULT))
	if team.green_team.size() >= Team.GREEN_SIZE:
		lines.append("[color=#f59e0b]Your Green Team will have %d players. Get it back to %d (call up or release) before Week 1.[/color]" % [team.green_team.size() + 1, Team.GREEN_SIZE])
	_confirm_modal(_confirm_body("SIGN %s TO THE GREEN TEAM?" % so.full_name().to_upper(), lines), "Sign", func():
		var err := GreenTeam.sign(s, team, so)
		hub.app.toast(err if err != "" else "%s signed to your Green Team." % so.full_name())
		if err == "":
			hub.app.stamp("Signed", so.full_name() + "  -  Green Team")
		after.call())


## Pick a Green Team player to cover for `injured`, with the injury-replacement rules.
func confirm_cover(injured: Soldier, after: Callable) -> void:
	var s := _season()
	var team := s.user_team()
	var options: Array = team.green_team.filter(func(x: Soldier): return GreenTeam.cover_error(s, team, injured, x) == "")
	if options.is_empty():
		hub.app.toast("No Green Team player can cover for %s." % injured.full_name())
		return
	options.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var lines: PackedStringArray = [
		"He stays up while %s is on the injured list and [color=white]doesn't count[/color] against the %d-man roster." % [injured.full_name(), Team.ROSTER_SIZE],
		"When %s is healthy he goes back down automatically: no new contract, but it [color=white]uses his one send-down[/color]." % injured.short_name(),
		"Want him to stay? Keep him up for good before then (a regular call-up)."]
	var body := _confirm_body("INJURY REPLACEMENT FOR %s" % injured.full_name().to_upper(), lines)
	var pick := OptionButton.new()
	pick.custom_minimum_size = Vector2(420, 44)
	UiKit.style_button(pick)
	for o: Soldier in options:
		pick.add_item("%s  -  %s  OVR %d  POT %s" % [o.display_name(), Scheme.ROLE_NAMES[Scheme.best_role(o.stats)], o.best_ovr(), o.potential_text()])
	body.add_child(pick)
	_confirm_modal(body, "Bring Him Up", func():
		var so: Soldier = options[maxi(0, pick.selected)]
		var err := GreenTeam.cover(s, team, injured, so)
		hub.app.toast(err if err != "" else "%s is up as %s's injury replacement." % [so.full_name(), injured.short_name()])
		after.call())


## Turn an injury replacement into a full call-up.
func confirm_convert(so: Soldier, after: Callable) -> void:
	var s := _season()
	var team := s.user_team()
	var lines: PackedStringArray = [
		"He stays on the main roster for good and takes a roster spot (%d / %d after this)." % [team.roster_count() + 1, Team.ROSTER_SIZE],
		"His send-down stays unused, but he joins the [color=white]Call-Ups[/color] negotiation at season's end (projected ask [color=white]%s / yr[/color]) or leaves in free agency." % Contracts.money(GreenTeam.projected_ask(so))]
	_confirm_modal(_confirm_body("KEEP %s UP?" % so.full_name().to_upper(), lines), "Keep Him Up", func():
		var err := GreenTeam.convert_cover(s, team, so)
		hub.app.toast(err if err != "" else "%s is now a full call-up." % so.full_name())
		after.call())


func _confirm_body(title: String, lines: PackedStringArray) -> VBoxContainer:
	var v := _vbox(10)
	v.custom_minimum_size.x = 620
	v.add_child(UiKit.label(title, 22, Color.WHITE))
	for l in lines:
		var r := UiKit.rich("•  " + l, 16)
		r.custom_minimum_size.x = 620
		v.add_child(r)
	return v


## Player Progression: players who can afford an upgrade on the left; the selected
## one on the right with his stat groups as 0-99 cap bars. Click a group to spend SP on it.
var _prog_sel_id := -1


func progression() -> Control:
	var root := _vbox(8)
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_progression(root)
	return root


## (Re)builds the page in place, so selecting a soldier or spending SP keeps the scroll position.
## `focus_group` refocuses that group's row afterwards (keyboard / gamepad spending).
func _build_progression(root: VBoxContainer, focus_group: StringName = &"") -> void:
	var rebuilt := root.has_meta(&"built")
	root.set_meta(&"built", true)
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	var team := _season().user_team()
	var eligible: Array = team.org().filter(func(x: Soldier): return Progression.can_level_up(x))
	eligible.sort_custom(func(a: Soldier, b: Soldier):
		return a.skill_points > b.skill_points if a.skill_points != b.skill_points else a.id < b.id)
	var ready_n := eligible.filter(func(x: Soldier): return Progression.can_level_up(x)).size()
	var actions := _row()
	var auto := UiKit.button("Auto-Set all (%d can level up)" % ready_n, func():
		var raised := 0
		var players := 0
		for s in team.org():
			if s.skill_points <= 0:
				continue
			var groups: Array = Progression.auto_spend(s, _row_role(team, s))
			if not groups.is_empty():
				players += 1
				raised += groups.size()
		hub.app.toast("Auto-progressed %d players (%d group upgrades)." % [players, raised] if players > 0 else "No skill points could be spent.")
		_build_progression(root))
	auto.disabled = ready_n == 0
	actions.add_child(auto)
	root.add_child(actions)
	if eligible.is_empty():
		# Spent out from this screen: nothing left to do here, so close it.
		if rebuilt:
			hub.call_deferred("go_back")
		root.add_child(UiKit.label("No one can level up right now. Matches and weekly training earn XP; every level banks %d skill points." %
			Progression.SKILL_POINTS_PER_LEVEL, 18, UiKit.MUTED))
		return
	var sel: Soldier = eligible[0]
	for s in eligible:
		if s.id == _prog_sel_id:
			sel = s
	_prog_sel_id = sel.id

	var h := _row(20)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := _vbox(6)
	list.custom_minimum_size.x = 430
	list.add_child(UiKit.label("READY TO LEVEL UP  (%d)" % ready_n, 13, UiKit.MUTED))
	# Only this list scrolls; the detail pane on the right is sized to fit the screen.
	var list_scroll := ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size.x = 446
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.follow_focus = true
	list_scroll.add_child(list)
	var detail := _player_pane()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var ctx := {"root": root, "detail": detail, "team": team, "rows": {}}
	for s in eligible:
		var row := _progression_list_row(s, ctx)
		ctx["rows"][s.id] = row
		list.add_child(row)
	_progression_select(ctx, sel)
	h.add_child(list_scroll)
	h.add_child(detail)
	root.add_child(h)
	if focus_group != &"":
		for b in detail.find_children("*", "Button", true, false):
			if b.get_meta(&"prog_group", &"") == focus_group and not b.disabled:
				b.call_deferred("grab_focus")


func _progression_soldier(ctx: Dictionary) -> Soldier:
	for s in ctx["team"].roster:
		if s.id == _prog_sel_id:
			return s
	return null


## Makes `s` the selected soldier: highlights his list row and shows him on the right.
func _progression_select(ctx: Dictionary, s: Soldier) -> void:
	_prog_sel_id = s.id
	for id in ctx["rows"]:
		UiKit.style_button(ctx["rows"][id], UiKit.ACCENT.darkened(0.65) if id == s.id else UiKit.PANEL, UiKit.ACCENT, 6, false)
	_fill_progression(ctx["detail"], s, ctx)


## One soldier in the left list: name / role, OVR, POT and banked SP. Hover previews him on the
## right; click or focus selects him (no hover preview, so the list stays easy to navigate).
func _progression_list_row(s: Soldier, ctx: Dictionary) -> Button:
	var team: Team = ctx["team"]
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 6)
	b.custom_minimum_size = Vector2(430, 56)
	b.set_meta(&"prog_sid", s.id)
	b.pressed.connect(func(): _progression_select(ctx, s))
	b.focus_entered.connect(func(): _progression_select(ctx, s))
	var hb := _row(14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 4
	hb.offset_bottom = -4
	b.add_child(hb)
	var who := _two_lines(s.display_name(), Color.WHITE, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], 200)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(who)
	hb.add_child(_ovr_cell(_row_ovr(team, s), 0, 44, 22))
	hb.add_child(_pot_cell(s, 56, 22, 8.0))
	hb.add_child(_two_lines(str(s.skill_points), UiKit.INFO, "SP", 44, 22))
	return b


## Fills the right-hand panel: who he is, then one clickable cap-bar row per stat group.
func _fill_progression(pane: Control, s: Soldier, ctx: Dictionary) -> void:
	if not is_instance_valid(pane) or pane.get_meta(&"sid", -1) == s.id:
		return
	var team: Team = ctx["team"]
	pane.set_meta(&"sid", s.id)
	for c in pane.get_children():
		pane.remove_child(c)
		c.queue_free()
	var v := _vbox(8)
	var head := _row(16)
	head.add_child(Portrait.new(s, 84, team.color, team))
	var mid := _vbox(2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(UiKit.label(s.full_name().to_upper(), 15, UiKit.ACCENT))
	mid.add_child(UiKit.label(("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper(), 28, Color.WHITE))
	var slot := team.slot_of(s)
	var where := "Green Team" if team.green_team.has(s) else ("Starting " + team.scheme.label_for_slot(slot) if slot != &"" else "Bench")
	mid.add_child(UiKit.label("%s   ·   AGE %d   ·   %s" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age, where.to_upper()], 15, UiKit.MUTED))
	var facts := _row(24)
	var role := _row_role(team, s)
	var ovr := _row_ovr(team, s)
	facts.add_child(_fact_box("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, delta_bb(s.morale_ovr_delta(role), 16)], false))
	facts.add_child(_fact_box("POT", pot_bb(s), false))
	facts.add_child(_fact_box_ctrl("DEV", DevInsignia.make(s.dev, 13.0), false))
	facts.add_child(_fact_box("SKILL POINTS", "[color=%s]%d[/color]" % [UiKit.hex(UiKit.INFO), s.skill_points], false))
	mid.add_child(facts)
	head.add_child(mid)
	v.add_child(head)
	var xp: Array = Progression.xp_progress(s)
	v.add_child(_meter("XP", float(xp[0]), float(xp[1]), UiKit.INFO, "%d / %d to the next +%d SP" % [xp[0], xp[1], Progression.SKILL_POINTS_PER_LEVEL]))
	for g in Stats.GROUP_ORDER:
		v.add_child(_progression_group_row(s, g, ctx))
	pane.add_child(v)


## A stat group: the 0-99 cap bar (cap labelled above it) over the group name, rating and cost.
## Upgradable rows glow on hover and spend one +1 per click.
func _progression_group_row(s: Soldier, g: StringName, ctx: Dictionary) -> Control:
	var gr := s.group_rating(g)
	var upgradable := Stats.UPGRADABLE_GROUPS.has(g)
	var capped := Progression.is_capped(s, g)
	var cost := Progression.upgrade_cost(s, g)
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL_HI, UiKit.ACCENT, 8, false)
	b.custom_minimum_size.y = 52
	b.disabled = not Progression.can_upgrade(s, g)
	b.set_meta(&"prog_group", g)
	var box := _vbox(1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 16
	box.offset_right = -16
	box.offset_top = 4
	box.offset_bottom = -4
	b.add_child(box)
	var bar := CapBar.new(gr, s.group_cap(g) if upgradable else -1, UiKit.ovr_color(gr))
	box.add_child(bar)
	var line := _row(14)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := UiKit.label(Stats.GROUP_LABELS[g].to_upper(), 17, Color.WHITE if upgradable else UiKit.MUTED)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(title)
	var val := UiKit.label(str(gr), 22, UiKit.ovr_color(gr))
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(val)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(spacer)
	var note: String
	var note_color := UiKit.MUTED
	if not upgradable:
		note = "AGE / INJURIES ONLY"
	elif capped:
		note = "CAPPED"
		note_color = UiKit.ACCENT
	elif s.skill_points < cost:
		note = "+1  ·  NEED %d SP" % cost
	else:
		note = "+1  ·  %d SP" % cost
		note_color = UiKit.INFO
	var nl := UiKit.label(note, 16, note_color)
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(nl)
	box.add_child(line)
	if b.disabled:
		return b
	b.mouse_entered.connect(func(): bar.preview = true)
	b.focus_entered.connect(func(): bar.preview = true)
	b.mouse_exited.connect(func(): bar.preview = b.has_focus())
	b.focus_exited.connect(func(): bar.preview = false)
	b.pressed.connect(func():
		var gains := Progression.upgrade_group(s, g)
		if not gains.is_empty():
			var parts: PackedStringArray = []
			for st in gains:
				if gains[st] > 0:
					parts.append("%s +%d" % [Stats.ABBREV[st], gains[st]])
			hub.app.toast("%s: %s %d  (%s)" % [s.display_name(), Stats.GROUP_LABELS[g], s.group_rating(g), ", ".join(parts)])
		_prog_sel_id = s.id
		_build_progression(ctx["root"], g))
	return b


## Column sort per table mode: mode -> [key, descending].
var _sort := {}
## Player tables open sorted by OVR, best first.
const DEFAULT_SORT := {&"roster": [&"ovr", true], &"green": [&"ovr", true], &"fa": [&"ovr", true], &"contracts": [&"ovr", true], &"drill": [&"ovr", true],
	&"team_stats": [&"kills", true], &"league_stats": [&"kills", true], &"prospects": [&"proj", true], &"league_teams": [&"w", true]}


func _sort_state(mode: StringName) -> Array:
	return _sort.get(mode, DEFAULT_SORT[mode])


func _set_sort(mode: StringName, key: StringName) -> void:
	var cur := _sort_state(mode)
	if cur[0] == key:
		_sort[mode] = [key, not cur[1]]
	else:
		# Names and lineup slots read best ascending; everything else best-first.
		_sort[mode] = [key, not (key in [&"name", &"slot", &"age", &"team", &"role", &"div"])]


func _sort_value(s: Soldier, key: StringName, team: Team) -> Variant:
	match key:
		&"name": return s.last_name + " " + s.first_name
		&"age": return s.age
		&"pot": return s.potential_ovr() * 10 + s.dev
		&"ovr": return _row_ovr(team, s)
		&"slot": return _slot_order(team, s) if team != null else 0
		&"morale": return s.morale
		&"reps": return s.reps
		&"gseason": return s.green_seasons * 10 + (2 if s.trade_request else (1 if team != null and GreenTeam.is_frustrated(team, s) else 0))
		&"down": return 0 if s.send_down_used else (1 if GreenTeam.send_down_tag(_season(), team, s) == "-" else 2)
		&"fatigue": return s.fatigue
		&"asking": return Contracts.asking(s, Contracts.preferred_years(s))
		&"offers": return _season().fa.offers_for(s).size()
		&"salary": return s.contract.salary if s.contract != null else 0
		&"years": return s.contract.years if s.contract != null else -1
		&"total": return s.contract.remaining_value() if s.contract != null else 0
		&"dead": return Contracts.dead_money_if_released(s)
		&"role": return Scheme.ROLE_NAMES[Scheme.best_role(s.stats)]
		&"status":
			var camp := _season().camp
			return 2 if s.is_injured() else (1 if camp != null and camp.results.values().any(func(r): return r.has(s.id)) else 0)
	if Stats.ALL.has(key):
		return s.stats[key]
	if Stats.GROUP_ORDER.has(key):
		return s.group_rating(key)
	return 0


func _sorted(list: Array, mode: StringName, team: Team) -> Array:
	var st := _sort_state(mode)
	var key: StringName = st[0]
	var desc: bool = st[1]
	var out := list.duplicate()
	out.sort_custom(func(a: Soldier, b: Soldier):
		var va: Variant = _sort_value(a, key, team)
		var vb: Variant = _sort_value(b, key, team)
		if va == vb:
			return a.id < b.id
		return va > vb if desc else va < vb)
	return out


## A sortable header row: one flat button per column; the active column shows an arrow.
## `cols` entries are [title, min width, sort key (optional), stretch ratio (optional: the column then fills spare width)].
## `right_pad` leaves room on the right for controls the rows have after the columns.
func _sort_header(mode: StringName, cols: Array, rebuild: Callable, right_pad := 0) -> Control:
	var panel := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL_HI, 4)
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.content_margin_left = 14
	sb.content_margin_right = right_pad
	panel.add_theme_stylebox_override("panel", sb)
	var hb := _row(PCOL_SEP)
	var st := _sort_state(mode)
	for c in cols:
		var key: StringName = c[2] if c.size() > 2 else &""
		var active: bool = key != &"" and st[0] == key
		var b := Button.new()
		b.text = c[0] + ((" ▼" if st[1] else " ▲") if active else "")
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size = Vector2(c[1], 30)
		if c.size() > 3:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_stretch_ratio = c[3]
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", UiKit.ACCENT if active else UiKit.MUTED)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_focus_color", Color.WHITE)
		b.add_theme_stylebox_override("focus", UiKit.flat(Color.TRANSPARENT, 4, 2, UiKit.ACCENT))
		for state in ["normal", "hover", "pressed"]:
			var f := UiKit.flat(Color.TRANSPARENT if state == "normal" else UiKit.LINE, 4)
			f.content_margin_left = 0
			f.content_margin_right = 0
			f.content_margin_top = 2
			f.content_margin_bottom = 2
			b.add_theme_stylebox_override(state, f)
		b.set_meta(&"skip_autofocus", true)
		if key == &"":
			b.disabled = true
			b.add_theme_color_override("font_disabled_color", UiKit.MUTED)
			b.add_theme_stylebox_override("disabled", UiKit.flat(Color.TRANSPARENT, 4))
		else:
			b.pressed.connect(func():
				_set_sort(mode, key)
				rebuild.call())
		hb.add_child(b)
	panel.add_child(hb)
	return panel


func _roster_table(team: Team = null, rebuild := Callable()) -> Control:
	if team == null:
		team = _season().user_team()
	var mode := &"roster"
	var v := _vbox()
	var list := _sorted(team.roster, mode, team)
	var pane := _player_pane()
	v.add_child(pane)
	if not list.is_empty():
		_fill_pane(pane, list[0], team)
	var table := _vbox(2)
	table.add_child(_sort_header(mode, _roster_cols(mode), rebuild if rebuild.is_valid() else func(): pass))
	for s in list:
		table.add_child(_roster_row(team, s, mode, pane))
	v.add_child(table)
	return v


## Roster table columns: [header, width, sort key]. Rows carry name (with position underneath),
## age, potential + dev stars, OVR (with the morale effect), one column per stat group, then per mode:
## roster = morale + lineup slot / status; fa = asking price + offers.
const RCOL_NAME := 210
const RCOL_AGE := 44
const RCOL_POT := 64
const RCOL_OVR := 84
const RCOL_GROUP := 96
const RCOL_GROUP_NARROW := 76  # Green Team table: leaves room for the Call Up button
const RCOL_MORALE := 70
const RCOL_STATUS := 150
const RCOL_CONTRACT := 110
const RCOL_OFFERS := 150
const RCOL_REPS := 80
const RCOL_DOWN := 80


func _roster_cols(mode: StringName) -> Array:
	var cols := [["SOLDIER", RCOL_NAME, &"name"], ["AGE", RCOL_AGE, &"age"], ["POT", RCOL_POT, &"pot"], ["OVR", RCOL_OVR, &"ovr"]]
	for g in Stats.GROUP_ORDER:
		cols.append([Stats.GROUP_LABELS[g].to_upper().left(4) if mode == &"green" else Stats.GROUP_LABELS[g].to_upper(), RCOL_GROUP_NARROW if mode == &"green" else RCOL_GROUP, g])
	match mode:
		&"fa":
			cols.append(["ASKING", RCOL_CONTRACT, &"asking"])
			cols.append(["OFFERS", RCOL_OFFERS, &"offers"])
		&"green":
			cols.append(["REPS", RCOL_REPS, &"reps"])
			cols.append(["MORALE", RCOL_MORALE, &"morale"])
			cols.append(["SEASON / STATUS", RCOL_STATUS, &"gseason"])
		_:
			cols.append(["MORALE", RCOL_MORALE, &"morale"])
			cols.append(["SLOT / STATUS", RCOL_STATUS, &"slot"])
			cols.append(["SEND DN", RCOL_DOWN, &"down"])
	return cols


## OVR shown in roster rows: at his lineup slot, else at his best position.
func _row_ovr(team: Team, s: Soldier) -> int:
	var slot := team.slot_of(s) if team != null else &""
	return team.ovr_in_slot(s, slot) if slot != &"" else s.best_ovr()


func _row_role(team: Team, s: Soldier) -> Scheme.Role:
	var slot := team.slot_of(s) if team != null else &""
	return team.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(s.stats)


## "69 (-4)": a rating plus the morale effect on it (green boost, red penalty).
static func delta_bb(delta: int, size := 14) -> String:
	if delta == 0:
		return ""
	return " [font_size=%d][color=%s](%s%d)[/color][/font_size]" % [size, UiKit.hex(UiKit.GOOD if delta > 0 else UiKit.BAD), "+" if delta > 0 else "", delta]


func _ovr_cell(value: int, delta: int, width: int, size := 24) -> Control:
	var r := UiKit.rich("[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(value)), value, delta_bb(delta)], size)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = width
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


static func morale_color(m: float) -> Color:
	if m >= Soldier.MORALE_BOOST_START:
		return UiKit.GOOD
	if m >= Soldier.MORALE_NEUTRAL:
		return UiKit.INFO
	if m >= 60.0:
		return Color("#f97316")
	return UiKit.BAD


## One soldier row. `team` is null for free agents (mode "fa"), which open the offer page.
## Hovering or focusing a row shows that soldier in the pane above the table.
func _roster_row(team: Team, s: Soldier, mode: StringName, pane: Control = null) -> Control:
	var cols := _roster_cols(mode)
	var width := 28
	for c in cols:
		width += c[1] + PCOL_SEP
	var info := Button.new()
	UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 6)
	info.custom_minimum_size = Vector2(width, 44)
	if mode == &"fa":
		info.pressed.connect(func(): open_offer(s))
	else:
		info.pressed.connect(func(): open_player(s))
	if pane != null:
		var preview_fn := func(): _fill_pane(pane, s, team)
		info.mouse_entered.connect(preview_fn)
		info.focus_entered.connect(preview_fn)
	var hb := _row(PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 2
	hb.offset_bottom = -2
	info.add_child(hb)
	var name_cell := _two_lines(s.display_name(), Color.WHITE, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], RCOL_NAME)
	if mode != &"fa" and team != null and team.user_controlled and Progression.can_level_up(s):
		hb.add_child(_name_with_sp(name_cell, s.skill_points))
	else:
		hb.add_child(name_cell)
	hb.add_child(_big_cell(str(s.age), UiKit.TEXT, RCOL_AGE, 18))
	hb.add_child(_pot_cell(s, RCOL_POT))
	hb.add_child(_ovr_cell(_row_ovr(team, s), s.morale_ovr_delta(_row_role(team, s)), RCOL_OVR))
	for g in Stats.GROUP_ORDER:
		hb.add_child(_rating_cell(s.group_rating(g), RCOL_GROUP_NARROW if mode == &"green" else RCOL_GROUP))
	if mode == &"fa":
		var yrs := Contracts.preferred_years(s)
		hb.add_child(_two_lines(Contracts.money(Contracts.asking(s, yrs)), Color.WHITE, "%d yr%s" % [yrs, "" if yrs == 1 else "s"], RCOL_CONTRACT, 16))
		var season := _season()
		var mine := season.fa.offer_of(season.user_team(), s)
		var n := season.fa.offers_for(s).size()
		hb.add_child(_two_lines("%d team%s" % [n, "" if n == 1 else "s"], Color.WHITE if n > 0 else UiKit.MUTED,
			("YOUR OFFER %s" % Contracts.money(mine["salary"])) if not mine.is_empty() else ("unsigned since %d" % s.fa_since if s.fa_since < season.year else ""),
			RCOL_OFFERS, 15))
		if not mine.is_empty():
			UiKit.style_button(info, UiKit.INFO.darkened(0.7), UiKit.ACCENT, 6)
		return info
	hb.add_child(_big_cell(str(roundi(s.morale)), morale_color(s.morale), RCOL_MORALE, 18))
	if mode == &"green":
		hb.add_child(_two_lines("%d / %d" % [floori(s.reps), int(Soldier.REP_MAX)], Color.WHITE if s.potential_known() else UiKit.INFO,
			"", RCOL_REPS, 16))  # blue = still scouting, white = potential known (captions stashed in HelpText)
		var st: Array = _green_status(team, s)
		hb.add_child(_two_lines("Year %d of %d" % [s.green_seasons + 1, GreenTeam.MAX_SEASONS], Color.WHITE, st[0], RCOL_STATUS, 15, st[1]))
		return info
	var slot := team.slot_of(s)
	var slot_text := team.scheme.label_for_slot(slot) if slot != &"" else "Bench"
	var status := _status_text(s)
	if s.injury_cover_for != 0:
		var inj := GreenTeam.covered(team, s)
		status = "INJ REPL%s" % (" for %s" % inj.short_name() if inj != null else "")
	hb.add_child(_two_lines(slot_text, Color.WHITE if slot != &"" else UiKit.MUTED, status, RCOL_STATUS, 15))
	var tag := GreenTeam.send_down_tag(_season(), team, s)
	hb.add_child(_big_cell(tag, UiKit.GOOD if tag == "AVAIL" else (UiKit.BAD if tag == "USED" else UiKit.MUTED), RCOL_DOWN, 15))
	return info


## Green Team row status: [text, color] - trade request, frustrated, ready to help, or condition.
func _green_status(team: Team, s: Soldier) -> Array:
	if s.trade_request:
		return ["WANTS OUT", UiKit.BAD]
	if s.is_injured():
		return [_status_text(s), UiKit.BAD]
	if GreenTeam.is_frustrated(team, s):
		return ["FRUSTRATED", Color("#f97316")]
	if GreenTeam.is_ready(team, s):
		return ["READY", UiKit.GOOD]
	return ["", UiKit.MUTED]  # the neutral "Developing" caption is stashed in HelpText


## The big "selected player" pane over roster-style tables (Madden / 2K roster screen).
func _player_pane() -> PanelContainer:
	var pane := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL, 12, 1, UiKit.LINE)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	pane.add_theme_stylebox_override("panel", sb)
	pane.custom_minimum_size.y = 108
	return pane


func _fill_pane(pane: Control, s: Soldier, team: Team) -> void:
	if not is_instance_valid(pane) or pane.get_meta(&"sid", -1) == s.id:
		return
	pane.set_meta(&"sid", s.id)
	for c in pane.get_children():
		c.queue_free()
	var color := team.color if team != null else UiKit.MUTED
	var h := _row(26)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(Portrait.new(s, 92, color, team))
	var mid := _vbox(2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(UiKit.label(s.full_name().to_upper(), 15, UiKit.ACCENT))
	mid.add_child(UiKit.label(("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper(), 28, Color.WHITE))
	var slot := team.slot_of(s) if team != null else &""
	var where := ("Green Team" if team.green_team.has(s) else ("Starting " + team.scheme.label_for_slot(slot) if slot != &"" else "Bench")) if team != null else "Free agent"
	mid.add_child(UiKit.label("%s   ·   AGE %d   ·   %s" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age, where.to_upper()], 15, UiKit.MUTED))
	var facts := _row(34)
	facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var role := _row_role(team, s)
	var ovr := _row_ovr(team, s)
	facts.add_child(_fact_box("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, delta_bb(s.morale_ovr_delta(role), 16)], false))
	facts.add_child(_fact_box("POT", pot_bb(s), false))
	facts.add_child(_fact_box_ctrl("DEV", DevInsignia.make(s.dev, 13.0), false))
	if s.contract != null:
		facts.add_child(_fact_box("SALARY", Contracts.money(s.contract.salary), false))
		facts.add_child(_fact_box("CONTRACT", "EXPIRING" if s.contract.is_expiring() else "%d YR%s" % [s.contract.years, "" if s.contract.years == 1 else "S"], false))
	elif team == null and s.retired_year == 0:
		var yrs := Contracts.preferred_years(s)
		facts.add_child(_fact_box("ASKING", "%s x %d" % [Contracts.money(Contracts.asking(s, yrs)), yrs], false))
	facts.add_child(_fact_box("STATUS", "[color=%s]%s[/color]" % [UiKit.hex(UiKit.BAD if s.is_injured() else UiKit.GOOD),
		("OUT %d WK" % s.injury_weeks) if s.is_injured() else "HEALTHY"], false))
	mid.add_child(facts)
	h.add_child(mid)
	h.add_child(_ring_block("FATIGUE", s.fatigue, 100.0, fatigue_color(s.fatigue), str(roundi(s.fatigue)), Conditioning.status(s.fatigue), 56))
	h.add_child(_ring_block("MORALE", s.morale, 100.0, morale_color(s.morale), str(roundi(s.morale)), Soldier.morale_label(s.morale), 56))
	# The per-group ratings list that used to sit on the right of this header was removed (they are in the table below).
	pane.add_child(h)


func _fact_box(title: String, value_bb: String, boxed := true) -> Control:
	var p: Control = UiKit.panel(UiKit.PANEL_HI, 8) if boxed else MarginContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := _vbox(0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(UiKit.label(title, 12, UiKit.MUTED))
	var r := UiKit.rich("[color=white]%s[/color]" % value_bb, 22)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = 90
	box.add_child(r)
	p.add_child(box)
	return p


func _ring_block(title: String, value: float, max_value: float, color: Color, text: String, sub: String, diameter := 84) -> Control:
	var box := _vbox(4)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size.x = maxi(diameter, 100)
	var t := UiKit.label(title, 12, UiKit.MUTED)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var ring := RingGauge.new(value, max_value, color, text, diameter)
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(ring)
	var l := UiKit.label(sub, 13, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


func _contract_cell(s: Soldier, width: int) -> Control:
	var c := s.contract
	if c == null:
		return _two_lines("-", UiKit.MUTED, "", width, 16)
	var yrs_text := "EXPIRING" if c.is_expiring() else "%d yr%s left" % [c.years, "" if c.years == 1 else "s"]
	return _two_lines(Contracts.money(c.salary), Color.WHITE, yrs_text + (" (G)" if c.green else (" (R)" if c.rookie else "")), width, 16)


## The name cell with a small gold badge holding the soldier's unspent skill points (shown when he can level up).
func _name_with_sp(cell: Control, sp: int) -> Control:
	var h := _row(6)
	h.custom_minimum_size.x = RCOL_NAME
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.custom_minimum_size.x = RCOL_NAME - 40
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(cell)
	var chip := PanelContainer.new()
	var sb := UiKit.flat(UiKit.GOLD, 9)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	chip.add_theme_stylebox_override("panel", sb)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(UiKit.display(str(sp), 16, Color(0.03, 0.04, 0.08), true))
	h.add_child(chip)
	return h


func _big_cell(text: String, color: Color, width: int, size := 24) -> Control:
	var l := UiKit.label(text, size, color)
	l.custom_minimum_size.x = width
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A group rating: the number over a thin bar filled to the rating, both in the rating color.
func _rating_cell(value: int, width: int) -> Control:
	var v := _vbox(3)
	v.custom_minimum_size.x = width
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UiKit.label(str(value), 18, UiKit.ovr_color(value)))
	var bar := _row(0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var full := width - 16
	var lit := ColorRect.new()
	lit.color = UiKit.ovr_color(value)
	lit.custom_minimum_size = Vector2(maxf(1.0, full * value / 99.0), 5)
	lit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(lit)
	var rest := ColorRect.new()
	rest.color = UiKit.LINE
	rest.custom_minimum_size = Vector2(full - lit.custom_minimum_size.x, 5)
	rest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(rest)
	v.add_child(bar)
	return v


## Potential grades share the scouting grade colors: F red .. A green.
static func potential_color(grade: int) -> Color:
	return TIER_COLORS[clampi(grade, 0, TIER_COLORS.size() - 1)]


## His Potential as the club knows it (see Soldier.potential_text): the grade color once reps reveal it.
static func pot_color(s: Soldier) -> Color:
	return potential_color(s.potential_grade()) if s.potential_known() else UiKit.MUTED


## His Potential letter (or scouted range) in its grade color (BBCode).
static func pot_bb(s: Soldier) -> String:
	return "[color=%s]%s[/color]" % [UiKit.hex(pot_color(s)), s.potential_text()]


## Potential letter plus dev stars as text (BBCode), where the insignia graphic doesn't fit.
static func pot_dev_bb(s: Soldier, star_font := 0) -> String:
	var stars := s.dev_text() if star_font <= 0 else "[font_size=%d]%s[/font_size]" % [star_font, s.dev_text()]
	return "%s [color=%s]%s[/color]" % [pot_bb(s), UiKit.hex(DevInsignia.GOLD), stars]


## Plain "B ★★★" for text tables.
static func pot_dev_text(s: Soldier) -> String:
	return "%s %s" % [s.potential_text(), s.dev_text()]


## Table cell: the Potential letter with the dev-star insignia beside it.
func _pot_cell(s: Soldier, width: int, size := 24, star := 9.0) -> Control:
	var hb := _row(6)
	hb.custom_minimum_size.x = width
	hb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label(s.potential_text(), size if s.potential_known() else mini(size, 18), pot_color(s))
	l.add_theme_font_override("font", UiKit.font_heavy)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(l)
	hb.add_child(DevInsignia.make(s.dev, star))
	return hb


func _potential_legend() -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	var grades: PackedStringArray = []
	for i in range(Soldier.POTENTIAL_A, -1, -1):
		var floor_txt := ("%d+" % Soldier.POTENTIAL_CUTOFFS[i - 1]) if i > 0 else "<%d" % Soldier.POTENTIAL_CUTOFFS[0]
		grades.append("[color=%s]%s[/color] %s" % [UiKit.hex(potential_color(i)), Soldier.POTENTIAL_LETTERS[i], floor_txt])
	for n in range(Soldier.DEV_MAX, Soldier.DEV_MIN - 1, -1):
		flow.add_child(DevInsignia.make(n, 8.0))
		flow.add_child(UiKit.label("%sx" % str(Progression.AGE_DEV_XP[0][1][n - Soldier.DEV_MIN]), 14, UiKit.TEXT))
	return flow

func _slot_order(team: Team, s: Soldier) -> int:
	var slot := team.slot_of(s)
	var ids := team.scheme.slot_ids()
	if team.green_team.has(s):
		return 200 + team.green_team.find(s)
	return ids.find(slot) if slot != &"" else 100 + team.roster.find(s)


## Short slot label for list rows: the lineup slot, "BN" on the bench, "GT" on the Green Team.
func _slot_tag(team: Team, s: Soldier) -> String:
	if team.green_team.has(s):
		return "GT"
	var slot := team.slot_of(s)
	return String(slot) if slot != &"" else "BN"


## Player page tabs (Madden player card): Overview, Ratings, Contract, Stats, Personality.
const PLAYER_TABS := ["Overview", "Ratings", "Contract", "Stats", "Personality", "Progression"]
var _player_tab := 0
## Stats tab view: true = this season match by match, false = career by season.
var _stats_season := true
var _stats_phase := StatRegistry.PHASE_COMBINED


func open_player(s: Soldier, tab := 0) -> void:
	_player_tab = tab
	hub.open(s.full_name(), func(): return player(s))


func _player_refresh(s: Soldier, tab := -1) -> void:
	if tab >= 0:
		_player_tab = tab
	hub.replace(s.full_name(), func(): return player(s))


func player(s: Soldier) -> Control:
	return _player_build(s)


func _player_build(s: Soldier) -> Control:
	var team := _team_of(s)
	var v := _vbox(4)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_player_header(s, team))
	var tabs := _row(4)
	for i in PLAYER_TABS.size():
		var idx := i
		var b := Button.new()
		b.text = PLAYER_TABS[i].to_upper()
		b.custom_minimum_size = Vector2(150, 36)
		UiKit.style_tab(b, i == _player_tab, 20)
		b.pressed.connect(func(): _player_refresh(s, idx))
		tabs.add_child(b)
	v.add_child(tabs)
	# Header and tabs stay put; only this body scrolls, inside its own frame.
	var body := _vbox(10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match _player_tab:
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


const PLAYER_STORIES := 6


## League-wire stories written about `s` (newest first), under the overview.
func _player_stories(v: VBoxContainer, s: Soldier) -> void:
	var list := _season().news.for_soldier(s.id)
	if list.is_empty():
		return
	v.add_child(_section("STORIES"))
	for n in list.slice(0, PLAYER_STORIES):
		v.add_child(_wire_panel(n, false))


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
	var h := _row(18)
	h.add_child(Portrait.new(s, 100, color, team))
	var mid := _vbox(2)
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
	var yrs_in := maxi(1, _season().year - s.draft_year + 1) if s.draft_year > 0 else 0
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
	var chips := _row(8)
	chips.add_theme_constant_override("separation", 8)
	if s.contract != null and s.retired_year == 0:
		chips.add_child(_header_chip("CONTRACT", "%s × %d" % [Contracts.money(s.contract.salary), s.contract.years]))
	var line: Dictionary = s.season_lines.get(_season().year, {})
	if not line.is_empty():
		var k := int(line.get("kills", 0))
		chips.add_child(_header_chip("%d SEASON" % _season().year, "%d GP  ·  %d K  ·  %.2f K/D" % [int(line.get("matches", 0)), k, float(k) / maxi(1, int(line.get("deaths", 0)))]))
	if int(s.career.get("matches", 0)) > 0:
		chips.add_child(_header_chip("CAREER", "%d GP  ·  %d K" % [int(s.career.get("matches", 0)), int(s.career.get("kills", 0))]))
	if chips.get_child_count() > 0:
		mid.add_child(chips)
	h.add_child(mid)
	var role := _row_role(team, s)
	var ovr := team.ovr_in_slot(s, team.slot_of(s)) if team != null and team.slot_of(s) != &"" else s.best_ovr()
	h.add_child(_big_badge("OVR", "[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(ovr)), ovr, delta_bb(s.morale_ovr_delta(role), 18)]))
	h.add_child(_big_badge("POT", pot_bb(s)))
	h.add_child(_dev_badge(s))
	pm.add_child(h)
	return pane


## A _fact_box holding any control (e.g. the dev insignia) instead of text.
func _fact_box_ctrl(title: String, ctrl: Control, boxed := true) -> Control:
	var p: Control = UiKit.panel(UiKit.PANEL_HI, 8) if boxed else MarginContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := _vbox(2)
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
	var box := _vbox(0)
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
	var h := _row(8)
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
	var col := _vbox(8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p := _side_panel()
	var v := _vbox(2)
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
	var v := _vbox(6)
	p.add_child(v)
	var cur_role := _row_role(team, s)
	var ovrs := _row(8)
	for r in Scheme.ROLE_NAMES:
		var o := s.ovr_at_role(r)
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var psb := UiKit.flat(UiKit.ACCENT.darkened(0.6) if r == cur_role else UiKit.PANEL_HI, 6, 2 if r == cur_role else 0, UiKit.TRIM)
		psb.skew = Vector2(UiKit.SKEW, 0)
		psb.content_margin_left = 16
		tile.add_theme_stylebox_override("panel", psb)
		var box := _vbox(0)
		box.add_child(UiKit.label(Scheme.ROLE_NAMES[r].to_upper(), 13, UiKit.MUTED))
		var rt := UiKit.rich("[font_size=24][color=%s]%d[/color][/font_size]%s" % [UiKit.hex(UiKit.ovr_color(o)), o, delta_bb(s.morale_ovr_delta(r), 16)], 16)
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
	var box := _vbox(1)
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
	var h := _row(22)
	# Left action rail.
	var rail := _vbox(4)
	rail.custom_minimum_size.x = 210
	var add_action := func(text: String, cb: Callable, enabled := true):
		var b := UiKit.button(text, cb, 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 38
		b.disabled = not enabled
		rail.add_child(b)
	if editable:
		var season := _season()
		var back := func(): _player_refresh(s, 0)
		if team.green_team.has(s):
			var cerr := GreenTeam.call_up_error(season, team, s)
			add_action.call("Call Up to Roster", func(): confirm_call_up(s, back), cerr == "")
		else:
			add_action.call("View in Lineup", func(): hub.open("Lineup", lineup))
			if s.injury_cover_for != 0:
				add_action.call("Keep Up for Good", func(): confirm_convert(s, back), GreenTeam.convert_error(season, team, s) == "")
			else:
				add_action.call("Send Down", func(): confirm_send_down(s, back),
					GreenTeam.send_down_error(season, team, s) == "")
		add_action.call("Upgrade Ratings (%d SP)" % s.skill_points, func(): _player_refresh(s, 1))
		var tr := _season().trades
		add_action.call("★ On the Block" if tr.block.has(s.id) else "Put on Trade Block", func():
			if tr.block.has(s.id):
				tr.block.erase(s.id)
			else:
				tr.block[s.id] = true
			_player_refresh(s, 0), Trades.tradeable(s))
		add_action.call("Shop in Trade Center", func(): open_trade(null, {}, Trades.player_asset(s)), Trades.tradeable(s))
	elif team == null and s.retired_year == 0:
		add_action.call("Make Offer", func(): open_offer(s))
		add_action.call("Sign to Green Team", func(): confirm_green_sign(s, func(): _player_refresh(s, 0)), GreenTeam.sign_error(_season(), _season().user_team(), s) == "")
	else:
		if team != null and s.retired_year == 0:
			add_action.call("Trade for Him", func(): open_trade(team, Trades.player_asset(s)), Trades.tradeable(s))
	h.add_child(rail)

	var body := _vbox(16)
	# Both columns share the width evenly whatever the soldier's text, so the boxes never shift between players.
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gauges := _row(18)
	gauges.add_child(_ring_block("MORALE", s.morale, 100.0, morale_color(s.morale), str(roundi(s.morale)), Soldier.morale_label(s.morale), 76))
	if s.is_injured():
		gauges.add_child(_ring_block("HEALTH", 0.0, 100.0, UiKit.BAD, "OUT", "%s, %d wk%s" % [s.injury_name, s.injury_weeks, "" if s.injury_weeks == 1 else "s"], 76))
	else:
		gauges.add_child(_ring_block("HEALTH", 100.0, 100.0, UiKit.GOOD, "100", "Healthy", 76))
	gauges.add_child(_ring_block("ENERGY", 100.0 - s.fatigue, 100.0, fatigue_color(s.fatigue), str(roundi(100.0 - s.fatigue)), Conditioning.status(s.fatigue), 76))
	var xp: Array = Progression.xp_progress(s)
	gauges.add_child(_ring_block("NEXT LEVEL", float(xp[0]), float(xp[1]), UiKit.INFO, "%d%%" % roundi(100.0 * xp[0] / maxf(1.0, xp[1])), "%sx XP" % str(Progression.xp_multiplier(s)), 76))
	var factors := _vbox(4)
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


## Tier colours for ability cards: locked, bronze, silver, gold.
const ABILITY_TIER_COLORS := [Color("#6b7280"), Color("#cd7f32"), Color("#c3ccd8"), Color("#f5c542")]


## One compact row: a round tier emblem and the ability's name ({} = an open slot).
func _ability_medal(e: Dictionary) -> Control:
	var h := _row(14)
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
	var v := _vbox(6)
	v.add_child(_section("ABILITIES"))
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
	var col: Color = ABILITY_TIER_COLORS[tier]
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
	var h := _row(8)
	h.add_child(AbilityEmblem.new(tier, 32.0))
	var box := _vbox(0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := UiKit.display(String(d["name"]).to_upper(), 17, Color.WHITE if tier > 0 else UiKit.MUTED)
	title.clip_text = true
	title.custom_minimum_size.x = 1
	box.add_child(title)
	var parts: Array = []
	for st in d["stats"]:
		var val := int(s.stats[st])
		var c: Color = UiKit.BAD if val < Abilities.CUTOFFS[0] else ABILITY_TIER_COLORS[Abilities.tier_for_level(val)]
		parts.append("[color=%s]%s[/color] [color=%s]%d[/color]" % [UiKit.hex(UiKit.MUTED), Stats.ABBREV[st], UiKit.hex(c), val])
	var stat_line := UiKit.rich("  ".join(parts), 13)
	stat_line.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(stat_line)
	h.add_child(box)
	var fx := Abilities.effect_of(e["id"], tier)
	var chip := _vbox(-2)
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
	var h := _row(8)
	h.add_child(AbilityEmblem.new(0, 32.0, true))
	var box := _vbox(0)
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
	var role := _row_role(team, s)
	var v := _vbox(8)
	var bars := _row(24)
	var xp: Array = Progression.xp_progress(s)
	bars.add_child(_meter("XP", float(xp[0]), float(xp[1]), UiKit.INFO,
		"%d / %d  (+%d SP)  -  %sx XP from %d-star dev" % [xp[0], xp[1], Progression.SKILL_POINTS_PER_LEVEL, str(Progression.xp_multiplier(s)), s.dev], 36, 15))
	bars.add_child(UiKit.label("%d skill points   -   Training: %s" % [s.skill_points, Training.label(s.intensity)], 15, UiKit.INFO))
	v.add_child(bars)
	v.add_child(_abilities_section(s))
	v.add_child(_section("RATINGS BY GROUP"))
	var weights: Dictionary = Scheme.ROLE_WEIGHTS[role]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	for g in Stats.GROUP_ORDER:
		var box := _vbox(1)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var head_row := _row(10)
		var gr := s.group_rating(g)
		var upgradable := Stats.UPGRADABLE_GROUPS.has(g)
		var title := UiKit.rich("[font_size=17][color=white]%s[/color][/font_size]  [font_size=20][color=%s]%d[/color][/font_size]%s" % [
			Stats.GROUP_LABELS[g].to_upper(), UiKit.hex(UiKit.ovr_color(gr)), gr,
			("  [color=#8b97ab]cap %d[/color]" % s.group_cap(g)) if upgradable else "  [color=#8b97ab](age / injuries only)[/color]"], 15)
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_row.add_child(title)
		if not _stat_fx.is_empty() and _stat_fx["group"] == g and int(_stat_fx["sid"]) == s.id and int(_stat_fx["old_rating"]) < gr:
			Fx.rise_text(title, "+%d" % (gr - int(_stat_fx["old_rating"])), UiKit.GOOD, 22, Vector2(-40, -4), 0.1, 30.0, true)
			Fx.flash(title, 0.6, 0.6)
		if editable and upgradable:
			var group := g
			var up := UiKit.button("+1 (%d SP)" % Progression.upgrade_cost(s, g), func():
				var snap := {"sid": s.id, "group": group, "before": s.stats.duplicate(), "old_rating": s.group_rating(group)}
				Progression.upgrade_group(s, group)
				_stat_fx = snap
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
	_stat_fx = {}
	v.add_child(grid)
	return v


func _player_contract(s: Soldier, team: Team) -> Control:
	var season := _season()
	var v := _vbox(14)
	if s.retired_year > 0:
		v.add_child(UiKit.label("Retired after the %d season." % s.retired_year, 20, UiKit.MUTED))
		return v
	var facts := _row(12)
	if team == null:
		var yrs := Contracts.preferred_years(s)
		for item in [["STATUS", "[color=#14b8a6]FREE AGENT[/color]"], ["ASKING", "%s / yr" % Contracts.money(Contracts.asking(s, yrs))],
				["WANTS", "%d yr%s" % [yrs, "" if yrs == 1 else "s"]], ["MARKET VALUE", Contracts.money(Contracts.market_value(s))],
				["BIDDERS", str(season.fa.offers_for(s).size())]]:
			facts.add_child(_fact_box(item[0], item[1]))
		v.add_child(facts)
		var actions := _row()
		actions.add_child(UiKit.action_button("Make Offer", func(): open_offer(s), 16))
		var gerr := GreenTeam.sign_error(season, season.user_team(), s)
		var gb := UiKit.button("Sign to Green Team", func(): confirm_green_sign(s, func(): _player_refresh(s, 2)), 16)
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
		facts.add_child(_fact_box(item[0], item[1]))
	v.add_child(facts)
	if s.has_extension():
		v.add_child(UiKit.rich("[color=%s]EXTENSION AGREED[/color]   %s, starting %d" % [UiKit.hex(UiKit.GOOD), _ext_text(s), season.year + 1], 16))
	var effect := Morale.contract_effect(s)
	v.add_child(UiKit.label("Contract morale: %s" % ("feels underpaid (morale drops weekly)" if effect < 0.0 else ("happy with his pay" if effect > 0.0 else
		("Green Team deal (no effect)" if c.green else ("rookie deal (no effect)" if c.rookie else "neutral")))), 15, UiKit.BAD if effect < 0.0 else (UiKit.GOOD if effect > 0.0 else UiKit.MUTED)))
	if not team.user_controlled:
		return v
	v.add_child(_section("ACTIONS"))
	var actions := _row(12)
	if c.is_expiring() and season.can_resign():
		actions.add_child(UiKit.button("Re-sign", hub.open_resign, 16))
	if season.extension_error(team, s) == "":
		actions.add_child(UiKit.action_button("Negotiate Extension", func(): open_negotiation(s), 16))
	var min_roster := team.scheme.slot_ids().size()
	var confirming := _confirm_release == s
	var rel := UiKit.button(("Confirm release: %s dead money" % Contracts.money(dm)) if confirming else "Release", func():
		if _confirm_release != s:
			_confirm_release = s
			_player_refresh(s)
			return
		_confirm_release = null
		var charged := season.release_player(team, s)
		hub.app.toast("Released %s. %s dead money." % [s.full_name(), Contracts.money(charged)])
		hub.go_back(), 16)
	rel.disabled = team.roster.has(s) and team.roster.size() <= min_roster
	if confirming:
		UiKit.style_button(rel, UiKit.BAD.darkened(0.5), Color.WHITE, 8)
	actions.add_child(rel)
	if confirming:
		actions.add_child(UiKit.button("Cancel", func():
			_confirm_release = null
			_player_refresh(s), 16))
	v.add_child(actions)
	v.add_child(UiKit.label("Releasing leaves %d%% of his remaining salary (%s) on your %d cap as dead money. He becomes a free agent." % [
		roundi(Contracts.DEAD_MONEY_SHARE * 100), Contracts.money(dm), cy], 14, UiKit.MUTED))
	if rel.disabled:
		v.add_child(UiKit.label("You need at least %d players to field a lineup." % min_roster, 14, UiKit.BAD))
	return v


func _player_stats(s: Soldier) -> Control:
	_stats_phase = StatRegistry.PHASE_COMBINED
	var v := _vbox(8)
	var toggle := _row(6)
	for opt in [["SEASON", true], ["CAREER", false]]:
		var on: bool = opt[1]
		var b := UiKit.button(opt[0], func():
			_stats_season = on
			_player_refresh(s), 15)
		b.custom_minimum_size = Vector2(120, 32)
		if on == _stats_season:
			UiKit.style_primary(b)
		toggle.add_child(b)
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	toggle.add_child(gap)
	toggle.add_child(UiKit.button("Analytics", func(): open_analytics(s), 15))
	v.add_child(toggle)
	v.add_child(_player_game_log(s) if _stats_season else _player_career(s))
	return v


var _an_season := true
var _an_phase := StatRegistry.PHASE_COMBINED


func open_analytics(s: Soldier) -> void:
	hub.open("Analytics: " + s.full_name(), func(): return analytics(s))


## Everything the stat line tracks for one player: Next Gen telemetry and weather / field splits, by scope and phase.
func analytics(s: Soldier) -> Control:
	var title := "Analytics: " + s.full_name()
	var v := _vbox(8)
	var toggle := _row(6)
	for opt in [["SEASON", true], ["CAREER", false]]:
		var on: bool = opt[1]
		var b := UiKit.button(opt[0], func():
			_an_season = on
			hub.replace(title, func(): return analytics(s)), 15)
		b.custom_minimum_size = Vector2(120, 32)
		if on == _an_season:
			UiKit.style_primary(b)
		toggle.add_child(b)
	var gap := Control.new()
	gap.custom_minimum_size.x = 16
	toggle.add_child(gap)
	for opt in StatsPages.PHASES:
		var val: String = opt[0]
		var b := UiKit.button(opt[1], func():
			_an_phase = val
			hub.replace(title, func(): return analytics(s)), 15)
		b.custom_minimum_size = Vector2(130, 32)
		if val == _an_phase:
			UiKit.style_primary(b)
		toggle.add_child(b)
	v.add_child(toggle)
	var cols := _row(24)
	var left := _vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_player_next_gen(s))
	cols.add_child(left)
	var right := _vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_player_conditions(s))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Next Gen telemetry for the selected scope and phase (totals and averages from the stat line).
func _player_next_gen(s: Soldier) -> Control:
	var v := _vbox(8)
	var scope := StatRegistry.SCOPE_SEASON if _an_season else StatRegistry.SCOPE_CAREER
	var line := StatRegistry.line_for(s, scope, _an_phase, hub.season.year)
	v.add_child(_section("NEXT GEN  -  %s" % ("%d SEASON" % hub.season.year if _an_season else "CAREER")))
	if int(line.get("matches", 0)) <= 0:
		v.add_child(FrontEnd.empty_note("No matches here yet."))
		return v
	v.add_child(UiKit.table(["STAT", "VALUE"], StatRegistry.telemetry_rows(line), [320, 120], {}, {}, Callable(), 30, 15))
	return v


## Career splits by weather, home or away, and the home field's surface, plus where he stands out.
func _player_conditions(s: Soldier) -> Control:
	var v := _vbox(8)
	v.add_child(_section("WEATHER AND FIELD  -  CAREER"))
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
	var v := _vbox(6)
	var season: Season = hub.season
	var rows: Array = []
	var colors := {}
	for w in range(1, season.total_weeks() + 1):
		for m: ScheduledMatch in season.matches_for_week(w):
			if not m.is_played() or not m.result.box.has(s.id):
				continue
			var is_playoff := m.stage != Season.STAGE_REGULAR
			if (_stats_phase == StatRegistry.PHASE_PLAYOFFS and not is_playoff) or (_stats_phase == StatRegistry.PHASE_REGULAR and is_playoff):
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
	v.add_child(_section("%d SEASON  -  MATCH BY MATCH" % season.year))
	if rows.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played this season yet."))
		return v
	var hl := {}
	var tot := StatRegistry.line_for(s, StatRegistry.SCOPE_SEASON, _stats_phase, season.year)
	if not tot.is_empty():
		var cells := _stat_line_cells("SEASON", tot.get("team", ""), tot)
		cells[2] = "%d GP" % int(tot.get("matches", 0))
		rows.append(cells)
		hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
	v.add_child(UiKit.table(["MATCH", "OPP", "RESULT", "K", "D", "A", "K/D", "SAVES", "WIPES", "HILL", "CAPS", "DMG", "HS%", "ACC%", "MVP"], rows,
		[130, 80, 80, 50, 50, 50, 56, 60, 60, 70, 50, 80, 56, 60, 50], hl, colors, Callable(), 28, 15))
	return v


func _player_career(s: Soldier) -> Control:
	var v := _vbox(6)
	var years: Array = s.season_lines.keys()
	years.sort()
	years.reverse()
	var rows: Array = []
	for y in years:
		var line := StatRegistry.line_for(s, StatRegistry.SCOPE_SEASON, _stats_phase, y)
		if int(line.get("matches", 0)) > 0:
			rows.append(_stat_line_cells(str(y), s.season_lines[y].get("team", ""), line))
	var hl := {}
	var empty := rows.is_empty()
	rows.append(_stat_line_cells("CAREER", "", StatRegistry.line_for(s, StatRegistry.SCOPE_CAREER, _stats_phase)))
	hl[rows.size() - 1] = UiKit.ACCENT.darkened(0.7)
	v.add_child(_section("SEASON BY SEASON"))
	if empty:
		v.add_child(UiKit.label("No matches played yet." if _stats_phase == StatRegistry.PHASE_COMBINED else "No %s matches recorded." % _stats_phase, 16, UiKit.MUTED))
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
	var v := _vbox(8)
	var facts := _row(8)
	facts.add_child(_fact_box("CALLSIGN", "\"%s\"" % s.callsign.to_upper() if s.callsign != "" else "-"))
	facts.add_child(_fact_box("ARCHETYPE", Stats.GROUP_LABELS[Callsigns.best_group(s)]))
	facts.add_child(_fact_box("POTENTIAL", "%s  [font_size=14][color=#8b97ab]peak %d[/color][/font_size]" % [pot_bb(s), s.potential_ovr()]))
	facts.add_child(_fact_box_ctrl("DEV", DevInsignia.make(s.dev, 16.0)))
	facts.add_child(_fact_box("DRAFTED", str(s.draft_year) if s.draft_year > 0 else "Original roster"))
	facts.add_child(_fact_box("MORALE", "[color=%s]%s[/color]" % [UiKit.hex(morale_color(s.morale)), Soldier.morale_label(s.morale)]))
	var hall := HallOfFame.entry_of(_season(), s)
	if not hall.is_empty():
		facts.add_child(_fact_box("HALL OF FAME", "Class of %d" % hall["year"]))
	var cols := _row(24)
	var left := _vbox(10)
	left.custom_minimum_size.x = 700
	left.add_child(facts)
	left.add_child(_dna_panel(s, team))
	cols.add_child(left)
	var right := _vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_chemistry_box(s, team))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Every teammate bond he has (any club, past or present), strongest first, in a fixed-height list.
func _chemistry_box(s: Soldier, team: Team) -> Control:
	var v := _vbox(8)
	var rel := _season().relationships
	var chem := s.chem_bonus()
	v.add_child(_section("CHEMISTRY  -  %s" % (("+%d MENTALITY IN TODAY'S LINEUP" % chem) if chem > 0 else "NO LINEUP BONUS RIGHT NOW")))
	var by_id := {}
	for so in _season().league.all_soldiers():
		by_id[so.id] = so
	for so in _season().league.free_agents:
		by_id[so.id] = so
	var rows := _vbox(4)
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
	var ot := _team_of(o)
	var pts := float(p["pts"])
	var lvl := Relationships.level_for(pts)
	var pane := PanelContainer.new()
	var sb := UiKit.flat(UiKit.PANEL_HI, 8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pane.add_theme_stylebox_override("panel", sb)
	var h := _row(12)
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
	var v := _vbox(4)
	v.add_child(_section("WHAT DRIVES HIM  -  %s" % d.headline().to_upper()))
	for m in d.ranked():
		var blurb: String = Dna.BLURBS[m]
		if m == &"hometown" and s.home_state != "":
			blurb += " (%s, %s region)" % [LeagueData.state_name(s.home_state), LeagueData.region_of(s.home_state)]
		v.add_child(_meter(String(Dna.LABELS[m]).to_upper(), d.value(m), 99, UiKit.ACCENT if d.value(m) >= 60 else UiKit.ACCENT.darkened(0.45), "%d  -  %s" % [d.value(m), blurb], 130, 14))
	v.add_child(_section("TEMPERAMENT AND SAVVY"))
	v.add_child(_meter("TEMPERAMENT", d.temperament, 99, UiKit.INFO, "%d  -  %s" % [d.temperament, d.temperament_label()], 130, 14))
	v.add_child(_meter("SAVVY", d.savvy, 99, UiKit.INFO, "%d  -  %s" % [d.savvy, d.savvy_label()], 130, 14))
	v.add_child(_section("CLUB TRUST"))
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
	var v := _vbox(4)
	if s.history.is_empty():
		v.add_child(FrontEnd.empty_note("No rating changes yet."))
		return v
	var shown_year := -1
	for i in range(s.history.size() - 1, -1, -1):
		var e: Dictionary = s.history[i]
		if int(e["year"]) != shown_year:
			shown_year = int(e["year"])
			v.add_child(_section("%d SEASON" % shown_year))
		v.add_child(_progress_entry(e))
	return v


func _progress_entry(e: Dictionary) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 6)
	var psb: StyleBoxFlat = p.get_theme_stylebox("panel")
	psb.content_margin_top = 3
	psb.content_margin_bottom = 3
	var h := _row(14)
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
		bits.append("POT [color=%s]%s[/color] -> [color=%s]%s[/color]" % [UiKit.hex(potential_color(pf)), Soldier.POTENTIAL_LETTERS[pf],
			UiKit.hex(potential_color(pt)), Soldier.POTENTIAL_LETTERS[pt]])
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
	var h := _row(10)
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
	var history: Array = _season().review_history
	for i in range(history.size() - 1, -1, -1):
		var rev: SeasonReview = history[i]
		for a in rev.award_for(s):
			out.append("%d %s" % [rev.year, a])
	return out


func _stat_row(s: Soldier, st: StringName, counts: bool) -> Control:
	var cell := _row(10)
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
	var val := UiKit.rich("[color=%s]%d[/color]%s" % [UiKit.hex(UiKit.ovr_color(s.stats[st])), s.stats[st], delta_bb(int(s.stat_mods().get(st, 0)), 13)], 15)
	val.autowrap_mode = TextServer.AUTOWRAP_OFF
	val.custom_minimum_size.x = 64
	cell.add_child(val)
	# Just upgraded: the gain floats up beside the bar.
	if not _stat_fx.is_empty() and int(_stat_fx["sid"]) == s.id and _stat_fx["before"].has(st) and int(_stat_fx["before"][st]) < s.stats[st]:
		var was := int(_stat_fx["before"][st])
		var now: int = s.stats[st]
		Fx.rise_text(bar, "+%d" % (now - was), UiKit.GOOD, 17, Vector2(-34, -6), 0.55, 24.0, true)
	return cell


## Lineup: the scheme drawn as a formation (front = top, card spots from Scheme.LAYOUTS).
## Click a slot then a bench card (or another slot) to swap; or pick a bench card first, then a slot.
## The scheme list previews each formation (with its best lineup) on hover and applies it on click.
const CARD := Vector2(170, 214)
var _lineup_slot: StringName = &""
var _lineup_bench: Soldier
var _scheme_open := false


func lineup() -> Control:
	var team := _season().user_team()
	var refresh := func(): hub.page_refresh("Lineup", lineup)
	var h := _row(22)
	var field := Panel.new()
	var fsb := UiKit.flat(Color("#0d1a14"), 14, 1, UiKit.LINE)
	field.add_theme_stylebox_override("panel", fsb)
	field.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(field)

	var side := _vbox(12)
	side.custom_minimum_size.x = 280
	var p := UiKit.panel(UiKit.PANEL_HI, 10)
	# Fixed size so hovering schemes never shifts the list below it.
	p.custom_minimum_size = Vector2(280, 190)
	p.clip_contents = true
	var pb := _vbox(4)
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
	side.add_child(UiKit.button(("Change Scheme  ▲" if _scheme_open else "Change Scheme  ▼"), func():
		_scheme_open = not _scheme_open
		refresh.call(), 15))
	if _scheme_open:
		var list := _vbox(4)
		for sch in Scheme.all():
			var fit := team.scheme_fit(sch)
			var cur := sch.id == team.scheme.id
			var row := UiKit.button("%s%s   ·   fit %.1f" % [sch.display_name, "  (current)" if cur else "", fit], func():
				if sch.id != team.scheme.id:
					team.set_scheme(sch)
					_lineup_slot = &""
					_lineup_bench = null
					hub.app.toast("Scheme set to %s; best lineup filled in." % sch.display_name)
				_scheme_open = false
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
		_lineup_slot = &""
		_lineup_bench = null
		hub.app.toast("Best lineup set.")
		refresh.call(), 16)
	best.custom_minimum_size.y = 48
	side.add_child(best)
	# The idle "pick a slot or bench player" hint is stashed in HelpText; only the live selection state shows.
	var hint := ""
	if _lineup_slot != &"":
		hint = "Swapping %s" % team.scheme.label_for_slot(_lineup_slot)
	elif _lineup_bench != null:
		hint = "Placing %s" % _lineup_bench.tag()
	if hint != "":
		var hl := UiKit.label(hint, 16, UiKit.ACCENT)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		side.add_child(hl)
	if _lineup_slot != &"" or _lineup_bench != null:
		side.add_child(UiKit.button("Cancel", func():
			_lineup_slot = &""
			_lineup_bench = null
			refresh.call(), 15))
	h.add_child(side)

	var v := _vbox(8)
	v.add_child(h)
	v.add_child(_section("BENCH"))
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
		height = maxf(height, sch.ui_pos(sid).y + CARD.y + 12.0)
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
	var rel := _season().relationships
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
			line.add_point(sch.ui_pos(ids[i]) + CARD / 2.0)
			line.add_point(sch.ui_pos(ids[j]) + CARD / 2.0)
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
	var selected := s == _lineup_bench
	UiKit.style_button(b, UiKit.ACCENT.darkened(0.55) if selected else UiKit.PANEL, UiKit.ACCENT, 10)
	b.pressed.connect(func(): _lineup_click(team, s, &"", refresh))
	var row := _row(8)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.offset_top = 4
	row.offset_bottom = -4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	row.add_child(Portrait.new(s, 44, UiKit.BAD if s.is_injured() else team.color, team))
	var col := _vbox(0)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(UiKit.label(s.tag(), 17, Color.WHITE))
	var role := Scheme.best_role(s.stats)
	var st := ("INJURED %dw" % s.injury_weeks) if s.is_injured() else "%s - FAT %d" % [Scheme.ROLE_NAMES[role].to_upper(), roundi(s.fatigue)]
	col.add_child(UiKit.label(st, 11, UiKit.BAD if s.is_injured() else fatigue_color(s.fatigue)))
	row.add_child(col)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	var o := s.ovr_at_role(role)
	var nums := UiKit.rich("[color=%s]%d[/color]  %s" % [UiKit.hex(UiKit.ovr_color(o)), o, pot_dev_bb(s, 14)], 20)
	nums.autowrap_mode = TextServer.AUTOWRAP_OFF
	nums.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nums.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(nums)
	return b


## Player card: portrait, callsign, name, OVR (at the slot, or best position on the bench), POT.
func _lineup_card(team: Team, s: Soldier, slot: StringName, refresh: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CARD
	b.size = CARD
	b.clip_contents = true
	var selected := (slot != &"" and slot == _lineup_slot) or (slot == &"" and s != null and s == _lineup_bench)
	var base := UiKit.ACCENT.darkened(0.55) if selected else UiKit.PANEL
	UiKit.style_button(b, base, UiKit.ACCENT, 12)
	b.pressed.connect(func(): _lineup_click(team, s, slot, refresh))
	var box := _vbox(2)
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
		UiKit.hex(UiKit.ovr_color(o)), o, delta_bb(s.morale_ovr_delta(role), 12), pot_dev_bb(s, 13)], 18)
	nums.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(nums)
	var st := UiKit.label(("INJURED %dw" % s.injury_weeks) if s.is_injured() else ("%s · FAT %d" % [Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), roundi(s.fatigue)]),
		11, UiKit.BAD if s.is_injured() else fatigue_color(s.fatigue))
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.clip_text = true
	box.add_child(st)
	return b


func _lineup_click(team: Team, s: Soldier, slot: StringName, refresh: Callable) -> void:
	if slot != &"":
		if _lineup_bench != null:
			if _lineup_bench.is_injured():
				hub.app.toast("%s is injured." % _lineup_bench.full_name())
			else:
				team.assign(slot, _lineup_bench)
			_lineup_bench = null
		elif _lineup_slot == &"":
			_lineup_slot = slot
		elif _lineup_slot == slot:
			_lineup_slot = &""
		else:
			var other: Soldier = team.lineup.get(_lineup_slot)
			if other != null:
				team.assign(slot, other)
			_lineup_slot = &""
	elif s != null:
		if _lineup_slot != &"":
			if s.is_injured():
				hub.app.toast("%s is injured." % s.full_name())
			else:
				team.assign(_lineup_slot, s)
			_lineup_slot = &""
		else:
			_lineup_bench = null if _lineup_bench == s else s
	refresh.call()


## Weekly Training: every soldier's intensity as a four-way strip that shows what each choice costs and
## pays (XP, fatigue, injury risk), grouped into starters / bench / Green Team under a team-wide summary.
## Nothing is rebuilt on a pick: the row and the summary update in place and animate the change.
func training() -> Control:
	var season := _season()
	var team := season.user_team()
	var ctx := {
		"team": team,
		"plays": season.team_plays_this_week(team),
		"starters": team.starters(),
		"rows": [],
		"tiles": {},
	}
	var v := _vbox(8)
	v.add_child(_training_summary(ctx))

	var top := _row()
	top.add_child(UiKit.button("Auto-Set intensities", func():
		Training.ai_set_intensities(team)
		_training_refresh_all(ctx)))
	top.add_child(UiKit.button("All Normal", func():
		for so in team.org():
			so.intensity = Soldier.INTENSITY_NORMAL
		_training_refresh_all(ctx)))
	var rest_btn := UiKit.button("Rest advised", func():
		for r in ctx["rows"]:
			if r["advised"] and not r["s"].is_injured():
				r["s"].intensity = Soldier.INTENSITY_REST
		_training_refresh_all(ctx))
	ctx["rest_btn"] = rest_btn
	top.add_child(rest_btn)
	# Blanket-set everyone (healthy) to one chosen intensity: picking it from the list applies it at once.
	var set_lbl := UiKit.label("Set everyone to:", 16, UiKit.MUTED)
	set_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(set_lbl)
	var set_pick := OptionButton.new()
	set_pick.custom_minimum_size = Vector2(130, 44)
	UiKit.style_button(set_pick)
	set_pick.add_item("Choose...")
	set_pick.set_item_disabled(0, true)
	for it in Training.INTENSITIES:
		set_pick.add_item(Training.label(it))
	set_pick.select(0)
	set_pick.item_selected.connect(func(idx: int):
		if idx < 1:
			return
		var chosen: StringName = Training.INTENSITIES[idx - 1]
		for so in team.org():
			if not so.is_injured():
				so.intensity = chosen
		_training_refresh_all(ctx)
		set_pick.select(0))
	top.add_child(set_pick)
	v.add_child(top)

	var by_slot := func(a: Soldier, b: Soldier): return _slot_order(team, a) < _slot_order(team, b)
	var starters: Array = team.roster.filter(func(x: Soldier): return ctx["starters"].has(x))
	var bench: Array = team.roster.filter(func(x: Soldier): return not ctx["starters"].has(x))
	starters.sort_custom(by_slot)
	bench.sort_custom(by_slot)
	var n := 0
	for g in [["Starters", starters], ["Bench", bench], ["Green Team", team.green_team.duplicate()]]:
		var list: Array = g[1]
		if list.is_empty():
			continue
		var head := _row(14)
		head.add_child(UiKit.heading(g[0], 22))
		var cnt := UiKit.label("%d soldiers" % list.size(), 15, UiKit.MUTED)
		cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(cnt)
		v.add_child(head)
		for so: Soldier in list:
			v.add_child(_training_row(ctx, so, minf(0.6, 0.03 * n)))
			n += 1

	if not season.can_train_user_team():
		pass  # (the "training starts in Week 1" note is stashed in HelpText)
	elif season.user_trained():
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("View Results", func(): hub.open("Training Results", training_results, true), 18)))
	else:
		var go := UiKit.action_button("Confirm & Train", func():
			season.train_user_team()
			hub.replace("Training Results", training_results, true), 18)
		UiKit.dock_footer(v, UiKit.nav_footer(go))
	_training_refresh_all(ctx, true)
	return v


## What `s` would get at `intensity` this week: XP, end-of-week fatigue, injury chance and the level-ups that XP brings.
func _train_calc(ctx: Dictionary, s: Soldier, intensity: StringName) -> Dictionary:
	var team: Team = ctx["team"]
	var green := team.green_team.has(s)
	var played: bool = ctx["plays"] and not green and ctx["starters"].has(s)
	var bye: bool = not ctx["plays"]
	var xp := Training.projected_xp(team, s, intensity)
	var x := s.xp + xp
	var need := Progression.xp_to_next(s)
	var levels := 0
	while x >= need:
		x -= need
		levels += 1
	return {
		"xp": xp,
		"fat": Conditioning.projected_fatigue(s, intensity, played, bye),
		"risk": 0.0 if green else Conditioning.projected_injury_chance(s, intensity, played, bye, Facilities.medical_rating(team, s.stats[Stats.INJURY])),
		"levels": levels,
		"xp_after": x,
		"next_max": need,
	}


## Should this soldier rest? Worn out already, or Normal training would leave him exhausted or likely to get hurt.
func _train_rest_advised(ctx: Dictionary, s: Soldier) -> bool:
	if s.is_injured():
		return false
	var normal := _train_calc(ctx, s, Soldier.INTENSITY_NORMAL)
	return s.fatigue >= 65.0 or float(normal["fat"]) >= 75.0 or float(normal["risk"]) >= 0.04


static func _risk_color(p: float) -> Color:
	if p < 0.02:
		return UiKit.GOOD
	if p < 0.04:
		return Color("#eab308")
	return UiKit.BAD


## A bar that shows `cur` solid and the move towards `proj` as a lighter extension (or a lighter remainder when it falls).
## Pass max_value for the scale; `ticks` are 0..1 marks drawn across it.
func _train_dual_bar(ticks: Array = []) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(150, 14)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key in [&"back", &"front"]:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE if key == &"back" else Color.TRANSPARENT, 4))
		var fill := UiKit.flat(UiKit.INFO, 4)
		fill.content_margin_top = 0
		fill.content_margin_bottom = 0
		bar.add_theme_stylebox_override("fill", fill)
		c.add_child(bar)
		c.set_meta(key, bar)
		c.set_meta(String(key) + "_fill", fill)
	for t in ticks:
		var tick := ColorRect.new()
		tick.color = Color(0, 0, 0, 0.55)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.anchor_left = float(t)
		tick.anchor_right = float(t)
		tick.anchor_bottom = 1.0
		tick.offset_left = -1
		tick.offset_right = 1
		c.add_child(tick)
	return c


## Points a dual bar at cur -> proj. The lower value is the solid bar, the higher the lighter one behind it.
func _train_set_dual(c: Control, max_value: float, cur: float, proj: float, color_of: Callable, animate: bool) -> void:
	var lo := minf(cur, proj)
	var hi := maxf(cur, proj)
	var back: ProgressBar = c.get_meta(&"back")
	var front: ProgressBar = c.get_meta(&"front")
	back.max_value = max_value
	front.max_value = max_value
	(c.get_meta("back_fill") as StyleBoxFlat).bg_color = Color(color_of.call(hi), 0.5)
	(c.get_meta("front_fill") as StyleBoxFlat).bg_color = color_of.call(lo)
	for pair in [[back, hi], [front, lo]]:
		var bar: ProgressBar = pair[0]
		if animate and not Fx.is_reduced() and bar.is_inside_tree():
			bar.create_tween().tween_property(bar, "value", float(pair[1]), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		else:
			bar.value = float(pair[1])


func _training_row(ctx: Dictionary, s: Soldier, delay: float) -> Control:
	var team: Team = ctx["team"]
	var panel := PanelContainer.new()
	var r := {"s": s, "ctx": ctx, "panel": panel, "advised": false, "last": &""}
	var h := _row(12)
	panel.add_child(h)
	h.add_child(Portrait.new(s, 44, team.color, team))

	# Who he is (full name and the traits that drive training live in the tooltip).
	var who := _vbox(0)
	who.custom_minimum_size.x = 230
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nm := UiKit.label(s.callsign.to_upper() if s.callsign != "" else s.last_name.to_upper(), 20, Color.WHITE)
	nm.clip_text = true
	who.add_child(nm)
	var line3 := UiKit.label("%s  ·  %s  ·  AGE %d" % [_slot_tag(team, s), Scheme.ROLE_NAMES[Scheme.best_role(s.stats)].to_upper(), s.age], 14, UiKit.TEXT)
	line3.clip_text = true
	who.add_child(line3)
	who.mouse_filter = Control.MOUSE_FILTER_PASS
	who.tooltip_text = "%s\nEND %d  ·  INJ %d  ·  XP× %.2f  ·  SP %d\nEndurance shrinks fatigue gain. Injury rating lowers injury chance. XP× is his development rate (age and dev trait). SP = banked skill points." % [
		s.full_name(), s.stats[Stats.ENDURANCE], s.stats[Stats.INJURY], Progression.xp_multiplier(s), s.skill_points]
	h.add_child(who)

	# OVR and potential.
	var op := _vbox(0)
	op.custom_minimum_size.x = 84
	op.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var role := _row_role(team, s)
	var ovr := _row_ovr(team, s)
	op.add_child(_ovr_cell(ovr, s.morale_ovr_delta(role), 84, 22))
	op.add_child(_pot_cell(s, 84, 15, 7.0))
	h.add_child(op)

	# XP column: where he is, what this week adds, and what is left to the next level.
	var xcol := _vbox(2)
	xcol.custom_minimum_size.x = 170
	xcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var xtop := _row(8)
	r["xp_now"] = UiKit.label("", 14, UiKit.MUTED)
	r["xp_now"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xtop.add_child(r["xp_now"])
	r["xp_gain"] = UiKit.label("", 17, UiKit.INFO)
	xtop.add_child(r["xp_gain"])
	xcol.add_child(xtop)
	r["xp_bar"] = _train_dual_bar()
	xcol.add_child(r["xp_bar"])
	r["xp_after"] = UiKit.label("", 14, UiKit.MUTED)
	r["xp_after"].clip_text = true
	r["xp_after"].visible = false  # "N to next level" is redundant with the XP line and bar
	xcol.add_child(r["xp_after"])
	h.add_child(xcol)

	# Fatigue column: now -> after this week, with the 50 / 75 thresholds marked on the bar.
	var fcol := _vbox(2)
	fcol.custom_minimum_size.x = 170
	fcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ftop := _row(8)
	r["fat_now"] = UiKit.label("", 14, UiKit.MUTED)
	r["fat_now"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ftop.add_child(r["fat_now"])
	r["fat_after"] = UiKit.label("", 17, UiKit.TEXT)
	ftop.add_child(r["fat_after"])
	fcol.add_child(ftop)
	r["fat_bar"] = _train_dual_bar([0.5, 0.75])
	fcol.add_child(r["fat_bar"])
	r["fat_note"] = UiKit.label("", 14, UiKit.MUTED)
	r["fat_note"].clip_text = true
	r["fat_note"].visible = false  # repeated the status already shown in the fatigue line
	fcol.add_child(r["fat_note"])
	h.add_child(fcol)

	# Injury risk and the rest flag.
	var rcol := _vbox(0)
	rcol.custom_minimum_size.x = 96
	rcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rcol.tooltip_text = "Injury risk this week"
	rcol.mouse_filter = Control.MOUSE_FILTER_PASS
	r["risk"] = UiKit.label("", 20, UiKit.GOOD)
	rcol.add_child(r["risk"])
	r["flag"] = UiKit.label("", 13, UiKit.GOLD)
	rcol.add_child(r["flag"])
	h.add_child(rcol)

	# The intensity strip, or the injury notice.
	if s.is_injured():
		var inj := UiKit.label("INJURED  ·  %s  ·  %d wk\nRehab only: film study XP" % [s.injury_name, s.injury_weeks], 15, UiKit.BAD)
		inj.custom_minimum_size.x = 354
		inj.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(inj)
	else:
		var seg := _row(6)
		seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r["btns"] = {}
		r["btn_lbls"] = {}
		for it in Training.INTENSITIES:
			var b := Button.new()
			b.custom_minimum_size = Vector2(122, 44)
			b.focus_mode = Control.FOCUS_ALL
			var box := _vbox(0)
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.set_anchors_preset(Control.PRESET_FULL_RECT)
			box.alignment = BoxContainer.ALIGNMENT_CENTER
			b.add_child(box)
			var tl := UiKit.label(Training.label(it), 16, Color.WHITE)
			tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(tl)
			var sub := _row(6)
			sub.alignment = BoxContainer.ALIGNMENT_CENTER
			sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var xl := UiKit.label("", 14, UiKit.INFO)
			sub.add_child(xl)
			var fl := UiKit.label("", 14, UiKit.TEXT)
			sub.add_child(fl)
			box.add_child(sub)
			r["btns"][it] = b
			r["btn_lbls"][it] = [xl, fl]
			var pick: StringName = it
			b.pressed.connect(func():
				if s.intensity == pick:
					return
				s.intensity = pick
				_training_refresh_row(r, true)
				_training_refresh_summary(ctx))
			seg.add_child(b)
		h.add_child(seg)

	ctx["rows"].append(r)
	UiKit.fade_in(panel, delay)
	return panel


func _training_refresh_all(ctx: Dictionary, initial := false) -> void:
	for r in ctx["rows"]:
		_training_refresh_row(r, not initial)
	_training_refresh_summary(ctx)


func _training_refresh_row(r: Dictionary, animate: bool) -> void:
	var s: Soldier = r["s"]
	var ctx: Dictionary = r["ctx"]
	var it: StringName = s.intensity
	var changed: bool = r["last"] != &"" and r["last"] != it
	r["last"] = it
	var c := _train_calc(ctx, s, it)
	r["calc"] = c
	var advised := _train_rest_advised(ctx, s)
	r["advised"] = advised

	# XP: now, this week's gain, and where that leaves him.
	var xmax := float(Progression.xp_to_next(s))
	r["xp_now"].text = "XP  %d / %d" % [s.xp, int(xmax)]
	var levels := int(c["levels"])
	r["xp_gain"].text = ("+%d  LEVEL UP" % c["xp"]) if levels > 0 else "+%d" % c["xp"]
	r["xp_gain"].add_theme_color_override("font_color", UiKit.GOOD if levels > 0 else UiKit.INFO)
	var proj_in_level := xmax if levels > 0 else float(s.xp + int(c["xp"]))
	_train_set_dual(r["xp_bar"], xmax, float(s.xp), proj_in_level, func(_v): return UiKit.GOOD if levels > 0 else UiKit.INFO, animate)

	# Fatigue: now -> after, bar zones, and what that costs in matches.
	var fat := float(c["fat"])
	r["fat_now"].text = "FATIGUE  %d  %s" % [roundi(s.fatigue), Conditioning.status(s.fatigue)]
	r["fat_now"].add_theme_color_override("font_color", fatigue_color(s.fatigue))
	r["fat_after"].text = "→ %d" % roundi(fat)
	r["fat_after"].add_theme_color_override("font_color", fatigue_color(fat))
	_train_set_dual(r["fat_bar"], 100.0, s.fatigue, fat, func(v): return fatigue_color(v), animate)
	var pen := Conditioning.penalty(fat) * 100.0
	r["fat_note"].text = "%s  ·  -%.1f%% match stats" % [Conditioning.status(fat), pen]
	r["fat_note"].add_theme_color_override("font_color", fatigue_color(fat))

	# Injury risk and the flag.
	var risk := float(c["risk"])
	var risk_l: Label = r["risk"]
	if s.is_injured() or ctx["team"].green_team.has(s):
		risk_l.text = "—"
		risk_l.add_theme_color_override("font_color", UiKit.MUTED)
	else:
		risk_l.text = "%.1f%%" % (risk * 100.0)
		risk_l.add_theme_color_override("font_color", _risk_color(risk))
	var flag: Label = r["flag"]
	if advised:
		flag.text = "RESTING" if it == Soldier.INTENSITY_REST else "REST ADVISED"
		flag.add_theme_color_override("font_color", UiKit.GOOD if it == Soldier.INTENSITY_REST else UiKit.GOLD)
	else:
		flag.text = ""

	# Row outline: gold while he is advised to rest but is not resting.
	var hot := advised and it != Soldier.INTENSITY_REST
	var psb := UiKit.flat(UiKit.PANEL, 8, 2 if (hot or advised) else 1,
		UiKit.GOLD if hot else (Color(UiKit.GOOD, 0.5) if advised else UiKit.LINE))
	psb.set_content_margin_all(5)
	psb.content_margin_left = 10
	psb.content_margin_right = 10
	(r["panel"] as PanelContainer).add_theme_stylebox_override("panel", psb)

	# The strip: what each choice would do for him, the chosen one lit.
	if r.has("btns"):
		for opt in Training.INTENSITIES:
			var o: Dictionary = _train_calc(ctx, s, opt)
			var delta := roundi(float(o["fat"]) - s.fatigue)
			var lbls: Array = r["btn_lbls"][opt]
			lbls[0].text = "%d XP" % o["xp"]
			lbls[1].text = "%s%d FAT" % ["+" if delta > 0 else ("−" if delta < 0 else "±"), absi(delta)]
			lbls[1].add_theme_color_override("font_color", fatigue_color(float(o["fat"])))
			var b: Button = r["btns"][opt]
			b.tooltip_text = "%s: +%d XP%s\nFatigue %d → %d (%s)\nInjury risk %.1f%%" % [Training.label(opt), o["xp"],
				"  (level up)" if int(o["levels"]) > 0 else "", roundi(s.fatigue), roundi(float(o["fat"])),
				Conditioning.status(float(o["fat"])), float(o["risk"]) * 100.0]
			if opt == it:
				UiKit.style_button(b, UiKit.ACCENT.darkened(0.5), UiKit.ACCENT, 6, false)
				b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.5), 6, 2, UiKit.ACCENT))
			else:
				UiKit.style_button(b, UiKit.PANEL_HI, UiKit.ACCENT, 6, false)
				if advised and opt == Soldier.INTENSITY_REST:
					b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.PANEL_HI, 6, 2, UiKit.GOLD))
		if changed and animate:
			Fx.pop(r["btns"][it], 1.08, 0.25)
			Fx.flash(r["xp_gain"], 0.6, 0.5)
			Fx.flash(r["fat_after"], 0.6, 0.5)
			Fx.flash(risk_l, 0.6, 0.5)


## The team-wide summary tiles above the list.
func _training_summary(ctx: Dictionary) -> Control:
	var row := _row(12)
	for t in [["xp", "TEAM XP THIS WEEK"], ["levels", "LEVEL-UPS"], ["fat", "AVG FATIGUE AFTER"], ["inj", "EXPECTED INJURIES"], ["rest", "REST ADVISED"], ["mix", "INTENSITY MIX"]]:
		var p := UiKit.panel(UiKit.PANEL, 10)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := _vbox(2)
		p.add_child(v)
		v.add_child(UiKit.label(t[1], 13, UiKit.MUTED))
		var val := UiKit.label("", 22, UiKit.TEXT)
		v.add_child(val)
		var sub := UiKit.label("", 14, UiKit.MUTED)
		sub.clip_text = true
		sub.visible = false  # the captions under each number only restated the title
		v.add_child(sub)
		ctx["tiles"][t[0]] = {"v": val, "s": sub}
		row.add_child(p)
	return row


func _training_refresh_summary(ctx: Dictionary) -> void:
	var tiles: Dictionary = ctx["tiles"]
	var xp := 0
	var levels := 0
	var fat_now := 0.0
	var fat_after := 0.0
	var inj := 0.0
	var advised := 0
	var resting_advised := 0
	var mix := {}
	for r in ctx["rows"]:
		var s: Soldier = r["s"]
		var c: Dictionary = r["calc"]
		xp += int(c["xp"])
		if int(c["levels"]) > 0:
			levels += 1
		fat_now += s.fatigue
		fat_after += float(c["fat"])
		inj += float(c["risk"])
		if r["advised"]:
			advised += 1
			if s.intensity == Soldier.INTENSITY_REST:
				resting_advised += 1
		if not s.is_injured():
			mix[s.intensity] = int(mix.get(s.intensity, 0)) + 1
	var n := maxi(1, ctx["rows"].size())
	Fx.count_memo(tiles["xp"]["v"], "train_xp", xp, "+%d", true, 1)
	tiles["xp"]["s"].text = "across %d soldiers" % ctx["rows"].size()
	Fx.count_memo(tiles["levels"]["v"], "train_levels", levels, "%d", true, 1)
	tiles["levels"]["s"].text = "soldiers who level up"
	var avg_after := roundi(fat_after / n)
	Fx.count_memo(tiles["fat"]["v"], "train_fat", avg_after, "%d", true, -1)
	tiles["fat"]["v"].add_theme_color_override("font_color", fatigue_color(fat_after / n))
	tiles["fat"]["s"].text = "now %d" % roundi(fat_now / n)
	var inj_l: Label = tiles["inj"]["v"]
	var inj_text := "%.1f" % inj
	if inj_l.text != inj_text:
		inj_l.text = inj_text
		Fx.flash(inj_l, 0.6, 0.5)
	inj_l.add_theme_color_override("font_color", _risk_color(inj / n))
	tiles["inj"]["s"].text = "chance-weighted, this week"
	Fx.count_memo(tiles["rest"]["v"], "train_rest", advised - resting_advised, "%d", true, -1)
	tiles["rest"]["v"].add_theme_color_override("font_color", UiKit.GOLD if advised > resting_advised else UiKit.GOOD)
	tiles["rest"]["s"].text = "%d advised, %d resting" % [advised, resting_advised]
	var parts: PackedStringArray = []
	for it in Training.INTENSITIES:
		parts.append("%s %d" % [Training.label(it)[0], int(mix.get(it, 0))])
	tiles["mix"]["v"].text = "  ".join(parts)
	tiles["mix"]["v"].add_theme_font_size_override("font_size", UiKit.fs(18))
	tiles["mix"]["s"].text = "Rest · Light · Normal · Heavy"
	if ctx.has("rest_btn"):
		var rb: Button = ctx["rest_btn"]
		rb.text = "Rest advised (%d)" % (advised - resting_advised)
		rb.disabled = advised == resting_advised


## The user's weekly training results: XP gained, the new XP bar and any skill points earned.
func training_results() -> Control:
	var season := _season()
	var team := season.user_team()
	var report: Dictionary = season.user_training_report
	var v := _vbox(3)
	var total_xp := 0
	var total_sp := 0
	for r in report.values():
		total_xp += int(r["xp"])
		total_sp += int(r["points"])
	var top := _row(16)
	var summary := UiKit.label("%s training complete  -  +%d XP across the roster%s" % [season.week_label(season.week), total_xp,
		("  -  %d skill points earned" % total_sp) if total_sp > 0 else ""], 20, Color.WHITE)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(summary)
	v.add_child(top)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Continue", func(): hub.go_home(), 20)))
	var list: Array = team.org().filter(func(x: Soldier): return report.has(x.id))
	list.sort_custom(func(a: Soldier, b: Soldier): return _slot_order(team, a) < _slot_order(team, b))
	# The bars replay once per week's results, not every time the page is reopened.
	var fx_key := "%d-%d" % [season.year, season.week]
	var animate := _training_fx_key != fx_key and not Fx.is_reduced()
	_training_fx_key = fx_key
	var n := 0
	for so: Soldier in list:
		var r: Dictionary = report[so.id]
		var row := _row(14)
		var name_l := UiKit.label("%s  %s" % [_slot_tag(team, so), so.display_name()], 16, Color.WHITE)
		name_l.custom_minimum_size.x = 300
		name_l.clip_text = true
		row.add_child(name_l)
		var it_l := UiKit.label(Training.label(r["intensity"]), 15, UiKit.MUTED)
		it_l.custom_minimum_size.x = 100
		row.add_child(it_l)
		var xp_l := UiKit.label("+%d XP" % int(r["xp"]), 16, UiKit.INFO)
		xp_l.custom_minimum_size.x = 100
		row.add_child(xp_l)
		var prog: Array = Progression.xp_progress(so)
		var meter := _meter("XP", prog[0], prog[1], UiKit.INFO, "%d / %d" % [prog[0], prog[1]])
		row.add_child(meter)
		var badge: Label = null
		if int(r["points"]) > 0:
			badge = UiKit.label("  LEVEL UP  +%d SP" % int(r["points"]), 17, UiKit.GOOD)
			row.add_child(badge)
		if Progression.can_level_up(so):
			row.add_child(UiKit.label("  can level up", 15, UiKit.GOOD))
		v.add_child(_click_wrap(row, func(): open_player(so), 32))
		if animate:
			_animate_xp_row(row, meter, xp_l, badge, so, r, minf(0.8, 0.05 * n))
		n += 1
	return v


var _training_fx_key := ""
## Player page: the group just upgraded {sid, group, before (stat -> old rating), old_rating}; consumed by the rebuild.
var _stat_fx := {}


## Replays one training-results row: the "+N XP" counts up, a "+N" floats off the bar and the bar fills
## from where it was. Each level crossed fills it to the end, flashes it, stamps the LEVEL UP badge
## and washes the row green, then restarts the bar from 0 for the next level. The end state is
## always the real progress, so skipping (a click) just lands there.
func _animate_xp_row(row: Control, meter: Control, xp_l: Label, badge: Label, so: Soldier, r: Dictionary, delay: float) -> void:
	if not r.has("xp_before"):
		return
	var bar: ProgressBar = meter.get_meta(&"bar")
	var detail: Label = meter.get_meta(&"detail")
	var gained := int(r["xp"])
	var levels := int(r["levels"])
	var cur_max := Progression.xp_to_next(so)
	var final_prog: Array = Progression.xp_progress(so)
	bar.max_value = cur_max
	bar.value = int(r["xp_before"])
	detail.text = "%d / %d" % [int(r["xp_before"]), cur_max]
	if badge != null:
		badge.modulate.a = 0.0
	Fx.count_between(xp_l, 0, gained, "+%d XP", 0.6, delay)
	var tw := Fx.tween(row, true)
	tw.tween_interval(delay)
	tw.tween_callback(func():
		var frac := float(bar.value) / maxf(1.0, float(bar.max_value))
		Fx.rise_text(bar, "+%d" % gained, UiKit.INFO, 18, Vector2(bar.size.x * frac, 2)))
	var from_xp := int(r["xp_before"])
	for i in levels + 1:
		var last := i == levels
		var seg_max := cur_max
		var to_xp: int = int(final_prog[0]) if last else seg_max
		var seg_t := 0.15 + 0.6 * float(to_xp - from_xp) / maxf(1.0, float(seg_max))
		tw.tween_method(func(x: float):
			bar.value = x
			detail.text = "%d / %d" % [roundi(x), seg_max], float(from_xp), float(to_xp), seg_t).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if last:
			break
		var first := i == 0
		var next_max := cur_max
		tw.tween_callback(func():
			Fx.cue(&"level_up")
			Fx.flash(bar, 1.2, 0.5)
			Fx.wash(row, Color(UiKit.GOOD, 0.28), 0.9)
			if first and badge != null:
				Fx.stamp(badge)
			bar.max_value = next_max
			bar.value = 0
			detail.text = "0 / %d" % next_max)
		tw.tween_interval(0.3)
		cur_max = next_max
		from_xp = 0
	tw.tween_callback(func():
		bar.max_value = final_prog[1]
		bar.value = final_prog[0]
		detail.text = "%d / %d" % [final_prog[0], final_prog[1]]
		if badge != null:
			badge.modulate.a = 1.0)


func injuries() -> Control:
	var s := _season()
	var v := _vbox()
	v.add_child(_section("INJURY REPORT"))
	var rows: Array = []
	var colors := {}
	var hl := {}
	var hurt: Array = []
	for t in s.league.teams:
		for so in t.injured():
			hurt.append(so)
			if t.user_controlled:
				hl[rows.size()] = UiKit.MINE
			colors[rows.size()] = {4: UiKit.BAD}
			rows.append([t.abbrev, so.full_name(), so.age, so.injury_name, "%d wk" % so.injury_weeks, so.stats[Stats.INJURY], so.stats[Stats.TOUGHNESS]])
	if rows.is_empty():
		v.add_child(FrontEnd.empty_note("No current injuries."))
	else:
		v.add_child(UiKit.table(["TEAM", "NAME", "AGE", "INJURY", "OUT", "INJ", "TGH"], rows, [60, 220, 50, 220, 70, 50, 50], hl, colors, func(i: int): open_player(hurt[i])))
	v.add_child(_section("THIS SEASON"))
	var log_rows: Array = []
	var logged: Array = []
	for i in range(s.injury_log.size() - 1, -1, -1):
		var e: Dictionary = s.injury_log[i]
		var so: Soldier = e["soldier"]
		logged.append(so)
		var t: Team = e["team"]
		log_rows.append([s.week_label(e["week"]), t.abbrev, so.full_name(), e["name"], "%d wk" % e["weeks"]])
	if log_rows.is_empty():
		v.add_child(FrontEnd.empty_note("No injuries yet this season."))
	else:
		v.add_child(UiKit.table(["WHEN", "TEAM", "NAME", "INJURY", "OUT"], log_rows, [110, 60, 220, 220, 70], {}, {}, func(i: int): open_player(logged[i])))
	return v


func _status_text(s: Soldier) -> String:
	if s.is_injured():
		return "INJ %dw" % s.injury_weeks
	return Conditioning.status(s.fatigue)


static func fatigue_color(f: float) -> Color:
	if f < 50.0:
		return UiKit.GOOD
	if f < 75.0:
		return Color("#eab308")
	return UiKit.BAD


func team_stats() -> Control:
	var team := _season().user_team()
	var v := _vbox()
	var lines := season_totals().filter(func(t): return t["team"] == team)
	if lines.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played yet this season."))
		return v
	v.add_child(_stats_table(lines, false, &"team_stats", func(): hub.page_refresh("Team Stats", team_stats)))
	return v


## Every soldier who has played this season, any team.
func league_stats() -> Control:
	var v := _vbox()
	var lines := season_totals()
	if lines.is_empty():
		v.add_child(FrontEnd.empty_note("No matches played yet this season."))
		return v
	v.add_child(_stats_table(lines, true, &"league_stats", func(): hub.refresh_current()))
	return v


static func _stat_value(t: Dictionary, key: StringName) -> Variant:
	match key:
		&"name":
			var s: Soldier = t["soldier"]
			return s.last_name + " " + s.first_name
		&"team": return (t["team"] as Team).abbrev if t["team"] != null else ""
		&"role": return Scheme.ROLE_NAMES[Scheme.best_role((t["soldier"] as Soldier).stats)]
		&"kd": return float(t["kills"]) / maxi(1, int(t["deaths"]))
		&"hit": return float(t["hits"]) / maxi(1, int(t["shots"]))
		&"hs": return float(t["headshots"]) / maxi(1, int(t["hits"]))
	return t.get(String(key), 0)


## Sortable season stat table (one row per soldier); rows open the player card.
func _stats_table(lines: Array, show_team: bool, mode: StringName, rebuild: Callable) -> Control:
	var cols: Array = [["PLAYER", 280, &"name"]]
	if show_team:
		cols.append(["TEAM", 56, &"team"])
	cols.append_array([["POS", 90, &"role"], ["GP", 40, &"matches"], ["K", 48, &"kills"], ["D", 48, &"deaths"], ["A", 48, &"assists"],
		["K/D", 54, &"kd"], ["SAVES", 58, &"saves"], ["DMG", 66, &"damage"], ["HS", 48, &"headshots"], ["HS%", 54, &"hs"],
		["HIT%", 56, &"hit"], ["WIPES", 58, &"wipes"], ["HILL", 64, &"hill_s"], ["CAPS", 50, &"caps"], ["MVP", 48, &"mvps"]])
	var st := _sort_state(mode)
	var key: StringName = st[0]
	var desc: bool = st[1]
	var list := lines.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary):
		var va: Variant = _stat_value(a, key)
		var vb: Variant = _stat_value(b, key)
		if va == vb:
			return (a["soldier"] as Soldier).id < (b["soldier"] as Soldier).id
		return va > vb if desc else va < vb)
	var rows: Array = []
	var colors := {}
	var user := _season().user_team()
	var hl := {}
	for i in list.size():
		var t: Dictionary = list[i]
		var so: Soldier = t["soldier"]
		var row: Array = [so.display_name()]
		if show_team:
			row.append(_stat_value(t, &"team"))
			if t["team"] == user:
				hl[i] = UiKit.MINE
		row.append_array([_stat_value(t, &"role"), t["matches"], t["kills"], t["deaths"], t["assists"], "%.2f" % _stat_value(t, &"kd"),
			t["saves"], int(t["damage"]), t["headshots"], "%d%%" % roundi(100.0 * _stat_value(t, &"hs")),
			"%d%%" % roundi(100.0 * _stat_value(t, &"hit")), t["wipes"], MatchEngine._fmt_secs(t["hill_s"]), t["caps"], t["mvps"]])
		rows.append(row)
		colors[i] = {0: Color.WHITE}
	var headers: Array = []
	var widths: Array = []
	for c in cols:
		headers.append(c[0])
		widths.append(c[1])
	var table := UiKit.table(headers, rows, widths, hl, colors, func(i: int): open_player(list[i]["soldier"]))
	var old_header := table.get_child(0)
	table.remove_child(old_header)
	old_header.queue_free()
	var sort_header := _sort_header(mode, cols, rebuild)
	table.add_child(sort_header)
	table.move_child(sort_header, 0)
	return table


# --- league pages ------------------------------------------------------------------

func playoffs() -> Control:
	var s := _season()
	var v := _vbox(16)
	var first_week := s.regular_weeks + 1
	var n_div := s.divisions().size() if s.has_divisions() else 0
	if s.phase == Season.PHASE_REGULAR:
		var field := s.playoff_field()
		v.add_child(_section("IF THE SEASON ENDED TODAY"))
		v.add_child(bracket_view(false))
		var out: Array[String] = []
		for r in s.standings():
			if not field.has(r.team) and out.size() < 6:
				out.append("%s (%s)" % [r.team.name, s.record_text(r.team)])
		v.add_child(UiKit.label("In the hunt: " + ", ".join(out), 16, UiKit.MUTED))
		var stages: Array[String] = []
		for w in range(first_week, s.total_weeks() + 1):
			stages.append("%s in week %d" % [s.week_label(w), w])
		return v
	v.add_child(_section("%d PLAYOFF BRACKET" % s.year))
	v.add_child(bracket_view(false))
	return v


## The bracket with logos: projected from today's standings in the regular season, the real
## series once the playoffs start. compact = the Home pane version.
func bracket_view(compact: bool) -> Control:
	var s := _season()
	var first_week := s.regular_weeks + 1
	var projected := s.phase == Season.PHASE_REGULAR
	var seeds: Dictionary = s.playoff_seeds
	var field: Array = []
	if projected:
		field = s.playoff_field()
		seeds = {}
		for i in field.size():
			seeds[field[i]] = i + 1
	var row := _row(16 if compact else 28)
	for r in s.playoff_rounds():
		var w := first_week + r
		var col := _vbox(6)
		col.add_child(UiKit.label(s.week_label(w).to_upper(), 13, UiKit.MUTED))
		var inner := _vbox(10 if compact else 16)
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(inner)
		var n_slots := maxi(1, s.playoff_teams >> (r + 1))
		var made := 0
		if projected and r == 0:
			var order := Season.bracket_order(s.playoff_teams)
			for k in order.size() / 2:
				var a: Team = field[order[2 * k] - 1] if order[2 * k] <= field.size() else null
				var b: Team = field[order[2 * k + 1] - 1] if order[2 * k + 1] <= field.size() else null
				inner.add_child(_bracket_slot(a, b, null, seeds, compact))
				made += 1
		elif not projected:
			for m: ScheduledMatch in s.matches_for_week(w):
				inner.add_child(_bracket_slot(m.home, m.away, m, seeds, compact))
				made += 1
		for i in range(made, n_slots):
			inner.add_child(_bracket_slot(null, null, null, seeds, compact))
		row.add_child(col)
	# Champion column.
	var champ := _vbox(6)
	champ.add_child(UiKit.label("CHAMPION", 13, UiKit.MUTED))
	var cin := _vbox(6)
	cin.alignment = BoxContainer.ALIGNMENT_CENTER
	cin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	champ.add_child(cin)
	var cp := UiKit.panel(UiKit.PANEL_HI, 10)
	cp.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL_HI, 10, 2, UiKit.ACCENT if s.champion else UiKit.LINE))
	cp.custom_minimum_size = Vector2(170, 150) if compact else Vector2(220, 200)
	var cv := _vbox(6)
	cv.alignment = BoxContainer.ALIGNMENT_CENTER
	cp.add_child(cv)
	if s.champion:
		var lg := UiKit.team_logo(s.champion, 72 if compact else 110)
		lg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cv.add_child(lg)
		var cl := UiKit.label(s.champion.name, 15 if compact else 18, UiKit.ACCENT)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(cl)
	else:
		var q := UiKit.label("?", 48 if compact else 64, UiKit.MUTED)
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(q)
		var tl := UiKit.label(s.week_label(s.total_weeks()), 14, UiKit.MUTED)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(tl)
	cin.add_child(cp)
	row.add_child(champ)
	return row


## One bracket slot: both teams with logo, seed and series score (or record). A real series
## opens its preview/recap; a projected matchup is display only.
func _bracket_slot(a: Team, b: Team, m: ScheduledMatch, seeds: Dictionary, compact: bool) -> Control:
	var s := _season()
	var size := Vector2(250, 84) if compact else Vector2(330, 116)
	var logo_px := 28 if compact else 40
	var accent := UiKit.LINE
	if m != null:
		accent = m.winner().color if m.is_played() else m.home.color
	var box: Control
	if m != null:
		var btn := Button.new()
		UiKit.style_button(btn, UiKit.PANEL, accent, 10)
		btn.pressed.connect(func():
			if m.is_played():
				hub.open("Match Recap", func(): return recap(m))
			else:
				hub.open("Match Preview", func(): return preview(m)))
		box = btn
	else:
		box = UiKit.panel(UiKit.PANEL, 10)
		box.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL, 10, 1, UiKit.LINE))
	box.custom_minimum_size = size
	var v := _vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if m != null:
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 12
		v.offset_right = -12
		v.offset_top = 8
		v.offset_bottom = -8
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(v)
	for t: Team in [a, b]:
		var h := _row(8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(h)
		if t == null:
			h.add_child(UiKit.label("TBD", 15, UiKit.MUTED))
			continue
		var lost := m != null and m.is_played() and m.winner() != t
		h.add_child(UiKit.team_logo(t, logo_px))
		var mine := t == s.user_team()
		var nm := UiKit.label("(%d) %s" % [int(seeds.get(t, 0)), t.abbrev if compact else t.name], 15 if compact else 17,
			UiKit.ACCENT if mine else (UiKit.MUTED if lost else Color.WHITE))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		h.add_child(nm)
		var score := str(m.games_for(t)) if m != null and m.is_played() else s.record_text(t)
		h.add_child(UiKit.label(score, 15 if compact else 17, UiKit.MUTED if lost else UiKit.ACCENT))
		if lost:
			h.modulate.a = 0.55
	return box


## Per-team season totals (regular season and playoffs): team -> {gp, w, l, kills, deaths, ...}.
func team_aggregates() -> Dictionary:
	var s := _season()
	var agg := {}
	for t in s.league.teams:
		agg[t] = {"team": t, "gp": 0, "w": 0, "l": 0, "gw": 0, "gl": 0, "pf": 0, "pa": 0, "kills": 0, "deaths": 0, "assists": 0,
			"damage": 0.0, "shots": 0, "hits": 0, "headshots": 0, "saves": 0, "wipes": 0, "hill_s": 0.0, "caps": 0}
	var all: Array = s.regular_matches() + s.playoff_matches
	for m: ScheduledMatch in all:
		if not m.is_played():
			continue
		for t: Team in [m.home, m.away]:
			var a: Dictionary = agg[t]
			var opp := m.opponent_of(t)
			a["gp"] += 1
			a["w" if m.winner() == t else "l"] += 1
			a["gw"] += m.games_for(t)
			a["gl"] += m.games_for(opp)
			a["pf"] += m.points_for(t)
			a["pa"] += m.points_for(opp)
		for id in m.result.box:
			var line: Dictionary = m.result.box[id]
			var t: Team = m.result.teams[int(line["team"])]
			if not agg.has(t):
				continue
			var a: Dictionary = agg[t]
			for k in ["kills", "deaths", "assists", "damage", "shots", "hits", "headshots", "saves", "wipes", "hill_s", "caps"]:
				a[k] += line.get(k, 0)
	return agg


## League-wide team stats this season (regular season and playoffs), sortable.
func league_team_stats() -> Control:
	var s := _season()
	var v := _vbox()
	var list: Array = team_aggregates().values()
	var cols: Array = [["TEAM", 230, &"name"], ["DIV", 70, &"div"], ["GP", 40, &"gp"], ["W-L", 60, &"w"], ["GW-GL", 70, &"gw"], ["PF", 50, &"pf"], ["PA", 50, &"pa"],
		["K", 52, &"kills"], ["D", 52, &"deaths"], ["K/D", 50, &"kd"], ["A", 52, &"assists"], ["DMG/G", 64, &"dmg_g"], ["HIT%", 52, &"hit"],
		["HS%", 50, &"hs"], ["SAVES", 54, &"saves"], ["WIPES", 54, &"wipes"], ["HILL/G", 62, &"hill_g"], ["CAPS", 48, &"caps"], ["OVR", 44, &"ovr"]]
	var st := _sort_state(&"league_teams")
	var key: StringName = st[0]
	var desc: bool = st[1]
	var val := func(a: Dictionary, k: StringName) -> Variant:
		match k:
			&"name": return (a["team"] as Team).name
			&"div": return s.division_of(a["team"])
			&"kd": return float(a["kills"]) / maxi(1, int(a["deaths"]))
			&"dmg_g": return float(a["damage"]) / maxi(1, int(a["gp"]))
			&"hit": return float(a["hits"]) / maxi(1, int(a["shots"]))
			&"hs": return float(a["headshots"]) / maxi(1, int(a["hits"]))
			&"hill_g": return float(a["hill_s"]) / maxi(1, int(a["gp"]))
			&"ovr": return (a["team"] as Team).team_ovr()
		return a.get(String(k), 0)
	list.sort_custom(func(a: Dictionary, b: Dictionary):
		var va: Variant = val.call(a, key)
		var vb: Variant = val.call(b, key)
		if va == vb:
			return (a["team"] as Team).id < (b["team"] as Team).id
		return va > vb if desc else va < vb)
	var rows: Array = []
	var hl := {}
	var colors := {}
	for i in list.size():
		var a: Dictionary = list[i]
		var t: Team = a["team"]
		rows.append([t.name, s.division_of(t), a["gp"], "%d-%d" % [a["w"], a["l"]], "%d-%d" % [a["gw"], a["gl"]], a["pf"], a["pa"],
			a["kills"], a["deaths"], "%.2f" % val.call(a, &"kd"), a["assists"], int(val.call(a, &"dmg_g")), "%d%%" % roundi(100.0 * val.call(a, &"hit")),
			"%d%%" % roundi(100.0 * val.call(a, &"hs")), a["saves"], a["wipes"], MatchEngine._fmt_secs(val.call(a, &"hill_g")), a["caps"], t.team_ovr()])
		colors[i] = {0: Color.WHITE}
		if t.user_controlled:
			hl[i] = UiKit.MINE
	var headers: Array = []
	var widths: Array = []
	for c in cols:
		headers.append(c[0])
		widths.append(c[1])
	var table := UiKit.table(headers, rows, widths, hl, colors, func(i: int):
		var t: Team = list[i]["team"]
		hub.open(t.name, func(): return team_roster(t)))
	var old_header := table.get_child(0)
	table.remove_child(old_header)
	old_header.queue_free()
	var sort_header := _sort_header(&"league_teams", cols, func(): hub.refresh_current())
	table.add_child(sort_header)
	table.move_child(sort_header, 0)
	v.add_child(table)
	return v


func team_rankings() -> Control:
	var s := _season()
	var teams: Array = s.league.teams.duplicate()
	teams.sort_custom(func(a: Team, b: Team): return a.team_ovr() > b.team_ovr())
	var rows: Array = []
	var hl := {}
	for i in teams.size():
		var t: Team = teams[i]
		if t.user_controlled:
			hl[i] = UiKit.MINE
		var best: Soldier = t.roster[0]
		for so in t.roster:
			if so.best_ovr() > best.best_ovr():
				best = so
		rows.append([i + 1, t.name, t.team_ovr(), s.record_text(t), best.full_name(), best.best_ovr()])
	var v := _vbox()
	v.add_child(UiKit.table(["#", "TEAM", "OVR", "RECORD", "BEST PLAYER", "OVR"], rows, [30, 260, 50, 80, 220, 50], hl))
	return v


func news() -> Control:
	var v := _vbox(10)
	var items := headlines(40)
	if not _season().news.digest_steps(_season()).is_empty():
		var recaps := UiKit.button("OFFSEASON RECAPS", func(): hub.open_offseason_recap(), 16)
		UiKit.style_primary(recaps)
		recaps.custom_minimum_size = Vector2(240, 40)
		v.add_child(recaps)
	var wire: Array = _season().news.latest(15)
	if not wire.is_empty():
		v.add_child(_section("LEAGUE WIRE"))
		for n in wire:
			v.add_child(_wire_panel(n))
		v.add_child(_section("RESULTS"))
	var d := _season().draft
	if not d.news.is_empty():
		v.add_child(_section("PROSPECT WATCH  -  %d draft class" % d.year))
		var recent: Array = d.news.slice(maxi(0, d.news.size() - 6))
		recent.reverse()
		for n in recent:
			v.add_child(_story_panel(n, true))
		v.add_child(_section("RESULTS"))
	var th: Array = _season().trades.history
	if not th.is_empty():
		v.add_child(_section("TRADES"))
		for i in range(th.size() - 1, maxi(-1, th.size() - 9), -1):
			var tp := UiKit.panel(UiKit.PANEL, 8)
			tp.add_child(UiKit.rich(trade_headline(th[i]), 17))
			v.add_child(tp)
		v.add_child(_section("RESULTS"))
	var rel := _relations_news()
	if not rel.is_empty():
		v.add_child(_section("PLAYER RELATIONS"))
		for h in rel:
			var rp := UiKit.panel(UiKit.PANEL, 8)
			rp.add_child(UiKit.rich(h, 17))
			v.add_child(rp)
		v.add_child(_section("RESULTS"))
	if items.is_empty():
		v.add_child(FrontEnd.empty_note("No news yet. Play some matches."))
	for h in items:
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.rich(h, 17))
		v.add_child(p)
	return v


## Save (saving = true) or load page: the autosave plus the manual slots.
func save_load(saving: bool) -> Control:
	var v := _vbox(12)
	v.add_child(_section("SAVE FRANCHISE" if saving else "LOAD FRANCHISE"))
	for slot in range(SaveSystem.AUTO_SLOT if not saving else 1, SaveSystem.SLOTS + 1):
		v.add_child(save_slot_tile(slot, saving, hub.app, func(): hub.replace(hub.page_stack[-1]["title"], func(): return save_load(saving))))
	return v


## One slot tile; shared by the hub page and the title screen's load menu.
static func save_slot_tile(slot: int, saving: bool, app: Node, refresh: Callable) -> Control:
	var info := SaveSystem.slot_info(slot)
	var name := "AUTOSAVE" if slot == SaveSystem.AUTO_SLOT else "SLOT %d" % slot
	var body := "[color=#8b97ab]Empty[/color]"
	if not info.is_empty():
		body = "[color=white]%s[/color]   %s season  -  %s\n[color=#8b97ab]saved %s[/color]" % [UiKit.esc(String(info.get("team", "?"))),
			str(info.get("year", "?")), String(info.get("week", "")), String(info.get("saved_at", "")).replace("T", " ")]
	var cb := func():
		if saving:
			var err := SaveSystem.save(app.season, slot, name)
			app.toast("Saved to %s." % name.to_lower() if err == "" else err)
			refresh.call()
		elif info.is_empty():
			app.toast("That slot is empty.")
		else:
			app.load_franchise(slot)
	var t := UiKit.tile(name, body, Vector2(720, 96), UiKit.ACCENT if not info.is_empty() else UiKit.MUTED, cb)
	if saving or not info.is_empty():
		return t
	t.disabled = true
	return t


## One league-wire story (LeagueNews item).
## One league-wire story. With `link`, clicking it opens the page of the soldier it is about.
func _wire_panel(n: Dictionary, link := true) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 8)
	var accent := UiKit.ACCENT
	var h := _row(12)
	p.add_child(h)
	for ab in n.get("teams", []):
		var t: Team = _season().league.team_by_abbrev(ab)
		if t != null:
			h.add_child(UiKit.team_logo(t, 52))
			# Dark primaries (Seattle green, Atlanta black...) fall back to the secondary colour.
			accent = t.color if t.color.get_luminance() >= 0.35 else t.color2
			while accent.get_luminance() < 0.45:
				accent = accent.lightened(0.2)
			break
	var body := UiKit.rich("[color=%s]%s[/color]  [color=#8b97ab]-  %s %d[/color]\n%s" % [UiKit.hex(accent), UiKit.esc(String(n["headline"])),
		n["when"], n["year"], UiKit.esc(String(n["body"]))], 17)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(body)
	var who := _soldier_any(int(n.get("soldier_id", 0))) if link else null
	if who != null:
		_ignore_mouse(h)
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		p.mouse_entered.connect(func(): p.modulate = Color(1.12, 1.12, 1.12))
		p.mouse_exited.connect(func(): p.modulate = Color.WHITE)
		p.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				open_player(who))
	return p


## Starter promises judged and talks that broke down, newest season first (BBCode).
func _relations_news() -> Array[String]:
	var s := _season()
	var out: Array[String] = []
	for i in range(s.promise_log.size() - 1, -1, -1):
		var p: Dictionary = s.promise_log[i]
		if int(p["year"]) < s.year - 1:
			break
		var so: Soldier = p["soldier"]
		var t: Team = p["team"]
		if p["kept"]:
			out.append("[color=#22c55e]PROMISE KEPT[/color]  -  %s (%s) started %d of %d games, as promised. His trust in the club grows." % [UiKit.esc(so.display_name()), t.abbrev, p["started"], p["games"]])
		else:
			out.append("[color=#ef4444]PROMISE BROKEN[/color]  -  %s (%s) was promised a starting job but started only %d of %d games.%s" % [UiKit.esc(so.display_name()), t.abbrev,
				p["started"], p["games"], " [color=#f59e0b]He has requested a trade.[/color]" if p["request"] else ""])
	for id in s.negotiations:
		var n: Negotiation = s.negotiations[id]
		if n.state == Negotiation.WALKED:
			out.append("[color=#ef4444]TALKS COLLAPSE[/color]  -  %s walked away from %s's table and will test free agency." % [UiKit.esc(n.soldier.display_name()), UiKit.esc(n.team.name)])
	return out


## Most recent first. Generated from match results.
func headlines(limit: int) -> Array[String]:
	var s := _season()
	var out: Array[String] = []
	for w in range(s.total_weeks(), 0, -1):
		var potw := SeasonReview.player_of_week(s, w)
		if not potw.is_empty():
			out.append("[color=#f59e0b]PLAYER OF THE WEEK[/color]  -  %s\n%s" % [s.week_label(w), potw_text(potw)])
			if out.size() >= limit:
				return out
		for m in s.matches_for_week(w):
			if not m.is_played():
				continue
			var win: Team = m.winner()
			var lose: Team = m.loser()
			var mvp := _soldier(m.result.mvp_id)
			var line: Dictionary = m.result.box.get(m.result.mvp_id, {})
			var verb := "edge" if m.games_for(lose) == 1 else "sweep"
			var txt := "[color=white]%s %s %s %d-%d[/color]  -  %s" % [UiKit.esc(win.name), verb, UiKit.esc(lose.name),
				m.games_for(win), m.games_for(lose), s.week_label(w)]
			if mvp and not line.is_empty():
				txt += "\n%s named MVP with %d kills and %d damage." % [UiKit.esc(mvp.full_name()), line["kills"], line["damage"]]
			if m.stage == Season.STAGE_FINAL:
				txt = "[color=#f59e0b]CHAMPIONS![/color] " + txt
			out.append(txt)
			if out.size() >= limit:
				return out
	return out


## "Jared "Ghost" Barrett (ATL) - 14 K, 4 A, 3 saves, 1:20 on the hill vs Denver" (BBCode).
func potw_text(p: Dictionary) -> String:
	var so: Soldier = p["soldier"]
	var team: Team = p["team"]
	var line: Dictionary = p["line"]
	var r: MatchResult = p["result"]
	var opp: Team = r.teams[1] if r.teams[0] == team else r.teams[0]
	var bits: PackedStringArray = ["%d K" % line["kills"], "%d A" % line["assists"]]
	if int(line.get("saves", 0)) > 0:
		bits.append("%d saves" % line["saves"])
	if int(line.get("wipes", 0)) > 0:
		bits.append("%d wipes" % line["wipes"])
	if float(line.get("hill_s", 0.0)) >= 1.0:
		bits.append("%s on the hill" % MatchEngine._fmt_secs(line["hill_s"]))
	bits.append("%d dmg" % line["damage"])
	return "[color=white]%s[/color] (%s)  -  %s vs %s" % [UiKit.esc(so.display_name()), team.abbrev, ", ".join(bits), UiKit.esc(opp.name)]


## Gold banner for the week's best performer; clicking opens his player card.
func _potw_banner(p: Dictionary, week_text: String) -> Control:
	var so: Soldier = p["soldier"]
	var team: Team = p["team"]
	var pane := PanelContainer.new()
	var normal := UiKit.flat(UiKit.ACCENT.darkened(0.8), 8, 2, UiKit.ACCENT.darkened(0.4))
	var hover := UiKit.flat(UiKit.ACCENT.darkened(0.7), 8, 2, UiKit.ACCENT)
	for sb: StyleBoxFlat in [normal, hover]:
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
	pane.add_theme_stylebox_override("panel", normal)
	pane.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var r := _row(18)
	var face := Portrait.new(so, 72, team.color, team)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(face)
	var col := _vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(UiKit.label("PLAYER OF THE WEEK  -  %s" % week_text.to_upper(), 14, UiKit.ACCENT))
	col.add_child(UiKit.label(so.tag(), 24, Color.WHITE))
	var line := UiKit.rich(potw_text(p), 15)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(line)
	r.add_child(col)
	pane.add_child(r)
	_ignore_mouse(r)
	pane.mouse_entered.connect(func(): pane.add_theme_stylebox_override("panel", hover))
	pane.mouse_exited.connect(func(): pane.add_theme_stylebox_override("panel", normal))
	pane.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			open_player(so))
	return pane


func sim_options() -> Control:
	var s := _season()
	var v := _vbox(14)
	v.add_child(UiKit.label("Current: %d season, %s" % [s.year, hub._phase_text()], 18, Color.WHITE))
	var b1 := UiKit.action_button("Sim to end of regular season", func():
		s.sim_to_end_of_regular_season()
		hub.page_stack.clear()
		hub.refresh()
		hub.app.toast("Regular season complete."), 18)
	b1.disabled = s.phase != Season.PHASE_REGULAR
	b1.custom_minimum_size = Vector2(420, 52)
	b1.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b1)
	var b2 := UiKit.button("Sim to end of season (through the Final)", func():
		s.sim_to_end_of_season()
		hub.page_stack.clear()
		hub.refresh()
		hub.app.toast("%s win the title." % (s.champion.name if s.champion else "-")), 18)
	b2.disabled = s.phase == Season.PHASE_OFFSEASON
	b2.custom_minimum_size = Vector2(420, 52)
	UiKit.style_button(b2)
	b2.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b2)
	return v


func coming_soon(title: String, bullets: Array) -> Control:
	var v := _vbox(12)
	v.add_child(UiKit.label("%s is laid out but not built yet." % title, 22, Color.WHITE))
	v.add_child(_section("PLANNED"))
	for b in bullets:
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.label("-  " + str(b), 17))
		v.add_child(p)
	return v


# --- scouting & draft --------------------------------------------------------------

const TIER_COLORS := [Color("#ef4444"), Color("#f97316"), Color("#e5e7eb"), Color("#38bdf8"), Color("#22c55e")]

## Position filter shared by the scouting list and the draft room (-1 = all).
var role_filter := -1


func _filter_row(title: String, rebuild: Callable) -> HBoxContainer:
	var row := _row(8)
	var options := [[-1, "All"], [Scheme.Role.FRONTMAN, "Frontman"], [Scheme.Role.CENTER, "Center"], [Scheme.Role.FLEX, "Flex"]]
	for o in options:
		var val: int = o[0]
		var b := _seg(o[1], role_filter == val, func():
			role_filter = val
			hub.replace(title, rebuild), 15)
		b.custom_minimum_size.x = 110
		row.add_child(b)
	row.add_child(_fav_toggle(title, rebuild))
	return row


## Shared "★ Favorites" filter toggle (Scouting, Draft Room, Mock Draft).
func _fav_toggle(title: String, rebuild: Callable) -> Button:
	var b := UiKit.button("[ ★ Favorites ]" if favorites_only else "★ Favorites", func():
		favorites_only = not favorites_only
		hub.replace(title, rebuild), 15)
	b.tooltip_text = "Show only prospects you've starred."
	return b


## Scouting-only filters: home region ("" = all) and favorites only.
var region_filter := ""
var favorites_only := false


func _filtered(list: Array[Prospect]) -> Array[Prospect]:
	var out: Array[Prospect] = []
	for p in list:
		if role_filter != -1 and int(p.listed_role) != role_filter:
			continue
		if region_filter != "" and LeagueData.region_of(p.soldier.home_state) != region_filter:
			continue
		if favorites_only and not p.favorite:
			continue
		out.append(p)
	return out


const AREA_COLORS := {"A": Color("#22c55e"), "B+": Color("#38bdf8"), "B": Color("#38bdf8"), "C+": Color("#e5e7eb"), "C": Color("#e5e7eb"),
	"D": Color("#f97316"), "F": Color("#ef4444")}


## Scouting toolbar: the once-a-season region scout, auto-scout and the draft shortcuts in one panel.
func _scout_toolbar(d: Draft) -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 4)
	var h := _row(28)
	var reg := _vbox(4)
	var rr := _row(6)
	for region in LeagueData.DIVISIONS:
		var rname: String = region
		var b := UiKit.button("%s (%d)" % [rname, d.in_region(rname).size()], func():
			var n := d.scout_region(rname)
			hub.app.toast("Scouted %d prospects from the %s region." % [n, rname] if n >= 0 else "Region scout already used this season.")
			hub.replace("Scouting", scouting), 15)
		b.disabled = d.region_scouted != "" or _season().preseason_camp
		rr.add_child(b)
	reg.add_child(rr)
	# The free once-a-season region scout goes away once it has been used.
	if d.region_scouted == "":
		h.add_child(reg)
	var auto := _vbox(4)
	var ar := _row(6)
	for lvl in Draft.AUTO_SCOUT_LEVELS:
		var level: int = lvl
		var b := UiKit.button("Up to %d points" % level, func():
			var n := d.auto_scout(level)
			hub.app.toast("Auto-scouted %d prospects. %d points left." % [n, d.scout_points])
			hub.replace("Scouting", scouting), 15)
		b.disabled = d.scout_points <= 0
		ar.add_child(b)
	auto.add_child(ar)
	h.add_child(auto)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	# The Mock Draft / Draft Room buttons are tabs of the Draft view now.
	pn.add_child(h)
	return pn


## Position and region filters plus the favorites toggle on one line, the grade legend on the right.
func _scout_filters() -> Control:
	var h := _row(10)
	h.add_child(UiKit.label("POSITION", 12, UiKit.MUTED))
	for o in [[-1, "All"], [Scheme.Role.FRONTMAN, "Frontman"], [Scheme.Role.CENTER, "Center"], [Scheme.Role.FLEX, "Flex"]]:
		var val: int = o[0]
		h.add_child(_seg(o[1], role_filter == val, func():
			role_filter = val
			hub.replace("Scouting", scouting), 15))
	var gap := Control.new()
	gap.custom_minimum_size.x = 18
	h.add_child(gap)
	h.add_child(UiKit.label("REGION", 12, UiKit.MUTED))
	for region in [""] + LeagueData.DIVISIONS:
		var reg: String = region
		h.add_child(_seg("All" if reg == "" else reg, region_filter == reg, func():
			region_filter = reg
			hub.replace("Scouting", scouting), 15))
	h.add_child(_fav_toggle("Scouting", scouting))
	# The grade legend ("Grades: Poor ... Elite") was removed.
	return h


## Prospect table layout (shared by Scouting and the Draft Room): portrait, name/age/pos,
## projection, one column per stat group, then the action button. The name and group
## columns stretch to fill the window; the rest are fixed.
const PCOL_PORTRAIT := 38
const PCOL_NAME := 210
const PCOL_PROJ := 112
const PCOL_AREA := 66
const PCOL_GROUP := 130
const PCOL_ACTION := 96
const PCOL_STAR := 44
const PCOL_SEP := 10
## Space after the stretching columns: the row's right padding, then separator, action, separator, star.
const PCOL_TRAIL := 14 + PCOL_SEP + PCOL_ACTION + PCOL_SEP + PCOL_STAR
const PCOL_NAME_STRETCH := 1.4
const PCOL_GROUP_STRETCH := 1.0


## Sortable prospect header (shared by Scouting and the Draft Room).
func _prospect_header(rebuild: Callable) -> Control:
	var cols := [["", PCOL_PORTRAIT], ["PROSPECT", PCOL_NAME, &"name", PCOL_NAME_STRETCH], ["SCOUT", PCOL_AREA, &"area"], ["PROJECTED", PCOL_PROJ, &"proj"]]
	for g in Stats.GROUP_ORDER:
		cols.append([Stats.GROUP_LABELS[g].to_upper(), PCOL_GROUP, g, PCOL_GROUP_STRETCH])
	return _sort_header(&"prospects", cols, rebuild, PCOL_TRAIL)


## Sort value for a prospect column: a group sorts by the middle of its scouted window
## (unscouted groups sink to the bottom).
func _prospect_value(p: Prospect, key: StringName) -> Variant:
	match key:
		&"name": return p.soldier.last_name + " " + p.soldier.first_name
		&"proj": return p.projected_rank
		&"area": return -_area_rank(p.scout_grade().trim_suffix("?"))
	var w: Variant = p.reveals.get(key)
	if w == null:
		return -1.0
	return ((w as Vector2i).x + (w as Vector2i).y) / 2.0


func _area_rank(g: String) -> int:
	for i in Draft.AREA_GRADES.size():
		if Draft.AREA_GRADES[i][0] == g:
			return i
	return Draft.AREA_GRADES.size()


## Prospects in the current prospect sort (default: the consensus big board).
func _sorted_prospects(list: Array[Prospect]) -> Array[Prospect]:
	var st := _sort_state(&"prospects")
	var key: StringName = st[0]
	var desc: bool = st[1]
	if key == &"proj":
		desc = not desc  # rank 1 is the best, so "best first" means ascending
	var out: Array[Prospect] = list.duplicate()
	out.sort_custom(func(a: Prospect, b: Prospect):
		var va: Variant = _prospect_value(a, key)
		var vb: Variant = _prospect_value(b, key)
		if va == vb:
			return a.projected_rank < b.projected_rank
		return va > vb if desc else va < vb)
	return out


const TIER_WORDS := ["Poor", "Below avg", "Average", "Good", "Elite"]


## One grade column in the table: the tier bar, then the revealed grade in its color (a range shows
## its two ends as generic words; a pinned group shows the group's own tier name).
func _grade_cell(g: StringName, w: Variant) -> Control:
	var v := _vbox(4)
	v.custom_minimum_size.x = PCOL_GROUP
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = PCOL_GROUP_STRETCH
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(TierBar.new(w, 10.0))
	var txt := "[color=#8b97ab]not scouted[/color]"
	if w != null:
		var wv: Vector2i = w
		if wv.x == wv.y:
			txt = "[color=%s]%s[/color]" % [UiKit.hex(TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		else:
			txt = "[color=%s]%s[/color] [color=#8b97ab]to[/color] [color=%s]%s[/color]" % [UiKit.hex(TIER_COLORS[wv.x]), TIER_WORDS[wv.x],
				UiKit.hex(TIER_COLORS[wv.y]), TIER_WORDS[wv.y]]
	var l := UiKit.rich(txt, 14)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.clip_contents = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l)
	return v


func _two_lines(top: String, top_color: Color, bottom: String, width: int, top_size := 16, bottom_color := UiKit.MUTED, stretch := 0.0) -> Control:
	var v := _vbox(2)
	v.custom_minimum_size.x = width
	if stretch > 0.0:
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_stretch_ratio = stretch
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var a := UiKit.label(top, top_size, top_color)
	a.clip_text = true
	v.add_child(a)
	if bottom != "":
		var b := UiKit.label(bottom, 13, bottom_color)
		b.clip_text = true
		v.add_child(b)
	return v


## One prospect row: the row itself opens the scouting report; the action button sits at the end.
func _prospect_row(p: Prospect, action_text: String, action_enabled: bool, action: Callable) -> Control:
	var row := _row(PCOL_SEP)
	var info := Button.new()
	UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(PCOL_PORTRAIT + PCOL_NAME + PCOL_AREA + PCOL_PROJ + PCOL_GROUP * Stats.GROUP_ORDER.size()
		+ PCOL_SEP * (3 + Stats.GROUP_ORDER.size()) + 28, 50)
	info.pressed.connect(func(): hub.open(p.soldier.full_name(), func(): return prospect(p)))
	var hb := _row(PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 3
	hb.offset_bottom = -3
	info.add_child(hb)
	var face := Portrait.new(p.soldier, PCOL_PORTRAIT)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(face)
	hb.add_child(_two_lines(("★ " if p.favorite else "") + p.soldier.full_name(), Color.WHITE,
		"age %d  -  %s  -  %s" % [p.soldier.age, Scheme.ROLE_NAMES[p.listed_role], p.soldier.home_state], PCOL_NAME, 17, UiKit.MUTED, PCOL_NAME_STRETCH))
	var gr := p.scout_grade().trim_suffix("?")
	var area := UiKit.label(p.scout_grade(), 20, AREA_COLORS.get(gr, UiKit.TEXT))
	area.custom_minimum_size.x = PCOL_AREA
	area.tooltip_text = ("Confirmed grade: fully scouted, this is where he really ranks in the class\n(A = top 5%%, F = bottom)." if p.grade_confirmed() else
		"Scout grade: your area scouts' quick read on where he ranks in this class\n(A = top 5%%, F = bottom). A noisy hint - scout him to %d points to confirm his true grade.") % ([] if p.grade_confirmed() else [Draft.MAX_POINTS_PER_PROSPECT])
	area.mouse_filter = Control.MOUSE_FILTER_PASS
	area.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	area.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(area)
	var status := "scouted %d/%d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]
	if not p.is_available():
		status = "pick %d - %s" % [p.pick_number, p.drafted_by.abbrev]
	hb.add_child(_two_lines(Draft.projection_text(p.projected_rank), UiKit.ACCENT, status, PCOL_PROJ, 15))
	for g in Stats.GROUP_ORDER:
		var cell := _grade_cell(g, p.reveals.get(g))
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(cell)
	row.add_child(info)
	var act := UiKit.action_button(action_text, action, 15) if action_enabled and action_text.begins_with("Draft") else UiKit.button(action_text, action, 15)
	act.custom_minimum_size = Vector2(PCOL_ACTION, 50)
	act.disabled = not action_enabled
	row.add_child(act)
	if p.is_available():
		var star := UiKit.button("★" if p.favorite else "☆", func():
			p.favorite = not p.favorite
			hub.refresh_current(), 18)
		star.custom_minimum_size = Vector2(PCOL_STAR, 50)
		star.tooltip_text = "Favorite: auto-scout covers favorites first"
		row.add_child(star)
	else:
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(PCOL_STAR, 50)
		row.add_child(pad)
	return row


func _scout_and_toast(p: Prospect) -> void:
	var gs := _season().draft.scout(p)
	if gs.is_empty():
		hub.app.toast("Can't scout %s." % p.soldier.short_name())
		return
	var parts: PackedStringArray = []
	for g in gs:
		parts.append("%s: %s" % [Stats.GROUP_LABELS[g], Draft.window_text(g, p.reveals[g])])
	var note := ""
	if not p.notes.is_empty():
		note = "\nNew note: " + String(p.notes[-1]["text"])
	hub.app.toast("%s  %s%s" % [p.soldier.short_name(), "   ".join(parts), note])


func _grade_legend() -> Control:
	var names := ["Poor", "Below average", "Average", "Good", "Elite"]
	var parts: PackedStringArray = []
	for i in names.size():
		parts.append("[color=%s]%s[/color]" % [UiKit.hex(TIER_COLORS[i]), names[i]])
	var legend := UiKit.rich("[color=#8b97ab]Grades:[/color]  " + "   ".join(parts), 14)
	legend.autowrap_mode = TextServer.AUTOWRAP_OFF
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return legend


var _scout_help_open := false


## Title, the scout points on hand and the how-it-works toggle.
func _scout_banner(d: Draft) -> Control:
	var h := _row(20)
	var left := _vbox(2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UiKit.display("%d DRAFT CLASS" % d.year, 22, UiKit.TEXT))
	# The "scout a prospect to sharpen his grades..." subtitle and the "How scouting works" toggle were removed (HelpText).
	h.add_child(left)
	var pts := UiKit.panel(UiKit.PANEL_HI, 6)
	var pv := _row(10)
	var big := UiKit.label(str(d.scout_points), 22, UiKit.INFO)
	big.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.add_child(big)
	var sub := UiKit.label("SCOUT POINTS  (+%d / week)" % _season().scout_points_per_week(), 13, UiKit.MUTED)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv.add_child(sub)
	pts.add_child(pv)
	pts.tooltip_text = "Unspent points carry over."
	h.add_child(pts)
	return h


func _scout_help() -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 10)
	var l := UiKit.label("SCOUT is the grade from your area scouts: a quick read on where he ranks in the whole class (A = top 5%%, F = bottom) - a noisy hint, marked with a '?'. Scout him to %d points and the '?' drops: that's his true grade.\nEach point scouts 2 random stat groups: the first look shows a 3-grade range, a second narrows it to 2; once every group is down to 2 grades, each point pins 1 group to its exact grade. Every point also adds a NOTE about one rating in those groups - where it ranks in the class.\nProjected rounds are the league consensus. His potential stays hidden until draft day." % Draft.MAX_POINTS_PER_PROSPECT, 14, UiKit.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pn.add_child(l)
	return pn


## The latest prospect stories, two across.
func _scout_news(d: Draft) -> Control:
	var v := _vbox(6)
	var h := _row(10)
	var recent: Array = d.news.slice(maxi(0, d.news.size() - 2))
	recent.reverse()
	for n in recent:
		var card := _story_panel(n, true, true)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(card)
	v.add_child(h)
	return v


func scouting() -> Control:
	var d := _season().draft
	var v := _vbox(8)
	v.add_child(_scout_banner(d))
	if _scout_help_open:
		v.add_child(_scout_help())
	if _season().preseason_camp:
		v.add_child(UiKit.label("Scouting opens in Week 1. Your first %d points arrive when training camp ends." % _season().scout_points_per_week(), 18, UiKit.ACCENT))
	v.add_child(_scout_toolbar(d))
	if not d.news.is_empty():
		v.add_child(_scout_news(d))
	v.add_child(_scout_filters())
	var list := _sorted_prospects(_filtered(d.prospects))
	var rows := _vbox(3)
	rows.add_child(_prospect_header(func(): hub.replace("Scouting", scouting)))
	for p in list:
		var prospect_ref := p
		rows.add_child(_prospect_row(p, "Scout", d.can_scout(p), func():
			_scout_and_toast(prospect_ref)
			hub.replace("Scouting", scouting)))
	v.add_child(rows)
	return v


## The scouting report on one prospect: who he is, a tier bar per stat group and the notes each scout point earned.
func prospect(p: Prospect) -> Control:
	var d := _season().draft
	var v := _vbox(14)
	v.add_child(_prospect_hero(p, d))
	var cols := _row(18)
	var left := _vbox(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 3.0
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for g in Stats.GROUP_ORDER:
		grid.add_child(_prospect_group_card(p, g))
	left.add_child(grid)
	cols.add_child(left)
	var right := _vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 2.0
	right.add_child(_prospect_notes(p))
	var stories: Array = d.news_for(p)
	if not stories.is_empty():
		for n in stories:
			right.add_child(_story_panel(n, false))
	cols.add_child(right)
	v.add_child(cols)
	return v


## Portrait, name, origin and the headline numbers, with the scout / favorite buttons.
func _prospect_hero(p: Prospect, d: Draft) -> Control:
	var s := p.soldier
	var pn := UiKit.panel(UiKit.PANEL, 12)
	var h := _row(24)
	var face := Portrait.new(s, 150)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(face)
	var mid := _vbox(6)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(UiKit.label(("%s %s" % [s.first_name, s.last_name]).to_upper(), 15, UiKit.ACCENT))
	var callsign := ("\"%s\"" % s.callsign.to_upper()) if s.callsign != "" else s.last_name.to_upper()
	mid.add_child(UiKit.label(callsign, 40, Color.WHITE))
	var origin := LeagueData.state_name(s.home_state) if s.home_state != "" else "Unknown"
	var region := LeagueData.region_of(s.home_state) if s.home_state != "" else ""
	var tail := ""
	if not p.is_available():
		tail = "   -   DRAFTED BY %s, PICK %d" % [p.drafted_by.name.to_upper(), p.pick_number]
	mid.add_child(UiKit.label("%s PROSPECT   -   AGE %d   -   %s%s%s" % [Scheme.ROLE_NAMES[p.listed_role].to_upper(), s.age, origin.to_upper(),
		(" (%s)" % region.to_upper()) if region != "" else "", tail], 15, UiKit.MUTED))
	if s.callsign == "":
		mid.add_child(UiKit.label("No callsign yet - he earns one when he is drafted.", 13, UiKit.MUTED))
	var facts := _row(12)
	var gr := p.scout_grade().trim_suffix("?")
	facts.add_child(_fact_box("SCOUT GRADE", "[color=%s]%s[/color]" % [UiKit.hex(AREA_COLORS.get(gr, UiKit.TEXT)), p.scout_grade()]))
	facts.add_child(_fact_box("PROJECTED", "[color=#f59e0b]%s[/color]" % Draft.projection_text(p.projected_rank)))
	facts.add_child(_fact_box("BIG BOARD", "#%d" % p.projected_rank))
	facts.add_child(_fact_box("POTENTIAL", "[color=#8b97ab]Unknown[/color]"))
	facts.add_child(_fact_box("SCOUTED", "%d / %d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]))
	mid.add_child(facts)
	h.add_child(mid)
	var actions := _vbox(8)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pts := UiKit.rich("[color=#38bdf8][font_size=30]%d[/font_size][/color]  scout points" % d.scout_points, 16)
	pts.autowrap_mode = TextServer.AUTOWRAP_OFF
	actions.add_child(pts)
	var b := UiKit.button("Scout (1 point)", func():
		_scout_and_toast(p)
		hub.replace(s.full_name(), func(): return prospect(p)), 18)
	b.custom_minimum_size = Vector2(220, 48)
	b.disabled = not d.can_scout(p)
	actions.add_child(b)
	var fav := UiKit.button("★ Favorited" if p.favorite else "☆ Favorite", func():
		p.favorite = not p.favorite
		hub.replace(s.full_name(), func(): return prospect(p)), 16)
	fav.tooltip_text = "Star this prospect to filter for him in Scouting, the Draft Room and the Mock Draft."
	actions.add_child(fav)
	if not p.is_available() and d.is_complete():
		actions.add_child(UiKit.button("Full profile", func(): open_player(s), 16))
	h.add_child(actions)
	pn.add_child(h)
	return pn


## One stat group: name and times scouted, the tier bar and what the window says.
func _prospect_group_card(p: Prospect, g: StringName) -> Control:
	var times: int = p.scouts.get(g, 0)
	var w: Variant = p.reveals.get(g)
	var pn := UiKit.panel(UiKit.PANEL, 10)
	pn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := _vbox(8)
	var head := _row(8)
	var title := UiKit.display(Stats.GROUP_LABELS[g].to_upper(), 20, UiKit.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var dots := ""
	for i in Draft.WINDOW_WIDTHS.size():
		dots += "●" if i < times else "○"
	var dl := UiKit.label("%s  %s" % [dots, "not scouted" if w == null else ("scouted %d time%s" % [times, "" if times == 1 else "s"])], 13, UiKit.MUTED)
	dl.tooltip_text = "Each scout look narrows the window: 5 grades, then 3, then 2, then his exact grade."
	head.add_child(dl)
	v.add_child(head)
	v.add_child(TierBar.new(w, 26.0))
	var line := _row(0)
	if w == null:
		pass  # ("Spend a scout point to get a first look." is stashed in HelpText)
	else:
		var wv: Vector2i = w
		var txt: String
		if wv.x == wv.y:
			txt = "[color=%s]%s[/color]  [color=#8b97ab]exact grade[/color]" % [UiKit.hex(TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		else:
			txt = "[color=%s]%s[/color]  [color=#8b97ab]to[/color]  [color=%s]%s[/color]" % [UiKit.hex(TIER_COLORS[wv.x]), Draft.tier_name(g, wv.x),
				UiKit.hex(TIER_COLORS[wv.y]), Draft.tier_name(g, wv.y)]
		var r := UiKit.rich(txt, 17)
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
		line.add_child(r)
	v.add_child(line)
	pn.add_child(v)
	return pn


const NOTE_COLORS := {2: Color("#22c55e"), 1: Color("#38bdf8"), 0: Color("#8b97ab"), -1: Color("#f97316"), -2: Color("#ef4444")}
const NOTE_ICONS := {2: "▲▲", 1: "▲", 0: "•", -1: "▼", -2: "▼▼"}


## The notes box: one note per scout point, newest first, each about a single rating.
func _prospect_notes(p: Prospect) -> Control:
	var pn := UiKit.panel(UiKit.PANEL, 10)
	var v := _vbox(8)
	v.add_child(UiKit.display("SCOUT NOTES  (%d)" % p.notes.size(), 20, UiKit.TEXT))
	for i in range(p.notes.size() - 1, -1, -1):
		var n: Dictionary = p.notes[i]
		var mood: int = n["mood"]
		var row := UiKit.panel(UiKit.PANEL_HI, 8)
		var h := _row(10)
		var icon := UiKit.label(NOTE_ICONS[mood], 16, NOTE_COLORS[mood])
		icon.custom_minimum_size.x = 34
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(icon)
		var col := _vbox(0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t := UiKit.label(n["text"], 16, Color.WHITE)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(t)
		col.add_child(UiKit.label("Scout point %d  -  %s  -  %s" % [int(n["point"]), Stats.LABELS[n["stat"]], Stats.GROUP_LABELS[Stats.group_of(n["stat"])]], 12, UiKit.MUTED))
		h.add_child(col)
		row.add_child(h)
		v.add_child(row)
	pn.add_child(v)
	return pn


## Called after every draft-room pick. Roster cut-downs now happen when the roster review opens.
func _after_pick() -> void:
	pass


## Draft clock: USER_PICK_SECONDS on your pick (then the best available is auto-picked), CPU
## teams pick after CPU_PICK_SECONDS. The clock only runs while the Draft Room is open.
const USER_PICK_SECONDS := 120.0
const CPU_PICK_SECONDS := 5.0
var _clock_pick := -1
var _clock_left := 0.0
var _draft_paused := false


static func clock_text(seconds: float) -> String:
	var whole := ceili(maxf(seconds, 0.0))
	return "%d:%02d" % [whole / 60, whole % 60]


func _draft_clock(d: Draft, refresh: Callable) -> Control:
	var t := d.on_the_clock()
	if _clock_pick != d.next_pick:
		_clock_pick = d.next_pick
		_clock_left = USER_PICK_SECONDS if t.user_controlled else CPU_PICK_SECONDS
	var lbl := UiKit.label(clock_text(_clock_left), 34, UiKit.ACCENT if t.user_controlled else UiKit.TEXT)
	lbl.custom_minimum_size.x = 110
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	lbl.add_child(timer)
	timer.timeout.connect(func():
		if _clock_pick != d.next_pick or d.is_complete():
			timer.stop()
			return
		if _draft_paused:
			return
		_clock_left -= timer.wait_time
		lbl.text = clock_text(_clock_left)
		if t.user_controlled and _clock_left <= 10.0:
			lbl.add_theme_color_override("font_color", UiKit.BAD)
		if _clock_left > 0.0:
			return
		timer.stop()
		var p := d.ai_pick()
		if p != null and t.user_controlled:
			hub.app.toast("Time's up! Auto-picked %s (%s). He joins your Green Team." % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
		_after_pick()
		refresh.call_deferred())
	return lbl


func draft_room() -> Control:
	var s := _season()
	var d := s.draft
	var user := s.user_team()
	var v := _vbox(12)
	if not d.is_started():
		v.add_child(UiKit.label("The %d draft is held after the Final." % d.year, 22, Color.WHITE))
		v.add_child(UiKit.button("Go to Scouting", hub.open_scouting))
		return v
	if s.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY]:
		var fa_now := s.offseason_stage == Season.OFF_FREE_AGENCY
		v.add_child(UiKit.label("Free agency (day %d of %d) comes first: the draft starts after it." % [s.fa_day, Season.FA_DAYS] if fa_now
			else "Re-signing window: free agency, then the draft, follow.", 22, Color.WHITE))
		var nav := _row()
		nav.add_child(UiKit.button("Free Agents" if fa_now else "Re-sign Players", hub.open_free_agents if fa_now else hub.open_resign))
		nav.add_child(UiKit.button("Scouting", hub.open_scouting))
		nav.add_child(UiKit.button("Mock Draft", hub.open_mock_draft))
		v.add_child(nav)
		return v
	var refresh := func(): hub.replace("Draft Room", draft_room)
	if not d.is_complete():
		var t := d.on_the_clock()
		var head := "%s[font_size=24][color=%s]%s[/color][/font_size]   Round %d  -  Pick %d of %d" % [UiKit.logo_bb(t, 40),
			"#f59e0b" if t.user_controlled else "white",
			"YOU ARE ON THE CLOCK" if t.user_controlled else ("On the clock: " + UiKit.esc(t.name)),
			d.round_of(d.next_pick), d.next_pick + 1, d.order.size()]
		var head_row := _row(16)
		head_row.add_child(_draft_clock(d, refresh))
		var head_rt := UiKit.rich(head, 16)
		head_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(head_rt)
		var pause_btn := UiKit.button("Resume Draft" if _draft_paused else "Pause Draft", func():
			_draft_paused = not _draft_paused
			hub.app.toast("Draft paused - the clock is stopped." if _draft_paused else "Draft resumed.")
			refresh.call())
		pause_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(pause_btn)
		v.add_child(head_row)
		if _draft_paused:
			v.add_child(UiKit.label("PAUSED  -  the clock is stopped and no team will pick until you resume.", 15, UiKit.ACCENT))
		var actions := _row()
		if t.user_controlled:
			actions.add_child(UiKit.button("Auto-Set picks", func():
				var p := d.ai_pick()
				hub.app.toast("You select %s (%s). He joins your Green Team." % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
				hub.app.stamp("Drafted", p.soldier.full_name())
				_after_pick()
				refresh.call()))
		else:
			var user_left := false
			for i in range(d.next_pick, d.order.size()):
				if d.order[i] == user:
					user_left = true
			actions.add_child(UiKit.button("Sim to next pick", func():
				var p := d.ai_pick()
				if p != null:
					hub.app.toast("%s select %s (%s)." % [t.name, p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role]])
				_after_pick()
				refresh.call()))
			actions.add_child(UiKit.button("Sim to my pick" if user_left else "Sim rest of draft", func():
				var made := d.sim_to_user()
				hub.app.toast("%d picks made." % made.size())
				_after_pick()
				refresh.call()))
		actions.add_child(UiKit.button("Scouting", hub.open_scouting))
		actions.add_child(UiKit.button("Mock Draft", hub.open_mock_draft))
		v.add_child(actions)
		if t.user_controlled:
			v.add_child(_filter_row("Draft Room", draft_room))
			var avail := _sorted_prospects(_filtered(d.available()))
			v.add_child(_section("AVAILABLE PROSPECTS  -  click a column to sort"))
			var rows := _vbox(4)
			rows.add_child(_prospect_header(refresh))
			for p in avail:
				var pick := p
				rows.add_child(_prospect_row(p, "Draft", true, func():
					d.make_pick(pick)
					hub.app.toast("You select %s (%s). He joins your Green Team." % [pick.soldier.full_name(), Scheme.ROLE_NAMES[pick.listed_role]])
					hub.app.stamp("Drafted", pick.soldier.full_name())
					_after_pick()
					refresh.call()))
			v.add_child(rows)
	else:
		return draft_recap(d)

	v.add_child(_section("DRAFT ORDER"))
	var rows: Array = []
	var hl := {}
	var colors := {}
	var by_pick := {}
	for p in d.picks():
		by_pick[p.pick_number] = p
	for i in d.order.size():
		var team: Team = d.order[i]
		var p: Prospect = by_pick.get(i + 1)
		var sel := "-"
		var pos := ""
		var proj := ""
		var age := ""
		var grade := ""
		var home := ""
		if p != null:
			sel = p.soldier.full_name()
			pos = Scheme.ROLE_NAMES[p.listed_role]
			proj = Draft.projection_text(p.projected_rank)
			age = str(p.soldier.age)
			grade = p.scout_grade()
			home = p.soldier.home_state
		elif i == d.next_pick:
			sel = "ON THE CLOCK"
		rows.append([i + 1, team, d.round_of(i), sel, pos, age, grade, proj, home, Scheme.ROLE_NAMES[Draft.weakest_role(team)]])
		var cc := {}
		if grade != "":
			cc[6] = AREA_COLORS.get(grade.trim_suffix("?"), UiKit.TEXT)
		cc[9] = UiKit.MUTED
		if team.user_controlled:
			hl[i] = UiKit.MINE
		if i == d.next_pick and not d.is_complete():
			cc[3] = UiKit.ACCENT
		colors[i] = cc
	v.add_child(UiKit.table(["PICK", "TEAM", "RD", "SELECTION", "POS", "AGE", "GRADE", "PROJ", "HOME", "TEAM NEED"], rows,
		[50, 260, 40, 300, 120, 60, 80, 150, 80, 140], hl, colors,
		func(i: int):
			var p: Prospect = by_pick.get(i + 1)
			if p != null:
				hub.open(p.soldier.full_name(), func(): return prospect(p))))
	return v


func mock_draft() -> Control:
	var s := _season()
	var d := s.draft
	var v := _vbox(12)
	var basis := "the real draft order" if d.is_started() else "current standings"
	v.add_child(UiKit.rich("[font_size=22][color=white]%d MOCK DRAFT[/color][/font_size]     based on %s and the league's big board" % [d.year, basis], 16))
	var nav := _row()
	nav.add_child(UiKit.button("Scouting", hub.open_scouting, 15))
	nav.add_child(UiKit.button("Draft Room", hub.open_draft_room, 15))
	nav.add_child(_fav_toggle("Mock Draft", mock_draft))
	v.add_child(nav)
	var mock := d.mock(s.mock_pick_order())
	if favorites_only:
		mock = mock.filter(func(e): return (e["prospect"] as Prospect).favorite)
	if mock.is_empty():
		v.add_child(UiKit.label("None of your favorites are projected to go." if favorites_only and not d.is_complete() else "The draft is over.", 18))
		return v
	var rows: Array = []
	var hl := {}
	for i in mock.size():
		var e: Dictionary = mock[i]
		var team: Team = e["team"]
		var p: Prospect = e["prospect"]
		var need := " (need)" if Draft.need_bonus(team, p) > 0.0 else ""
		rows.append([e["pick"], team.name, (int(e["pick"]) - 1) / _season().league.teams.size() + 1,
			("★ " if p.favorite else "") + p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role] + need, Draft.projection_text(p.projected_rank),
			"%d/%d" % [p.points, Draft.MAX_POINTS_PER_PROSPECT]])
		if team.user_controlled:
			hl[i] = UiKit.MINE
	v.add_child(UiKit.table(["PICK", "TEAM", "RD", "PROSPECT", "POS", "PROJ", "SCOUTED"], rows, [50, 240, 40, 220, 150, 120, 90], hl, {},
		func(i: int):
			var p: Prospect = mock[i]["prospect"]
			hub.open(p.soldier.full_name(), func(): return prospect(p))))
	return v


## One prospect news story. With `clickable`, the panel opens the prospect.
func _story_panel(n: Dictionary, clickable: bool, compact := false) -> Control:
	var p: Prospect = n["prospect"]
	var tag: Array = {&"rising": ["STOCK UP", UiKit.GOOD], &"falling": ["STOCK DOWN", UiKit.BAD]}.get(n["kind"], ["SCOUTING NOTE", UiKit.INFO])
	var txt := "[color=%s]%s[/color]   [color=#8b97ab]%s  -  %s, %s  -  proj. %s[/color]\n[color=white]%s[/color]" % [
		UiKit.hex(tag[1]), tag[0], _season().week_label(n["week"]), Scheme.ROLE_NAMES[p.listed_role], "age %d" % p.soldier.age,
		Draft.projection_text(p.projected_rank), UiKit.esc(n["text"])]
	if not clickable:
		var pn := UiKit.panel(UiKit.PANEL, 8)
		pn.add_child(UiKit.rich(txt, 16))
		return pn
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 8)
	b.custom_minimum_size = Vector2(0, 62) if compact else Vector2(1000, 64)
	var r := UiKit.rich(txt, 16)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.offset_left = 14
	r.offset_top = 8
	r.offset_right = -14
	b.add_child(r)
	b.pressed.connect(func(): hub.open(p.soldier.full_name(), func(): return prospect(p)))
	return b


const RECAP_GROUP_ABBREV := {Stats.ACCURACY: "ACC", Stats.HANDLING: "HND", Stats.PHYSICALITY: "PHY", Stats.MENTALITY: "MEN", Stats.OBJECTIVE: "OBJ", Stats.DURABILITY: "DUR"}


## Draft recap: every pick with ratings and potential revealed, plus each prospect's hidden
## archetype (phenom, blue chip, specialist) and steals/reaches versus his real value.
func draft_recap(d: Draft) -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	var picks := d.picks()
	var mine := picks.filter(func(p: Prospect): return p.drafted_by == user)
	v.add_child(UiKit.rich("[font_size=26][color=white]%d DRAFT RECAP[/color][/font_size]     %d picks" % [
		d.year, picks.size()], 16))
	var nav := _row()
	if s.phase == Season.PHASE_OFFSEASON and s.offseason_stage == Season.OFF_DRAFT:
		nav.add_child(UiKit.action_button("Roster review  >>", hub.advance, 18))
	nav.add_child(UiKit.button("Roster", func(): hub.open("Roster", roster), 18))
	v.add_child(nav)
	# Real value ranks (what the board should have been), for steals and reaches.
	var by_value: Array = picks.duplicate()
	by_value.sort_custom(func(a: Prospect, b: Prospect): return Draft.true_value(a) > Draft.true_value(b))
	var value_rank := {}
	for i in by_value.size():
		value_rank[by_value[i]] = i + 1
	var tag_of := func(p: Prospect) -> Array:
		var label := Draft.standout_label(p)
		if label != "":
			return [label, UiKit.ACCENT if p.phenom else (UiKit.GOOD if p.standout in [&"blue_chip", &"generational"] else UiKit.INFO)]
		var diff: int = p.pick_number - int(value_rank[p])
		if diff >= 6:
			return ["STEAL", UiKit.GOOD]
		if diff <= -8:
			return ["REACH", UiKit.BAD]
		return ["", UiKit.MUTED]
	if not mine.is_empty():
		var parts: PackedStringArray = []
		for p in mine:
			parts.append("%s (%s, %d OVR, %s POT)" % [p.soldier.full_name(), Scheme.ROLE_NAMES[p.listed_role], p.soldier.best_ovr(), pot_dev_text(p.soldier)])
		var yours := UiKit.label("YOUR CLASS:  " + ",   ".join(parts), 16, UiKit.ACCENT)
		yours.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(yours)
	var headers: Array = ["PICK", "RD", "TEAM", "PLAYER", "POS", "AGE", "OVR", "POT"]
	var widths: Array = [44, 30, 84, 200, 90, 40, 46, 40]
	for g in Stats.GROUP_ORDER:
		headers.append(RECAP_GROUP_ABBREV[g])
		widths.append(44)
	headers.append_array(["PROJ", "NOTE"])
	widths.append_array([96, 190])
	var rows: Array = []
	var colors := {}
	var hl := {}
	for i in picks.size():
		var p: Prospect = picks[i]
		var so := p.soldier
		var tag: Array = tag_of.call(p)
		var row: Array = [p.pick_number, d.round_of(p.pick_number - 1), p.drafted_by, so.full_name(),
			Scheme.ROLE_NAMES[p.listed_role], so.age, so.best_ovr(), pot_dev_text(so)]
		var c := {6: UiKit.ovr_color(so.best_ovr()), 7: potential_color(so.potential_grade())}
		for gi in Stats.GROUP_ORDER.size():
			var gr := so.group_rating(Stats.GROUP_ORDER[gi])
			row.append(gr)
			c[8 + gi] = UiKit.ovr_color(gr)
		row.append(Draft.projection_text(p.projected_rank))
		row.append(tag[0])
		c[row.size() - 1] = tag[1]
		rows.append(row)
		colors[i] = c
		if p.drafted_by == user:
			hl[i] = UiKit.MINE
	v.add_child(UiKit.table(headers, rows, widths, hl, colors, func(i: int): open_player(picks[i].soldier)))
	return v


# --- training camp -----------------------------------------------------------------

## Which tab the camp page shows: &"" = automatic (the plan until it is confirmed, then the report), else &"plan"/&"report".
var _camp_tab: StringName = &""
var _camp_scroll := 0
var _camp_scroll_node: ScrollContainer = null


func _camp_refresh() -> void:
	if _camp_scroll_node != null and is_instance_valid(_camp_scroll_node):
		_camp_scroll = _camp_scroll_node.scroll_vertical
	hub.replace("Training Camp", training_camp)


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
	var v := _vbox(3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.offset_left = 8
	v.offset_right = -8
	var top := _row(3)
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
	var bar := _row(0)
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
				hub.app.toast(why)
		_camp_refresh())
	return b


func _camp_plan_row(s: Season, so: Soldier, can_pick: bool) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var planned: StringName = camp.focus.get(so.id, &"")
	var auto := camp.group_for(user, so)
	var card := UiKit.panel(UiKit.PANEL, 4)
	card.custom_minimum_size.y = 64
	var hb := _row(10)
	hb.name = "CampRow_%d" % so.id
	var por := Portrait.new(so, 46, user.color, user)
	por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(por)
	hb.add_child(_two_lines(so.display_name(), Color.WHITE, "%s  ·  age %d%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age,
		"  ·  REHAB" if so.is_injured() else ""], 210, 17))
	var ovr := so.best_ovr()
	var ol := _big_cell(str(ovr), UiKit.ovr_color(ovr), 60, 30)
	ol.add_theme_font_override("font", UiKit.font_heavy)
	hb.add_child(ol)
	hb.add_child(_pot_cell(so, 76, 26))
	for g in Stats.GROUP_ORDER:
		if Camp.DRILLS.has(g):
			hb.add_child(_camp_group_cell(s, so, g, planned == g, can_pick))
	if planned != &"":
		hb.add_child(_big_cell("★ " + Stats.GROUP_LABELS[planned], UiKit.ACCENT.lightened(0.35), 130, 16))
	elif auto != &"":
		hb.add_child(_big_cell("Auto: " + Stats.GROUP_LABELS[auto], UiKit.MUTED, 130, 15))
	else:
		hb.add_child(_big_cell("Capped", UiKit.BAD, 130, 15))
	var r := Camp.known_range(user, so) if auto != &"" else [0, 0]
	hb.add_child(_big_cell(("+%d-%d pts" % [r[0], r[1]]) if r[1] > r[0] else ("+%d pts" % r[0]), UiKit.GOOD if auto != &"" else UiKit.MUTED, 100, 16))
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
		_camp_tab = key
		_camp_scroll = 0
		_camp_refresh())
	return b


func _camp_chip(text: String, accent := Color.WHITE) -> Control:
	var chip := UiKit.panel(UiKit.PANEL, 4)
	chip.get_theme_stylebox("panel").set_content_margin_all(7)
	var l := UiKit.label(text, 14, accent)
	chip.add_child(l)
	return chip


func training_camp() -> Control:
	var s := _season()
	var user := s.user_team()
	var camp := s.camp
	var v := _vbox(14)
	if camp == null:
		return v
	var open := s.camp_open()
	var done := camp.is_confirmed(user)
	var played := not camp.scrimmage.is_empty()
	# Flow: plan -> scrimmage -> report. A confirmed plan can't be reopened; the scrimmage is next until it is played.
	var tab: StringName = _camp_tab
	if tab == &"" or (done and tab == &"plan"):
		tab = &"plan" if not done else (&"scr" if (not played and open and s.scrimmage_block() == "") else &"report")
	if tab == &"report" and not done:
		tab = &"plan"
	v.set_meta(&"fixed_page", true)
	var camp_head := _camp_header(s, open, done, tab)
	v.add_child(camp_head)
	var tabs := _row(6)
	tabs.add_child(_camp_tab_button("FOCUS PLAN", &"plan", tab == &"plan", "  ✓" if done else "", done))
	tabs.add_child(_camp_tab_button("SCRIMMAGE", &"scr", tab == &"scr", "  ✓" if played and tab != &"scr" else ""))
	tabs.add_child(_camp_tab_button("CAMP REPORT", &"report", tab == &"report", "" if done else "  LOCKED", not done))
	v.add_child(tabs)
	if tab == &"plan":
		v.add_child(_camp_plan_table(s, open and not done))
	elif tab == &"scr":
		v.add_child(_scr_tab(s))
	else:
		v.add_child(_camp_report_tab(s))
	v.get_child(v.get_child_count() - 1).size_flags_vertical = Control.SIZE_EXPAND_FILL
	if camp_head.has_meta(&"camp_go"):
		UiKit.dock_footer(v, UiKit.nav_footer(camp_head.get_meta(&"camp_go")))
	return v


func _camp_header(s: Season, open: bool, done: bool, tab: StringName) -> Control:
	if tab == &"scr":
		return _scr_header(s)
	var camp := s.camp
	var user := s.user_team()
	var h := _row(22)
	var title := _vbox(2)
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
		var chips := _row(8)
		chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var dl := Facilities.level(user, Facilities.DRILL)
		chips.add_child(_camp_chip("Drill Rooms  L%d  +%d pt each" % [dl, Facilities.camp_points(user)]))
		chips.add_child(_camp_chip("Green Team  ×%.2f" % Camp.GREEN_MULT))
		h.add_child(chips)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	var btns := _row(10)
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
			_confirm_modal(_camp_confirm_card(s), "Run Camp", func():
				s.confirm_camp()
				_camp_tab = &""   # on to the scrimmage
				_camp_scroll = 0
				hub.app.toast("Focus plan confirmed.")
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
	hub.add_child(menu)
	menu.popup(Rect2i(Vector2i(DisplayServer.mouse_get_position()), Vector2i(180, 0)))


func _camp_big_stat(big: String, caption: String, color: Color) -> Control:
	var h := _row(8)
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
	_camp_scroll_node = sc
	var keep := _camp_scroll
	sc.set_deferred("scroll_vertical", keep)
	sc.get_v_scroll_bar().value_changed.connect(func(val: float): _camp_scroll = int(val))
	return sc


func _camp_plan_table(s: Season, can_pick: bool) -> Control:
	var user := s.user_team()
	var v := _vbox(8)
	var head := _row(10)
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
	var rows := _vbox(8)
	rows.add_child(_section("ROSTER"))
	for so in user.roster:
		rows.add_child(_camp_plan_row(s, so, can_pick))
	if not user.green_team.is_empty():
		rows.add_child(_section("GREEN TEAM"))
		for so in user.green_team:
			rows.add_child(_camp_plan_row(s, so, can_pick))
	v.add_child(_camp_scroller(rows))
	return v


## "Run camp?" summary: how many players per group, the points to expect, and a sample of the plan.
func _camp_confirm_card(s: Season) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var v := _vbox(14)
	v.add_child(UiKit.display("CONFIRM TRAINING CAMP?", 26, Color.WHITE, true))
	var counts := {}
	var lo := 0
	var hi := 0
	var sample: Array = []
	for so in user.org():
		var g := camp.group_for(user, so)
		if g == &"":
			continue
		counts[g] = int(counts.get(g, 0)) + 1
		var r := Camp.known_range(user, so)
		lo += r[0]
		hi += r[1]
		sample.append([so, g, r])
	var tiles := _row(8)
	for g in Camp.focus_groups():
		var t := UiKit.panel(UiKit.PANEL_HI, 4)
		var tv := _vbox(0)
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
	var tv2 := _vbox(0)
	tv2.add_child(UiKit.label("TOTAL EXPECTED", 12, UiKit.MUTED))
	tv2.add_child(UiKit.label("+%d to +%d pts" % [lo, hi], 28, UiKit.GOOD))
	tot.add_child(tv2)
	tiles.add_child(tot)
	v.add_child(tiles)
	sample.sort_custom(func(a, b): return a[2][1] > b[2][1])
	v.add_child(UiKit.label("A SAMPLE OF YOUR PLAN  ·  %d PLAYERS IN TOTAL" % sample.size(), 13, UiKit.MUTED))
	for i in mini(5, sample.size()):
		var e: Array = sample[i]
		var so: Soldier = e[0]
		var h := _row(14)
		h.add_child(Portrait.new(so, 34, user.color, user))
		h.add_child(_big_cell(so.display_name(), Color.WHITE, 280, 16))
		h.add_child(_big_cell(("★ " if camp.focus.has(so.id) else "") + Stats.GROUP_LABELS[e[1]], UiKit.ACCENT.lightened(0.35), 150, 16))
		var r: Array = e[2]
		h.add_child(_big_cell(("+%d-%d pts" % [r[0], r[1]]) if r[1] > r[0] else "+%d pts" % r[0], UiKit.GOOD, 110, 16))
		v.add_child(h)
	v.add_child(UiKit.label("Focus is locked in once you confirm.", 14, UiKit.GOLD))
	return v


func _camp_report_tab(s: Season) -> Control:
	var user := s.user_team()
	var camp := s.camp
	var v := _vbox(12)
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
	var rows := _vbox(6)
	rows.add_child(_section("CAMP REPORT"))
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
		rows.add_child(_section("AROUND THE LEAGUE"))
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
	row.pressed.connect(func(): hub.open("Camp Result", func(): return camp_result(so)))
	var hb := _row(14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	row.add_child(hb)
	hb.add_child(_big_cell(Stats.GROUP_LABELS[g].to_upper(), UiKit.ACCENT.lightened(0.4) if up else UiKit.TRIM, 130, 15))
	var por := Portrait.new(so, 34, user.color, user)
	por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	por.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(por)
	var name_row := _row(8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.custom_minimum_size.x = 380
	name_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(_big_cell(so.display_name(), Color.WHITE, 0, 17))
	if user.green_team.has(so):
		name_row.add_child(_big_cell("GREEN TEAM", UiKit.GOOD, 0, 12))
	if up:
		name_row.add_child(_big_cell("★ BREAKOUT", UiKit.GOLD, 0, 12))
	hb.add_child(name_row)
	hb.add_child(_big_cell("+%d PTS" % res["points"], UiKit.GOOD, 80, 17))
	var d: int = res["ovr_after"] - res["ovr_before"]
	hb.add_child(_big_cell("OVR %d > %d%s" % [res["ovr_before"], res["ovr_after"], ("  (+%d)" % d) if d > 0 else ""], UiKit.ovr_color(res["ovr_after"]), 170, 17))
	var gains: PackedStringArray = []
	for st in res["gains"]:
		if res["gains"][st] > 0:
			gains.append("%s %d>%d" % [Stats.ABBREV[st], res["before"][st], res["before"][st] + res["gains"][st]])
	var gl := _big_cell("  ·  ".join(gains) if not gains.is_empty() else "no gains (at the ceiling)", UiKit.MUTED, 0, 15)
	gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(gl)
	return row


## The gold spotlight for a player whose dev stars rose (the scrimmage standout). `res` may carry "quote" and "standout".
func _camp_breakout_card(res: Dictionary, big := false) -> Control:
	var so: Soldier = res["soldier"]
	var user := _season().user_team()
	var card := UiKit.panel(UiKit.ACCENT.darkened(0.7), 8)
	card.add_theme_stylebox_override("panel", UiKit.flat(UiKit.ACCENT.darkened(0.7), 8, 2, UiKit.ACCENT))
	var h := _row(22)
	if big:
		var por := Portrait.new(so, 96, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(por)
	var mid := _vbox(4)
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
	var side := _vbox(8)
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dev := UiKit.panel(UiKit.PANEL, 4)
	var dv := _vbox(2)
	dv.add_child(UiKit.label("DEVELOPMENT", 12, UiKit.MUTED))
	var stars := _row(12)
	stars.add_child(DevInsignia.make(res["dev_from"], 20.0))
	stars.add_child(UiKit.label("→", 18, UiKit.MUTED))
	stars.add_child(DevInsignia.make(res["dev_to"], 20.0))
	dv.add_child(stars)
	dev.add_child(dv)
	side.add_child(dev)
	var standout := String(res.get("standout", ""))
	if standout != "":
		var so_panel := UiKit.panel(UiKit.PANEL, 4)
		var sv := _vbox(2)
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
	var s := _season()
	var user := s.user_team()
	var res := s.camp.result_for(user, so) if s.camp != null else {}
	var v := _vbox(14)
	if res.is_empty():
		v.add_child(UiKit.label("%s has no camp result yet." % so.display_name(), 20))
		return v
	var g: StringName = res["group"]
	var card := UiKit.panel(UiKit.PANEL, 12)
	var h := _row(24)
	h.add_child(Portrait.new(so, 130, user.color, user))
	var info := _vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(UiKit.rich("[font_size=14][color=#8b97ab]%s  -  FOCUS COMPLETE[/color][/font_size]\n[font_size=32][color=white]%s[/color][/font_size]\n%s  -  age %d  -  %s potential" % [
		Stats.GROUP_LABELS[g].to_upper(), UiKit.esc(so.full_name()), Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, pot_dev_bb(so)], 16))
	var ovr_delta: int = res["ovr_after"] - res["ovr_before"]
	info.add_child(UiKit.rich("[font_size=26][color=#22c55e]+%d rating points[/color][/font_size]     OVR [color=white]%d[/color] -> [color=%s]%d[/color]%s" % [
		res["points"], res["ovr_before"], UiKit.hex(UiKit.ovr_color(res["ovr_after"])), res["ovr_after"],
		("  [color=#22c55e](+%d)[/color]" % ovr_delta) if ovr_delta > 0 else ""], 18))
	h.add_child(info)
	card.add_child(h)
	v.add_child(card)
	if res.get("dev_up", false):
		v.add_child(_camp_breakout_card(res))
	v.add_child(_section("RATINGS BOOST  -  %s" % Stats.GROUP_LABELS[g].to_upper()))
	for st in res["gains"]:
		var before: int = res["before"][st]
		var gain: int = res["gains"][st]
		var line := _row(14)
		line.add_child(_big_cell(Stats.LABELS[st], Color.WHITE, 220, 18))
		line.add_child(_big_cell(str(before), UiKit.ovr_color(before), 50, 22))
		line.add_child(_big_cell("->", UiKit.MUTED, 30, 18))
		line.add_child(_big_cell(str(before + gain), UiKit.ovr_color(before + gain), 50, 22))
		line.add_child(_big_cell(("+%d" % gain) if gain > 0 else "-", UiKit.GOOD if gain > 0 else UiKit.MUTED, 50, 22))
		var bar := _row(0)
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
	var base_r: Array = res["base"]
	v.add_child(UiKit.label("HOW THE POINTS WERE WORKED OUT", 13, UiKit.MUTED))
	var chips := _row(8)
	var left := maxi(0, int(res["ceiling"]) - so.group_rating(g))
	chips.add_child(_camp_chip("Dev %s  base %d-%d" % [so.dev_text(), base_r[0], base_r[1]]))
	chips.add_child(_camp_chip("Age %d  ×%.2f" % [so.age, m["age"]]))
	chips.add_child(_camp_chip("Gap to potential  ×%.2f" % m["gap"]))
	if float(m["green"]) > 1.0:
		chips.add_child(_camp_chip("Green Team  ×%.2f" % m["green"]))
	if float(m["rehab"]) < 1.0:
		chips.add_child(_camp_chip("Rehab  ×%.2f" % m["rehab"]))
	if int(m["facility"]) > 0:
		chips.add_child(_camp_chip("Drill Rooms  +%d" % int(m["facility"])))
	chips.add_child(_camp_chip("Rolled  +%d" % res["rolled"]))
	chips.add_child(_camp_chip("%s ceiling  %d  ·  %d left" % [Stats.GROUP_LABELS[g], res["ceiling"], left]))
	v.add_child(chips)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Camp", func():
		hub.go_back()
		if hub.page_stack.is_empty() or hub.page_stack[-1]["title"] != "Training Camp":
			hub.open("Training Camp", training_camp)
		else:
			hub.replace("Training Camp", training_camp), 18),
		[UiKit.button("View player", func(): open_player(so), 18)]))
	return v


# --- offseason scrimmage ------------------------------------------------------------

## The two fives being built (soldier ids, in the order they were placed), and which camp they belong to.
var _scr_blue: Array = []
var _scr_red: Array = []
var _scr_camp_id := 0
## The empty slot picked on a team card (0 = Blue, 1 = Red, -1 = none): the next player clicked in the pool goes there.
var _scr_target := -1


func _scr_sync(s: Season) -> void:
	if s.camp == null:
		return
	if _scr_camp_id != s.camp.get_instance_id():
		_scr_camp_id = s.camp.get_instance_id()
		_scr_balance(s)


func _scr_by_id(user: Team, id: int) -> Soldier:
	for so in user.org():
		if so.id == id:
			return so
	return null


func _scr_set(blue: Array, red: Array) -> void:
	_scr_target = -1
	_scr_blue = blue.map(func(x: Soldier): return x.id)
	_scr_red = red.map(func(x: Soldier): return x.id)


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
	var h := _row(22)
	var title := _vbox(2)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.add_child(UiKit.display("OFFSEASON SCRIMMAGE", 30, Color.WHITE, true))
	h.add_child(title)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(fill)
	if s.camp.scrimmage.is_empty() and s.camp_open():
		var btns := _row(10)
		btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btns.add_child(_camp_text_btn("Balance teams", func():
			_scr_balance(s)
			_camp_refresh()))
		btns.add_child(_camp_text_btn("Starters vs rest", func():
			_scr_starters_vs_rest(s)
			_camp_refresh()))
		btns.add_child(_camp_text_btn("Clear", func():
			_scr_blue = []
			_scr_red = []
			_camp_refresh()))
		h.add_child(btns)
	return h


func _scr_tab(s: Season) -> Control:
	var user := s.user_team()
	_scr_sync(s)
	var v := _vbox(12)
	if not s.camp.scrimmage.is_empty():
		v.add_child(_scr_played_card(s))
		return v
	var why := s.scrimmage_block()
	if why != "":
		v.add_child(UiKit.label(why, 18, UiKit.GOLD))
	var cols := _row(24)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The org pool.
	var left := _vbox(8)
	left.custom_minimum_size.x = 420
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(UiKit.rich("[font_size=22][color=white]YOUR ORG[/color][/font_size]  [font_size=13][color=#8b97ab]%d[/color][/font_size]" % user.org().size(), 16))
	var pool := _vbox(6)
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
	var right := _vbox(12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var teams := _row(18)
	teams.add_child(_scr_team_card(s, "Team Blue", _scr_members(user, _scr_blue), Scrimmage.BLUE_COLOR, 0))
	var vs := UiKit.label("VS", 26, UiKit.MUTED)
	vs.add_theme_font_override("font", UiKit.font_heavy)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	teams.add_child(vs)
	teams.add_child(_scr_team_card(s, "Team Red", _scr_members(user, _scr_red), Scrimmage.RED_COLOR, 1))
	right.add_child(teams)
	right.add_child(_scr_footer(s, why))
	cols.add_child(right)
	v.add_child(cols)
	return v


func _scr_pool_row(s: Season, so: Soldier) -> Control:
	var user := s.user_team()
	var in_blue := _scr_blue.has(so.id)
	var in_red := _scr_red.has(so.id)
	var hurt := so.is_injured()
	var row := Button.new()
	row.name = "ScrPool_%d" % so.id
	UiKit.style_button(row, UiKit.PANEL if not (in_blue or in_red) else UiKit.PANEL.darkened(0.3), UiKit.ACCENT, 4)
	row.custom_minimum_size.y = 50
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.disabled = hurt
	var hb := _row(10)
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
	hb.add_child(_two_lines(so.display_name(), dim, sub, 190, 16))
	var ovr := so.best_ovr()
	var ol := _big_cell(str(ovr), UiKit.ovr_color(ovr) if not (in_blue or in_red) else UiKit.ovr_color(ovr).darkened(0.4), 46, 24)
	ol.add_theme_font_override("font", UiKit.font_heavy)
	hb.add_child(ol)
	var tag := "INJURED" if hurt else ("BLUE" if in_blue else ("RED" if in_red else ""))
	var tag_c := UiKit.BAD if hurt else (Scrimmage.BLUE_COLOR if in_blue else Scrimmage.RED_COLOR)
	hb.add_child(_big_cell(tag, tag_c, 60, 13))
	row.pressed.connect(func():
		if in_blue:
			_scr_blue.erase(so.id)
		elif in_red:
			_scr_red.erase(so.id)
		elif _scr_target == 0 and _scr_blue.size() < Scrimmage.SIDE:
			_scr_blue.append(so.id)
			_scr_target = -1
		elif _scr_target == 1 and _scr_red.size() < Scrimmage.SIDE:
			_scr_red.append(so.id)
			_scr_target = -1
		elif _scr_blue.size() < Scrimmage.SIDE:
			_scr_blue.append(so.id)
		elif _scr_red.size() < Scrimmage.SIDE:
			_scr_red.append(so.id)
		else:
			hub.app.toast("Both fives are full. Click a placed player to take them off.")
		_camp_refresh())
	return row


func _scr_team_card(s: Season, title: String, members: Array, color: Color, side: int) -> Control:
	var user := s.user_team()
	var v := _vbox(8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := _row(10)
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
		var hb := _row(10)
		if i < members.size():
			var so: Soldier = members[i]
			hb.add_child(_big_cell(String(labels.get(so.id, "#%d" % (i + 1))), UiKit.MUTED, 44, 14))
			var por := Portrait.new(so, 40, user.color, user)
			por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(por)
			var sub := "%s  ·  age %d%s" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, "  ·  Green Team" if user.green_team.has(so) else ""]
			var tl := _two_lines(so.display_name(), Color.WHITE, sub, 0, 16)
			tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(tl)
			var ovr := so.best_ovr()
			var ol := _big_cell(str(ovr), UiKit.ovr_color(ovr), 50, 26)
			ol.add_theme_font_override("font", UiKit.font_heavy)
			hb.add_child(ol)
		else:
			var picked := _scr_target == side and i == members.size()
			hb.add_child(_big_cell("Now pick a player from your org" if picked else "Empty slot  ·  click to fill", UiKit.ACCENT if picked else UiKit.MUTED.darkened(0.2), 0, 15))
		card.add_child(hb)
		if i >= members.size():
			# An empty slot is a button: pick it, then pick the player in the pool.
			var slot := Button.new()
			slot.name = "ScrSlot_%d_%d" % [side, i]
			slot.flat = true
			slot.set_anchors_preset(Control.PRESET_FULL_RECT)
			var mark := _scr_target == side and i == members.size()
			for state in ["normal", "hover", "pressed", "focus"]:
				slot.add_theme_stylebox_override(state, UiKit.flat(Color(UiKit.ACCENT, 0.12) if state == "hover" else Color.TRANSPARENT, 4, 2 if mark else 0, UiKit.ACCENT))
			slot.pressed.connect(func():
				_scr_target = -1 if _scr_target == side else side
				_camp_refresh())
			card.add_child(slot)
		v.add_child(card)
	return v


func _scr_footer(s: Season, why: String) -> Control:
	var user := s.user_team()
	var panel := UiKit.panel(UiKit.PANEL, 4)
	var hb := _row(12)
	var ready := _scr_blue.size() == Scrimmage.SIDE and _scr_red.size() == Scrimmage.SIDE and why == ""
	var sit := user.org().size() - _scr_members(user, _scr_blue).size() - _scr_members(user, _scr_red).size()
	var note := _vbox(2)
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
		var m := s.scrimmage_match(_scr_members(user, _scr_blue), _scr_members(user, _scr_red))
		var r := m.play()
		_scr_finish(s, s.finish_scrimmage(m, r)), 16)
	sim.name = "ScrSim"
	sim.disabled = not ready
	hb.add_child(sim)
	var watch := UiKit.action_button("Watch Scrimmage", func():
		var m := s.scrimmage_match(_scr_members(user, _scr_blue), _scr_members(user, _scr_red))
		hub.watch_scrimmage(m), 18)
	watch.name = "ScrWatch"
	watch.custom_minimum_size = Vector2(240, 56)
	watch.disabled = not ready
	hb.add_child(watch)
	panel.add_child(hb)
	return panel


## Opens the result page after a scrimmage was played ({} means it was refused).
func _scr_finish(s: Season, report: Dictionary) -> void:
	if report.is_empty():
		hub.app.toast(s.scrimmage_block())
		return
	_camp_tab = &"report"   # backing out of the result lands on the camp report
	hub.open("Scrimmage Result", scrimmage_result, true)


func _scr_played_card(s: Season) -> Control:
	var report: Dictionary = s.camp.scrimmage
	var r: MatchResult = report["result"]
	var card := UiKit.panel(UiKit.PANEL, 8)
	var hb := _row(18)
	var pv := _vbox(0)
	pv.add_child(UiKit.label("SCRIMMAGE PLAYED", 14, UiKit.MUTED))
	pv.add_child(UiKit.label(r.score_line(), 30, Color.WHITE))
	hb.add_child(pv)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(fill)
	hb.add_child(UiKit.action_button("View result", func(): hub.open("Scrimmage Result", scrimmage_result, true), 18))
	card.add_child(hb)
	return card


## The scrimmage's result page: score, MVP, the breakout card, XP per player with OVR/POT/dev and the Green Team bonus.
func scrimmage_result() -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	v.set_meta(&"fixed_page", true)
	if s.camp == null or s.camp.scrimmage.is_empty():
		v.add_child(UiKit.label("The scrimmage hasn't been played.", 20))
		return v
	var report: Dictionary = s.camp.scrimmage
	var r: MatchResult = report["result"]
	var band := UiKit.panel(UiKit.PANEL_HI, 8)
	var h := _row(18)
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
		var mv := _vbox(0)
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
		v.add_child(_camp_breakout_card(res, true))
	elif not report["allow_breakout"]:
		v.add_child(UiKit.label("Quick Sim: no breakouts.", 15, UiKit.MUTED))
	v.add_child(_section("XP EARNED"))
	var head := _row(10)
	var lead := Control.new()
	lead.custom_minimum_size.x = 6 + 38 + 250 + 20
	head.add_child(lead)
	head.add_child(_camp_heading("OVR", 56))
	head.add_child(_camp_heading("POT", 80))
	head.add_child(_camp_heading("K / D / A", 110))
	head.add_child(_camp_heading("HILL", 70))
	head.add_child(_camp_heading("CAPS", 60))
	head.add_child(_camp_heading("XP", 100))
	v.add_child(head)
	var rows := _vbox(4)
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
		var hb := _row(10)
		var stripe := ColorRect.new()
		stripe.color = Scrimmage.BLUE_COLOR if blue else Scrimmage.RED_COLOR
		stripe.custom_minimum_size = Vector2(4, 30)
		hb.add_child(stripe)
		var por := Portrait.new(so, 34, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var name_row := _row(8)
		name_row.custom_minimum_size.x = 250
		name_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_row.add_child(_big_cell(so.display_name(), Color.WHITE, 0, 16))
		if id == r.mvp_id:
			name_row.add_child(_big_cell("MVP", UiKit.GOLD, 0, 12))
		elif user.green_team.has(so):
			name_row.add_child(_big_cell("GREEN TEAM", UiKit.GOOD, 0, 12))
		hb.add_child(name_row)
		var ovr := so.best_ovr()
		var ol := _big_cell(str(ovr), UiKit.ovr_color(ovr), 56, 24)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(_pot_cell(so, 80, 22))
		hb.add_child(_big_cell("%d / %d / %d" % [line["kills"], line["deaths"], line["assists"]], Color.WHITE, 110, 16))
		hb.add_child(_big_cell("%ds" % roundi(float(line.get("hill_s", 0.0))), Color.WHITE, 70, 16))
		hb.add_child(_big_cell(str(int(line.get("caps", 0))), Color.WHITE, 60, 16))
		var gained: int = report["xp"][id]["xp"]
		hb.add_child(_big_cell("+%d XP" % gained, UiKit.GOOD, 100, 16))
		if user.green_team.has(so):
			hb.add_child(_big_cell("incl. +%d GREEN BONUS" % roundi(report["green_bonus"] * Progression.xp_multiplier(so)), UiKit.GOLD, 190, 14))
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
	var foot := _row(10)
	foot.add_child(_camp_chip("Total XP awarded  %s" % _commas(total_xp), UiKit.GOLD))
	foot.add_child(_camp_chip("Skill points earned  +%d" % total_sp, UiKit.GOLD))
	var fill2 := Control.new()
	fill2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fill2)
	v.add_child(foot)
	UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Continue", func():
		hub.go_back()
		if hub.page_stack.is_empty() or hub.page_stack[-1]["title"] != "Training Camp":
			hub.open("Training Camp", training_camp)
		else:
			hub.replace("Training Camp", training_camp), 18)))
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
	var v := _vbox(18)
	v.add_child(content)
	var buttons := _row(14)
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
	hub.add_child(overlay)
	ok.grab_focus.call_deferred()
	return overlay


## What the drill did: each stat before -> after.

# --- awards / development ----------------------------------------------------------

func awards() -> Control:
	var s := _season()
	var v := _vbox(14)
	var latest: SeasonReview = s.review_history[-1] if not s.review_history.is_empty() else null
	if s.review == null:
		v.add_child(_section("%d AWARD RACE" % s.year))
		v.add_child(_award_race())
	if latest != null:
		v.add_child(_section("%d AWARDS" % latest.year))
		var rows: Array = []
		var targets: Array = []
		for a in latest.awards:
			rows.append([a["award"], a["soldier"].full_name(), a["team"].abbrev if a["team"] != null else "-", a["line"]])
			targets.append(a["soldier"])
		var award_table := _soldier_table(["AWARD", "SOLDIER", "TEAM", "SEASON"], rows, [200, 220, 70, 330], targets)
		v.add_child(award_table)
		# The MVP row (first) gets a gold wash the first time the awards are shown this season.
		if award_table.get_child_count() > 1 and Fx.memo("awards_shown", latest.year) != latest.year:
			Fx.wash(award_table.get_child(1), Color("#eab308", 0.4), 1.6, 0.5)
		v.add_child(_section("%d ALL-LEAGUE TEAM" % latest.year))
		rows = []
		targets = []
		for a in latest.all_league:
			rows.append([Scheme.ROLE_NAMES[a["role"]], a["soldier"].full_name(), a["team"].abbrev if a["team"] != null else "-", a["line"]])
			targets.append(a["soldier"])
		v.add_child(_soldier_table(["POS", "SOLDIER", "TEAM", "SEASON"], rows, [200, 220, 70, 330], targets))
		v.add_child(_section("%d DEV STAR CHANGES" % latest.year))
		rows = []
		targets = []
		var colors := {}
		for c in latest.dev_changes:
			var so: Soldier = c["soldier"]
			colors[rows.size()] = {3: UiKit.MUTED, 4: UiKit.GOOD if int(c["to"]) > int(c["from"]) else UiKit.BAD}
			rows.append([so.full_name(), c["team"].abbrev if c["team"] != null else "-", so.age,
				Soldier.dev_stars(c["from"]), Soldier.dev_stars(c["to"]), ", ".join(c["reasons"])])
			targets.append(so)
		if rows.is_empty():
			v.add_child(FrontEnd.empty_note("No changes."))
		else:
			var dev_table := _soldier_table(["SOLDIER", "TEAM", "AGE", "FROM", "TO", "WHY"], rows, [220, 70, 50, 70, 70, 400], targets, colors)
			v.add_child(dev_table)
			# Stars gained wash green, stars lost wash red, one after another down the list.
			var dev_i := 0
			for c in latest.dev_changes:
				if dev_i >= 12 or dev_i + 1 >= dev_table.get_child_count():
					break
				Fx.wash(dev_table.get_child(dev_i + 1), Color(UiKit.GOOD if int(c["to"]) > int(c["from"]) else UiKit.BAD, 0.3), 1.0, 0.6 + 0.12 * dev_i)
				dev_i += 1
	if not s.aging_report.is_empty():
		v.add_child(_section("AGING"))
		var rows: Array = []
		var targets: Array = []
		for r in s.aging_report:
			var so: Soldier = r["soldier"]
			var parts: PackedStringArray = []
			for g in r["changes"]:
				parts.append("%s %d" % [Stats.GROUP_LABELS[g], r["changes"][g]])
			rows.append([so.full_name(), r["team"].abbrev, r["age"], ", ".join(parts)])
			targets.append(so)
		v.add_child(_soldier_table(["SOLDIER", "TEAM", "AGE", "DECLINE"], rows, [220, 70, 50, 480], targets))
	if s.review_history.size() > 1:
		v.add_child(_section("PAST MVPs"))
		var rows: Array = []
		var targets: Array = []
		for i in range(s.review_history.size() - 1, -1, -1):
			var rev: SeasonReview = s.review_history[i]
			if rev.awards.is_empty():
				continue
			rows.append([rev.year, rev.awards[0]["soldier"].full_name(), rev.awards[0]["line"]])
			targets.append(rev.awards[0]["soldier"])
		v.add_child(_soldier_table(["YEAR", "MVP", "SEASON"], rows, [70, 220, 330], targets))
	return v


func _award_race() -> Control:
	var all := season_totals()
	var most := 0
	for t in all:
		most = maxi(most, t["matches"])
	var rows := all.filter(func(t): return t["matches"] >= maxi(1, ceili(most / 2.0)))
	rows.sort_custom(func(a, b): return a["impact"] / a["matches"] > b["impact"] / b["matches"])
	rows = rows.slice(0, 8)
	if rows.is_empty():
		return UiKit.label("No matches played yet.", 15, UiKit.MUTED)
	var cells: Array = []
	var targets: Array = []
	for i in rows.size():
		var t: Dictionary = rows[i]
		cells.append([i + 1, t["soldier"].full_name(), t["team"].abbrev, Scheme.ROLE_NAMES[t["role"]] if t["role"] >= 0 else "-",
			t["matches"], t["kills"], "%.0f" % (t["impact"] / t["matches"])])
		targets.append(t["soldier"])
	return _soldier_table(["#", "SOLDIER", "TEAM", "POS", "GP", "K", "IMP/G"], cells, [40, 220, 70, 110, 50, 50, 80], targets)


func _soldier_table(headers: Array, rows: Array, widths: Array, targets: Array, colors := {}) -> Control:
	var hl := {}
	for i in targets.size():
		var team := _team_of(targets[i])
		if team != null and team.user_controlled:
			hl[i] = UiKit.MINE
	return UiKit.table(headers, rows, widths, hl, colors, func(i: int):
		var so: Soldier = targets[i]
		open_player(so))


# --- league players: teams, free agency, contracts, retirements -----------------------

func teams() -> Control:
	var s := _season()
	var v := _vbox(12)
	v.add_child(_section("ALL TEAMS"))
	var rows: Array = []
	var hl := {}
	var colors := {}
	var list: Array = s.league.teams.duplicate()
	list.sort_custom(func(a: Team, b: Team): return a.team_ovr() > b.team_ovr())
	for i in list.size():
		var t: Team = list[i]
		var space := Contracts.cap_space(t, s.cap_year())
		var ages: Array = t.roster.map(func(x: Soldier): return x.age)
		var avg_age := 0.0
		for a in ages:
			avg_age += a
		var pay := Contracts.payroll(t, s.cap_year())
		var status := "OVER APRON" if pay > Contracts.APRON else ("TAX" if pay > Contracts.TAX_LINE else ("OVER CAP" if space < 0 else ""))
		rows.append([t.name, s.division_of(t), s.record_text(t), t.team_ovr(), t.roster.size(), "%.1f" % (avg_age / maxi(1, ages.size())),
			Contracts.money(pay), Contracts.money(space), status])
		colors[i] = {3: UiKit.ovr_color(t.team_ovr()), 7: UiKit.GOOD if space >= 0 else UiKit.MUTED,
			8: UiKit.BAD if pay > Contracts.TAX_LINE else UiKit.MUTED}
		if t.user_controlled:
			hl[i] = UiKit.MINE
	v.add_child(UiKit.table(["TEAM", "DIV", "RECORD", "OVR", "PLAYERS", "AVG AGE", "PAYROLL", "CAP SPACE", ""], rows, [260, 80, 80, 60, 80, 90, 110, 110, 110], hl, colors,
		func(i: int):
			var t: Team = list[i]
			hub.open(t.name, func(): return team_roster(t))))
	return v


func team_roster(t: Team) -> Control:
	var s := _season()
	var v := _vbox(12)
	var top := _row(14)
	top.add_child(UiKit.team_logo(t, 72))
	var info := UiKit.rich("%s   -   OVR [color=white]%d[/color]   -   %d players   -   payroll [color=white]%s[/color]   -   cap space %s%s" % [
		s.record_text(t), t.team_ovr(), t.roster.size(), Contracts.money(Contracts.payroll(t, s.cap_year())),
		Contracts.money(Contracts.cap_space(t, s.cap_year())),
		("   -   dead money %s" % Contracts.money(int(t.dead_money.get(s.cap_year(), 0)))) if t.dead_money.get(s.cap_year(), 0) > 0 else ""], 16)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(info)
	v.add_child(top)
	var banner: Control = hub.legacy_pages.banner_row(t)
	if banner != null:
		v.add_child(banner)
	v.add_child(_roster_table(t, func(): hub.replace(t.name, func(): return team_roster(t))))
	return v


var fa_role_filter := -1


func free_agents() -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	var status := "Bidding is open: offers are answered at the start of each week." if s.phase != Season.PHASE_OFFSEASON \
		else ("FREE AGENCY DAY %d of %d: offers are answered when you advance." % [s.fa_day, Season.FA_DAYS] if s.offseason_stage == Season.OFF_FREE_AGENCY
		else ("Draft day: offers stay pending and are answered when the roster review ends." if s.offseason_stage == Season.OFF_DRAFT
		else ("Roster review: undrafted prospects have joined the pool. Offers are answered when you advance to camp." if s.offseason_stage == Season.OFF_REVIEW
		else ("Free agency is over; unsigned soldiers still take offers until the season starts." if s.offseason_stage in [Season.OFF_CAMP, Season.OFF_DONE]
		else "Free agency opens when the re-signing window closes. Expiring contracts join this pool; undrafted prospects join after the draft."))))
	v.add_child(UiKit.label(status, 18, Color.WHITE))
	var pending := s.fa.offers_by(user)
	v.add_child(_cap_banner(user))
	v.add_child(UiKit.rich("Roster %d / %d   -   %d pending offer%s " % [
		user.roster_count(), Team.ROSTER_SIZE, pending.size(), "" if pending.size() == 1 else "s"], 15))
	var filters := _row(8)
	filters.add_child(UiKit.label("POSITION", 13, UiKit.MUTED))
	for r in [-1] + range(Scheme.ROLE_NAMES.size()):
		var role: int = r
		var b := UiKit.button("All" if role < 0 else Scheme.ROLE_NAMES[role], func():
			fa_role_filter = role
			hub.replace("Free Agents", free_agents), 14)
		if role == fa_role_filter:
			UiKit.style_primary(b)
		filters.add_child(b)
	v.add_child(filters)
	var list: Array = s.league.free_agents.filter(func(x: Soldier): return fa_role_filter < 0 or Scheme.best_role(x.stats) == fa_role_filter)
	list = _sorted(list, &"fa", null)
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("No free agents."))
		return v
	var pane := _player_pane()
	v.add_child(pane)
	_fill_pane(pane, list[0], null)
	var table := _vbox(4)
	table.add_child(_sort_header(&"fa", _roster_cols(&"fa"), func(): hub.replace("Free Agents", free_agents)))
	for so in list:
		table.add_child(_roster_row(null, so, &"fa", pane))
	v.add_child(table)
	v.add_child(_potential_legend())
	return v


## Big "available to spend" readout: cap minus current salaries minus pending offers.
func _cap_banner(user: Team) -> Control:
	var s := _season()
	var payroll := Contracts.payroll(user, s.cap_year())
	var committed := s.fa.committed(user)
	var spendable := Contracts.SALARY_CAP - payroll - committed
	var p := UiKit.panel(UiKit.PANEL_HI, 6)
	var h := _row(32)
	p.add_child(h)
	var left := _vbox(0)
	left.add_child(UiKit.label("AVAILABLE TO SPEND", 15, UiKit.MUTED))
	left.add_child(UiKit.label(Contracts.money(spendable), 30, UiKit.GOOD if spendable > 0 else UiKit.BAD))
	h.add_child(left)
	var math := UiKit.rich("[color=#8b97ab]Salary cap[/color]  [color=white]%s[/color]
[color=#8b97ab]Current salaries[/color]  [color=white]- %s[/color]
[color=#8b97ab]Pending offers[/color]  [color=#38bdf8]- %s[/color]" % [
		Contracts.money(Contracts.SALARY_CAP), Contracts.money(payroll), Contracts.money(committed)], 14)
	math.custom_minimum_size.x = 260
	math.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(math)
	var note := UiKit.label("An offer must fit in this amount (minimum deals always fit).
Payroll includes dead money from released players.", 14, UiKit.MUTED)
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(note)
	return p


## Offer builder state (salary in $K, years) for the soldier on the offer page.
var _offer_soldier: Soldier
var _offer_salary := 0
var _offer_years := 1
var _offer_promise := false
var _offer_bonus := 0


func open_offer(s: Soldier) -> void:
	var season := _season()
	var mine := season.fa.offer_of(season.user_team(), s)
	_offer_soldier = s
	_offer_years = mine.get("years", Contracts.preferred_years(s))
	_offer_salary = mine.get("salary", Contracts.asking(s, _offer_years))
	_offer_promise = mine.get("promise", false)
	_offer_bonus = int(mine.get("bonus", 0))
	hub.open("Offer: " + s.full_name(), offer)


func offer() -> Control:
	var season := _season()
	var user := season.user_team()
	var s := _offer_soldier
	var v := _vbox(8)
	if s == null:
		return v
	if not season.league.free_agents.has(s):
		var t := _team_of(s)
		v.add_child(UiKit.label("%s is no longer a free agent%s." % [s.full_name(), (" - he signed with " + t.name) if t != null else ""], 20, Color.WHITE))
		return v
	var top := _row(16)
	top.add_child(Portrait.new(s, 72))
	var yrs_pref := Contracts.preferred_years(s)
	top.add_child(UiKit.rich("[font_size=26][color=white]%s[/color][/font_size]   age %d  -  %s  -  OVR [color=%s]%d[/color]  -  POT %s\nAsking [color=white]%s[/color] / yr for %d yr%s  -  market value %s  -  %d team%s bidding" % [
		UiKit.esc(s.full_name()), s.age, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], UiKit.hex(UiKit.ovr_color(s.best_ovr())), s.best_ovr(),
		pot_dev_bb(s), Contracts.money(Contracts.asking(s, yrs_pref)), yrs_pref, "" if yrs_pref == 1 else "s",
		Contracts.money(Contracts.market_value(s)), season.fa.offers_for(s).size(), "" if season.fa.offers_for(s).size() == 1 else "s"], 16))
	top.get_child(1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(top)
	var cols := _row(24)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := _vbox(6)
	left.custom_minimum_size.x = 640
	cols.add_child(left)
	var right := _vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	v.add_child(cols)
	right.add_child(_position_compare(s, user, 5))
	var rebuild := func(): hub.replace("Offer: " + s.full_name(), offer)
	var step := maxi(50, roundi(Contracts.asking(s, _offer_years) * 0.05 / 50.0) * 50)
	var sal_row := _row(12)
	var sal_l := UiKit.label("SALARY", 15, UiKit.MUTED)
	sal_l.custom_minimum_size.x = 90
	sal_row.add_child(sal_l)
	sal_row.add_child(UiKit.button("  -  ", func():
		_offer_salary = maxi(Contracts.MIN_SALARY, _offer_salary - step)
		rebuild.call(), 18))
	var sv := UiKit.label(Contracts.money(_offer_salary) + " / yr", 24, Color.WHITE)
	sv.custom_minimum_size.x = 170
	sv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sal_row.add_child(sv)
	sal_row.add_child(UiKit.button("  +  ", func():
		_offer_salary = mini(Contracts.MAX_SALARY, _offer_salary + step)
		rebuild.call(), 18))
	sal_row.add_child(UiKit.button("Match asking", func():
		_offer_salary = Contracts.asking(s, _offer_years)
		rebuild.call(), 14))
	left.add_child(sal_row)
	var yr_row := _row(12)
	var yr_l := UiKit.label("YEARS", 15, UiKit.MUTED)
	yr_l.custom_minimum_size.x = 90
	yr_row.add_child(yr_l)
	yr_row.add_child(UiKit.button("  -  ", func():
		_offer_years = maxi(1, _offer_years - 1)
		rebuild.call(), 18))
	var yv := UiKit.label("%d yr%s" % [_offer_years, "" if _offer_years == 1 else "s"], 24, Color.WHITE)
	yv.custom_minimum_size.x = 170
	yv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	yr_row.add_child(yv)
	yr_row.add_child(UiKit.button("  +  ", func():
		_offer_years = mini(Contracts.MAX_YEARS, _offer_years + 1)
		rebuild.call(), 18))
	var ynote := UiKit.label("asks %s at %d yr%s" % [Contracts.money(Contracts.asking(s, _offer_years)), _offer_years, "" if _offer_years == 1 else "s"], 14, UiKit.MUTED)
	ynote.tooltip_text = "Longer or shorter than he wants costs more."
	ynote.mouse_filter = Control.MOUSE_FILTER_PASS
	yr_row.add_child(ynote)
	left.add_child(yr_row)
	var pr_row := _row(12)
	var pr_l := UiKit.label("PROMISE", 15, UiKit.MUTED)
	pr_l.custom_minimum_size.x = 90
	pr_row.add_child(pr_l)
	pr_row.add_child(_promise_toggle(_offer_promise, func():
		_offer_promise = not _offer_promise
		rebuild.call()))
	left.add_child(pr_row)
	left.add_child(_bonus_row(season, user, _offer_bonus, Contracts.max_bonus(_offer_salary, _offer_years), season.fa.committed_bonus(user, s),
		roundi(FreeAgency.yearly_value(s, 0, _offer_years, _offer_bonus)), func(b: int):
			_offer_bonus = b
			rebuild.call(), maxi(500, roundi(Contracts.asking(s, _offer_years) * 0.25 / 50.0) * 50)))
	var w: Array = FreeAgency.weights(s)
	var weighs := UiKit.rich("HE WEIGHS   money [color=white]%d%%[/color]   -   winning [color=white]%d%%[/color]   -   playing time [color=white]%d%%[/color]   -   [color=%s]%s[/color]%s" % [
		roundi(w[0] * 100), roundi(w[1] * 100), roundi(w[2] * 100), UiKit.hex(UiKit.INFO), s.get_dna().headline(),
		("   -   former %s player" % s.former_team) if s.former_team != "" else ""], 15)
	weighs.custom_minimum_size.x = 600
	left.add_child(weighs)
	var it: Array = FreeAgency.interest(user, s, _offer_salary, _offer_years, _offer_promise, _offer_bonus, season)
	var rivals := season.fa.interest_count(s, user)
	if rivals > 0:
		left.add_child(UiKit.label("%d other team%s interested" % [rivals, "" if rivals == 1 else "s"], 15, UiKit.INFO))
	var role_text := "would START for you" if FreeAgency.would_start(user, s) else "would be a backup for you"
	var interest := UiKit.rich("INTEREST   [font_size=24][color=%s]%s[/color][/font_size]   -   he %s   -   your team OVR %d   -   total value %s" % [
		UiKit.hex(it[1]), it[0], role_text, user.team_ovr(), Contracts.money(_offer_salary * _offer_years + _offer_bonus)], 16)
	interest.custom_minimum_size.x = 600
	left.add_child(interest)
	var err := season.fa.offer_error(season, user, s, _offer_salary, _offer_years, _offer_promise, _offer_bonus)
	if err != "":
		left.add_child(UiKit.label(err, 15, UiKit.BAD))
	var actions := _row()
	var mine := season.fa.offer_of(user, s)
	var submit := UiKit.button("Update Offer" if not mine.is_empty() else "Submit Offer", func():
		var e := season.fa.make_offer(season, user, s, _offer_salary, _offer_years, _offer_promise, _offer_bonus)
		if e != "":
			hub.app.toast(e)
		elif season.phase != Season.PHASE_OFFSEASON:
			# In-season (training camp included) he answers right away.
			var r := season.fa.decide_now(season, user, s)
			hub.app.toast(r["text"])
			if not r["signed"].is_empty():
				hub._autosave()
				hub.go_back()
				return
		else:
			hub.app.toast("Offer sent to %s: %s x %d. He answers when you advance." % [s.full_name(), Contracts.money(_offer_salary), _offer_years])
		rebuild.call(), 18)
	submit.disabled = err != ""
	actions.add_child(submit)
	if not mine.is_empty():
		actions.add_child(UiKit.button("Withdraw Offer", func():
			season.fa.withdraw(user, s)
			hub.app.toast("Offer withdrawn.")
			rebuild.call(), 16))
	actions.add_child(UiKit.button("Full Ratings", func(): open_player(s), 16))
	left.add_child(actions)
	if not mine.is_empty():
		left.add_child(UiKit.label("Pending: %s x %d yr%s%s%s." % [Contracts.money(mine["salary"]), mine["years"], "" if mine["years"] == 1 else "s",
			" + %s bonus" % Contracts.money(int(mine.get("bonus", 0))) if int(mine.get("bonus", 0)) > 0 else "",
			" + starter promise" if mine.get("promise", false) else ""], 15, UiKit.INFO))
	right.add_child(_offer_board(s))
	return v


var _confirm_release: Soldier


## Every team with an offer on `s`, best first, with his interest in each as a bar. The bar
## reaches the white tick when the offer clears his bar to sign.
func _offer_board(s: Soldier) -> Control:
	var bids: Array = []
	for o in _season().fa.offers_for(s):
		bids.append([o, FreeAgency.score(o["team"], s, o["salary"], o["years"], o.get("promise", false), int(o.get("bonus", 0)), _season()) / FreeAgency.ACCEPT_SCORE])
	bids.sort_custom(func(a, b): return a[1] > b[1])
	var v := _vbox(8)
	v.name = "OfferBoard"
	v.add_child(UiKit.label("CURRENT OFFERS (%d)" % bids.size(), 15, UiKit.MUTED))
	if bids.is_empty():
		v.add_child(FrontEnd.empty_note("No team has made an offer yet."))
		return v
	const BAR_MAX := 1.3
	const BAR_W := 320.0
	for b in bids:
		var o: Dictionary = b[0]
		var team: Team = o["team"]
		var it: Array = FreeAgency.interest(team, s, o["salary"], o["years"], o.get("promise", false), int(o.get("bonus", 0)), _season())
		var row := _row(12)
		var chip := UiKit.team_chip(team, 15)
		chip.custom_minimum_size.x = 230
		row.add_child(chip)
		var terms := UiKit.label("%s x %d yr%s%s%s" % [Contracts.money(o["salary"]), o["years"], "" if o["years"] == 1 else "s",
			" +%s" % Contracts.money(int(o.get("bonus", 0))) if int(o.get("bonus", 0)) > 0 else "", " +P" if o.get("promise", false) else ""], 15, Color.WHITE if team.user_controlled else UiKit.TEXT)
		terms.custom_minimum_size.x = 130
		row.add_child(terms)
		var bar := ProgressBar.new()
		bar.max_value = BAR_MAX
		bar.step = 0.0
		bar.value = clampf(b[1], 0.0, BAR_MAX)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(BAR_W, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
		var fill := UiKit.flat(it[1], 4)
		fill.content_margin_top = 0
		fill.content_margin_bottom = 0
		bar.add_theme_stylebox_override("fill", fill)
		var tick := ColorRect.new()
		tick.color = Color(1, 1, 1, 0.85)
		tick.position = Vector2(BAR_W / BAR_MAX - 1.0, -3)
		tick.size = Vector2(2, 20)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(tick)
		row.add_child(bar)
		var lab := UiKit.rich("[color=%s]%s[/color]%s" % [UiKit.hex(it[1]), it[0], "   [color=#38bdf8](your offer)[/color]" if team.user_controlled else ""], 15)
		lab.custom_minimum_size.x = 220
		row.add_child(lab)
		v.add_child(row)
	return v


## Your roster players at a free agent's position, compared at that position's OVR.
func _position_compare(fa_s: Soldier, user: Team, max_rows := 99) -> Control:
	var role := Scheme.best_role(fa_s.stats)
	var v := _vbox(6)
	var mine: Array = user.roster.filter(func(x: Soldier): return Scheme.best_role(x.stats) == role)
	mine.sort_custom(func(a: Soldier, b: Soldier): return a.ovr_at_role(role) > b.ovr_at_role(role))
	var fa_ovr := fa_s.ovr_at_role(role)
	v.add_child(_section("YOUR %s  -  compared with him at %s (OVR %d)" % [Scheme.ROLE_NAMES[role].to_upper().replace("FRONTMAN", "FRONTMEN") + ("" if role == Scheme.Role.FRONTMAN else "S"), Scheme.ROLE_NAMES[role], fa_ovr]))
	if mine.is_empty():
		v.add_child(UiKit.label("You have no %ss on the roster." % Scheme.ROLE_NAMES[role], 15, UiKit.MUTED))
		return v
	if mine.size() > max_rows:
		mine = mine.slice(0, max_rows)
	var rows: Array = []
	var colors := {}
	for i in mine.size():
		var so: Soldier = mine[i]
		var o := so.ovr_at_role(role)
		var slot := user.slot_of(so)
		rows.append([so.display_name(), so.age, o, "%+d" % (fa_ovr - o), pot_dev_text(so),
			user.scheme.label_for_slot(slot) if slot != &"" else "Bench",
			Contracts.money(so.contract.salary) if so.contract != null else "-",
			("EXPIRING" if so.contract.is_expiring() else "%d yr" % so.contract.years) if so.contract != null else "-"])
		colors[i] = {2: UiKit.ovr_color(o), 3: UiKit.GOOD if fa_ovr > o else (UiKit.BAD if fa_ovr < o else UiKit.MUTED), 4: potential_color(so.potential_grade())}
	v.add_child(UiKit.table(["SOLDIER", "AGE", "OVR", "FA +/-", "POT", "SLOT", "SALARY", "YEARS"], rows,
		[200, 44, 44, 64, 50, 90, 90, 70], {}, colors, func(i: int): open_player(mine[i])))
	return v


func contracts() -> Control:
	var s := _season()
	var user := s.user_team()
	var cy := s.cap_year()
	var v := _vbox(12)
	var payroll := Contracts.payroll(user, cy)
	var dead := int(user.dead_money.get(cy, 0))
	var space := Contracts.cap_space(user, cy)
	var summary := _row(14)
	for item in [["%d CAP" % cy, Contracts.money(Contracts.SALARY_CAP), Color.WHITE], ["PAYROLL", Contracts.money(payroll), Color.WHITE],
			["DEAD MONEY", Contracts.money(dead), UiKit.BAD if dead > 0 else UiKit.MUTED], ["CAP SPACE", Contracts.money(space), UiKit.GOOD if space >= 0 else UiKit.BAD],
			["ROSTER", "%d / %d  +%d GT" % [user.roster_count(), Team.ROSTER_SIZE, user.green_team.size()], UiKit.BAD if user.is_over_roster_limit() else Color.WHITE]]:
		var p := UiKit.panel(UiKit.PANEL_HI, 8)
		var box := _vbox(2)
		box.add_child(UiKit.label(item[0], 13, UiKit.MUTED))
		box.add_child(UiKit.label(item[1], 24, item[2]))
		box.custom_minimum_size.x = 170
		p.add_child(box)
		summary.add_child(p)
	v.add_child(summary)
	var tax := Contracts.tax_overage(user, cy)
	var apron := Contracts.apron_room(user, cy)
	v.add_child(UiKit.rich("[color=#8b97ab]Soft cap[/color] %s   -   [color=#8b97ab]tax line[/color] %s   -   [color=#8b97ab]apron[/color] %s   -   %s" % [
		Contracts.money(Contracts.SALARY_CAP), Contracts.money(Contracts.TAX_LINE), Contracts.money(Contracts.APRON),
		("[color=#ef4444]%s over the apron: cut or trade before camp[/color]" % Contracts.money(-apron)) if apron < 0
		else (("[color=#f59e0b]%s into the tax: est. bill %s at season end[/color]" % [Contracts.money(tax), Contracts.money(Contracts.tax_due(user, cy))]) if tax > 0
		else ("[color=#8b97ab]over the cap: re-signs and minimum deals only (%s under the tax)[/color]" % Contracts.money(Contracts.TAX_LINE - payroll) if space < 0
		else "[color=#8b97ab]under the cap[/color]"))], 15))
	var roster_err := s.user_roster_error()
	if user.is_over_roster_limit():
		var extra := user.roster_count() - Team.ROSTER_SIZE
		var by := "Week 1" if s.phase == Season.PHASE_OFFSEASON or s.preseason_camp or (s.phase == Season.PHASE_REGULAR and s.week == 1) else "your next match"
		v.add_child(UiKit.label("Over the roster limit: release or trade %d player%s before %s." % [extra, "" if extra == 1 else "s", by], 16, UiKit.BAD))
	elif roster_err != "":
		v.add_child(UiKit.label(roster_err, 16, UiKit.ACCENT))
	v.add_child(_section("CONTRACTS  -  click a player to re-sign or release him (releasing leaves %d%% of his remaining salary as dead money)" % roundi(Contracts.DEAD_MONEY_SHARE * 100)))
	var list := _sorted(user.org(), &"contracts", user)
	var table := _vbox(4)
	table.add_child(_sort_header(&"contracts", CONTRACT_COLS, func(): hub.replace("Contracts & Payroll", contracts)))
	for so: Soldier in list:
		table.add_child(_contract_row(user, so))
	v.add_child(table)
	v.add_child(_section("FUTURE COMMITMENTS"))
	var rows: Array = []
	var colors := {}
	for k in 4:
		var yr := cy + k
		var committed := Contracts.payroll(user, cy, k)
		var under := 0
		for so in user.org():
			if (so.contract != null and so.contract.years > k) or Contracts.extension_covers(so, k):
				under += 1
		rows.append([yr, under, Contracts.money(int(user.dead_money.get(yr, 0))), Contracts.money(int(user.bonus_money.get(yr, 0))), Contracts.money(committed),
			Contracts.money(Contracts.SALARY_CAP - committed), Contracts.money(Contracts.TAX_LINE - committed)])
		colors[k] = {5: UiKit.GOOD if committed <= Contracts.SALARY_CAP else UiKit.MUTED,
			6: UiKit.GOOD if committed <= Contracts.TAX_LINE else (UiKit.BAD if committed > Contracts.APRON else UiKit.ACCENT)}
	v.add_child(UiKit.table(["SEASON", "UNDER CONTRACT", "DEAD MONEY", "BONUSES", "COMMITTED", "CAP SPACE", "TO TAX LINE"], rows, [90, 150, 120, 110, 130, 130, 130], {}, colors))
	return v


const CONTRACT_COLS := [["SOLDIER", 240, &"name"], ["AGE", 50, &"age"], ["OVR", 60, &"ovr"], ["POSITION", 110, &"role"],
	["SALARY", 100, &"salary"], ["YEARS LEFT", 100, &"years"], ["REMAINING", 110, &"total"], ["DEAD $ IF CUT", 120, &"dead"],
	["MORALE", 80, &"morale"], ["SLOT", 110, &"slot"]]


func _contract_row(team: Team, so: Soldier) -> Control:
	var width := 28
	for c in CONTRACT_COLS:
		width += c[1] + PCOL_SEP
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 6)
	b.custom_minimum_size = Vector2(width, 50)
	b.pressed.connect(func(): open_player(so, 2))
	var hb := _row(PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	b.add_child(hb)
	var c: Contract = so.contract
	var o := _row_ovr(team, so)
	var slot := team.slot_of(so)
	var tags: Array[String] = []
	if c != null and c.green:
		tags.append("Green Team deal")
	elif c != null and c.rookie:
		tags.append("rookie deal")
	if c != null and c.no_trade:
		tags.append("NTC")
	if c != null and c.bonus > 0:
		tags.append("%s bonus" % Contracts.money(c.bonus))
	if not so.keep_promise.is_empty():
		tags.append("keep %s" % so.keep_promise["name"])
	if so.has_extension():
		tags.append("ext " + _ext_text(so))
	hb.add_child(_two_lines(so.display_name(), Color.WHITE, "  -  ".join(tags), 240))
	hb.add_child(_big_cell(str(so.age), UiKit.TEXT, 50, 18))
	hb.add_child(_big_cell(str(o), UiKit.ovr_color(o), 60, 20))
	hb.add_child(_big_cell(Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], UiKit.TEXT, 110, 16))
	hb.add_child(_big_cell(Contracts.money(c.salary) if c != null else "-", Color.WHITE, 100, 18))
	hb.add_child(_big_cell(("EXPIRING" if c.is_expiring() else str(c.years)) if c != null else "-", UiKit.ACCENT if c != null and c.is_expiring() else UiKit.TEXT, 100, 16))
	hb.add_child(_big_cell(Contracts.money(c.remaining_value()) if c != null else "-", UiKit.TEXT, 110, 16))
	var dm := Contracts.dead_money_if_released(so)
	hb.add_child(_big_cell(Contracts.money(dm), UiKit.BAD if dm > 0 else UiKit.MUTED, 120, 16))
	hb.add_child(_big_cell(str(roundi(so.morale)), morale_color(so.morale), 80, 18))
	hb.add_child(_big_cell("Green Team" if team.green_team.has(so) else (team.scheme.label_for_slot(slot) if slot != &"" else "Bench"), Color.WHITE if slot != &"" else UiKit.MUTED, 110, 15))
	return b


var _resign_years := {}


func resign() -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	var expiring := Contracts.expiring(user)
	if s.phase != Season.PHASE_OFFSEASON:
		v.add_child(UiKit.label("Re-signing opens after the Final.", 22, Color.WHITE))
		var upcoming: Array = user.roster.filter(func(x: Soldier): return x.contract != null and x.contract.years == 1 and not x.has_extension() and not x.callup_pending)
		v.add_child(UiKit.label("Contracts ending this season: %s" % (", ".join(PackedStringArray(upcoming.map(func(x: Soldier): return x.full_name()))) if not upcoming.is_empty() else "none"), 16, UiKit.MUTED))
		var ups: Array = user.org().filter(func(x: Soldier): return x.callup_pending)
		if not ups.is_empty():
			v.add_child(UiKit.label("Call-ups to negotiate with after the Final: %s" % ", ".join(PackedStringArray(ups.map(func(x: Soldier): return x.full_name()))), 16, UiKit.MUTED))
		if s.extension_open():
			return extensions()
		return v
	var holds := 0
	for x in expiring:
		holds += Contracts.cap_hold(x)
	v.add_child(UiKit.rich("[font_size=22][color=white]%s[/color][/font_size]   room under the %d apron: [color=white]%s[/color]   (payroll includes [color=white]%s[/color] in cap holds)" % [
		"RE-SIGN WINDOW OPEN" if s.can_resign() else "RE-SIGN WINDOW CLOSED", s.cap_year(), Contracts.money(Contracts.apron_room(user, s.cap_year())), Contracts.money(holds)], 16))
	if expiring.is_empty():
		v.add_child(FrontEnd.empty_note("No expiring contracts."))
	var refresh := func(): hub.replace("Re-sign Players", resign)
	var ordered: Array = expiring.filter(func(x: Soldier): return not x.callup_pending)
	var callups: Array = expiring.filter(func(x: Soldier): return x.callup_pending)
	if not callups.is_empty():
		if not ordered.is_empty():
			ordered.push_front(&"regular")
		ordered.append(&"callups")
		ordered.append_array(callups)
	for so in ordered:
		if so is StringName:
			if so == &"regular":
				v.add_child(_section("EXPIRING CONTRACTS"))
			else:
				v.add_child(_section("CALL-UPS"))
			continue
		var ref: Soldier = so
		var n := s.negotiation(user, so)
		var yrs: int = _resign_years.get(so.id, Contracts.preferred_years(so))
		var row := _row(10)
		row.add_child(Portrait.new(so, 44, user.color, user))
		var info := UiKit.button("%s   -   age %d   -   OVR %d   -   POT %s   -   %s%s" % [so.display_name(), so.age, so.best_ovr(), pot_dev_text(so),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], "   -   GREEN TEAM" if user.green_team.has(so) else ""], func(): open_player(ref, 4), 15)
		info.alignment = HORIZONTAL_ALIGNMENT_LEFT
		info.custom_minimum_size.x = 470
		row.add_child(info)
		var dna := UiKit.label(so.get_dna().headline(), 14, UiKit.INFO)
		dna.custom_minimum_size.x = 210
		row.add_child(dna)
		if n == null or not n.is_open():
			var walked := n != null and n.state == Negotiation.WALKED
			row.add_child(UiKit.label("Talks broken off - headed to free agency" if walked else "Window closed", 16, UiKit.BAD if walked else UiKit.MUTED))
			v.add_child(row)
			continue
		row.add_child(UiKit.button("-", func():
			_resign_years[ref.id] = maxi(1, yrs - 1)
			refresh.call(), 15))
		var yl := UiKit.label("%d yr%s" % [yrs, "" if yrs == 1 else "s"], 18, Color.WHITE)
		yl.custom_minimum_size.x = 60
		yl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(yl)
		row.add_child(UiKit.button("+", func():
			_resign_years[ref.id] = mini(Contracts.MAX_YEARS, yrs + 1)
			refresh.call(), 15))
		var ask := UiKit.label("%s / yr" % Contracts.money(n.demand(yrs)), 18, Color.WHITE)
		ask.custom_minimum_size.x = 120
		row.add_child(ask)
		var b := UiKit.action_button("Sign at Ask", func():
			var err := s.resign_player(user, ref, yrs)
			hub.app.toast(err if err != "" else "%s re-signed: %s x %d." % [ref.full_name(), Contracts.money(ref.contract.salary), yrs])
			if err == "":
				hub.app.stamp("Re-signed", ref.full_name())
			refresh.call(), 15)
		b.disabled = not s.can_resign()
		row.add_child(b)
		var nb := UiKit.button("Negotiate", func(): open_negotiation(ref, yrs), 15)
		nb.disabled = not s.can_resign()
		row.add_child(nb)
		v.add_child(row)
	var done: Array = s.resign_log.filter(func(r): return r["year"] == s.year and not r.get("extension", false))
	if not done.is_empty():
		v.add_child(_section("RE-SIGNED THIS OFFSEASON  -  league-wide"))
		var rows: Array = []
		var targets: Array = []
		for r in done:
			rows.append([r["team"].abbrev, r["soldier"].full_name(), r["soldier"].age, r["soldier"].best_ovr(),
				"%s x %d%s%s%s%s" % [Contracts.money(r["salary"]), r["years"], "  +promise" if r.get("promise", false) else "",
					"  +%s bonus" % Contracts.money(r["bonus"]) if int(r.get("bonus", 0)) > 0 else "", "  +NTC" if r.get("no_trade", false) else "",
					"  +keep" if r.get("keep", false) else ""]])
			targets.append(r["soldier"])
		v.add_child(_soldier_table(["TEAM", "SOLDIER", "AGE", "OVR", "DEAL"], rows, [70, 220, 50, 50, 200], targets))
	return v


## "$4.20M x 3 + $1.00M bonus + NTC" for an agreed extension.
func _ext_text(so: Soldier) -> String:
	return "%s x %d%s%s" % [Contracts.money(so.ext_salary), so.ext_years,
		" + %s bonus" % Contracts.money(so.ext_bonus) if so.ext_bonus > 0 else "", " + NTC" if so.ext_no_trade else ""]


## In-season extensions: the user's players in their last contract year, their ask and where
## talks stand.
func extensions() -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	var list := s.extension_candidates(user)
	var ny := s.year + 1
	if not s.extension_open():
		v.add_child(UiKit.label("Extensions are negotiated during the regular season.", 22, Color.WHITE))
		return v
	v.add_child(UiKit.rich("[font_size=22][color=white]EXTENSION WINDOW OPEN[/color][/font_size]   room under the %d apron (with agreed extensions): [color=white]%s[/color]" % [
		ny, Contracts.money(Contracts.next_apron_room(user, s.year))], 16))
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("Nobody on your roster is in the last year of his deal."))
	for so in list:
		var ref: Soldier = so
		var row := _row(10)
		row.add_child(Portrait.new(so, 44, user.color, user))
		var info := UiKit.button("%s   -   age %d   -   OVR %d   -   POT %s   -   %s   -   %s now" % [so.display_name(), so.age, so.best_ovr(), pot_dev_text(so),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], Contracts.money(so.contract.salary)], func(): open_player(ref, 2), 15)
		info.alignment = HORIZONTAL_ALIGNMENT_LEFT
		info.custom_minimum_size.x = 560
		info.clip_text = true
		row.add_child(info)
		var dna := UiKit.label(so.get_dna().headline(), 14, UiKit.INFO)
		dna.custom_minimum_size.x = 210
		row.add_child(dna)
		var n: Negotiation = s.negotiations.get(so.id)
		if n != null and (not n.extension or n.team != user):
			n = null
		if n != null:
			n.wake()
		var status := ""
		var col := UiKit.TEXT
		if so.has_extension():
			status = "AGREED  %s from %d" % [_ext_text(so), ny]
			col = UiKit.GOOD
		elif so.ext_walked_year == s.year:
			status = "WALKED  -  re-sign talks after the Final"
			col = UiKit.BAD
		elif n != null and n.is_resting():
			status = "SLEEPING ON IT  -  back next week"
			col = UiKit.ACCENT
		else:
			var yrs := Contracts.preferred_years(so)
			var ask := n.demand(yrs) if n != null else Contracts.resign_asking(so, yrs)
			status = "%s  -  asks ~%s x %d" % ["TALKS OPEN" if n != null else "NOT STARTED", Contracts.money(ask), yrs]
			col = Color.WHITE
		var sl := UiKit.label(status, 16, col)
		sl.custom_minimum_size.x = 380
		row.add_child(sl)
		var nb := UiKit.action_button("Agreed" if so.has_extension() else "Negotiate", func(): open_negotiation(ref), 15)
		nb.disabled = so.has_extension() or (s.extension_error(user, so) != "" and n == null)
		row.add_child(nb)
		v.add_child(row)
	var done: Array = s.resign_log.filter(func(r): return r["year"] == s.year and r.get("extension", false))
	if not done.is_empty():
		v.add_child(_section("EXTENSIONS THIS SEASON  -  league-wide"))
		var rows: Array = []
		var targets: Array = []
		for r in done:
			rows.append([r["team"].abbrev, r["soldier"].full_name(), r["soldier"].age, r["soldier"].best_ovr(),
				"%s x %d%s%s%s%s" % [Contracts.money(r["salary"]), r["years"], "  +promise" if r.get("promise", false) else "",
					"  +%s bonus" % Contracts.money(r["bonus"]) if int(r.get("bonus", 0)) > 0 else "", "  +NTC" if r.get("no_trade", false) else "",
					"  +keep" if r.get("keep", false) else ""]])
			targets.append(r["soldier"])
		v.add_child(_soldier_table(["TEAM", "SOLDIER", "AGE", "OVR", "EXTENSION"], rows, [70, 220, 50, 50, 240], targets))
	return v


## Negotiation room state.
var _neg_soldier: Soldier
var _neg_salary := 0
var _neg_years := 1
var _neg_bonus := 0
var _neg_ntc := false
var _neg_promise := false
var _neg_keep := false
## The pitch (argument id) riding on the next offer; &"" = none.
var _neg_pitch: StringName = &""
var _neg_tab: StringName = Negotiation.SELL


func open_negotiation(s: Soldier, years := 0) -> void:
	var season := _season()
	var n := season.negotiation(season.user_team(), s)
	if n == null:
		hub.app.toast("You can't negotiate with %s right now." % s.full_name())
		return
	_neg_soldier = s
	_neg_years = years if years > 0 else Contracts.preferred_years(s)
	_neg_bonus = 0
	_neg_ntc = false
	_neg_promise = false
	_neg_keep = false
	_neg_pitch = &""
	_neg_tab = Negotiation.SELL
	_neg_salary = n.floor_salary(_neg_years) + (n.demand(_neg_years) - n.floor_salary(_neg_years)) / 2
	_neg_salary = Contracts._round_salary(_neg_salary)
	hub.open("Negotiate: " + s.full_name(), negotiate)


func _neg_terms() -> Dictionary:
	return {"bonus": _neg_bonus, "no_trade": _neg_ntc, "promise": _neg_promise, "keep": _neg_keep}


func negotiate() -> Control:
	var season := _season()
	var user := season.user_team()
	var s := _neg_soldier
	var v := _vbox(8)
	var n: Negotiation = season.negotiation(user, s) if s != null else null
	if n == null:
		v.add_child(FrontEnd.empty_note("No talks in progress."))
		return v
	var rebuild := func(): hub.replace("Negotiate: " + s.full_name(), negotiate)
	if n.tactic_error(_neg_pitch) != "":
		_neg_pitch = &""
	if n.keep_target() == null:
		_neg_keep = false
	# The bonus never outruns its limit (the salary) or what the club fund can pay.
	_neg_bonus = clampi(_neg_bonus, 0, maxi(0, mini(Contracts.max_bonus(_neg_salary, _neg_years), roundi(season.revenue.cash_of(user)) - season.fa.committed_bonus(user))))
	var terms := _neg_terms()
	var head_row := _neg_header(n, s, user)
	var meters := _vbox(2)
	meters.add_child(_meter("PATIENCE", maxf(0.0, n.patience), Negotiation.MAX_PATIENCE, _dna_color(n.patience), "%d" % maxi(0, roundi(n.patience)), 90, 16))
	meters.add_child(_meter("TRUST", s.trust, 100, _dna_color(s.trust), "%d - %s" % [roundi(s.trust), Soldier.trust_label(s.trust)], 90, 16))
	meters.add_child(UiKit.label({0.8: "He's a cornerstone: you need him", 1.0: "Even leverage", 1.2: "He's a backup: you hold the cards"}.get(n.leverage(), ""), 16, UiKit.INFO))
	head_row.add_child(meters)
	v.add_child(head_row)
	var body := _row(28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var left := _vbox(6)
	left.custom_minimum_size.x = 760
	body.add_child(left)
	if n.can_act():
		_neg_offer_builder(left, n, s, user, terms, rebuild)
	elif n.extension:
		if n.is_resting():
			left.add_child(UiKit.label("He's taking the week to think it over. Come back after the next match.", 20, UiKit.MUTED))
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Re-sign", func(): hub.replace("Re-sign Players", resign), 18)))
	else:
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Re-sign", func(): hub.replace("Re-sign Players", resign), 18)))
	var right := _vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	right.add_child(_neg_hero(n, s, terms))
	if n.can_act():
		right.add_child(_neg_finance(n, s, user, terms))
	right.add_child(_neg_chat(n, s))
	return v


## Money check for the offer as it stands: cap space for the contract year, the club fund, and what
## the deal does to payroll, the fund and the tax line. Rebuilt with every change to the offer.
func _neg_finance(n: Negotiation, s: Soldier, user: Team, terms: Dictionary) -> Control:
	var season := _season()
	var before := Contracts.payroll(user, season.year, 1) if n.extension else Contracts.payroll(user, season.cap_year()) - Contracts.cap_hold(s)
	var after := before + _neg_salary
	var bonus := int(terms.get("bonus", 0))
	var fund := roundi(season.revenue.cash_of(user))
	var pending := season.fa.committed_bonus(user)
	var space_before := Contracts.SALARY_CAP - before
	var space_after := Contracts.SALARY_CAP - after
	var fund_after := fund - pending - bonus
	var p := UiKit.panel(UiKit.PANEL, 8)
	var box := _vbox(2)
	p.add_child(box)
	var hdr := UiKit.label("FINANCES  -  %d" % n.deal_year(), 15, UiKit.MUTED)
	box.add_child(hdr)
	var bad := UiKit.hex(UiKit.BAD)
	var good := UiKit.hex(UiKit.GOOD)
	var cap_line := "[color=#8b97ab]Cap space[/color]  %s  ->  [color=%s]%s[/color]" % [
		Contracts.money(space_before), bad if space_after < 0 else "white", Contracts.money(space_after)]
	box.add_child(UiKit.rich(cap_line, 16))
	box.add_child(UiKit.rich("[color=#8b97ab]Payroll after the deal[/color]  %s" % Contracts.money(after), 16))
	var blocked := Negotiation.reason_tag(n.offer_error(_neg_salary, _neg_years, terms, _neg_pitch))
	if blocked != "":
		box.add_child(UiKit.rich("[color=%s]Blocked: %s[/color]" % [bad, blocked], 16))
	var cash := n.cash_per_year(_neg_salary, _neg_years, terms)
	var cash_line := "[color=#8b97ab]Cash a year[/color]  %s" % Contracts.money(roundi(cash))
	if not n.revealed.is_empty() and int(n.revealed["years"]) == _neg_years:
		cash_line += "  (his floor about %s)" % Contracts.money(int(n.revealed["low"]))
	box.add_child(UiKit.rich(cash_line, 16))
	var fund_line := "[color=#8b97ab]Club fund[/color]  %s" % Contracts.money(fund)
	if pending > 0:
		fund_line += "  (%s promised in offers)" % Contracts.money(pending)
	box.add_child(UiKit.rich(fund_line, 16))
	if bonus > 0:
		box.add_child(UiKit.rich("[color=#8b97ab]Bonus cost[/color]  %s  ->  fund [color=%s]%s[/color]" % [
			Contracts.money(bonus), bad if fund_after < 0 else "white", Contracts.money(fund_after)], 16))
	var tax_room := Contracts.TAX_LINE - after
	var apron_room := Contracts.APRON - after
	if space_after < 0 and apron_room >= 0:
		box.add_child(UiKit.rich("[color=#8b97ab]%s over the cap (Bird rights)[/color]" % Contracts.money(-space_after), 16))
	if space_after < 0:
		var ahead := 1 if n.extension else 0
		var best_cut: Soldier = null
		for o in user.roster:
			if o != s and not o.player_controlled and Contracts.release_savings(o, ahead) > (Contracts.release_savings(best_cut, ahead) if best_cut != null else 0):
				best_cut = o
		if best_cut != null:
			box.add_child(UiKit.rich("[color=#8b97ab]Releasing %s would free %s (after dead money)[/color]" % [
				UiKit.esc(best_cut.short_name()), Contracts.money(Contracts.release_savings(best_cut, ahead))], 15))
	if apron_room < 0:
		box.add_child(UiKit.rich("[color=%s]%s over the apron[/color]" % [bad, Contracts.money(-apron_room)], 16))
	elif tax_room < 0:
		box.add_child(UiKit.rich("[color=%s]%s over the tax line: tax %s[/color]" % [bad, Contracts.money(-tax_room), Contracts.money(roundi(-tax_room * Contracts.TAX_RATE))], 16))
	else:
		box.add_child(UiKit.rich("[color=%s]%s under the tax line[/color]" % [good, Contracts.money(tax_room)], 16))
	return p


## The talks as a text thread: his lines on the left, yours on the right, newest at the bottom.
func _neg_chat(n: Negotiation, s: Soldier) -> Control:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 100)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var thread := _vbox(10)
	thread.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(thread)
	var his_name := s.callsign.to_upper() if s.callsign != "" else s.last_name.to_upper()
	for e: Dictionary in n.talk:
		var who: String = e["who"]
		var text: String = e["text"]
		var row := _row(0)
		var bubble_w := clampi(text.length() * 11 + 40, 150, 520)
		if who == "note":
			var note := UiKit.label(text, 17, UiKit.MUTED)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(note)
			thread.add_child(row)
			continue
		var mine := who == "you"
		var bubble := UiKit.panel(UiKit.ACCENT.darkened(0.45) if mine else UiKit.PANEL_HI, 16)
		var col := _vbox(2)
		bubble.add_child(col)
		if not mine:
			col.add_child(UiKit.label(his_name, 14, UiKit.ACCENT))
		var msg := UiKit.label(text, 20, Color.WHITE)
		msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg.custom_minimum_size.x = bubble_w
		col.add_child(msg)
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if mine:
			row.add_child(gap)
			row.add_child(bubble)
		else:
			row.add_child(bubble)
			row.add_child(gap)
		thread.add_child(row)
	# Keep the newest message in view: scroll to the bottom whenever the thread grows.
	sc.get_v_scroll_bar().changed.connect(func(): sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value))
	return sc


## Portrait, name and the few facts that matter at the table.
func _neg_header(n: Negotiation, s: Soldier, user: Team) -> Control:
	var d := s.get_dna()
	var top := _row(20)
	top.add_child(Portrait.new(s, 84, user.color, user))
	var head := _vbox(0)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(UiKit.rich("[font_size=28][color=white]%s[/color][/font_size]   [color=%s]%s[/color]" % [
		UiKit.esc(s.display_name()), UiKit.hex(UiKit.INFO), "EXTENSION TALKS" if n.extension else ""], 20))
	head.add_child(UiKit.rich("age %d  -  %s  -  OVR [color=%s]%d[/color]  -  POT %s" % [
		s.age, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], UiKit.hex(UiKit.ovr_color(s.best_ovr())), s.best_ovr(), pot_dev_bb(s)], 17))
	var home := Dna.hometown_pull(s, user)
	var bonds := n.bond_pull()
	head.add_child(UiKit.rich("[color=%s]%s[/color]  -  %s  -  %s%s%s" % [UiKit.hex(UiKit.INFO), d.headline(), d.temperament_label(), d.savvy_label(),
		"  -  from %s%s" % [LeagueData.state_name(s.home_state), " (home club)" if home > 0.0 and s.home_state == user.home_state else (" (near home)" if home > 0.0 else "")] if s.home_state != "" else "",
		"  -  bonds pull %d%%" % roundi(bonds * 100) if bonds > 0.0 else ""], 16))
	head.add_child(UiKit.rich("[color=#8b97ab]Market value %s  -  current deal %s  -  room under the %d apron%s: %s[/color]" % [
		Contracts.money(Contracts.market_value(s)), Contracts.money(s.contract.salary) if s.contract != null else "-",
		n.deal_year(), "" if n.extension else " (his hold freed)", Contracts.money(n.cap_room())], 15))
	top.add_child(head)
	return top


## What he wants and, while talks are open, your odds with the offer as it stands. Sits at the top
## of the right column, level with the offer controls.
func _neg_hero(n: Negotiation, s: Soldier, terms: Dictionary) -> Control:
	var p := UiKit.panel(UiKit.PANEL_HI, 8)
	var box := _vbox(4)
	p.add_child(box)
	if not n.can_act():
		var signed_text := ""
		if n.state == Negotiation.SIGNED and n.extension:
			signed_text = "EXTENDED  -  %s from %d" % [_ext_text(s), n.deal_year()]
		elif n.state == Negotiation.SIGNED:
			signed_text = "SIGNED  -  %s x %d%s%s" % [Contracts.money(s.contract.salary), s.contract.years,
				"  +%s bonus" % Contracts.money(s.contract.bonus) if s.contract.bonus > 0 else "", "  +NTC" if s.contract.no_trade else ""]
		var state_text: String = "SLEEPING ON IT  -  talks resume next week" if n.is_resting() else {Negotiation.OPEN: "",
			Negotiation.SIGNED: signed_text,
			Negotiation.WALKED: "TALKS BROKEN OFF  -  re-sign talks open after the Final" if n.extension else "TALKS BROKEN OFF  -  he's headed to free agency"}[n.state]
		var state_col := UiKit.ACCENT if n.is_resting() else (UiKit.GOOD if n.state == Negotiation.SIGNED else UiKit.BAD)
		box.add_child(UiKit.display(state_text, 32, state_col))
		return p
	var pv := n.preview(_neg_salary, _neg_years, terms, _neg_pitch)
	var chance: float = pv["chance"]
	var col := _chance_color(chance)
	var top := _row(24)
	box.add_child(top)
	var want := _vbox(0)
	want.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(want)
	want.add_child(UiKit.label("HE WANTS", 17, UiKit.MUTED))
	want.add_child(UiKit.display("%s / yr" % Contracts.money(n.demand(_neg_years)), 34, Color.WHITE, true))
	want.add_child(UiKit.label("for %d year%s" % [_neg_years, "" if _neg_years == 1 else "s"], 19, UiKit.MUTED))
	var odds := _vbox(0)
	odds.custom_minimum_size.x = 300
	top.add_child(odds)
	odds.add_child(UiKit.label("CHANCE HE SIGNS", 17, UiKit.MUTED))
	odds.add_child(UiKit.display(_pct(chance), 44, col, true))
	odds.add_child(UiKit.label("As a final offer: %s" % _pct(pv["final"]), 20, _chance_color(pv["final"])))
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.value = chance
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 10)
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 5))
	var fill := UiKit.flat(col, 5)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	box.add_child(bar)
	var worth := n.value_to_him(_neg_salary, _neg_years, terms)
	var gap := roundi(n.demand_at(_neg_years, n.tactic_mult(_neg_pitch)) - worth)
	var share_note := "Meets his ask" if gap <= 0 else "%s a year short of his ask (%d%%)" % [Contracts.money(gap), roundi(float(pv["share"]) * 100)]
	if chance <= 0.0:
		share_note += "  -  " + ("a lowball: it will insult him" if float(pv["share"]) < Negotiation.LOWBALL_SHARE
			else ("your terms cover his ask, but he wants more of it as cash" if gap <= 0 else "the cash is too low, whatever the terms"))
	var sn := UiKit.label(share_note, 18, UiKit.MUTED)
	sn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(sn)
	if not n.revealed.is_empty():
		var rv := UiKit.label("His floor (%d yr%s): about %s - %s a year in cash. He values: %s." % [n.revealed["years"], "" if n.revealed["years"] == 1 else "s",
			Contracts.money(n.revealed["low"]), Contracts.money(n.revealed["high"]), Negotiation.TERM_NAMES[n.revealed["term"]]], 18, UiKit.INFO)
		rv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(rv)
	return p


static func _pct(c: float) -> String:
	return "%d%%" % (roundi(c * 100.0) if c >= 1.0 else mini(roundi(c * 100.0), 99))


static func _chance_color(c: float) -> Color:
	if c >= 0.7:
		return UiKit.GOOD
	if c >= 0.4:
		return UiKit.GOLD
	if c > 0.0:
		return Color("#f97316")
	return UiKit.BAD


## Left column while talks are open: the offer, its terms, the one pitch to ride on it, then the buttons.
func _neg_offer_builder(left: VBoxContainer, n: Negotiation, s: Soldier, user: Team, terms: Dictionary, rebuild: Callable) -> void:
	var season := _season()
	var want := n.demand(_neg_years)
	var step := maxi(50, roundi(want * 0.03 / 50.0) * 50)
	var top_row := _row(24)
	top_row.add_child(_neg_stepper(Contracts.money(_neg_salary) + " / yr", func():
		_neg_salary = maxi(Contracts.MIN_SALARY, _neg_salary - step)
		rebuild.call(), func():
		_neg_salary = mini(Contracts.MAX_SALARY, _neg_salary + step)
		rebuild.call(), "", 190))
	var yrs_step := _neg_stepper("%d yr%s" % [_neg_years, "" if _neg_years == 1 else "s"], func():
		_neg_years = maxi(1, _neg_years - 1)
		rebuild.call(), func():
		_neg_years = mini(Contracts.MAX_YEARS, _neg_years + 1)
		rebuild.call(), "prefers %d" % Contracts.preferred_years(s), 80, 100)
	top_row.add_child(yrs_step)
	left.add_child(top_row)
	var bstep := maxi(100, roundi(want * 0.25 / 50.0) * 50)
	var bmax := mini(Contracts.max_bonus(_neg_salary, _neg_years), maxi(0, roundi(season.revenue.cash_of(user)) - season.fa.committed_bonus(user)))
	left.add_child(_neg_stepper("%s bonus" % Contracts.money(_neg_bonus), func():
		_neg_bonus = maxi(0, _neg_bonus - bstep)
		rebuild.call(), func():
		_neg_bonus = mini(maxi(bmax, 0), _neg_bonus + bstep)
		rebuild.call(), "worth +%s / yr to him, max %s" % [
			Contracts.money(roundi(n.term_value(&"bonus", _neg_years, terms))), Contracts.money(Contracts.max_bonus(_neg_salary, _neg_years))]))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 4)
	var ntc := _neg_toggle("No-trade clause  +%s" % Contracts.money(roundi(n.term_value(&"no_trade", _neg_years, terms))), _neg_ntc, func():
		_neg_ntc = not _neg_ntc
		rebuild.call())
	flow.add_child(ntc)
	var pr := _neg_toggle("Starter promise  +%s" % Contracts.money(roundi(n.term_value(&"promise", _neg_years, terms))), _neg_promise, func():
		_neg_promise = not _neg_promise
		rebuild.call())
	pr.tooltip_text = "He must start %d%% of next season." % roundi(Soldier.PROMISE_SHARE * 100)
	flow.add_child(pr)
	var pal := n.keep_target()
	if pal != null:
		var kp := _neg_toggle("Keep %s  +%s" % [pal.short_name(), Contracts.money(roundi(n.term_value(&"keep", _neg_years, terms)))], _neg_keep, func():
			_neg_keep = not _neg_keep
			rebuild.call())
		kp.tooltip_text = "No trading or cutting %s (%s)." % [pal.short_name(), Relationships.LEVEL_NAMES[season.relationships.level(s, pal)]]
		flow.add_child(kp)
	left.add_child(flow)
	# --- the pitch
	var sell := n.arguments_in(Negotiation.SELL).size()
	var hard := n.arguments_in(Negotiation.HARDBALL).size()
	var tabs := _row(10)
	for tab in [[Negotiation.SELL, "SELL  (%d)" % sell], [Negotiation.HARDBALL, "HARDBALL  (%d)" % hard], [&"tactics", "TACTICS"]]:
		var id: StringName = tab[0]
		tabs.add_child(_seg(tab[1], _neg_tab == id, func():
			_neg_tab = id
			rebuild.call(), 21))
	var tab_gap := Control.new()
	tab_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tab_gap)
	for preset in [["Balance", false, "The split of salary and bonus that suits the club's cap room and fund."],
			["Cap-friendly", true, "Salary under the soft cap, the rest as bonus from the fund."]]:
		var cap_friendly: bool = preset[1]
		var pb := UiKit.button(preset[0], func():
			var o := n.balanced_offer(_neg_years, terms, cap_friendly)
			if o.is_empty():
				hub.app.toast("No split of salary and bonus reaches his number.")
				return
			_neg_salary = o["salary"]
			_neg_bonus = o["bonus"]
			rebuild.call(), 16)
		pb.tooltip_text = preset[2]
		tabs.add_child(pb)
	left.add_child(tabs)
	var psc := ScrollContainer.new()
	psc.custom_minimum_size = Vector2(0, 250)
	psc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	psc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var pmargin := MarginContainer.new()
	pmargin.add_theme_constant_override("margin_right", 16)
	pmargin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pbox := _vbox(4)
	pbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pmargin.add_child(pbox)
	psc.add_child(pmargin)
	left.add_child(psc)
	if _neg_tab == &"tactics":
		_neg_tactics(pbox, n, rebuild)
	else:
		var args := n.arguments_in(_neg_tab)
		if args.is_empty():
			pbox.add_child(UiKit.label("The numbers don't give you anything to argue with here.", 18, UiKit.MUTED))
		for a in args:
			pbox.add_child(_neg_pitch_row(n, a, rebuild))
	# --- buttons
	var err := n.offer_error(_neg_salary, _neg_years, terms, _neg_pitch)
	if err != "":
		var el := UiKit.label(err, 17, UiKit.BAD)
		el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		left.add_child(el)
	var with_text := "No pitch picked: this offer goes in on its own."
	if _neg_pitch != &"":
		var after := Contracts._round_salary(Contracts.resign_asking(s, _neg_years) * n.tactic_mult(_neg_pitch))
		with_text = "With \"%s\" he'd ask %s / yr." % [n.argument(_neg_pitch)["title"], Contracts.money(after)]
	var wt := UiKit.label(with_text, 16, UiKit.TEXT)
	wt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(wt)
	var pv := n.preview(_neg_salary, _neg_years, terms, _neg_pitch)
	var acts := _row(12)
	var mk := UiKit.action_button("Make Offer  (%s)" % _pct(pv["chance"]), func():
		var r := n.make_offer(_neg_salary, _neg_years, _neg_terms(), _neg_pitch)
		if r["ok"]:
			_neg_pitch = &""
		hub.app.toast(r["text"])
		rebuild.call(), 24)
	mk.disabled = err != ""
	acts.add_child(mk)
	var need := n.required_salary(_neg_years, terms)
	var ac := UiKit.action_button("Accept %s" % Contracts.money(need), func():
		var r := n.accept(_neg_years, _neg_terms())
		hub.app.toast(r["text"])
		rebuild.call(), 22)
	ac.disabled = n.offer_error(need, _neg_years, terms) != ""
	acts.add_child(ac)
	var fo := UiKit.button("Final Offer  (%s)" % _pct(pv["final"]), func():
		var r := n.final_offer(_neg_salary, _neg_years, _neg_terms(), _neg_pitch)
		if r["ok"]:
			_neg_pitch = &""
		hub.app.toast(r["text"])
		rebuild.call(), 22)
	fo.disabled = err != ""
	fo.tooltip_text = "Take it or leave it: one roll at the odds shown as the final offer. A miss and he walks."
	acts.add_child(fo)
	var pad := Control.new()
	pad.custom_minimum_size.y = 6
	left.add_child(pad)
	left.add_child(acts)
	var pad2 := Control.new()
	pad2.custom_minimum_size.y = 10
	left.add_child(pad2)


## "-  value  +  note" row.
func _neg_stepper(text: String, dec: Callable, inc: Callable, note: String, label_w := 230, note_w := 60) -> Control:
	var r := _row(10)
	r.add_child(UiKit.button("  -  ", dec, 20))
	var l := UiKit.label(text, 24, Color.WHITE)
	l.custom_minimum_size.x = label_w
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.add_child(l)
	r.add_child(UiKit.button("  +  ", inc, 22))
	var nl := UiKit.label(note, 15, UiKit.MUTED)
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.custom_minimum_size.x = note_w
	r.add_child(nl)
	return r


## One pitch card: pick it (or pick it again to put it back) to ride on the next offer.
func _neg_pitch_row(n: Negotiation, arg: Dictionary, rebuild: Callable) -> Control:
	var fl: Array = Negotiation.fit_label(arg["fit"])
	var el: Array = Negotiation.evidence_label(arg["evidence"])
	var id: StringName = arg["id"]
	var picked := _neg_pitch == id
	var p := UiKit.panel(UiKit.PANEL_HI if picked else UiKit.PANEL, 8)
	var r := _row(10)
	p.add_child(r)
	var ab := UiKit.button(arg["title"], func():
		_neg_pitch = &"" if picked else id
		rebuild.call(), 18)
	ab.custom_minimum_size.x = 230
	ab.disabled = arg["used"]
	if picked:
		UiKit.style_primary(ab)
	r.add_child(ab)
	var effect := ""
	if not arg["used"]:
		var cut := 1.0 - n.tactic_mult(id) / n.demand_mult
		effect = "Backfires: his price goes up" if arg["fit"] < Negotiation.BACKFIRE_FIT else "Cuts his ask by about %.1f%%" % (cut * 100.0)
	var txt := UiKit.rich("[color=%s]%s evidence[/color]  -  [color=%s]%s[/color]  -  [color=white]%s[/color]\n[color=#8b97ab]%s[/color]" % [
		UiKit.hex(el[1]), el[0], UiKit.hex(fl[1]), fl[0], effect,
		UiKit.esc(arg["evidence_text"]) + ("   (used: %s)" % n.used[id] if arg["used"] else "")], 14)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(txt)
	return p


func _neg_tactics(box: VBoxContainer, n: Negotiation, rebuild: Callable) -> void:
	var rows := [
		["Ask what it'll take", n.can_ask(), "-%d patience. His agent names a range around his floor (vaguer from savvy players) and the term he values most." % roundi(Negotiation.ASK_COST),
			func(): return n.ask(_neg_years)],
		["Smooth it over", n.can_smooth(), "-%d patience, once. Rebuilds trust and undoes one misstep. Only after a backfire or insult, or with trust under %d." % [roundi(Negotiation.SMOOTH_COST), roundi(Negotiation.SMOOTH_TRUST_BELOW)],
			func(): return n.smooth_over()],
		["Sleep on it", n.can_sleep(), ("Free, once. He takes a week: talks resume after the next match with +%d patience, but his ask drifts %d%% of the way back to where it opened." if n.extension
			else "Free, once. +%d patience, but his ask drifts %d%% of the way back to where it opened.") % [roundi(Negotiation.SLEEP_PATIENCE), roundi(Negotiation.SLEEP_DRIFT * 100)],
			func(): return n.sleep_on_it()],
	]
	for t in rows:
		var act: Callable = t[3]
		var r := _row(14)
		var b := UiKit.button(t[0], func():
			var res: Dictionary = act.call()
			hub.app.toast(res["text"])
			rebuild.call(), 18)
		b.custom_minimum_size.x = 230
		b.disabled = not t[1]
		r.add_child(b)
		var l := UiKit.label(t[2], 14, UiKit.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		box.add_child(r)


## Term toggle button for the negotiation room: "[x] Name" in a bigger face.
func _neg_toggle(text: String, on: bool, cb: Callable) -> Button:
	var b := UiKit.button(("[x] " if on else "[  ] ") + text, cb, 18)
	b.custom_minimum_size.x = 0
	if on:
		UiKit.style_primary(b)
	return b


func _term_toggle(text: String, on: bool, cb: Callable) -> Button:
	var b := UiKit.button(("[x] " if on else "[  ] ") + text, cb, 15)
	b.custom_minimum_size.x = 220
	if on:
		UiKit.style_primary(b)
	return b


## Free-agent offer: the signing-bonus stepper with what it's worth to him and what the club fund can pay.
func _bonus_row(season: Season, user: Team, bonus: int, max_b: int, pending: int, per_year: int, set_bonus: Callable, step: int) -> Control:
	var row := _row(12)
	var l := UiKit.label("BONUS", 15, UiKit.MUTED)
	l.custom_minimum_size.x = 90
	row.add_child(l)
	var avail := maxi(0, roundi(season.revenue.cash_of(user)) - pending)
	var top := mini(max_b, avail)
	row.add_child(UiKit.button("  -  ", func(): set_bonus.call(maxi(0, bonus - step)), 18))
	var bv := UiKit.label(Contracts.money(bonus), 24, Color.WHITE)
	bv.custom_minimum_size.x = 170
	bv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(bv)
	row.add_child(UiKit.button("  +  ", func(): set_bonus.call(mini(maxi(top, 0), bonus + step)), 18))
	var note := UiKit.label("+%s / yr to him  -  max %s  -  fund %s" % [
		Contracts.money(per_year), Contracts.money(max_b), Contracts.money(roundi(season.revenue.cash_of(user)))], 14, UiKit.MUTED)
	note.tooltip_text = "Paid from the club fund when he signs, off the cap. Max is the yearly salary.%s" % (
		" %s is promised in other offers." % Contracts.money(pending) if pending > 0 else "")
	note.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(note)
	return row


func _promise_toggle(on: bool, cb: Callable) -> Button:
	var b := UiKit.button("[x] Starter promise" if on else "[  ] Starter promise", cb, 15)
	if on:
		UiKit.style_primary(b)
	return b


var retire_scope_team := true


func retirements() -> Control:
	var s := _season()
	var user := s.user_team()
	var v := _vbox(12)
	var toggle := _row(8)
	for opt in [[true, "Your Team"], [false, "League"]]:
		var mine: bool = opt[0]
		var b := UiKit.button(opt[1], func():
			retire_scope_team = mine
			hub.replace("Retirements", retirements), 15)
		if mine == retire_scope_team:
			UiKit.style_primary(b)
		toggle.add_child(b)
	v.add_child(toggle)
	var list: Array = s.retirements.filter(func(r): return not retire_scope_team or r["team"] == user)
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("No retirements yet. They happen after the Final."))
		return v
	var years: Array = []
	for r in list:
		if not years.has(r["year"]):
			years.append(r["year"])
	years.sort()
	years.reverse()
	for y in years:
		var of_year: Array = list.filter(func(r): return r["year"] == y)
		of_year.sort_custom(func(a, b): return a["ovr"] > b["ovr"])
		v.add_child(_section("%d  -  %d retirement%s" % [y, of_year.size(), "" if of_year.size() == 1 else "s"]))
		var rows: Array = []
		var targets: Array = []
		for r in of_year:
			var so: Soldier = r["soldier"]
			rows.append([so.full_name(), r["team"].abbrev if r["team"] != null else "FA", r["age"], Scheme.ROLE_NAMES[r["role"]], r["ovr"],
				r["reason"], r["matches"], r["kills"], ", ".join(r["awards"]) if not r["awards"].is_empty() else "-"])
			targets.append(so)
		v.add_child(_soldier_table(["SOLDIER", "TEAM", "AGE", "POS", "OVR", "REASON", "GP", "K", "HONOURS"], rows, [210, 60, 50, 100, 50, 90, 50, 60, 300], targets))
	return v


## Free-agent signings from one round of offers (FA day or in-season week).
func signings(label: String, signed: Array) -> Control:
	var s := _season()
	var v := _vbox(12)
	v.add_child(UiKit.label("%d signing%s on %s." % [signed.size(), "" if signed.size() == 1 else "s", label], 20, Color.WHITE))
	if not signed.is_empty():
		v.add_child(_signings_table(signed))
	var user := s.user_team()
	var pending := s.fa.offers_by(user)
	if not pending.is_empty():
		v.add_child(UiKit.label("Still pending: %s" % ", ".join(PackedStringArray(pending.map(func(o): return o["soldier"].full_name()))), 15, UiKit.INFO))
	var nav := _row()
	if s.camp_open():
		nav.add_child(UiKit.button("Training Camp  >>", hub.open_camp))
	nav.add_child(UiKit.button("Free Agents", hub.open_free_agents))
	nav.add_child(UiKit.button("Contracts & Payroll", hub.open_contracts))
	v.add_child(nav)
	return v


func _signings_table(signed: Array) -> Control:
	var rows: Array = []
	var targets: Array = []
	for e in signed:
		var so: Soldier = e["soldier"]
		rows.append([e["team"].abbrev, so.full_name(), so.age, Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.best_ovr(),
			"%s x %d" % [Contracts.money(e["salary"]), e["years"]]])
		targets.append(so)
	return _soldier_table(["TEAM", "SOLDIER", "AGE", "POS", "OVR", "DEAL"], rows, [70, 220, 50, 100, 50, 160], targets)


# --- data helpers --------------------------------------------------------------------

## Per-soldier totals for the current season: Array of dicts
## {soldier, team, matches, kills, deaths, assists, damage, shots, hits, headshots, mvps}.
func season_totals() -> Array:
	return SeasonReview.totals(_season())


func _soldier(id: int) -> Soldier:
	for t in _season().league.teams:
		for s in t.roster:
			if s.id == id:
				return s
	return null


## A soldier by id wherever he is: a roster, the free-agent pool or the retired list (null if none).
func _soldier_any(id: int) -> Soldier:
	if id <= 0:
		return null
	var s := _soldier(id)
	if s != null:
		return s
	for f in _season().league.free_agents:
		if f.id == id:
			return f
	for r in _season().retirements:
		if r["soldier"].id == id:
			return r["soldier"]
	return null


func _team_of(s: Soldier) -> Team:
	return _season().league.team_of(s)


func _grade(s: Soldier) -> String:
	return s.potential_text()


# --- trades -------------------------------------------------------------------------

var _trade_partner: Team
var _trade_give: Array = []
var _trade_get: Array = []
var _trade_counter: Dictionary = {}
var _trade_msg := ""
var _trade_msg_color := UiKit.MUTED


func _ai_teams() -> Array:
	var user := _season().user_team()
	return _season().league.teams.filter(func(t: Team): return t != user)


## Opens the trade builder with `partner` (keeps the current one when null) and optionally
## drops an asset onto either side.
func open_trade(partner: Team = null, get_asset: Dictionary = {}, give_asset: Dictionary = {}) -> void:
	var user := _season().user_team()
	if partner == null or partner == user:
		partner = _trade_partner if _trade_partner != null and _trade_partner != user else _ai_teams()[0]
	if partner != _trade_partner:
		_trade_get = []
	_trade_partner = partner
	if not get_asset.is_empty() and not Trades.contains(_trade_get, get_asset) and _trade_get.size() < Trades.MAX_ASSETS:
		_trade_get.append(get_asset)
	if not give_asset.is_empty() and not Trades.contains(_trade_give, give_asset) and _trade_give.size() < Trades.MAX_ASSETS:
		_trade_give.append(give_asset)
	_trade_counter = {}
	_trade_msg = ""
	hub.open("Trade Center", trade_center)


func _trade_rebuild() -> void:
	hub.replace("Trade Center", trade_center)


func _owns(team: Team, a: Dictionary) -> bool:
	var tr := _season().trades
	if Trades.is_pick(a):
		return tr.owner_of(a) == team and not tr.pick_used(_season(), a)
	return team.has_player(a["soldier"]) and Trades.tradeable(a["soldier"])


func trade_center() -> Control:
	var s := _season()
	var tr := s.trades
	var user := s.user_team()
	if _trade_partner == null or _trade_partner == user:
		_trade_partner = _ai_teams()[0]
	var ai := _trade_partner
	_trade_give = _trade_give.filter(func(a): return _owns(user, a))
	_trade_get = _trade_get.filter(func(a): return _owns(ai, a))
	var v := _vbox(6)
	var top := _row(10)
	top.add_child(UiKit.label("PARTNER", 15, UiKit.MUTED))
	top.add_child(UiKit.button("  <  ", func(): _cycle_partner(-1), 18))
	top.add_child(_partner_box(ai))
	top.add_child(UiKit.button("  >  ", func(): _cycle_partner(1), 18))
	var m := tr.mode(s, ai)
	var mcol: String = {Trades.CONTENDER: "#22c55e", Trades.BALANCED: "#e5e7eb", Trades.REBUILDING: "#38bdf8"}[m]
	var info := UiKit.rich("[color=%s]%s[/color]   -   OVR [color=white]%d[/color]   -   %s   -   cap space [color=white]%s[/color]" % [
		mcol, Trades.MODE_NAMES[m].to_upper(), ai.team_ovr(), s.record_text(ai), Contracts.money(Contracts.cap_space(ai, s.cap_year()))], 16)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(info)
	var pips := ""
	for i in Trades.PATIENCE:
		pips += "[color=%s]●[/color]" % ("#f59e0b" if i < tr.patience_of(ai) else "#334155")
	var pat := UiKit.rich("PATIENCE  [font_size=22]%s[/font_size]" % pips, 15)
	pat.custom_minimum_size.x = 190
	pat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(pat)
	v.add_child(top)
	var open := tr.window_open(s)
	var win := UiKit.rich("TRADE WINDOW  [color=%s]%s[/color]   -   max %d assets a side" % [
		"#22c55e" if open else "#ef4444", tr.window_text(s), Trades.MAX_ASSETS], 15)
	win.tooltip_text = "A team ending over the cap takes back at most %d%% of the salary it sends out; nobody may cross the apron." % roundi(Trades.SALARY_MATCH * 100.0)
	win.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(win)
	var sides := _row(16)
	sides.add_child(_trade_side("YOU GIVE", user, _trade_give))
	sides.add_child(_trade_side("YOU GET", ai, _trade_get))
	v.add_child(sides)
	var both_empty := _trade_give.is_empty() and _trade_get.is_empty()
	var it := tr.interest(s, ai, _trade_give, _trade_get) if not _trade_get.is_empty() else 0.0
	var irow := _row(14)
	irow.add_child(UiKit.label("INTEREST", 15, UiKit.MUTED))
	irow.add_child(_interest_bar(it))
	var q := UiKit.rich("[i]\"%s\"[/i]   [color=#8b97ab]- %s front office[/color]" % [UiKit.esc(tr.quote(s, ai, _trade_give, _trade_get)), UiKit.esc(ai.name)], 17)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	irow.add_child(q)
	v.add_child(irow)
	if not _trade_give.is_empty() and not _trade_get.is_empty():
		v.add_child(UiKit.rich("[color=#8b97ab]MARKET VALUE FOR YOU[/color]   %s" % _fairness_text(tr.fair_ratio(s, _trade_get, _trade_give)), 15))
		v.add_child(UiKit.rich("[color=#8b97ab]YOUR LINEUP[/color]   %s" % _lineup_text(tr.lineup_change(user, _trade_give, _trade_get), tr.useful_ratio(s, user, _trade_get, _trade_give)), 15))
		if tr.sidegrade(user, _trade_give, _trade_get):
			v.add_child(UiKit.label("Heads up: an incoming player would bench a starter without a clearly better outlook over the next 3 seasons (older or lower potential).", 15, UiKit.BAD))
	var err := "" if both_empty else tr.validate(s, user, _trade_give, ai, _trade_get)
	v.add_child(UiKit.rich(_trade_after_text(user, _trade_give, _trade_get) + "\n" + _trade_after_text(ai, _trade_get, _trade_give), 15))
	if err != "":
		v.add_child(UiKit.label(err, 15, UiKit.BAD))
	var actions := _row(10)
	var propose := UiKit.action_button("Propose Trade", func():
		var r := tr.propose(s, ai, _trade_give, _trade_get)
		_trade_counter = {}
		match r["result"]:
			"accepted":
				hub.app.toast(r["text"])
				_trade_msg = "Trade complete. Welcome to the new guys."
				_trade_msg_color = UiKit.GOOD
				_trade_give = []
				_trade_get = []
			"counter":
				_trade_counter = r
				_trade_msg = r["text"]
				_trade_msg_color = UiKit.ACCENT
			_:
				_trade_msg = r["text"]
				_trade_msg_color = UiKit.BAD
		_trade_rebuild(), 18)
	propose.disabled = err != "" or _trade_get.is_empty() or not open
	UiKit.dock_footer(v, UiKit.nav_footer(propose))   # forward action: pinned bottom-right
	var wwit := UiKit.button("What would it take?", func():
		var g := tr.what_would_it_take(s, ai, _trade_give, _trade_get)
		_trade_counter = {}
		if g.is_empty():
			_trade_msg = "%s: \"Nothing you could add gets this done.\"" % ai.abbrev
			_trade_msg_color = UiKit.BAD
		else:
			_trade_give = g
			_trade_msg = "%s would do it for this package." % ai.abbrev
			_trade_msg_color = UiKit.INFO
		_trade_rebuild(), 16)
	wwit.disabled = _trade_get.is_empty() or not open
	actions.add_child(wwit)
	actions.add_child(UiKit.button("Clear", func():
		_trade_give = []
		_trade_get = []
		_trade_counter = {}
		_trade_msg = ""
		_trade_rebuild(), 16))
	actions.add_child(UiKit.button("Offers (%d)" % tr.offers.size(), func(): hub.open("Trade Offers", trade_offers), 16))
	actions.add_child(UiKit.button("Trade Block", func(): hub.open("Trade Block", trade_block), 16))
	actions.add_child(UiKit.button("Trade Log", func(): hub.open("Trade Log", trade_log), 16))
	v.add_child(actions)
	if _trade_msg != "":
		v.add_child(UiKit.label(_trade_msg, 17, _trade_msg_color))
	if not _trade_counter.is_empty():
		v.add_child(_counter_panel(ai))
	var lists := _row(16)
	lists.add_child(_asset_list("YOUR ROSTER & PICKS", user, true))
	lists.add_child(_asset_list("%s ROSTER & PICKS" % ai.name.to_upper(), ai, false))
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size = Vector2(0, 300)
	lsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lists.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(lists)
	v.add_child(lsc)
	return v


func _cycle_partner(dir: int) -> void:
	var teams := _ai_teams()
	var i := teams.find(_trade_partner)
	_trade_partner = teams[(i + dir + teams.size()) % teams.size()]
	_trade_get = []
	_trade_counter = {}
	_trade_msg = ""
	_trade_rebuild()


func _trade_after_text(t: Team, out_assets: Array, in_assets: Array) -> String:
	var s := _season()
	var players_in := in_assets.filter(func(a): return not Trades.is_pick(a))
	var players_out := out_assets.filter(func(a): return not Trades.is_pick(a))
	var sal := 0
	for a in players_in:
		sal += a["soldier"].contract.salary
	for a in players_out:
		sal -= a["soldier"].contract.salary
	var space := Contracts.cap_space(t, s.cap_year()) - sal
	var up := func(a): return not s.league.team_of(a["soldier"]).green_team.has(a["soldier"])
	var roster := t.roster_count() + players_in.filter(up).size() - players_out.filter(up).size()
	var note := ""
	if roster > Team.ROSTER_SIZE:
		note = "  [color=#ef4444](%s)[/color]" % ("must cut %d before the next match" % (roster - Team.ROSTER_SIZE) if t.user_controlled else "will shop or cut %d" % (roster - Team.ROSTER_SIZE))
	var m := Trades.salary_match(s, t, out_assets, in_assets)
	var match_text := ""
	if not out_assets.is_empty() or not in_assets.is_empty():
		match_text = "  -  salary out [color=white]%s[/color] / in [color=%s]%s[/color]" % [Contracts.money(m["out"]), "white" if m["ok"] else "#ef4444", Contracts.money(m["in"])]
		if m["max_in"] >= 0:
			match_text += " [color=%s](max %s)[/color]" % ["#8b97ab" if m["ok"] else "#ef4444", Contracts.money(m["max_in"])]
	return "[color=#8b97ab]%s AFTER[/color]  cap space [color=%s]%s[/color]%s  -  roster [color=%s]%d[/color]/%d%s" % [
		t.abbrev, "#22c55e" if space >= 0 else ("#f59e0b" if Contracts.SALARY_CAP - space <= Contracts.TAX_LINE else "#ef4444"), Contracts.money(space), match_text, "#ef4444" if roster > Team.ROSTER_SIZE else "white", roster, Team.ROSTER_SIZE, note]


## Fixed-width partner name (logo + full name) so paging teams never moves the arrows;
## long names step the font down to fit.
func _partner_box(t: Team) -> Control:
	const W := 340
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(W, 44)
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.clip_contents = true
	box.add_child(UiKit.team_logo(t, 40))
	var font := ThemeDB.fallback_font
	var fs := 20
	while fs > 13 and font.get_string_size(t.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > W - 52:
		fs -= 1
	var l := UiKit.label(t.name, fs, Color.WHITE)
	l.custom_minimum_size.x = W - 48
	l.clip_text = true
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_FILL
	box.add_child(l)
	return box


func _interest_bar(it: float) -> Control:
	const BAR_MAX := 1.25
	const BAR_W := 360.0
	var bar := ProgressBar.new()
	bar.max_value = BAR_MAX
	bar.step = 0.0
	bar.value = clampf(it, 0.0, BAR_MAX)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(BAR_W, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.LINE, 4))
	var col := UiKit.GOOD if it >= 1.0 else (UiKit.ACCENT if it >= Trades.COUNTER_FLOOR else UiKit.BAD)
	var fill := UiKit.flat(col, 4)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	bar.add_theme_stylebox_override("fill", fill)
	var tick := ColorRect.new()
	tick.color = Color(1, 1, 1, 0.85)
	tick.position = Vector2(BAR_W / BAR_MAX - 1.0, -3)
	tick.size = Vector2(2, 24)
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(tick)
	return bar


## One side of the deal: the chosen assets (click to remove).
func _trade_side(title: String, team: Team, list: Array) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.y = 96
	var v := _vbox(4)
	p.add_child(v)
	var head := _row(8)
	head.add_child(UiKit.label("%s  (%d/%d)" % [title, list.size(), Trades.MAX_ASSETS], 16, UiKit.ACCENT))
	head.add_child(UiKit.team_chip(team, 13))
	v.add_child(head)
	for a in list:
		var asset: Dictionary = a
		var row := _row(10)
		if not Trades.is_pick(asset):
			row.add_child(Portrait.new(asset["soldier"], 34, team.color, team))
		var txt := _asset_line(asset)
		var b := UiKit.button("✕  " + txt, func():
			_trade_give = Trades.without(_trade_give, asset)
			_trade_get = Trades.without(_trade_get, asset)
			_trade_counter = {}
			_trade_rebuild(), 15)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
		v.add_child(row)
	return p


func _asset_line(a: Dictionary) -> String:
	var s := _season()
	if Trades.is_pick(a):
		return s.trades.pick_text(s, a)
	var so: Soldier = a["soldier"]
	return "%s  -  %s  -  %d OVR  -  age %d  -  %s x %d" % [so.display_name(), Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.best_ovr(), so.age,
		Contracts.money(so.contract.salary), so.contract.years]


## A team's roster and picks; clicking toggles an asset on that side of the deal.
func _asset_list(title: String, team: Team, mine: bool) -> Control:
	var s := _season()
	var tr := s.trades
	var v := _vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_section(title))
	var hdr := _row(PCOL_SEP)
	for c in [["", 24], ["SOLDIER", 200], ["POS", 70], ["AGE", 40], ["POT", 58], ["OVR", 46], ["CONTRACT", 110], ["ROLE", 90]]:
		var l := UiKit.label(c[0], 13, UiKit.MUTED)
		l.custom_minimum_size.x = c[1]
		hdr.add_child(l)
	v.add_child(hdr)
	var chosen := _trade_give if mine else _trade_get
	var roster: Array = team.org()
	roster.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	for so: Soldier in roster:
		var asset := Trades.player_asset(so)
		var ok := Trades.tradeable(so)
		var picked := Trades.contains(chosen, asset)
		var hb := _row(PCOL_SEP)
		var star := UiKit.label("★" if tr.on_block(s, team, so) else "", 16, UiKit.ACCENT)
		star.custom_minimum_size.x = 24
		hb.add_child(star)
		hb.add_child(_two_lines(so.display_name(), Color.WHITE if ok else UiKit.MUTED, "TRADE REQUESTED" if so.trade_request else (
			"LOCKED %d WK" % so.contract.trade_lock if so.contract != null and so.contract.trade_lock > 0 else ""), 200, 15))
		hb.add_child(_big_cell(Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], UiKit.TEXT, 70, 14))
		hb.add_child(_big_cell(str(so.age), UiKit.TEXT, 40, 15))
		hb.add_child(_pot_cell(so, 58, 18, 8.0))
		hb.add_child(_big_cell(str(so.best_ovr()), UiKit.ovr_color(so.best_ovr()), 46, 20))
		hb.add_child(_two_lines(Contracts.money(so.contract.salary) if so.contract != null else "-", Color.WHITE,
			("%d yr%s" % [so.contract.years, "" if so.contract.years == 1 else "s"]) if ok else "EXPIRING", 110, 15))
		var slot := team.slot_of(so)
		var slot_text := "Green Team" if team.green_team.has(so) else (team.scheme.label_for_slot(slot) if slot != &"" else "Bench")
		hb.add_child(_two_lines(slot_text, Color.WHITE if slot != &"" else UiKit.MUTED, _status_text(so), 90, 14))
		var row := _row(6)
		var btn := _click_wrap(hb, func(): _toggle_asset(asset, mine), 46)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.disabled = not ok
		if picked:
			btn.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.65), 6, 2, UiKit.ACCENT))
		row.add_child(btn)
		row.add_child(UiKit.button("Card", func(): open_player(so), 13))
		v.add_child(row)
	var picks := tr.picks_of(s, team)
	if not picks.is_empty():
		v.add_child(_section("DRAFT PICKS"))
	for a in picks:
		var asset: Dictionary = a
		var picked := Trades.contains(chosen, asset)
		var hb := _row(PCOL_SEP)
		var sp := Control.new()
		sp.custom_minimum_size.x = 24
		hb.add_child(sp)
		var via := "" if asset["orig"] == team else "   via %s" % asset["orig"].abbrev
		hb.add_child(_two_lines(tr.pick_text(s, asset, false) + via, Color.WHITE, tr.pick_text(s, asset).get_slice("  -  ", 1), 420, 15))
		var btn := _click_wrap(hb, func(): _toggle_asset(asset, mine), 42)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if picked:
			btn.add_theme_stylebox_override("normal", UiKit.flat(UiKit.ACCENT.darkened(0.65), 6, 2, UiKit.ACCENT))
		v.add_child(btn)
	return v


func _toggle_asset(a: Dictionary, mine: bool) -> void:
	var list := _trade_give if mine else _trade_get
	if Trades.contains(list, a):
		list = Trades.without(list, a)
	elif list.size() >= Trades.MAX_ASSETS:
		hub.app.toast("At most %d assets per side." % Trades.MAX_ASSETS)
		return
	else:
		list = list + [a]
	if mine:
		_trade_give = list
	else:
		_trade_get = list
	_trade_counter = {}
	_trade_msg = ""
	_trade_rebuild()


func _counter_panel(ai: Team) -> Control:
	var s := _season()
	var c := _trade_counter
	var p := UiKit.panel(UiKit.PANEL_HI, 10)
	var v := _vbox(8)
	p.add_child(v)
	v.add_child(UiKit.label("COUNTER-OFFER FROM %s" % ai.name.to_upper(), 17, UiKit.ACCENT))
	v.add_child(UiKit.rich("[color=#8b97ab]YOU GIVE[/color]  %s" % UiKit.esc(", ".join(PackedStringArray(c["give"].map(func(a): return Trades.asset_text(s, a))))), 16))
	v.add_child(UiKit.rich("[color=#8b97ab]YOU GET[/color]   %s" % UiKit.esc(", ".join(PackedStringArray(c["get"].map(func(a): return Trades.asset_text(s, a))))), 16))
	var h := _row(10)
	h.add_child(UiKit.action_button("Accept Counter", func():
		var err := s.trades.validate(s, s.user_team(), c["give"], ai, c["get"])
		if err != "":
			hub.app.toast(err)
			return
		s.trades.execute(s, s.user_team(), c["give"], ai, c["get"])
		hub.app.toast("Trade complete with %s." % ai.name)
		hub.app.stamp("Trade complete", ai.name)
		_trade_give = []
		_trade_get = []
		_trade_counter = {}
		_trade_msg = "Trade complete. Welcome to the new guys."
		_trade_msg_color = UiKit.GOOD
		_trade_rebuild(), 16))
	h.add_child(UiKit.button("Load into builder", func():
		_trade_give = c["give"]
		_trade_get = c["get"]
		_trade_counter = {}
		_trade_rebuild(), 15))
	h.add_child(UiKit.button("Decline", func():
		_trade_counter = {}
		_trade_msg = ""
		_trade_rebuild(), 15))
	v.add_child(h)
	return p


## The Personnel pane's Trades view: a card into the manual Trade Center builder, incoming offers,
## then the trade block (your blocked players + links to the league block and your block editor).
## Offer/block actions refresh it via hub.replace("Trade Offers"/"Trade Block").
func trade_hub() -> Control:
	var s := _season()
	var tr := s.trades
	var v := _vbox(14)
	v.add_child(UiKit.rich("[color=#8b97ab]TRADE WINDOW[/color]   [color=%s]%s[/color]" % [
		"#22c55e" if tr.window_open(s) else "#ef4444", tr.window_text(s)], 17))
	var card: Button = hub._stat_card("Trade Center", str(s.league.teams.size() - 1), "TRADE PARTNERS",
		"", Color("#f97316"),
		func(): hub.open("Trade Center", trade_center), "OPEN" if tr.window_open(s) else "")
	card.name = "TradeCenterCard"
	v.add_child(card)
	v.add_child(_section("Trade offers  (%d)" % tr.offers.size()))
	v.add_child(trade_offers())
	v.add_child(_section("Trade block"))
	v.add_child(_my_block_summary())
	return v


## Two buttons into the block pages, then a compact list of your players on the block.
func _my_block_summary() -> Control:
	var s := _season()
	var tr := s.trades
	var user := s.user_team()
	var v := _vbox(8)
	var h := _row(10)
	var league_btn := UiKit.button("League trade block  (%d)" % _league_block().size(), func(): hub.open("League Trade Block", league_block), 16)
	league_btn.name = "LeagueBlockButton"
	h.add_child(league_btn)
	var add_btn := UiKit.button("Add players to your block", func(): hub.open("Trade Block", trade_block), 16)
	add_btn.name = "EditBlockButton"
	h.add_child(add_btn)
	v.add_child(h)
	var mine: Array = user.roster.filter(func(x: Soldier): return tr.block.has(x.id))
	for so: Soldier in mine:
		var p := so
		var row := _row(10)
		row.name = "MyBlockRow"
		var info := UiKit.button("★ %s   ·   %s  ·  age %d  ·  OVR %d" % [so.display_name(),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age, so.best_ovr()], func(): open_player(p), 16)
		info.alignment = HORIZONTAL_ALIGNMENT_LEFT
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		row.add_child(UiKit.button("Shop him", func(): open_trade(null, {}, Trades.player_asset(p)), 15))
		row.add_child(UiKit.button("Remove", func():
			tr.block.erase(p.id)
			hub.replace("Trade Block", trade_block), 15))
		v.add_child(row)
	return v


## AI players currently on the block league-wide: [[team, soldier], ...] best first.
func _league_block() -> Array:
	var s := _season()
	var out: Array = []
	for t: Team in s.league.teams:
		if t.user_controlled:
			continue
		for so: Soldier in t.roster:
			if s.trades.on_block(s, t, so):
				out.append([t, so])
	out.sort_custom(func(a, b): return a[1].best_ovr() > b[1].best_ovr())
	return out


## Players other teams are shopping. Click for the card; "Shop him" opens the Trade Center with him asked for.
func league_block() -> Control:
	var v := _vbox(8)
	var list := _league_block()
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("No other team is shopping anyone right now."))
	for e in list:
		var t: Team = e[0]
		var p: Soldier = e[1]
		var row := _row(10)
		row.name = "LeagueBlockRow"
		var info := Button.new()
		UiKit.style_button(info, UiKit.PANEL, UiKit.ACCENT, 4)
		info.custom_minimum_size.y = 64
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.pressed.connect(func(): open_player(p))
		var hb := _row(14)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 14
		hb.offset_right = -14
		info.add_child(hb)
		var por := Portrait.new(p, 48, t.color, t)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var sub := "%s  ·  age %d" % [Scheme.ROLE_NAMES[Scheme.best_role(p.stats)], p.age]
		if p.trade_request:
			sub += "  ·  [TRADE REQUESTED]"
		hb.add_child(_two_lines(p.display_name(), Color.WHITE, sub, 300, 17))
		var chip := UiKit.team_chip(t, 15)
		chip.custom_minimum_size.x = 240
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(chip)
		var ol := _big_cell(str(p.best_ovr()), UiKit.ovr_color(p.best_ovr()), 64, 30)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(_pot_cell(p, 64, 26))
		hb.add_child(_contract_pips(p, 150))
		row.add_child(info)
		var shop := UiKit.button("Shop him", func(): open_trade(t, Trades.player_asset(p)), 15)
		shop.custom_minimum_size = Vector2(120, 64)
		shop.disabled = not Trades.tradeable(p)
		row.add_child(shop)
		v.add_child(row)
	return v

## "Fair (0.97x market value)" coloured by how even a deal is for the user (r = value they get / give).
func _fairness_text(r: float) -> String:
	var col := "#22c55e" if r >= Trades.FAIR_LOW and r <= Trades.FAIR_HIGH else ("#f59e0b" if r >= Trades.FAIR_LOW * 0.75 and r <= Trades.FAIR_HIGH * 1.2 else "#ef4444")
	return "[color=%s]%s[/color]  [color=#8b97ab](you get %.2fx the market value you give)[/color]" % [col, Trades.fairness_label(r), r]


## "Your lineup: weaker (-1.1 avg)" plus how much of the incoming value would actually play.
## `delta` is the change in the user's average lineup rating, `useful` usable value / market value given.
func _lineup_text(delta: float, useful: float) -> String:
	var word := "unchanged"
	var col := "#8b97ab"
	if delta <= -0.05:
		word = "weaker (%.1f avg rating)" % delta
		col = "#ef4444" if delta <= -0.4 else "#f59e0b"
	elif delta >= 0.05:
		word = "stronger (+%.1f avg rating)" % delta
		col = "#22c55e"
	var use_col := "#22c55e" if useful >= Trades.FAIR_LOW else ("#f59e0b" if useful >= Trades.FAIR_LOW * 0.75 else "#ef4444")
	return "[color=%s]%s[/color]  [color=#8b97ab](usable value [/color][color=%s]%.2fx[/color][color=#8b97ab] of what you give)[/color]" % [col, word, use_col, useful]


func trade_offers() -> Control:
	var s := _season()
	var tr := s.trades
	var v := _vbox(12)
	if tr.offers.is_empty():
		v.add_child(FrontEnd.empty_note("No offers right now. Put players on the trade block to draw interest."))
	for o in tr.offers.duplicate():
		var offer: Dictionary = o
		var team: Team = offer["team"]
		var p := UiKit.panel(UiKit.PANEL, 10)
		var ph := _row(16)
		p.add_child(ph)
		var pv := _vbox(8)
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ph.add_child(pv)
		pv.add_child(UiKit.team_chip(team, 16))
		pv.add_child(UiKit.rich("[color=#8b97ab]THEY OFFER[/color]   [color=white]%s[/color]" % UiKit.esc(", ".join(PackedStringArray(offer["give"].map(func(a): return Trades.asset_text(s, a))))), 17))
		pv.add_child(UiKit.rich("[color=#8b97ab]FOR YOUR[/color]     [color=white]%s[/color]" % UiKit.esc(", ".join(PackedStringArray(offer["get"].map(func(a): return Trades.asset_text(s, a))))), 17))
		if String(offer.get("reason", "")) != "":
			pv.add_child(UiKit.rich("[color=#8b97ab]WHY[/color]  [i]%s[/i]" % UiKit.esc(String(offer["reason"])), 15))
		pv.add_child(UiKit.rich("[color=#8b97ab]VALUE[/color]  %s" % _fairness_text(tr.fair_ratio(s, offer["give"], offer["get"])), 15))
		var me := s.user_team()
		pv.add_child(UiKit.rich("[color=#8b97ab]LINEUP[/color]  %s" % _lineup_text(tr.lineup_change(me, offer["get"], offer["give"]), tr.useful_ratio(s, me, offer["give"], offer["get"])), 15))
		var h := _row(10)
		h.add_child(UiKit.action_button("Accept", func():
			var err := tr.accept_offer(s, offer)
			hub.app.toast(err if err != "" else "Trade complete with %s." % team.name)
			if err == "":
				hub.app.stamp("Trade complete", team.name)
			hub.replace("Trade Offers", trade_offers), 16))
		h.add_child(UiKit.button("Counter in builder", func():
			_trade_partner = team
			_trade_give = offer["get"].duplicate()
			_trade_get = offer["give"].duplicate()
			_trade_counter = {}
			_trade_msg = ""
			hub.open("Trade Center", trade_center), 15))
		h.add_child(UiKit.button("Decline", func():
			tr.offers.erase(offer)
			hub.replace("Trade Offers", trade_offers), 15))
		h.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ph.add_child(h)
		v.add_child(p)
	return v


func trade_block() -> Control:
	var s := _season()
	var tr := s.trades
	var user := s.user_team()
	var v := _vbox(8)
	var roster: Array = user.org()
	roster.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var head := _row(8)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 14 + 48 + 8 + 230
	head.add_child(spacer)
	for c in [["OVR", 64], ["POT", 64]]:
		head.add_child(_col_head(c[0], c[1]))
	for g in Stats.GROUP_ORDER:
		head.add_child(_col_head(Stats.GROUP_LABELS[g].to_upper(), 92))
	head.add_child(_col_head("CONTRACT", 150))
	head.add_child(_col_head("MORALE", 70))
	v.add_child(head)
	for so: Soldier in roster:
		var p := so
		var on := tr.block.has(so.id)
		var row := _row(10)
		var info := Button.new()
		UiKit.style_button(info, UiKit.ACCENT.darkened(0.6) if on else UiKit.PANEL, UiKit.ACCENT, 4)
		info.custom_minimum_size.y = 64
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.pressed.connect(func(): open_player(p))
		var hb := _row(8)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 14
		hb.offset_right = -14
		info.add_child(hb)
		info.custom_minimum_size.x = 14 + 48 + 8 + 230 + 8 + 64 + 8 + 64 + 8 + 92 * Stats.GROUP_ORDER.size() + 8 * Stats.GROUP_ORDER.size() + 150 + 8 + 70 + 14
		var por := Portrait.new(so, 48, user.color, user)
		por.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(por)
		var sub := "%s  ·  age %d" % [Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], so.age]
		if so.trade_request:
			sub += "  ·  [TRADE REQUESTED]"
		var nm := _two_lines(("★ " if on else "") + so.display_name(), Color.WHITE, sub, 230, 17)
		if so.trade_request:
			nm.get_child(1).add_theme_color_override("font_color", UiKit.ACCENT.lightened(0.2))
		hb.add_child(nm)
		var ovr := so.best_ovr()
		var ol := _big_cell(str(ovr), UiKit.ovr_color(ovr), 64, 30)
		ol.add_theme_font_override("font", UiKit.font_heavy)
		hb.add_child(ol)
		hb.add_child(_pot_cell(so, 64, 26))
		for g in Stats.GROUP_ORDER:
			hb.add_child(_rating_cell(so.group_rating(g), 92))
		hb.add_child(_contract_pips(so, 150))
		hb.add_child(_big_cell("%d" % roundi(so.morale), UiKit.ovr_color(roundi(so.morale)), 70, 20))
		row.add_child(info)
		var toggle := func():
			if tr.block.has(p.id):
				tr.block.erase(p.id)
			else:
				tr.block[p.id] = true
			hub.replace("Trade Block", trade_block)
		var b := UiKit.action_button("★ On the block", toggle, 15) if on else UiKit.button("Add to block", toggle, 15)
		b.custom_minimum_size = Vector2(140, 64)
		b.disabled = not Trades.tradeable(so)
		if not Trades.tradeable(so):
			b.text = "Expiring"
		row.add_child(b)
		var shop := UiKit.button("Shop him", func(): open_trade(null, {}, Trades.player_asset(p)), 15)
		shop.custom_minimum_size = Vector2(120, 64)
		row.add_child(shop)
		v.add_child(row)
	return v


func _col_head(text: String, width: int) -> Label:
	var l := UiKit.label(text, 12, UiKit.MUTED)
	l.custom_minimum_size.x = width
	l.clip_text = true
	return l


## Salary over one pip per year left (lit in the trim colour; amber when expiring).
func _contract_pips(s: Soldier, width: int) -> Control:
	var v := _vbox(5)
	v.custom_minimum_size.x = width
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := s.contract
	if c == null:
		v.add_child(UiKit.label("-", 16, UiKit.MUTED))
		return v
	v.add_child(UiKit.label(Contracts.money(c.salary), 17, Color.WHITE))
	var pips := _row(4)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lit_c := UiKit.GOLD if c.is_expiring() else UiKit.TRIM
	for i in 5:
		var r := ColorRect.new()
		r.color = lit_c if i < c.years else UiKit.LINE
		r.custom_minimum_size = Vector2(18, 5)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(r)
	var yl := UiKit.label("EXP" if c.is_expiring() else "%dY" % c.years, 11, lit_c)
	pips.add_child(yl)
	v.add_child(pips)
	return v


func trade_log() -> Control:
	var s := _season()
	var v := _vbox(10)
	var hist: Array = s.trades.history
	if hist.is_empty():
		v.add_child(FrontEnd.empty_note("No trades yet."))
	for i in range(hist.size() - 1, -1, -1):
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.rich(trade_headline(hist[i]), 16))
		v.add_child(p)
	var cuts: Array = s.trades.moves.filter(func(m): return m["kind"] == &"cut")
	if not cuts.is_empty():
		v.add_child(_section("ROSTER CUTS"))
		for i in range(cuts.size() - 1, -1, -1):
			var m: Dictionary = cuts[i]
			var so: Soldier = m["soldier"]
			v.add_child(UiKit.rich("[color=#ef4444]CUT[/color]  [color=#8b97ab]%d %s[/color]   [color=white]%s[/color] released %s (%d OVR, age %d)%s." % [
				m["year"], m["when"], UiKit.esc(m["team"].name), UiKit.esc(so.display_name()), so.best_ovr(), so.age,
				" - " + UiKit.esc(m["reason"]) if m.has("reason") else ""], 15))
	return v


# --- Weekly News --------------------------------------------------------------------

const NEWS_MAIN_W := 820
const NEWS_SIDE_W := 360
const NEWS_INK := Color("#e8e4da")
const NEWS_RULE := Color(1, 1, 1, 0.12)


## Serif article text (Lora): body paragraphs, the dek and the pull quote.
func _serif(text: String, size := 19, color := NEWS_INK, italic := false) -> RichTextLabel:
	UiKit.install_fonts()
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_override("normal_font", UiKit.font_serif_italic if italic else UiKit.font_serif)
	r.add_theme_font_override("italics_font", UiKit.font_serif_italic)
	r.add_theme_font_override("bold_font", UiKit.font_serif_bold)
	for k in ["normal_font_size", "italics_font_size", "bold_font_size"]:
		r.add_theme_font_size_override(k, size)
	r.add_theme_color_override("default_color", color)
	r.add_theme_constant_override("line_separation", int(size * 0.45))
	r.text = text
	return r


func _news_rule(color := NEWS_RULE, height := 1) -> ColorRect:
	var c := ColorRect.new()
	c.color = color
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func _grade_color(g: String) -> Color:
	match g.left(1):
		"A":
			return UiKit.GOOD
		"B":
			return UiKit.INFO
		"C":
			return UiKit.GOLD
		"D", "F":
			return UiKit.BAD
	return UiKit.MUTED


## One Weekly News issue laid out like a sports site's feature page: the paper's masthead, the
## kicker, headline, dek and byline, the story in a serif column with the pull quote set in after
## the second paragraph, a box-score/standings sidebar, the league roundup and issue navigation.
func news_article(i: int) -> Control:
	var nr := _season().newsroom
	var a := nr.issue(i)
	var outer := _row(0)
	outer.alignment = BoxContainer.ALIGNMENT_CENTER
	var v := _vbox(14)
	v.name = "NewsArticle"
	v.custom_minimum_size.x = NEWS_MAIN_W + NEWS_SIDE_W + 40
	outer.add_child(v)
	if a.is_empty():
		v.add_child(FrontEnd.empty_note("No issues yet. The first one comes out after your first week."))
		return outer
	# Masthead.
	var mast := _row(14)
	var paper := UiKit.display(String(a["paper"]).to_upper(), 34, Color.WHITE, true)
	mast.add_child(paper)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mast.add_child(sp)
	var stamp := UiKit.label("%d  -  %s  -  Issue %d" % [int(a["year"]), String(a["when"]), int(a["n"])], 15, UiKit.MUTED)
	stamp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mast.add_child(stamp)
	v.add_child(mast)
	v.add_child(_news_rule(UiKit.ACCENT, 3))
	# Head.
	var kicker := _row(14)
	kicker.add_child(UiKit.display(String(a["section"]), 18, UiKit.ACCENT))
	for tag in a.get("tags", []):
		var chip := UiKit.panel(Color(0.96, 0.62, 0.04, 0.18), 4)
		chip.add_child(UiKit.label(String(tag).to_upper(), 13, Color("#f59e0b")))
		kicker.add_child(chip)
	v.add_child(kicker)
	var head := UiKit.display(String(a["headline"]), 54, Color.WHITE, true)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.custom_minimum_size.x = NEWS_MAIN_W + NEWS_SIDE_W
	v.add_child(head)
	if String(a["dek"]) != "":
		v.add_child(_serif(UiKit.esc(String(a["dek"])), 22, Color("#b8bfcc"), true))
	var by := _row(14)
	var byline := UiKit.rich("By [color=white]%s[/color]  [color=#8b97ab]|  %s staff writer[/color]" % [UiKit.esc(String(a["writer"])), UiKit.esc(String(a["paper"]))], 16)
	byline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	byline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	by.add_child(byline)
	if String(a["grade"]) != "":
		var gp := UiKit.panel(_grade_color(String(a["grade"])).darkened(0.55), 4)
		gp.add_child(UiKit.display("GRADE  %s" % a["grade"], 18, Color.WHITE))
		by.add_child(gp)
	v.add_child(by)
	v.add_child(_news_rule())
	# Story and sidebar.
	var cols := _row(40)
	var main := _vbox(18)
	main.custom_minimum_size.x = NEWS_MAIN_W
	var body: Array = a["body"]
	var pq: Dictionary = a["pull_quote"]
	for p in body.size():
		var text := _news_link_names(_news_kicker(UiKit.esc(String(body[p]))), a.get("links", []))
		if p == 0:
			text = "[b]%s[/b]  -  %s" % [UiKit.esc(String(a["dateline"])), text]
		var para := _serif(text)
		if text.contains("[url="):
			para.mouse_filter = Control.MOUSE_FILTER_PASS
			para.meta_clicked.connect(func(meta): _news_open_soldier(int(str(meta))))
		main.add_child(para)
		if p == mini(1, body.size() - 1) and not pq.is_empty():
			main.add_child(_news_pull_quote(pq))
	var roundup: Array = a["roundup"]
	if not roundup.is_empty():
		main.add_child(_news_rule())
		main.add_child(UiKit.display("AROUND THE LEAGUE", 22, Color.WHITE))
		for r in roundup:
			main.add_child(_serif("[b]%s.[/b] %s" % [UiKit.esc(String(r["head"])), UiKit.esc(String(r["text"]))], 17, Color("#cfd5df")))
	cols.add_child(main)
	var side := _vbox(16)
	side.custom_minimum_size.x = NEWS_SIDE_W
	for box in a["sidebar"]:
		side.add_child(_news_box(box))
	cols.add_child(side)
	v.add_child(cols)
	v.add_child(_news_rule())
	v.add_child(_news_nav(i))
	return outer


## Bolds a leading "NEXT UP:"-style label of a notebook note.
func _news_kicker(text: String) -> String:
	var re := RegEx.create_from_string("^([A-Z][A-Z ]{2,22}):")
	var m := re.search(text)
	if m == null:
		return text
	return "[b][color=#f59e0b]%s[/color][/b]:%s" % [m.get_string(1), text.substr(m.get_end())]


## Wraps the names an issue used in [url] tags (the id as the link) so a click opens that soldier. Full names
## and last names are matched together, longest first; a last name shared by two soldiers is left alone.
func _news_link_names(text: String, links: Array) -> String:
	var ids := {}
	var lasts := {}
	for l: Dictionary in links:
		lasts[l["last"]] = int(lasts.get(l["last"], 0)) + 1
	for l: Dictionary in links:
		ids[UiKit.esc(String(l["name"]))] = int(l["id"])
		if int(lasts[l["last"]]) == 1:
			ids[UiKit.esc(String(l["last"]))] = int(l["id"])
	if ids.is_empty():
		return text
	var names: Array = ids.keys()
	names.sort_custom(func(a, b): return String(a).length() > String(b).length())
	var parts: Array = []
	for n in names:
		var s := String(n)
		for ch in ["\\", ".", "^", "$", "*", "+", "?", "(", ")", "[", "]", "{", "}", "|"]:
			s = s.replace(ch, "\\" + ch)
		parts.append(s)
	var re := RegEx.create_from_string("(?<![\\w\\[=])(" + "|".join(parts) + ")(?![\\w])")
	var found := re.search_all(text)
	for i in range(found.size() - 1, -1, -1):
		var m := found[i]
		text = text.substr(0, m.get_start()) + "[url=%d]%s[/url]" % [ids[m.get_string()], m.get_string()] + text.substr(m.get_end())
	return text


## Opens the page of a soldier named in an issue (anyone still on a roster or in free agency).
func _news_open_soldier(id: int) -> void:
	var league := _season().league
	for t in league.teams:
		for so in t.roster:
			if so.id == id:
				open_player(so)
				return
	for so in league.free_agents:
		if so.id == id:
			open_player(so)
			return


func _news_pull_quote(pq: Dictionary) -> Control:
	var row := _row(18)
	var bar := ColorRect.new()
	bar.color = UiKit.ACCENT
	bar.custom_minimum_size = Vector2(5, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var q := _vbox(8)
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	q.add_child(_serif("\u201c%s\u201d" % UiKit.esc(String(pq["text"])), 27, Color.WHITE, true))
	q.add_child(UiKit.display(String(pq["who"]).to_upper(), 17, UiKit.ACCENT))
	row.add_child(q)
	var m := MarginContainer.new()
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	m.add_child(row)
	return m


## A sidebar box: title strip and label / value rows. "*" marks the user's club in a table.
func _news_box(box: Dictionary) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.04), 6)
	var v := _vbox(6)
	v.add_child(UiKit.display(String(box["title"]).to_upper(), 17, UiKit.ACCENT))
	v.add_child(_news_rule())
	for r in box["rows"]:
		var row := _row(10)
		var lab := String(r[0])
		var ours := lab.ends_with("*")
		var color := Color.WHITE if ours else NEWS_INK
		var l := UiKit.label(lab.trim_suffix("*").strip_edges(), 15, color)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(l)
		var val := UiKit.label(String(r[1]).strip_edges(), 15, UiKit.ACCENT if ours else UiKit.MUTED)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val)
		v.add_child(row)
	p.add_child(v)
	return p


## Older / All issues / Newer. Paging replaces the page so Back still returns to where he came from.
func _news_nav(i: int) -> Control:
	var nr := _season().newsroom
	var row := _row(12)
	var go := func(j: int) -> void:
		nr.mark_read(j)
		hub.replace("Weekly News", func(): return news_article(j))
	var older := UiKit.button("<  Older", go.bind(i - 1), 16)
	older.disabled = i <= 0
	row.add_child(older)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	row.add_child(UiKit.button("All Issues", func(): hub.open("News Archive", news_archive), 16))
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	var newer := UiKit.button("Newer  >", go.bind(i + 1), 16)
	newer.disabled = i >= nr.count() - 1
	row.add_child(newer)
	return row






## Every issue, newest first, grouped by season. Unread issues carry a NEW tag.
func news_archive() -> Control:
	var nr := _season().newsroom
	var v := _vbox(8)
	if nr.count() == 0:
		v.add_child(FrontEnd.empty_note("No issues yet. The first one comes out after your first week."))
		return v
	var year := -1
	for i in range(nr.count() - 1, -1, -1):
		var a := nr.issue(i)
		if int(a["year"]) != year:
			year = int(a["year"])
			v.add_child(_section("%d  -  %s" % [year, String(a["paper"])]))
		var tag := "" if nr.is_read(i) else "[color=#38bdf8]NEW[/color]  "
		var grade := ("   [color=%s]%s[/color]" % [UiKit.hex(_grade_color(String(a["grade"]))), a["grade"]]) if String(a["grade"]) != "" else ""
		var idx := i
		var b := UiKit.button("", func(): hub.open_news(idx), 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 52
		var r := UiKit.rich("%s[color=#8b97ab]%s[/color]   [color=white]%s[/color]%s" % [tag, UiKit.esc(String(a["when"])), UiKit.esc(String(a["headline"])), grade], 17)
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.offset_left = 14
		r.offset_top = 14
		r.autowrap_mode = TextServer.AUTOWRAP_OFF
		b.add_child(r)
		v.add_child(b)
	return v


var _recap_step := ""
const RECAP_ROWS := 12


## Offseason recap: what happened in one finished step (re-signing, the draft, each free-agency
## day, the final preseason signings). A button row switches step; the default is the latest.
func offseason_recap(step := "") -> Control:
	var s := _season()
	var steps := s.news.digest_steps(s)
	var v := _vbox(12)
	if steps.is_empty():
		v.add_child(FrontEnd.empty_note("Nothing to recap yet. Recaps appear after each offseason step."))
		return v
	if not steps.has(step):
		step = _recap_step if steps.has(_recap_step) else steps[-1]
	_recap_step = step
	var tabs := _row(8)
	for st in steps:
		var pick: String = st
		tabs.add_child(_seg(pick, pick == step, func(): hub.replace("Offseason Recap", func(): return offseason_recap(pick)), 15))
	v.add_child(tabs)
	var d := s.news.digest(s, step)
	v.add_child(UiKit.label("%d %s  -  %s" % [d["year"], step, s.news.digest_summary(s, step)], 16, UiKit.MUTED))
	var stories: Array = d["stories"]
	# Soldiers a story is already about; their rows are left out of the lists below.
	var told := {}
	if not stories.is_empty():
		v.add_child(_section("STORIES"))
		for n in stories:
			v.add_child(_wire_panel(n))
			if int(n["soldier_id"]) > 0:
				told[int(n["soldier_id"])] = true
	var picks: Array = (d["picks"] as Array).slice(0, s.league.teams.size())
	if not picks.is_empty():
		v.add_child(_section("FIRST ROUND"))
		for p: Prospect in picks:
			v.add_child(_recap_row("[color=#8b97ab]#%d[/color]  %s[color=white]%s[/color] (%d OVR, age %d)  to %s" % [
				p.pick_number, UiKit.logo_bb(p.drafted_by, 22), UiKit.esc(p.soldier.display_name()), p.soldier.best_ovr(), p.soldier.age,
				UiKit.esc(p.drafted_by.name)], p.soldier))
		v.add_child(UiKit.button("Full draft recap", hub.open_draft_recap, 15))
	var resigned: Array = d["resigned"]
	_recap_section(v, "RE-SIGNED", resigned, func(r: Dictionary) -> Control:
		var so: Soldier = r["soldier"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR)  re-signed with %s  -  %s x %d yr" % [UiKit.logo_bb(r["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), UiKit.esc(r["team"].name), Contracts.money(r["salary"]), r["years"]], so), told, "ALSO RE-SIGNED")
	_recap_section(v, "RETIRED", d["retired"], func(r: Dictionary) -> Control:
		var so: Soldier = r["soldier"]
		var t: Team = r["team"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR, age %d)  retires  -  %s" % [UiKit.logo_bb(t, 22) if t != null else "",
			UiKit.esc(so.display_name()), r["ovr"], r["age"], UiKit.esc(t.name) if t != null else "free agent"], so), told, "ALSO RETIRED")
	_recap_section(v, "HIT THE MARKET", d["market"], func(m: Dictionary) -> Control:
		var so: Soldier = m["soldier"]
		return _recap_row("%s[color=white]%s[/color] (%d OVR, age %d)  left %s" % [UiKit.logo_bb(m["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), so.age, UiKit.esc(m["team"].name)], so), told, "ALSO ON THE MARKET")
	_recap_section(v, "SIGNINGS", d["signings"], func(e: Dictionary) -> Control:
		var so: Soldier = e["soldier"]
		var from := s.league.team_by_abbrev(so.former_team)
		var you := "[color=#14b8a6]YOUR TEAM[/color]  " if e["user"] else ""
		return _recap_row("%s%s[color=white]%s[/color] (%d OVR)  to %s%s  -  %s x %d yr" % [you, UiKit.logo_bb(e["team"], 22),
			UiKit.esc(so.display_name()), so.best_ovr(), UiKit.esc(e["team"].name),
			(" (from %s)" % from.abbrev) if from != null and from != e["team"] else "", Contracts.money(e["salary"]), e["years"]], so), told, "OTHER SIGNINGS")
	_recap_section(v, "CUTS", d["cuts"], func(m: Dictionary) -> Control:
		var so: Soldier = m["soldier"]
		return _recap_row("[color=#ef4444]CUT[/color]  %s[color=white]%s[/color] released %s (%d OVR, age %d)" % [UiKit.logo_bb(m["team"], 22),
			UiKit.esc(m["team"].name), UiKit.esc(so.display_name()), so.best_ovr(), so.age], so), told, "OTHER CUTS")
	var trades: Array = d["trades"]
	if not trades.is_empty():
		v.add_child(_section("TRADES"))
		for e in trades:
			var tp := UiKit.panel(UiKit.PANEL, 8)
			tp.add_child(UiKit.rich(trade_headline(e), 16))
			v.add_child(tp)
	if v.get_child_count() <= 3 and stories.is_empty():
		v.add_child(UiKit.label("A quiet step: nothing worth reporting.", 17, UiKit.MUTED))
	return v


## A titled list of recap rows (first RECAP_ROWS, then a count); `row` builds one entry's control.
## Entries about a soldier in `told` (he already has a story above) are left out, and the list
## is then titled `rest_title`. Rows for the user's own team always stay.
func _recap_section(v: VBoxContainer, title: String, list: Array, row: Callable, told := {}, rest_title := "") -> void:
	var rest := list.filter(func(e: Dictionary):
		var t: Team = e.get("team")
		return not told.has(e["soldier"].id) or (t != null and t.user_controlled))
	if rest.size() < list.size() and rest_title != "":
		title = rest_title
	list = rest
	if list.is_empty():
		return
	v.add_child(_section(title))
	for i in mini(list.size(), RECAP_ROWS):
		v.add_child(row.call(list[i]))
	if list.size() > RECAP_ROWS:
		v.add_child(UiKit.label("... and %d more" % (list.size() - RECAP_ROWS), 14, UiKit.MUTED))


## One clickable recap line that opens the soldier's page.
func _recap_row(bb: String, s: Soldier) -> Control:
	var r := UiKit.rich(bb, 16)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	return _click_wrap(r, func(): open_player(s), 36)


## BBCode news line for one trade log entry, with player reactions.
func trade_headline(e: Dictionary) -> String:
	var a: Team = e["a"]
	var b: Team = e["b"]
	var t := "[color=#f97316]TRADE[/color]  [color=#8b97ab]%d %s[/color]   [color=white]%s[/color] send %s to [color=white]%s[/color] for %s." % [
		e["year"], e["when"], UiKit.esc(a.name), UiKit.esc(_join_or_nothing(e["a_gave"])), UiKit.esc(b.name), UiKit.esc(_join_or_nothing(e["b_gave"]))]
	for r in e["reactions"]:
		var so: Soldier = r["soldier"]
		match r["mood"]:
			"upset":
				t += "\n   [color=#ef4444]%s is upset to leave %s.[/color]" % [UiKit.esc(so.display_name()), r["from"].abbrev]
			"relieved":
				t += "\n   [color=#22c55e]%s got the fresh start he asked for.[/color]" % UiKit.esc(so.display_name())
			"thrilled":
				t += "\n   [color=#22c55e]%s is thrilled to join a stronger team.[/color]" % UiKit.esc(so.display_name())
	return t


static func _join_or_nothing(list: Array) -> String:
	return "nothing" if list.is_empty() else ", ".join(PackedStringArray(list))
