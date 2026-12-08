class_name FranchiseHub
extends Control
## Madden/CFB-style franchise hub: team header with Advance button, bumper-switched tabs
## (Home / Team / Personnel / League / Club / Settings) of scrollable tile rows, and a page stack for
## detail screens (Esc / B goes back).

## Main tab IDs, in bar order. Always refer to tabs by these, never by raw index.
enum Tab { HOME, TEAM, PERSONNEL, LEAGUE, CLUB, SETTINGS }
const TABS := ["Home", "Team", "Personnel", "League", "Club", "Settings"]
## Top margin of the content area (the page slides up into it).
const CONTENT_TOP := 8
const TILE := Vector2(290, 170)
const SMALL := Vector2(290, 120)
const TODO_SIZE := Vector2(437, 76)
## League tiles that list a division or several leaders.
const TALL := Vector2(290, 236)

var app: Control
var season: Season
var pages: FranchisePages
var pages_match: MatchPages
var pages_roster: RosterPages
var pages_player_detail: PlayerDetailPages
var pages_lineup: LineupPages
var pages_training: TrainingPages
var pages_league_view: LeagueViewPages
var pages_scout_draft: ScoutDraftPages
var pages_camp: CampPages
var pages_scrimmage: ScrimmagePages
var pages_league_players: LeaguePlayerPages
var pages_trade: TradePages
## Helpers holding page builders split out of FranchisePages (its stubs call them; they read `pages`).
var pages_news: NewsPages
var club: ClubPages
var legacy_pages: LegacyPages
var player_ui: PlayerPages
var post_game_ui: PostGamePage
var stats_pages: StatsPages
var fantasy: FantasyDraftPages

var tab_index := 0
## Each entry: {"title": String, "build": Callable -> Control}. Empty = showing tab tiles.
var page_stack: Array = []

var _header: PanelContainer
var _tab_wrap: PanelContainer
## Team-tinted gradient + logo watermark behind everything (rebuilt by _apply_team_theme).
var _bg: Control
var _tab_bar: HBoxContainer
var _content: MarginContainer
var _scroll: ScrollContainer
var _root: VBoxContainer
## Live match viewer overlay while watching the user's match (hub root hidden meanwhile).
var viewer: Control = null  # MatchViewer (2D map) or MatchViewer3D
var play_runner: Node = null
## True while a loading screen is up (week sims, Sim To, new season); hub input is ignored.
var simming := false


func _ready() -> void:
	pages = FranchisePages.new()
	pages.hub = self
	pages_match = MatchPages.new()
	pages_match.pages = pages
	pages_roster = RosterPages.new()
	pages_roster.pages = pages
	pages_player_detail = PlayerDetailPages.new()
	pages_player_detail.pages = pages
	pages_lineup = LineupPages.new()
	pages_lineup.pages = pages
	pages_training = TrainingPages.new()
	pages_training.pages = pages
	pages_league_view = LeagueViewPages.new()
	pages_league_view.pages = pages
	pages_scout_draft = ScoutDraftPages.new()
	pages_scout_draft.pages = pages
	pages_camp = CampPages.new()
	pages_camp.pages = pages
	pages_scrimmage = ScrimmagePages.new()
	pages_scrimmage.pages = pages
	pages_league_players = LeaguePlayerPages.new()
	pages_league_players.pages = pages
	pages_trade = TradePages.new()
	pages_trade.pages = pages
	pages_news = NewsPages.new()
	pages_news.pages = pages
	club = ClubPages.new()
	club.hub = self
	legacy_pages = LegacyPages.new()
	legacy_pages.hub = self
	legacy_pages.pages = pages
	stats_pages = StatsPages.new()
	stats_pages.hub = self
	stats_pages.pages = pages
	fantasy = FantasyDraftPages.new()
	fantasy.hub = self
	player_ui = PlayerPages.new()
	player_ui.hub = self
	post_game_ui = PostGamePage.new()
	post_game_ui.hub = self
	_bg = Control.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var root := VBoxContainer.new()
	_root = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	_header = PanelContainer.new()
	_header.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	root.add_child(_header)

	_tab_wrap = PanelContainer.new()
	root.add_child(_tab_wrap)
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 8)
	_tab_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_tab_wrap.add_child(_tab_bar)

	_content = MarginContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		_content.add_theme_constant_override("margin_" + side, 32)
	_content.add_theme_constant_override("margin_top", CONTENT_TOP)
	_content.add_theme_constant_override("margin_bottom", 6)
	root.add_child(_content)

	# The key-hint footer was removed; its text lives in HelpText ("global.key_hints_hub") for a future Help popup.

	refresh()
	# A franchise that starts or loads mid fantasy draft opens straight into the room.
	if FantasyDraftPages.is_drafting(season):
		fantasy.open_room()


func _unhandled_input(event: InputEvent) -> void:
	if viewer or simming:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		open_help()
		accept_event()
		return
	var advance_key: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE
	var advance_pad: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y
	if advance_key or advance_pad:
		advance()
		accept_event()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN] and _scroll:
		_scroll.scroll_vertical += (-1 if event.keycode == KEY_PAGEUP else 1) * int(_scroll.size.y * 0.8)
		accept_event()


## The Help overlay, opened on the topic that matches the current tab.
func open_help() -> void:
	var hint: String = {Tab.TEAM: "team.", Tab.PERSONNEL: "personnel.", Tab.LEAGUE: "league.", Tab.CLUB: "club."}.get(tab_index, "global.")
	if season.player_mode:
		hint = "player_pages."
	HelpPopup.open(self, hint)


func _process(delta: float) -> void:
	# Right stick scrolls long pages (box scores, tables) like the console games.
	if _scroll and Input.get_connected_joypads().size() > 0:
		var y := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if absf(y) > 0.25:
			_scroll.scroll_vertical += int(y * 1400.0 * delta)


# --- navigation ---------------------------------------------------------------

func refresh() -> void:
	_apply_team_theme()
	_build_header()
	_build_tabs()
	_show_current()


## Re-theme to the user's team: accent colours, app theme and the backdrop (team-tinted gradient
## with a faint logo watermark).
func _apply_team_theme() -> void:
	var team := season.user_team()
	UiKit.set_team(team)
	if app:
		app.theme = UiKit.theme()
	for c in _bg.get_children():
		c.queue_free()
	var g := UiKit.gradient_rect(UiKit.TEAM_DARK.darkened(0.6), UiKit.BG)
	g.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.add_child(g)
	var tex := UiKit.logo_tex(team.abbrev)
	if tex != null:
		var wm := TextureRect.new()
		wm.texture = tex
		wm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wm.modulate = Color(1, 1, 1, 0.04)
		wm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wm.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		wm.offset_left = -780
		wm.offset_top = -780
		wm.offset_right = 80
		wm.offset_bottom = 80
		_bg.add_child(wm)


## Tab ids shown in the bar. Player mode hides the club-management tabs (Personnel, Club).
func visible_tabs() -> Array:
	if season != null and season.player_mode:
		return [Tab.HOME, Tab.TEAM, Tab.LEAGUE, Tab.SETTINGS]
	return range(TABS.size())


## Player mode renames the Team tab Career.
func tab_label(i: int) -> String:
	if season != null and season.player_mode and i == Tab.TEAM:
		return "Career"
	return TABS[i]


func cycle_tab(dir: int) -> void:
	if viewer or simming:
		return
	var tabs := visible_tabs()
	var at := tabs.find(tab_index)
	select_tab(tabs[wrapi(at + dir, 0, tabs.size())])


func select_tab(i: int) -> void:
	return_home = false
	_switch_tab(i)


func go_home() -> void:
	select_tab(Tab.HOME)


func _switch_tab(i: int, focus_index := -1) -> void:
	tab_index = i
	page_stack.clear()
	_build_tabs()
	_show_current(focus_index)


## True after a Home to-do jumped straight to a sub-tab: the tab shows "< Back to Home" and
## Esc / B at the tab root returns to the to-do list. Cleared by any other tab switch.
var return_home := false
var _home_focus := -1


## Jump to a main tab's sub-tab (e.g. Team > Lineup). From Home it offers a way straight back.
func open_subtab(tab: int, view: String, mode_title := "") -> void:
	if tab_index == Tab.HOME and page_stack.is_empty():
		_home_focus = app.focusables(_content).find(get_viewport().gui_get_focus_owner()) if app else -1
		return_home = true
	else:
		return_home = false
	match tab:
		Tab.TEAM:
			team_view = maxi(0, TEAM_VIEWS.find(view))
		Tab.LEAGUE:
			league_view = maxi(0, LEAGUE_VIEWS.find(view))
			if mode_title != "":
				var hit := _pane_lookup(Tab.LEAGUE, mode_title)
				if hit.x == league_view:
					_league_mode[hit.x] = hit.y
		Tab.PERSONNEL:
			_personnel_key = _personnel_key_now()
			_personnel_default()  # resets the modes; the lines below override
			personnel_view = maxi(0, PERS_VIEWS.find(view))
			if mode_title != "":
				var hit := _pane_lookup(Tab.PERSONNEL, mode_title)
				if hit.x == personnel_view:
					_pers_mode[hit.x] = hit.y
	_switch_tab(tab)


## Back to Home's to-do list, re-focusing the to-do that was opened.
func back_to_home() -> void:
	return_home = false
	_switch_tab(Tab.HOME, _home_focus)


func _back_home_button() -> Button:
	var b := UiKit.back_button(back_to_home, "< Back to Home")
	b.name = "BackToHome"
	return b


## Sub-tabs (1 / 3, LT / RT) of the current main tab. False when it has none or a page is open.
func cycle_subtab(dir: int) -> bool:
	if viewer or simming or not page_stack.is_empty():
		return false
	match tab_index:
		Tab.TEAM:
			_pick_team_view(wrapi(team_view + dir, 0, TEAM_VIEWS.size()))
		Tab.LEAGUE:
			_pick_league_view(wrapi(league_view + dir, 0, LEAGUE_VIEWS.size()))
		Tab.PERSONNEL:
			_pick_personnel_view(wrapi(personnel_view + dir, 0, _personnel_views().size()))
		_:
			return false
	return true


## The main tab's sub-tab bar: buttons styled like the main tabs, with a pulsing badge
## (a count or "!") on any sub-tab that needs action.
func _subtab_bar(names: Array, current: int, badges: Array, pick: Callable) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.name = "SubTabs"
	bar.add_theme_constant_override("separation", 8)
	bar.add_child(_key_hint(["LT", "1"]))
	for i in names.size():
		var b := Button.new()
		b.name = "SubTab%s" % String(names[i]).replace(" ", "")
		b.text = String(names[i]).to_upper()
		b.custom_minimum_size = Vector2(130 if names.size() <= 5 else 104, 36)
		UiKit.style_tab(b, i == current, 19)
		b.focus_mode = Control.FOCUS_NONE
		var idx := i
		b.pressed.connect(func(): pick.call(idx))
		var badge: String = badges[i] if i < badges.size() else ""
		if badge != "":
			b.set_meta(&"subtab_badge", badge)
			var chip := PanelContainer.new()
			chip.name = "Badge"
			var cs := UiKit.flat(Color("#f97316"), 9)
			cs.content_margin_left = 7
			cs.content_margin_right = 7
			chip.add_theme_stylebox_override("panel", cs)
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.add_child(UiKit.display(badge, 14, Color.WHITE, true))
			chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			chip.offset_right = 8
			chip.offset_top = -9
			b.add_child(chip)
			UiKit.pulse(chip)
		bar.add_child(b)
	bar.add_child(_key_hint(["RT", "3"]))
	return bar


## `no_back`: the page has its own exit (e.g. Continue), so the header hides "< Back".
func open(title: String, build: Callable, no_back := false) -> void:
	page_stack.append({"title": title, "build": build, "no_back": no_back})
	_show_current()


## Replace the top page (e.g. paging between weeks or refreshing after an action) without
## growing the back stack. Keeps the scroll position and the focused item.
func replace(title: String, build: Callable, no_back := false) -> void:
	# Personnel and League screens also live inline on their tabs: refresh the pane in place.
	if page_stack.is_empty() and (tab_index == Tab.PERSONNEL or tab_index == Tab.LEAGUE):
		var hit := _pane_lookup(tab_index, title)
		if hit.x >= 0:
			if tab_index == Tab.PERSONNEL and is_instance_valid(_pers_box):
				personnel_view = hit.x
				_pers_mode[hit.x] = hit.y
				_fill_personnel_box(true)
				return
			if tab_index == Tab.LEAGUE and is_instance_valid(_league_box):
				league_view = hit.x
				_league_mode[hit.x] = hit.y
				_fill_league_box(true)
				return
	var focus_index := -1
	var scroll_pos := 0
	if _scroll and is_instance_valid(_scroll):
		scroll_pos = _scroll.scroll_vertical
		focus_index = app.focusables(_content).find(get_viewport().gui_get_focus_owner())
	if not page_stack.is_empty():
		page_stack.pop_back()
	page_stack.append({"title": title, "build": build, "no_back": no_back})
	_show_current(focus_index, scroll_pos, false)


## Re-render whatever page or pane is showing (after a sort, toggle or action that does not change which page it is).
func refresh_current() -> void:
	if page_stack.is_empty():
		match tab_index:
			Tab.PERSONNEL:
				if is_instance_valid(_pers_box):
					_fill_personnel_box(true)
					return
			Tab.LEAGUE:
				if is_instance_valid(_league_box):
					_fill_league_box(true)
					return
			Tab.TEAM:
				if is_instance_valid(_team_box):
					_fill_team_box(true)
					return
		return
	var top: Dictionary = page_stack[-1]
	replace(top["title"], top["build"], top.get("no_back", false))


## Refresh a page after an action. Roster and Lineup also live inline on the Team tab: there only
## the team pane rebuilds (keeping its scroll and focus); as a pushed page it is replaced.
func page_refresh(title: String, build: Callable) -> void:
	if page_stack.is_empty() and tab_index == Tab.TEAM and is_instance_valid(_team_box):
		_fill_team_box(true)
	else:
		replace(title, build)


func go_back() -> bool:
	if viewer:
		viewer.toggle_pause()
		return true
	if simming:
		return true
	if page_stack.is_empty():
		if return_home and tab_index != Tab.HOME:
			back_to_home()
			return true
		return false
	page_stack.pop_back()
	_show_current()
	return true


func coming_soon(title: String, bullets: Array) -> void:
	open(title, func(): return pages.coming_soon(title, bullets))


func advance() -> void:
	if simming:
		return
	if FantasyDraftPages.is_drafting(season):
		fantasy.open_room()
		return
	if season.phase == Season.PHASE_OFFSEASON:
		_advance_offseason()
		return
	if season.preseason_camp:
		_close_preseason_camp()
		return
	if season.player_mode and _plan_warning():
		return
	if _roster_blocked():
		return
	var m := user_match_this_week()
	if m and not m.is_played() and not _on_matchup_page():
		season.prepare_week()
		_rebuild_and_open(season.week_label(season.week), func(): return pages.matchup(m))
		page_stack[-1]["kind"] = "matchup"
		return
	sim_week()


var _plan_warned_key := ""


## Player mode: a plan never confirmed wastes the week's points. Warn once a week and open the plan screen.
func _plan_warning() -> bool:
	var p := season.player
	if p == null or PlayerLegacy.retired(season) or p.plan_confirmed:
		return false
	var key := "%d:%d" % [season.year, season.week]
	if _plan_warned_key == key:
		return false
	_plan_warned_key = key
	player_ui.open_plan(false)
	app.toast("You have not set a weekly plan: this week's points are wasted. Set one, or advance again to skip.")
	return true


## The user's unplayed-or-played fixture in the current week (null on a bye / when eliminated).
func user_match_this_week() -> ScheduledMatch:
	if season.phase == Season.PHASE_OFFSEASON or season.preseason_camp:
		return null
	for m in season.matches_for_week(season.week):
		if m.involves(season.user_team()):
			return m
	return null


func _on_matchup_page() -> bool:
	return not page_stack.is_empty() and page_stack[-1].get("kind", "") == "matchup"


