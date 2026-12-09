class_name LeagueViewPages
extends RefCounted
## LeagueViewPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func playoffs() -> Control:
	var s := pages._season()
	var v := pages._vbox(16)
	var first_week := s.regular_weeks + 1
	var n_div := s.divisions().size() if s.has_divisions() else 0
	if s.phase == Season.PHASE_REGULAR:
		var field := s.playoff_field()
		v.add_child(pages._section("IF THE SEASON ENDED TODAY"))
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
	v.add_child(pages._section("%d PLAYOFF BRACKET" % s.year))
	v.add_child(bracket_view(false))
	return v


## The bracket with logos: projected from today's standings in the regular season, the real
## series once the playoffs start. compact = the Home pane version.
func bracket_view(compact: bool) -> Control:
	var s := pages._season()
	var first_week := s.regular_weeks + 1
	var projected := s.phase == Season.PHASE_REGULAR
	var seeds: Dictionary = s.playoff_seeds
	var field: Array = []
	if projected:
		field = s.playoff_field()
		seeds = {}
		for i in field.size():
			seeds[field[i]] = i + 1
	var row := pages._row(16 if compact else 28)
	for r in s.playoff_rounds():
		var w := first_week + r
		var col := pages._vbox(6)
		col.add_child(UiKit.label(s.week_label(w).to_upper(), 13, UiKit.MUTED))
		var inner := pages._vbox(10 if compact else 16)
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
	var champ := pages._vbox(6)
	champ.add_child(UiKit.label("CHAMPION", 13, UiKit.MUTED))
	var cin := pages._vbox(6)
	cin.alignment = BoxContainer.ALIGNMENT_CENTER
	cin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	champ.add_child(cin)
	var cp := UiKit.panel(UiKit.PANEL_HI, 10)
	cp.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL_HI, 10, 2, UiKit.ACCENT if s.champion else UiKit.LINE))
	cp.custom_minimum_size = Vector2(170, 150) if compact else Vector2(220, 200)
	var cv := pages._vbox(6)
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
	var s := pages._season()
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
				pages.hub.open("Match Recap", func(): return pages.recap(m))
			else:
				pages.hub.open("Match Preview", func(): return pages.preview(m)))
		box = btn
	else:
		box = UiKit.panel(UiKit.PANEL, 10)
		box.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL, 10, 1, UiKit.LINE))
	box.custom_minimum_size = size
	var v := pages._vbox(4)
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
		var h := pages._row(8)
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
	var s := pages._season()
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
	var s := pages._season()
	var v := pages._vbox()
	var list: Array = team_aggregates().values()
	var cols: Array = [["TEAM", 230, &"name"], ["DIV", 70, &"div"], ["GP", 40, &"gp"], ["W-L", 60, &"w"], ["GW-GL", 70, &"gw"], ["PF", 50, &"pf"], ["PA", 50, &"pa"],
		["K", 52, &"kills"], ["D", 52, &"deaths"], ["K/D", 50, &"kd"], ["A", 52, &"assists"], ["DMG/G", 64, &"dmg_g"], ["HIT%", 52, &"hit"],
		["HS%", 50, &"hs"], ["SAVES", 54, &"saves"], ["WIPES", 54, &"wipes"], ["HILL/G", 62, &"hill_g"], ["CAPS", 48, &"caps"], ["OVR", 44, &"ovr"]]
	var st := pages._sort_state(&"league_teams")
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
		pages.hub.open(t.name, func(): return pages.team_roster(t)))
	var old_header := table.get_child(0)
	table.remove_child(old_header)
	old_header.queue_free()
	var sort_header := pages._sort_header(&"league_teams", cols, func(): pages.hub.refresh_current())
	table.add_child(sort_header)
	table.move_child(sort_header, 0)
	v.add_child(table)
	return v


