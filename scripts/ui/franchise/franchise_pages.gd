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
		&"pot": return s.potential_sort_key()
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
	hub.pages_player_detail.open_player(s, tab)


func player(s: Soldier) -> Control:
	return hub.pages_player_detail.player(s)


const PLAYER_STORIES := 6


## A _fact_box holding any control (e.g. the dev insignia) instead of text.
func _fact_box_ctrl(title: String, ctrl: Control, boxed := true) -> Control:
	return hub.pages_player_detail._fact_box_ctrl(title, ctrl, boxed)


## Tier colours for ability cards: locked, bronze, silver, gold.
const ABILITY_TIER_COLORS := [Color("#6b7280"), Color("#cd7f32"), Color("#c3ccd8"), Color("#f5c542")]


var _an_season := true
var _an_phase := StatRegistry.PHASE_COMBINED


func _dna_color(v: float) -> Color:
	return hub.pages_player_detail._dna_color(v)


## A labelled bar: "LABEL  [=====-----]  detail".
func _meter(label: String, value: float, max_value: float, color: Color, detail: String, label_w := 76, font := 15) -> Control:
	return hub.pages_player_detail._meter(label, value, max_value, color, detail, label_w, font)


## Lineup: the scheme drawn as a formation (front = top, card spots from Scheme.LAYOUTS).
## Click a slot then a bench card (or another slot) to swap; or pick a bench card first, then a slot.
## The scheme list previews each formation (with its best lineup) on hover and applies it on click.
const CARD := Vector2(170, 214)
var _lineup_slot: StringName = &""
var _lineup_bench: Soldier
var _scheme_open := false


func lineup() -> Control:
	return hub.pages_lineup.lineup()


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


static func _risk_color(p: float) -> Color:
	if p < 0.02:
		return UiKit.GOOD
	if p < 0.04:
		return Color("#eab308")
	return UiKit.BAD


func _training_row(ctx: Dictionary, s: Soldier, delay: float) -> Control:
	return hub.pages_training._training_row(ctx, s, delay)


func _training_refresh_all(ctx: Dictionary, initial := false) -> void:
	hub.pages_training._training_refresh_all(ctx, initial)


## The team-wide summary tiles above the list.
func _training_summary(ctx: Dictionary) -> Control:
	return hub.pages_training._training_summary(ctx)


## The user's weekly training results: XP gained, the new XP bar and any skill points earned.
func training_results() -> Control:
	return hub.pages_training.training_results()


var _training_fx_key := ""
## Player page: the group just upgraded {sid, group, before (stat -> old rating), old_rating}; consumed by the rebuild.
var _stat_fx := {}


func injuries() -> Control:
	return hub.pages_training.injuries()


func _status_text(s: Soldier) -> String:
	return hub.pages_training._status_text(s)


static func fatigue_color(f: float) -> Color:
	if f < 50.0:
		return UiKit.GOOD
	if f < 75.0:
		return Color("#eab308")
	return UiKit.BAD


func team_stats() -> Control:
	return hub.pages_training.team_stats()


## Every soldier who has played this season, any team.
func league_stats() -> Control:
	return hub.pages_training.league_stats()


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


# --- league pages ------------------------------------------------------------------

func playoffs() -> Control:
	return hub.pages_league_view.playoffs()


## The bracket with logos: projected from today's standings in the regular season, the real
## series once the playoffs start. compact = the Home pane version.
func bracket_view(compact: bool) -> Control:
	return hub.pages_league_view.bracket_view(compact)


## Per-team season totals (regular season and playoffs): team -> {gp, w, l, kills, deaths, ...}.
func team_aggregates() -> Dictionary:
	return hub.pages_league_view.team_aggregates()


## League-wide team stats this season (regular season and playoffs), sortable.
func league_team_stats() -> Control:
	return hub.pages_league_view.league_team_stats()


func team_rankings() -> Control:
	return hub.pages_league_view.team_rankings()


func news() -> Control:
	return hub.pages_league_view.news()


## Save (saving = true) or load page: the autosave plus the manual slots.
func save_load(saving: bool) -> Control:
	return hub.pages_league_view.save_load(saving)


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
	return hub.pages_league_view._wire_panel(n, link)


## Starter promises judged and talks that broke down, newest season first (BBCode).
func _relations_news() -> Array[String]:
	return hub.pages_league_view._relations_news()


## Most recent first. Generated from match results.
func headlines(limit: int) -> Array[String]:
	return hub.pages_league_view.headlines(limit)


## Gold banner for the week's best performer; clicking opens his player card.
func _potw_banner(p: Dictionary, week_text: String) -> Control:
	return hub.pages_league_view._potw_banner(p, week_text)


func sim_options() -> Control:
	return hub.pages_league_view.sim_options()


func coming_soon(title: String, bullets: Array) -> Control:
	return hub.pages_league_view.coming_soon(title, bullets)


# --- scouting & draft --------------------------------------------------------------

