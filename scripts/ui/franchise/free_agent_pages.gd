class_name FreeAgentPages
extends RefCounted
## Player mode, undrafted: the free agency hub (his week's training, every club's interest, offers and workouts),
## the offer modal and the Career Over screen. The model is PlayerFreeAgency; these only draw it.

## Activities that still mean something without a club (no team outing, no brand without games).
const FA_ACTIVITIES: Array[StringName] = [WeeklyPlan.PRACTICE, WeeklyPlan.STUDY, WeeklyPlan.SPA]


## `on_sim` advances a week, `on_signed` follows a signing, `refresh` redraws this screen.
static func hub(season: Season, on_sim: Callable, on_signed: Callable, refresh: Callable) -> Control:
	var root := VBoxContainer.new()
	root.name = "FreeAgency"
	root.add_theme_constant_override("separation", 14)
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 36, 24))
	var top := HBoxContainer.new()
	root.add_child(top)
	var tb := FrontEnd.title_block(_eyebrow(season), "UNSIGNED", UiKit.GOLD, 44)
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tb)
	var left := PlayerFreeAgency.weeks_left(season)
	if left >= 0:
		top.add_child(FrontEnd.chip("%d WEEK%s LEFT THIS SEASON  ·  THEN THE OFFSEASON" % [left, "" if left == 1 else "S"], UiKit.GOLD))
	else:
		top.add_child(FrontEnd.chip("LAST CHANCE  ·  UNSIGNED WHEN THE %d SEASON STARTS = CAREER OVER" % (int(season.player_fa["since"]) + 1), UiKit.BAD))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	cols.add_child(_me(season, refresh))
	cols.add_child(_interest(season))
	cols.add_child(_offers(season, shell, on_signed, refresh))
	var foot := HBoxContainer.new()
	root.add_child(foot)
	var hint := FrontEnd.footer([["A", "Sim week"]])
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(hint)
	var go := UiKit.primary_button("Sim week" if season.phase != Season.PHASE_OFFSEASON else "Next: %s" % season.step_label(), on_sim, 22)
	go.name = "SimWeek"
	go.custom_minimum_size = Vector2(260, 52)
	foot.add_child(go)
	return shell


static func _eyebrow(season: Season) -> String:
	var yr := season.year - int(season.player_fa["since"]) + 1
	if season.phase == Season.PHASE_OFFSEASON:
		return "FREE AGENT  ·  YEAR %d  ·  OFFSEASON  ·  %s" % [yr, season.step_label().to_upper()]
	return "FREE AGENT  ·  YEAR %d  ·  %s OF %d" % [yr, season.week_label(season.week).to_upper(), season.total_weeks()]


static func _me(season: Season, refresh: Callable) -> Control:
	var s := season.player
	var l := FrontEnd.glass(18)
	l.custom_minimum_size.x = 340
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	l.add_child(lv)
	var pc := CenterContainer.new()
	lv.add_child(pc)
	pc.add_child(Portrait.new(s, 150, UiKit.GOLD))
	lv.add_child(UiKit.display("%s \"%s\" %s" % [s.first_name, s.callsign, s.last_name], 22, Color.WHITE, true))
	lv.add_child(UiKit.label("%s  ·  OVR %d  ·  Age %d  ·  %s" % [Scheme.ROLE_NAMES[Archetypes.role_of(season.player_archetype)],
		s.best_ovr(), s.age, s.dev_text()], 15, UiKit.MUTED))
	lv.add_child(UiKit.display("THIS WEEK", 20, FrontEnd.CAREER, true))
	var left := WeeklyPlan.WEEK_POINTS
	for a in FA_ACTIVITIES:
		left -= WeeklyPlan.level(s.plan, a)
	lv.add_child(UiKit.label("%d of %d points left. No club, so no outings or brand." % [left, WeeklyPlan.WEEK_POINTS], 14, UiKit.MUTED))
	for a in FA_ACTIVITIES:
		lv.add_child(_stepper(s, a, left, refresh))
	lv.add_child(_ratings(season, refresh))
	return l


## Skill points from training, spent +1 a group at a time (the clubs judge him on OVR).
static func _ratings(season: Season, refresh: Callable) -> Control:
	var s := season.player
	var v := VBoxContainer.new()
	v.name = "Ratings"
	v.add_theme_constant_override("separation", 4)
	v.add_child(UiKit.display("RATINGS  ·  %d SP" % s.skill_points, 20, FrontEnd.CAREER, true))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 4)
	v.add_child(g)
	for grp in Stats.UPGRADABLE_GROUPS:
		var capped := Progression.is_capped(s, grp)
		var cost := Progression.upgrade_cost(s, grp)
		var b := UiKit.button("%s %d  %s" % [Stats.GROUP_LABELS[grp], s.group_rating(grp), "MAX" if capped else "+1  (%d SP)" % cost], func():
			PlayerFreeAgency.upgrade(season, grp)
			refresh.call(), 13)
		b.name = "Up_%s" % grp
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = not Progression.can_upgrade(s, grp)
		g.add_child(b)
	return v


