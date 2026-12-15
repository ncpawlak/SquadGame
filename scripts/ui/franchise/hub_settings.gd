class_name HubSettings
extends RefCounted
## HubSettings: functions split out of hub.gd unchanged (see that file). `hub` is the original object.

var hub: FranchiseHub

## The Club tab is a custom layout (see _tab_view): the club's money, its market and buzz and its
## facilities, then the spending screens that are still to come. No tile sections.
func _club_sections() -> Array:
	return []


func _club_view(v: VBoxContainer) -> void:
	var team := hub.season.user_team()
	var rv := hub.season.revenue
	var l := rv.ledger_of(hub.season.year, team)
	var table := rv.table(hub.season)
	var rank := 0
	for i in table.size():
		if table[i]["team"] == team:
			rank = i + 1
	var fin := hub._stat_card("Finances", Contracts.money(roundi(float(l.get("revenue", 0.0)))), "REVENUE %d" % hub.season.year,
		"Net [color=white]%s[/color]  ·  Fund [color=white]%s[/color]
#%d of %d in the league" % [
			Contracts.money(roundi(float(l.get("net", 0.0)))), Contracts.money(roundi(rv.cash_of(team))), rank, table.size()],
		UiKit.TRIM, func(): hub.open("Finances", hub.club.finances))
	var trend := Market.trend(team)
	var mb := hub._stat_card("Market & Buzz", Market.band_name(team.buzz).to_upper(), "BUZZ %d" % roundi(team.buzz),
		"[color=white]%s[/color] (%d)  ·  resting %d
%s" % [Market.market_name(team), team.market_rating, roundi(Market.baseline(team)),
			"Rising" if trend == &"up" else ("Cooling" if trend == &"down" else "Holding steady")],
		UiKit.TRIM, func(): hub.open("Market & Buzz", hub.club.market_buzz))
	v.add_child(UiKit.heading("CLUB", 22))
	var total := 0
	for id in Facilities.IDS:
		total += Facilities.level(team, id)
	var offseason := hub.season.phase == Season.PHASE_OFFSEASON
	var fac := hub._stat_card("Facilities", "%d / %d" % [total, Facilities.IDS.size() * Facilities.MAX_LEVEL], "LEVELS",
		"Upkeep [color=white]%s[/color] a year
%s" % [Contracts.money(Facilities.upkeep_due(hub.season, team)),
			("%d upgrade%s left this offseason" % [hub.season.facilities.upgrades_left(hub.season, team), "" if hub.season.facilities.upgrades_left(hub.season, team) == 1 else "s"]) if offseason else "Upgrades open in the offseason"],
		UiKit.TRIM, func(): hub.open("Facilities", hub.club.facilities))
	v.add_child(hub._card_row("ClubCards", [fin, mb, fac], 4))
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
		var b := UiKit.button(title, func(): hub.coming_soon(title, bullets), 14)
		UiKit.style_skewed(b, Color(UiKit.PANEL, 0.6))
		h.add_child(b)
	return h


## The Settings tab is a custom layout (see _tab_view): two rows of cards. No tile sections.
func _settings_sections() -> Array:
	return []


