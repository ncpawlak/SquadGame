class_name HubWeekCard
extends RefCounted
## HubWeekCard: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## Home's main card: a two-tone team-colour backdrop (away colours left, home right, "AWAY @ HOME"),
## the header strip, then the matchup, the final or a status panel.
func _week_card(team: Team) -> Control:
	var m := hub._shown_match(team)
	var opp: Team = m.opponent_of(team) if m != null else null
	var card := PanelContainer.new()
	card.name = "WeekCard"
	var sb := UiKit.flat(UiKit.PANEL, 2, 1, Color(1, 1, 1, 0.1))
	for side in ["left", "right", "top", "bottom"]:
		sb.set("content_margin_" + side, 0)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = hub.CARD_SIZE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	card.clip_contents = true
	var bd: UiKit.Backdrop
	if opp != null:
		bd = UiKit.backdrop(UiKit.banner_of(m.away), UiKit.banner_of(m.home), true, UiKit.ACCENT)
		bd.two_tone = true
		bd.mid = UiKit.PANEL.darkened(0.3)
	else:
		bd = UiKit.backdrop(UiKit.TEAM_DARK, UiKit.PANEL.darkened(0.3), true, UiKit.ACCENT)
	card.add_child(bd)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	card.add_child(v)
	v.add_child(_card_header(m, team))
	var body: Control
	if m != null and m.is_played():
		body = _result_body(m, team)
	elif m != null:
		body = _match_body(m, team)
	else:
		body = hub._status_body(team)
	var mc := MarginContainer.new()
	mc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mc.add_theme_constant_override("margin_left", 30)
	mc.add_theme_constant_override("margin_right", 30)
	mc.add_theme_constant_override("margin_top", 14)
	mc.add_theme_constant_override("margin_bottom", 14)
	mc.add_child(body)
	v.add_child(mc)
	UiKit.fade_in(mc, 0.08, 0.3)
	return card


## "< WEEK 3 of 12 >" (plus "Back to this week" while browsing).
func _card_header(m: ScheduledMatch, team: Team) -> Control:
	var strip := PanelContainer.new()
	var sb := UiKit.flat(Color(0, 0, 0, 0.5), 0)
	sb.border_width_bottom = 2
	sb.border_color = Color(UiKit.ACCENT, 0.7)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	strip.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.name = "WeekNav"
	row.add_theme_constant_override("separation", 10)
	strip.add_child(row)
	var w := hub._shown_week()
	var arrow := func(text: String, dir: int, nm: String, tip: String, off: bool) -> Button:
		var b := UiKit.button(text, func(): hub.browse_week(dir), 20)
		UiKit.style_skewed(b, Color(0, 0, 0, 0.45))
		b.name = nm
		b.tooltip_text = tip
		b.disabled = off
		b.custom_minimum_size = Vector2(56, 42)
		return b
	row.add_child(arrow.call("<", -1, "WeekPrev", "Previous week", w <= 1))
	var text := hub._phase_text()
	if hub.home_week != 0:
		text = ("WEEK %d of %d" % [w, hub.season.regular_weeks]) if w <= hub.season.regular_weeks else "PLAYOFFS - %s" % hub.season.week_label(w).to_upper()
	if m != null and m.is_played():
		text += "   ·   FINAL"
	var lbl := UiKit.display(text, 24, Color.WHITE if hub.home_week == 0 else UiKit.INFO)
	lbl.custom_minimum_size.x = 220
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_vertical = Control.SIZE_FILL
	row.add_child(lbl)
	row.add_child(arrow.call(">", 1, "WeekNext", "Next week", w >= hub.season.total_weeks()))
	if hub.home_week != 0:
		var back := UiKit.button("Back to %s" % ("this week" if hub._now_week() >= 1 and hub._now_week() <= hub.season.total_weeks() else "today"), func():
			hub.home_week = 0
			hub.select_tab(hub.Tab.HOME), 15)
		UiKit.style_skewed(back, Color(0, 0, 0, 0.45))
		row.add_child(back)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	return strip


