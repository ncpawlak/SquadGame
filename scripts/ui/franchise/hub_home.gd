class_name HubHome
extends RefCounted
## HubHome: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

func _tab_view(i: int) -> Control:
	# Team / Personnel / League: a fixed layout. The sub-tab pane fills the height and only its body scrolls
	# (inside its frame); the live links sit under it as one compact row of chips.
	var pane_tab := i == hub.Tab.PERSONNEL or i == hub.Tab.LEAGUE or (i == hub.Tab.TEAM and not hub.season.player_mode)
	if pane_tab:
		var pv := VBoxContainer.new()
		pv.add_theme_constant_override("separation", 6)
		pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if hub.return_home:
			pv.add_child(hub._back_home_button())
		var top: Control
		match i:
			hub.Tab.TEAM:
				top = hub._team_top()
			hub.Tab.PERSONNEL:
				top = hub._personnel_top()
			_:
				top = hub._league_top()
		top.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pv.add_child(top)
		return pv
	hub._scroll = hub._make_scroll()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hub._scroll.add_child(v)
	if hub.return_home and i != hub.Tab.HOME:
		v.add_child(hub._back_home_button())
	match i:
		hub.Tab.HOME:
			v.add_child(_home_top())
		hub.Tab.TEAM:
			hub.player_ui.career_tab(v)
		hub.Tab.CLUB:
			hub._club_view(v)
		hub.Tab.SETTINGS:
			hub._settings_view(v)
	if i == hub.Tab.HOME:
		return _home_with_footer(hub._scroll)
	return hub._scroll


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
	if hub.season.user_trained():
		hub.open("Training Results", hub.pages.training_results, true)
	else:
		hub.open("Weekly Training", hub.pages.training)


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
	var off := hub.season.phase == Season.PHASE_OFFSEASON
	if FantasyDraftPages.is_drafting(hub.season):
		# Everything else waits for the draft.
		return [_todo("Fantasy Draft", "[color=#38bdf8]The league draft is on.[/color]
Pick your 15-man roster.", UiKit.INFO, hub.fantasy.open_room, false, true)]
	var roster := hub._roster_status(team)
	if not roster.is_empty():
		out.append(_todo(roster["title"], roster["body"], UiKit.BAD, roster["cb"], false, true))
	if FantasyDraftPages.roster_set_open(hub.season):
		out.append(_todo("Set Roster", "%d / %d roster  -  %d / %d Green Team
Move players for hub.free this week." % [team.roster.size(), Team.ROSTER_SIZE, team.green_team.size(), Team.GREEN_SIZE],
			Color("#22c55e"), hub.fantasy.open_set_roster))
	var green_err := GreenTeam.user_error(team)
	var unhappy: Array = team.green_team.filter(func(x: Soldier): return x.trade_request)
	if green_err != "" or not unhappy.is_empty():
		var body := green_err if green_err != "" else "[color=#f59e0b]%s[/color] want%s a shot. Call %s up, trade %s or risk %s refusing to return." % [
			", ".join(PackedStringArray(unhappy.map(func(x: Soldier): return UiKit.esc(x.short_name())))), "s" if unhappy.size() == 1 else "",
			"him" if unhappy.size() == 1 else "them", "him" if unhappy.size() == 1 else "them", "him" if unhappy.size() == 1 else "them"]
		out.append(_todo("Green Team", body, Color("#22c55e"), func(): hub.open_subtab(hub.Tab.TEAM, "Green Team"), false, green_err != ""))
	if not hub.season.trades.offers.is_empty():
		var n := hub.season.trades.offers.size()
		out.append(_todo("Trade Offers", "[color=#f59e0b]%d team%s[/color] want to deal.\nOffers expire at week's end." % [n, "" if n == 1 else "s"],
			Color("#f97316"), func(): hub.open_subtab(hub.Tab.PERSONNEL, "Trades"), false, true))
	if off:
		var expiring := Contracts.expiring(team)
		if hub.season.can_resign() or hub.season.offseason_stage == Season.OFF_RESIGN:
			out.append(_todo("Re-sign Players", ("[color=#f59e0b]%d expiring[/color]: %s" % [expiring.size(),
				", ".join(PackedStringArray(expiring.map(func(x: Soldier): return x.short_name())))]) if not expiring.is_empty() else "No expiring contracts.",
				Color("#22c55e"), hub.open_resign, expiring.is_empty()))
		if hub.season.offseason_stage == Season.OFF_RESIGN:
			if hub.season.review != null and not hub.season.review.awards.is_empty():
				var mvp: Dictionary = hub.season.review.awards[0]
				out.append(_todo("Season Awards", "%d MVP: [color=white]%s[/color] (%s)" % [hub.season.review.year, UiKit.esc(mvp["soldier"].short_name()), mvp["team"].abbrev],
					Color("#f59e0b"), func(): hub.open("Awards & Development", hub.pages.awards)))
			if not hub.season.storylines.finished_in(hub.season.year).is_empty():
				var tot := hub.season.storylines.season_totals(hub.season.year)
				out.append(_todo("Season in Stories", "[color=white]%d[/color] storyline%s: %d won, %d lost." % [tot["count"], "" if tot["count"] == 1 else "s", tot["won"], tot["lost"]],
					Color("#a855f7"), func(): hub.open("%d in stories" % hub.season.year, func(): return StoryPages.summary_page(hub.season, hub, hub.season.year))))
			var rets := hub.season.retirements_in(hub.season.year)
			out.append(_todo("Retirements", ("[color=white]%d[/color] soldier%s hung it up this year." % [rets.size(), "" if rets.size() == 1 else "s"]) if not rets.is_empty() else "Nobody retired this year.",
				Color("#94a3b8"), hub.open_retirements))
			var hall_class := HallOfFame.class_of(hub.season, hub.season.year)
			out.append(_todo("Hall of Fame", ("Class of %d: [color=white]%s[/color]" % [hub.season.year, ", ".join(PackedStringArray(hall_class.map(func(e): return UiKit.esc(e["soldier"].short_name()))))]) if not hall_class.is_empty() else "No inductees this year.",
				Color("#eab308"), hub.open_hall, hall_class.is_empty()))
		var proposals := hub.season.league.callsign_proposals.size()
		if proposals > 0:
			out.append(_todo("Retired Callsigns", "[color=#f59e0b]%d callsign%s[/color] up for retirement.
Leave it and they are retired when the hub.season starts." % [proposals, "" if proposals == 1 else "s"],
				Color("#eab308"), hub.open_callsign_proposals, false, true))
		if hub.season.offseason_stage == Season.OFF_DRAFT:
			var d := hub.season.draft
			out.append(_todo("Draft Room", "Every pick is in." if d.is_complete() else "[color=#38bdf8]Your picks:[/color] %d left" % d.picks_left_for(team),
				UiKit.INFO, hub._todo_draft_room, d.is_complete()))
		if hub.season.offseason_stage == Season.OFF_REVIEW:
			var space := Contracts.cap_space(team, hub.season.cap_year())
			if space < 0:
				out.append(_todo("Over the Cap", "[color=#ef4444]%s over[/color] the cap.\nRelease or trade players before training camp." % Contracts.money(-space),
					UiKit.BAD, hub._todo_contracts, false, true))
			else:
				out.append(_todo("Roster Review", "%d / %d players  -  cap space %s\nMake your cuts and moves before camp." % [team.roster_count(), Team.ROSTER_SIZE, Contracts.money(space)],
					Color("#f97316"), hub._todo_contracts))
		var ups := hub.season.facilities.upgrades_left(hub.season, team)
		var buyable := Facilities.IDS.filter(func(id): return hub.season.facilities.upgrade_error(hub.season, team, id) == "").size()
		var fac := _todo("Upgrade Facilities", ("[color=#38bdf8]%d of %d upgrades left[/color]\n%d affordable  -  fund %s" % [ups, Facilities.MAX_UPGRADES, buyable,
			Contracts.money(roundi(hub.season.revenue.cash_of(team)))]) if ups > 0 else "No upgrades left this offseason.",
			UiKit.TRIM, func(): hub.open("Facilities", hub.club.facilities), buyable == 0)
		fac.set_meta(&"facilities_todo", true)
		out.append(fac)
		if hub.season.free_agency_open():
			var offers := hub.season.fa.offers_by(team).size()
			out.append(_todo("Free Agency", "%d available  -  [color=#38bdf8]%d pending offer%s[/color]\nCap space %s" % [hub.season.league.free_agents.size(), offers,
				"" if offers == 1 else "s", Contracts.money(Contracts.cap_space(team, hub.season.cap_year()))], Color("#14b8a6"), hub.open_free_agents))
	if hub.season.camp_open():
		var planned := hub.season.camp.is_confirmed(team)
		var scrimmed: bool = not hub.season.camp.scrimmage.is_empty()
		var plan_line := "Camp plan confirmed." if planned else "[color=#38bdf8]%d players without a focus[/color]" % hub.season.camp.unplanned(team)
		var scr_line := "Scrimmage played." if scrimmed else ("Scrimmage not played." if hub.season.scrimmage_block() == "" else "")
		out.append(_todo("Training Camp", plan_line + ("
" + scr_line if scr_line != "" else ""),
			Color("#22c55e"), hub.open_camp, planned and (scrimmed or hub.season.scrimmage_block() != "")))
	if not off and not hub.season.preseason_camp:
		var tired := 0
		var total_fat := 0.0
		for s in team.roster:
			if s.fatigue >= 50.0 and not s.is_injured():
				tired += 1
			total_fat += s.fatigue
		var trained := hub.season.user_trained()
		out.append(_todo("Weekly Training", "%s\nAvg fatigue %d  -  %d tired" % ["Done this week" if trained else (
			"[color=#38bdf8]Ready to train[/color]" if hub.season.can_train_user_team() else "Not available this week"),
			roundi(total_fat / maxi(1, team.roster.size())), tired], Color("#22c55e"), open_weekly_training, trained or not hub.season.can_train_user_team()))
	var sp := 0
	for s in team.roster:
		if Progression.can_level_up(s):
			sp += 1
	if sp > 0:
		out.append(_todo("Upgrade Players", "[color=#38bdf8]%d player%s[/color] can level up" % [sp, "" if sp == 1 else "s"],
			UiKit.INFO, func(): hub.open("Player Progression", hub.pages.progression)))
	var news_tile := hub._news_todo()
	if news_tile != null:
		out.append(news_tile)
	var story_tile := hub._storyline_todo()
	if story_tile != null:
		out.append(story_tile)
	if not off and not hub.season.preseason_camp:
		var pts := hub.season.draft.scout_points
		out.append(_todo("Scout", ("[color=#38bdf8]%d scout points[/color]\n%d of %d prospects scouted" % [pts, hub._scouted_count(), Draft.CLASS_SIZE]) if pts > 0
			else "All points spent.\n%d of %d prospects scouted" % [hub._scouted_count(), Draft.CLASS_SIZE], Color("#06b6d4"), hub.open_scouting, pts <= 0))
	var hurt_starters := team.starters().filter(func(x: Soldier): return x.is_injured())
	var hurt := team.injured()
	out.append(_todo("Adjust Lineup", "%s  -  Team OVR %d%s" % [team.scheme.display_name, team.team_ovr(),
		("\n[color=#ef4444]%d injured starter%s[/color]" % [hurt_starters.size(), "" if hurt_starters.size() == 1 else "s"]) if not hurt_starters.is_empty() else (
			("\n%d injured on the bench" % hurt.size()) if not hurt.is_empty() else "\nLineup is set.")],
		Color("#f97316"), func(): hub.open_subtab(hub.Tab.TEAM, "Lineup"), hurt_starters.is_empty(), not hurt_starters.is_empty()))
	var rank := func(t: Button) -> int:
		return 0 if t.get_meta("todo_urgent") else (2 if t.get_meta("todo_done") else 1)
	var keyed: Array = []
	for i in out.size():
		keyed.append([rank.call(out[i]), i, out[i]])
	keyed.sort()
	return keyed.map(func(k): return k[2])


## Home: three columns. This week's to-dos (stack freely; the page scrolls when they run long),
## the fixed-size week card with its Preview / Sim To / Play actions under it, then the news pane.
func _home_top() -> Control:
	var team := hub.season.user_team()
	var anchor := "%d|%d|%s|%s|%s" % [hub.season.year, hub.season.week, hub.season.phase, hub.season.offseason_stage, hub.season.preseason_camp]
	if anchor != hub._home_anchor:
		hub._home_anchor = anchor
		hub.home_week = 0
	if hub.season.player_mode:
		# Career Home is all about you: no match card or league news, just your dashboard and your own news.
		return hub.player_ui.home_dashboard(hub._card_actions(hub._shown_match(team)))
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
	var card := hub._week_card(team)
	right.add_child(card)
	right.add_child(hub._card_actions(hub._shown_match(team)))
	top.add_child(right)
	var feed := hub._home_feed()
	feed.custom_minimum_size = hub.FEED_SIZE
	feed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top.add_child(feed)
	return top
