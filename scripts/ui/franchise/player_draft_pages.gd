class_name PlayerDraftPages
extends RefCounted
## Player mode phase 3 (#101): the draft screens. `report` is the scouting report and projected pick, `night` is the
## live pick-by-pick reveal, `offers` is where an undrafted player picks a Green Team deal, `landing` is where the
## career begins. The rules live in PlayerDraft.

static func _frame(title: String, subtitle: String) -> Array:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 40, 28))
	root.add_child(FrontEnd.title_block("NEW CAREER  ·  STEP 4 OF 4", title))
	return [shell, root]


static func _who(season: Season) -> String:
	var s := season.player
	return "%s \"%s\" %s  -  %s %s" % [s.first_name, s.callsign, s.last_name,
		Archetypes.find(season.player_archetype)["name"], Scheme.ROLE_NAMES[Archetypes.role_of(season.player_archetype)]]


# --- scouting report ----------------------------------------------------------------------

static func report(season: Season, on_enter: Callable) -> Control:
	var r := PlayerDraft.report(season)
	var f := _frame("DRAFT REPORT", "")
	var root: VBoxContainer = f[1]
	root.name = "DraftReport"
	root.add_child(UiKit.display(_who(season), 22, FrontEnd.CAREER))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	var left := FrontEnd.glass(22)
	left.custom_minimum_size.x = 520
	cols.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 12)
	left.add_child(lv)
	lv.add_child(UiKit.display("PROJECTED", 22, FrontEnd.CAREER, true))
	lv.add_child(UiKit.display(String(r["round_text"]).to_upper(), 72, Color.WHITE, true))
	if r["likely_undrafted"]:
		lv.add_child(UiKit.label("Scouts expect you to go undrafted.", 18, UiKit.BAD))
	else:
		lv.add_child(UiKit.label("Most likely pick %d  (range %d - %d of %d)" % [r["rank"], r["lo"], mini(int(r["hi"]), int(r["picks"])), r["picks"]], 24, UiKit.TEXT))
	lv.add_child(UiKit.label("Class rank: %d of %d     Area scout grade: %s" % [r["rank"], r["class_size"], r["area_grade"]], 16, UiKit.MUTED))
	if r["mock_team"] != null:
		lv.add_child(UiKit.label("Mock draft: pick %d to the %s" % [r["mock_pick"], r["mock_team"].name], 16, UiKit.GOLD))
	else:
		lv.add_child(UiKit.label("Mock draft: no team takes you.", 16, UiKit.GOLD))
	var pad := Control.new()
	pad.custom_minimum_size.y = 10
	lv.add_child(pad)
	var ovr: Vector2i = season.player_combine.ovr_range()
	lv.add_child(UiKit.label("Your combine range: OVR %d - %d" % [ovr.x, ovr.y], 16, UiKit.TEXT))

	var right := FrontEnd.glass(22)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 18)
	right.add_child(rv)
	rv.add_child(UiKit.display("HOW SCOUTS RATE YOU", 22, FrontEnd.CAREER, true))
	for g in Stats.UPGRADABLE_GROUPS:
		if not r["windows"].has(g):
			continue
		var row := HBoxContainer.new()
		var gl := UiKit.label(String(Stats.GROUP_LABELS[g]), 22, UiKit.GOLD)
		gl.custom_minimum_size.x = 170
		row.add_child(gl)
		row.add_child(UiKit.label(Draft.window_text(g, r["windows"][g]), 22, UiKit.TEXT))
		rv.add_child(row)

	var go := UiKit.primary_button("Enter the draft", on_enter, 24)
	go.custom_minimum_size = Vector2(320, 56)
	go.size_flags_horizontal = Control.SIZE_SHRINK_END
	root.add_child(go)
	return f[0]


# --- draft night -----------------------------------------------------------------------------

## The animated playback of `res` (PlayerDraft.run's result). See DraftNightStage.
static func night(season: Season, res: Dictionary, on_done: Callable) -> Control:
	return DraftNightStage.make(season, res, on_done)

# --- undrafted offers ------------------------------------------------------------------------

static func offers(season: Season, on_signed: Callable) -> Control:
	var f := _frame("UNDRAFTED", "")
	var root: VBoxContainer = f[1]
	root.name = "DraftOffers"
	root.add_child(UiKit.display(_who(season), 22, FrontEnd.CAREER))
	var salary := Contracts.green_salary_for(season.player)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	root.add_child(row)
	for t in PlayerDraft.undrafted_offers(season):
		var card := FrontEnd.glass(20)
		card.custom_minimum_size = Vector2(320, 240)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		card.add_child(v)
		v.add_child(UiKit.team_logo(t, 64))
		v.add_child(UiKit.display(t.name.to_upper(), 24, Color.WHITE, true))
		v.add_child(UiKit.label("Team OVR %d" % t.team_ovr(), 15, UiKit.MUTED))
		v.add_child(UiKit.label("Green Team deal: %s" % Contracts.money(salary), 15, UiKit.TEXT))
		v.add_child(UiKit.action_button("Sign with them", func():
			var err := PlayerDraft.sign_undrafted(season, t)
			if err == "":
				on_signed.call(), 18))
		row.add_child(card)
	return f[0]


# --- contract (landing) -----------------------------------------------------------------

