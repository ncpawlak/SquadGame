class_name LeaguePlayerPages
extends RefCounted
## LeaguePlayerPages: functions split out of franchise_pages.gd unchanged (see that file). `pages` is the original object.

var pages: FranchisePages

func teams() -> Control:
	var s := pages._season()
	var v := pages._vbox(12)
	v.add_child(pages._section("ALL TEAMS"))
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
			pages.hub.open(t.name, func(): return team_roster(t))))
	return v


func team_roster(t: Team) -> Control:
	var s := pages._season()
	var v := pages._vbox(12)
	var top := pages._row(14)
	top.add_child(UiKit.team_logo(t, 72))
	var info := UiKit.rich("%s   -   OVR [color=white]%d[/color]   -   %d players   -   payroll [color=white]%s[/color]   -   cap space %s%s" % [
		s.record_text(t), t.team_ovr(), t.roster.size(), Contracts.money(Contracts.payroll(t, s.cap_year())),
		Contracts.money(Contracts.cap_space(t, s.cap_year())),
		("   -   dead money %s" % Contracts.money(int(t.dead_money.get(s.cap_year(), 0)))) if t.dead_money.get(s.cap_year(), 0) > 0 else ""], 16)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(info)
	v.add_child(top)
	var banner: Control = pages.hub.legacy_pages.banner_row(t)
	if banner != null:
		v.add_child(banner)
	v.add_child(pages._roster_table(t, func(): pages.hub.replace(t.name, func(): return team_roster(t))))
	return v


func free_agents() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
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
	var filters := pages._row(8)
	filters.add_child(UiKit.label("POSITION", 13, UiKit.MUTED))
	for r in [-1] + range(Scheme.ROLE_NAMES.size()):
		var role: int = r
		var b := UiKit.button("All" if role < 0 else Scheme.ROLE_NAMES[role], func():
			pages.fa_role_filter = role
			pages.hub.replace("Free Agents", free_agents), 14)
		if role == pages.fa_role_filter:
			UiKit.style_primary(b)
		filters.add_child(b)
	v.add_child(filters)
	var list: Array = s.league.free_agents.filter(func(x: Soldier): return pages.fa_role_filter < 0 or Scheme.best_role(x.stats) == pages.fa_role_filter)
	list = pages._sorted(list, &"fa", null)
	if list.is_empty():
		v.add_child(FrontEnd.empty_note("No free agents."))
		return v
	var pane := pages._player_pane()
	v.add_child(pane)
	pages._fill_pane(pane, list[0], null)
	var table := pages._vbox(4)
	table.add_child(pages._sort_header(&"fa", pages._roster_cols(&"fa"), func(): pages.hub.replace("Free Agents", free_agents)))
	for so in list:
		table.add_child(pages._roster_row(null, so, &"fa", pane))
	v.add_child(table)
	v.add_child(pages._potential_legend())
	return v


## Big "available to spend" readout: cap minus current salaries minus pending offers.
func _cap_banner(user: Team) -> Control:
	var s := pages._season()
	var payroll := Contracts.payroll(user, s.cap_year())
	var committed := s.fa.committed(user)
	var spendable := Contracts.SALARY_CAP - payroll - committed
	var p := UiKit.panel(UiKit.PANEL_HI, 6)
	var h := pages._row(32)
	p.add_child(h)
	var left := pages._vbox(0)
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


func open_offer(s: Soldier) -> void:
	var season := pages._season()
	var mine := season.fa.offer_of(season.user_team(), s)
	pages._offer_soldier = s
	pages._offer_years = mine.get("years", Contracts.preferred_years(s))
	pages._offer_salary = mine.get("salary", Contracts.asking(s, pages._offer_years))
	pages._offer_promise = mine.get("promise", false)
	pages._offer_bonus = int(mine.get("bonus", 0))
	pages.hub.open("Offer: " + s.full_name(), offer)