## The week card's actions, under it: Match Preview / Box Score, Sim To and the Play button.
func _card_actions(m: ScheduledMatch) -> Control:
	var row := HBoxContainer.new()
	row.name = "CardActions"
	row.add_theme_constant_override("separation", 10)
	var big := func(b: Button) -> void:
		b.add_theme_font_size_override("font_size", 22)
		b.custom_minimum_size.y = 54
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	if m != null and m.is_played():
		var box := UiKit.button("Box Score", func(): hub.open("Match Recap", func(): return hub.pages.recap(m)), 22)
		box.name = "BoxScoreButton"
		UiKit.style_skewed(box, Color(0, 0, 0, 0.45))
		big.call(box)
	elif m != null:
		var pv := UiKit.button("Match Preview", func(): hub.open("Match Preview", func(): return hub.pages.preview(m)), 22)
		pv.name = "PreviewButton"
		UiKit.style_skewed(pv, Color(0, 0, 0, 0.45))
		big.call(pv)
	var st := _sim_to_button()
	if st != null:
		st.get_popup().add_theme_font_size_override("font_size", 20)
		big.call(st)
	var play := _play_button()
	big.call(play)
	play.size_flags_stretch_ratio = 2.0
	return row


## "SIM TO" drop-down (next phase milestones), or null when there is nowhere to sim to.
func _sim_to_button() -> Button:
	var targets := hub.sim_to_targets()
	if targets.is_empty():
		return null
	var mb := MenuButton.new()
	mb.name = "SimToMenu"
	mb.text = "SIM TO  \u25BE"
	mb.flat = false
	mb.custom_minimum_size = Vector2(0, 42)
	mb.add_theme_font_size_override("font_size", 18)
	mb.set_meta(&"skip_autofocus", true)
	UiKit.style_skewed(mb, Color(0, 0, 0, 0.45))
	var pop := mb.get_popup()
	pop.add_theme_font_size_override("font_size", 18)
	for i in targets.size():
		pop.add_item(targets[i][1], i)
	pop.id_pressed.connect(func(id: int): hub.sim_to(targets[id][0]))
	return mb


## The accent advance button ("PLAY WEEK 3 >>", "START 2027 SEASON >>", ...).
func _play_button() -> Button:
	var b := UiKit.primary_button(hub._advance_text(), hub.advance, 20)
	b.name = "PlayButton"
	b.custom_minimum_size = Vector2(0, 42)
	b.tooltip_text = hub._advance_blurb().replace("[color=white]", "").replace("[color=#f59e0b]", "").replace("[color=#ef4444]", "").replace("[/color]", "")
	return b


## A played week on the card: VICTORY/DEFEAT (yours), the big series score, game-by-game lines and the
## MVP. Laid out "AWAY @ HOME": away on the left, home on the right.
func _result_body(m: ScheduledMatch, team: Team) -> Control:
	var won := m.winner() == team
	var lt := m.away
	var rt := m.home
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_team_block(lt, false))
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 2)
	var res := UiKit.display("VICTORY" if won else "DEFEAT", 30, UiKit.GOOD if won else UiKit.BAD, true)
	res.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(res)
	var sc := UiKit.display("%d  -  %d" % [m.games_for(lt), m.games_for(rt)], 84, Color.WHITE, true)
	sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(sc)
	for g in m.result.games:
		var gw: Team = m.result.teams[g["winner"]]
		var gl := UiKit.rich("[center][color=#c3cad6]GAME %d  %s[/color]   [color=white]%s %s %s[/color]   [color=%s]%s[/color][/center]" % [
			g["number"], MatchEngine.MODE_SHORT[g["mode"]], lt.abbrev, MatchResult.game_score_text(g, m.result.teams[0] != lt), rt.abbrev,
			UiKit.hex(UiKit.GOOD if gw == team else UiKit.BAD), gw.abbrev], 16)
		mid.add_child(gl)
	row.add_child(mid)
	row.add_child(_team_block(rt, true))
	v.add_child(row)
	var mvp := hub.pages._soldier(m.result.mvp_id)
	if mvp != null:
		var mt := hub.pages._team_of(mvp)
		v.add_child(UiKit.rich("[color=#c3cad6]MVP[/color]   [color=#f59e0b]%s[/color]%s" % [UiKit.esc(mvp.display_name()), ("  (%s)" % mt.abbrev) if mt else ""], 17))
	return v