static func _stepper(s: Soldier, a: StringName, left: int, refresh: Callable) -> Control:
	var h := HBoxContainer.new()
	h.name = "Plan_%s" % a
	h.add_theme_constant_override("separation", 8)
	var k := UiKit.label(WeeklyPlan.LABELS[a], 16)
	k.custom_minimum_size.x = 140
	h.add_child(k)
	var lvl := WeeklyPlan.level(s.plan, a)
	var minus := UiKit.button("-", func(): _set_level(s, a, lvl - 1, refresh), 16)
	minus.disabled = lvl <= 0
	h.add_child(minus)
	var pips := UiKit.label("●".repeat(lvl) + "○".repeat(WeeklyPlan.WEEK_MAX - lvl), 18, UiKit.GOLD)
	pips.custom_minimum_size.x = 70
	pips.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(pips)
	var plus := UiKit.button("+", func(): _set_level(s, a, lvl + 1, refresh), 16)
	plus.disabled = lvl >= WeeklyPlan.WEEK_MAX or left <= 0
	h.add_child(plus)
	return h


static func _set_level(s: Soldier, a: StringName, lvl: int, refresh: Callable) -> void:
	# Outing and brand points from a signed season would be wasted here: free agency drops them.
	for k in [WeeklyPlan.OUTING, WeeklyPlan.BRAND]:
		s.plan.erase(k)
	s.plan[a] = clampi(lvl, 0, WeeklyPlan.WEEK_MAX)
	refresh.call()


static func _interest(season: Season) -> Control:
	var m := FrontEnd.glass(18)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(sc)
	var mv := VBoxContainer.new()
	mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mv.add_theme_constant_override("separation", 8)
	sc.add_child(mv)
	mv.add_child(UiKit.display("CLUB INTEREST", 22, FrontEnd.CAREER, true))
	var tip := UiKit.label("Interest grows with your OVR and dev, a club's need at your role or a short roster, and good workouts. At 100% a club makes an offer.", 14, UiKit.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(tip)
	for r in PlayerFreeAgency.interest_rows(season):
		var t: Team = r["team"]
		var v := float(r["interest"])
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		mv.add_child(h)
		h.add_child(UiKit.team_logo(t, 30))
		var n := UiKit.label(t.abbrev, 16)
		n.custom_minimum_size.x = 50
		h.add_child(n)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.value = clampf(v, 0.0, 1.0) * 100.0
		bar.custom_minimum_size = Vector2(240, 16)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("fill", UiKit.flat(UiKit.GOOD if v > 0.6 else (UiKit.GOLD if v > 0.3 else UiKit.MUTED), 6))
		bar.add_theme_stylebox_override("background", UiKit.flat(UiKit.PANEL_HI, 6))
		h.add_child(bar)
		var why := UiKit.label(r["why"], 14, UiKit.MUTED)
		why.custom_minimum_size.x = 160
		h.add_child(why)
	return m


static func _offers(season: Season, shell: Control, on_signed: Callable, refresh: Callable) -> Control:
	var fa := season.player_fa
	var r := FrontEnd.glass(18)
	r.custom_minimum_size.x = 360
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	r.add_child(rv)
	rv.add_child(UiKit.display("OFFERS", 22, FrontEnd.CAREER, true))
	if (fa["offers"] as Array).is_empty():
		rv.add_child(UiKit.label("No offers yet.", 15, UiKit.MUTED))
	for o in fa["offers"]:
		var t := season.league.team_by_abbrev(o["abbrev"])
		var weeks := int(o["expires"])
		var tile := UiKit.row_tile("%s  ·  %s" % [t.name, Contracts.money(int(o["salary"]))], UiKit.GOOD,
			func(): shell.add_child(offer(season, o, on_signed, refresh)), 52,
			"Expires in %d week%s" % [weeks, "" if weeks == 1 else "s"])
		tile.name = "Offer_%s" % t.abbrev
		rv.add_child(tile)
	if not (fa["declined"] as Array).is_empty():
		rv.add_child(UiKit.label("Declined: " + ", ".join(fa["declined"]), 14, UiKit.MUTED))
	rv.add_child(UiKit.display("WORKOUTS", 22, FrontEnd.CAREER, true))
	for abbrev in fa["workouts"]:
		var t := season.league.team_by_abbrev(abbrev)
		var done := (fa["worked"] as Array).has(abbrev)
		var b := UiKit.button(("Worked out for %s" if done else "Work out for %s") % t.name, func():
			PlayerFreeAgency.work_out(season, abbrev)
			refresh.call(), 16)
		b.name = "Workout_%s" % abbrev
		b.disabled = done
		rv.add_child(b)
	rv.add_child(UiKit.display("NEWS", 22, FrontEnd.CAREER, true))
	for e in (fa["log"] as Array).slice(0, 5):
		var lab := UiKit.label("• " + String(e["text"]), 14, UiKit.MUTED)
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rv.add_child(lab)
	return r


## The contract offer from `o` ({abbrev, salary, expires}): Sign, Decline or Wait (close).
static func offer(season: Season, o: Dictionary, on_signed: Callable, refresh: Callable) -> Control:
	var t := season.league.team_by_abbrev(o["abbrev"])
	var dim := ColorRect.new()
	dim.name = "OfferModal"
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(c)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.flat(Color(0.06, 0.09, 0.15, 0.98), 16, 3, UiKit.accent_of(t)))
	p.custom_minimum_size = Vector2(680, 0)
	c.add_child(p)
	var m := FrontEnd.margin(VBoxContainer.new(), 28)
	p.add_child(m)
	var v: VBoxContainer = m.get_child(0)
	v.add_theme_constant_override("separation", 12)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	h.add_child(UiKit.team_logo(t, 80))
	var hv := VBoxContainer.new()
	h.add_child(hv)
	hv.add_child(UiKit.display("CONTRACT OFFER", 34, Color.WHITE, true))
	hv.add_child(UiKit.label(t.name, 20, UiKit.accent_of(t)))
	var body := UiKit.label("\"%s\"" % _pitch(season, t), 18)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	var weeks := int(o["expires"])
	for row in [["Deal", "Green Team contract"], ["Salary", Contracts.money(int(o["salary"])) + " / season"],
			["Role", Scheme.ROLE_NAMES[Archetypes.role_of(season.player_archetype)]], ["Expires", "%d week%s" % [weeks, "" if weeks == 1 else "s"]]]:
		var rr := HBoxContainer.new()
		var k := UiKit.label(row[0], 17, UiKit.MUTED)
		k.custom_minimum_size.x = 150
		rr.add_child(k)
		rr.add_child(UiKit.label(row[1], 17))
		v.add_child(rr)
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", 14)
	b.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(b)
	b.add_child(UiKit.button("Decline", func():
		PlayerFreeAgency.decline(season, o["abbrev"])
		refresh.call(), 18))
	b.add_child(UiKit.button("Wait", func(): dim.queue_free(), 18))
	var acc := UiKit.primary_button("Sign", func():
		if PlayerFreeAgency.accept(season, o["abbrev"]) == "":
			on_signed.call(), 20)
	acc.name = "Sign"
	acc.custom_minimum_size = Vector2(180, 48)
	b.add_child(acc)
	return dim


