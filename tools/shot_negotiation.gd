## Negotiate-screen screenshots (extension talks): offer builder, argument panel tabs, finance panel.
##   godot --path . --windowed --script res://tools/shot_negotiation.gd -- shots/negotiation [WxH]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/negotiation"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	var wh := (args[1] if args.size() > 1 else "1600x900").split("x")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	var hub = app.screen
	for i in 20: await process_frame
	var season: Season = hub.season if "season" in hub else app.season
	var user := season.user_team()
	var so: Soldier = user.roster[1]
	so.contract.years = 1
	so.trust = Soldier.TRUST_NEUTRAL
	season.revenue.cash[user.abbrev] = 41280.0
	hub.pages.open_negotiation(so)
	for i in 30: await process_frame
	await _save("%s_sell" % wh[0])
	hub.pages._neg_tab = Negotiation.HARDBALL
	hub.pages._neg_bonus = 9000
	hub.pages._neg_salary = 14000
	hub.replace("Negotiate: " + so.full_name(), hub.pages.negotiate)
	for i in 30: await process_frame
	await _save("%s_hardball" % wh[0])
	hub.pages._neg_tab = &"tactics"
	hub.replace("Negotiate: " + so.full_name(), hub.pages.negotiate)
	for i in 30: await process_frame
	await _save("%s_tactics" % wh[0])
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)