## Rosters can run over the limit (trades, draft picks, extra signings) or short (trades,
## expiring deals). Week 1 needs exactly ROSTER_SIZE, later matches ROSTER_MIN..ROSTER_SIZE.
## Returns {} when legal, else {title, body, cb} for an urgent to-do.
func _roster_status(team: Team) -> Dictionary:
	var n := team.roster_count()
	var before_week1 := hub.season.phase == Season.PHASE_OFFSEASON or hub.season.preseason_camp or (hub.season.phase == Season.PHASE_REGULAR and hub.season.week == 1)
	var lo := Team.ROSTER_SIZE if before_week1 else Season.ROSTER_MIN
	if n <= Team.ROSTER_SIZE and n >= lo:
		return {}
	# Early offseason: the roster is still taking shape (expiring deals leave, signings and picks arrive).
	if hub.season.phase == Season.PHASE_OFFSEASON and n < lo and hub.season.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY, Season.OFF_DRAFT]:
		return {}
	# Offseason rosters may carry up to OFFSEASON_MAX until the roster review.
	if hub.season.phase == Season.PHASE_OFFSEASON and n > Team.ROSTER_SIZE and hub.season.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY, Season.OFF_DRAFT]:
		return {}
	var when := "Week 1" if before_week1 else "your next match"
	if n > Team.ROSTER_SIZE:
		var extra := n - Team.ROSTER_SIZE
		return {"title": "Roster Cuts", "body": "[color=white]%d / %d players.[/color] Release or trade [color=#ef4444]%d[/color] before %s." % [
			n, Team.ROSTER_SIZE, extra, when], "cb": hub._todo_contracts}
	var short := lo - n
	return {"title": "Roster Spots Open", "body": "[color=white]%d / %d players.[/color] Call up or sign [color=#f59e0b]%d player%s[/color] before %s." % [
		n, Team.ROSTER_SIZE, short, "" if short == 1 else "s", when], "cb": hub.open_free_agents}


## Rivalry names, head-to-head and intensity for the badge's tooltip.
func _rivalry_tip(a: Team, b: Team) -> String:
	var lines: Array[String] = []
	lines.append_array(hub.season.rivalries.titles(a, b))
	lines.append(hub.season.ledger.series_text(a, b))
	var last := hub.season.ledger.last_meeting_text(a, b)
	if last != "":
		lines.append("Last meeting: %s" % last)
	lines.append("Intensity %d" % roundi(hub.season.rivalries.intensity(a, b)))
	return "\n".join(lines)


## This week's (or a browsed) matchup: big team blocks, and centred stat bars. Always "AWAY @ HOME":
## the away team on the left, the home team on the right.
func _match_body(m: ScheduledMatch, _team: Team) -> Control:
	var lt := m.away
	var rt := m.home
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(_team_block(lt, false))
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 7)
	var rv_flags := hub.season.rivalries.flags(lt, rt)
	if rv_flags != 0:
		# Rivalry games swap the big @ for the rivalry icons, keeping a small @ tag.
		var badge := RivalryBadge.new()
		badge.setup(rv_flags, UiKit.accent_of(lt), UiKit.accent_of(rt), _rivalry_tip(lt, rt))
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mid.add_child(badge)
		var tag := UiKit.display("@", 16, Color(1, 1, 1, 0.7), true)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mid.add_child(tag)
	else:
		var vs := UiKit.display("@", 34, Color(1, 1, 1, 0.9), true)
		vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mid.add_child(vs)
	var chip := _weather_chip(m)
	if chip != null:
		mid.add_child(chip)
	var i := 0
	for cmp in compare_rows(lt, rt):
		mid.add_child(compare_bar(cmp, UiKit.accent_of(lt), UiKit.accent_of(rt), 0.15 + 0.05 * i))
		i += 1
	row.add_child(mid)
	row.add_child(_team_block(rt, true))
	v.add_child(row)
	return v