const TIER_COLORS := [Color("#ef4444"), Color("#f97316"), Color("#e5e7eb"), Color("#38bdf8"), Color("#22c55e")]

## Position filter shared by the scouting list and the draft room (-1 = all).
var role_filter := -1


func _filter_row(title: String, rebuild: Callable) -> HBoxContainer:
	return hub.pages_scout_draft._filter_row(title, rebuild)


## Scouting-only filters: home region ("" = all) and favorites only.
var region_filter := ""
var favorites_only := false


const AREA_COLORS := {"A": Color("#22c55e"), "B+": Color("#38bdf8"), "B": Color("#38bdf8"), "C+": Color("#e5e7eb"), "C": Color("#e5e7eb"),
	"D": Color("#f97316"), "F": Color("#ef4444")}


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


const TIER_WORDS := ["Poor", "Below avg", "Average", "Good", "Elite"]


func _two_lines(top: String, top_color: Color, bottom: String, width: int, top_size := 16, bottom_color := UiKit.MUTED, stretch := 0.0) -> Control:
	return hub.pages_scout_draft._two_lines(top, top_color, bottom, width, top_size, bottom_color, stretch)


var _scout_help_open := false


func _scout_help() -> Control:
	return hub.pages_scout_draft._scout_help()


func scouting() -> Control:
	return hub.pages_scout_draft.scouting()


## The scouting report on one prospect: who he is, a tier bar per stat group and the notes each scout point earned.
func prospect(p: Prospect) -> Control:
	return hub.pages_scout_draft.prospect(p)


const NOTE_COLORS := {2: Color("#22c55e"), 1: Color("#38bdf8"), 0: Color("#8b97ab"), -1: Color("#f97316"), -2: Color("#ef4444")}
const NOTE_ICONS := {2: "▲▲", 1: "▲", 0: "•", -1: "▼", -2: "▼▼"}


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


func draft_room() -> Control:
	return hub.pages_scout_draft.draft_room()


func mock_draft() -> Control:
	return hub.pages_scout_draft.mock_draft()


## One prospect news story. With `clickable`, the panel opens the prospect.
func _story_panel(n: Dictionary, clickable: bool, compact := false) -> Control:
	return hub.pages_scout_draft._story_panel(n, clickable, compact)


const RECAP_GROUP_ABBREV := {Stats.ACCURACY: "ACC", Stats.HANDLING: "HND", Stats.PHYSICALITY: "PHY", Stats.MENTALITY: "MEN", Stats.OBJECTIVE: "OBJ", Stats.DURABILITY: "DUR"}


## Draft recap: every pick with ratings and potential revealed, plus each prospect's hidden
## archetype (phenom, blue chip, specialist) and steals/reaches versus his real value.
func draft_recap(d: Draft) -> Control:
	return hub.pages_scout_draft.draft_recap(d)


# --- training camp -----------------------------------------------------------------

## Which tab the camp page shows: &"" = automatic (the plan until it is confirmed, then the report), else &"plan"/&"report".
var _camp_tab: StringName = &""
var _camp_scroll := 0
var _camp_scroll_node: ScrollContainer = null


func _camp_refresh() -> void:
	hub.pages_camp._camp_refresh()


func _camp_text_btn(text: String, cb: Callable, size := 16) -> Button:
	return hub.pages_camp._camp_text_btn(text, cb, size)


func _camp_heading(text: String, width: int) -> Control:
	return hub.pages_camp._camp_heading(text, width)


func _camp_chip(text: String, accent := Color.WHITE) -> Control:
	return hub.pages_camp._camp_chip(text, accent)


func training_camp() -> Control:
	return hub.pages_camp.training_camp()


## "Run camp?" summary: how many players per group, the points to expect, and a sample of the plan.
func _camp_confirm_card(s: Season) -> Control:
	return hub.pages_camp._camp_confirm_card(s)


## The gold spotlight for a player whose dev stars rose (the scrimmage standout). `res` may carry "quote" and "standout".
func _camp_breakout_card(res: Dictionary, big := false) -> Control:
	return hub.pages_camp._camp_breakout_card(res, big)


## One player's camp: points, stat bars, the breakout card if he earned one, and how the points were worked out.
func camp_result(so: Soldier) -> Control:
	return hub.pages_camp.camp_result(so)


# --- offseason scrimmage ------------------------------------------------------------

## The two fives being built (soldier ids, in the order they were placed), and which camp they belong to.
var _scr_blue: Array = []
var _scr_red: Array = []
var _scr_camp_id := 0
## The empty slot picked on a team card (0 = Blue, 1 = Red, -1 = none): the next player clicked in the pool goes there.
var _scr_target := -1


func _scr_set(blue: Array, red: Array) -> void:
	hub.pages_scrimmage._scr_set(blue, red)


func _scr_balance(s: Season) -> void:
	hub.pages_scrimmage._scr_balance(s)


