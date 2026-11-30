## Mounts the BroadcastHud over the 2D MatchViewer and saves screenshots (TDM, lower-third, KOTH, sudden death, box score).
##   godot --path . --windowed --script res://tools/shot_broadcast_hud.gd -- <out dir> [WxH]
## The viewer's own scoreboard, team panels and controls are hidden here so the HUD reads on its own.
extends SceneTree

var viewer: MatchViewer
var hud: BroadcastHud
var engine: MatchEngine
var out := "shots/broadcast"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	await process_frame
	var hub = app.screen
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var wh := args[1].split("x") if args.size() > 1 else PackedStringArray(["1600", "900"])
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	for i in 20: await process_frame
	var m: ScheduledMatch = hub.season.matches_for_week(1)[0]
	m.match_seed = _three_game_seed(m)
	app.visible = false
	viewer = MatchViewer.new()
	viewer.setup(m)
	viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer._hold = true  # we step the engine ourselves
	root.add_child(viewer)
	await process_frame
	var vroot: Control = viewer.get_child(1)
	for c in vroot.get_children():
		if c != viewer._map.get_parent().get_parent():
			c.visible = false
	var mid: Control = vroot.get_child(1)
	mid.get_child(0).visible = false
	mid.get_child(2).visible = false
	mid.get_child(1).get_child(1).visible = false  # the viewer's text feed
	engine = viewer.engine
	hud = BroadcastHud.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer.add_child(hud)
	hud.setup(engine, m)
	await _frames(4)

	# TDM
	await _run_until(func(): return hud.lower_third.is_busy() or engine.game_number() > 1, 2500)
	await _frames(40)
	_save("03_tdm_lower_third")
	await _run_until(func(): return not hud.lower_third.is_busy() and engine.clock_s() > 100.0 and engine.game_number() == 1, 3000)
	hud.bug.notice("%s TEAM WIPE +5" % m.home.abbrev, UiKit.accent_of(m.home), 5.0)
	await _frames(30)
	_save("01_tdm")
	hud.set_paused(true)
	await _frames(10)
	_save("06_box_score")
	hud.set_paused(false)
	# KOTH
	await _game_over(1)
	await _run_until(func(): return engine.hill_state() >= 0 and engine.game_score()[0] + engine.game_score()[1] >= 30.0 and not hud.lower_third.is_busy(), 6000)
	await _frames(30)
	_save("02_koth")
	# Sudden death
	await _game_over(2)
	if engine.game_number() >= 3:
		await _run_until(func(): return engine.round_number() >= 3 and engine.clock_s() > 5.0, 6000)
		await _frames(30)
		_save("04_sudden_death")
	await _frames(2)
	quit(0)


## A seed that goes the full three games so TDM, KOTH and sudden death all show up.
func _three_game_seed(m: ScheduledMatch) -> int:
	for s in range(1, 400):
		var r := MatchEngine.simulate(m.home, m.away, s, m.field(), m.weather(), Market.crowd_edge(m.home))
		if r.games.size() == 3:
			return s
	return m.match_seed


func _frames(n: int) -> void:
	for i in n:
		hud.update(1.0 / 60.0)
		await process_frame


func _step() -> void:
	engine.step()
	hud.push_events(engine.visual_events)
	viewer._consume_events()
	viewer._card.visible = false
	viewer._banner_until = 0.0
	viewer._hold = true
	hud.update(MatchEngine.TICK_SECONDS)


func _run_until(cond: Callable, max_ticks: int) -> void:
	for i in max_ticks:
		_step()
		if cond.call():
			return


## Play out game `n`, then dismiss the viewer's own intermission card.
func _game_over(n: int) -> void:
	var guard := 0
	while engine.result().games.size() < n and not engine.finished and guard < 40000:
		_step()
		guard += 1
	hud.feed.clear()
	await _frames(3)
	_step()  # begins the next game
	await _frames(3)


func _save(name: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())
