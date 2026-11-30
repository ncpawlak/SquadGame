## Venue screenshots and numbers through the REAL viewer (franchise -> hub.watch_match): broadcast, tactical and Follow
## on one field per surface (asphalt, concrete, turf, sand) in clear, rain and snow, High and Low.
##   godot --path . --windowed --script res://tools/shot_venue.gd -- shots <out dir> [surface] [weather] [WxH]
##   godot --path . --windowed --script res://tools/shot_venue.gd -- perf [seconds]
##   godot --path . --windowed --script res://tools/shot_venue.gd -- skyline <out dir>   (Arena3D alone, low camera across the field)
## surface: asphalt|concrete|turf|sand (default all); weather: clear|rain|snow (default all); add "low" as the weather
## argument suffix (clear_low, rain_low, snow_low) for the LOW tier. Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/venue"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "shots"
	var only_surface := ""
	var only_wx := ""
	var size_arg := "1600x900"
	if cmd == "shots":
		out = args[1] if args.size() > 1 else out
		only_surface = args[2] if args.size() > 2 and args[2] != "all" else ""
		only_wx = args[3] if args.size() > 3 and args[3] != "all" else ""
		size_arg = args[4] if args.size() > 4 else size_arg
	if cmd == "skyline":
		out = args[1] if args.size() > 1 else out
		await _skyline()
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var wh := size_arg.split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	if cmd == "perf":
		await _perf(float(args[1]) if args.size() > 1 else 15.0)
	else:
		await _shots(only_surface, only_wx)
	quit(0)


## One scheduled match per surface (home field), searched across the whole season.
func _matches_by_surface() -> Dictionary:
	var res := {}
	for w in range(1, 40):
		var ms: Array = hub.season.matches_for_week(w)
		if ms.is_empty() and w > 3:
			break
		for m: ScheduledMatch in ms:
			var s: String = m.field().surface
			if not res.has(s):
				res[s] = m
			var ab: String = m.home.abbrev
			if not res.has(ab):
				res[ab] = m   # also by home team abbreviation (BOS, LOU, ...)
	return res


func _watch(m: ScheduledMatch, wx: String, low: bool) -> bool:
	var want_kind: StringName = &"" if wx == "clear" else (Weather.RAIN if wx == "rain" else Weather.SNOW)
	var found := false
	for s in range(1, 30000):
		m.match_seed = s
		var w := m.weather()
		if want_kind == &"":
			if w.is_clear():
				found = true
				break
		elif not w.is_clear() and w.kind == want_kind and w.level == 2 and w.coverage > 0.3:
			found = true
			break
	if not found:
		return false
	hub.season.settings.viewer_3d = true
	hub.season.settings.viewer_low_quality = low
	hub.watch_match(m)
	await process_frame
	viewer = hub.viewer
	viewer.set_speed(5.0)
	for i in 10: await process_frame
	if viewer.intro != null:
		viewer._end_intro()   # the pre-match intro is not what is being checked here
	return true


func _finish() -> void:
	if is_instance_valid(viewer):
		viewer.queue_free()
	hub.viewer = null
	hub._root.visible = true
	await process_frame


func _until(cond: Callable, max_frames := 6000) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		if viewer._hold:
			viewer.continue_from_card()
		await process_frame
	return false


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _shots(only_surface: String, only_wx: String) -> void:
	var by := _matches_by_surface()
	print("fields found: ", by.keys())
	var list: Array = [only_surface] if only_surface != "" else ["asphalt", "concrete", "turf", "sand"]
	for surf in list:
		if not by.has(surf):
			continue
		for wxq in ["clear", "rain", "snow", "clear_low", "rain_low"]:
			if only_wx != "" and only_wx != wxq:
				continue
			var low: bool = wxq.ends_with("_low")
			var wx: String = wxq.trim_suffix("_low")
			if not await _watch(by[surf], wx, low):
				print("no ", wx, " seed for ", surf)
				continue
			var tag := "%s_%s" % [surf, wxq]
			await _until(func(): return viewer.engine.clock_s() > 14.0)
			for i in 20: await process_frame
			await _save("%s_broadcast" % tag)
			if not low:
				viewer.set_view(MatchViewer3D.View.TACTICAL)
				for i in 100: await process_frame
				await _save("%s_tactical" % tag)
				viewer.set_view(MatchViewer3D.View.BROADCAST)
				viewer.select_soldier(viewer._best_soldier())
				for i in 150: await process_frame
				await _save("%s_follow" % tag)
			await _finish()


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var by := _matches_by_surface()
	for surf in ["asphalt", "concrete", "turf", "sand"]:
		if not by.has(surf):
			continue
		for low in [false, true]:
			if not await _watch(by[surf], "rain", low):
				continue
			var times: Array = []
			var dc := 0
			var tris := 0
			var last := Time.get_ticks_usec()
			var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
			while Time.get_ticks_msec() < t_end:
				if viewer._hold:
					viewer.continue_from_card()
				await process_frame
				var now := Time.get_ticks_usec()
				times.append((now - last) / 1000.0)
				last = now
				dc = maxi(dc, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
				tris = maxi(tris, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
			times = times.slice(30)
			times.sort()
			var sum := 0.0
			for t in times:
				sum += t
			print("PERF %s %s rain: avg %.2f ms (%.0f fps) p95 %.2f ms max %.2f ms draw_calls %d prims %d" % [
				surf, "LOW" if low else "HIGH", sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], times[-1], dc, tris])
			await _finish()


## The horizon and the stands from a low camera on the -z sideline, per surface and weather (Arena3D on its own).
func _skyline() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var cases := [["BOS", "turf", ""], ["BKN", "asphalt", ""], ["DET", "concrete", ""], ["MIA", "sand", ""], ["BOS", "turf", "rain"], ["DET", "concrete", "snow"]]
	for c in cases:
		var vp := SubViewport.new()
		vp.size = Vector2i(1600, 700)
		vp.msaa_3d = Viewport.MSAA_4X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		var w := Weather.clear()
		if c[2] != "":
			w.kind = Weather.RAIN if c[2] == "rain" else Weather.SNOW
			w.level = 2
			w.coverage = 0.4
			w._seed = 99
		var team: String = c[0]
		var field := ArenaMap.for_team(team)
		var a := Arena3D.build(field, w, {"away": "MIA", "far_side": true})
		vp.add_child(a)
		var cam := Camera3D.new()
		cam.fov = 55.0
		cam.far = 800.0
		vp.add_child(cam)
		cam.position = Vector3(0, 7, -34)
		cam.look_at(Vector3(0, 9, 40))
		cam.current = true
		for i in 40: await process_frame
		var name := "sky_%s_%s_%s" % [c[1], field.surface, c[2] if c[2] != "" else "clear"]
		vp.get_texture().get_image().save_png("%s/%s.png" % [out, name])
		print("saved ", name, " (", field.surface, ")")
		vp.queue_free()
		await process_frame
