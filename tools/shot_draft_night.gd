## Draft Night screenshots: frames through the first picks, then Skip and the player's own pick settling.
##   godot --path . --windowed --script res://tools/shot_draft_night.gd -- shots/draft [prefix] [combine score 0-1] [WxH]
## Needs a real window (not --headless).
extends SceneTree

const TIMES := [0.3, 1.0, 2.6, 3.25, 4.0, 4.65, 5.4, 6.2, 8.0, 25.0, 27.5, 31.0]
const MINE_TIMES := [0.15, 0.6, 1.5, 2.5, 3.6, 5.0]

var out := "shots/draft"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	var prefix: String = args[1] if args.size() > 1 else "draft"
	DirAccess.make_dir_recursive_absolute(out)
	var score := float(args[2]) if args.size() > 2 else 0.8
	var wh := (args[3] if args.size() > 3 else "1600x900").split("x")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.season = _season(2024, score)
	app.show_draft_report()
	for i in 5: await process_frame
	var t0 := Time.get_ticks_msec()
	app.show_draft_night()
	var stage: DraftNightStage = app.find_child("DraftNight", true, false)
	for t in TIMES:
		while Time.get_ticks_msec() - t0 < int(t * 1000.0):
			await process_frame
		await _save("%s_%04.1fs" % [prefix, t])
	stage._finish()
	t0 = Time.get_ticks_msec()
	for t in MINE_TIMES:
		while Time.get_ticks_msec() - t0 < int(t * 1000.0):
			await process_frame
		await _save("%s_mine_%03.1fs" % [prefix, t])
	quit(0)


func _season(seed_value: int, score: float) -> Season:
	var season := Season.new_franchise(seed_value)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.player_archetype = &"sniper"
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[0], 1, &"sniper")
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(&"sniper")
	for g in Combine.DRILL_ORDER:
		var scores := {}
		for t in Combine.drill_tasks(g):
			scores[t["stat"]] = score
		season.player_combine.record_try(g, scores)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	return season


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)
