## Plays a career match on the old real-time first-person engine (FpsMatchRunner; career PLAY now pilots the 3D viewer, see
## tools/shot_pilot.gd) and saves screenshots: the intro flyover, first person on the
## franchise Arena3D with the broadcast scorebug / feed, a rainy field, and the victory screen after SIM THE REST.
##   godot --path . --windowed --script res://tools/shot_fps_match.gd -- <out dir> [WxH] [low]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/fps_match"


func _init() -> void:
	_main.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	var wh := (args[1] if args.size() > 1 else "1600x900").split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	var hub = app.screen
	for i in 20: await process_frame
	var s: Season = hub.season
	s.prepare_week()
	var m: ScheduledMatch = hub.user_match_this_week()
	var ut := s.user_team()
	s.player_team = ut
	s.player = ut.starters()[0]
	s.player_mode = true
	var opts := {"arena3d": true, "quality": Arena3D.default_quality, "season": s, "intro": true, "victory": true}
	if args.size() > 2 and args[2] == "low":
		opts.quality = Arena3D.Quality.LOW
	hub.visible = false
	var r: FpsMatchRunner = FpsMatchRunner.launch(hub, m, func(_r: MatchResult): pass, s.player, opts)
	for i in 20: await process_frame
	await _shot("1_intro_flyover")
	for i in 240: await process_frame
	await _shot("2_intro_card")
	r.intro.finished.emit()
	for i in 90: await process_frame
	await _shot("3_first_person")
	for i in 600: await process_frame
	await _shot("4_first_person_later")
	r.sim_rest()
	for i in 200: await process_frame
	await _shot("5_victory_final")
	r.victory.seek(15.0)
	for i in 120: await process_frame
	await _shot("6_victory_leaders")
	quit(0)