## The Teams tab: every team in one sortable table (power rank, record, rating, best player and
## the cap numbers). Clicking a row opens that team's page (team_roster), which has a Back button.
func teams() -> Control:
	var s := pages._season()
	var v := pages._vbox(12)
	v.add_child(pages._section("TEAMS  -  click a team for its roster"))
	var ranked: Array = s.league.teams.duplicate()
	ranked.sort_custom(func(a: Team, b: Team): return a.team_ovr() > b.team_ovr() if a.team_ovr() != b.team_ovr() else a.id < b.id)
	var pct := {}
	for r: StandingRow in s.standings():
		pct[r.team] = r.win_pct()
	var info := {}
	for i in ranked.size():
		var t: Team = ranked[i]
		var space := Contracts.cap_space(t, s.cap_year())
		var age := 0.0
		var best: Soldier = null
		for so in t.roster:
			age += so.age
			if best == null or so.best_ovr() > best.best_ovr():
				best = so
		var pay := Contracts.payroll(t, s.cap_year())
		info[t] = {"rank": i + 1, "space": space, "pay": pay, "age": age / maxi(1, t.roster.size()), "best": best,
			"status": "OVER APRON" if pay > Contracts.APRON else ("TAX" if pay > Contracts.TAX_LINE else ("OVER CAP" if space < 0 else ""))}
	var cols: Array = [["#", 36, &"rank"], ["TEAM", 240, &"name"], ["DIV", 70, &"div"], ["RECORD", 80, &"w"], ["OVR", 56, &"ovr"],
		["BEST PLAYER", 200, &"best"], ["OVR", 50, &"best_ovr"], ["PLAYERS", 76, &"players"], ["AVG AGE", 84, &"age"],
		["PAYROLL", 100, &"pay"], ["CAP SPACE", 100, &"space"], ["", 100]]
	var st := pages._sort_state(&"teams_all")
	var key: StringName = st[0]
	var desc: bool = st[1]
	var val := func(t: Team, k: StringName) -> Variant:
		var d: Dictionary = info[t]
		match k:
			&"rank": return d["rank"]
			&"name": return t.name
			&"div": return s.division_of(t)
			&"w": return pct.get(t, 0.0)
			&"ovr": return t.team_ovr()
			&"best": return "" if d["best"] == null else (d["best"] as Soldier).full_name()
			&"best_ovr": return 0 if d["best"] == null else (d["best"] as Soldier).best_ovr()
			&"players": return t.roster.size()
			&"age": return d["age"]
			&"pay": return d["pay"]
			&"space": return d["space"]
		return 0
	var list: Array = ranked.duplicate()
	list.sort_custom(func(a: Team, b: Team):
		var va: Variant = val.call(a, key)
		var vb: Variant = val.call(b, key)
		if va == vb:
			return int(info[a]["rank"]) < int(info[b]["rank"])
		return va > vb if desc else va < vb)
	var rows: Array = []
	var hl := {}
	var colors := {}
	for i in list.size():
		var t: Team = list[i]
		var d: Dictionary = info[t]
		var best: Soldier = d["best"]
		rows.append([d["rank"], t.name, s.division_of(t), s.record_text(t), t.team_ovr(), "-" if best == null else best.full_name(),
			0 if best == null else best.best_ovr(), t.roster.size(), "%.1f" % d["age"], Contracts.money(d["pay"]), Contracts.money(d["space"]), d["status"]])
		colors[i] = {4: UiKit.ovr_color(t.team_ovr()), 10: UiKit.GOOD if d["space"] >= 0 else UiKit.MUTED,
			11: UiKit.BAD if d["pay"] > Contracts.TAX_LINE else UiKit.MUTED}
		if t.user_controlled:
			hl[i] = UiKit.MINE
	var headers: Array = []
	var widths: Array = []
	for c in cols:
		headers.append(c[0])
		widths.append(c[1])
	var table := UiKit.table(headers, rows, widths, hl, colors, func(i: int):
		var t: Team = list[i]
		pages.hub.open(t.name, func(): return pages.team_roster(t)))
	var old_header := table.get_child(0)
	table.remove_child(old_header)
	old_header.queue_free()
	var sort_header := pages._sort_header(&"teams_all", cols, func(): pages.hub.refresh_current())
	table.add_child(sort_header)
	table.move_child(sort_header, 0)
	v.add_child(table)
	return v


func news() -> Control:
	var v := pages._vbox(10)
	var items := headlines(40)
	if not pages._season().news.digest_steps(pages._season()).is_empty():
		var recaps := UiKit.button("OFFSEASON RECAPS", func(): pages.hub.open_offseason_recap(), 16)
		UiKit.style_primary(recaps)
		recaps.custom_minimum_size = Vector2(240, 40)
		v.add_child(recaps)
	var wire: Array = pages._season().news.latest(15)
	if not wire.is_empty():
		v.add_child(pages._section("LEAGUE WIRE"))
		for n in wire:
			v.add_child(_wire_panel(n))
		v.add_child(pages._section("RESULTS"))
	var d := pages._season().draft
	if not d.news.is_empty():
		v.add_child(pages._section("PROSPECT WATCH  -  %d draft class" % d.year))
		var recent: Array = d.news.slice(maxi(0, d.news.size() - 6))
		recent.reverse()
		for n in recent:
			v.add_child(pages._story_panel(n, true))
		v.add_child(pages._section("RESULTS"))
	var th: Array = pages._season().trades.history
	if not th.is_empty():
		v.add_child(pages._section("TRADES"))
		for i in range(th.size() - 1, maxi(-1, th.size() - 9), -1):
			var tp := UiKit.panel(UiKit.PANEL, 8)
			tp.add_child(UiKit.rich(pages.trade_headline(th[i]), 17))
			v.add_child(tp)
		v.add_child(pages._section("RESULTS"))
	var rel := _relations_news()
	if not rel.is_empty():
		v.add_child(pages._section("PLAYER RELATIONS"))
		for h in rel:
			var rp := UiKit.panel(UiKit.PANEL, 8)
			rp.add_child(UiKit.rich(h, 17))
			v.add_child(rp)
		v.add_child(pages._section("RESULTS"))
	if items.is_empty():
		v.add_child(FrontEnd.empty_note("No news yet. Play some matches."))
	for h in items:
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.rich(h, 17))
		v.add_child(p)
	return v


