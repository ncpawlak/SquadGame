extends SceneTree
## UI button placement audit (docs/ui-button-standard.md). Opens screens and fails if a navigation button sits
## outside its standard zone:
##   LEAVE   (< Back, Cancel, Close)     top-left, or the bottom-right footer / dialog row
##   FORWARD (Continue, Confirm, Play..) bottom-right only, pinned to the bottom edge
## Prints every violation. Known, accepted ones go in ALLOW (screen|label) with a reason.
##   godot --headless --path . --script res://tests/nav_audit.gd      (NAV_VERBOSE=1 lists every button checked)
## Exits 1 on any violation that is not allowed.

const W := 1600.0
const H := 900.0
const LEAVE_WORDS := ["back", "cancel", "close", "exit", "leave", "quit", "dismiss"]
const FORWARD_WORDS := ["continue", "confirm", "next task", "finish", "begin", "enter the", "lock in", "play", "done", "accept", "start ", "sign with", "propose", "watch"]
## "screen|button text" -> reason it is allowed to stay where it is.
const ALLOW := {
	"help popup|< Close": "a floating panel: Close is top-left of the panel, like Back on a screen",
	"camp confirm modal|Cancel": "a centred dialog: Cancel sits left of the confirm button in the dialog's own row",
}

var bad: Array = []
var seen := 0
var screens := 0


func _init() -> void:
	# Headless windows have no real size: lay the game out at its 1600x900 design resolution.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(int(W), int(H))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await _frames(3)
	root.size = Vector2i(int(W), int(H))
	await _frames(3)
	await _front_end(app)
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	await _frames(3)
	await _hub(app.screen)
	await _player_mode(app)
	await _free_agency(app)
	print("nav audit: %d screens, %d nav buttons checked, %d violations" % [screens, seen, bad.size()])
	for b in bad:
		print("  VIOLATION  ", b)
	quit(1 if not bad.is_empty() else 0)


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _front_end(app) -> void:
	app.show_title()
	await _frames()
	_audit("title", app)
	app.show_mode("franchise")
	await _frames()
	_audit("mode franchise", app)
	app.show_mode("career")
	await _frames()
	_audit("mode career", app)
	app.show_settings()
	await _frames()
	_audit("settings", app)
	app.show_mode_select()
	await _frames()
	_audit("mode select", app)
	app.show_team_select()
	await _frames()
	_audit("team select", app)
	app.show_career_start()
	await _frames()
	_audit("career start", app)
	app.show_player_create()
	await _frames()
	_audit("player create", app)


func _hub(hub) -> void:
	for i in hub.TABS.size():
		hub.select_tab(i)
		await _frames()
		_audit("tab " + hub.TABS[i], hub)
		for sv in 4:
			if not hub.cycle_subtab(1):
				break
			await _frames()
			_audit("tab %s sub %d" % [hub.TABS[i], sv], hub)
	hub.select_tab(0)
	var p = hub.pages
	var builders := {
		"standings": p.standings, "schedule": p.schedule, "roster": p.roster, "progression": p.progression,
		"lineup": p.lineup, "training": p.training, "team_stats": p.team_stats, "playoffs": p.playoffs,
		"news": p.news, "sim_options": p.sim_options, "injuries": p.injuries,
		"scouting": p.scouting, "draft_room": p.draft_room, "mock_draft": p.mock_draft, "awards": p.awards,
		"teams": p.teams, "free_agents": p.free_agents, "contracts": p.contracts, "resign": p.resign,
		"extensions": p.extensions, "retirements": p.retirements, "training_camp": p.training_camp,
		"league_stats": p.league_stats, "trade_center": p.trade_center, "trade_hub": p.trade_hub,
		"trade_block": p.trade_block, "trade_offers": p.trade_offers, "trade_log": p.trade_log,
		"other_roster": func(): return p.team_roster(hub.season.league.teams[1]),
		"camp_result": func(): return p.camp_result(hub.season.user_team().roster[0]),
		"player_card": func(): return p.player(hub.season.user_team().roster[0]),
		"offer": p.offer, "negotiate_none": func(): return p.coming_soon("Test", ["a"]),
		"club_finances": hub.club.finances, "club_market": hub.club.market_buzz, "club_facilities": hub.club.facilities,
		"legacy": func(): return hub.legacy_pages.legacy(),
		"leaders": func(): return hub.stats_pages.leaders(),
	}
	for key in builders:
		hub.open(key, builders[key])
		await _frames()
		_audit("page " + key, hub)
		hub.page_stack.clear()
	# Camp: focus plan, scrimmage tab, confirm popup.
	hub.pages._camp_tab = &"scr"
	hub.open("Training Camp", p.training_camp)
	await _frames()
	_audit("camp scrimmage", hub)
	hub.pages._camp_tab = &"plan"
	hub.page_stack.clear()
	hub.open("Training Camp", p.training_camp)
	await _frames()
	hub.pages._confirm_modal(hub.pages._camp_confirm_card(hub.season), "Run Camp", func(): pass)
	await _frames()
	_audit("camp confirm modal", hub)
	var modal: Node = hub.get_node_or_null("ConfirmModal")
	if modal:
		modal.queue_free()
	hub.page_stack.clear()
	# Weekly training once the season has started.
	hub.season.train_user_team()
	hub.open("Training Results", p.training_results, true)
	await _frames()
	_audit("training results", hub)
	hub.page_stack.clear()
	hub.open_help()
	await _frames()
	_audit("help popup", hub)