## Watch the user's match live; when the viewer finishes, the rest of the week is simmed.
func watch_match(m: ScheduledMatch) -> void:
	if viewer or m.is_played() or _roster_blocked():
		return
	# The 3D broadcast is the only match viewer players see (the 2D map, MatchViewer, is kept in the code but not offered).
	var v3 := MatchViewer3D.new()
	v3.auto_quality = season.settings.viewer_auto_quality
	v3.low_quality = false if v3.auto_quality else season.settings.viewer_low_quality   # Auto always starts on High
	v3.camo = season.settings.viewer_camo
	v3.season = season
	v3.user_team = season.user_team()
	v3.intro_enabled = season.settings.viewer_intro
	v3.replay_enabled = season.settings.viewer_replay
	v3.quality_changed.connect(func(low: bool):
		season.settings.viewer_low_quality = low
		season.settings.viewer_auto_quality = false)   # picking by hand turns Auto off
	v3.uniform_changed.connect(func(on: bool): season.settings.viewer_camo = on)
	viewer = v3
	viewer.setup(m)
	viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer.finished.connect(_on_viewer_finished.bind(m))
	_root.visible = false
	add_child(viewer)


## Watches the offseason scrimmage `m` in the 3D viewer (plain SCRIMMAGE title, no broadcast intro or replays); when it ends the
## XP and any breakout are awarded and the result page opens.
func watch_scrimmage(m: ScheduledMatch) -> void:
	if viewer:
		return
	var v3 := MatchViewer3D.new()
	v3.auto_quality = season.settings.viewer_auto_quality
	v3.low_quality = false if v3.auto_quality else season.settings.viewer_low_quality
	v3.camo = season.settings.viewer_camo
	v3.intro_enabled = false
	v3.replay_enabled = false
	v3.quality_changed.connect(func(low: bool):
		season.settings.viewer_low_quality = low
		season.settings.viewer_auto_quality = false)
	v3.uniform_changed.connect(func(on: bool): season.settings.viewer_camo = on)
	viewer = v3
	viewer.setup(m)
	viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer.finished.connect(_on_scrimmage_finished.bind(m))
	_root.visible = false
	add_child(viewer)


func _on_scrimmage_finished(r: MatchResult, m: ScheduledMatch) -> void:
	m.set_live_result(r)
	viewer.queue_free()
	viewer = null
	_root.visible = true
	if not season.finish_scrimmage(m, r).is_empty():
		pages._camp_tab = &"report"
		open("Scrimmage Result", pages.scrimmage_result)


## Why the user can't play `m` in 3D ("" when he can): career mode only, and his own soldier must start for his club in it.
func play_block_reason(m: ScheduledMatch) -> String:
	if not season.player_mode or season.player == null:
		return "Playing a match in 3D is only available in player mode."
	var ut := season.user_team()
	if ut == null or not m.involves(ut):
		return "Your club is not in this fixture."
	if not (season.player in ut.roster) or season.player.is_injured():
		return "You are not available for this match."  # a bench start is fine: the coach decides when you go on
	if m.is_played():
		return "This match has already been played."
	return ""


## Play the user's match in first person; the 3D result is the real result and the rest of the week is simmed after.
func play_match(m: ScheduledMatch) -> void:
	if viewer or play_runner or m.is_played() or _roster_blocked() or play_block_reason(m) != "":
		return
	_root.visible = false
	_bg.visible = false  # the team-gradient backdrop would cover the 3D scene
	play_runner = FpsMatchRunner.launch(self, m, _on_play_finished.bind(m), season.player, play_options())


## The franchise presentation settings for a played match: the 3D arena (off where the 3D viewer is off, e.g. the web build's
## default), its quality tier, the broadcast intro and the victory screen.
func play_options() -> Dictionary:
	var low: bool = season.settings.viewer_low_quality and not season.settings.viewer_auto_quality
	return {"arena3d": season.settings.viewer_3d,
		"quality": Arena3D.Quality.LOW if low else Arena3D.default_quality,
		"season": season, "intro": season.settings.viewer_intro, "victory": true}


func _on_play_finished(r: MatchResult, m: ScheduledMatch) -> void:
	m.set_live_result(r)
	play_runner = null
	_bg.visible = true
	_root.visible = true
	sim_week()


func _on_viewer_finished(r: MatchResult, m: ScheduledMatch) -> void:
	m.set_live_result(r)
	viewer.queue_free()
	viewer = null
	_root.visible = true
	sim_week()


## Shows the loading screen over the hub (hub hidden so focus can't wander behind it) and
## blocks input until _end_loading.
func _begin_loading(title: String) -> LoadingScreen:
	simming = true
	var ls := LoadingScreen.make(season.user_team(), title)
	add_child(ls)
	_root.visible = false
	return ls


func _end_loading(ls: LoadingScreen) -> void:
	ls.queue_free()
	_root.visible = true
	simming = false


## Plays the current week step by step on `ls`, mapping its progress onto [base, base + span]
## of `total`. Returns the week's fixtures.
func _sim_week_steps(ls: LoadingScreen, base: float, span: float, total: float, prefix := "", recap := false) -> Array:
	if season.phase == Season.PHASE_OFFSEASON:
		return []
	var label := season.week_label(season.week)
	await ls.step(prefix + "Preparing %s: training, lineups & free-agent bids" % label, base, total)
	var matches: Array = season.begin_week(season.user_team() if recap and season.settings.viewer_recap else null)
	var units := matches.size() + 2.0
	season.par_start()
	# The matches run on worker threads (par_start started them): keep the loading screen alive until they
	# are done instead of blocking the UI thread, then collect them one by one below.
	if season.par_pending() and is_inside_tree():
		var total_n := season.par_progress().y
		while not season.par_ready():
			await ls.step(prefix + "Simulating %d matches in parallel  (%d done)" % [total_n, season.par_progress().x], base + span * (season.par_progress().x as float) / units, total)
	for i in matches.size():
		var m: ScheduledMatch = matches[i]
		var what := ("Recording your result: %s @ %s" if m.is_played() else "Playing %s @ %s") % [m.away.abbrev, m.home.abbrev]
		await ls.step(prefix + "%s  (match %d of %d)" % [what, i + 1, matches.size()], base + span * (i + 1) / units, total)
		if recap and season.settings.viewer_recap and not m.is_played() and m.involves(season.user_team()):
			await _play_recap(m)
		season.play_week_match(m)
		ls.matches_played += 1
	await ls.step(prefix + "Wrapping up: injuries, morale, news & trades", base + span * (units - 1) / units, total)
	return season.finish_week()


## The broadcast post-game recap for the user's match when it is simmed rather than watched: the match is played here (the same
## engine run the plain sim would make, so the result is identical), then the victory screens show the final score, the player
## of the match and the leaders, minus the 3D celebration. The loading screen waits underneath; Space or a click moves on.
func _play_recap(m: ScheduledMatch) -> void:
	var e := m.live_engine()
	e.record = false
	var steps := 0
	while e.step():
		steps += 1
		if steps % 400 == 0:
			await get_tree().process_frame   # keep the window alive while the match plays
	var r := e.result()
	m.set_live_result(r)
	var v := BroadcastVictory.new()
	v.recap = true
	add_child(v)
	v.setup(r, e, [UiKit.accent_of(r.teams[0]), UiKit.accent_of(r.teams[1])])
	v.start()
	await v.continued
	v.queue_free()


## Sim the rest of the week (the user's match too, unless it was already watched) and show results.
func sim_week() -> void:
	if simming or _roster_blocked():
		return
	var label := season.week_label(season.week)
	var mine := user_match_this_week() if season.player_mode else null
	var ls := _begin_loading(label)
	var played: Array = await _sim_week_steps(ls, 0.0, 0.92, 1.0, "", true)
	await ls.step("Saving franchise", 0.92, 1.0)
	_autosave()
	var took := ls.summary()
	_end_loading(ls)
	page_stack.clear()
	_build_header()
	_build_tabs()
	# Career mode: the player's post-game page reads what PlayerGrade.record wrote while the week was played (once per match,
	# whether he played it, watched it or simmed it). Continue goes back to the hub.
	var entry := PostGame.entry_for(season, mine) if mine != null else {}
	if not entry.is_empty():
		PlayerLegacy.take_unseen(season)   # the page lists them, so no toast for them
		open("Post-Game", func(): return post_game_ui.page(entry, mine, _leave_post_game), true)
		app.toast(took)
		return
	open("%s Results" % label, func(): return pages.week_results(label, played))
	app.toast(took)
	_toast_milestones()


## Continue on the post-game page: back to the hub.
func _leave_post_game() -> void:
	page_stack.clear()
	refresh()


## Player mode: tells the player about milestones he has just reached.
func _toast_milestones() -> void:
	if not season.player_mode or season.player == null:
		return
	var fresh := PlayerLegacy.take_unseen(season)
	if fresh.is_empty():
		return
	var names: Array = fresh.map(func(e): return String(e["name"]))
	app.toast("Milestone%s: %s" % ["" if names.size() == 1 else "s", ", ".join(names)])


## Player mode: plays the league forward, a week at a time behind a loading screen, until the Hall of Fame has
## voted on the retired player. Then opens his career recap.
func wait_for_vote() -> void:
	if simming or not PlayerLegacy.retired(season) or PlayerLegacy.verdict(season) != &"waiting":
		return
	var ls := _begin_loading("Hall of Fame vote")
	var start := season.year
	var span := float(maxi(1, PlayerLegacy.vote_year(season) - start + 1))
	var guard := 0
	while guard < 400 and PlayerLegacy.verdict(season) == &"waiting":
		guard += 1
		var frac := clampf((float(season.year - start) + float(season.week) / float(maxi(1, season.regular_weeks))) / span, 0.0, 0.9)
		if season.phase != Season.PHASE_OFFSEASON:
			await ls.step("%d: %s" % [season.year, season.week_label(season.week)], frac, 1.0)
			season.sim_week()
			continue
		if season.year >= PlayerLegacy.vote_year(season):
			break
		await ls.step("%d offseason" % season.year, frac, 1.0)
		var g2 := 0
		while season.offseason_stage != Season.OFF_DONE and g2 < 30:
			season.advance_offseason()
			g2 += 1
		season.start_next_season()
	await ls.step("Saving", 0.9, 1.0)
	_autosave()
	_end_loading(ls)
	page_stack.clear()
	tab_index = 0
	refresh()
	open("Career Recap", func(): return player_ui.career_recap())


## The user's roster must be legal before he plays (exactly ROSTER_SIZE for Week 1, ROSTER_MIN..
## ROSTER_SIZE after). Short-handed with offers out, those offers are answered first. Returns true
## (and sends him to fix it) when he can't play yet.
func _roster_blocked() -> bool:
	var err := season.user_roster_error()
	if err == "":
		return false
	var user := season.user_team()
	var signed: Array = []
	if user.roster.size() < Team.ROSTER_SIZE:
		signed = season.resolve_user_offers()
		err = season.user_roster_error()
	if not signed.is_empty():
		var names: Array = signed.map(func(e): return e["soldier"].display_name())
		_rebuild_and_open("Signings", func(): return pages.signings("Your offers", signed))
		app.toast("Signed %s.%s" % [", ".join(names), (" " + err) if err != "" else " Roster set: advance to play."])
		app.stamp("Signed", ", ".join(names) if names.size() <= 2 else "%d players" % names.size())
		return true
	if user.is_over_roster_limit():
		_rebuild_and_open("Contracts & Payroll", pages.contracts)
	else:
		_rebuild_and_open("Free Agents", pages.free_agents)
	app.toast(err)
	return true


## Set when the user was warned about unused camp drills (advancing again skips them).
var _camp_skip_warned := false


## What the user has not done in the open camp yet: the focus plan (skipping it trains everyone on Auto-Set) and the scrimmage
## (skipping it means no scrimmage XP and no chance of a breakout).
func _camp_pending() -> PackedStringArray:
	var out: PackedStringArray = []
	if season.camp == null or not season.camp_open():
		return out
	if not season.camp.is_confirmed(season.user_team()):
		out.append("the focus plan is not confirmed (everyone trains on Auto-Set)")
	if season.camp.scrimmage.is_empty() and season.scrimmage_block() == "":
		out.append("the scrimmage has not been played (no scrimmage XP, no breakout chance)")
	return out


func _camp_pending_text(then: String) -> String:
	return "Camp: %s. Advance again to skip and %s." % [" and ".join(_camp_pending()), then]


## Player mode: the club runs every offseason step (re-signing, free agency, the draft, camp), so they all go
## by behind one loading screen and the next season opens with a line about how he grew.
var _camp_warned_year := 0
var _cap_warned_year := 0


func _advance_offseason_player() -> void:
	var p := season.player
	if not PlayerLegacy.retired(season) and not p.camp_plan_confirmed and _camp_warned_year != season.year:
		_camp_warned_year = season.year
		player_ui.open_plan(true)
		app.toast("You have not set a camp plan: its 8 points are wasted. Set one, or advance again to skip.")
		return
	if not PlayerLegacy.retired(season) and _cap_warned_year != season.year and not CapRaise.eligible_groups(season).is_empty():
		_cap_warned_year = season.year
		player_ui.open_cap_raise()
		app.toast("A group is at its ceiling: raise its cap before the season rolls over. Advance again to skip.")
		return
	var before := season.player.best_ovr()
	var ls := _begin_loading("%d Season" % (season.year + 1))
	await ls.step("The offseason: re-signing, free agency, the draft and training camp", 0.0, 0.8)
	var guard := 0
	while season.offseason_stage != Season.OFF_DONE and guard < 30:
		season.advance_offseason()
		guard += 1
	season.start_next_season()
	await ls.step("Saving", 0.85, 1.0)
	_autosave()
	_end_loading(ls)
	page_stack.clear()
	tab_index = 0
	refresh()
	PlayerLegacy.update(season)
	var fresh := PlayerLegacy.take_unseen(season)
	var extra := ""
	if not fresh.is_empty():
		extra = "  Milestone: " + ", ".join(fresh.map(func(e): return String(e["name"])))
	var cr := season.camp_report
	if not cr.is_empty() and int(cr.get("xp", 0)) + float(cr.get("study", 0.0)) > 0.0:
		extra += "  Camp: +%d XP, +%.1f study%s" % [int(cr.get("xp", 0)), float(cr.get("study", 0.0)), ", a new star" if cr.get("star", false) else ""]
	app.toast("Welcome to the %d season. You are %d: OVR %d (%+d).%s" % [season.year, season.player.age, season.player.best_ovr(), season.player.best_ovr() - before, extra])


## Offseason steps: re-sign window -> free agency days -> draft -> roster review -> training camp -> next season.
func _advance_offseason() -> void:
	if season.player_mode:
		_advance_offseason_player()
		return
	match season.offseason_stage:
		Season.OFF_RESIGN:
			season.advance_offseason()
			_rebuild_and_open("Free Agents", pages.free_agents)
			app.toast("Re-signing window closed. Free agency is open: %d soldiers available. Offers are answered each FA day." % season.league.free_agents.size())
		Season.OFF_FREE_AGENCY:
			var label := "FA Day %d" % season.fa_day
			var signed: Array = season.advance_offseason()
			_rebuild_and_open("%s Results" % label, func(): return pages.signings(label, signed))
			if season.offseason_stage == Season.OFF_DRAFT:
				app.toast("Free agency is over. The %d draft is on: open the Draft Room." % season.draft.year)
		Season.OFF_DRAFT:
			if not season.draft.is_complete():
				_rebuild_and_open("Draft Room", pages.draft_room)
				app.toast("Make your picks (or sim the rest of the draft) first.")
				return
			season.advance_offseason()
			_rebuild_and_open("Contracts & Payroll", pages.contracts)
			app.toast("Roster review: undrafted prospects joined free agency. Set your roster and get under the apron before camp.")
		Season.OFF_REVIEW:
			var err := season.user_cap_error()
			if err != "":
				_rebuild_and_open("Contracts & Payroll", pages.contracts)
				app.toast(err)
				return
			var signed: Array = season.advance_offseason()
			_camp_skip_warned = false
			_rebuild_and_open("Roster Review Results", func(): return pages.signings("Roster Review", signed))
			if season.camp_open():
				app.toast("Training camp is open: set every player's focus and confirm the plan.")
		_:
			var user := season.user_team()
			if season.camp_open() and not _camp_pending().is_empty() and not _camp_skip_warned:
				_camp_skip_warned = true
				_rebuild_and_open("Training Camp", pages.training_camp)
				app.toast(_camp_pending_text("start the season"))
				return
			var ls := _begin_loading("%d Season" % (season.year + 1))
			await ls.step("Closing the offseason: last free-agent calls, aging & retirements, new schedule", 0.0, 1.0)
			season.start_next_season()
			await ls.step("Saving franchise", 0.85, 1.0)
			_autosave()
			_end_loading(ls)
			page_stack.clear()
			tab_index = 0
			refresh()
			var err := season.user_roster_error()
			app.toast("Welcome to the %d season.%s" % [season.year, (" " + err) if err != "" else ""])


