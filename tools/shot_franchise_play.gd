## Franchise PLAY screenshots: the matchup with PLAY, CHOOSE YOUR SOLDIER, piloting, the TAKE OVER prompt while he is down,
## the GM's subs at a break, then KEEP OR SWITCH ("out": PICK WHO TO PLAY NEXT, his man subbed out at that break).
##   godot --path . --windowed --script res://tools/shot_franchise_play.gd -- <out_dir> [out]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/franchise_play"
var hub
var v: MatchViewer3D


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 30: await process_frame
	var season := Season.new_franchise(777, 3)
	app.season = season
	app.show_hub()
	for i in 40: await process_frame
	hub = app.screen
	var m: ScheduledMatch = hub.user_match_this_week()
	while m == null:
		season.sim_week()
		m = hub.user_match_this_week()
	season.prepare_week()
	hub.open("Matchup", func(): return hub.pages.matchup(m), true)
	for i in 80: await process_frame
	await _save("01_matchup_play")
	hub.play_match(m)
	for i in 90: await process_frame
	var p: PilotPicker = hub.pilot_picker
	p.select(2)
	for i in 30: await process_frame
	await _save("02_choose_your_soldier")
	p.confirm()
	for i in 10: await process_frame
	v = hub.viewer as MatchViewer3D
	await _frames(240)
	await _save("03_piloting")
	await _die_and_spectate()
	await _save("04_take_over_prompt")
	var out_run := args.size() > 1 and args[1] == "out"   # sub his man out at the first break instead (a 2-0 has one)
	await _to_break(out_run)
	await _save("05_gm_subs_first")
	await _confirm_subs()
	await _save("07_subbed_out_pick_next" if out_run else "06_keep_or_switch")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Walks him at them with 5 HP and no trigger until he is down and following a teammate (the TAKE OVER prompt).
func _die_and_spectate() -> void:
	var mode := v._pilot as PilotMode
	var guard := 0
	while guard < 3600 and mode.take_over_target() == null:
		guard += 1
		var c := mode.pilot.combatant()
		if c != null and c.alive:
			c.hp = minf(c.hp, 5.0)
		mode.body.script_input = {"move": Vector2(0, -1), "sprint": true, "fire": false, "ads": false, "reload": false}
		await process_frame
	mode.body.script_input = {}
	await _frames(20)


## Fast-forwards to the next break's sub screen with `sub_out_pilot` (his man, else another starter) swapped for the bench's first.
var _sub_out := false


func _to_break(sub_out_pilot: bool) -> void:
	_sub_out = sub_out_pilot
	v.set_speed(5.0)
	var guard := 0
	while guard < 200000 and not v.engine.finished and v.subs == null:
		guard += 1
		if guard % 50 == 0:
			await process_frame
		v.advance(1.0 / 30.0)
		if v._hold and v.hud.card.visible and v.subs == null:
			v.continue_from_card()
	v.set_speed(1.0)
	var slot: StringName = &""
	for row: Dictionary in v.subs.info["floor"]:
		if (row["soldier"].id == v.pilot_id) == _sub_out:
			slot = row["slot"]
	v.subs.pick_starter(slot)
	v.subs.pick_bench(v.subs.info["bench"][0]["soldier"])
	await _frames(30)


func _confirm_subs() -> void:
	v.subs.confirm()
	await _frames(90)
	if v.picker != null and v.picker.kind == PilotPicker.SUBBED_OUT:
		v.picker.select(0)
		await _frames(20)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)