## Save (saving = true) or load page: the autosave plus the manual slots.
func save_load(saving: bool) -> Control:
	var v := pages._vbox(12)
	v.add_child(pages._section("SAVE FRANCHISE" if saving else "LOAD FRANCHISE"))
	for slot in range(SaveSystem.AUTO_SLOT if not saving else 1, SaveSystem.SLOTS + 1):
		v.add_child(pages.save_slot_tile(slot, saving, pages.hub.app, func(): pages.hub.replace(pages.hub.page_stack[-1]["title"], func(): return save_load(saving))))
	return v


## One league-wire story (LeagueNews item).
## One league-wire story. With `link`, clicking it opens the page of the soldier it is about.
func _wire_panel(n: Dictionary, link := true) -> Control:
	var p := UiKit.panel(UiKit.PANEL, 8)
	var accent := UiKit.ACCENT
	var h := pages._row(12)
	p.add_child(h)
	for ab in n.get("teams", []):
		var t: Team = pages._season().league.team_by_abbrev(ab)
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
	var who := pages._soldier_any(int(n.get("soldier_id", 0))) if link else null
	if who != null:
		pages._ignore_mouse(h)
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		p.mouse_entered.connect(func(): p.modulate = Color(1.12, 1.12, 1.12))
		p.mouse_exited.connect(func(): p.modulate = Color.WHITE)
		p.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				pages.open_player(who))
	return p


## Starter promises judged and talks that broke down, newest season first (BBCode).
func _relations_news() -> Array[String]:
	var s := pages._season()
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
	var s := pages._season()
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
			var mvp := pages._soldier(m.result.mvp_id)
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
	var r := pages._row(18)
	var face := Portrait.new(so, 72, team.color, team)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(face)
	var col := pages._vbox(4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(UiKit.label("PLAYER OF THE WEEK  -  %s" % week_text.to_upper(), 14, UiKit.ACCENT))
	col.add_child(UiKit.label(so.tag(), 24, Color.WHITE))
	var line := UiKit.rich(potw_text(p), 15)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(line)
	r.add_child(col)
	pane.add_child(r)
	pages._ignore_mouse(r)
	pane.mouse_entered.connect(func(): pane.add_theme_stylebox_override("panel", hover))
	pane.mouse_exited.connect(func(): pane.add_theme_stylebox_override("panel", normal))
	pane.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			pages.open_player(so))
	return pane


func sim_options() -> Control:
	var s := pages._season()
	var v := pages._vbox(14)
	v.add_child(UiKit.label("Current: %d season, %s" % [s.year, pages.hub._phase_text()], 18, Color.WHITE))
	var b1 := UiKit.action_button("Sim to end of regular season", func():
		s.sim_to_end_of_regular_season()
		pages.hub.page_stack.clear()
		pages.hub.refresh()
		pages.hub.app.toast("Regular season complete."), 18)
	b1.disabled = s.phase != Season.PHASE_REGULAR
	b1.custom_minimum_size = Vector2(420, 52)
	b1.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b1)
	var b2 := UiKit.button("Sim to end of season (through the Final)", func():
		s.sim_to_end_of_season()
		pages.hub.page_stack.clear()
		pages.hub.refresh()
		pages.hub.app.toast("%s win the title." % (s.champion.name if s.champion else "-")), 18)
	b2.disabled = s.phase == Season.PHASE_OFFSEASON
	b2.custom_minimum_size = Vector2(420, 52)
	UiKit.style_button(b2)
	b2.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b2)
	return v


func coming_soon(title: String, bullets: Array) -> Control:
	var v := pages._vbox(12)
	v.add_child(UiKit.label("%s is laid out but not built yet." % title, 22, Color.WHITE))
	v.add_child(pages._section("PLANNED"))
	for b in bullets:
		var p := UiKit.panel(UiKit.PANEL, 8)
		p.add_child(UiKit.label("-  " + str(b), 17))
		v.add_child(p)
	return v
