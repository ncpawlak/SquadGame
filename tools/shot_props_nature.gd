## Nature props (trees, palms, hedges) through the real viewer: before (arena's own boxes) vs after (ProceduralProps),
## broadcast and Follow views, clear / rain / snow, plus frame cost.
##   godot --path . --windowed --script res://tools/shot_props_nature.gd -- shots <out dir>
##   godot --path . --windowed --script res://tools/shot_props_nature.gd -- perf [seconds]
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/props"
## home team abbrev (its own field is played on): DET has containers, crates, barrels; REN cars on asphalt; DEN trees on turf
const FIELDS := ["MIA", "DEN", "ORL"]   # MIA sand (palms), DEN turf (11 trees), ORL turf (hedges + trees)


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
	if cmd == "gallery":
		out = args[1] if args.size() > 1 else out
		DirAccess.make_dir_recursive_absolute(out)
		await _gallery()
	elif cmd == "perf":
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
				Arena3D.prop_library = ProceduralProps.library() if variant == "after" else null
				await _open(m, false)
				await _save("%s_%s_%s" % [f, wx[0], variant])
				viewer.set_view(MatchViewer3D.View.FOLLOW)
				for i in 30: await process_frame
				await _save("%s_%s_%s_follow" % [f, wx[0], variant])
				if wx[0] == "clear":
					viewer.set_view(MatchViewer3D.View.BROADCAST)
					viewer.low_quality = true
					viewer._apply_quality()
					for i in 20: await process_frame
					await _save("%s_%s_%s_low" % [f, wx[0], variant])
				await _close()
	Arena3D.prop_library = null


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for f in FIELDS:
		var m := _fixture(f, &"rain", 2)
		for c in [["HIGH before", false, false], ["HIGH after", true, false], ["LOW before", false, true], ["LOW after", true, true]]:
			Arena3D.prop_library = ProceduralProps.library() if c[1] else null
			await _open(m, c[2])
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
			print("PERF %s %-12s frames %d avg %.2f ms p95 %.2f ms draw_calls %d prims %d props %s" % [
				f, c[0], times.size(), sum / times.size(), times[int(times.size() * 0.95)], calls,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), str(ps.stats()) if ps != null else "-"])
			await _close()
	Arena3D.prop_library = null


## Close-up contact sheet of every nature variant (HIGH, then LOW) under a plain light, vertex colours only.
func _gallery() -> void:
	var scene := Node3D.new()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.7, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	env.environment.ambient_light_energy = 0.6
	scene.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.1
	scene.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 30)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.35, 0.55, 0.3)
	ground.material_override = gm
	scene.add_child(ground)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	var lib := ProceduralProps.library()
	var x := 0.0
	var row := 0
	for low in [false, true]:
		x = 0.0
		for kind in [&"tree", &"hedge"]:
			for m: PropModel in lib.variants(kind):
				var mi := MeshInstance3D.new()
				mi.mesh = m.mesh_for(low)
				mi.material_override = mat
				mi.position = Vector3(x, 0, 6.0 * (1 if low else -1))
				scene.add_child(mi)
				x += 4.2 if kind == &"tree" else 2.6
	root.add_child(scene)
	var cam := Camera3D.new()
	cam.fov = 40
	scene.add_child(cam)
	for view in [["front", Vector3(8, 5, 22), Vector3(8, 2, 0)], ["high", Vector3(8, 24, 14), Vector3(8, 0, 0)]]:
		cam.position = view[1]
		cam.look_at(view[2])
		cam.current = true
		for i in 5: await process_frame
		await _save("gallery_" + view[0])
	scene.queue_free()