static func _pitch(season: Season, t: Team) -> String:
	if t.roster_count() < Team.ROSTER_SIZE:
		return "We are short-handed and we need bodies. We want you in on Monday."
	if Draft.weakest_role(t) == int(Archetypes.role_of(season.player_archetype)):
		return "We are thin at your position. Come compete for a spot."
	return "We have been watching you work. We think you can help us."


## The career ended unsigned: his last year in numbers, then Main menu or New career.
static func career_over(season: Season, on_menu: Callable, on_new: Callable) -> Control:
	var s := season.player
	var sm := PlayerFreeAgency.summary(season)
	var root := VBoxContainer.new()
	root.name = "CareerOver"
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 40, 28))
	var c := CenterContainer.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	c.add_child(v)
	var pc := CenterContainer.new()
	v.add_child(pc)
	var por := Portrait.new(s, 200, UiKit.MUTED)
	por.modulate = Color(0.7, 0.7, 0.7)
	pc.add_child(por)
	var t := UiKit.display("CAREER OVER", 100, UiKit.SILVER, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var line := UiKit.label("%s \"%s\" %s never signed a PSL contract.\nThe %d season started without you. You hang up the helmet at %d." % [
		s.first_name, s.callsign, s.last_name, season.year, int(sm["age"])], 20)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(line)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 50)
	var gc := CenterContainer.new()
	gc.add_child(g)
	v.add_child(gc)
	for kv in [["Workouts", str(sm["tryouts"])], ["Offers declined", str(sm["declined"])], ["Peak OVR", str(sm["peak"])], ["Weeks unsigned", str(sm["weeks"])]]:
		var cv := VBoxContainer.new()
		cv.add_child(UiKit.display(kv[1], 34, Color.WHITE, true))
		cv.add_child(UiKit.label(kv[0], 15, UiKit.MUTED))
		g.add_child(cv)
	var bc := HBoxContainer.new()
	bc.alignment = BoxContainer.ALIGNMENT_CENTER
	bc.add_theme_constant_override("separation", 16)
	v.add_child(bc)
	bc.add_child(UiKit.button("Main menu", on_menu, 18))
	var go := UiKit.primary_button("New career", on_new, 20)
	go.name = "NewCareer"
	go.custom_minimum_size = Vector2(240, 50)
	bc.add_child(go)
	return shell