func _player_mode(app) -> void:
	var season := Season.new_franchise(8081)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.player_archetype = &"sniper"
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[2], 3, &"sniper", 19)
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(&"sniper", 19)
	app.season = season
	app.show_combine()
	await _frames()
	_audit("career combine", app)
	for g in Combine.DRILL_ORDER:
		var sc := {}
		for t in Combine.drill_tasks(g):
			sc[t["stat"]] = 0.85
		season.player_combine.record_try(g, sc)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	app.show_combine_results()
	await _frames()
	_audit("career combine results", app)
	app.show_draft_report()
	await _frames()
	_audit("career draft report", app)
	app.show_draft_night()
	await _frames()
	_audit("career draft night", app)
	if PlayerFreeAgency.is_free_agent(season):
		PlayerFreeAgency.sign_best(season)
	app.show_player_landing()
	await _frames()
	_audit("career landing", app)
	var p := season.player
	p.skill_points = 9
	app.season = season
	app.show_hub()
	await _frames(6)
	var hub = app.screen
	_audit("career home", hub)
	for pg in [["plan", func(): hub.player_ui.open_plan(false)], ["camp plan", func(): hub.player_ui.open_plan(true)],
			["placement", func(): hub.player_ui.open_placement(Stats.ACCURACY)], ["my player", func(): hub.player_ui.open_my_player()],
			["loadout", func(): hub.player_ui.open_loadout()], ["warmup", func(): hub.player_ui.open_warmup()],
			["request", func(): hub.player_ui.open_request()], ["assets", func(): hub.player_ui.open_assets()],
			["sponsors", func(): hub.player_ui.open_sponsors()], ["stories", func(): hub.player_ui.open_stories()],
			["contract", func(): hub.player_ui.open_contract()], ["game log", func(): hub.player_ui.open_game_log()],
			["hof path", func(): hub.player_ui.open_hof_path()], ["milestones", func(): hub.player_ui.open_milestones()],
			["retire", func(): hub.player_ui.open_retire()]]:
		hub.page_stack.clear()
		pg[1].call()
		await _frames(6)
		_audit("career " + pg[0], hub)
	# The post-game page after the first week with a recorded match.
	for w in 6:
		var fixture: ScheduledMatch = null
		for m in season.matches_for_week(season.week):
			if m.involves(season.user_team()):
				fixture = m
		season.sim_week()
		var entry := PostGame.entry_for(season, fixture) if fixture != null else {}
		if not entry.is_empty():
			hub.page_stack.clear()
			hub.open("Post-Game", func(): return hub.post_game_ui.page(entry, fixture, hub._leave_post_game), true)
			await _frames(6)
			_audit("career post-game", hub)
			break