func _scr_header(s: Season) -> Control:
	return hub.pages_scrimmage._scr_header(s)


func _scr_tab(s: Season) -> Control:
	return hub.pages_scrimmage._scr_tab(s)


## The scrimmage's result page: score, MVP, the breakout card, XP per player with OVR/POT/dev and the Green Team bonus.
func scrimmage_result() -> Control:
	return hub.pages_scrimmage.scrimmage_result()


func _commas(n: int) -> String:
	return hub.pages_scrimmage._commas(n)


func _confirm_modal(content: Control, confirm_text: String, on_confirm: Callable) -> Control:
	return hub.pages_scrimmage._confirm_modal(content, confirm_text, on_confirm)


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
	return hub.pages_league_players.teams()


func team_roster(t: Team) -> Control:
	return hub.pages_league_players.team_roster(t)


var fa_role_filter := -1


func free_agents() -> Control:
	return hub.pages_league_players.free_agents()


## Offer builder state (salary in $K, years) for the soldier on the offer page.
var _offer_soldier: Soldier
var _offer_salary := 0
var _offer_years := 1
var _offer_promise := false
var _offer_bonus := 0


func open_offer(s: Soldier) -> void:
	hub.pages_league_players.open_offer(s)


func offer() -> Control:
	return hub.pages_league_players.offer()


var _confirm_release: Soldier


func contracts() -> Control:
	return hub.pages_league_players.contracts()


const CONTRACT_COLS := [["SOLDIER", 240, &"name"], ["AGE", 50, &"age"], ["OVR", 60, &"ovr"], ["POSITION", 110, &"role"],
	["SALARY", 100, &"salary"], ["YEARS LEFT", 100, &"years"], ["REMAINING", 110, &"total"], ["DEAD $ IF CUT", 120, &"dead"],
	["MORALE", 80, &"morale"], ["SLOT", 110, &"slot"]]


var _resign_years := {}


func resign() -> Control:
	return hub.pages_league_players.resign()


## "$4.20M x 3 + $1.00M bonus + NTC" for an agreed extension.
func _ext_text(so: Soldier) -> String:
	return hub.pages_league_players._ext_text(so)


## In-season extensions: the user's players in their last contract year, their ask and where
## talks stand.
func extensions() -> Control:
	return hub.pages_league_players.extensions()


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
	hub.pages_league_players.open_negotiation(s, years)


func negotiate() -> Control:
	return hub.pages_league_players.negotiate()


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


var retire_scope_team := true


func retirements() -> Control:
	return hub.pages_league_players.retirements()


## Free-agent signings from one round of offers (FA day or in-season week).
func signings(label: String, signed: Array) -> Control:
	return hub.pages_league_players.signings(label, signed)


func _signings_table(signed: Array) -> Control:
	return hub.pages_league_players._signings_table(signed)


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
	return hub.pages_trade._ai_teams()


## Opens the trade builder with `partner` (keeps the current one when null) and optionally
## drops an asset onto either side.
func open_trade(partner: Team = null, get_asset: Dictionary = {}, give_asset: Dictionary = {}) -> void:
	hub.pages_trade.open_trade(partner, get_asset, give_asset)


func trade_center() -> Control:
	return hub.pages_trade.trade_center()


## The Personnel pane's Trades view: a card into the manual Trade Center builder, incoming offers,
## then the trade block (your blocked players + links to the league block and your block editor).
## Offer/block actions refresh it via hub.replace("Trade Offers"/"Trade Block").
func trade_hub() -> Control:
	return hub.pages_trade.trade_hub()


## Players other teams are shopping. Click for the card; "Shop him" opens the Trade Center with him asked for.
func league_block() -> Control:
	return hub.pages_trade.league_block()


func trade_offers() -> Control:
	return hub.pages_trade.trade_offers()


func trade_block() -> Control:
	return hub.pages_trade.trade_block()


func trade_log() -> Control:
	return hub.pages_trade.trade_log()


# --- Weekly News --------------------------------------------------------------------

const NEWS_MAIN_W := 820
const NEWS_SIDE_W := 360
const NEWS_INK := Color("#e8e4da")
const NEWS_RULE := Color(1, 1, 1, 0.12)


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
	return hub.pages_news.news_article(i)


## Every issue, newest first, grouped by season. Unread issues carry a NEW tag.
func news_archive() -> Control:
	return hub.pages_news.news_archive()


var _recap_step := ""
const RECAP_ROWS := 12


## Offseason recap: what happened in one finished step (re-signing, the draft, each free-agency
## day, the final preseason signings). A button row switches step; the default is the latest.
func offseason_recap(step := "") -> Control:
	return hub.pages_news.offseason_recap(step)


## BBCode news line for one trade log entry, with player reactions.
func trade_headline(e: Dictionary) -> String:
	return hub.pages_news.trade_headline(e)


static func _join_or_nothing(list: Array) -> String:
	return "nothing" if list.is_empty() else ", ".join(PackedStringArray(list))
