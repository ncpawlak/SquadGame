class_name MatchPages
extends RefCounted
## MatchPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

## The match's weather chip under a header line: this week's unplayed fixtures (the forecast is a
## surprise until match week) and played ones (what it was). Nothing when clear.
func _add_weather_chip(parent: Control, m: ScheduledMatch) -> void:
	if not m.is_played() and m.week != pages._season().week:
		return
	var chip := UiKit.weather_chip(m.shown_weather())
	if chip == null:
		return
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(chip)


## Pre-match screen for the user's fixture: both starting fives side by side, Watch or Sim.
func matchup(m: ScheduledMatch) -> Control:
	var s := pages._season()
	var v := pages._vbox(18)
	v.add_child(UiKit.label("%s  -  AT %s  -  BEST OF 3:  TDM  -  KING OF THE HILL  -  TDM SUDDEN DEATH" % [s.week_label(m.week).to_upper(), m.field().venue.to_upper()], 16, UiKit.MUTED))
	_add_weather_chip(v, m)
	var h := pages._row(20)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(_matchup_side(m.away, "AWAY"))
	var vs := UiKit.label("@", 54, UiKit.MUTED)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vs.custom_minimum_size.x = 90
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(vs)
	h.add_child(_matchup_side(m.home, "HOME"))
	v.add_child(h)
	var btns := pages._row(20)
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	var watch := UiKit.primary_button("WATCH", func(): pages.hub.watch_match(m), 26)
	watch.custom_minimum_size = Vector2(260, 64)
	watch.tooltip_text = "Watch the match live (3D broadcast or tactical map, see Settings)."
	if s.player_mode:
		var why: String = pages.hub.play_block_reason(m)
		var play := UiKit.primary_button("PLAY", func(): pages.hub.play_match(m), 26)
		play.name = "PlayButton"
		play.custom_minimum_size = Vector2(260, 64)
		play.disabled = why != ""
		play.tooltip_text = why if why != "" else "Play your soldier first person in the 3D match. The result counts; Esc to pause or sim the rest."
		btns.add_child(play)
	btns.add_child(watch)
	var sim := UiKit.button("SIM", pages.hub.sim_week, 26)
	UiKit.style_skewed(sim)
	sim.custom_minimum_size = Vector2(260, 64)
	sim.tooltip_text = "Simulate the match instantly and go to the week's results."
	btns.add_child(sim)
	v.add_child(btns)
	return v