## "Sim to" choices available now: [[key, label], ...]. Empty in the offseason and camp.
func sim_to_targets() -> Array:
	if season.phase == Season.PHASE_OFFSEASON or season.preseason_camp:
		return []
	var out: Array = [[&"week", "Next week (sim %s)" % season.week_label(season.week)]]
	if season.phase == Season.PHASE_REGULAR:
		if season.week < Trades.DEADLINE_WEEK:
			out.append([&"deadline", "Trade deadline (start of Week %d)" % Trades.DEADLINE_WEEK])
		out.append([&"regular", "End of regular season"])
	out.append([&"season", "End of season (through the Final)"])
	return out


## Sims week after week (the user's matches included) until `target`. Stops early when the
## user's roster isn't legal to play.
func sim_to(target: StringName) -> void:
	if simming:
		return
	if target == &"week":
		sim_week()
		return
	var keep_going := func() -> bool:
		match target:
			&"deadline":
				return season.phase == Season.PHASE_REGULAR and season.week < Trades.DEADLINE_WEEK
			&"regular":
				return season.phase == Season.PHASE_REGULAR
		return season.phase != Season.PHASE_OFFSEASON
	var end_week := season.total_weeks()
	var title := "Simming to the Final"
	match target:
		&"deadline":
			end_week = Trades.DEADLINE_WEEK - 1
			title = "Simming to the trade deadline"
		&"regular":
			end_week = season.regular_weeks
			title = "Simming the regular season"
	var start_week := season.week
	var n_weeks := maxi(1, end_week - start_week + 1)
	# Each week is one unit; the final half unit is the save.
	var total := n_weeks + 0.5
	var ls := _begin_loading(title)
	var weeks := 0
	var blocked := false
	while keep_going.call():
		if _roster_blocked():
			blocked = true
			break
		var prefix := "%s (%d of %d)  -  " % [season.week_label(season.week), weeks + 1, n_weeks]
		await _sim_week_steps(ls, weeks, 1.0, total, prefix)
		weeks += 1
	if blocked:
		_end_loading(ls)
		_build_header()
		return
	await ls.step("Saving franchise", total - 0.5, total)
	_autosave()
	var took := ls.summary()
	_end_loading(ls)
	page_stack.clear()
	tab_index = 0
	refresh()
	match target:
		&"deadline":
			app.toast("Simmed %d week%s. Trade deadline week: last chance to deal.  %s" % [weeks, "" if weeks == 1 else "s", took])
		&"regular":
			app.toast("Regular season complete. %s  %s" % ["You made the playoffs!" if season.playoff_seeds.has(season.user_team()) else "Your season is over.", took])
		_:
			app.toast("%s win the title.  %s" % [season.champion.name if season.champion else "-", took])


## Opening camp of a new franchise: warn once about unused drills, then close it and go to Week 1.
func _close_preseason_camp() -> void:
	var user := season.user_team()
	if season.player_mode and season.player != null:
		# The career's opening camp is the player's camp plan, not team drills.
		if not season.player.camp_plan_confirmed and not _camp_skip_warned:
			_camp_skip_warned = true
			player_ui.open_plan(true)
			app.toast("You have not set a camp plan: its 8 points are wasted. Set one, or advance again to skip.")
			return
	elif not _camp_pending().is_empty() and not _camp_skip_warned:
		_camp_skip_warned = true
		_rebuild_and_open("Training Camp", pages.training_camp)
		app.toast(_camp_pending_text("start the season"))
		return
	season.close_preseason_camp()
	_autosave()
	_camp_skip_warned = false
	page_stack.clear()
	tab_index = 0
	refresh()
	app.toast("Training camp is over. Welcome to the %d season." % season.year)


## Autosave slot, written after every week and at the start of each season. Failures only toast.
func _autosave() -> void:
	var err := SaveSystem.autosave(season)
	if err != "":
		app.toast("Autosave failed: " + err)


func _rebuild_and_open(title: String, build: Callable) -> void:
	page_stack.clear()
	_build_header()
	_build_tabs()
	open(title, build)


## `animate`: fade the new view in (off for in-place refreshes). Only pushed pages also slide up; tab switches just fade.
func _show_current(focus_index := -1, scroll_pos := 0, animate := true) -> void:
	for c in _content.get_children():
		c.queue_free()
	_scroll = null
	var view: Control
	if page_stack.is_empty():
		view = _tab_view(tab_index)
	else:
		var top: Dictionary = page_stack[-1]
		view = _page_frame(top["title"], top["build"].call())
	_content.add_child(view)
	if animate:
		_slide_in(view, not page_stack.is_empty())
	_settle_focus(view, focus_index, scroll_pos)


var _slide_tw: Tween


func _slide_in(view: Control, slide := true) -> void:
	if not is_inside_tree() or Fx.is_reduced():
		return
	if _slide_tw and _slide_tw.is_valid():
		_slide_tw.kill()
	view.modulate.a = 0.0
	_slide_tw = create_tween().set_parallel()
	_slide_tw.tween_property(view, "modulate:a", 1.0, 0.12)
	if not slide:
		_content.add_theme_constant_override("margin_top", CONTENT_TOP)
		return
	_content.add_theme_constant_override("margin_top", CONTENT_TOP + 14)
	_slide_tw.tween_method(func(x: float): _content.add_theme_constant_override("margin_top", roundi(x)), float(CONTENT_TOP + 14), float(CONTENT_TOP), 0.18) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Focus once layout has settled. Autowrapped text is very tall before its first layout pass
## (and the web build can take more than one frame), so follow_focus stays off until then -
## otherwise long pages jumped to the bottom on open or after a Scout/refresh.
func _settle_focus(view: Control, focus_index: int, scroll_pos: int) -> void:
	var scroll := _scroll
	for i in 2:
		await get_tree().process_frame
		if not is_instance_valid(view) or not view.is_inside_tree():
			return
		if scroll:
			scroll.scroll_vertical = scroll_pos
	var list: Array[Control] = app.focusables(view)
	if app.mouse_mode:
		pass
	elif focus_index >= 0 and not list.is_empty():
		list[mini(focus_index, list.size() - 1)].grab_focus()
	else:
		app.focus_first(view)
	if scroll:
		scroll.scroll_vertical = scroll_pos
		await get_tree().process_frame
		if is_instance_valid(scroll):
			scroll.scroll_vertical = scroll_pos
			scroll.follow_focus = true


func _page_frame(title: String, body: Control) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	# One slim row: Back, the title, and the breadcrumb (a hover tooltip) instead of the old three-line header.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	if not page_stack[-1].get("no_back", false):
		head.add_child(UiKit.back_button(go_back))
	var crumbs := "%s  /  " % tab_label(tab_index).to_upper()
	for i in page_stack.size() - 1:
		crumbs += "%s  /  " % page_stack[i]["title"]
	var tl := UiKit.display(title.to_upper(), 30, Color.WHITE, true)
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl.mouse_filter = Control.MOUSE_FILTER_PASS
	tl.tooltip_text = crumbs.to_upper() + title.to_upper()
	head.add_child(tl)
	var crumb_l := UiKit.label(crumbs.to_upper(), 13, UiKit.MUTED)
	crumb_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	crumb_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crumb_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	crumb_l.clip_text = true
	head.add_child(crumb_l)
	_scroll = _make_scroll()
	v.add_child(_scroll)
	# A page's nav footer (Continue / Confirm, bottom-right) is pinned under the scroll area, so it never moves.
	var bar := MarginContainer.new()
	bar.name = "NavBar"
	bar.add_theme_constant_override("margin_top", 6)
	bar.add_theme_constant_override("margin_bottom", 4)
	bar.visible = false
	v.add_child(bar)
	v.set_meta(&"nav_bar", bar)   # UiKit.dock_footer finds this when a page re-renders in place
	var foot: Control = body.get_meta(&"nav_footer") if body.has_meta(&"nav_footer") else null
	if foot != null and is_instance_valid(foot) and foot.get_parent() != null:
		foot.get_parent().remove_child(foot)
		bar.add_child(foot)
		bar.visible = true
	var padded := _pad_scroll_body(body)
	_scroll.add_child(padded)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if body.has_meta(&"fixed_page"):
		# A page that fits the window: the page itself never scrolls (only lists inside it do), the body fills the height.
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		padded.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return v


## Wraps a pane's body with side padding: a ScrollContainer clips to its rect, and slanted buttons / tabs
## draw a few pixels past their own edge, so the leftmost one lost its corner.
func _pad_scroll_body(body: Control) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_vertical = body.size_flags_vertical
	m.add_child(body)
	return m


func _make_scroll() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.follow_focus = false  # enabled by _settle_focus once the page has laid out
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	return s


# --- header & tabs -------------------------------------------------------------

## Broadcast banner: team-colour backdrop with an accent stripe, logo, big team name and a
## score-bug chip (season + phase). Advancing lives on Home (Play / Sim To) and the Space key.
func _build_header() -> void:
	for c in _header.get_children():
		c.queue_free()
	var team := season.user_team()
	_header.add_child(UiKit.backdrop(UiKit.TEAM_DARK, Color(UiKit.PANEL, 0.7), true, UiKit.ACCENT))
	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 28)
	mc.add_theme_constant_override("margin_right", 34)
	mc.add_theme_constant_override("margin_top", 6)
	mc.add_theme_constant_override("margin_bottom", 8)
	_header.add_child(mc)
	if season.player_mode:
		mc.add_child(player_ui.header_row(_score_bug()))
		return
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 20)
	mc.add_child(hb)

	hb.add_child(UiKit.logo_disc(team, 64))

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_child(info)
	info.add_child(UiKit.display(team.name.to_upper(), 36, Color.WHITE, true))
	var rank := _rank_of(team)
	var where := "%s in %s" % [UiKit.ordinal(rank), Season.DIVISION_NAME]
	if season.has_divisions():
		var div := season.division_of(team)
		var drank := 0
		var drows: Array = season.division_standings(div)
		for i in drows.size():
			if (drows[i] as StandingRow).team == team:
				drank = i + 1
		where = "%s in the %s   ·   %s in the league" % [UiKit.ordinal(drank), div, UiKit.ordinal(rank)]
	info.add_child(UiKit.label("%s   ·   %s" % [
		season.record_text(team), where], 15, Color(1, 1, 1, 0.72)))
	hb.add_child(_ovr_dial(team.team_ovr(), "Team OVR"))
	hb.add_child(UiKit.market_meters(team, 13, 110))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(gap)
	hb.add_child(_score_bug())


## The overall as a ring dial with the number inside (no caption; the tooltip names it).
func _ovr_dial(ovr: int, tip: String, diameter := 60) -> Control:
	var dial := RingGauge.new(float(ovr), 100.0, UiKit.ovr_color(ovr), str(ovr), diameter, 6.0)
	dial.tooltip_text = tip
	dial.mouse_filter = Control.MOUSE_FILTER_STOP
	dial.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return dial


## "2026 | WEEK 3 of 12" status read-out: plain text with an accent rule, deliberately not button-shaped.
func _score_bug() -> Control:
	var bug := HBoxContainer.new()
	bug.add_theme_constant_override("separation", 0)
	bug.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge := FrontEnd.league_emblem(46)
	badge.custom_minimum_size.x = 52
	bug.add_child(badge)
	# Plain text, no plate or border: a status read-out, so it cannot be mistaken for a button.
	var gap := Control.new()
	gap.custom_minimum_size.x = 14
	bug.add_child(gap)
	var yr := UiKit.display("%d" % season.year, 22, Color(1, 1, 1, 0.7))
	yr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bug.add_child(yr)
	var rule := ColorRect.new()
	rule.color = Color(UiKit.ACCENT, 0.85)
	rule.custom_minimum_size = Vector2(2, 26)
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule_wrap := MarginContainer.new()
	rule_wrap.add_theme_constant_override("margin_left", 14)
	rule_wrap.add_theme_constant_override("margin_right", 14)
	rule_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_wrap.add_child(rule)
	bug.add_child(rule_wrap)
	var ph := UiKit.display(_phase_text(), 22, Color.WHITE)
	ph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bug.add_child(ph)
	return bug


var _tab_popped := -1


func _build_tabs() -> void:
	for c in _tab_bar.get_children():
		c.queue_free()
	var tsb := UiKit.flat(Color(0, 0, 0, 0.4), 0)
	tsb.border_width_bottom = 2
	tsb.border_color = Color(UiKit.ACCENT, 0.55)
	tsb.content_margin_top = 2
	tsb.content_margin_bottom = 2
	_tab_wrap.add_theme_stylebox_override("panel", tsb)
	_tab_bar.add_child(_key_hint(["LB", "Q"]))
	for i: int in visible_tabs():
		var b := Button.new()
		b.text = tab_label(i).to_upper()
		b.custom_minimum_size = Vector2(150, 40)
		UiKit.style_tab(b, i == tab_index, 22)
		b.focus_mode = Control.FOCUS_NONE
		var idx := i
		b.pressed.connect(func(): select_tab(idx))
		_tab_bar.add_child(b)
		if i == tab_index:
			if _tab_popped != tab_index:
				Fx.pop(b, 1.05, 0.2)
			_tab_popped = tab_index
	_tab_bar.add_child(_key_hint(["RB", "E"]))
	var help := Button.new()
	help.text = "?"
	help.custom_minimum_size = Vector2(36, 34)
	UiKit.style_ghost(help, Color.TRANSPARENT, 20)
	help.focus_mode = Control.FOCUS_NONE
	help.tooltip_text = "Help (F1)"
	help.pressed.connect(open_help)
	_tab_bar.add_child(help)


## Small keycaps showing which buttons switch tabs (the Q glyph is unreadable as plain 13 px text).
func _key_hint(keys: Array) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for k in keys:
		hb.add_child(FrontEnd.keycap(String(k)))
	return hb


func _phase_text() -> String:
	if season.preseason_camp:
		return "PRESEASON - TRAINING CAMP"
	match season.phase:
		Season.PHASE_OFFSEASON:
			match season.offseason_stage:
				Season.OFF_RESIGN:
					return "OFFSEASON - RE-SIGN"
				Season.OFF_FREE_AGENCY:
					return "OFFSEASON - FREE AGENCY"
				Season.OFF_DRAFT:
					return "OFFSEASON - DRAFT"
				Season.OFF_REVIEW:
					return "OFFSEASON - ROSTER REVIEW"
				Season.OFF_CAMP:
					return "OFFSEASON - TRAINING CAMP"
			return "OFFSEASON - PRESEASON"
		Season.PHASE_PLAYOFFS:
			return "PLAYOFFS - %s" % season.week_label(season.week).to_upper()
	if season.is_bye(season.user_team(), season.week):
		return "WEEK %d of %d - BYE" % [season.week, season.regular_weeks]
	return "WEEK %d of %d" % [season.week, season.regular_weeks]


func _advance_text() -> String:
	if season.phase == Season.PHASE_OFFSEASON and season.player_mode:
		return "START %d SEASON  >>" % (season.year + 1)
	if season.phase == Season.PHASE_OFFSEASON:
		match season.offseason_stage:
			Season.OFF_RESIGN:
				return "FREE AGENCY  >>"
			Season.OFF_FREE_AGENCY:
				return "FA DAY %d of %d  >>" % [season.fa_day, Season.FA_DAYS]
			Season.OFF_DRAFT:
				return "%d DRAFT  >>" % season.year if not season.draft.is_complete() else "ROSTER REVIEW  >>"
			Season.OFF_REVIEW:
				return "TRAINING CAMP  >>"
		return "START %d SEASON  >>" % (season.year + 1)
	if season.preseason_camp:
		return "START %d SEASON  >>" % season.year
	var m := season.next_match_for(season.user_team())
	if m and m.week == season.week:
		return "PLAY %s  >>" % season.week_label(season.week).to_upper()
	return "SIM %s  >>" % season.week_label(season.week).to_upper()


