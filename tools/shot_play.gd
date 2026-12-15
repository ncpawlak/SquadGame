## Career PLAY screenshots: a career on a starter (or a bench player with "bench"), the Settings tab with the look rows,
## then hub.play_match piloting him in the 3D viewer and the Esc menu with its controls.
##   godot --path . --windowed --script res://tools/shot_play.gd -- [out dir] [WxH] [bench]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/career_play"
var hub


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	out = args[0] if args.size() > 0 else out
	var wh: PackedStringArray = str(args[1] if args.size() > 1 else "1600x900").split("x")
	var bench: bool = args.size() > 2 and args[2] == "bench"
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	var s: Season = hub.season
	var ut := s.user_team()
	var me: Soldier = ut.starters()[0]
	if bench:
		for so in ut.roster:
			if not (so in ut.starters()) and not so.is_injured():
				me = so
				break
	s.player_team = ut
	s.player = me
	s.player_mode = true
	s.settings.viewer_intro = false   # straight to the coach card / the match
	hub.select_tab(hub.Tab.SETTINGS)
	for i in 20: await process_frame
	await _save("settings")
	hub.go_home()
	for i in 5: await process_frame
	s.prepare_week()
	var m: ScheduledMatch = hub.user_match_this_week()
	print("block: ", hub.play_block_reason(m))
	hub.play_match(m)
	var v: MatchViewer3D = hub.viewer
	print("PLAY as ", me.tag(), " bench=", bench, " piloted=", v._pilot != null)
	for i in (900 if bench else 300): await process_frame
	await _save("bench" if bench else "play")
	if not bench and v._pilot != null:
		(v._pilot as PilotMode).open_menu()
		for i in 10: await process_frame
		await _save("menu")
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)