func offer() -> Control:
	var season := pages._season()
	var user := season.user_team()
	var s := pages._offer_soldier
	var v := pages._vbox(8)
	if s == null:
		return v
	if not season.league.free_agents.has(s):
		var t := pages._team_of(s)
		v.add_child(UiKit.label("%s is no longer a free agent%s." % [s.full_name(), (" - he signed with " + t.name) if t != null else ""], 20, Color.WHITE))
		return v
	var top := pages._row(16)
	top.add_child(Portrait.new(s, 72))
	var yrs_pref := Contracts.preferred_years(s)
	top.add_child(UiKit.rich("[font_size=26][color=white]%s[/color][/font_size]   age %d  -  %s  -  OVR [color=%s]%d[/color]  -  POT %s\nAsking [color=white]%s[/color] / yr for %d yr%s  -  market value %s  -  %d team%s bidding" % [
		UiKit.esc(s.full_name()), s.age, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], UiKit.hex(UiKit.ovr_color(s.best_ovr())), s.best_ovr(),
		pages.pot_dev_bb(s), Contracts.money(Contracts.asking(s, yrs_pref)), yrs_pref, "" if yrs_pref == 1 else "s",
		Contracts.money(Contracts.market_value(s)), season.fa.offers_for(s).size(), "" if season.fa.offers_for(s).size() == 1 else "s"], 16))
	top.get_child(1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(top)
	var cols := pages._row(24)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := pages._vbox(6)
	left.custom_minimum_size.x = 640
	cols.add_child(left)
	var right := pages._vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	v.add_child(cols)
	right.add_child(_position_compare(s, user, 5))
	var rebuild := func(): pages.hub.replace("Offer: " + s.full_name(), offer)
	var step := maxi(50, roundi(Contracts.asking(s, pages._offer_years) * 0.05 / 50.0) * 50)
	var sal_row := pages._row(12)
	var sal_l := UiKit.label("SALARY", 15, UiKit.MUTED)
	sal_l.custom_minimum_size.x = 90
	sal_row.add_child(sal_l)
	sal_row.add_child(UiKit.button("  -  ", func():
		pages._offer_salary = maxi(Contracts.MIN_SALARY, pages._offer_salary - step)
		rebuild.call(), 18))
	var sv := UiKit.label(Contracts.money(pages._offer_salary) + " / yr", 24, Color.WHITE)
	sv.custom_minimum_size.x = 170
	sv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sal_row.add_child(sv)
	sal_row.add_child(UiKit.button("  +  ", func():
		pages._offer_salary = mini(Contracts.MAX_SALARY, pages._offer_salary + step)
		rebuild.call(), 18))
	sal_row.add_child(UiKit.button("Match asking", func():
		pages._offer_salary = Contracts.asking(s, pages._offer_years)
		rebuild.call(), 14))
	left.add_child(sal_row)
	var yr_row := pages._row(12)
	var yr_l := UiKit.label("YEARS", 15, UiKit.MUTED)
	yr_l.custom_minimum_size.x = 90
	yr_row.add_child(yr_l)
	yr_row.add_child(UiKit.button("  -  ", func():
		pages._offer_years = maxi(1, pages._offer_years - 1)
		rebuild.call(), 18))
	var yv := UiKit.label("%d yr%s" % [pages._offer_years, "" if pages._offer_years == 1 else "s"], 24, Color.WHITE)
	yv.custom_minimum_size.x = 170
	yv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	yr_row.add_child(yv)
	yr_row.add_child(UiKit.button("  +  ", func():
		pages._offer_years = mini(Contracts.MAX_YEARS, pages._offer_years + 1)
		rebuild.call(), 18))
	var ynote := UiKit.label("asks %s at %d yr%s" % [Contracts.money(Contracts.asking(s, pages._offer_years)), pages._offer_years, "" if pages._offer_years == 1 else "s"], 14, UiKit.MUTED)
	ynote.tooltip_text = "Longer or shorter than he wants costs more."
	ynote.mouse_filter = Control.MOUSE_FILTER_PASS
	yr_row.add_child(ynote)
	left.add_child(yr_row)
	var pr_row := pages._row(12)
	var pr_l := UiKit.label("PROMISE", 15, UiKit.MUTED)
	pr_l.custom_minimum_size.x = 90
	pr_row.add_child(pr_l)
	pr_row.add_child(_promise_toggle(pages._offer_promise, func():
		pages._offer_promise = not pages._offer_promise
		rebuild.call()))
	left.add_child(pr_row)
	left.add_child(_bonus_row(season, user, pages._offer_bonus, Contracts.max_bonus(pages._offer_salary, pages._offer_years), season.fa.committed_bonus(user, s),
		roundi(FreeAgency.yearly_value(s, 0, pages._offer_years, pages._offer_bonus)), func(b: int):
			pages._offer_bonus = b
			rebuild.call(), maxi(500, roundi(Contracts.asking(s, pages._offer_years) * 0.25 / 50.0) * 50)))
	var w: Array = FreeAgency.weights(s)
	var weighs := UiKit.rich("HE WEIGHS   money [color=white]%d%%[/color]   -   winning [color=white]%d%%[/color]   -   playing time [color=white]%d%%[/color]   -   [color=%s]%s[/color]%s" % [
		roundi(w[0] * 100), roundi(w[1] * 100), roundi(w[2] * 100), UiKit.hex(UiKit.INFO), s.get_dna().headline(),
		("   -   former %s player" % s.former_team) if s.former_team != "" else ""], 15)
	weighs.custom_minimum_size.x = 600
	left.add_child(weighs)
	var it: Array = FreeAgency.interest(user, s, pages._offer_salary, pages._offer_years, pages._offer_promise, pages._offer_bonus, season)
	var rivals := season.fa.interest_count(s, user)
	if rivals > 0:
		left.add_child(UiKit.label("%d other team%s interested" % [rivals, "" if rivals == 1 else "s"], 15, UiKit.INFO))
	var role_text := "would START for you" if FreeAgency.would_start(user, s) else "would be a backup for you"
	var interest := UiKit.rich("INTEREST   [font_size=24][color=%s]%s[/color][/font_size]   -   he %s   -   your team OVR %d   -   total value %s" % [
		UiKit.hex(it[1]), it[0], role_text, user.team_ovr(), Contracts.money(pages._offer_salary * pages._offer_years + pages._offer_bonus)], 16)
	interest.custom_minimum_size.x = 600
	left.add_child(interest)
	var err := season.fa.offer_error(season, user, s, pages._offer_salary, pages._offer_years, pages._offer_promise, pages._offer_bonus)
	if err != "":
		left.add_child(UiKit.label(err, 15, UiKit.BAD))
	var actions := pages._row()
	var mine := season.fa.offer_of(user, s)
	var submit := UiKit.button("Update Offer" if not mine.is_empty() else "Submit Offer", func():
		var e := season.fa.make_offer(season, user, s, pages._offer_salary, pages._offer_years, pages._offer_promise, pages._offer_bonus)
		if e != "":
			pages.hub.app.toast(e)
		elif season.phase != Season.PHASE_OFFSEASON:
			# In-season (training camp included) he answers right away.
			var r := season.fa.decide_now(season, user, s)
			pages.hub.app.toast(r["text"])
			if not r["signed"].is_empty():
				pages.hub._autosave()
				pages.hub.go_back()
				return
		else:
			pages.hub.app.toast("Offer sent to %s: %s x %d. He answers when you advance." % [s.full_name(), Contracts.money(pages._offer_salary), pages._offer_years])
		rebuild.call(), 18)
	submit.disabled = err != ""
	actions.add_child(submit)
	if not mine.is_empty():
		actions.add_child(UiKit.button("Withdraw Offer", func():
			season.fa.withdraw(user, s)
			pages.hub.app.toast("Offer withdrawn.")
			rebuild.call(), 16))
	actions.add_child(UiKit.button("Full Ratings", func(): pages.open_player(s), 16))
	left.add_child(actions)
	if not mine.is_empty():
		left.add_child(UiKit.label("Pending: %s x %d yr%s%s%s." % [Contracts.money(mine["salary"]), mine["years"], "" if mine["years"] == 1 else "s",
			" + %s bonus" % Contracts.money(int(mine.get("bonus", 0))) if int(mine.get("bonus", 0)) > 0 else "",
			" + starter promise" if mine.get("promise", false) else ""], 15, UiKit.INFO))
	right.add_child(_offer_board(s))
	return v


## Every team with an offer on `s`, best first, with his interest in each as a bar. The bar
## reaches the white tick when the offer clears his bar to sign.
func _offer_board(s: Soldier) -> Control:
	var bids: Array = []
	for o in pages._season().fa.offers_for(s):
		bids.append([o, FreeAgency.score(o["team"], s, o["salary"], o["years"], o.get("promise", false), int(o.get("bonus", 0)), pages._season()) / FreeAgency.ACCEPT_SCORE])
	bids.sort_custom(func(a, b): return a[1] > b[1])
	var v := pages._vbox(8)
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
		var it: Array = FreeAgency.interest(team, s, o["salary"], o["years"], o.get("promise", false), int(o.get("bonus", 0)), pages._season())
		var row := pages._row(12)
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
	var v := pages._vbox(6)
	var mine: Array = user.roster.filter(func(x: Soldier): return Scheme.best_role(x.stats) == role)
	mine.sort_custom(func(a: Soldier, b: Soldier): return a.ovr_at_role(role) > b.ovr_at_role(role))
	var fa_ovr := fa_s.ovr_at_role(role)
	v.add_child(pages._section("YOUR %s  -  compared with him at %s (OVR %d)" % [Scheme.ROLE_NAMES[role].to_upper().replace("FRONTMAN", "FRONTMEN") + ("" if role == Scheme.Role.FRONTMAN else "S"), Scheme.ROLE_NAMES[role], fa_ovr]))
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
		rows.append([so.display_name(), so.age, o, "%+d" % (fa_ovr - o), pages.pot_dev_text(so),
			user.scheme.label_for_slot(slot) if slot != &"" else "Bench",
			Contracts.money(so.contract.salary) if so.contract != null else "-",
			("EXPIRING" if so.contract.is_expiring() else "%d yr" % so.contract.years) if so.contract != null else "-"])
		colors[i] = {2: UiKit.ovr_color(o), 3: UiKit.GOOD if fa_ovr > o else (UiKit.BAD if fa_ovr < o else UiKit.MUTED), 4: pages.potential_color(so.potential_grade())}
	v.add_child(UiKit.table(["SOLDIER", "AGE", "OVR", "FA +/-", "POT", "SLOT", "SALARY", "YEARS"], rows,
		[200, 44, 44, 64, 50, 90, 90, 70], {}, colors, func(i: int): pages.open_player(mine[i])))
	return v


func contracts() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var cy := s.cap_year()
	var v := pages._vbox(12)
	var payroll := Contracts.payroll(user, cy)
	var dead := int(user.dead_money.get(cy, 0))
	var space := Contracts.cap_space(user, cy)
	var summary := pages._row(14)
	for item in [["%d CAP" % cy, Contracts.money(Contracts.SALARY_CAP), Color.WHITE], ["PAYROLL", Contracts.money(payroll), Color.WHITE],
			["DEAD MONEY", Contracts.money(dead), UiKit.BAD if dead > 0 else UiKit.MUTED], ["CAP SPACE", Contracts.money(space), UiKit.GOOD if space >= 0 else UiKit.BAD],
			["ROSTER", "%d / %d  +%d GT" % [user.roster_count(), Team.ROSTER_SIZE, user.green_team.size()], UiKit.BAD if user.is_over_roster_limit() else Color.WHITE]]:
		var p := UiKit.panel(UiKit.PANEL_HI, 8)
		var box := pages._vbox(2)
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
	v.add_child(pages._section("CONTRACTS  -  click a player to re-sign or release him (releasing leaves %d%% of his remaining salary as dead money)" % roundi(Contracts.DEAD_MONEY_SHARE * 100)))
	var list := pages._sorted(user.org(), &"contracts", user)
	var table := pages._vbox(4)
	table.add_child(pages._sort_header(&"contracts", FranchisePages.CONTRACT_COLS, func(): pages.hub.replace("Contracts & Payroll", contracts)))
	for so: Soldier in list:
		table.add_child(_contract_row(user, so))
	v.add_child(table)
	v.add_child(pages._section("FUTURE COMMITMENTS"))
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


func _contract_row(team: Team, so: Soldier) -> Control:
	var width := 28
	for c in FranchisePages.CONTRACT_COLS:
		width += c[1] + FranchisePages.PCOL_SEP
	var b := Button.new()
	UiKit.style_button(b, UiKit.PANEL, UiKit.ACCENT, 6)
	b.custom_minimum_size = Vector2(width, 50)
	b.pressed.connect(func(): pages.open_player(so, 2))
	var hb := pages._row(FranchisePages.PCOL_SEP)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14
	hb.offset_right = -14
	b.add_child(hb)
	var c: Contract = so.contract
	var o := pages._row_ovr(team, so)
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
	hb.add_child(pages._two_lines(so.display_name(), Color.WHITE, "  -  ".join(tags), 240))
	hb.add_child(pages._big_cell(str(so.age), UiKit.TEXT, 50, 18))
	hb.add_child(pages._big_cell(str(o), UiKit.ovr_color(o), 60, 20))
	hb.add_child(pages._big_cell(Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], UiKit.TEXT, 110, 16))
	hb.add_child(pages._big_cell(Contracts.money(c.salary) if c != null else "-", Color.WHITE, 100, 18))
	hb.add_child(pages._big_cell(("EXPIRING" if c.is_expiring() else str(c.years)) if c != null else "-", UiKit.ACCENT if c != null and c.is_expiring() else UiKit.TEXT, 100, 16))
	hb.add_child(pages._big_cell(Contracts.money(c.remaining_value()) if c != null else "-", UiKit.TEXT, 110, 16))
	var dm := Contracts.dead_money_if_released(so)
	hb.add_child(pages._big_cell(Contracts.money(dm), UiKit.BAD if dm > 0 else UiKit.MUTED, 120, 16))
	hb.add_child(pages._big_cell(str(roundi(so.morale)), pages.morale_color(so.morale), 80, 18))
	hb.add_child(pages._big_cell("Green Team" if team.green_team.has(so) else (team.scheme.label_for_slot(slot) if slot != &"" else "Bench"), Color.WHITE if slot != &"" else UiKit.MUTED, 110, 15))
	return b