func _rank_of(team: Team) -> int:
	for row in season.standings():
		if row.team == team:
			return row.rank
	return 0


# --- tab tile layouts ------------------------------------------------------------

func _tab_view(i: int) -> Control:
	# Team / Personnel / League: a fixed layout. The sub-tab pane fills the height and only its body scrolls
	# (inside its frame); the live links sit under it as one compact row of chips.
	var pane_tab := i == Tab.PERSONNEL or i == Tab.LEAGUE or (i == Tab.TEAM and not season.player_mode)
	if pane_tab:
		var pv := VBoxContainer.new()
		pv.add_theme_constant_override("separation", 6)
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if return_home:
			pv.add_child(_back_home_button())
		var top: Control
		match i:
			Tab.TEAM:
				top = _team_top()
			Tab.PERSONNEL:
				top = _personnel_top()
			_:
				top = _league_top()
		top.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pv.add_child(top)
		return pv
	_scroll = _make_scroll()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_child(v)
	if return_home and i != Tab.HOME:
		v.add_child(_back_home_button())
	match i:
		Tab.HOME:
			v.add_child(_home_top())
		Tab.TEAM:
			player_ui.career_tab(v)
		Tab.CLUB:
			_club_view(v)
		Tab.SETTINGS:
			_settings_view(v)
	if i == Tab.HOME:
		return _home_with_footer(_scroll)
	return _scroll


## Home: the week card's actions (Preview / Sim To / Play) are the screen's forward actions, so they live in the
## standard bottom-right footer, pinned under the scrolling content, with Play rightmost.
func _home_with_footer(scroll: ScrollContainer) -> Control:
	var actions: Control = scroll.find_child("CardActions", true, false)
	if actions == null:
		return scroll
	actions.get_parent().remove_child(actions)
	var h := actions as HBoxContainer
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 14)
	for b in h.get_children():
		var bb := b as Control
		bb.size_flags_horizontal = Control.SIZE_SHRINK_END
		bb.size_flags_stretch_ratio = 1.0
		bb.custom_minimum_size = Vector2(maxf(bb.custom_minimum_size.x, UiKit.NAV_SECONDARY_SIZE.x), 54)
	var play: Control = h.find_child("PlayButton", true, false)
	if play != null:
		play.custom_minimum_size.x = 300
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation", 6)
	wrap.add_child(scroll)
	var bar := MarginContainer.new()
	bar.name = "NavBar"
	bar.add_theme_constant_override("margin_top", 6)
	bar.add_theme_constant_override("margin_bottom", 4)
	bar.add_child(h)
	wrap.add_child(bar)
	return wrap


## Done this week -> the results; otherwise the intensity screen (Confirm & Train).
func open_weekly_training() -> void:
	if season.user_trained():
		open("Training Results", pages.training_results, true)
	else:
		open("Weekly Training", pages.training)


## Home: to-dos left, current week right, then the news / playoff feed (all in _home_top).
func _home_sections() -> Array:
	return []


## A to-do tile in the team trim colour. Done: greyed out with a check. Urgent: orange with a "!" in the corner.
func _todo(title: String, _body: String, _accent: Color, cb: Callable, done := false, urgent := false) -> Button:
	var t := UiKit.row_tile(("\u2713  " if done else "") + title, UiKit.MUTED.darkened(0.3) if done else (Color("#f97316") if urgent else UiKit.TRIM), cb)
	# A tile that has just turned urgent gives one shake to get noticed.
	var was_urgent: Variant = Fx.memo("urgent:" + title, urgent)
	if urgent and was_urgent != true:
		Fx.wobble(t, 0.025, 0.35)
	t.set_meta("todo_done", done)
	t.set_meta("todo_urgent", urgent)
	if done:
		t.modulate = Color(1, 1, 1, 0.45)
	if urgent:
		var bang := UiKit.label("!", 26, Color("#f97316"))
		bang.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bang.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		bang.offset_left = -28
		bang.offset_top = 4
		t.add_child(bang)
	return t


