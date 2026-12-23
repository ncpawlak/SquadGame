extends SceneTree
## Headless smoke test for player mode's hub: the player Home, Career tab, pages, a week and an offseason.
##   godot --headless --path . --script res://tests/player_hub_smoke.gd

var ok := true


func _check(cond: bool, msg: String) -> void:
	if not cond:
		ok = false
		printerr("  FAIL: ", msg)


func _init() -> void:
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await process_frame

	# A player-mode season past the draft.
	var season := Season.new_franchise(8080)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.settings.viewer_recap = false  # the post-game recap waits for a click when the user's match is simmed; this test never clicks
	season.player_archetype = &"sniper"
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[0], 1, &"sniper")
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(&"sniper")
	for g in Combine.DRILL_ORDER:
		var sc := {}
		for t in Combine.drill_tasks(g):
			sc[t["stat"]] = 0.9
		season.player_combine.record_try(g, sc)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	PlayerDraft.begin(season)
	PlayerDraft.run(season)
	if PlayerFreeAgency.is_free_agent(season):
		PlayerFreeAgency.sign_best(season)
	app.season = season
	app.show_player_landing()
	await process_frame
	var begin: Button = null
	for b in app.screen.find_children("*", "Button", true, false):
		if b.text == "Sign and report to camp":
			begin = b
	_check(begin != null, "landing has a begin button")
	begin.pressed.emit()
	await process_frame
	await process_frame
	var hub = app.screen
	_check(hub.has_method("advance"), "begin opens the hub")

	# Tabs: manager tabs are hidden; Team is renamed Career.
	_check(hub.visible_tabs() == [hub.Tab.HOME, hub.Tab.TEAM, hub.Tab.LEAGUE, hub.Tab.SETTINGS], "player mode shows four tabs")
	_check(hub.tab_label(hub.Tab.TEAM) == "Career", "Team tab is renamed Career")
	var labels: Array = []
	for b in hub._tab_bar.get_children():
		if b is Button:
			labels.append(b.text)
	# The bar also carries the help button ("?", last) next to the four tabs.
	_check(labels == ["HOME", "CAREER", "LEAGUE", "SETTINGS", "?"], "tab bar shows %s" % [labels])
	var help_btn: Button = hub._tab_bar.get_child(hub._tab_bar.get_child_count() - 1) as Button
	_check(help_btn != null and help_btn.text == "?" and help_btn.tooltip_text == "Help (F1)", "the help button ends the bar")
	for i in hub.visible_tabs():
		hub.select_tab(i)
		await process_frame
		_check(hub._content.get_child_count() > 0, "tab %s builds" % hub.tab_label(i))
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	_check(hub.tab_index == hub.Tab.HOME, "home selected")
	var col: Node = hub._content.find_child("TodoColumn", true, false)
	_check(col != null, "player home has its left column")
	var texts: Array = []
	for l in hub._content.find_children("*", "Label", true, false):
		texts.append(l.text)
	_check(texts.any(func(t): return String(t).to_lower() == "your news"), "home has a Your News pane and no league news: %s" % [texts.slice(0, 12)])
	var head_texts: Array = []
	for l in hub._header.find_children("*", "Label", true, false):
		head_texts.append(l.text)
	_check(head_texts.any(func(t): return "ZZYZX" in t), "the header names the player: %s" % [head_texts])
	_check(not head_texts.any(func(t): return t == season.user_team().name.to_upper()), "the header should not lead with the team name")
	hub.cycle_tab(1)
	_check(hub.tab_index == hub.Tab.TEAM, "tab cycling goes Home -> Career")
	hub.cycle_tab(1)
	hub.cycle_tab(1)
	hub.cycle_tab(1)
	_check(hub.tab_index == hub.Tab.HOME, "tab cycling wraps over the four tabs")

	# Pages.
	for pg in [["My Player", hub.player_ui.my_player], ["Game Log", hub.player_ui.game_log], ["Contract", hub.player_ui.contract]]:
		hub.open(pg[0], pg[1])
		await process_frame
		_check(hub._content.get_child_count() > 0, "%s page builds" % pg[0])
		hub.go_back()
	# Spend skill points and change training from My Player.
	var p: Soldier = season.player
	p.skill_points = 30
	for g in Stats.UPGRADABLE_GROUPS:
		p.group_caps[g] = 99
	hub.open("My Player", hub.player_ui.my_player)
	await process_frame
	var before := p.skill_points
	var stats_before := p.stats.duplicate()
	for b in hub._content.find_children("*", "Button", true, false):
		if not b.disabled and b.custom_minimum_size.y == 86:
			b.pressed.emit()
			break
	await process_frame
	_check(hub.page_stack[-1]["title"] == "Place Skill Points", "clicking a group opens the placement page")
	_check(p.skill_points == before, "opening placement spends nothing")
	var page: Control = hub._content
	_check(page.find_child("OvrPreview", true, false) != null and page.find_child("GroupPreview", true, false) != null,
		"placement previews OVR and the group rating")
	_check(String((page.find_child("OvrPreview", true, false) as Label).text).contains("no change"), "nothing placed: OVR shows no change")
	var more := page.find_child("UpgradesMore", true, false) as Button
	_check(more != null and not more.disabled, "with 30 SP he can buy more than one upgrade")
	more.pressed.emit()
	await process_frame
	var groups_before := {}
	for g in Stats.UPGRADABLE_GROUPS:
		groups_before[g] = p.group_rating(g)
	# Place the points one at a time on the first stat that still has room, then confirm.
	var guard := 0
	while guard < 40:
		guard += 1
		var plus: Button = null
		for b in hub._content.find_children("*", "Button", true, false):
			if b.text == "+" and not b.disabled:
				plus = b
				break
		if plus == null:
			break
		plus.pressed.emit()
		await process_frame
	var confirm: Button = null
	for b in hub._content.find_children("*", "Button", true, false):
		if b.text == "Confirm":
			confirm = b
	_check(confirm != null and not confirm.disabled, "confirm unlocks once every point is placed")
	confirm.pressed.emit()
	await process_frame
	_check(p.skill_points < before, "confirming spends the skill points")
	var changed := 0
	for st in p.stats:
		changed += int(p.stats[st]) - int(stats_before[st])
	_check(changed > 0, "the placed points landed on the ratings")
	var rose_two := false
	for g in groups_before:
		rose_two = rose_two or p.group_rating(g) == int(groups_before[g]) + 2
	_check(rose_two, "two upgrades in one go raise the group by 2")
	_check(hub.page_stack[-1]["title"] == "My Player", "confirming returns to My Player")

	# The weekly plan: nothing is set at first; raise practice and study, then confirm.
	_check(not p.plan_confirmed and p.plan.is_empty(), "the plan starts blank")
	hub.player_ui.open_plan(false)
	await process_frame
	for lbl in ["PRACTICE", "STUDY SESSION"]:
		for n in 2:
			for row in hub._content.find_children("*", "HBoxContainer", true, false):
				var name_label := row.get_child(0) as Label
				if name_label != null and name_label.text == lbl:
					var up: Button = row.get_child(3) as Button
					if up != null and not up.disabled:
						up.pressed.emit()
			await process_frame
	var confirm_plan: Button = null
	for b in hub._content.find_children("*", "Button", true, false):
		if b.text == "Confirm plan":
			confirm_plan = b
	_check(confirm_plan != null, "the plan page has a confirm button")
	confirm_plan.pressed.emit()
	await process_frame
	_check(p.plan_confirmed and WeeklyPlan.level(p.plan, WeeklyPlan.PRACTICE) == 2 and WeeklyPlan.level(p.plan, WeeklyPlan.STUDY) == 2, "the confirmed plan is practice 2 + study 2: %s" % [p.plan])
	hub.page_stack.clear()
	hub._show_current()

	# A week: the grade shows up on Home.
	var w0 := season.week
	hub.sim_week()
	while hub.simming:
		await process_frame
	await process_frame
	_check(season.week == w0 + 1, "a week was played")
	_check(season.player_log.size() == 1, "one log entry after a week, got %d" % season.player_log.size())
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	_check(hub._content.get_child_count() > 0, "home rebuilds after a week")
	hub.open("Game Log", hub.player_ui.game_log)
	await process_frame
	_check(hub._content.get_child_count() > 0, "game log with a game builds")
	hub.go_back()

	# The offseason runs itself.
	season.sim_to_end_of_season()
	hub.page_stack.clear()
	hub._build_header()
	hub._build_tabs()
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	_check(hub._advance_text().begins_with("START"), "advance offers the next season")
	var year := season.year
	# No camp plan yet: the first advance opens the camp plan screen and stays in the offseason.
	_check(not season.player.camp_plan_confirmed, "the camp plan starts blank")
	hub.advance()
	await process_frame
	_check(season.year == year and season.phase == Season.PHASE_OFFSEASON, "a blank camp plan pauses the advance")
	_check(hub.page_stack[-1]["title"] == "Camp Plan", "the camp plan page opened")
	# Set one (4 practice + 4 study) and advance again.
	season.player.camp_plan = {WeeklyPlan.PRACTICE: 4, WeeklyPlan.STUDY: 4}
	season.player.camp_plan_confirmed = true
	hub.advance()
	while hub.simming:
		await process_frame
	await process_frame
	await process_frame
	if season.phase == Season.PHASE_OFFSEASON:
		# A group at its ceiling opens the cap raise page first; advancing again skips it.
		hub.advance()
		while hub.simming:
			await process_frame
		await process_frame
		await process_frame
	_check(season.year == year + 1 and season.phase == Season.PHASE_REGULAR, "the next season started (year %d phase %s)" % [season.year, season.phase])
	_check(season.user_team().org().has(season.player), "the player is still with his club")
	_check(hub._content.get_child_count() > 0, "home builds in the new season")

	# Hall of Fame path, milestones and recap pages, and the Home card.
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	var htexts: Array = []
	for l in hub._content.find_children("*", "Label", true, false):
		htexts.append(l.text)
	_check(htexts.any(func(t): return String(t).to_lower() == "hall of fame"), "home has a Hall of Fame card: %s" % [htexts.slice(0, 16)])
	for pg in [["Hall of Fame Path", hub.player_ui.hof_path], ["Milestones", hub.player_ui.milestones], ["Career Recap", hub.player_ui.career_recap], ["Retire", hub.player_ui.retire_page]]:
		hub.open(pg[0], pg[1])
		await process_frame
		_check(hub._content.get_child_count() > 0, "%s page builds" % pg[0])
		hub.go_back()
	hub.select_tab(hub.Tab.TEAM)
	await process_frame
	var tile_titles: Array = []
	for b in hub._content.find_children("*", "Button", true, false):
		for l in b.find_children("*", "Label", true, false):
			tile_titles.append(l.text)
	for want in ["Hall of Fame Path", "Milestones", "Career Recap", "Retire"]:
		_check(tile_titles.any(func(t): return String(t).to_lower() == want.to_lower()), "Career tab has a %s tile" % want)
	_check(not season.player_milestones.is_empty(), "milestones were recorded over two seasons")

	# Retire in the offseason (the page refuses mid-season) and wait for the vote.
	_check(PlayerLegacy.retire_error(season) != "", "cannot retire mid-season")
	season.sim_to_end_of_season()
	hub.page_stack.clear()
	hub._build_header()
	hub._build_tabs()
	hub.open("Retire", hub.player_ui.retire_page)
	await process_frame
	var retire_btn: Button = null
	for b in hub._content.find_children("*", "Button", true, false):
		if b.text == "Retire from the game":
			retire_btn = b
	_check(retire_btn != null, "the retire page offers a button in the offseason")
	retire_btn.pressed.emit()
	await process_frame
	await process_frame
	_check(PlayerLegacy.retired(season), "the player retired")
	var head2: Array = []
	for l in hub._header.find_children("*", "Label", true, false):
		head2.append(l.text)
	_check(head2.any(func(t): return "RETIRED" in t), "the header says retired: %s" % [head2])
	hub.page_stack.clear()
	hub.select_tab(hub.Tab.HOME)
	await process_frame
	var rtexts: Array = []
	for l in hub._content.find_children("*", "Label", true, false):
		rtexts.append(l.text)
	_check(rtexts.any(func(t): return String(t).to_lower() == "retired"), "home shows the retired panel")
	hub.wait_for_vote()
	while hub.simming:
		await process_frame
	await process_frame
	var verdict := PlayerLegacy.verdict(season)
	_check(verdict == &"inducted" or verdict == &"not_inducted", "the vote happened: %s" % verdict)
	_check(season.year >= PlayerLegacy.vote_year(season), "the league reached the vote year")
	_check(hub._content.get_child_count() > 0, "recap page open after the vote")

	print("Player hub smoke: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
