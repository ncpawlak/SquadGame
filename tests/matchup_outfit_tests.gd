extends SceneTree
## Matchup outfit picks: TeamKit styles (primary / secondary / black / white), AUTO unchanged, the clash rule, the Matchup page
## (two OUTFIT dropdowns, re-tint, clash chip, Play / Watch / Sim), the picks worn only by the watched match and cleared after,
## the sim untouched, and no breadcrumb in the page header.
## Run: godot --headless --path . --script res://tests/matchup_outfit_tests.gd

var _failures := 0
var _fail_tests := 0
var _passes := 0
var _current := ""
var _app: Node = null
var _hub: Node = null


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
	_run()


func _run() -> void:
	await process_frame
	_app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(_app)
	await process_frame
	_app.show_team_select()
	await process_frame
	_app.start_franchise(4242, 2)
	while not (_app.screen is Control and _app.screen.has_method("advance")):
		await process_frame
	await process_frame
	_hub = _app.screen
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			_current = String(method["name"])
			var before := _failures
			TeamKit.choice = {}
			_hub.outfit_picks = {}
			await call(_current)
			if _failures == before:
				_passes += 1
				print("  PASS  %s" % _current)
			else:
				_fail_tests += 1
				print("  FAIL  %s" % _current)
	print("\n%d passed, %d failed" % [_passes, _fail_tests])
	TeamKit.choice = {}
	Arena3D.release_shared()
	quit(0 if _failures == 0 else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _team(c1: String, c2: String, abbrev: String) -> Team:
	var t := Team.new()
	t.color = Color(c1)
	t.color2 = Color(c2)
	t.abbrev = abbrev
	return t


func _fixture() -> ScheduledMatch:
	_hub.season.prepare_week()
	var m := _hub.user_match_this_week() as ScheduledMatch
	if m == null:
		m = ScheduledMatch.new()
		m.home = _hub.season.league.teams[0]
		m.away = _hub.season.league.teams[1]
		m.match_seed = 77
	return m


func _sig(r: MatchResult) -> String:
	return "%s|%s|%d" % [str(r.score), str(r.games.map(func(g): return g["score"])), r.winner_index]


func test_style_kits() -> void:
	var t := _team("#1669a4", "#f0c419", "AAA")
	var S := TeamKit.Style
	var p := TeamKit.kit_for(t, S.PRIMARY)
	var s := TeamKit.kit_for(t, S.SECONDARY, true)
	var b := TeamKit.kit_for(t, S.BLACK)
	var w := TeamKit.kit_for(t, S.WHITE, true)
	check(p["main"].is_equal_approx(TeamKit.kit(t.color)), "primary wears the primary colour")
	check(s["main"].is_equal_approx(TeamKit.kit(t.color2)), "secondary wears the secondary colour")
	check(b["main"] == TeamKit.BLACK_MAIN and w["main"] == TeamKit.WHITE_MAIN, "black and white mains")
	check(p["base"] == TeamKit.BASE_HOME and s["base"] == TeamKit.BASE_AWAY, "base layer follows the side")
	for k in [p, s, b, w]:
		check(TeamKit.delta_e(k["main"], k["trim"]) >= TeamKit.MIN_TRIM_DELTA_E, "trim stands out on %s" % k["main"])
	# Black takes the team colour that stands out more on black (the yellow), white the one that stands out more on white.
	check(TeamKit.delta_e(b["trim"], TeamKit.kit(t.color2)) < TeamKit.delta_e(b["trim"], TeamKit.kit(t.color)), "black's trim is the brighter team colour")
	check(TeamKit.kit_for(t, S.AUTO, true) == TeamKit.team_kit(t, true), "AUTO alone is the plain team kit")


func test_auto_unchanged_and_picks_honoured() -> void:
	var h := _team("#1669a4", "#f4f4f4", "HHH")
	var a := _team("#d97732", "#1a6fa8", "AWY")
	var auto := TeamKit.auto_outfits(h, a)
	check(TeamKit.outfits(h, a) == auto, "no picks: outfits is the automatic clash rule")
	check(TeamKit.picked_outfits(h, a, {"AWY": TeamKit.Style.AUTO}) == auto, "an AUTO pick is the automatic kit")
	TeamKit.choice = {"AWY": TeamKit.Style.WHITE}
	var o := TeamKit.outfits(h, a)
	check(o[1]["main"] == TeamKit.WHITE_MAIN and o[1]["base"] == TeamKit.BASE_AWAY, "away wears its pick")
	check(o[0] == auto[0], "home without a pick keeps its automatic kit")
	TeamKit.choice = {}


func test_clash_rule() -> void:
	var t := _team("#1669a4", "#f4f4f4", "T1")
	var u := _team("#a41616", "#202020", "T2")
	check(TeamKit.clashes(TeamKit.kit_for(t, TeamKit.Style.BLACK), TeamKit.kit_for(u, TeamKit.Style.BLACK, true)), "black vs black clashes")
	check(not TeamKit.clashes(TeamKit.kit_for(t, TeamKit.Style.BLACK), TeamKit.kit_for(u, TeamKit.Style.WHITE, true)), "black vs white does not")
	var auto := TeamKit.auto_outfits(t, u)
	check(not TeamKit.clashes(auto[0], auto[1]), "the automatic kits pass the clash rule")


func test_matchup_page() -> void:
	var m := _fixture()
	var page: Control = _hub.pages.matchup(m)
	root.add_child(page)
	await process_frame
	var obs := {}
	for ob in page.find_children("*", "OptionButton", true, false):
		obs[ob.name] = ob
	check(obs.has("AwayOutfit") and obs.has("HomeOutfit"), "an OUTFIT dropdown on each team's card")
	for n in obs:
		check(obs[n].item_count == 5 and obs[n].selected == TeamKit.Style.AUTO, "%s: Auto / Primary / Secondary / Black / White, Auto picked" % n)
	var texts := []
	for b in page.find_children("*", "Button", true, false):
		texts.append(b.text)
	check("WATCH" in texts and "SIM" in texts, "Watch and Sim buttons")
	var labels := []
	for l in page.find_children("*", "Label", true, false):
		labels.append(l.text)
	check("MATCH OPTIONS" in labels and not ("@" in labels), "MATCH OPTIONS label, no '@' between the teams")
	for t in [m.away, m.home]:
		for so in t.starters():
			check(page.find_children("Pill_" + so.tag(), "", true, false).size() == 1, "%s shown with callsign + OVR" % so.tag())
	var chip: Control = page.find_children("ClashChip", "", true, false)[0]
	check(not chip.visible, "no clash chip on the automatic kits")
	obs["AwayOutfit"].select(TeamKit.Style.BLACK)
	obs["AwayOutfit"].item_selected.emit(TeamKit.Style.BLACK)
	obs["HomeOutfit"].select(TeamKit.Style.BLACK)
	obs["HomeOutfit"].item_selected.emit(TeamKit.Style.BLACK)
	check(_hub.outfit_picks.get(m.away.abbrev, -1) == TeamKit.Style.BLACK and _hub.outfit_picks.get(m.home.abbrev, -1) == TeamKit.Style.BLACK, "picks are stored on the hub")
	check(chip.visible, "black vs black shows the clash chip")
	var row: Control = page.find_children("AwayRow", "", true, false)[0]
	var stage: LineupStage = row.get_meta(&"stage")
	if not stage.models.is_empty():
		check(stage.models[0]._main_col.is_equal_approx(GltfSoldierModel.mute(TeamKit.BLACK_MAIN, GltfSoldierModel.MUTE_MAIN)), "the away five are re-dressed in black")
	obs["AwayOutfit"].select(TeamKit.Style.AUTO)
	obs["AwayOutfit"].item_selected.emit(TeamKit.Style.AUTO)
	check(not _hub.outfit_picks.has(m.away.abbrev), "Auto clears the team's pick")
	check(TeamKit.choice.is_empty(), "picking on the page does not touch what a match wears yet")
	page.queue_free()
	await process_frame


func test_watched_match_wears_picks_then_clears() -> void:
	var m := _fixture()
	_hub.season.settings.viewer_intro = false
	_hub.season.settings.viewer_replay = false
	_hub.outfit_picks = {m.away.abbrev: TeamKit.Style.WHITE, m.home.abbrev: TeamKit.Style.BLACK}
	_hub.watch_match(m)
	check(_hub.viewer != null, "Watch opens the viewer")
	if _hub.viewer == null:
		return
	check(TeamKit.choice.get(m.away.abbrev, -1) == TeamKit.Style.WHITE, "the picks are handed to the match")
	var kits: Array = _hub.viewer._kits
	check(kits[1]["main"] == TeamKit.WHITE_MAIN and kits[0]["main"] == TeamKit.BLACK_MAIN, "the viewer dresses both teams in their picks")
	var r := MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home))
	_hub._on_viewer_finished(r, m)
	check(TeamKit.choice.is_empty() and _hub.outfit_picks.is_empty(), "the picks are cleared when the match ends")
	var guard := 0
	while _hub.simming and guard < 20000:
		guard += 1
		await process_frame


func test_sim_clears_picks_and_ignores_them() -> void:
	var m := _fixture()
	var want := _sig(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
	TeamKit.choice = {m.away.abbrev: TeamKit.Style.BLACK, m.home.abbrev: TeamKit.Style.BLACK}
	var got := _sig(MatchEngine.simulate(m.home, m.away, m.match_seed, m.field(), m.weather(), Market.crowd_edge(m.home)))
	check(got == want, "outfit picks do not change the simmed result")
	_hub.outfit_picks = TeamKit.choice.duplicate()
	_hub.sim_week()
	check(TeamKit.choice.is_empty() and _hub.outfit_picks.is_empty(), "simming the week drops the picks")
	var guard := 0
	while _hub.simming and guard < 20000:
		guard += 1
		await process_frame


func test_no_breadcrumb() -> void:
	_hub.page_stack.clear()
	_hub.refresh()
	_hub.open("Matchup", func(): return Label.new())
	_hub.open("Inner Page", func(): return Label.new())
	await process_frame
	var crumb := false
	for l in _hub.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and "  /  " in l.text:
			crumb = true
	check(not crumb, "no 'HOME  /  ...' breadcrumb in the page header")
	_hub.page_stack.clear()
	_hub.refresh()