## This week's to-dos, ordered urgent > open > done.
func _todo_tiles(team: Team) -> Array:
	var out: Array = []
	var off := season.phase == Season.PHASE_OFFSEASON
	if FantasyDraftPages.is_drafting(season):
		# Everything else waits for the draft.
		return [_todo("Fantasy Draft", "[color=#38bdf8]The league draft is on.[/color]
Pick your 15-man roster.", UiKit.INFO, fantasy.open_room, false, true)]
	var roster := _roster_status(team)
	if not roster.is_empty():
		out.append(_todo(roster["title"], roster["body"], UiKit.BAD, roster["cb"], false, true))
	if FantasyDraftPages.roster_set_open(season):
		out.append(_todo("Set Roster", "%d / %d roster  -  %d / %d Green Team
Move players for free this week." % [team.roster.size(), Team.ROSTER_SIZE, team.green_team.size(), Team.GREEN_SIZE],
			Color("#22c55e"), fantasy.open_set_roster))
	var green_err := GreenTeam.user_error(team)
	var unhappy: Array = team.green_team.filter(func(x: Soldier): return x.trade_request)
	if green_err != "" or not unhappy.is_empty():
		var body := green_err if green_err != "" else "[color=#f59e0b]%s[/color] want%s a shot. Call %s up, trade %s or risk %s refusing to return." % [
			", ".join(PackedStringArray(unhappy.map(func(x: Soldier): return UiKit.esc(x.short_name())))), "s" if unhappy.size() == 1 else "",
			"him" if unhappy.size() == 1 else "them", "him" if unhappy.size() == 1 else "them", "him" if unhappy.size() == 1 else "them"]
		out.append(_todo("Green Team", body, Color("#22c55e"), func(): open_subtab(Tab.TEAM, "Green Team"), false, green_err != ""))
	if not season.trades.offers.is_empty():
		var n := season.trades.offers.size()
		out.append(_todo("Trade Offers", "[color=#f59e0b]%d team%s[/color] want to deal.\nOffers expire at week's end." % [n, "" if n == 1 else "s"],
			Color("#f97316"), func(): open_subtab(Tab.PERSONNEL, "Trades"), false, true))
	if off:
		var expiring := Contracts.expiring(team)
		if season.can_resign() or season.offseason_stage == Season.OFF_RESIGN:
			out.append(_todo("Re-sign Players", ("[color=#f59e0b]%d expiring[/color]: %s" % [expiring.size(),
				", ".join(PackedStringArray(expiring.map(func(x: Soldier): return x.short_name())))]) if not expiring.is_empty() else "No expiring contracts.",
				Color("#22c55e"), open_resign, expiring.is_empty()))
		if season.offseason_stage == Season.OFF_RESIGN:
			if season.review != null and not season.review.awards.is_empty():
				var mvp: Dictionary = season.review.awards[0]
				out.append(_todo("Season Awards", "%d MVP: [color=white]%s[/color] (%s)" % [season.review.year, UiKit.esc(mvp["soldier"].short_name()), mvp["team"].abbrev],
					Color("#f59e0b"), func(): open("Awards & Development", pages.awards)))
			if not season.storylines.finished_in(season.year).is_empty():
				var tot := season.storylines.season_totals(season.year)
				out.append(_todo("Season in Stories", "[color=white]%d[/color] storyline%s: %d won, %d lost." % [tot["count"], "" if tot["count"] == 1 else "s", tot["won"], tot["lost"]],
					Color("#a855f7"), func(): open("%d in stories" % season.year, func(): return StoryPages.summary_page(season, self, season.year))))
			var rets := season.retirements_in(season.year)
			out.append(_todo("Retirements", ("[color=white]%d[/color] soldier%s hung it up this year." % [rets.size(), "" if rets.size() == 1 else "s"]) if not rets.is_empty() else "Nobody retired this year.",
				Color("#94a3b8"), open_retirements))
			var hall_class := HallOfFame.class_of(season, season.year)
			out.append(_todo("Hall of Fame", ("Class of %d: [color=white]%s[/color]" % [season.year, ", ".join(PackedStringArray(hall_class.map(func(e): return UiKit.esc(e["soldier"].short_name()))))]) if not hall_class.is_empty() else "No inductees this year.",
				Color("#eab308"), open_hall, hall_class.is_empty()))
		var proposals := season.league.callsign_proposals.size()
		if proposals > 0:
			out.append(_todo("Retired Callsigns", "[color=#f59e0b]%d callsign%s[/color] up for retirement.
Leave it and they are retired when the season starts." % [proposals, "" if proposals == 1 else "s"],
				Color("#eab308"), open_callsign_proposals, false, true))
		if season.offseason_stage == Season.OFF_DRAFT:
			var d := season.draft
			out.append(_todo("Draft Room", "Every pick is in." if d.is_complete() else "[color=#38bdf8]Your picks:[/color] %d left" % d.picks_left_for(team),
				UiKit.INFO, _todo_draft_room, d.is_complete()))
		if season.offseason_stage == Season.OFF_REVIEW:
			var space := Contracts.cap_space(team, season.cap_year())
			if space < 0:
				out.append(_todo("Over the Cap", "[color=#ef4444]%s over[/color] the cap.\nRelease or trade players before training camp." % Contracts.money(-space),
					UiKit.BAD, _todo_contracts, false, true))
			else:
				out.append(_todo("Roster Review", "%d / %d players  -  cap space %s\nMake your cuts and moves before camp." % [team.roster_count(), Team.ROSTER_SIZE, Contracts.money(space)],
					Color("#f97316"), _todo_contracts))
		var ups := season.facilities.upgrades_left(season, team)
		var buyable := Facilities.IDS.filter(func(id): return season.facilities.upgrade_error(season, team, id) == "").size()
		var fac := _todo("Upgrade Facilities", ("[color=#38bdf8]%d of %d upgrades left[/color]\n%d affordable  -  fund %s" % [ups, Facilities.MAX_UPGRADES, buyable,
			Contracts.money(roundi(season.revenue.cash_of(team)))]) if ups > 0 else "No upgrades left this offseason.",
			UiKit.TRIM, func(): open("Facilities", club.facilities), buyable == 0)
		fac.set_meta(&"facilities_todo", true)
		out.append(fac)
		if season.free_agency_open():
			var offers := season.fa.offers_by(team).size()
			out.append(_todo("Free Agency", "%d available  -  [color=#38bdf8]%d pending offer%s[/color]\nCap space %s" % [season.league.free_agents.size(), offers,
				"" if offers == 1 else "s", Contracts.money(Contracts.cap_space(team, season.cap_year()))], Color("#14b8a6"), open_free_agents))
	if season.camp_open():
		var planned := season.camp.is_confirmed(team)
		var scrimmed: bool = not season.camp.scrimmage.is_empty()
		var plan_line := "Camp plan confirmed." if planned else "[color=#38bdf8]%d players without a focus[/color]" % season.camp.unplanned(team)
		var scr_line := "Scrimmage played." if scrimmed else ("Scrimmage not played." if season.scrimmage_block() == "" else "")
		out.append(_todo("Training Camp", plan_line + ("
" + scr_line if scr_line != "" else ""),
			Color("#22c55e"), open_camp, planned and (scrimmed or season.scrimmage_block() != "")))
	if not off and not season.preseason_camp:
		var tired := 0
		var total_fat := 0.0
		for s in team.roster:
			if s.fatigue >= 50.0 and not s.is_injured():
				tired += 1
			total_fat += s.fatigue
		var trained := season.user_trained()
		out.append(_todo("Weekly Training", "%s\nAvg fatigue %d  -  %d tired" % ["Done this week" if trained else (
			"[color=#38bdf8]Ready to train[/color]" if season.can_train_user_team() else "Not available this week"),
			roundi(total_fat / maxi(1, team.roster.size())), tired], Color("#22c55e"), open_weekly_training, trained or not season.can_train_user_team()))
	var sp := 0
	for s in team.roster:
		if Progression.can_level_up(s):
			sp += 1
	if sp > 0:
		out.append(_todo("Upgrade Players", "[color=#38bdf8]%d player%s[/color] can level up" % [sp, "" if sp == 1 else "s"],
			UiKit.INFO, func(): open("Player Progression", pages.progression)))
	var news_tile := _news_todo()
	if news_tile != null:
		out.append(news_tile)
	var story_tile := _storyline_todo()
	if story_tile != null:
		out.append(story_tile)
	if not off and not season.preseason_camp:
		var pts := season.draft.scout_points
		out.append(_todo("Scout", ("[color=#38bdf8]%d scout points[/color]\n%d of %d prospects scouted" % [pts, _scouted_count(), Draft.CLASS_SIZE]) if pts > 0
			else "All points spent.\n%d of %d prospects scouted" % [_scouted_count(), Draft.CLASS_SIZE], Color("#06b6d4"), open_scouting, pts <= 0))
	var hurt_starters := team.starters().filter(func(x: Soldier): return x.is_injured())
	var hurt := team.injured()
	out.append(_todo("Adjust Lineup", "%s  -  Team OVR %d%s" % [team.scheme.display_name, team.team_ovr(),
		("\n[color=#ef4444]%d injured starter%s[/color]" % [hurt_starters.size(), "" if hurt_starters.size() == 1 else "s"]) if not hurt_starters.is_empty() else (
			("\n%d injured on the bench" % hurt.size()) if not hurt.is_empty() else "\nLineup is set.")],
		Color("#f97316"), func(): open_subtab(Tab.TEAM, "Lineup"), hurt_starters.is_empty(), not hurt_starters.is_empty()))
	var rank := func(t: Button) -> int:
		return 0 if t.get_meta("todo_urgent") else (2 if t.get_meta("todo_done") else 1)
	var keyed: Array = []
	for i in out.size():
		keyed.append([rank.call(out[i]), i, out[i]])
	keyed.sort()
	return keyed.map(func(k): return k[2])


## Week shown on Home: 0 = the current week, else a week browsed with the arrows on the week label.
var home_week := 0
var _home_anchor := ""


## Fixed size of Home's week card; the news pane beside it matches its height.
const CARD_SIZE := Vector2(0, 330)
## The news pane under the week card: fixed height, same width (both fill the space right of the to-dos); it scrolls inside.
const FEED_SIZE := Vector2(380, 0)


## Home: three columns. This week's to-dos (stack freely; the page scrolls when they run long),
## the fixed-size week card with its Preview / Sim To / Play actions under it, then the news pane.
func _home_top() -> Control:
	var team := season.user_team()
	var anchor := "%d|%d|%s|%s|%s" % [season.year, season.week, season.phase, season.offseason_stage, season.preseason_camp]
	if anchor != _home_anchor:
		_home_anchor = anchor
		home_week = 0
	if season.player_mode:
		# Career Home is all about you: no match card or league news, just your dashboard and your own news.
		return player_ui.home_dashboard(_card_actions(_shown_match(team)))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.name = "TodoColumn"
	left.custom_minimum_size.x = 330
	left.add_theme_constant_override("separation", 5)
	left.add_child(UiKit.heading("This Week", 20))
	var i := 0
	for t in _todo_tiles(team):
		left.add_child(t)
		UiKit.fade_in(t, 0.04 * i, 0.22)
		i += 1
	top.add_child(left)
	var right := VBoxContainer.new()
	right.name = "MatchColumn"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	var card := _week_card(team)
	right.add_child(card)
	right.add_child(_card_actions(_shown_match(team)))
	top.add_child(right)
	var feed := _home_feed()
	feed.custom_minimum_size = FEED_SIZE
	feed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.add_child(feed)
	return top


## The week Home shows when not browsing: the current week in season, 0 in preseason camp
## (Week 1 is next) and one past the final in the offseason.
func _now_week() -> int:
	if season.preseason_camp:
		return 0
	if season.phase == Season.PHASE_OFFSEASON:
		return season.total_weeks() + 1
	return season.week


func _shown_week() -> int:
	return home_week if home_week != 0 else _now_week()


func browse_week(dir: int) -> void:
	var w := clampi(_shown_week() + dir, 1, season.total_weeks())
	home_week = 0 if w == _now_week() else w
	select_tab(Tab.HOME)


## The shown week's match (the user's), or null for byes, TBD playoff rounds and off-weeks.
func _shown_match(team: Team) -> ScheduledMatch:
	if home_week == 0:
		if season.phase == Season.PHASE_OFFSEASON or season.preseason_camp:
			return null
		var nm := season.next_match_for(team)
		return nm if nm != null and nm.week == season.week else null
	for x in season.matches_for_week(home_week):
		if x.involves(team):
			return x
	return null


## Home's main card: a two-tone team-colour backdrop (away colours left, home right, "AWAY @ HOME"),
## the header strip, then the matchup, the final or a status panel.
func _week_card(team: Team) -> Control:
	var m := _shown_match(team)
	var opp: Team = m.opponent_of(team) if m != null else null
	var card := PanelContainer.new()
	card.name = "WeekCard"
	var sb := UiKit.flat(UiKit.PANEL, 2, 1, Color(1, 1, 1, 0.1))
	for side in ["left", "right", "top", "bottom"]:
		sb.set("content_margin_" + side, 0)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = CARD_SIZE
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
		body = _status_body(team)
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
	var w := _shown_week()
	var arrow := func(text: String, dir: int, nm: String, tip: String, off: bool) -> Button:
		var b := UiKit.button(text, func(): browse_week(dir), 20)
		UiKit.style_skewed(b, Color(0, 0, 0, 0.45))
		b.name = nm
		b.tooltip_text = tip
		b.disabled = off
		b.custom_minimum_size = Vector2(56, 42)
		return b
	row.add_child(arrow.call("<", -1, "WeekPrev", "Previous week", w <= 1))
	var text := _phase_text()
	if home_week != 0:
		text = ("WEEK %d of %d" % [w, season.regular_weeks]) if w <= season.regular_weeks else "PLAYOFFS - %s" % season.week_label(w).to_upper()
	if m != null and m.is_played():
		text += "   ·   FINAL"
	var lbl := UiKit.display(text, 24, Color.WHITE if home_week == 0 else UiKit.INFO)
	lbl.custom_minimum_size.x = 220
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.size_flags_vertical = Control.SIZE_FILL
	row.add_child(lbl)
	row.add_child(arrow.call(">", 1, "WeekNext", "Next week", w >= season.total_weeks()))
	if home_week != 0:
		var back := UiKit.button("Back to %s" % ("this week" if _now_week() >= 1 and _now_week() <= season.total_weeks() else "today"), func():
			home_week = 0
			select_tab(Tab.HOME), 15)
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
		var box := UiKit.button("Box Score", func(): open("Match Recap", func(): return pages.recap(m)), 22)
		box.name = "BoxScoreButton"
		UiKit.style_skewed(box, Color(0, 0, 0, 0.45))
		big.call(box)
	elif m != null:
		var pv := UiKit.button("Match Preview", func(): open("Match Preview", func(): return pages.preview(m)), 22)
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
	var targets := sim_to_targets()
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
	pop.id_pressed.connect(func(id: int): sim_to(targets[id][0]))
	return mb


## The accent advance button ("PLAY WEEK 3 >>", "START 2027 SEASON >>", ...).
func _play_button() -> Button:
	var b := UiKit.primary_button(_advance_text(), advance, 20)
	b.name = "PlayButton"
	b.custom_minimum_size = Vector2(0, 42)
	b.tooltip_text = _advance_blurb().replace("[color=white]", "").replace("[color=#f59e0b]", "").replace("[color=#ef4444]", "").replace("[/color]", "")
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
	var mvp := pages._soldier(m.result.mvp_id)
	if mvp != null:
		var mt := pages._team_of(mvp)
		v.add_child(UiKit.rich("[color=#c3cad6]MVP[/color]   [color=#f59e0b]%s[/color]%s" % [UiKit.esc(mvp.display_name()), ("  (%s)" % mt.abbrev) if mt else ""], 17))
	return v


## Rosters can run over the limit (trades, draft picks, extra signings) or short (trades,
## expiring deals). Week 1 needs exactly ROSTER_SIZE, later matches ROSTER_MIN..ROSTER_SIZE.
## Returns {} when legal, else {title, body, cb} for an urgent to-do.
func _roster_status(team: Team) -> Dictionary:
	var n := team.roster_count()
	var before_week1 := season.phase == Season.PHASE_OFFSEASON or season.preseason_camp or (season.phase == Season.PHASE_REGULAR and season.week == 1)
	var lo := Team.ROSTER_SIZE if before_week1 else Season.ROSTER_MIN
	if n <= Team.ROSTER_SIZE and n >= lo:
		return {}
	# Early offseason: the roster is still taking shape (expiring deals leave, signings and picks arrive).
	if season.phase == Season.PHASE_OFFSEASON and n < lo and season.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY, Season.OFF_DRAFT]:
		return {}
	# Offseason rosters may carry up to OFFSEASON_MAX until the roster review.
	if season.phase == Season.PHASE_OFFSEASON and n > Team.ROSTER_SIZE and season.offseason_stage in [Season.OFF_RESIGN, Season.OFF_FREE_AGENCY, Season.OFF_DRAFT]:
		return {}
	var when := "Week 1" if before_week1 else "your next match"
	if n > Team.ROSTER_SIZE:
		var extra := n - Team.ROSTER_SIZE
		return {"title": "Roster Cuts", "body": "[color=white]%d / %d players.[/color] Release or trade [color=#ef4444]%d[/color] before %s." % [
			n, Team.ROSTER_SIZE, extra, when], "cb": _todo_contracts}
	var short := lo - n
	return {"title": "Roster Spots Open", "body": "[color=white]%d / %d players.[/color] Call up or sign [color=#f59e0b]%d player%s[/color] before %s." % [
		n, Team.ROSTER_SIZE, short, "" if short == 1 else "s", when], "cb": open_free_agents}


## Rivalry names, head-to-head and intensity for the badge's tooltip.
func _rivalry_tip(a: Team, b: Team) -> String:
	var lines: Array[String] = []
	lines.append_array(season.rivalries.titles(a, b))
	lines.append(season.ledger.series_text(a, b))
	var last := season.ledger.last_meeting_text(a, b)
	if last != "":
		lines.append("Last meeting: %s" % last)
	lines.append("Intensity %d" % roundi(season.rivalries.intensity(a, b)))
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
	var rv_flags := season.rivalries.flags(lt, rt)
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
	if m.is_played() or m.week != season.week:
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
	var r := UiKit.label("%s   ·   #%d" % [season.record_text(t), _rank_of(t)], 16, Color(1, 1, 1, 0.7))
	r.horizontal_alignment = align
	v.add_child(r)
	return v


## Season team stats per game with league rank: {label, a, b, a_text, b_text, lower, a_rank,
## b_rank, n}. Rank 0 = no games yet. Before either side has played, falls back to the starters'
## group ratings (ranked across every team).
func compare_rows(a: Team, b: Team) -> Array:
	var agg: Dictionary = pages.team_aggregates()
	var rows: Array = []
	if int(agg[a]["gp"]) == 0 and int(agg[b]["gp"]) == 0:
		var teams: Array = season.league.teams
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


## News feed: one row per story. cat: &"league" (Player of the Week, upsets, wire, signings, trades,
## injuries, retirements, player stories) or &"prospect" (draft class).
func _feed_items() -> Array:
	var out: Array = []
	var add := func(cat: StringName, tag: String, body: String, accent: Color, cb: Callable):
		out.append({"cat": cat, "tag": tag, "body": body, "accent": accent, "cb": cb})
	# After each offseason step, a card that opens its recap.
	if season.phase == Season.PHASE_OFFSEASON or season.preseason_camp:
		var steps := season.news.digest_steps(season)
		if not steps.is_empty():
			var step: String = steps[-1]
			add.call(&"league", "OFFSEASON RECAP  ·  %s" % step.to_upper(), "[color=white]What happened in %s[/color]\n[font_size=13]%s[/font_size]" % [
				UiKit.esc(step), UiKit.esc(season.news.digest_summary(season, step))], Color("#f59e0b"), open_offseason_recap)
	# Around the league.
	var week := _last_week_with_results()
	var potw := SeasonReview.player_of_week(season, week)
	if not potw.is_empty():
		var ps: Soldier = potw["soldier"]
		var pl: Dictionary = potw["line"]
		var n_potw := SeasonReview.potw_count(season, ps, week)
		var body := UiKit.logo_bb(potw["team"], 26) + "[color=white]%s[/color] (%s)  ·  %s   %d K  %d A  %d SV  %d dmg" % [
			UiKit.esc(ps.tag()), potw["team"].abbrev, season.week_label(week), pl["kills"], pl["assists"], pl.get("saves", 0), pl["damage"]]
		if n_potw > 1:
			body += "\n[font_size=13]His %s Player of the Week this season[/font_size]" % UiKit.ordinal(n_potw)
		add.call(&"league", "PLAYER OF THE WEEK", body, UiKit.ACCENT, func(): pages.open_player(ps))
	if season.review != null and not season.review.awards.is_empty():
		var a: Dictionary = season.review.awards[0]
		add.call(&"league", "%d MVP" % season.review.year, UiKit.logo_bb(a["team"], 26) + "[color=white]%s[/color] (%s)" % [
			UiKit.esc(a["soldier"].display_name()), a["team"].abbrev], UiKit.ACCENT, func(): open("Season Awards", pages.awards))
	for u in Newsroom.upsets_in(season, week):
		var m: ScheduledMatch = u["m"]
		var w: Team = u["w"]
		var l: Team = u["l"]
		var body := "%s[color=white]%s beat %s %d - %d[/color] %s		\n[font_size=13]The %s were rated %d OVR higher[/font_size]" % [
					UiKit.logo_bb(w, 26), UiKit.esc(w.name), UiKit.esc(l.name), m.games_for(w), m.games_for(l), UiKit.logo_bb(l, 26), UiKit.esc(l.nickname), u["gap"]]
		add.call(&"league", "UPSET  ·  " + season.week_label(m.week).to_upper(), body, w.color, func(): open("Match Recap", func(): return pages.recap(m)))
	for n in season.news.latest(12):
		var accent := Color("#14b8a6")
		var wire_logo := ""
		for ab in n.get("teams", []):
			var nt := season.league.team_by_abbrev(ab)
			if nt != null:
				accent = nt.color
				wire_logo = UiKit.logo_bb(nt, 26)
				break
		add.call(&"league", "LEAGUE WIRE  ·  %s" % String(n.get("when", "")).to_upper(), wire_logo + "[color=white]%s[/color]\n[font_size=13]%s[/font_size]" % [
			UiKit.esc(String(n["headline"])), UiKit.esc(String(n["body"]))], accent, func(): open("League News", pages.news))
	for e in season.trades.last_trades:
		add.call(&"league", "TRADE", "%s[color=white]%s[/color] <-> %s[color=white]%s[/color]\n[font_size=13]%s for %s[/font_size]" % [UiKit.logo_bb(e["a"], 26), e["a"].abbrev,
			UiKit.logo_bb(e["b"], 26), e["b"].abbrev, UiKit.esc(pages._join_or_nothing(e["a_gave"])), UiKit.esc(pages._join_or_nothing(e["b_gave"]))],
			Color("#f97316"), func(): open("Trade Log", pages.trade_log))
	var hist: Array = season.fa.history
	for i in range(hist.size() - 1, maxi(-1, hist.size() - 9), -1):
		var e: Dictionary = hist[i]
		var so: Soldier = e["soldier"]
		add.call(&"league", "SIGNING", UiKit.logo_bb(e["team"], 26) + "[color=white]%s[/color] (%d OVR) to %s  ·  %s x %d yr" % [UiKit.esc(so.display_name()), so.best_ovr(),
			UiKit.esc(e["team"].name), Contracts.money(e["salary"]), e["years"]], Color("#14b8a6"), func(): pages.open_player(so))
	for inj in season.last_injuries:
		var so: Soldier = inj["soldier"]
		add.call(&"league", "INJURY", UiKit.logo_bb(inj["team"], 26) + "[color=white]%s[/color] (%s)  ·  %s, out %d wk%s" % [UiKit.esc(so.tag()), inj["team"].abbrev,
			inj["name"], inj["weeks"], "" if inj["weeks"] == 1 else "s"], UiKit.BAD, func(): pages.open_player(so))
	for h in pages._relations_news():
		add.call(&"league", "PLAYER STORY", h, Color("#a855f7"), func(): open("League News", pages.news))
	for r in season.retirements_in(season.year).slice(0, 6):
		var so: Soldier = r["soldier"]
		add.call(&"league", "RETIREMENT", (UiKit.logo_bb(r["team"], 26) if r["team"] != null else "") + "[color=white]%s[/color] retires at %d  ·  %s" % [
			UiKit.esc(so.display_name()), r["age"], UiKit.esc(r["team"].name) if r["team"] != null else "free agent"], Color("#94a3b8"), open_retirements)
	# Prospects.
	if draft_done() and season.draft.is_complete():
		var top: Prospect = season.draft.picks()[0]
		add.call(&"prospect", "%d DRAFT" % season.draft.year, "[color=white]%s[/color] went #1 to %s  ·  see the full recap" % [
			UiKit.esc(top.soldier.full_name()), UiKit.esc(top.drafted_by.name)], UiKit.INFO, open_draft_recap)
	var stories: Array = season.draft.news.slice(maxi(0, season.draft.news.size() - 12))
	stories.reverse()
	for n in stories:
		var pr: Prospect = n["prospect"]
		var kind: StringName = n["kind"]
		var col: Color = UiKit.GOOD if kind == &"rising" else (UiKit.BAD if kind == &"falling" else Color("#06b6d4"))
		var head := "STOCK UP" if kind == &"rising" else ("STOCK DOWN" if kind == &"falling" else "PROSPECT WATCH")
		add.call(&"prospect", "%s  ·  %s" % [head, season.week_label(n["week"]).to_upper()], "[color=white]%s[/color]  [color=#8b97ab]%s, proj. %s[/color]\n[font_size=13]%s[/font_size]" % [
			UiKit.esc(pr.soldier.full_name()), Scheme.ROLE_NAMES[pr.listed_role], Draft.projection_text(pr.projected_rank), UiKit.esc(n["text"])], col,
			func(): open(pr.soldier.full_name(), func(): return pages.prospect(pr)))
	return out


const FEED_FILTERS := [[&"all", "All"], [&"league", "League"], [&"prospect", "Prospects"]]
var feed_filter: StringName = &"all"
var feed_pane := 0  # 0 news, 1 playoff picture
var _feed_box: VBoxContainer


## The playoff picture pane unlocks once the trade deadline passes.
func _playoff_pane_open() -> bool:
	return season.phase == Season.PHASE_PLAYOFFS or (season.phase == Season.PHASE_REGULAR and season.week > Trades.DEADLINE_WEEK)


## Bottom of Home: the filterable news box; after the deadline, arrows flip to the playoff picture.
func _home_feed() -> Control:
	_feed_box = VBoxContainer.new()
	_feed_box.name = "HomeFeed"
	_feed_box.add_theme_constant_override("separation", 8)
	_fill_feed()
	return _feed_box


func _fill_feed() -> void:
	for c in _feed_box.get_children():
		_feed_box.remove_child(c)
		c.queue_free()
	var pane := feed_pane if _playoff_pane_open() else 0
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var title := UiKit.heading("Playoff Picture" if pane == 1 else "News", 22)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _playoff_pane_open():
		for d in [["<", "FeedPrev"], [">", "FeedNext"]]:
			var b := UiKit.button(d[0], func(): _flip_feed(), 18)
			UiKit.style_skewed(b)
			b.name = d[1]
			b.custom_minimum_size = Vector2(52, 38)
			if d[0] == "<":
				head.add_child(b)
				head.add_child(title)
			else:
				head.add_child(b)
	else:
		head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	if pane == 0:
		for f in FEED_FILTERS:
			var key: StringName = f[0]
			var b := UiKit.button(f[1], func(): _set_feed_filter(key), 15)
			UiKit.style_skewed(b, Color(UiKit.PANEL, 0.8))
			b.toggle_mode = true
			b.button_pressed = feed_filter == key
			if b.button_pressed:
				UiKit.style_primary(b)
			b.name = "Feed_" + String(key)
			head.add_child(b)
	else:
		var full := UiKit.button("Full Bracket", func(): open("Playoff Picture", pages.playoffs), 15)
		UiKit.style_skewed(full)
		head.add_child(full)
	_feed_box.add_child(head)
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_feed_box.add_child(frame)
	# Sized by the week card beside it; the pane scrolls inside.
	var sc := ScrollContainer.new()
	frame.add_child(sc)
	if pane == 1:
		var c := CenterContainer.new()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_child(pages.bracket_view(true))
		sc.add_child(c)
		return
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var n := 0
	for it in _feed_items():
		if feed_filter == &"all" or it["cat"] == feed_filter:
			var row := _feed_row(it)
			list.add_child(row)
			if n < 16:
				UiKit.fade_in(row, 0.02 * n, 0.22)
			n += 1
	if n == 0:
		list.add_child(FrontEnd.empty_note("Nothing here yet."))


func _set_feed_filter(key: StringName) -> void:
	feed_filter = key
	_fill_feed()


func _flip_feed() -> void:
	feed_pane = 1 - feed_pane
	_fill_feed()


## A compact news card: team-colour stripe and tint, a coloured kicker and the story.
func _feed_row(it: Dictionary) -> Button:
	var accent: Color = it["accent"]
	var bright := UiKit.MUTED if accent.s < 0.12 else Color.from_hsv(accent.h, clampf(accent.s, 0.4, 0.9), maxf(accent.v, 0.85))
	var b := Button.new()
	UiKit.style_button(b, Color(UiKit.PANEL_HI, 0.8), bright, 4)
	b.custom_minimum_size = Vector2(0, 76)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.pressed.connect(it["cb"])
	var tint := UiKit.gradient_rect(Color(bright, 0.16), Color(bright, 0.0), false)
	tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(tint)
	var strip := ColorRect.new()
	strip.color = bright
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	strip.offset_right = 5
	b.add_child(strip)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 18
	v.offset_right = -12
	v.offset_top = 7
	v.offset_bottom = -7
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	v.add_child(UiKit.display(it["tag"], 15, bright))
	var body := UiKit.rich(it["body"], 15)
	body.add_theme_color_override("default_color", Color("#c3cad6"))
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	v.minimum_size_changed.connect(func():
		if is_instance_valid(b) and is_instance_valid(v):
			b.custom_minimum_size.y = maxf(76.0, v.get_combined_minimum_size().y + 14.0))
	return b


func open_camp() -> void:
	open("Training Camp", pages.training_camp)


func open_draft_recap() -> void:
	open_subtab(Tab.PERSONNEL, "Draft", "Draft Recap")


func open_resign() -> void:
	open_subtab(Tab.PERSONNEL, "Contracts", "Re-sign Players")


func open_extensions() -> void:
	open_subtab(Tab.PERSONNEL, "Contracts", "Re-sign Players")


func open_free_agents() -> void:
	open_subtab(Tab.PERSONNEL, "Free Agency")


## Opens the recap of the latest finished offseason step.
func open_offseason_recap() -> void:
	pages._recap_step = ""
	open("Offseason Recap", pages.offseason_recap)


## Weekly News: the latest issue's headline from the club's paper; done once it has been read.
func _news_todo() -> Button:
	var nr := season.newsroom
	if nr.count() == 0:
		return null
	var a := nr.latest()
	var fresh := nr.unread()
	var tags: Array = a.get("tags", [])
	var body := "[color=white]%s[/color]\n%s%s" % [UiKit.esc(String(a["headline"])), UiKit.esc(String(a["when"])),
		("  -  [color=#f59e0b]%s[/color]" % UiKit.esc(" / ".join(tags).to_upper())) if not tags.is_empty() else ""]
	if fresh > 1:
		body += "  -  [color=#38bdf8]%d new issues[/color]" % fresh
	return _todo("Weekly News", body, Color("#e2e8f0"), func(): open_news(), fresh == 0)


## The Storylines to-do: the lead story. Urgent while a decision is waiting; done (greyed) once
## nothing is running.
func _storyline_todo() -> Button:
	var sl := season.storylines
	var pending := sl.pending_decisions()
	var st: Dictionary = {}
	if not pending.is_empty():
		st = pending[0]
	elif not sl.active.is_empty():
		st = sl.active[0]
	else:
		var done_this_year := sl.finished_in(season.year)
		if done_this_year.is_empty():
			return null
		st = done_this_year[0]
	var body := "[color=white]%s[/color]
%s" % [UiKit.esc(String(st["title"])), UiKit.esc(sl.status_line(st, season))]
	return _todo("Storylines", body, Color("#a855f7"), open_storylines, pending.is_empty(), not pending.is_empty())


func open_storylines() -> void:
	open("Storylines", func(): return StoryPages.list_page(season, self))


## Opens a Weekly News issue (index into newsroom.issues; -1 = the latest) and marks it read.
func open_news(i := -1) -> void:
	var nr := season.newsroom
	if nr.count() == 0:
		return
	if i < 0 or i >= nr.count():
		i = nr.count() - 1
	nr.mark_read(i)
	open("Weekly News", func(): return pages.news_article(i))


func open_callsign_proposals() -> void:
	open("Retired Callsigns", legacy_pages.callsign_proposals)


func open_hall() -> void:
	legacy_pages.tab = "hall"
	open_subtab(Tab.LEAGUE, "History", "Legacy")


func open_legacy() -> void:
	open_subtab(Tab.LEAGUE, "History", "Legacy")


func open_retirements() -> void:
	open_subtab(Tab.LEAGUE, "History", "Retirements")


func open_contracts() -> void:
	open_subtab(Tab.PERSONNEL, "Contracts", "Contracts & Payroll")


## Home to-dos jump to the matching Personnel sub-tab (Back to Home returns to the list).
func _todo_contracts() -> void:
	open_subtab(Tab.PERSONNEL, "Contracts")


func _todo_draft_room() -> void:
	if _draft_live():
		open_subtab(Tab.PERSONNEL, "Draft Room")
	else:
		open_draft_room()


func _scouted_count() -> int:
	var n := 0
	for p in season.draft.prospects:
		if p.points > 0:
			n += 1
	return n


## The draft is finished (roster review or later).
func draft_done() -> bool:
	return season.phase == Season.PHASE_OFFSEASON and season.offseason_stage in [Season.OFF_REVIEW, Season.OFF_CAMP, Season.OFF_DONE]


func open_scouting() -> void:
	open_subtab(Tab.PERSONNEL, "Draft", "Scouting")


func open_draft_room() -> void:
	open_subtab(Tab.PERSONNEL, "Draft", "Draft Room")


func open_mock_draft() -> void:
	open_subtab(Tab.PERSONNEL, "Draft", "Mock Draft")


## The Team tab is a custom layout (see _tab_view): the Roster / Lineup pane, live cards, a
## coming-soon strip. No tile sections.
func _team_sections() -> Array:
	return []


const TEAM_VIEWS := ["Roster", "Lineup", "Green Team", "Team Stats"]
var team_view := 0  # 0 roster, 1 lineup, 2 green team
var _team_box: VBoxContainer


## Top of the Team tab: one big pane whose sub-tabs switch between the full Roster and Lineup screens.
func _team_top() -> Control:
	_team_box = VBoxContainer.new()
	_team_box.name = "TeamPane"
	_team_box.add_theme_constant_override("separation", 4)
	_fill_team_box()
	return _team_box


func _pick_team_view(i: int) -> void:
	team_view = i
	_fill_team_box()


## Sub-tab badges: "!" on Roster when it isn't legal to play, on Lineup when a starter is hurt,
## on Green Team when it breaks a Week 1 rule or a prospect wants out.
func _team_badges(team: Team) -> Array:
	var green_alert := GreenTeam.user_error(team) != "" or team.green_team.any(func(x: Soldier): return x.trade_request)
	return ["!" if not _roster_status(team).is_empty() else "",
		"!" if team.starters().any(func(x: Soldier): return x.is_injured()) else "",
		"!" if green_alert else ""]


## `keep`: an in-place refresh (sort, swap, scheme change) - keep the pane's scroll and focus.
func _fill_team_box(keep := false) -> void:
	var scroll_pos := 0
	var focus_index := -1
	if keep:
		if _scroll and is_instance_valid(_scroll):
			scroll_pos = _scroll.scroll_vertical
		focus_index = app.focusables(_team_box).find(get_viewport().gui_get_focus_owner())
	for c in _team_box.get_children():
		_team_box.remove_child(c)
		c.queue_free()
	var team := season.user_team()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_subtab_bar(TEAM_VIEWS, team_view, _team_badges(team), _pick_team_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _team_pane_info(team), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.custom_minimum_size.x = 640
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	_team_box.add_child(head)
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	sb.border_width_top = 3
	sb.border_color = UiKit.ACCENT
	sb.set_content_margin_all(12)
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_team_box.add_child(frame)
	var sc := ScrollContainer.new()
	sc.name = "TeamPaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(sc)
	_scroll = sc
	var body: Control
	match team_view:
		1: body = pages.lineup()
		2: body = pages.green_team()
		3: body = pages.team_stats()
		_: body = pages.roster()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_pad_scroll_body(body))
	if keep and _scroll and is_instance_valid(_scroll):
		_restore_pane(_scroll, scroll_pos, focus_index, _team_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)
		sc.follow_focus = true


func _restore_pane(sc: ScrollContainer, pos: int, focus_index: int, box: Control) -> void:
	for i in 2:
		await get_tree().process_frame
		if not is_instance_valid(sc):
			return
		sc.scroll_vertical = pos
	if not is_instance_valid(box):
		return
	var list: Array[Control] = app.focusables(box)
	if not app.mouse_mode and focus_index >= 0 and focus_index < list.size():
		list[focus_index].grab_focus()
	sc.scroll_vertical = pos
	sc.follow_focus = true


func _team_pane_info(team: Team) -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	if team_view == 1:
		return "[color=#8b97ab]SCHEME[/color] %s%s[color=#8b97ab]TEAM OVR[/color] [color=%s]%d[/color]" % [
			team.scheme.display_name, dot, UiKit.hex(UiKit.ovr_color(team.team_ovr())), team.team_ovr()]
	var group: Array[Soldier] = team.green_team if team_view == 2 else team.roster
	var age := 0.0
	for s in group:
		age += s.age
	var n := team.roster_count()
	var g := team.green_team.size()
	var covers := team.covers().size()
	return "[color=#8b97ab]ROSTER[/color] [color=%s]%d/%d[/color]%s%s[color=#8b97ab]GREEN[/color] [color=%s]%d/%d[/color]%s[color=#8b97ab]AVG AGE[/color] %.1f%s[color=#8b97ab]PAYROLL[/color] %s" % [
		"#ef4444" if n > Team.ROSTER_SIZE else "white", n, Team.ROSTER_SIZE, " [color=#8b97ab]+%d INJ REPL[/color]" % covers if covers > 0 else "", dot,
		"#ef4444" if g > Team.GREEN_SIZE else "white", g, Team.GREEN_SIZE, dot, age / maxi(1, group.size()), dot,
		Contracts.money(Contracts.payroll(team, season.cap_year()))]


func _stat_card(title: String, big: String, caption: String, detail: String, accent: Color, cb: Callable, alert := "") -> Button:
	# Every card wears the team trim; colour only means something on the alert chip.
	var chip_color := UiKit.GOLD
	accent = UiKit.MUTED if accent == UiKit.MUTED else UiKit.TRIM
	var b := UiKit.tile(title, "", Vector2(0, 146), accent, cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var foot := HBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_left = 18
	foot.offset_right = -18
	foot.offset_top = -96
	foot.offset_bottom = -12
	foot.add_theme_constant_override("separation", 10)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(foot)
	var d := UiKit.rich(detail, 14)
	d.add_theme_color_override("default_color", UiKit.MUTED)
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.size_flags_vertical = Control.SIZE_SHRINK_END
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(d)
	var num := VBoxContainer.new()
	num.add_theme_constant_override("separation", -6)
	num.size_flags_vertical = Control.SIZE_SHRINK_END
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl := UiKit.display(big, 48, accent.lightened(0.15), true)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if big.is_valid_int():
		Fx.count_memo(bl, "card:" + title, int(big))
	num.add_child(bl)
	var cl := UiKit.label(caption, 12, UiKit.MUTED)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num.add_child(cl)
	foot.add_child(num)
	if alert != "":
		var chip := PanelContainer.new()
		var cs := UiKit.flat(chip_color, 4)
		cs.content_margin_left = 10
		cs.content_margin_right = 10
		cs.content_margin_top = 2
		cs.content_margin_bottom = 2
		cs.skew = Vector2(UiKit.SKEW, 0)
		chip.add_theme_stylebox_override("panel", cs)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(UiKit.display(alert, 14, Color(0.03, 0.04, 0.08), true))
		chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		chip.offset_right = -14
		chip.offset_top = 16
		b.add_child(chip)
		UiKit.pulse(chip)
	return b


## The League tab is a custom layout (see _tab_view): the Standings / Scores / Leaders / Playoffs
## pane, live cards, a link strip. No tile sections.
func _league_sections() -> Array:
	return []


const LEAGUE_VIEWS := ["Standings", "Scores", "Leaders", "Playoffs", "Teams", "News", "History"]
var league_view := 0
var league_week := 0  # Scores view week; 0 = the latest week with results
var _league_box: VBoxContainer


func _league_top() -> Control:
	_league_box = VBoxContainer.new()
	_league_box.name = "LeaguePane"
	_league_box.add_theme_constant_override("separation", 4)
	_fill_league_box()
	return _league_box


func _pick_league_view(i: int) -> void:
	league_view = i
	_fill_league_box()


## What a League tab can show: [label, page title, builder] per mode (see _personnel_modes).
func _league_modes(view: int) -> Array:
	match view:
		0:
			return [["Standings", "Standings", _league_standings]]
		1:
			return [["Scores", "Scores", _league_scores]]
		2:
			return [["Leaders", "League Leaders", stats_pages.leaders], ["All Players", "League Stats", pages.league_stats], ["All Teams", "League Team Stats", pages.league_team_stats]]
		3:
			return [["Playoffs", "Playoff Picture", _league_playoffs]]
		4:
			return [["Rankings", "Team Rankings", pages.team_rankings], ["All Teams", "Teams", pages.teams]]
		5:
			return [["League News", "League News", pages.news], ["Weekly Paper", "News Archive", pages.news_archive]]
	return [["Legacy", "Legacy", legacy_pages.legacy], ["Season Awards", "Awards & Development", pages.awards], ["Retirements", "Retirements", pages.retirements]]


func _fill_league_box(keep := false) -> void:
	var scroll_pos := 0
	if keep:
		var old := _league_box.find_child("LeaguePaneScroll", true, false) as ScrollContainer
		if old:
			scroll_pos = old.scroll_vertical
	for c in _league_box.get_children():
		_league_box.remove_child(c)
		c.queue_free()
	league_view = clampi(league_view, 0, LEAGUE_VIEWS.size() - 1)
	var modes := _league_modes(league_view)
	var mode := clampi(int(_league_mode.get(league_view, 0)), 0, modes.size() - 1)
	_league_mode[league_view] = mode
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_subtab_bar(LEAGUE_VIEWS, league_view, [], _pick_league_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _league_pane_info(), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	_league_box.add_child(head)
	var frame := _pane_frame()
	_league_box.add_child(frame)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	frame.add_child(inner)
	if modes.size() > 1:
		inner.add_child(_mode_bar(modes, mode, func(i: int):
			_league_mode[league_view] = i
			_fill_league_box()))
	var sc := ScrollContainer.new()
	sc.name = "LeaguePaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.follow_focus = true
	inner.add_child(sc)
	_scroll = sc
	var body: Control = modes[mode][2].call()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_pad_scroll_body(body))
	if keep:
		_restore_pane(sc, scroll_pos, -1, _league_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)


func _league_pane_info() -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	var team := season.user_team()
	var field := season.playoff_field() if season.phase == Season.PHASE_REGULAR else []
	var seed := field.find(team)
	var where := ("[color=#22c55e]SEED %d[/color]" % (seed + 1)) if seed >= 0 else ("[color=#ef4444]OUTSIDE[/color]" if season.phase == Season.PHASE_REGULAR else "-")
	return "[color=#8b97ab]%s[/color]%s[color=#8b97ab]YOU[/color] %s  %s%s[color=#8b97ab]PLAYOFF SPOTS[/color] %d" % [
		season.week_label(clampi(season.week, 1, season.total_weeks())).to_upper(), dot, season.record_text(team), where, dot, season.playoff_teams]


## Standings: four division cards in a 2x2 grid (or one whole-league table).
func _league_standings() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	var field := season.playoff_field()
	var seeds := {}
	for i in field.size():
		seeds[field[i]] = i + 1
	var n_div := season.divisions().size() if season.has_divisions() else 0
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	if n_div > 0:
		for o in [["div", "Divisions"], ["league", "Whole league"]]:
			var val: String = o[0]
			var b := pages._seg(o[1], pages.standings_view == val, func():
				pages.standings_view = val
				_fill_league_box(), 15)
			b.custom_minimum_size.x = 150
			nav.add_child(b)
	var key := UiKit.rich("[color=%s]■[/color] [color=#8b97ab]division leader[/color]    [color=%s]■[/color] [color=#8b97ab]wild card[/color]" % [
		UiKit.hex(UiKit.ACCENT), UiKit.hex(UiKit.INFO)], 14)
	key.autowrap_mode = TextServer.AUTOWRAP_OFF
	key.fit_content = true
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nav.add_child(key)
	v.add_child(nav)
	if n_div == 0 or pages.standings_view == "league":
		v.add_child(pages._standings_table(season.standings(), seeds, false))
		return v
	var grid := GridContainer.new()
	grid.name = "DivisionGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	for d in season.divisions():
		grid.add_child(_division_card(d, seeds, n_div))
	v.add_child(grid)
	return v


func _division_card(div: String, seeds: Dictionary, n_div: int) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := UiKit.flat(Color(0, 0, 0, 0.28), 4, 1, Color(1, 1, 1, 0.06))
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	card.add_child(col)
	var cols := [["W-L", 70], ["GW-GL", 80], ["DIFF", 60], ["STRK", 60], ["SEED", 70]]
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var dl := UiKit.display(div.to_upper() + " DIVISION", 19, Color.WHITE, true)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(dl)
	for c in cols:
		var l := UiKit.label(c[0], 12, UiKit.MUTED)
		l.custom_minimum_size.x = c[1]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		head.add_child(l)
	col.add_child(head)
	var rows: Array = season.division_standings(div)
	for i in rows.size():
		var r: StandingRow = rows[i]
		var t := r.team
		var seed := int(seeds.get(t, 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var bar := ColorRect.new()
		bar.color = t.color
		bar.custom_minimum_size = Vector2(4, 0)
		row.add_child(bar)
		var rk := UiKit.label(str(i + 1), 15, UiKit.MUTED)
		rk.custom_minimum_size.x = 18
		rk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rk.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(rk)
		var logo := UiKit.team_logo(t, 30)
		logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(logo)
		var nm := UiKit.label(t.name, 17, Color.WHITE if seed > 0 else UiKit.TEXT)
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(nm)
		var gd := r.game_diff()
		var seed_col := UiKit.ACCENT if seed > 0 and seed <= n_div else (UiKit.INFO if seed > 0 else UiKit.MUTED)
		var vals := [["%d-%d" % [r.wins, r.losses], Color.WHITE], ["%d-%d" % [r.games_won, r.games_lost], UiKit.TEXT],
			["%+d" % gd, UiKit.GOOD if gd > 0 else (UiKit.BAD if gd < 0 else UiKit.MUTED)],
			[r.streak, UiKit.GOOD if r.streak.begins_with("W") else (UiKit.BAD if r.streak.begins_with("L") else UiKit.MUTED)],
			[("%d %s" % [seed, "DIV" if seed <= n_div else "WC"]) if seed > 0 else "-", seed_col]]
		for k in vals.size():
			var l := UiKit.label(vals[k][0], 16, vals[k][1])
			l.custom_minimum_size.x = cols[k][1]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(l)
		var b := pages._click_wrap(row, func(): open(t.name, func(): return pages.team_roster(t)), 42)
		b.name = "Div_%s_%d" % [div, i]
		if t.user_controlled:
			b.add_theme_stylebox_override("normal", UiKit.flat(UiKit.MINE, 6, 2, UiKit.ACCENT.darkened(0.15)))
		col.add_child(b)
	return card


## Scores: one week of results (or fixtures) with week arrows.
func _league_scores() -> Control:
	var w := league_week if league_week > 0 else _last_week_with_results()
	w = clampi(w, 1, season.total_weeks())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	for d in [["< Prev week", -1], ["Next week >", 1]]:
		var dir: int = d[1]
		var b := UiKit.button(d[0], func():
			league_week = clampi(w + dir, 1, season.total_weeks())
			_fill_league_box(), 15)
		UiKit.style_skewed(b)
		b.disabled = (w <= 1) if dir < 0 else (w >= season.total_weeks())
		nav.add_child(b)
		if dir < 0:
			var lbl := UiKit.display(season.week_label(w).to_upper(), 22, Color.WHITE, true)
			lbl.custom_minimum_size.x = 240
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			nav.add_child(lbl)
	v.add_child(nav)
	var matches: Array = season.matches_for_week(w)
	for m in matches:
		v.add_child(pages._score_line(m))
	var byes: Array = season.bye_teams(w)
	if not byes.is_empty():
		v.add_child(UiKit.label("BYE: %s" % ", ".join(PackedStringArray(byes.map(func(t: Team): return t.name))), 15, UiKit.MUTED))
	return v


func _league_playoffs() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.add_child(pages.bracket_view(false))
	var more := UiKit.button("Full playoff picture", func(): open("Playoff Picture", pages.playoffs), 14)
	UiKit.style_skewed(more)
	more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(more)
	return v


## A row of cards, padded with empty slots to `cols` so it lines up with the row above.
func _card_row(row_name: String, cards: Array, cols: int) -> Control:
	var row := HBoxContainer.new()
	row.name = row_name
	row.add_theme_constant_override("separation", 14)
	var n := 0
	for c in cards:
		row.add_child(c)
		UiKit.fade_in(c, 0.04 * n, 0.25)
		n += 1
	for i in range(cards.size(), cols):
		var pad := Control.new()
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pad)
	return row


## The Personnel tab is a custom layout (see _tab_view): the Contracts / Trades / Draft pane,
## live cards, a second row of cards. No tile sections.
func _personnel_sections() -> Array:
	return []


const PERS_VIEWS := ["Contracts", "Trades", "Free Agency", "Draft"]
## Sub-view (mode) shown inside each Personnel / League tab: view index -> mode index.
var _pers_mode := {}
var _league_mode := {}
var personnel_view := 0
var _personnel_key := ""  # phase the view was picked for; a new phase re-picks the default
var _pers_box: VBoxContainer


func _personnel_views() -> Array:
	return PERS_VIEWS


func _personnel_view_names() -> Array:
	return PERS_VIEWS


func _draft_live() -> bool:
	return season.draft.is_started() and not draft_done()


## The draft whose recap the Draft tab shows: this year's once it is complete, else the latest past one (null: none yet).
func _recap_draft() -> Draft:
	if season.draft.is_complete():
		return season.draft
	return season.past_drafts[-1] if not season.past_drafts.is_empty() else null


## What a Personnel tab can show: [label, page title (what the page refreshes itself under), builder] per mode.
## One mode means no toggle row. The pages refresh with hub.replace(title, ...), which finds them again by title.
func _personnel_modes(view: int) -> Array:
	match view:
		0:
			return [["Contracts", "Contracts & Payroll", pages.contracts], ["Re-sign", "Re-sign Players", pages.resign]]
		1:
			return [["Offers & Block", "Trades", pages.trade_hub], ["Trade Log", "Trade Log", pages.trade_log]]
		2:
			return [["Free Agency", "Free Agents", pages.free_agents]]
	var out: Array = [["Scouting", "Scouting", pages.scouting], ["Mock Draft", "Mock Draft", pages.mock_draft]]
	if _draft_live():
		out.append(["Draft Room", "Draft Room", pages.draft_room])
	var rd := _recap_draft()
	if rd != null:
		out.append(["Recap", "Draft Recap", func(): return pages.draft_recap(rd)])
	return out


## (view, mode) a refreshing page title belongs to inside a pane tab; (-1, -1) when it is not a pane page.
func _pane_lookup(tab: int, title: String) -> Vector2i:
	if tab == Tab.PERSONNEL and title in ["Trade Offers", "Trade Block"]:
		return Vector2i(1, 0)
	var n: int = PERS_VIEWS.size() if tab == Tab.PERSONNEL else LEAGUE_VIEWS.size()
	for v in n:
		var modes: Array = _personnel_modes(v) if tab == Tab.PERSONNEL else _league_modes(v)
		for m in modes.size():
			if modes[m][1] == title:
				return Vector2i(v, m)
	return Vector2i(-1, -1)


## The view that matters most right now (also picks its mode): the draft on draft day, free agency in its window,
## re-signing after the Final, trades in season, contracts otherwise.
func _personnel_default() -> int:
	_pers_mode.clear()
	if season.phase == Season.PHASE_OFFSEASON:
		if season.offseason_stage == Season.OFF_DRAFT and _draft_live():
			_pers_mode[3] = 2
			return 3
		if season.offseason_stage == Season.OFF_FREE_AGENCY:
			return 2
		if season.offseason_stage == Season.OFF_RESIGN or season.can_resign():
			_pers_mode[0] = 1
		return 0
	if season.preseason_camp:
		return 0
	return 1


func _personnel_key_now() -> String:
	return "%d|%s|%s" % [season.year, season.phase, season.offseason_stage]


func _personnel_top() -> Control:
	var key := _personnel_key_now()
	if key != _personnel_key:
		_personnel_key = key
		personnel_view = _personnel_default()
	_pers_box = VBoxContainer.new()
	_pers_box.name = "PersonnelPane"
	_pers_box.add_theme_constant_override("separation", 4)
	_fill_personnel_box()
	return _pers_box


func _pick_personnel_view(i: int) -> void:
	personnel_view = i
	_fill_personnel_box()


## Sub-tab badges: Contracts "!" when over the cap or roster limit, Trades the pending offer count,
## Draft "!" while the user is on the clock.
func _personnel_badges() -> Array:
	var team := season.user_team()
	var cap_issue := Contracts.cap_space(team, season.cap_year()) < 0 or team.is_over_roster_limit()
	var offers := season.trades.offers.size()
	var d := season.draft
	var on_clock := _draft_live() and not d.is_complete() and d.on_the_clock() == team
	return ["!" if cap_issue else "", str(offers) if offers > 0 else "", "", "!" if on_clock else ""]


## One row of text toggles for a tab's sub-views. `pick` gets the mode index.
func _mode_bar(modes: Array, current: int, pick: Callable) -> Control:
	var bar := HBoxContainer.new()
	bar.name = "ModeBar"
	bar.add_theme_constant_override("separation", 4)
	for i in modes.size():
		var idx := i
		var b := Button.new()
		b.text = String(modes[i][0]).to_upper()
		b.custom_minimum_size = Vector2(0, 32)
		b.focus_mode = Control.FOCUS_ALL
		UiKit.style_tab(b, i == current, 16)
		b.pressed.connect(func(): pick.call(idx))
		bar.add_child(b)
	return bar


## `keep`: an in-place refresh (sort, offer, pick) - keep the pane's scroll and focus.
func _fill_personnel_box(keep := false) -> void:
	var scroll_pos := 0
	var focus_index := -1
	if keep:
		var old := _pers_box.find_child("PersonnelPaneScroll", true, false) as ScrollContainer
		if old:
			scroll_pos = old.scroll_vertical
		focus_index = app.focusables(_pers_box).find(get_viewport().gui_get_focus_owner())
	for c in _pers_box.get_children():
		_pers_box.remove_child(c)
		c.queue_free()
	personnel_view = clampi(personnel_view, 0, PERS_VIEWS.size() - 1)
	var modes := _personnel_modes(personnel_view)
	var mode := clampi(int(_pers_mode.get(personnel_view, 0)), 0, modes.size() - 1)
	_pers_mode[personnel_view] = mode
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_subtab_bar(PERS_VIEWS, personnel_view, _personnel_badges(), _pick_personnel_view))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var info := UiKit.rich("[right]%s[/right]" % _personnel_pane_info(), 15)
	info.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	_pers_box.add_child(head)
	var frame := _pane_frame()
	_pers_box.add_child(frame)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	frame.add_child(inner)
	if modes.size() > 1:
		inner.add_child(_mode_bar(modes, mode, func(i: int):
			_pers_mode[personnel_view] = i
			_fill_personnel_box()))
	var sc := ScrollContainer.new()
	sc.name = "PersonnelPaneScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(sc)
	_scroll = sc
	var body: Control = modes[mode][2].call()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_pad_scroll_body(body))
	if keep:
		_restore_pane(sc, scroll_pos, focus_index, _pers_box)
	else:
		UiKit.fade_in(body, 0.0, 0.2)
		sc.follow_focus = true


## The framed panel a pane tab's body sits in.
func _pane_frame() -> PanelContainer:
	var frame := PanelContainer.new()
	var sb := UiKit.flat(Color(UiKit.PANEL, 0.85), 4, 1, Color(1, 1, 1, 0.08))
	sb.border_width_top = 3
	sb.border_color = UiKit.ACCENT
	sb.set_content_margin_all(12)
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return frame


func _personnel_pane_info() -> String:
	var dot := "   [color=#8b97ab]·[/color]   "
	var team := season.user_team()
	var cy := season.cap_year()
	var space := Contracts.cap_space(team, cy)
	return "[color=#8b97ab]PAYROLL[/color] %s [color=#8b97ab]of %s[/color]%s[color=#8b97ab]CAP SPACE[/color] [color=%s]%s[/color]%s[color=#8b97ab]ROSTER[/color] [color=%s]%d / %d[/color]" % [
		Contracts.money(Contracts.payroll(team, cy)), Contracts.money(Contracts.SALARY_CAP), dot,
		UiKit.hex(UiKit.GOOD if space >= 0 else UiKit.BAD), Contracts.money(space), dot,
		UiKit.hex(UiKit.BAD if team.is_over_roster_limit() else Color.WHITE), team.roster.size(), Team.ROSTER_SIZE]


## The Club tab is a custom layout (see _tab_view): the club's money, its market and buzz and its
## facilities, then the spending screens that are still to come. No tile sections.
func _club_sections() -> Array:
	return []


func _club_view(v: VBoxContainer) -> void:
	var team := season.user_team()
	var rv := season.revenue
	var l := rv.ledger_of(season.year, team)
	var table := rv.table(season)
	var rank := 0
	for i in table.size():
		if table[i]["team"] == team:
			rank = i + 1
	var fin := _stat_card("Finances", Contracts.money(roundi(float(l.get("revenue", 0.0)))), "REVENUE %d" % season.year,
		"Net [color=white]%s[/color]  ·  Fund [color=white]%s[/color]
#%d of %d in the league" % [
			Contracts.money(roundi(float(l.get("net", 0.0)))), Contracts.money(roundi(rv.cash_of(team))), rank, table.size()],
		UiKit.TRIM, func(): open("Finances", club.finances))
	var trend := Market.trend(team)
	var mb := _stat_card("Market & Buzz", Market.band_name(team.buzz).to_upper(), "BUZZ %d" % roundi(team.buzz),
		"[color=white]%s[/color] (%d)  ·  resting %d
%s" % [Market.market_name(team), team.market_rating, roundi(Market.baseline(team)),
			"Rising" if trend == &"up" else ("Cooling" if trend == &"down" else "Holding steady")],
		UiKit.TRIM, func(): open("Market & Buzz", club.market_buzz))
	v.add_child(UiKit.heading("CLUB", 22))
	var total := 0
	for id in Facilities.IDS:
		total += Facilities.level(team, id)
	var offseason := season.phase == Season.PHASE_OFFSEASON
	var fac := _stat_card("Facilities", "%d / %d" % [total, Facilities.IDS.size() * Facilities.MAX_LEVEL], "LEVELS",
		"Upkeep [color=white]%s[/color] a year
%s" % [Contracts.money(Facilities.upkeep_due(season, team)),
			("%d upgrade%s left this offseason" % [season.facilities.upgrades_left(season, team), "" if season.facilities.upgrades_left(season, team) == 1 else "s"]) if offseason else "Upgrades open in the offseason"],
		UiKit.TRIM, func(): open("Facilities", club.facilities))
	v.add_child(_card_row("ClubCards", [fin, mb, fac], 4))
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	v.add_child(gap)
	v.add_child(_club_soon_strip())


