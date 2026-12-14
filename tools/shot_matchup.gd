extends SceneTree
## Screenshots of the Matchup screen (outfit picks, clash chip, dropdown open):
##   godot --path . --windowed --script res://tools/shot_matchup.gd -- <out_dir>
var out := ""


func _init() -> void:
	out = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://shots"
	DirAccess.make_dir_recursive_absolute(out)
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 30: await process_frame
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	for i in 30: await process_frame
	var season := Season.new_franchise(777, 3)
	season.sim_week()
	app.season = season
	app.show_hub()
	for i in 40: await process_frame
	var hub = app.screen
	var m: ScheduledMatch = hub.user_match_this_week()
	while m == null:
		season.sim_week()
		m = hub.user_match_this_week()
	season.prepare_week()
	var B := TeamKit.Style
	var shots := [
		["matchup_1_auto", {}, ""],
		["matchup_2_black_vs_white", {m.away.abbrev: B.BLACK, m.home.abbrev: B.WHITE}, ""],
		["matchup_3_dropdown_open", {}, "HomeOutfit"],
		["matchup_4_clash", {m.away.abbrev: B.BLACK, m.home.abbrev: B.BLACK}, ""],
	]
	for s in shots:
		hub.outfit_picks = s[1].duplicate()
		hub.page_stack.clear()
		hub.refresh()
		hub.open("Matchup", func(): return hub.pages.matchup(m), true)
		for i in 80: await process_frame
		if s[2] != "":
			var ob: OptionButton = hub.find_children(s[2], "OptionButton", true, false)[0]
			ob.show_popup()
			for i in 10: await process_frame
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, s[0]])
		print("saved ", s[0])
		if s[2] != "":
			hub.find_children(s[2], "OptionButton", true, false)[0].get_popup().hide()
	quit(0)