## Rookie deal + player card after the draft (or after signing as a free agent). The Green Team deal is what
## Contracts/GreenTeam already do: up to GreenTeam.MAX_SEASONS seasons at the slot salary, no option.
static func landing(season: Season, on_continue: Callable) -> Control:
	var team := season.player_team
	var root := VBoxContainer.new()
	root.name = "DraftLanding"
	root.add_theme_constant_override("separation", 14)
	var shell := FrontEnd.backdrop_wrap(FrontEnd.margin(root, 40, 28))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	root.add_child(top)
	top.add_child(UiKit.team_logo(team, 72))
	top.add_child(FrontEnd.title_block("WELCOME TO THE %s" % team.name.to_upper(), "YOUR ROOKIE DEAL", UiKit.accent_of(team), 44))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)
	cols.add_child(_card_panel(season))
	cols.add_child(_contract_panel(season))
	cols.add_child(_start_panel(season))
	var go := UiKit.primary_button("Sign and report to camp", on_continue, 22)
	go.custom_minimum_size = Vector2(360, 54)
	root.add_child(UiKit.nav_footer(go))
	return shell


static func _card_panel(season: Season) -> Control:
	var s := season.player
	var team := season.player_team
	var l := FrontEnd.glass(20)
	l.custom_minimum_size.x = 420
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	l.add_child(lv)
	var pc := CenterContainer.new()
	lv.add_child(pc)
	pc.add_child(Portrait.new(s, 200, UiKit.GOLD, team))
	var nm := UiKit.display("%s \"%s\" %s" % [s.first_name, s.callsign, s.last_name], 28, Color.WHITE, true)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(nm)
	var arch := season.player_archetype
	lv.add_child(UiKit.label("%s  ·  %s  ·  Age %d" % [Archetypes.find(arch)["name"], Scheme.ROLE_NAMES[Archetypes.role_of(arch)], s.age], 17, UiKit.MUTED))
	var how := "Signed as an undrafted free agent"
	if season.player_pick > 0:
		var per := maxi(1, season.player_draft.order.size() / Draft.ROUNDS) if season.player_draft != null else Season.TEAM_COUNT
		how = "Drafted %s overall  ·  Round %d" % [UiKit.ordinal(season.player_pick), (season.player_pick - 1) / per + 1]
	lv.add_child(UiKit.label(how, 17, UiKit.GOOD))
	var story := s.backstory if s.backstory != &"" else Backstory.DEFAULT
	lv.add_child(UiKit.label("Dev  %s  (%s)" % [Soldier.dev_stars(s.dev), Backstory.story_name(story)], 17, UiKit.GOLD))
	lv.add_child(UiKit.label("OVR %d" % s.best_ovr(), 22, UiKit.ovr_color(s.best_ovr())))
	return l


static func _contract_panel(season: Season) -> Control:
	var s := season.player
	var mid := FrontEnd.glass(20)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mv := VBoxContainer.new()
	mv.name = "Contract"
	mv.add_theme_constant_override("separation", 10)
	mid.add_child(mv)
	mv.add_child(UiKit.display("CONTRACT", 22, FrontEnd.CAREER, true))
	var rows := [["Team", season.player_team.name], ["Length", "%d seasons (Green Team rookie deal)" % GreenTeam.MAX_SEASONS],
		["Salary", "%s / season" % Contracts.money(s.contract.salary)], ["Option", "None"],
		["Role", "Green Team: earn your call-up to the main roster"]]
	for row in rows:
		var h := HBoxContainer.new()
		var k := UiKit.label(row[0], 17, UiKit.MUTED)
		k.custom_minimum_size.x = 150
		h.add_child(k)
		h.add_child(UiKit.label(row[1], 17, UiKit.TEXT))
		mv.add_child(h)
	mv.add_child(UiKit.display("STARTING RATINGS", 22, FrontEnd.CAREER, true))
	for g in PlayerCreate.STAT_GROUPS:
		var row2 := HBoxContainer.new()
		var gl := UiKit.label(String(Stats.GROUP_LABELS[g]), 15, UiKit.MUTED)
		gl.custom_minimum_size.x = 120
		row2.add_child(gl)
		for stat in Stats.GROUPS[g]:
			var v2 := s.get_stat(stat)
			var cell := UiKit.label("%s %d" % [Stats.ABBREV[stat], v2], 16, UiKit.ovr_color(v2))
			cell.custom_minimum_size.x = 92
			row2.add_child(cell)
		mv.add_child(row2)
	return mid


static func _start_panel(season: Season) -> Control:
	var s := season.player
	var story := s.backstory if s.backstory != &"" else Backstory.DEFAULT
	var r := FrontEnd.glass(20)
	r.custom_minimum_size.x = 400
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	r.add_child(rv)
	rv.add_child(UiKit.display("YOUR START", 22, FrontEnd.CAREER, true))
	rv.add_child(UiKit.display(Backstory.story_name(story).to_upper(), 30, Color.WHITE, true))
	if season.player_prospect != null:
		var line := UiKit.label(PlayerDraft.story(season), 16, UiKit.TEXT)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rv.add_child(line)
	for fx in Backstory.effects(story):
		var ll := UiKit.label("• " + String(fx[0]), 16, UiKit.GOOD if int(fx[1]) > 0 else (UiKit.BAD if int(fx[1]) < 0 else UiKit.TEXT))
		ll.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rv.add_child(ll)
	return r
