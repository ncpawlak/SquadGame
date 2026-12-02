## Stamina UI screenshots through the real game path (franchise -> hub.watch_match, stamina v2 on): HUD stamina bars, the sub
## screen (start, a starter picked, after a swap), the actors after the break, the leaders slide with the top five of each
## team, and the post-game list on the home screen.
##   godot --path . --windowed --script res://tools/shot_stamina_ui.gd -- shots/stamina-ui [WxH]
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/stamina-ui"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var wh := (args[1] if args.size() > 1 else "1600x900").split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	MatchEngine.stamina_v2 = true
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	await _run()
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


## 3x crop around one soldier's nameplate.
func _save_crop(name: String, a: Node3D) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var ndc: Vector3 = viewer.cam.to_ndc(a.global_position + Vector3(0, 2.4, 0))
	var c := Vector2((ndc.x * 0.5 + 0.5) * img.get_width(), (0.5 - ndc.y * 0.5) * img.get_height())
	var r := Rect2i(Vector2i(c) - Vector2i(200, 90), Vector2i(400, 180)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var crop := img.get_region(r)
	crop.resize(crop.get_width() * 3, crop.get_height() * 3, Image.INTERPOLATE_LANCZOS)
	crop.save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func _wait(cond: Callable, max_frames := 20000) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		if viewer.subs == null and viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		await process_frame
	return false


func _run() -> void:
	var m: ScheduledMatch = hub.season.next_match_for(hub.season.user_team())
	for s in range(1, 3000):
		m.match_seed = s
		if MatchEngine.simulate(m.home, m.away, s, m.field(), m.weather(), Market.crowd_edge(m.home)).games.size() == 3:
			break
	hub.season.settings.viewer_3d = true
	hub.season.settings.viewer_low_quality = false
	hub.season.settings.viewer_intro = false
	hub.season.settings.viewer_replay = false
	hub.watch_match(m)
	await process_frame
	viewer = hub.viewer
	viewer.set_speed(5.0)
	var ui: int = viewer.teams.find(hub.season.user_team())
	# HUD bars: late in game 1, after the stamina has been spent.
	await _wait(func(): return viewer.engine.clock_s() > 170.0 or viewer._hold)
	for i in 10: await process_frame
	await _save("1_hud_bars")
	var tired: SoldierActor = viewer.actors[viewer.engine.squads[ui][0].soldier.id]
	var worst := -1.0
	for c: MatchEngine.Combatant in viewer.engine.squads[ui]:
		if c.fatigue > worst:
			worst = c.fatigue
			tired = viewer.actors[c.soldier.id]
	await _save_crop("1b_nameplate_crop", tired)
	# The break: card, then the sub screen.
	await _wait(func(): return viewer.subs != null)
	for i in 8: await process_frame
	var sc: SubScreen = viewer.subs
	await _save("2_sub_screen")
	var info := sc.info
	var floor_rows: Array = info["floor"].duplicate()
	floor_rows.sort_custom(func(a, b): return a["stamina"] < b["stamina"])
	var bench_rows: Array = info["bench"].duplicate()
	bench_rows.sort_custom(func(a, b): return a["stamina"] > b["stamina"])
	sc.pick_starter(floor_rows[0]["slot"])
	for i in 6: await process_frame
	await _save("3_sub_screen_starter_picked")
	sc.pick_bench(bench_rows[0]["soldier"])
	sc.pick_starter(floor_rows[1]["slot"])
	sc.pick_bench(bench_rows[1]["soldier"])
	sc.pick_starter(floor_rows[2]["slot"])
	for i in 6: await process_frame
	await _save("4_sub_screen_after_swaps")
	sc.confirm()
	# Game 2 with the new lineup.
	for i in 5: await process_frame
	await _wait(func(): return viewer.engine.game_number() >= 2 and viewer.engine.clock_s() > 25.0)
	await _save("5_hud_after_break")
	# Through to the end (the second break, if any, takes the rule's picks).
	var guard := 0
	while viewer.victory == null and guard < 60000:
		guard += 1
		if viewer.subs != null:
			viewer.subs.use_auto()
			viewer.subs.confirm()
		elif viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		await process_frame
	var v: BroadcastVictory = viewer.victory
	v.seek(BroadcastVictory.BEAT_AT[3] + 3.0)
	for i in 30: await process_frame
	await _save("6_leaders_top5")
	var r: MatchResult = viewer.engine.result()
	print("subs: ", r.subs.size(), "  used: ", r.players_used(0).size(), " / ", r.players_used(1).size())
	# Home screen: the post-game list.
	var done := {"n": 0}
	viewer.finished.connect(func(_r): done["n"] += 1)
	viewer.continue_from_card()
	for i in 20: await process_frame
	var guard2 := 0
	while (hub.simming or hub.viewer != null) and guard2 < 6000:
		guard2 += 1
		await process_frame
	for i in 30: await process_frame
	hub.open("Recap", func(): return hub.pages.recap(m))
	for i in 40: await process_frame
	await _save("7_postgame_list")