## Weather chip for a fixture. Only this week's unplayed matches show it (the forecast stays a surprise
## until match week); a played one shows what it was in the recap instead. Null when clear.
func _weather_chip(m: ScheduledMatch) -> Control:
	if m.is_played() or m.week != hub.season.week:
		return null
	return UiKit.weather_chip(m.weather())


func _team_block(t: Team, right: bool) -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 170
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	var align := HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	var logo_row := HBoxContainer.new()
	logo_row.alignment = BoxContainer.ALIGNMENT_END if right else BoxContainer.ALIGNMENT_BEGIN
	logo_row.add_theme_constant_override("separation", 14)
	var ov := VBoxContainer.new()
	ov.alignment = BoxContainer.ALIGNMENT_CENTER
	ov.add_theme_constant_override("separation", -6)
	var o := UiKit.display("", 48, UiKit.ovr_color(t.team_ovr()), true)
	o.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Fx.count_memo(o, "ovr:%d" % t.id, t.team_ovr(), "%d", true, 1)
	ov.add_child(o)
	var cap := UiKit.display("TEAM OVR", 13, Color(1, 1, 1, 0.6))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(cap)
	if right:
		logo_row.add_child(ov)
	logo_row.add_child(UiKit.logo_disc(t, 96))
	if not right:
		logo_row.add_child(ov)
	v.add_child(logo_row)
	# Full name under the logo; wraps to a second line instead of clipping.
	var n := UiKit.display(t.name.to_upper(), 22, Color.WHITE)
	n.horizontal_alignment = align
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.custom_minimum_size.x = 170
	v.add_child(n)
	var r := UiKit.label("%s   ·   #%d" % [hub.season.record_text(t), hub._rank_of(t)], 16, Color(1, 1, 1, 0.7))
	r.horizontal_alignment = align
	v.add_child(r)
	return v


## Season team stats per game with league rank: {label, a, b, a_text, b_text, lower, a_rank,
## b_rank, n}. Rank 0 = no games yet. Before either side has played, falls back to the starters'
## group ratings (ranked across every team).
func compare_rows(a: Team, b: Team) -> Array:
	var agg: Dictionary = hub.pages.team_aggregates()
	var rows: Array = []
	if int(agg[a]["gp"]) == 0 and int(agg[b]["gp"]) == 0:
		var teams: Array = hub.season.league.teams
		for g in Stats.GROUP_ORDER:
			if g == Stats.DURABILITY:
				continue
			var gf := func(s: Soldier): return s.group_rating(g)
			var all: Array = teams.map(func(t: Team): return _avg(t, gf))
			var x := _avg(a, gf)
			var y := _avg(b, gf)
			rows.append({"label": Stats.GROUP_LABELS[g].to_upper() + " (RATING)", "a": x, "b": y,
				"a_text": str(x), "b_text": str(y), "lower": false,
				"a_rank": _rank_in(all, x, false), "b_rank": _rank_in(all, y, false), "n": teams.size()})
		return rows
	var per := func(k: String) -> Callable:
		return func(r: Dictionary) -> float: return float(r[k]) / maxi(1, int(r["gp"]))
	var defs: Array = [
		["KILLS / GAME", per.call("kills"), "%.1f", false],
		["DEATHS / GAME", per.call("deaths"), "%.1f", true],
		["ASSISTS / GAME", per.call("assists"), "%.1f", false],
		["CAPTURES / GAME", per.call("caps"), "%.1f", false],
		["HILL TIME / GAME", per.call("hill_s"), "secs", false],
		["K/D", func(r: Dictionary) -> float: return float(r["kills"]) / maxi(1, int(r["deaths"])), "%.2f", false],
		["WIN %", func(r: Dictionary) -> float: return 100.0 * float(r["w"]) / maxi(1, int(r["gp"])), "%d%%", false],
	]
	var played: Array = agg.values().filter(func(r: Dictionary): return int(r["gp"]) > 0)
	for d in defs:
		var f: Callable = d[1]
		var lower: bool = d[3]
		var vals: Array = played.map(func(r: Dictionary): return f.call(r))
		var rank_of := func(t: Team) -> int:
			var r: Dictionary = agg[t]
			return 0 if int(r["gp"]) == 0 else _rank_in(vals, f.call(r), lower)
		var fmt := func(t: Team) -> String:
			var r: Dictionary = agg[t]
			if int(r["gp"]) == 0:
				return "-"
			var x: float = f.call(r)
			var rank: int = rank_of.call(t)
			var txt: String = MatchEngine._fmt_secs(x) if d[2] == "secs" else (d[2] % (roundi(x) if d[2] == "%d%%" else x))
			return "%s (#%d)" % [txt, rank]
		rows.append({"label": d[0], "a": f.call(agg[a]), "b": f.call(agg[b]), "a_text": fmt.call(a), "b_text": fmt.call(b), "lower": lower,
			"a_rank": rank_of.call(a), "b_rank": rank_of.call(b), "n": vals.size()})
	return rows