func resign() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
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
	var refresh := func(): pages.hub.replace("Re-sign Players", resign)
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
				v.add_child(pages._section("EXPIRING CONTRACTS"))
			else:
				v.add_child(pages._section("CALL-UPS"))
			continue
		var ref: Soldier = so
		var n := s.negotiation(user, so)
		var yrs: int = pages._resign_years.get(so.id, Contracts.preferred_years(so))
		var row := pages._row(10)
		row.add_child(Portrait.new(so, 44, user.color, user))
		var info := UiKit.button("%s   -   age %d   -   OVR %d   -   POT %s   -   %s%s" % [so.display_name(), so.age, so.best_ovr(), pages.pot_dev_text(so),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], "   -   GREEN TEAM" if user.green_team.has(so) else ""], func(): pages.open_player(ref, 4), 15)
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
			pages._resign_years[ref.id] = maxi(1, yrs - 1)
			refresh.call(), 15))
		var yl := UiKit.label("%d yr%s" % [yrs, "" if yrs == 1 else "s"], 18, Color.WHITE)
		yl.custom_minimum_size.x = 60
		yl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(yl)
		row.add_child(UiKit.button("+", func():
			pages._resign_years[ref.id] = mini(Contracts.MAX_YEARS, yrs + 1)
			refresh.call(), 15))
		var ask := UiKit.label("%s / yr" % Contracts.money(n.demand(yrs)), 18, Color.WHITE)
		ask.custom_minimum_size.x = 120
		row.add_child(ask)
		var b := UiKit.action_button("Sign at Ask", func():
			var err := s.resign_player(user, ref, yrs)
			pages.hub.app.toast(err if err != "" else "%s re-signed: %s x %d." % [ref.full_name(), Contracts.money(ref.contract.salary), yrs])
			if err == "":
				pages.hub.app.stamp("Re-signed", ref.full_name())
			refresh.call(), 15)
		b.disabled = not s.can_resign()
		row.add_child(b)
		var nb := UiKit.button("Negotiate", func(): open_negotiation(ref, yrs), 15)
		nb.disabled = not s.can_resign()
		row.add_child(nb)
		v.add_child(row)
	var done: Array = s.resign_log.filter(func(r): return r["year"] == s.year and not r.get("extension", false))
	if not done.is_empty():
		v.add_child(pages._section("RE-SIGNED THIS OFFSEASON  -  league-wide"))
		var rows: Array = []
		var targets: Array = []
		for r in done:
			rows.append([r["team"].abbrev, r["soldier"].full_name(), r["soldier"].age, r["soldier"].best_ovr(),
				"%s x %d%s%s%s%s" % [Contracts.money(r["salary"]), r["years"], "  +promise" if r.get("promise", false) else "",
					"  +%s bonus" % Contracts.money(r["bonus"]) if int(r.get("bonus", 0)) > 0 else "", "  +NTC" if r.get("no_trade", false) else "",
					"  +keep" if r.get("keep", false) else ""]])
			targets.append(r["soldier"])
		v.add_child(pages._soldier_table(["TEAM", "SOLDIER", "AGE", "OVR", "DEAL"], rows, [70, 220, 50, 50, 200], targets))
	return v