func _settings_view(v: VBoxContainer) -> void:
	var offseason := hub.season.phase == Season.PHASE_OFFSEASON
	var career := hub.season.player_mode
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
	var first: MenuText = add.call("Sim Options", "OFF" if offseason else "W%d" % hub.season.week,
		"Sim a week, to the playoffs, or the whole season.", func(): hub.open("Sim Options", hub.pages.sim_options))
	add.call("Save " + noun, "%d/%d" % [used, SaveSystem.SLOTS],
		("Autosave: %s %s. The autosave updates every week." % [auto.get("year", ""), auto.get("week", "")]) if not auto.is_empty() else "Write your game to a slot. The autosave updates every week.",
		func(): hub.open("Save " + noun, func(): return hub.pages.save_load(true)))
	add.call("Load " + noun, str(used + (0 if auto.is_empty() else 1)),
		("Latest: %s, %s %s." % [str(latest.get("label", "")) if str(latest.get("label", "")) != "" else "Slot %d" % int(latest.get("slot", 0)), latest.get("abbrev", ""), latest.get("week", "")]) if not latest.is_empty() else "No saves yet.",
		func(): hub.open("Load " + noun, func(): return hub.pages.save_load(false)))
	if not career:
		add.call("Trade Difficulty", String(Trades.DIFFICULTY_NAMES[Trades.difficulty()]).to_upper(),
			"How hard the AI bargains. Easy: it can be fleeced. Normal: fair swaps. Hard: it wants an edge. Press to switch.",
			func():
				hub.season.settings.trade_difficulty = (Trades.difficulty() + 1) % Trades.DIFFICULTY_NAMES.size()
				hub.season.settings.apply()
				hub.refresh())
	add.call("Animations", "REDUCED" if Fx.is_reduced() else "ON",
		"Reduced skips menu motion and count-ups. Press to switch.",
		func():
			hub.season.settings.reduce_animations = not Fx.is_reduced()
			hub.season.settings.apply()
			hub.refresh())
	add.call("Match Intro", "ON" if hub.season.settings.viewer_intro else "OFF",
		"The broadcast intro before a watched 3D match: teams, starting fives, stakes and storylines. Space skips it.",
		func():
			hub.season.settings.viewer_intro = not hub.season.settings.viewer_intro
			hub.refresh())
	add.call("Sim Recap", "ON" if hub.season.settings.viewer_recap else "OFF",
		"When you sim your match instead of watching it, show the broadcast recap first: final score, player of the match and the leaders. Space or a click skips it. Multi-week sims never show it.",
		func():
			hub.season.settings.viewer_recap = not hub.season.settings.viewer_recap
			hub.refresh())
	add.call("Stamina", "ON" if hub.season.settings.stamina_on else "OFF",
		"Off: nobody ever tires, in a match or over the season, so there are no stamina penalties, injury-risk bumps or automatic substitutions. Turn it back on and stamina starts to wear down again from the next week you sim.",
		func():
			hub.season.settings.stamina_on = not hub.season.settings.stamina_on
			hub.season.apply_stamina_setting()
			hub.refresh())
	add.call("Subs in Simmed Weeks", "HOLD LINEUP" if hub.season.settings.sim_subs_hold else "AUTO",
		"When you sim a week instead of watching, tired starters are swapped for rested bench players between games (Auto), or your starting five plays every game (Hold lineup). AI teams always use Auto.",
		func():
			hub.season.settings.sim_subs_hold = not hub.season.settings.sim_subs_hold
			hub.refresh())
	add.call("Round Replay", "ON" if hub.season.settings.viewer_replay else "OFF",
		"After each game and sudden-death round, the best play is shown again with slow motion before the result. Space or a click skips it.",
		func():
			hub.season.settings.viewer_replay = not hub.season.settings.viewer_replay
			hub.refresh())
	add.call("3D Viewer Quality", "AUTO" if hub.season.settings.viewer_auto_quality else ("LOW" if hub.season.settings.viewer_low_quality else "HIGH"),
		"Auto starts on High and drops to Low by itself if the match cannot hold about 60 fps. High keeps shadows, crowd and full weather. Low turns off shadows and the crowd and thins the weather. Press to cycle. Q while watching switches High / Low by hand.",
		func():
			var st := hub.season.settings
			if st.viewer_auto_quality:
				st.viewer_auto_quality = false
				st.viewer_low_quality = false
			elif not st.viewer_low_quality:
				st.viewer_low_quality = true
			else:
				st.viewer_auto_quality = true
				st.viewer_low_quality = false
			hub.refresh())
	add.call("Uniform Style", "CAMO" if hub.season.settings.viewer_camo else "SOLID",
		"Solid team kits (the default) or a digital camouflage in the team's colours on the jacket and trousers. Also toggled with U while watching.",
		func():
			hub.season.settings.viewer_camo = not hub.season.settings.viewer_camo
			if hub.viewer is MatchViewer3D:
				(hub.viewer as MatchViewer3D).set_camo(hub.season.settings.viewer_camo)   # applied live
			hub.refresh())
	if career:
		_look_rows(add)
	add.call("Debug Sim Tools", "", "Single matches, batch sims and a raw ratings sandbox.", hub.app.open_debug)
	add.call("Main Menu", "", "Back to the title screen. Your %s stays loaded." % noun.to_lower(), hub.app.show_title)
	first.focus_entered.emit()


## Career only: how PLAY feels (PilotInput), keyboard / mouse and gamepad.
func _look_rows(add: Callable) -> void:
	var st: FranchiseSettings = hub.season.settings
	add.call("Mouse Sensitivity", "%.2fx" % st.look_sensitivity,
		"How fast the mouse turns your soldier when you PLAY a match. Press to cycle 0.5x to 2x.",
		func():
			st.look_sensitivity = PilotInput.next_sens(st.look_sensitivity)
			hub.refresh())
	add.call("Gamepad Sensitivity", "%.2fx" % st.pad_sensitivity,
		"How fast the right stick turns your soldier when you PLAY with a controller. Press to cycle 0.5x to 2x.",
		func():
			st.pad_sensitivity = PilotInput.next_sens(st.pad_sensitivity)
			hub.refresh())
	add.call("Invert Look", "ON" if st.invert_look else "OFF",
		"On: pushing the mouse or the right stick up looks down. Press to switch.",
		func():
			st.invert_look = not st.invert_look
			hub.refresh())
	add.call("Aim Assist", "ON" if st.aim_assist else "OFF",
		"Controller only: the right stick slows down while your crosshair is over an enemy, so it is easier to stay on him. It never moves your aim for you. Press to switch.",
		func():
			st.aim_assist = not st.aim_assist
			hub.refresh())
