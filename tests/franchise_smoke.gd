extends SceneTree
## Headless smoke test for the franchise menus: walks every tab and page through a full season.
##   godot --headless --path . --script res://tests/franchise_smoke.gd

var ok := true


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await process_frame

	# New Franchise opens the start-point screen: a Manager card and a coming-soon Player card.
	app.show_mode_select()
	await process_frame
	var cards: Array = app.screen.find_children("*", "Button", true, false).filter(func(n): return n.custom_minimum_size.x >= 400)
	_check(cards.size() == 2, "mode select shows two cards")
	if cards.size() == 2:
		cards[1].pressed.emit()
		_check(app.screen != null and app.screen.find_children("*", "Button", true, false).size() >= 3, "Player card stays on the mode screen")
		cards[0].pressed.emit()
		await process_frame
		_check(app.screen.find_children("*", "Button", true, false).size() > 10, "Manager card opens team select")

	app.show_team_select()
	await process_frame
	app.start_franchise(4242, 2)
	_check(app.screen is LoadingScreen, "new franchise shows the loading screen")
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	await process_frame
	var hub = app.screen
	_check(hub.season.user_team() == hub.season.league.teams[2], "picked team is user team")
	_check(hub.season.league.teams.size() == 20, "20 teams")

	# Every tab builds, with tiles.
	for i in hub.TABS.size():
		hub.select_tab(i)
		await process_frame
		_check(hub._content.get_child_count() > 0, "tab %s builds" % hub.TABS[i])
	hub.cycle_tab(1)
	_check(hub.tab_index == 0, "tab cycling wraps")
	_home_layout(hub)
	await _subtab_flow(hub)
	# The Club pages build and read the ledger and buzz.
	for pg in [["Finances", hub.club.finances], ["Market & Buzz", hub.club.market_buzz], ["Facilities", hub.club.facilities]]:
		hub.open(pg[0], pg[1])
		await process_frame
		_check(hub._content.get_child_count() > 0, "%s page builds" % pg[0])
		hub.go_back()

	await _visit_pages(hub, "preseason")
	# A new franchise opens in preseason training camp.
	_check(hub.season.preseason_camp and hub.season.camp_open() and hub.season.week == 1, "new franchise starts in training camp")
	_check(hub._advance_text().begins_with("START 2026"), "advance button starts the season")
	_check(hub.season.draft.scout_points == 0, "no scouting during camp")
	hub.open("Training Camp", hub.pages.training_camp)
	await process_frame
	_check(hub.find_child("ConfirmCampButton", true, false) != null, "focus plan shows the Confirm Camp button")
	_check(hub.find_child("CampTab_report", true, false) != null and hub.find_child("CampTab_report", true, false).disabled, "camp report is locked until the plan is confirmed")
	var pre_team: Team = hub.season.user_team()
	var pre_pool: Array = pre_team.roster.filter(func(x: Soldier): return not Camp.is_maxed(x, Stats.MENTALITY) and not x.is_injured())
	var pre_guy: Soldier = pre_pool[0]
	var cell: Button = hub.find_child("Focus_%s_%d" % [Stats.MENTALITY, pre_guy.id], true, false)
	_check(cell != null and not cell.disabled, "a focus cell can be picked")
	cell.pressed.emit()
	await process_frame
	_check(hub.season.camp.focus.get(pre_guy.id, &"") == Stats.MENTALITY, "clicking a cell sets the focus")
	var capped: Soldier = null
	for x in pre_team.org():
		for g in Camp.focus_groups():
			if Camp.is_maxed(x, g) and capped == null:
				capped = x
				var mcell: Button = hub.find_child("Focus_%s_%d" % [g, x.id], true, false)
				_check(mcell != null and mcell.disabled, "a maxed group is greyed out and can't be picked")
	# Confirm popup: Cancel does nothing, Run Camp trains everyone.
	hub.pages._confirm_modal(hub.pages._camp_confirm_card(hub.season), "Run Camp", func():
		hub.season.confirm_camp())
	await process_frame
	var cancel_btn := _find_button(hub, "Cancel")
	_check(cancel_btn != null, "camp confirm popup opens")
	cancel_btn.pressed.emit()
	await process_frame
	_check(not hub.season.camp.is_confirmed(pre_team) and hub.get_node_or_null("ConfirmModal") == null, "cancel closes the popup")
	hub.pages._confirm_modal(hub.pages._camp_confirm_card(hub.season), "Run Camp", func():
		hub.season.confirm_camp()
		hub.pages._camp_tab = &""
		hub.pages._camp_refresh())
	await process_frame
	_find_button(hub, "Run Camp").pressed.emit()
	await process_frame
	_check(hub.season.camp.is_confirmed(pre_team) and hub.season.camp.result_for(pre_team, pre_guy)["group"] == Stats.MENTALITY, "preseason camp runs for the whole org")
	await process_frame
	hub.open("Camp Result", func(): return hub.pages.camp_result(pre_guy))
	await process_frame
	_check(hub._content.get_child_count() > 0, "camp result page builds")
	_check(hub._camp_pending().size() == 1 and "scrimmage" in hub._camp_pending()[0], "camp pending: only the scrimmage is left once the plan is confirmed")
	# Confirming moves on to the scrimmage, and the focus plan can't be reopened.
	hub.pages._camp_tab = &""
	hub.open("Training Camp", hub.pages.training_camp)
	await process_frame
	_check(hub.find_child("ScrWatch", true, false) != null, "after the plan the camp opens on the scrimmage")
	_check(hub.find_child("CampTab_plan", true, false).disabled, "the focus plan is locked once confirmed")
	_check(hub.find_child("Back to Home", true, false) == null, "no Back to Home button")
	# Empty slot first, then the player: the pick goes to that team. Pool clicks otherwise fill Blue first.
	hub.pages._scr_set([], [])
	hub.pages._camp_refresh()
	await process_frame
	var pool_ids: Array = Scrimmage.healthy_pool(pre_team).map(func(x: Soldier): return x.id)
	hub.find_child("ScrSlot_1_0", true, false).pressed.emit()
	await process_frame
	hub.find_child("ScrPool_%d" % pool_ids[0], true, false).pressed.emit()
	await process_frame
	_check(hub.pages._scr_red == [pool_ids[0]] and hub.pages._scr_blue.is_empty(), "empty Red slot, then a player: lands in Red")
	hub.find_child("ScrPool_%d" % pool_ids[1], true, false).pressed.emit()
	await process_frame
	_check(hub.pages._scr_blue == [pool_ids[1]], "plain pool clicks fill Blue first")
	hub.pages._scr_balance(hub.season)
	hub.pages._camp_refresh()
	await process_frame
	_check(hub.find_child("ScrWatch", true, false) != null and not hub.find_child("ScrWatch", true, false).disabled, "scrimmage tab: teams are pre-filled, Watch is ready")
	var quick: Button = hub.find_child("ScrQuickSim", true, false)
	_check(quick != null and not quick.disabled, "Quick Sim is available")
	quick.pressed.emit()
	await process_frame
	await process_frame
	_check(not hub.season.camp.scrimmage.is_empty() and hub.season.camp.scrimmage["breakout"].is_empty(), "Quick Sim played the scrimmage with no breakout")
	_check(hub.page_stack[-1]["title"] == "Scrimmage Result" and hub._content.get_child_count() > 0, "scrimmage result page opens")
	hub.go_back()
	_check(hub.find_child("CampTab_report", true, false) != null and hub.find_child("CampReportRows", true, false) != null or hub.pages._camp_tab == &"report", "after the scrimmage the camp opens on the report")
	_check(hub._camp_pending().is_empty(), "camp pending: nothing left after the scrimmage")
	_check(hub.season.scrimmage_block() != "", "one scrimmage per camp")
	hub.advance()  # closes camp (the plan is already confirmed: no warning)
	await process_frame
	_check(not hub.season.preseason_camp and hub.season.week == 1 and hub.season.phase == Season.PHASE_REGULAR, "camp closed, Week 1 next")
	for t in hub.season.league.teams:
		if not t.user_controlled:
			_check(hub.season.camp.is_confirmed(t), "%s trained in preseason camp" % t.abbrev)
	# Scouting: press Scout buttons, then open a scouting report.
	hub.open("Scouting", hub.pages.scouting)
	await process_frame
	for i in 3:
		_check(_press(hub, "Scout"), "scout button")
		await process_frame
	var scouted: Prospect = null
	for pr in hub.season.draft.prospects:
		if pr.points > 0:
			scouted = pr
	_check(scouted != null and scouted.points == 3 and hub.season.draft.scout_points == Draft.POINTS_PER_WEEK - 3, "scouting spent points")
	hub.open("p", func(): return hub.pages.prospect(scouted))
	await process_frame
	_check(_press(hub, "Scout ("), "report scout button")
	await process_frame
	_check(scouted.points == 4, "scouted from report")
	hub.page_stack.clear()
	hub.refresh()
	# Player Progression: only players who can afford an upgrade are listed; clicking a group spends SP.
	for so in hub.season.user_team().org():
		so.skill_points = 0
	var prog_guy: Soldier = hub.season.user_team().roster.filter(func(x: Soldier): return not Progression.is_capped(x, Stats.ACCURACY))[0]
	prog_guy.skill_points = Progression.upgrade_cost(prog_guy, Stats.ACCURACY)
	hub.open("Player Progression", hub.pages.progression)
	await process_frame
	var listed := _with_meta(hub._content, &"prog_sid")
	_check(listed.size() == 1 and listed[0].get_meta(&"prog_sid") == prog_guy.id, "progression lists only players who can level up")
	var acc: Button = null
	for b in _with_meta(hub._content, &"prog_group"):
		if b.get_meta(&"prog_group") == Stats.ACCURACY:
			acc = b
	_check(acc != null and not acc.disabled, "progression group row is clickable")
	if acc != null:
		acc.pressed.emit()
		await process_frame
		await process_frame
	_check(prog_guy.skill_points == 0, "clicking a group spends SP")
	# No rating animation: the page closes straight away once nobody is left to level up.
	await process_frame
	await process_frame
	_check(hub.page_stack.is_empty() or hub.page_stack[-1]["title"] != "Player Progression", "progression closes when no one is left to level up")
	hub.select_tab(0)
	await process_frame
	# The Team tab no longer has a Player Progression button; Home's "Upgrade Players" to-do is the entry point,
	# and it disappears once nobody can level up.
	var upgrade_todo: Control = null
	for l in hub._content.find_children("*", "Label", true, false):
		if String(l.text).to_upper() == "UPGRADE PLAYERS":
			upgrade_todo = l
	_check(upgrade_todo == null, "Upgrade Players to-do is gone when no one can level up")
	hub.page_stack.clear()
	hub.refresh()
	# Auto-progress all.
	for so in hub.season.user_team().roster:
		so.skill_points += 3
	hub.open("Player Progression", hub.pages.progression)
	await process_frame
	_check(_press(hub, "Auto-Set all"), "auto-progress button")
	await process_frame
	var left := 0
	for so in hub.season.user_team().roster:
		left += so.skill_points
	_check(left < 3 * Team.ROSTER_SIZE, "auto-progress spent SP")
	hub.page_stack.clear()
	hub.refresh()
	hub.open("Training", hub.pages.training)
	hub.season.user_team().roster[0].intensity = Soldier.INTENSITY_HEAVY
	hub.replace("Training", hub.pages.training)
	await process_frame
	# Weekly training: Confirm & Train runs it now, shows results, and the week doesn't train twice.
	_check(not hub.season.user_trained(), "not trained yet this week")
	_check(_press(hub, "Confirm & Train"), "confirm & train button")
	await process_frame
	_check(hub.season.user_trained() and hub.season.user_training_report.size() == hub.season.user_team().org().size(), "weekly training ran")
	_check(hub.page_stack[-1]["title"] == "Training Results", "training results page")
	# The XP bars replay on first view; a skip lands them on the real progress.
	for i in 3:
		await process_frame
	_check(Fx.is_reduced() or Fx.busy(), "training results animate")
	Fx.skip_all()
	await process_frame
	var bars: Array = []
	_collect_bars(hub._content, bars)
	var bar_sum := 0.0
	for b in bars:
		bar_sum += b.value
	var xp_sum := 0.0
	for so in hub.season.user_team().org():
		xp_sum += Progression.xp_progress(so)[0]
	_check(not bars.is_empty() and is_equal_approx(bar_sum, xp_sum), "skipped training bars show real XP (%s vs %s)" % [bar_sum, xp_sum])
	var xp_after := 0
	for so in hub.season.user_team().roster:
		xp_after += so.xp + so.level * 100000
	hub.season.prepare_week()
	var xp_again := 0
	for so in hub.season.user_team().roster:
		xp_again += so.xp + so.level * 100000
	_check(xp_after == xp_again, "week doesn't train the user team twice")
	hub.page_stack.clear()
	hub.refresh()

	# The sim recap waits for a key press (covered by sim_recap_tests); a headless walk-through must not stop on it.
	hub.season.settings.viewer_recap = false
	# Play the season week by week through the hub.
	var guard := 0
	var saw_matchup := false
	var watched := false
	while hub.season.phase != Season.PHASE_OFFSEASON and guard < 50:
		hub.advance()
		await process_frame
		await _wait_loading(hub)
		guard += 1
		if hub._on_matchup_page():
			saw_matchup = true
			if not watched:
				watched = true
				var wk: int = hub.season.week
				var m: ScheduledMatch = hub.user_match_this_week()
				hub.watch_match(m)
				await process_frame
				_check(hub.viewer != null and not hub._root.visible, "live viewer open")
				for i in 30:
					await process_frame
				hub.viewer.sim_to_end()
				hub.viewer.finished.emit(hub.viewer.engine.result())
				await process_frame
				_check(hub.simming and _find_loading(hub) != null and not hub._root.visible, "loading screen after the watched match")
				await _wait_loading(hub)
				_check(hub.viewer == null and hub._root.visible, "viewer closed back to the hub")
				_check(m.is_played() and hub.season.week == wk + 1, "watched match recorded, week advanced")
		if guard == 2:
			await _extension_flow(hub)
		if guard == 3:
			await _visit_pages(hub, "midseason")
	_check(saw_matchup and watched, "Play Week opens the matchup screen")
	_check(hub.season.champion != null, "season finished with a champion")
	await _visit_news(hub)
	await _visit_pages(hub, "offseason")

	var player: Soldier = hub.season.user_team().roster[0]
	hub.open(player.full_name(), func(): return hub.pages.player(player))
	await process_frame
	_check(hub.go_back(), "back pops page")
	_check(not hub.go_back(), "back at tab root does nothing")

	# Facilities (issue #73): the fund ring, a 5-level bar per facility, and buying moves both.
	var fac_us: Team = hub.season.user_team()
	var fac_cash: float = hub.season.revenue.cash_of(fac_us)
	hub.season.revenue.cash[fac_us.abbrev] = 500000.0
	hub.open("Facilities", hub.club.facilities)
	await process_frame
	_check(_with_meta(hub._content, &"fund_ring").size() == 1, "facilities page shows the fund ring")
	var pips := _with_meta(hub._content, &"facility_pip_filled")
	var lv_sum := 0
	for fid in Facilities.IDS:
		lv_sum += Facilities.level(fac_us, fid)
	_check(pips.size() == Facilities.IDS.size() * Facilities.MAX_LEVEL and pips.filter(func(n): return n.get_meta(&"facility_pip_filled")).size() == lv_sum, "facility level bars match the levels")
	var buy_btn: Button = null
	for b in _with_meta(hub._content, &"facility_id"):
		if not b.disabled:
			buy_btn = b
			break
	_check(buy_btn != null, "an upgrade can be bought in the offseason")
	if buy_btn != null:
		var bid: StringName = buy_btn.get_meta(&"facility_id")
		var before_lvl := Facilities.level(fac_us, bid)
		var before_up := float(ClubPages.fund_breakdown(hub.season, fac_us)["upgrades"])
		buy_btn.pressed.emit()
		await process_frame
		var fb := ClubPages.fund_breakdown(hub.season, fac_us)
		_check(Facilities.level(fac_us, bid) == before_lvl + 1 and float(fb["upgrades"]) > before_up, "buying an upgrade raises the level and the ring's upgrades slice")
		_check(is_equal_approx(float(fb["total"]), float(fb["upkeep"]) + float(fb["bonuses"]) + float(fb["upgrades"]) + float(fb["left"])), "ring slices add up to the fund")
	hub.season.revenue.cash[fac_us.abbrev] = fac_cash
	hub.page_stack.clear()
	hub.refresh()
	await process_frame

	# Re-sign negotiation room: make a case, put an offer in, then walk away from the page.
	var talker: Soldier = hub.season.user_team().roster[1]
	talker.contract.years = 0
	hub.open_resign()
	await process_frame
	_check(_find_button(hub, "Negotiate") != null, "re-sign page has Negotiate")
	hub.pages.open_negotiation(talker)
	await process_frame
	var talks: Negotiation = hub.season.negotiations.get(talker.id)
	_check(talks != null and talks.is_open(), "negotiation started")
	var said := talks.talk.size()
	var sell := talks.arguments_in(Negotiation.SELL)
	if not sell.is_empty():
		_check(_press(hub, sell[0]["title"]), "sell argument button")
		await process_frame
	_check(_press(hub, "HARDBALL"), "hardball tab")
	await process_frame
	_check(_press(hub, "TACTICS"), "tactics tab")
	await process_frame
	_check(_press(hub, "Ask what it'll take") and not talks.revealed.is_empty(), "ask tactic")
	await process_frame
	_check(_press(hub, "[  ] No-trade clause"), "no-trade toggle")
	await process_frame
	_check(_press(hub, "Make Offer"), "make offer button")
	await process_frame
	_check(talks.talk.size() > said, "the table logs the exchange")
	if talks.is_open():
		_check(_press(hub, "Accept "), "accept button")
		await process_frame
		_check(talks.state == Negotiation.SIGNED or talks.offer_error(talks.demand(2), 2) != "", "accepting his number signs him")
	hub.page_stack.clear()
	hub.refresh()
	await process_frame

	hub.advance()  # offseason: re-sign window -> free agency
	await process_frame
	_check(hub.season.offseason_stage == Season.OFF_FREE_AGENCY, "re-sign window closed into free agency")
	var d: Draft = hub.season.draft
	var user: Team = hub.season.user_team()
	_check(not d.is_complete(), "the draft waits for free agency")
	for t in hub.season.league.teams:
		if t != user:
			_check(t.roster.size() <= Team.OFFSEASON_MAX, "AI at or under the offseason max")
	_check(not hub.season.league.free_agents.is_empty(), "free agent pool")
	var fa_target: Soldier = hub.season.league.free_agents[0]
	hub.pages.open_offer(fa_target)
	await process_frame
	await _visit_pages(hub, "free agency")
	hub.open("Draft Room", hub.pages.draft_room)
	await process_frame
	var pick_at := d.next_pick
	await create_timer(0.3).timeout
	_check(d.next_pick == pick_at, "no draft clock during free agency")
	var guard_fa := 0
	while hub.season.offseason_stage == Season.OFF_FREE_AGENCY and guard_fa < 10:
		hub.advance()
		await process_frame
		guard_fa += 1
	_check(hub.season.phase == Season.PHASE_OFFSEASON, "can't skip the draft")
	_check(hub.season.offseason_stage == Season.OFF_DRAFT, "free agency days finished into the draft")
	var before_draft := user.org().size()
	var my_picks: int = hub.season.trades.picks_of(hub.season, user).filter(func(a): return a["year"] == d.year).size()
	_check(d.is_started() and not d.is_complete(), "draft is open")
	hub.advance()  # blocked while picks remain
	await process_frame
	_check(hub.season.offseason_stage == Season.OFF_DRAFT, "advance blocked until the draft is done")
	# Draft clock: a CPU pick fires when its clock runs out; so does the user's (auto-pick).
	hub.open("Draft Room", hub.pages.draft_room)
	await process_frame
	var guard_clock := 0
	while not d.on_the_clock().user_controlled and guard_clock < 40:
		var at := d.next_pick
		hub.pages._clock_left = 0.05
		await create_timer(0.4).timeout
		_check(d.next_pick == at + 1, "CPU picks when the clock runs out")
		guard_clock += 1
	var user_before := user.green_team.size()
	hub.pages._clock_left = 0.05
	await create_timer(0.4).timeout
	_check(user.green_team.size() == user_before + 1, "user's clock expiring auto-picks")
	_check(_press(hub, "Sim to next pick") or d.on_the_clock().user_controlled, "sim to next pick button")
	await process_frame
	while not d.is_complete():
		if d.on_the_clock() == user:
			_check(_press(hub, "Draft"), "draft button")
		else:
			_check(_press(hub, "Sim "), "sim to pick button")
		await process_frame
	_check(user.org().size() == before_draft + my_picks, "user drafted %d (%d)" % [my_picks, user.org().size() - before_draft])
	await _visit_pages(hub, "post-draft")
	hub.advance()  # draft -> roster review
	await process_frame
	_check(hub.season.offseason_stage == Season.OFF_REVIEW, "roster review after the draft")
	await _visit_pages(hub, "roster review")
	while user.is_over_roster_limit():
		var cut: Soldier = user.bench().back()
		hub.pages.open_player(cut, 2)
		await process_frame
		_check(_press(hub, "Release"), "release button")
		await process_frame
		_check(_press(hub, "Confirm"), "confirm release")
		await process_frame
	_check(user.lineup.size() == 5, "user lineup intact after cuts")
	while hub.season.user_cap_error() != "" and user.roster.size() > Trades.MIN_ROSTER_OFFSEASON:
		hub.season.release_player(user, user.least_valuable())
	hub.advance()  # roster review -> training camp
	await process_frame
	_check(hub.season.offseason_stage == Season.OFF_CAMP, "roster review finished into training camp")
	var recap_steps: Array = hub.season.news.digest_steps(hub.season)
	_check(recap_steps == ["Re-signing", "FA Day 1", "FA Day 2", "FA Day 3", "Draft", "Roster Review"], "every offseason step has a recap, in order (%s)" % str(recap_steps))
	_check(hub._feed_items().any(func(it): return String(it["tag"]).begins_with("OFFSEASON RECAP")), "Home shows the latest recap card")
	for step in recap_steps:
		var st: String = step
		hub.open("Offseason Recap", func(): return hub.pages.offseason_recap(st))
		await process_frame
		_check(hub._content.get_child_count() > 0, "recap page builds: %s" % st)
		hub.go_back()
	hub.open_offseason_recap()
	await process_frame
	_check(hub.pages._recap_step == recap_steps[-1], "the recap card opens the latest step")
	hub.go_back()
	var drill_guy: Soldier = user.starters()[0]
	for x in user.starters():
		if not Camp.is_maxed(x, Stats.ACCURACY):
			drill_guy = x
			break
	var ovr_before := drill_guy.best_ovr()
	_check(hub.season.set_camp_focus(drill_guy, Stats.ACCURACY) == "", "user picked the accuracy focus")
	var res: Dictionary = hub.season.confirm_camp()
	_check(not res.is_empty() and res[drill_guy.id]["group"] == Stats.ACCURACY, "user camp trained the whole org")
	_check(hub.season.set_camp_focus(drill_guy, Stats.HANDLING) != "", "no changes once confirmed")
	_check(drill_guy.best_ovr() >= ovr_before, "camp doesn't lower OVR")
	hub.open("Camp Result", func(): return hub.pages.camp_result(drill_guy))
	await process_frame
	_check(hub._content.get_child_count() > 0, "camp result page builds")
	hub.go_back()
	# Watch the scrimmage in the 3D viewer: no broadcast intro, plain final card, then the result page.
	var wsplit := Scrimmage.balanced_split(user)
	var wm: ScheduledMatch = hub.season.scrimmage_match(wsplit[0], wsplit[1])
	hub.watch_scrimmage(wm)
	for i in 10: await process_frame
	_check(hub.viewer is MatchViewer3D and (hub.viewer as MatchViewer3D).intro == null, "scrimmage viewer opens with no broadcast intro")
	(hub.viewer as MatchViewer3D).sim_to_end()
	for i in 10: await process_frame
	(hub.viewer as MatchViewer3D).continue_from_card()
	for i in 5: await process_frame
	_check(hub.viewer == null and not hub.season.camp.scrimmage.is_empty(), "watching the scrimmage records it")
	_check(hub.page_stack[-1]["title"] == "Scrimmage Result", "the result page opens after the viewer")
	hub.go_back()
	await _visit_pages(hub, "training camp")
	hub.advance()  # start next season (the plan is already confirmed)
	await process_frame
	_check(hub.simming and _find_loading(hub) != null, "loading screen for the new season")
	await _wait_loading(hub)
	for t in hub.season.league.teams:
		if t != user:
			_check(hub.season.camp.is_confirmed(t), "AI %s ran camp" % t.abbrev)
	_check(hub.season.year == 2027 and hub.season.phase == Season.PHASE_REGULAR, "next season started")
	_check(hub.season.draft.year == 2027 and hub.season.draft.scout_points == Draft.POINTS_PER_WEEK, "new draft class")
	await _visit_pages(hub, "new season")

	app.open_debug()
	await process_frame
	_check(app.debug_layer != null, "debug tools open")
	app.close_debug()
	await process_frame
	app.show_title()
	await process_frame

	print("Franchise smoke: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


## Issue #82: sub-tab bars on Team / Personnel / League, per-tab memory, to-do jumps with Back to Home.
## Home is three columns: to-dos | week card | news pane, with the week actions pinned in the bottom-right footer.
func _home_layout(hub) -> void:
	var col: Node = hub._content.find_child("MatchColumn", true, false)
	var card: Node = hub._content.find_child("WeekCard", true, false)
	var acts: Node = hub._content.find_child("CardActions", true, false)
	var feed: Node = hub._content.find_child("HomeFeed", true, false)
	var todo: Node = hub._content.find_child("TodoColumn", true, false)
	_check(col != null and card != null and acts != null and feed != null and todo != null, "Home has to-dos, week card, actions and news")
	if col == null or card == null or acts == null or feed == null or todo == null:
		return
	var top: Node = col.get_parent()
	_check(todo.get_parent() == top and col.get_parent() == top and feed.get_parent() == top and todo.get_index() < col.get_index() and col.get_index() < feed.get_index(),
		"Home columns: to-dos | match card | news")
	_check(card.get_parent() == col and acts.get_parent() != col, "actions are pinned in the bottom-right footer, not inside the week card column (UI button standard)")
	_check(acts.find_child("PlayButton", true, false) != null and card.find_child("PlayButton", true, false) == null, "Play button is in the footer, not the card")
	_check(card.find_child("WeekPrev", true, false) != null and card.find_child("WeekNext", true, false) != null, "week arrows stay in the card header")
	_check(card.custom_minimum_size == hub.CARD_SIZE and feed.custom_minimum_size == hub.FEED_SIZE, "card and news pane are fixed size")
	_check(feed.find_children("*", "GridContainer", true, false).is_empty(), "news lists one item per row")


func _subtab_flow(hub) -> void:
	var tabs: Dictionary = hub.Tab
	_check(hub.TABS == ["Home", "Team", "Personnel", "League", "Club", "Settings"], "Personnel sits before League")
	_check(hub.TABS[tabs["PERSONNEL"]] == "Personnel" and hub.TABS[tabs["LEAGUE"]] == "League", "tab IDs match the bar")
	for t in ["TEAM", "PERSONNEL", "LEAGUE"]:
		hub.select_tab(tabs[t])
		await process_frame
		_check(hub._content.find_child("SubTabs", true, false) != null, "%s pane has a sub-tab bar" % t)
		_check(hub._content.find_child("%sPrev" % t.capitalize(), true, false) == null, "%s pane has no arrows" % t)
	hub.select_tab(tabs["LEAGUE"])
	await process_frame
	_check(hub.cycle_subtab(1) and hub.league_view == 1, "3 / RT steps the League sub-tab")
	hub.select_tab(tabs["TEAM"])
	await process_frame
	_check(hub.cycle_subtab(-1) and hub.team_view == hub.TEAM_VIEWS.size() - 1, "1 / LT wraps the Team sub-tab")
	hub.select_tab(tabs["LEAGUE"])
	await process_frame
	_check(hub.league_view == 1, "League remembers its sub-tab")
	hub.cycle_subtab(-1)
	hub.select_tab(tabs["HOME"])
	_check(not hub.cycle_subtab(1), "Home has no sub-tabs")
	# Lineup badge when a starter is hurt.
	var starter: Soldier = hub.season.user_team().starters()[0]
	var weeks: int = starter.injury_weeks
	starter.injury_weeks = 2
	hub.select_tab(tabs["TEAM"])
	await process_frame
	var lineup_tab: Node = hub._content.find_child("SubTabLineup", true, false)
	_check(lineup_tab != null and lineup_tab.get_meta(&"subtab_badge", "") == "!", "Lineup sub-tab flags a hurt starter")
	# The Adjust Lineup to-do opens Team > Lineup; Esc / B lands back on Home.
	hub.team_view = 0
	hub.select_tab(tabs["HOME"])
	await process_frame
	var todo: Button = null
	for b in hub._content.find_children("*", "Button", true, false):
		for l in b.find_children("*", "Label", true, false):
			if l.text.to_upper().ends_with("ADJUST LINEUP"):
				todo = b
	_check(todo != null, "Adjust Lineup to-do on Home")
	if todo != null:
		todo.pressed.emit()
		await process_frame
		_check(hub.tab_index == tabs["TEAM"] and hub.team_view == 1 and hub.page_stack.is_empty(), "Adjust Lineup opens the Team > Lineup sub-tab")
		_check(hub._content.find_child("BackToHome", true, false) != null, "Back to Home button shown")
		_check(hub.go_back() and hub.tab_index == tabs["HOME"], "Esc / B returns to Home")
		await process_frame
		_check(hub._content.find_child("BackToHome", true, false) == null and not hub.go_back(), "back on Home's to-do list")
	starter.injury_weeks = weeks
	hub.open_subtab(tabs["PERSONNEL"], "Trades")
	await process_frame
	_check(hub.personnel_view == 1 and hub.return_home, "Trade Offers to-do opens Personnel > Trades")
	hub.select_tab(tabs["LEAGUE"])
	_check(not hub.return_home and not hub.go_back(), "switching tabs drops the Back to Home shortcut")
	hub.select_tab(tabs["HOME"])
	await process_frame


func _wait_loading(hub) -> void:
	while hub.simming:
		await process_frame
	await process_frame
	_check(_find_loading(hub) == null or _find_loading(hub).is_queued_for_deletion(), "loading screen removed")


func _find_loading(hub) -> LoadingScreen:
	for c in hub.get_children():
		if c is LoadingScreen and not c.is_queued_for_deletion():
			return c
	return null


## In-season extension: Personnel card -> Extensions page -> negotiation room -> sleep on it -> agree.
func _extension_flow(hub) -> void:
	var user: Team = hub.season.user_team()
	var guy: Soldier = user.roster[2]
	guy.contract.years = 1
	guy.clear_extension()
	guy.ext_walked_year = 0
	hub.open_extensions()
	await process_frame
	# Extensions live in the Personnel > Contracts > Re-sign mode now, not a pushed page.
	_check(hub.tab_index == hub.Tab.PERSONNEL and hub.page_stack.is_empty() and hub.personnel_view == 0
		and hub._pers_mode.get(0, 0) == 1, "extensions open inside Personnel > Contracts > Re-sign")
	_check(_find_button(hub, "Negotiate") != null, "extensions page has Negotiate")
	hub.pages.open_negotiation(guy)
	await process_frame
	var talks: Negotiation = hub.season.negotiations.get(guy.id)
	_check(talks != null and talks.extension and talks.is_open(), "extension talks started")
	_check(_press(hub, "TACTICS"), "extension tactics tab")
	await process_frame
	_check(_press(hub, "Sleep on it") and talks.is_resting(), "sleep on it pauses extension talks")
	await process_frame
	_check(_find_button(hub, "Back to Re-sign") != null, "resting room offers a way back")
	hub.season.week += 1
	_check(hub.season.negotiation(user, guy) == talks and talks.can_act(), "talks resume next week")
	hub.season.week -= 1
	talks.patience = Negotiation.MAX_PATIENCE
	var yrs := Contracts.preferred_years(guy)
	if talks.offer_error(talks.demand(yrs), yrs) == "":
		talks.accept(yrs)
		_check(guy.has_extension(), "extension agreed")
		hub.open_extensions()
		await process_frame
		hub.open(guy.full_name(), func(): return hub.pages.player(guy))
		await process_frame
	hub.page_stack.clear()
	hub.refresh()
	await process_frame


## Opens every Weekly News issue, checks the tag chips and name links build, and clicks a linked name.
func _visit_news(hub) -> void:
	var nr: Newsroom = hub.season.newsroom
	var clicked := false
	for i in nr.count():
		hub.open_news(i)
		await process_frame
		_check(hub._content.get_child_count() > 0, "news issue %d builds" % i)
		if not clicked:
			for label in _rich_labels(hub._content):
				if label.text.contains("[url="):
					var start: int = label.text.find("[url=") + 5
					label.meta_clicked.emit(label.text.substr(start, label.text.find("]", start) - start))
					await process_frame
					_check(hub.go_back(), "a linked name opens a page that goes back")
					clicked = true
					break
		hub.go_back()
	_check(clicked, "some issue links a player name")


func _rich_labels(node: Node) -> Array:
	var out: Array = []
	if node is RichTextLabel:
		out.append(node)
	for c in node.get_children():
		out.append_array(_rich_labels(c))
	return out


func _visit_pages(hub, phase: String) -> void:
	var all_tiles: Array = hub._todo_tiles(hub.season.user_team())
	var fac_tiles := all_tiles.filter(func(t): return t.has_meta(&"facilities_todo"))
	_check(fac_tiles.size() == (1 if hub.season.phase == Season.PHASE_OFFSEASON else 0), "Home facilities to-do only in the offseason (%s)" % phase)
	for t in all_tiles:
		t.free()
	var p = hub.pages
	var builders := {
		"standings": p.standings, "schedule": p.schedule, "roster": p.roster, "progression": p.progression,
		"lineup": p.lineup, "training": p.training, "team_stats": p.team_stats,
		"leaders": func(): return hub.stats_pages.leaders(),
		"leaders_career_playoffs": func():
			hub.stats_pages.scope = StatRegistry.SCOPE_CAREER
			hub.stats_pages.phase = StatRegistry.PHASE_PLAYOFFS
			var c: Control = hub.stats_pages.leaders()
			hub.stats_pages.scope = StatRegistry.SCOPE_SEASON
			hub.stats_pages.phase = StatRegistry.PHASE_COMBINED
			return c,
		"leaders_season_regular": func():
			hub.stats_pages.phase = StatRegistry.PHASE_REGULAR
			var c: Control = hub.stats_pages.leaders()
			hub.stats_pages.phase = StatRegistry.PHASE_COMBINED
			return c,
		"leaders_teams": func():
			hub.stats_pages.teams_view = true
			var c: Control = hub.stats_pages.leaders()
			hub.stats_pages.phase = StatRegistry.PHASE_PLAYOFFS
			var d: Control = hub.stats_pages.leaders()
			hub.stats_pages.teams_view = false
			hub.stats_pages.phase = StatRegistry.PHASE_COMBINED
			c.add_child(d)
			return c,
		"playoffs": p.playoffs, "news": p.news, "sim_options": p.sim_options,
		"injuries": p.injuries, "scouting": p.scouting, "draft_room": p.draft_room, "mock_draft": p.mock_draft,
		"awards": p.awards, "teams": p.teams, "free_agents": p.free_agents, "contracts": p.contracts,
		"resign": p.resign, "extensions": p.extensions, "retirements": p.retirements, "offer": p.offer,
		"legacy_champions": func():
			hub.legacy_pages.tab = "champions"
			return hub.legacy_pages.legacy(),
		"legacy_awards": func():
			hub.legacy_pages.tab = "awards"
			return hub.legacy_pages.legacy(),
		"legacy_records": func():
			hub.legacy_pages.tab = "records"
			hub.legacy_pages.records_team = ""
			return hub.legacy_pages.legacy(),
		"legacy_records_playoffs": func():
			hub.legacy_pages.tab = "records"
			hub.legacy_pages.records_phase = StatRegistry.PHASE_PLAYOFFS
			var c: Control = hub.legacy_pages.legacy()
			hub.legacy_pages.records_phase = StatRegistry.PHASE_COMBINED
			return c,
		"legacy_match_record_page": func():
			var stat: Dictionary = StatRegistry.SINGLE_MATCH[0]
			return hub.legacy_pages.record_page(stat, Records.single_matches(hub.season, stat), "match"),
		"legacy_records_franchise": func():
			hub.legacy_pages.tab = "records"
			hub.legacy_pages.records_team = hub.season.user_team().abbrev
			var c: Control = hub.legacy_pages.legacy()
			hub.legacy_pages.records_team = ""
			return c,
		"legacy_record_page": func():
			var top := Records.player_seasons(hub.season, Records.PLAYER_STATS[0])
			return hub.legacy_pages.record_page(Records.PLAYER_STATS[0], top, "season"),
		"legacy_callsigns": func():
			hub.legacy_pages.tab = "callsigns"
			return hub.legacy_pages.legacy(),
		"legacy_callsign_proposals": func():
			var lg: League = hub.season.league
			var so: Soldier = hub.season.user_team().roster[0]
			var entry := {"callsign": so.callsign, "soldier": so, "team": hub.season.user_team(), "year": hub.season.year, "seasons": 7, "honors": ["2030 Season MVP"]}
			lg.callsign_proposals.append(entry)
			lg.retired_callsigns.append(entry)
			var c: Control = hub.legacy_pages.callsign_proposals()
			var banner: Control = hub.legacy_pages.banner_row(hub.season.user_team())
			lg.callsign_proposals.erase(entry)
			lg.retired_callsigns.erase(entry)
			if banner != null:
				banner.free()
			return c,
		"legacy_hall": func():
			hub.legacy_pages.tab = "hall"
			return hub.legacy_pages.legacy(),
		"legacy_hall_class": func():
			var s: Season = hub.season
			var so: Soldier = s.league.teams[1].roster[0]
			var entry := {"soldier": so, "year": s.year, "score": 70.0, "club": s.league.teams[1], "honors": ["2030 Season MVP"]}
			s.hall_of_fame.append(entry)
			var c: Control = hub.legacy_pages.legacy()
			p._player_tab = 4
			var card: Control = p.player(so)
			p._player_tab = 0
			s.hall_of_fame.erase(entry)
			card.free()
			return c,
		"legacy_season": func():
			if hub.season.history.is_empty():
				return Control.new()
			return hub.legacy_pages.season_page(hub.season.history[-1]),
		"other_roster": func(): return p.team_roster(hub.season.league.teams[1]),
		"signings": func(): return p.signings("Test", hub.season.fa.history.slice(-5)),
		"training_camp": p.training_camp, "league_stats": p.league_stats, "negotiate": p.negotiate,
		"trade_center": p.trade_center, "trade_offers": p.trade_offers, "trade_block": p.trade_block, "league_block": p.league_block, "trade_hub": p.trade_hub, "trade_log": p.trade_log,
		"trade_center_deal": func():
			var ai: Team = p._ai_teams()[0]
			p._trade_partner = ai
			p._trade_get = [Trades.player_asset(ai.roster[0])]
			p._trade_give = hub.season.trades.picks_of(hub.season, hub.season.user_team()).slice(0, 1)
			var c: Control = p.trade_center()
			p._trade_give = []
			p._trade_get = []
			return c,
		"other_player_card": func():
			p._player_tab = 0
			return p.player(hub.season.league.teams[1].roster[0] if hub.season.league.teams[1] != hub.season.user_team() else hub.season.league.teams[2].roster[0]),
	}
	for tab in p.PLAYER_TABS.size():
		var ti: int = tab
		var ps: Soldier = hub.season.user_team().roster[0]
		builders["player_tab_%d" % ti] = func():
			p._player_tab = ti
			return p.player(ps)
	builders["player_stats_career"] = func():
		p._player_tab = 3
		p._stats_season = false
		var c: Control = p.player(hub.season.user_team().roster[0])
		p._stats_season = true
		return c
	builders["training_camp_plan"] = func(): return p.training_camp()
	builders["camp_result"] = func(): return p.camp_result(hub.season.user_team().roster[0])
	var recap_draft: Draft = hub.season.draft if hub.season.draft.is_complete() else (hub.season.past_drafts[-1] if not hub.season.past_drafts.is_empty() else null)
	if recap_draft != null:
		builders["draft_recap"] = func(): return p.draft_recap(recap_draft)
	if not hub.season.draft.news.is_empty():
		var np: Prospect = hub.season.draft.news[-1]["prospect"]
		builders["news_prospect"] = func(): return p.prospect(np)
	if not hub.season.league.free_agents.is_empty():
		var fa_s: Soldier = hub.season.league.free_agents[0]
		builders["fa_player"] = func(): return p.player(fa_s)
	if not hub.season.retirements.is_empty():
		var r_s: Soldier = hub.season.retirements[0]["soldier"]
		builders["retired_player"] = func(): return p.player(r_s)
	builders["news_archive"] = p.news_archive
	for ni in [0, hub.season.newsroom.count() - 1]:
		var nii: int = ni
		builders["news_article_%d" % nii] = func(): return p.news_article(nii)
	p.retire_scope_team = false
	for key in builders:
		hub.open(key, builders[key])
		await process_frame
		_check(hub._content.get_child_count() > 0, "%s page builds (%s)" % [key, phase])
		hub.go_back()
	# Combined League > Teams tab: one table of every team, each sort key rebuilds it, and a row opens that team.
	hub.open("Teams", p.teams)
	await process_frame
	var tbl := _find_table_rows(hub._content)
	_check(tbl >= hub.season.league.teams.size(), "Teams tab lists every team (%s)" % phase)
	for k in [&"name", &"ovr", &"w", &"best", &"pay", &"rank"]:
		p._set_sort(&"teams_all", k)
		hub.open("Teams", p.teams)
		await process_frame
		_check(hub._content.get_child_count() > 0, "Teams tab sorts by %s (%s)" % [k, phase])
	p._sort.erase(&"teams_all")
	var other: Team = hub.season.league.teams[1]
	hub.open(other.name, func(): return p.team_roster(other))
	await process_frame
	_check(hub._content.get_child_count() > 0 and hub.page_stack.size() > 0, "opening a team from Teams shows its roster with a way back (%s)" % phase)
	hub.go_back()
	_check(hub.page_stack.is_empty() or hub.page_stack[-1]["title"] != other.name, "going back leaves the team page (%s)" % phase)
	hub.select_tab(hub.Tab.LEAGUE)
	hub._pick_league_view(hub.LEAGUE_VIEWS.find("Teams"))
	await process_frame
	_check(hub._league_box.find_child("LeaguePaneScroll", true, false) != null, "League > Teams view builds (%s)" % phase)
	hub.select_tab(0)
	for w in [1, hub.season.week, hub.season.total_weeks()]:
		hub.open("Scores", func(): return p.scores(w))
		await process_frame
		hub.go_back()
	var banner_checked := false
	for m in hub.season.matches_for(hub.season.user_team()):
		var mm = m
		if mm.is_played() and not banner_checked and mm.records.is_empty():
			# A recap shows the records its match broke: one for a player, one for a team streak.
			banner_checked = true
			mm.records = [
				{"stat": "kills", "label": "Kills in a match", "noun": "kills", "fmt": "int", "phase": "playoffs", "value": 31.0, "id": 1, "name": "A Soldier", "team": "ABC", "previous": {"value": 29.0, "name": "B Soldier", "year": 2030}},
				{"stat": "win_streak", "label": "Longest win streak", "noun": "straight wins", "fmt": "int", "phase": "combined", "value": 9.0, "id": -1, "name": "Empire", "team": "NYE", "previous": {}}]
			hub.open("m", func(): return p.recap(mm))
			await process_frame
			_check(hub._content.get_child_count() > 0, "recap with record banners builds (%s)" % phase)
			hub.go_back()
			mm.records = []
		hub.open("m", func(): return p.recap(mm) if mm.is_played() else p.preview(mm))
		await process_frame
		hub.go_back()
	for i in hub.TABS.size():
		hub.select_tab(i)
		await process_frame
	hub.select_tab(0)


## Presses the first enabled button in the current page whose text starts with `prefix`.
func _collect_bars(n: Node, out: Array) -> void:
	if n is ProgressBar:
		out.append(n)
	for c in n.get_children():
		_collect_bars(c, out)


func _press(hub, prefix: String) -> bool:
	var b := _find_button(hub._content, prefix)
	if b == null:
		return false
	b.pressed.emit()
	return true


func _find_button(n: Node, prefix: String) -> Button:
	if n is Button and not n.disabled and (n as Button).text.begins_with(prefix):
		return n
	for c in n.get_children():
		var found := _find_button(c, prefix)
		if found != null:
			return found
	return null


func _with_meta(n: Node, key: StringName) -> Array:
	var out := []
	if n.has_meta(key):
		out.append(n)
	for c in n.get_children():
		out.append_array(_with_meta(c, key))
	return out


func _check(cond: bool, msg: String) -> void:
	if not cond:
		ok = false
		printerr("  FAIL: ", msg)


## Rows in the first table-like VBox under `n`: the largest direct child count of any container.
func _find_table_rows(n: Node) -> int:
	var best := 0
	for c in n.get_children():
		best = maxi(best, c.get_child_count())
		best = maxi(best, _find_table_rows(c))
	return best