## "$4.20M x 3 + $1.00M bonus + NTC" for an agreed extension.
func _ext_text(so: Soldier) -> String:
	return "%s x %d%s%s" % [Contracts.money(so.ext_salary), so.ext_years,
		" + %s bonus" % Contracts.money(so.ext_bonus) if so.ext_bonus > 0 else "", " + NTC" if so.ext_no_trade else ""]


## In-season extensions: the user's players in their last contract year, their ask and where
## talks stand.
func extensions() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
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
		var row := pages._row(10)
		row.add_child(Portrait.new(so, 44, user.color, user))
		var info := UiKit.button("%s   -   age %d   -   OVR %d   -   POT %s   -   %s   -   %s now" % [so.display_name(), so.age, so.best_ovr(), pages.pot_dev_text(so),
			Scheme.ROLE_NAMES[Scheme.best_role(so.stats)], Contracts.money(so.contract.salary)], func(): pages.open_player(ref, 2), 15)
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
		v.add_child(pages._section("EXTENSIONS THIS SEASON  -  league-wide"))
		var rows: Array = []
		var targets: Array = []
		for r in done:
			rows.append([r["team"].abbrev, r["soldier"].full_name(), r["soldier"].age, r["soldier"].best_ovr(),
				"%s x %d%s%s%s%s" % [Contracts.money(r["salary"]), r["years"], "  +promise" if r.get("promise", false) else "",
					"  +%s bonus" % Contracts.money(r["bonus"]) if int(r.get("bonus", 0)) > 0 else "", "  +NTC" if r.get("no_trade", false) else "",
					"  +keep" if r.get("keep", false) else ""]])
			targets.append(r["soldier"])
		v.add_child(pages._soldier_table(["TEAM", "SOLDIER", "AGE", "OVR", "EXTENSION"], rows, [70, 220, 50, 50, 240], targets))
	return v