func _matchup_side(t: Team, tag: String) -> Control:
	var s := pages._season()
	var p := UiKit.panel(UiKit.PANEL, 14)
	p.custom_minimum_size.x = 560
	var col := pages._vbox(8)
	p.add_child(col)
	var head := pages._row(12)
	var sw := ColorRect.new()
	sw.color = t.color
	sw.custom_minimum_size = Vector2(10, 64)
	head.add_child(sw)
	var names := pages._vbox(2)
	names.add_child(UiKit.label(tag, 13, UiKit.MUTED))
	names.add_child(UiKit.label(t.name, 28, Color.WHITE))
	names.add_child(UiKit.label("Record %s   -   OVR %d" % [s.record_text(t), t.team_ovr()], 15, UiKit.MUTED))
	head.add_child(names)
	col.add_child(head)
	for sid in t.scheme.slot_ids():
		var so: Soldier = t.lineup[sid]
		var r := pages._row(12)
		r.add_child(Portrait.new(so, 56, t.color, t))
		var nv := pages._vbox(0)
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
		col.add_child(_click_wrap(r, func(): pages.open_player(pick), 64))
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
	var s := pages._season()
	var v := pages._vbox(8)
	var meta := pages._row(14)
	meta.add_child(UiKit.label("%s  -  %s" % [s.week_label(m.week).to_upper(), "at %s (%s)" % [m.field().venue, m.home.name]], 16, UiKit.MUTED))
	v.add_child(meta)
	_add_weather_chip(v, m)
	var h := pages._row(18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var side := func(t: Team) -> Control:
		var col := pages._vbox(6)
		col.custom_minimum_size.x = 410
		var head := pages._row(12)
		head.add_child(UiKit.team_logo(t, 64))
		var hv := pages._vbox(0)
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
		col.add_child(UiKit.table(["SLOT", "STARTER", "OVR"], rows, [56, 230, 56], {}, colors, func(i: int): pages.open_player(starters[i])))
		return col
	h.add_child(side.call(m.away))
	var cmp := pages._vbox(8)
	cmp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cmp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cap := UiKit.label("%s  vs  %s  -  PER GAME (LEAGUE RANK)" % [m.away.abbrev, m.home.abbrev], 14, UiKit.MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cmp.add_child(cap)
	for row in pages.hub.compare_rows(m.away, m.home):
		cmp.add_child(pages.hub.compare_bar(row, UiKit.accent_of(m.away), UiKit.accent_of(m.home)))
	h.add_child(cmp)
	h.add_child(side.call(m.home))
	v.add_child(h)
	if not m.is_played() and m.week == s.week and m.involves(s.user_team()):
		var play := UiKit.primary_button("Play %s  >>" % s.week_label(m.week), pages.hub.advance, 22)
		UiKit.dock_footer(v, UiKit.nav_footer(play))
	return v


func recap(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := pages._vbox(8)
	var user := pages._season().user_team()
	v.add_child(match_summary(m, user if m.involves(user) else null))
	_add_weather_chip(v, m)
	for rec: Dictionary in m.records:
		v.add_child(UiKit.label(_record_banner(rec), 16, UiKit.ACCENT))
	var modes := pages._row(6)
	for o in [[false, "Summary"], [true, "Full Box Score"]]:
		var want: bool = o[0]
		var b := Button.new()
		b.text = String(o[1]).to_upper()
		b.custom_minimum_size = Vector2(0, 32)
		UiKit.style_tab(b, pages._recap_full == want, 16)
		b.pressed.connect(func():
			pages._recap_full = want
			pages.hub.refresh_current())
		modes.add_child(b)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_child(sp)
	modes.add_child(_pbp_button(m))
	v.add_child(modes)
	if not pages._recap_full:
		var panes := pages._row(16)
		panes.alignment = BoxContainer.ALIGNMENT_CENTER
		panes.add_child(_box_pane(m, m.away, "AWAY"))
		panes.add_child(_box_pane(m, m.home, "HOME"))
		v.add_child(panes)
		return v
	for t in [m.away, m.home]:
		v.add_child(pages._section("%s BOX SCORE" % t.name.to_upper()))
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
			var so := pages._soldier(sid)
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
					pages.open_player(players[i])))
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
	var b := UiKit.button("Play-by-Play  >>", func(): pages.hub.open("Play-by-Play", func(): return play_by_play(m)), 17)
	b.custom_minimum_size = Vector2(220, 36)
	return b


## Score header (series score, game-by-game strip) over the two starting fives side by side,
## away on the left and home on the right. `persp` (the user's team) adds VICTORY / DEFEAT.
func match_summary(m: ScheduledMatch, persp: Team = null) -> Control:
	var r := m.result
	var s := pages._season()
	var v := pages._vbox(8)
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
	var head := pages._row(26)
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
	var strip := pages._row(10)
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	for g in r.games:
		var winner_team: Team = r.teams[g["winner"]]
		var p := UiKit.panel(winner_team.color.darkened(0.45), 10)
		Fx.reveal(p, 0.5 + 0.18 * float(g["number"] - 1))
		var col := pages._vbox(4)
		col.add_child(UiKit.label("GAME %d  -  %s" % [g["number"], MatchEngine.mode_name(g["mode"]).to_upper()], 13, UiKit.MUTED))
		col.add_child(UiKit.label("%s %s %s" % [m.away.abbrev, MatchResult.game_score_text(g, r.teams[0] != m.away), m.home.abbrev], 22, Color.WHITE))
		var sub := "%s win  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		if g["mode"] == MatchEngine.MODE_KOTH:
			sub = "%s win  -  hold time  -  %s" % [winner_team.abbrev, MatchEngine._fmt_secs(g["duration_s"])]
		col.add_child(UiKit.label(sub, 13, Color.WHITE))
		if not g["rounds"].is_empty():
			var rounds := pages._row(4)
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
	var col := pages._vbox(0)
	col.custom_minimum_size.x = 300
	var logo := UiKit.team_logo(t, 52)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(logo)
	var won := m.winner() == t
	var n := UiKit.display(t.name.to_upper(), 24, Color.WHITE if won else Color(1, 1, 1, 0.6))
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(n)
	var rec := UiKit.label("%s   ·   %s" % [tag, pages._season().record_text(t)], 15, Color(1, 1, 1, 0.7))
	rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(rec)
	return col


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
	var col := pages._vbox(2)
	p.add_child(col)
	var head := pages._row(10)
	head.add_child(UiKit.team_logo(t, 32))
	var hv := pages._vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UiKit.display(t.name.to_upper(), 20, Color.WHITE))
	hv.add_child(UiKit.label("%s   -   %s" % [tag, "WIN" if won else "LOSS"], 13, UiKit.GOOD if won else UiKit.BAD))
	head.add_child(hv)
	var gw := UiKit.label(str(m.games_for(t)), 28, UiKit.GOOD if won else UiKit.MUTED)
	gw.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(gw)
	col.add_child(head)
	var hdr := pages._row(4)
	var pad := Control.new()
	pad.custom_minimum_size.x = 266
	hdr.add_child(pad)
	for c in FranchisePages._PANE_STATS:
		var hl := UiKit.label(c[0], 12, UiKit.MUTED)
		hl.custom_minimum_size.x = 50
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hdr.add_child(hl)
	col.add_child(hdr)
	# Every player who appeared (starters and substitutes), best impact first, in a scroll list of their own.
	var rows_box := pages._vbox(2)
	var scroll := ScrollContainer.new()
	scroll.name = "PlayersScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(float(pages.box_rows(r, ti).size()), float(FranchisePages.BOX_VISIBLE_ROWS)) * 44.0
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows_box)
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	for pu: Dictionary in pages.box_rows(r, ti):
		var sid: int = pu["id"]
		var line: Dictionary = pu["line"]
		var so := pages._soldier(sid)
		var row := pages._row(4)
		if so != null:
			row.add_child(Portrait.new(so, 34, t.color, t))
		else:
			var gap := Control.new()
			gap.custom_minimum_size.x = 34
			row.add_child(gap)
		var nv := pages._vbox(0)
		nv.custom_minimum_size.x = 224
		nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var nl := UiKit.label(so.tag() if so else "?", 17, UiKit.ACCENT if sid == r.mvp_id else Color.WHITE)
		nl.clip_text = true
		nv.add_child(nl)
		nv.add_child(UiKit.label("%s%s%s" % [line["slot"], "   -   SUB" if not pu["starter"] else "", "   -   MVP" if sid == r.mvp_id else ""], 12, UiKit.ACCENT if sid == r.mvp_id else UiKit.MUTED))
		row.add_child(nv)
		for c in FranchisePages._PANE_STATS:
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
			rows_box.add_child(_click_wrap(row, func(): pages.open_player(pick), 42))
		else:
			rows_box.add_child(row)
	return p


## The match event log, game by game.
func play_by_play(m: ScheduledMatch) -> Control:
	var r := m.result
	var v := pages._vbox(12)
	v.add_child(UiKit.label("%s  -  %s %d  -  %d %s" % [pages._season().week_label(m.week).to_upper(), m.away.name, m.games_for(m.away), m.games_for(m.home), m.home.name], 18, UiKit.MUTED))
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
