## Props framework check through the real viewer (MatchViewer3D, broadcast camera): screenshots and frame cost of
## the procedural props against the PropLibrary placeholder models.
##   godot --path . --windowed --script res://tools/shot_props.gd -- shots <out dir>
##   godot --path . --windowed --script res://tools/shot_props.gd -- perf [seconds]
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/props"
## home team abbrev (its own field is played on): DET has containers, crates, barrels; REN cars on asphalt; DEN trees on turf
const FIELDS := ["DET", "REN", "DEN"]


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "shots"
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	app.visible = false
	if cmd == "perf":
		await _perf(float(args[1]) if args.size() > 1 else 8.0)
	else:
		out = args[1] if args.size() > 1 else out
		DirAccess.make_dir_recursive_absolute(out)
		await _shots()
	quit(0)


func _team(abbrev: String) -> Team:
	for t: Team in hub.season.league.teams:
		if t.abbrev == abbrev:
			return t
	return null


## A fixture on `home`'s own field with weather (kind, level); kind &"" = clear.
func _fixture(home: String, kind: StringName, level: int) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.home = _team(home)
	m.away = _team("CHI" if home != "CHI" else "IND")
	for s in range(1, 20000):
		m.match_seed = s
		var w := m.weather()
		if kind == &"" and w.is_clear():
			return m
		if kind != &"" and w.kind == kind and w.level == level and (level == 1 or w.coverage > 0.3):
			return m
	return m


func _open(m: ScheduledMatch, low: bool) -> void:
	viewer = MatchViewer3D.new()
	viewer.low_quality = low
	viewer.setup(m)
	viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(viewer)
	for i in 5: await process_frame
	viewer.set_speed(5.0)
	for i in 40: await process_frame


func _close() -> void:
	viewer.queue_free()
	await process_frame
	await process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func _shots() -> void:
	var weathers := [["clear", &"", 0], ["rain", &"rain", 2], ["snow", &"snow", 2]]
	for f in FIELDS:
		for wx in weathers:
			var m := _fixture(f, wx[1], wx[2])
			for variant in ["before", "after"]:
				Arena3D.prop_library = PlaceholderProps.library() if variant == "after" else null
				await _open(m, false)
				await _save("%s_%s_%s" % [f, wx[0], variant])
				if wx[0] == "clear":
					# low tier + tactical-ish close view of the same field
					viewer.low_quality = true
					viewer._apply_quality()
					for i in 10: await process_frame
					await _save("%s_%s_%s_low" % [f, wx[0], variant])
				await _close()
	Arena3D.prop_library = null


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var m := _fixture("DET", &"rain", 2)
	# [label, library?, high-tier mode, low?]
	var cases := [
		["HIGH procedural", false, PropSet.Mode.MULTIMESH, false],
		["HIGH models MULTIMESH", true, PropSet.Mode.MULTIMESH, false],
		["HIGH models BAKED", true, PropSet.Mode.BAKED, false],
		["LOW procedural", false, PropSet.Mode.BAKED, true],
		["LOW models BAKED", true, PropSet.Mode.BAKED, true],
		["LOW models MULTIMESH", true, PropSet.Mode.MULTIMESH, true],
	]
	for c in cases:
		Arena3D.prop_library = PlaceholderProps.library() if c[1] else null
		PropSet.mode_high = c[2]
		PropSet.mode_low = c[2]
		await _open(m, c[3])
		var times: Array = []
		var calls := 0
		var last := Time.get_ticks_usec()
		var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
		while Time.get_ticks_msec() < t_end:
			if viewer._hold:
				viewer.continue_from_card()
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
			calls = maxi(calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		times = times.slice(20)
		times.sort()
		var sum := 0.0
		for t in times:
			sum += t
		var ps: PropSet = viewer.arena3d._prop_set
		print("PERF %-24s frames %d avg %.2f ms (%.0f fps) p95 %.2f ms draw_calls %d prims %d  props %s" % [
			c[0], times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], calls,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), str(ps.stats()) if ps != null else "-"])
		await _close()
	Arena3D.prop_library = null