## Not-yet-built Club screens as a thin, dimmed strip.
func _club_soon_strip() -> Control:
	var h := HBoxContainer.new()
	h.name = "ClubSoonStrip"
	h.add_theme_constant_override("separation", 10)
	h.modulate = Color(1, 1, 1, 0.6)
	var l := UiKit.display("COMING SOON", 15, UiKit.MUTED)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	for d in [["Stadium", ["Capacity and upgrades", "A bigger crowd effect"]],
			["Ticket Pricing", ["Set your own prices", "Higher prices earn more per fan but cost attendance and buzz"]]]:
		var title: String = d[0]
		var bullets: Array = d[1]
		var b := UiKit.button(title, func(): coming_soon(title, bullets), 14)
		UiKit.style_skewed(b, Color(UiKit.PANEL, 0.6))
		h.add_child(b)
	return h


## The Settings tab is a custom layout (see _tab_view): two rows of cards. No tile sections.
func _settings_sections() -> Array:
	return []


func _settings_view(v: VBoxContainer) -> void:
	var offseason := season.phase == Season.PHASE_OFFSEASON
	var career := season.player_mode
	var noun := "Career" if career else "Franchise"
	var used := 0
	for sl in range(1, SaveSystem.SLOTS + 1):
		if SaveSystem.has_slot(sl):
			used += 1
	var auto := SaveSystem.slot_info(SaveSystem.AUTO_SLOT)
	var latest := {}
	for sl in range(0, SaveSystem.SLOTS + 1):
		var info := SaveSystem.slot_info(sl)
		if not info.is_empty() and str(info.get("saved_at", "")) > str(latest.get("saved_at", "")):
			latest = info
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 70)
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(root)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	list.custom_minimum_size.x = 620
	root.add_child(list)
	var right := CenterContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	var card := VBoxContainer.new()
	card.custom_minimum_size.x = 440
	card.add_theme_constant_override("separation", 10)
	right.add_child(card)
	var d_title := UiKit.display("", 48, Color.WHITE, true)
	var d_body := UiKit.label("", 19, Color("#b4bfd0"))
	d_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d_body.custom_minimum_size.x = 440
	card.add_child(UiKit.display("ABOUT THIS OPTION", 17, UiKit.MUTED))
	card.add_child(d_title)
	card.add_child(d_body)
	var add := func(title: String, value: String, desc: String, cb: Callable) -> MenuText:
		var b := MenuText.new(title, 38, UiKit.ACCENT, "", 620)
		if value != "":
			b.set_value(value, 24)
		b.pressed.connect(cb)
		b.focus_entered.connect(func():
			d_title.text = title.to_upper()
			d_body.text = desc)
		list.add_child(b)
		return b
	var first: MenuText = add.call("Sim Options", "OFF" if offseason else "W%d" % season.week,
		"Sim a week, to the playoffs, or the whole season.", func(): open("Sim Options", pages.sim_options))
	add.call("Save " + noun, "%d/%d" % [used, SaveSystem.SLOTS],
		("Autosave: %s %s. The autosave updates every week." % [auto.get("year", ""), auto.get("week", "")]) if not auto.is_empty() else "Write your game to a slot. The autosave updates every week.",
		func(): open("Save " + noun, func(): return pages.save_load(true)))
	add.call("Load " + noun, str(used + (0 if auto.is_empty() else 1)),
		("Latest: %s, %s %s." % [str(latest.get("label", "")) if str(latest.get("label", "")) != "" else "Slot %d" % int(latest.get("slot", 0)), latest.get("abbrev", ""), latest.get("week", "")]) if not latest.is_empty() else "No saves yet.",
		func(): open("Load " + noun, func(): return pages.save_load(false)))
	if not career:
		add.call("Trade Difficulty", String(Trades.DIFFICULTY_NAMES[Trades.difficulty()]).to_upper(),
			"How hard the AI bargains. Easy: it can be fleeced. Normal: fair swaps. Hard: it wants an edge. Press to switch.",
			func():
				season.settings.trade_difficulty = (Trades.difficulty() + 1) % Trades.DIFFICULTY_NAMES.size()
				season.settings.apply()
				refresh())
	add.call("Animations", "REDUCED" if Fx.is_reduced() else "ON",
		"Reduced skips menu motion and count-ups. Press to switch.",
		func():
			season.settings.reduce_animations = not Fx.is_reduced()
			season.settings.apply()
			refresh())
	add.call("Match Intro", "ON" if season.settings.viewer_intro else "OFF",
		"The broadcast intro before a watched 3D match: teams, starting fives, stakes and storylines. Space skips it.",
		func():
			season.settings.viewer_intro = not season.settings.viewer_intro
			refresh())
	add.call("Sim Recap", "ON" if season.settings.viewer_recap else "OFF",
		"When you sim your match instead of watching it, show the broadcast recap first: final score, player of the match and the leaders. Space or a click skips it. Multi-week sims never show it.",
		func():
			season.settings.viewer_recap = not season.settings.viewer_recap
			refresh())
	add.call("Stamina", "ON" if season.settings.stamina_on else "OFF",
		"Off: nobody ever tires, in a match or over the season, so there are no stamina penalties, injury-risk bumps or automatic substitutions. Turn it back on and stamina starts to wear down again from the next week you sim.",
		func():
			season.settings.stamina_on = not season.settings.stamina_on
			season.apply_stamina_setting()
			refresh())
	add.call("Subs in Simmed Weeks", "HOLD LINEUP" if season.settings.sim_subs_hold else "AUTO",
		"When you sim a week instead of watching, tired starters are swapped for rested bench players between games (Auto), or your starting five plays every game (Hold lineup). AI teams always use Auto.",
		func():
			season.settings.sim_subs_hold = not season.settings.sim_subs_hold
			refresh())
	add.call("Round Replay", "ON" if season.settings.viewer_replay else "OFF",
		"After each game and sudden-death round, the best play is shown again with slow motion before the result. Space or a click skips it.",
		func():
			season.settings.viewer_replay = not season.settings.viewer_replay
			refresh())
	add.call("3D Viewer Quality", "AUTO" if season.settings.viewer_auto_quality else ("LOW" if season.settings.viewer_low_quality else "HIGH"),
		"Auto starts on High and drops to Low by itself if the match cannot hold about 60 fps. High keeps shadows, crowd and full weather. Low turns off shadows and the crowd and thins the weather. Press to cycle. Q while watching switches High / Low by hand.",
		func():
			var st := season.settings
			if st.viewer_auto_quality:
				st.viewer_auto_quality = false
				st.viewer_low_quality = false
			elif not st.viewer_low_quality:
				st.viewer_low_quality = true
			else:
				st.viewer_auto_quality = true
				st.viewer_low_quality = false
			refresh())
	add.call("Uniform Style", "CAMO" if season.settings.viewer_camo else "SOLID",
		"Solid team kits (the default) or a digital camouflage in the team's colours on the jacket and trousers. Also toggled with U while watching.",
		func():
			season.settings.viewer_camo = not season.settings.viewer_camo
			if viewer is MatchViewer3D:
				(viewer as MatchViewer3D).set_camo(season.settings.viewer_camo)   # applied live
			refresh())
	add.call("Debug Sim Tools", "", "Single matches, batch sims and a raw ratings sandbox.", app.open_debug)
	add.call("Main Menu", "", "Back to the title screen. Your %s stays loaded." % noun.to_lower(), app.show_title)
	first.focus_entered.emit()