## 1-based league rank of `x` within `vals` (ties share the better rank).
func _rank_in(vals: Array, x: float, lower: bool) -> int:
	var rank := 1
	for o in vals:
		if (o < x if lower else o > x):
			rank += 1
	return rank


func _avg(t: Team, f: Callable) -> int:
	var list := t.starters()
	if list.is_empty():
		return 0
	var total := 0.0
	for s in list:
		total += float(f.call(s))
	return roundi(total / list.size())


## One stat row: values either side and two bars growing out from the centre. Each bar fills by
## league rank: #1 of N is full, #k is (N - k + 1) / N, no games = empty. `delay` staggers the grow.
func compare_bar(row: Dictionary, c1: Color, c2: Color, delay := 0.0) -> Control:
	var title: String = row["label"]
	var lower: bool = row["lower"]
	var ours := float(row["a"])
	var theirs := float(row["b"])
	var ours_better := ours <= theirs if lower else ours >= theirs
	var theirs_better := theirs <= ours if lower else theirs >= ours
	var n := maxi(1, int(row.get("n", 1)))
	var rank_frac := func(k: int) -> float: return 0.0 if k <= 0 else float(n - k + 1) / n
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := UiKit.display(row["a_text"], 18, Color.WHITE if ours_better else Color(1, 1, 1, 0.5))
	l.custom_minimum_size.x = 96
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(l)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 2)
	var t := UiKit.label(title, 12, Color(1, 1, 1, 0.62))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(t)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	bar.add_child(_half_bar(c1, rank_frac.call(int(row.get("a_rank", 0))), false, delay))
	bar.add_child(_half_bar(c2, rank_frac.call(int(row.get("b_rank", 0))), true, delay))
	mid.add_child(bar)
	h.add_child(mid)
	var r := UiKit.display(row["b_text"], 18, Color.WHITE if theirs_better else Color(1, 1, 1, 0.5))
	r.custom_minimum_size.x = 96
	h.add_child(r)
	return h


## Half of a compare bar: a faint track with the fill anchored at the centre line.
func _half_bar(c: Color, frac: float, from_left: bool, delay: float) -> Control:
	var h := HBoxContainer.new()
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 0)
	var track := ColorRect.new()
	track.color = Color(1, 1, 1, 0.07)
	track.custom_minimum_size.y = 8
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.size_flags_stretch_ratio = maxf(0.001, 1.0 - frac)
	var fill := ColorRect.new()
	fill.color = c
	fill.custom_minimum_size.y = 8
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if from_left:
		h.add_child(fill)
		h.add_child(track)
	else:
		h.add_child(track)
		h.add_child(fill)
	UiKit.grow(fill, frac, delay)
	return h