func open_negotiation(s: Soldier, years := 0) -> void:
	var season := pages._season()
	var n := season.negotiation(season.user_team(), s)
	if n == null:
		pages.hub.app.toast("You can't negotiate with %s right now." % s.full_name())
		return
	pages._neg_soldier = s
	pages._neg_years = years if years > 0 else Contracts.preferred_years(s)
	pages._neg_bonus = 0
	pages._neg_ntc = false
	pages._neg_promise = false
	pages._neg_keep = false
	pages._neg_pitch = &""
	pages._neg_tab = Negotiation.SELL
	pages._neg_salary = n.floor_salary(pages._neg_years) + (n.demand(pages._neg_years) - n.floor_salary(pages._neg_years)) / 2
	pages._neg_salary = Contracts._round_salary(pages._neg_salary)
	pages.hub.open("Negotiate: " + s.full_name(), negotiate)


func _neg_terms() -> Dictionary:
	return {"bonus": pages._neg_bonus, "no_trade": pages._neg_ntc, "promise": pages._neg_promise, "keep": pages._neg_keep}


func negotiate() -> Control:
	var season := pages._season()
	var user := season.user_team()
	var s := pages._neg_soldier
	var v := pages._vbox(8)
	var n: Negotiation = season.negotiation(user, s) if s != null else null
	if n == null:
		v.add_child(FrontEnd.empty_note("No talks in progress."))
		return v
	var rebuild := func(): pages.hub.replace("Negotiate: " + s.full_name(), negotiate)
	if n.tactic_error(pages._neg_pitch) != "":
		pages._neg_pitch = &""
	if n.keep_target() == null:
		pages._neg_keep = false
	# The bonus never outruns its limit (the salary) or what the club fund can pay.
	pages._neg_bonus = clampi(pages._neg_bonus, 0, maxi(0, mini(Contracts.max_bonus(pages._neg_salary, pages._neg_years), roundi(season.revenue.cash_of(user)) - season.fa.committed_bonus(user))))
	var terms := _neg_terms()
	var head_row := _neg_header(n, s, user)
	var meters := pages._vbox(2)
	meters.add_child(pages._meter("PATIENCE", maxf(0.0, n.patience), Negotiation.MAX_PATIENCE, pages._dna_color(n.patience), "%d" % maxi(0, roundi(n.patience)), 90, 16))
	meters.add_child(pages._meter("TRUST", s.trust, 100, pages._dna_color(s.trust), "%d - %s" % [roundi(s.trust), Soldier.trust_label(s.trust)], 90, 16))
	meters.add_child(UiKit.label({0.8: "He's a cornerstone: you need him", 1.0: "Even leverage", 1.2: "He's a backup: you hold the cards"}.get(n.leverage(), ""), 16, UiKit.INFO))
	head_row.add_child(meters)
	v.add_child(head_row)
	var body := pages._row(28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var left := pages._vbox(6)
	left.custom_minimum_size.x = 760
	body.add_child(left)
	if n.can_act():
		_neg_offer_builder(left, n, s, user, terms, rebuild)
	elif n.extension:
		if n.is_resting():
			left.add_child(UiKit.label("He's taking the week to think it over. Come back after the next match.", 20, UiKit.MUTED))
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Re-sign", func(): pages.hub.replace("Re-sign Players", resign), 18)))
	else:
		UiKit.dock_footer(v, UiKit.nav_footer(UiKit.action_button("Back to Re-sign", func(): pages.hub.replace("Re-sign Players", resign), 18)))
	var right := pages._vbox(10)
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
	var season := pages._season()
	var before := Contracts.payroll(user, season.year, 1) if n.extension else Contracts.payroll(user, season.cap_year()) - Contracts.cap_hold(s)
	var after := before + pages._neg_salary
	var bonus := int(terms.get("bonus", 0))
	var fund := roundi(season.revenue.cash_of(user))
	var pending := season.fa.committed_bonus(user)
	var space_before := Contracts.SALARY_CAP - before
	var space_after := Contracts.SALARY_CAP - after
	var fund_after := fund - pending - bonus
	var p := UiKit.panel(UiKit.PANEL, 8)
	var box := pages._vbox(2)
	p.add_child(box)
	var hdr := UiKit.label("FINANCES  -  %d" % n.deal_year(), 15, UiKit.MUTED)
	box.add_child(hdr)
	var bad := UiKit.hex(UiKit.BAD)
	var good := UiKit.hex(UiKit.GOOD)
	var cap_line := "[color=#8b97ab]Cap space[/color]  %s  ->  [color=%s]%s[/color]" % [
		Contracts.money(space_before), bad if space_after < 0 else "white", Contracts.money(space_after)]
	box.add_child(UiKit.rich(cap_line, 16))
	box.add_child(UiKit.rich("[color=#8b97ab]Payroll after the deal[/color]  %s" % Contracts.money(after), 16))
	var blocked := Negotiation.reason_tag(n.offer_error(pages._neg_salary, pages._neg_years, terms, pages._neg_pitch))
	if blocked != "":
		box.add_child(UiKit.rich("[color=%s]Blocked: %s[/color]" % [bad, blocked], 16))
	var cash := n.cash_per_year(pages._neg_salary, pages._neg_years, terms)
	var cash_line := "[color=#8b97ab]Cash a year[/color]  %s" % Contracts.money(roundi(cash))
	if not n.revealed.is_empty() and int(n.revealed["years"]) == pages._neg_years:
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
	var thread := pages._vbox(10)
	thread.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(thread)
	var his_name := s.callsign.to_upper() if s.callsign != "" else s.last_name.to_upper()
	for e: Dictionary in n.talk:
		var who: String = e["who"]
		var text: String = e["text"]
		var row := pages._row(0)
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
		var col := pages._vbox(2)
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
	var top := pages._row(20)
	top.add_child(Portrait.new(s, 84, user.color, user))
	var head := pages._vbox(0)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(UiKit.rich("[font_size=28][color=white]%s[/color][/font_size]   [color=%s]%s[/color]" % [
		UiKit.esc(s.display_name()), UiKit.hex(UiKit.INFO), "EXTENSION TALKS" if n.extension else ""], 20))
	head.add_child(UiKit.rich("age %d  -  %s  -  OVR [color=%s]%d[/color]  -  POT %s" % [
		s.age, Scheme.ROLE_NAMES[Scheme.best_role(s.stats)], UiKit.hex(UiKit.ovr_color(s.best_ovr())), s.best_ovr(), pages.pot_dev_bb(s)], 17))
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
	var box := pages._vbox(4)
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
	var pv := n.preview(pages._neg_salary, pages._neg_years, terms, pages._neg_pitch)
	var chance: float = pv["chance"]
	var col := pages._chance_color(chance)
	var top := pages._row(24)
	box.add_child(top)
	var want := pages._vbox(0)
	want.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(want)
	want.add_child(UiKit.label("HE WANTS", 17, UiKit.MUTED))
	want.add_child(UiKit.display("%s / yr" % Contracts.money(n.demand(pages._neg_years)), 34, Color.WHITE, true))
	want.add_child(UiKit.label("for %d year%s" % [pages._neg_years, "" if pages._neg_years == 1 else "s"], 19, UiKit.MUTED))
	var odds := pages._vbox(0)
	odds.custom_minimum_size.x = 300
	top.add_child(odds)
	odds.add_child(UiKit.label("CHANCE HE SIGNS", 17, UiKit.MUTED))
	odds.add_child(UiKit.display(pages._pct(chance), 44, col, true))
	odds.add_child(UiKit.label("As a final offer: %s" % pages._pct(pv["final"]), 20, pages._chance_color(pv["final"])))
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
	var worth := n.value_to_him(pages._neg_salary, pages._neg_years, terms)
	var gap := roundi(n.demand_at(pages._neg_years, n.tactic_mult(pages._neg_pitch)) - worth)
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


## Left column while talks are open: the offer, its terms, the one pitch to ride on it, then the buttons.
func _neg_offer_builder(left: VBoxContainer, n: Negotiation, s: Soldier, user: Team, terms: Dictionary, rebuild: Callable) -> void:
	var season := pages._season()
	var want := n.demand(pages._neg_years)
	var step := maxi(50, roundi(want * 0.03 / 50.0) * 50)
	var top_row := pages._row(24)
	top_row.add_child(_neg_stepper(Contracts.money(pages._neg_salary) + " / yr", func():
		pages._neg_salary = maxi(Contracts.MIN_SALARY, pages._neg_salary - step)
		rebuild.call(), func():
		pages._neg_salary = mini(Contracts.MAX_SALARY, pages._neg_salary + step)
		rebuild.call(), "", 190))
	var yrs_step := _neg_stepper("%d yr%s" % [pages._neg_years, "" if pages._neg_years == 1 else "s"], func():
		pages._neg_years = maxi(1, pages._neg_years - 1)
		rebuild.call(), func():
		pages._neg_years = mini(Contracts.MAX_YEARS, pages._neg_years + 1)
		rebuild.call(), "prefers %d" % Contracts.preferred_years(s), 80, 100)
	top_row.add_child(yrs_step)
	left.add_child(top_row)
	var bstep := maxi(100, roundi(want * 0.25 / 50.0) * 50)
	var bmax := mini(Contracts.max_bonus(pages._neg_salary, pages._neg_years), maxi(0, roundi(season.revenue.cash_of(user)) - season.fa.committed_bonus(user)))
	left.add_child(_neg_stepper("%s bonus" % Contracts.money(pages._neg_bonus), func():
		pages._neg_bonus = maxi(0, pages._neg_bonus - bstep)
		rebuild.call(), func():
		pages._neg_bonus = mini(maxi(bmax, 0), pages._neg_bonus + bstep)
		rebuild.call(), "worth +%s / yr to him, max %s" % [
			Contracts.money(roundi(n.term_value(&"bonus", pages._neg_years, terms))), Contracts.money(Contracts.max_bonus(pages._neg_salary, pages._neg_years))]))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 4)
	var ntc := _neg_toggle("No-trade clause  +%s" % Contracts.money(roundi(n.term_value(&"no_trade", pages._neg_years, terms))), pages._neg_ntc, func():
		pages._neg_ntc = not pages._neg_ntc
		rebuild.call())
	flow.add_child(ntc)
	var pr := _neg_toggle("Starter promise  +%s" % Contracts.money(roundi(n.term_value(&"promise", pages._neg_years, terms))), pages._neg_promise, func():
		pages._neg_promise = not pages._neg_promise
		rebuild.call())
	pr.tooltip_text = "He must start %d%% of next season." % roundi(Soldier.PROMISE_SHARE * 100)
	flow.add_child(pr)
	var pal := n.keep_target()
	if pal != null:
		var kp := _neg_toggle("Keep %s  +%s" % [pal.short_name(), Contracts.money(roundi(n.term_value(&"keep", pages._neg_years, terms)))], pages._neg_keep, func():
			pages._neg_keep = not pages._neg_keep
			rebuild.call())
		kp.tooltip_text = "No trading or cutting %s (%s)." % [pal.short_name(), Relationships.LEVEL_NAMES[season.relationships.level(s, pal)]]
		flow.add_child(kp)
	left.add_child(flow)
	# --- the pitch
	var sell := n.arguments_in(Negotiation.SELL).size()
	var hard := n.arguments_in(Negotiation.HARDBALL).size()
	var tabs := pages._row(10)
	for tab in [[Negotiation.SELL, "SELL  (%d)" % sell], [Negotiation.HARDBALL, "HARDBALL  (%d)" % hard], [&"tactics", "TACTICS"]]:
		var id: StringName = tab[0]
		tabs.add_child(pages._seg(tab[1], pages._neg_tab == id, func():
			pages._neg_tab = id
			rebuild.call(), 21))
	var tab_gap := Control.new()
	tab_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tab_gap)
	for preset in [["Balance", false, "The split of salary and bonus that suits the club's cap room and fund."],
			["Cap-friendly", true, "Salary under the soft cap, the rest as bonus from the fund."]]:
		var cap_friendly: bool = preset[1]
		var pb := UiKit.button(preset[0], func():
			var o := n.balanced_offer(pages._neg_years, terms, cap_friendly)
			if o.is_empty():
				pages.hub.app.toast("No split of salary and bonus reaches his number.")
				return
			pages._neg_salary = o["salary"]
			pages._neg_bonus = o["bonus"]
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
	var pbox := pages._vbox(4)
	pbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pmargin.add_child(pbox)
	psc.add_child(pmargin)
	left.add_child(psc)
	if pages._neg_tab == &"tactics":
		_neg_tactics(pbox, n, rebuild)
	else:
		var args := n.arguments_in(pages._neg_tab)
		if args.is_empty():
			pbox.add_child(UiKit.label("The numbers don't give you anything to argue with here.", 18, UiKit.MUTED))
		for a in args:
			pbox.add_child(_neg_pitch_row(n, a, rebuild))
	# --- buttons
	var err := n.offer_error(pages._neg_salary, pages._neg_years, terms, pages._neg_pitch)
	if err != "":
		var el := UiKit.label(err, 17, UiKit.BAD)
		el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		left.add_child(el)
	var with_text := "No pitch picked: this offer goes in on its own."
	if pages._neg_pitch != &"":
		var after := Contracts._round_salary(Contracts.resign_asking(s, pages._neg_years) * n.tactic_mult(pages._neg_pitch))
		with_text = "With \"%s\" he'd ask %s / yr." % [n.argument(pages._neg_pitch)["title"], Contracts.money(after)]
	var wt := UiKit.label(with_text, 16, UiKit.TEXT)
	wt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(wt)
	var pv := n.preview(pages._neg_salary, pages._neg_years, terms, pages._neg_pitch)
	var acts := pages._row(12)
	var mk := UiKit.action_button("Make Offer  (%s)" % pages._pct(pv["chance"]), func():
		var r := n.make_offer(pages._neg_salary, pages._neg_years, _neg_terms(), pages._neg_pitch)
		if r["ok"]:
			pages._neg_pitch = &""
		pages.hub.app.toast(r["text"])
		rebuild.call(), 24)
	mk.disabled = err != ""
	acts.add_child(mk)
	var need := n.required_salary(pages._neg_years, terms)
	var ac := UiKit.action_button("Accept %s" % Contracts.money(need), func():
		var r := n.accept(pages._neg_years, _neg_terms())
		pages.hub.app.toast(r["text"])
		rebuild.call(), 22)
	ac.disabled = n.offer_error(need, pages._neg_years, terms) != ""
	acts.add_child(ac)
	var fo := UiKit.button("Final Offer  (%s)" % pages._pct(pv["final"]), func():
		var r := n.final_offer(pages._neg_salary, pages._neg_years, _neg_terms(), pages._neg_pitch)
		if r["ok"]:
			pages._neg_pitch = &""
		pages.hub.app.toast(r["text"])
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
	var r := pages._row(10)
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
	var picked := pages._neg_pitch == id
	var p := UiKit.panel(UiKit.PANEL_HI if picked else UiKit.PANEL, 8)
	var r := pages._row(10)
	p.add_child(r)
	var ab := UiKit.button(arg["title"], func():
		pages._neg_pitch = &"" if picked else id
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
			func(): return n.ask(pages._neg_years)],
		["Smooth it over", n.can_smooth(), "-%d patience, once. Rebuilds trust and undoes one misstep. Only after a backfire or insult, or with trust under %d." % [roundi(Negotiation.SMOOTH_COST), roundi(Negotiation.SMOOTH_TRUST_BELOW)],
			func(): return n.smooth_over()],
		["Sleep on it", n.can_sleep(), ("Free, once. He takes a week: talks resume after the next match with +%d patience, but his ask drifts %d%% of the way back to where it opened." if n.extension
			else "Free, once. +%d patience, but his ask drifts %d%% of the way back to where it opened.") % [roundi(Negotiation.SLEEP_PATIENCE), roundi(Negotiation.SLEEP_DRIFT * 100)],
			func(): return n.sleep_on_it()],
	]
	for t in rows:
		var act: Callable = t[3]
		var r := pages._row(14)
		var b := UiKit.button(t[0], func():
			var res: Dictionary = act.call()
			pages.hub.app.toast(res["text"])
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
	var row := pages._row(12)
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


func retirements() -> Control:
	var s := pages._season()
	var user := s.user_team()
	var v := pages._vbox(12)
	var toggle := pages._row(8)
	for opt in [[true, "Your Team"], [false, "League"]]:
		var mine: bool = opt[0]
		var b := UiKit.button(opt[1], func():
			pages.retire_scope_team = mine
			pages.hub.replace("Retirements", retirements), 15)
		if mine == pages.retire_scope_team:
			UiKit.style_primary(b)
		toggle.add_child(b)
	v.add_child(toggle)
	var list: Array = s.retirements.filter(func(r): return not pages.retire_scope_team or r["team"] == user)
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
		v.add_child(pages._section("%d  -  %d retirement%s" % [y, of_year.size(), "" if of_year.size() == 1 else "s"]))
		var rows: Array = []
		var targets: Array = []
		for r in of_year:
			var so: Soldier = r["soldier"]
			rows.append([so.full_name(), r["team"].abbrev if r["team"] != null else "FA", r["age"], Scheme.ROLE_NAMES[r["role"]], r["ovr"],
				r["reason"], r["matches"], r["kills"], ", ".join(r["awards"]) if not r["awards"].is_empty() else "-"])
			targets.append(so)
		v.add_child(pages._soldier_table(["SOLDIER", "TEAM", "AGE", "POS", "OVR", "REASON", "GP", "K", "HONOURS"], rows, [210, 60, 50, 100, 50, 90, 50, 60, 300], targets))
	return v


## Free-agent signings from one round of offers (FA day or in-season week).
func signings(label: String, signed: Array) -> Control:
	var s := pages._season()
	var v := pages._vbox(12)
	v.add_child(UiKit.label("%d signing%s on %s." % [signed.size(), "" if signed.size() == 1 else "s", label], 20, Color.WHITE))
	if not signed.is_empty():
		v.add_child(_signings_table(signed))
	var user := s.user_team()
	var pending := s.fa.offers_by(user)
	if not pending.is_empty():
		v.add_child(UiKit.label("Still pending: %s" % ", ".join(PackedStringArray(pending.map(func(o): return o["soldier"].full_name()))), 15, UiKit.INFO))
	var nav := pages._row()
	if s.camp_open():
		nav.add_child(UiKit.button("Training Camp  >>", pages.hub.open_camp))
	nav.add_child(UiKit.button("Free Agents", pages.hub.open_free_agents))
	nav.add_child(UiKit.button("Contracts & Payroll", pages.hub.open_contracts))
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
	return pages._soldier_table(["TEAM", "SOLDIER", "AGE", "POS", "OVR", "DEAL"], rows, [70, 220, 50, 100, 50, 160], targets)