func open_standings() -> void:
	open("Standings", pages.standings)


# --- tile text helpers -------------------------------------------------------------

## What the week card says when there is no match to show: {kicker, title, body, cta_text, cta, team}.
func _status_info(team: Team) -> Dictionary:
	var w := _shown_week()
	if home_week != 0:
		var info := {"kicker": season.week_label(w), "cta_text": "Scores & Schedule", "team": team,
			"cta": func(): open("Scores & Schedule", func(): return pages.scores(w))}
		if w <= season.regular_weeks:
			info.merge({"title": "Bye Week", "body": "No match in %s. The squad trains." % season.week_label(w)})
		elif season.matches_for_week(w).is_empty():
			info.merge({"title": "To Be Decided", "body": "%s matchups are set by earlier playoff results." % season.week_label(w)})
		else:
			info.merge({"title": "No Match", "body": "%s goes on without you." % season.week_label(w)})
		return info
	if season.phase == Season.PHASE_OFFSEASON:
		var champ := season.champion
		var next_step := ""
		var target := open_draft_room
		var cta := "Draft Room"
		match season.offseason_stage:
			Season.OFF_RESIGN:
				next_step = "Re-sign your expiring players and catch up on the awards and retirements, then advance to free agency."
				target = open_resign
				cta = "Re-sign Players"
			Season.OFF_FREE_AGENCY:
				next_step = "Free agency, day %d of %d: bid on soldiers before they sign elsewhere. The draft follows." % [season.fa_day, Season.FA_DAYS]
				target = open_free_agents
				cta = "Free Agents"
			Season.OFF_DRAFT:
				next_step = "Draft day is here: make your picks."
			Season.OFF_REVIEW:
				var over := -Contracts.apron_room(team, season.cap_year())
				next_step = "Roster review: undrafted prospects are in free agency. Make your cuts and moves%s, then advance to training camp." % (
					(" ([color=#ef4444]%s over the apron[/color])" % Contracts.money(over)) if over > 0 else "")
				target = open_contracts
				cta = "Contracts & Payroll"
			Season.OFF_CAMP:
				next_step = "Training camp: set every player's focus ([color=#38bdf8]%d without one[/color]), then start the season." % season.camp.unplanned(team)
				target = open_camp
				cta = "Training Camp"
			_:
				next_step = "Free agency is over. Week 1 needs exactly %d players (you have %d). Start the season when ready." % [Team.ROSTER_SIZE, team.roster.size()]
				target = open_contracts
				cta = "Contracts & Payroll"
		return {"kicker": "%d champions" % season.year, "title": champ.name if champ else "Season Complete", "team": champ if champ else team,
			"body": "The %d season is in the books.\n\n%s" % [season.year, next_step], "cta_text": cta, "cta": target}
	if season.preseason_camp:
		var first := season.next_match_for(team)
		var opener := ""
		if first != null:
			opener = "\n\nWeek 1: %s [color=white]%s[/color]" % ["vs" if first.home == team else "@", UiKit.esc(first.opponent_of(team).name)]
		return {"kicker": "Preseason", "title": "Training Camp", "team": team, "cta_text": "Training Camp", "cta": open_camp,
			"body": "The %d season starts after camp. Set every player's focus ([color=#38bdf8]%d without one[/color]), then start the season.%s" % [
				season.year, season.camp.unplanned(team), opener]}
	var m := season.next_match_for(team)
	if m == null:
		var playoffs := season.phase == Season.PHASE_PLAYOFFS
		return {"kicker": "Playoffs" if playoffs else "Season over", "title": "Eliminated" if playoffs else "Season Over", "team": team,
			"body": "The playoffs continue without you." if playoffs else "Your season is over.",
			"cta_text": "Playoff Picture", "cta": func(): open("Playoff Picture", pages.playoffs)}
	var opp := m.opponent_of(team)
	return {"kicker": season.week_label(season.week), "title": "Bye Week", "team": team, "cta_text": "Next Match Preview",
		"cta": func(): open("Match Preview", func(): return pages.preview(m)),
		"body": "No match this week. Your squad still trains.\n\nUp next: %s  %s %s[color=white]%s[/color]" % [
			season.week_label(m.week), "vs" if m.home == team else "@", UiKit.logo_bb(opp, 26), UiKit.esc(opp.name)]}