## Walks the live tree under `scope` and checks every visible navigation button on this screen.
## Undrafted: the free agency hub, an offer, and the Career Over screen.
func _free_agency(app) -> void:
	var season := Season.new_franchise(8082)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.player_archetype = &"sniper"
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[2], 3, &"sniper", 19)
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(&"sniper", 19)
	for g in Combine.DRILL_ORDER:
		var sc := {}
		for t in Combine.drill_tasks(g):
			sc[t["stat"]] = 0.0
		season.player_combine.record_try(g, sc)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	PlayerDraft.begin(season)
	PlayerDraft.run(season)
	if not PlayerFreeAgency.is_free_agent(season):
		push_error("nav_audit: a floor combine should go undrafted")
		return
	app.season = season
	app.show_free_agency()
	await _frames()
	_audit("career free agency", app)
	season.player_fa["interest"][season.league.teams[3].abbrev] = PlayerFreeAgency.OFFER_AT
	PlayerFreeAgency._make_offers(season)
	app.show_free_agency()
	await _frames()
	var o: Dictionary = season.player_fa["offers"][0]
	app.screen.add_child(FreeAgentPages.offer(season, o, func(): pass, func(): pass))
	await _frames()
	_audit("career free agency offer", app)
	season.player_fa["offers"] = []
	PlayerFreeAgency._career_over(season)
	app.show_free_agency()
	await _frames()
	_audit("career over", app)


func _audit(name: String, scope: Node) -> void:
	screens += 1
	var stack: Array = [scope]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and not n.is_visible_in_tree():
			continue
		for c in n.get_children():
			stack.append(c)
		if n is Button:
			_check_button(name, n)


func _kind(text: String) -> String:
	var t := text.strip_edges().to_lower().lstrip("<").strip_edges()
	if t == "" or t == ">":
		return ""   # a bare < or > is a pager arrow, not navigation
	if t.begins_with("back to ") and not text.strip_edges().begins_with("<"):
		return "forward"   # "Back to Camp": a destination, shown as the screen's main action
	for w in LEAVE_WORDS:
		if t == w or t.begins_with(w + " ") or t.begins_with(w + "("):
			return "leave"
	if text.strip_edges().begins_with("<"):
		return "leave"
	for w in FORWARD_WORDS:
		# Whole words only: "play week" is forward, the "PLAYOFFS" / "PLAYERS" tabs are not.
		if t == w.strip_edges() or t.begins_with(w.strip_edges() + " "):
			return "forward"
	return ""


func _check_button(screen: String, b: Button) -> void:
	var text := b.text
	if text == "":
		return
	var kind := _kind(text)
	if kind == "":
		return
	var r := b.get_global_rect()
	if r.size.x < 4 or r.end.x < 0 or r.position.x > W or r.end.y < 0 or r.position.y > H:
		if kind == "forward" and r.position.y > H:
			bad.append("%s: FORWARD \"%s\" is below the screen (y=%d): not reachable without scrolling" % [screen, text.strip_edges(), r.position.y])
		return   # elsewhere off screen: a scrolled list; the page is checked separately
	seen += 1
	if OS.get_environment("NAV_VERBOSE") != "":
		print("  checked  %s: %s \"%s\" (%d,%d)" % [screen, kind, text.strip_edges(), r.position.x, r.position.y])
	var top_left := r.position.x < 360.0 and r.position.y < 230.0
	# Judged by the button's centre, so a wide button that merely reaches the right edge does not pass.
	# The footer is pinned to the bottom edge: within 120px of it, not merely in the lower half.
	var cx := r.get_center().x
	var bottom_right := r.end.y > H - 120.0 and (cx > W * 0.6 if kind == "forward" else cx > W * 0.5)
	var ok := (top_left or bottom_right) if kind == "leave" else bottom_right
	if ok:
		return
	var key := "%s|%s" % [screen, text.strip_edges()]
	if ALLOW.has(key):
		return
	bad.append("%s: %s \"%s\" at (%d,%d) %dx%d, expected %s" % [screen, kind.to_upper(), text.strip_edges(), r.position.x, r.position.y, r.size.x, r.size.y,
		"top-left or bottom-right" if kind == "leave" else "bottom-right"])