func _status_body(team: Team) -> Control:
	var info := _status_info(team)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var logo := UiKit.logo_disc(info["team"], 210)
	row.add_child(logo)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(UiKit.display(String(info["kicker"]).to_upper(), 22, UiKit.ACCENT))
	var title := UiKit.display(String(info["title"]).to_upper(), 60, Color.WHITE, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var body := UiKit.rich(info["body"], 19)
	body.add_theme_color_override("default_color", Color("#c3cad6"))
	col.add_child(body)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	var cta := UiKit.button(info["cta_text"], info["cta"], 18)
	UiKit.style_skewed(cta, Color(0, 0, 0, 0.45))
	cta.custom_minimum_size.y = 44
	cta.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(cta)
	row.add_child(col)
	return row


func _advance_blurb() -> String:
	if season.phase == Season.PHASE_OFFSEASON:
		match season.offseason_stage:
			Season.OFF_RESIGN:
				return "Close the re-signing window. Unsigned expiring players hit free agency."
			Season.OFF_FREE_AGENCY:
				return "Players answer this round of offers. Best offer (money, team, playing time) wins." + (
					"\nThe draft follows." if season.fa_day >= Season.FA_DAYS else "")
			Season.OFF_DRAFT:
				return "Make your picks in the Draft Room." if not season.draft.is_complete() else "Undrafted prospects hit the market. Then a week to review your roster."
			Season.OFF_REVIEW:
				var err := season.user_cap_error()
				if err != "":
					return "[color=#ef4444]%s[/color]" % err
				return "Pending offers are answered, then training camp opens."
		if not _camp_pending().is_empty():
			return "Close camp ([color=#f59e0b]%d thing%s left[/color]) and start the %d season." % [_camp_pending().size(), "" if _camp_pending().size() == 1 else "s", season.year + 1]
		var n := season.user_team().roster.size()
		var note := "" if n == Team.ROSTER_SIZE else "  [color=#f59e0b]You have %d: get to %d before Week 1.[/color]" % [n, Team.ROSTER_SIZE]
		return "Roll over to the %d season. Week 1 needs exactly %d players.%s" % [season.year + 1, Team.ROSTER_SIZE, note]
	if season.preseason_camp:
		if not _camp_pending().is_empty():
			return "Close camp ([color=#f59e0b]%d thing%s left[/color]) and go to Week 1." % [_camp_pending().size(), "" if _camp_pending().size() == 1 else "s"]
		return "Close camp and go to Week 1."
	var err := season.user_roster_error()
	if err != "":
		return "[color=#ef4444]%s[/color]" % err
	return "Train, play every match this week and award XP.\n\n[color=white]Space / Y[/color]"


## The user's division (or the whole league when there are no divisions).
func _mini_standings() -> String:
	var lines: Array[String] = []
	var rows: Array = season.standings()
	if season.has_divisions():
		var div := season.division_of(season.user_team())
		lines.append("[color=#8b97ab]%s DIVISION[/color]" % div.to_upper())
		rows = season.division_standings(div)
	for i in rows.size():
		var row: StandingRow = rows[i]
		var c := "white" if row.team.user_controlled else "#8b97ab"
		lines.append("[color=%s]%d. %s%s  %d-%d[/color]" % [c, i + 1, UiKit.logo_bb(row.team, 18), row.team.abbrev, row.wins, row.losses])
	return "[font_size=15]%s[/font_size]" % "\n".join(lines)


func _playoff_blurb() -> String:
	if season.phase == Season.PHASE_REGULAR:
		var field := season.playoff_field()
		var last: Team = field[-1]
		var user := season.user_team()
		var mine := field.find(user)
		return "%d teams make the playoffs.\nYou: %s\nLast seed in: %s (%s)" % [season.playoff_teams,
			("[color=#22c55e]seed %d[/color]" % (mine + 1)) if mine >= 0 else "[color=#ef4444]outside[/color]", last.abbrev, season.record_text(last)]
	if season.champion:
		return "Champion: [color=white]%s[/color]" % UiKit.esc(season.champion.name)
	return "Playoffs underway: %s" % season.week_label(season.week)


func _last_week_with_results() -> int:
	var w := 1
	for i in range(1, season.total_weeks() + 1):
		for m in season.matches_for_week(i):
			if m.is_played():
				w = i
	return w
