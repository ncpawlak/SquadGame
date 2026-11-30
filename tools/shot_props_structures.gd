## Structures props check through the real viewer (MatchViewer3D): model contact sheets, field screenshots (broadcast,
## Follow, close-ups, clear / rain / snow, procedural before vs ProceduralProps after) and frame cost.
##   godot --path . --windowed --script res://tools/shot_props_structures.gd -- sheet <out dir>
##   godot --path . --windowed --script res://tools/shot_props_structures.gd -- shots <out dir> [field,field]
##   godot --path . --windowed --script res://tools/shot_props_structures.gd -- perf [seconds]
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/props_structures"
## Home team abbrev = the field played on. BOS: bleachers, dugouts, pillar, walls (turf). MIA: cabanas and beach huts (sand).
## CHI: pillars and walls (concrete). IND: walls and bleachers (asphalt). STL: big walls and bleachers.
var fields: Array = ["BOS", "MIA", "CHI", "IND"]
const KINDS: Array[StringName] = [&"wall", &"pillar", &"bleachers", &"dugout", &"cabana"]
const WEATHERS := [["clear", &"", 0], ["rain", &"rain", 2], ["snow", &"snow", 2]]


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "shots"
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	if cmd == "sheet":
		out = args[1] if args.size() > 1 else out
		DirAccess.make_dir_recursive_absolute(out)
		await _sheets()
		quit(0)
		return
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
		if args.size() > 2:
			fields = args[2].split(",")
		DirAccess.make_dir_recursive_absolute(out)
		await _shots()
	quit(0)


# --- model contact sheets ---------------------------------------------------------------------

func _noise() -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4
	n.frequency = 0.02
	n.seed = 7
	var img := n.get_seamless_image(256, 256)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _sheets() -> void:
	var lib := ProceduralProps.library()
	var groups := {
		"walls_slabs": ["st_slab_0", "st_slab_1", "st_slab_2"],
		"walls_small": ["st_building_0_0", "st_building_0_1", "st_building_0_2", "st_building_0_3", "st_building_1_0", "st_building_1_1", "st_building_1_2", "st_building_1_3"],
		"walls_large": ["st_building_2_0", "st_building_2_1", "st_building_2_2", "st_building_2_3"],
		"pillars": ["st_pillar_0", "st_pillar_1", "st_pillar_2"],
		"bleachers": ["st_bleachers_0_0", "st_bleachers_0_1", "st_bleachers_1_0", "st_bleachers_1_1", "st_bleachers_2_0", "st_bleachers_2_1"],
		"dugout_cabana": ["st_dugout_0", "st_dugout_1", "st_cabana_0", "st_cabana_1"],
	}
	var noise := _noise()
	for g in groups:
		for wx in [["clear", 0.0, 0.0], ["rain", 0.0, 0.8], ["snow", 0.9, 0.0]]:
			for low in [false, true]:
				if low and wx[0] != "clear":
					continue
				var world := _sheet_world()
				var x := 0.0
				var maxd := 0.0
				var row_z := 0.0
				var max_x := 0.0
				for id in groups[g]:
					var m: PropModel = null
					for k in KINDS:
						for v: PropModel in lib.variants(k):
							if v.id == id:
								m = v
					var mesh := PropModel.bake(m.mesh_for(low), Transform3D())
					var mat := PropWeather.convert(null, {"noise_tex": noise, "snow": wx[1], "wet": wx[2], "tint": true})
					for s in mesh.get_surface_count():
						mesh.surface_set_material(s, mat)
					var mi := MeshInstance3D.new()
					mi.mesh = mesh
					# slabs and walls show two tiles side by side, as the fitter would tile them
					var copies := 2 if m.fit_mode == PropSpec.Fit.TILE_X else 1
					for c in copies:
						var inst: MeshInstance3D = mi if c == 0 else mi.duplicate()
						inst.position = Vector3(x + m.size.x * 0.5 + c * m.size.x, 0, row_z)
						world.add_child(inst)
					x += m.size.x * copies + 1.6
					max_x = maxf(max_x, x)
					maxd = maxf(maxd, m.size.z)
					if x > 30.0:
						x = 0.0
						row_z += 9.0
				var cx := max_x * 0.5
				var cam := Camera3D.new()
				world.add_child(cam)
				cam.fov = 45
				var span := maxf(max_x, 8.0)
				var rows_z := row_z + (9.0 if x > 0.0 else 0.0)
				# the camera looks from -Z so fronted props (stands, dugouts, cabanas) show their open face
				cam.look_at_from_position(Vector3(cx, 3.0 + span * 0.3, -3.0 - span * 0.5), Vector3(cx, 1.2, rows_z * 0.5), Vector3.UP)
				cam.current = true
				root.add_child(world)
				for i in 6: await process_frame
				await RenderingServer.frame_post_draw
				root.get_viewport().get_texture().get_image().save_png("%s/sheet_%s_%s%s.png" % [out, g, wx[0], "_low" if low else ""])
				print("saved sheet ", g, " ", wx[0], " low=", low)
				world.queue_free()
				await process_frame
				await process_frame


func _sheet_world() -> Node3D:
	var w := Node3D.new()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	w.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.7)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.64, 0.7)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	w.add_child(we)
	var ground := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(200, 0.1, 200)
	ground.mesh = bm
	ground.position = Vector3(20, -0.05, 0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.42, 0.43)
	ground.material_override = gm
	w.add_child(ground)
	return w


# --- real viewer ------------------------------------------------------------------------------

func _team(abbrev: String) -> Team:
	for t: Team in hub.season.league.teams:
		if t.abbrev == abbrev:
			return t
	return null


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


## Close-up camera at a prop of `kind`: on the field side, 3/4 angle, 3-4 m up.
func _closeup(kind: StringName, name: String, which := 0) -> void:
	var found: Array = []
	for p in viewer.engine.arena.props:
		if p["k"] == kind:
			found.append(p["rect"])
	if found.is_empty():
		return
	# prefer the biggest of a kind that is on the home side (fewer things in the way), then the requested index
	found.sort_custom(func(a: Rect2, b: Rect2): return a.get_area() > b.get_area())
	var r: Rect2 = found[mini(which, found.size() - 1)]
	var c := r.get_center()
	var to_field := Vector2(-c.x, -c.y).normalized()
	var L := maxf(r.size.x, r.size.y)
	var long_x := r.size.x >= r.size.y
	var side := Vector2(0, 1) if long_x else Vector2(1, 0)
	if side.dot(to_field) < 0.0:
		side = -side
	var dir := (side * 0.8 + (Vector2(1, 0) if long_x else Vector2(0, 1)) * 0.6).normalized()
	var dist := clampf(L * 0.9 + 7.0, 8.0, 24.0)
	var cam := Camera3D.new()
	viewer._world.add_child(cam)
	cam.fov = 50
	cam.look_at_from_position(Vector3(c.x + dir.x * dist, 3.2 + dist * 0.22, c.y + dir.y * dist), Vector3(c.x, 1.3, c.y), Vector3.UP)
	cam.current = true
	for child in viewer.get_children():
		if child is Control and child != viewer._svc:
			(child as Control).visible = false
	for i in 8: await process_frame
	await _save(name)
	for child in viewer.get_children():
		if child is Control and child != viewer._svc:
			(child as Control).visible = true
	viewer.cam.camera.current = true
	cam.queue_free()


func _kinds_on(abbrev: String) -> Array:
	var seen := {}
	for p in ArenaMap.for_team(abbrev).props:
		if p["k"] in KINDS:
			seen[p["k"]] = true
	return seen.keys()


func _shots() -> void:
	for f in fields:
		var kinds := _kinds_on(f)
		print("field ", f, " structure kinds: ", kinds)
		for wx in WEATHERS:
			var m := _fixture(f, wx[1], wx[2])
			for variant in ["before", "after"]:
				Arena3D.prop_library = ProceduralProps.library() if variant == "after" else null
				await _open(m, false)
				await _save("%s_%s_%s_broadcast" % [f, wx[0], variant])
				if variant == "after":
					viewer.set_view(MatchViewer3D.View.FOLLOW)
					for i in 90: await process_frame
					await _save("%s_%s_%s_follow" % [f, wx[0], variant])
					viewer.set_view(MatchViewer3D.View.BROADCAST)
					for i in 30: await process_frame
					for k in kinds:
						await _closeup(k, "%s_%s_close_%s" % [f, wx[0], k])
						if k == &"wall":
							await _closeup(k, "%s_%s_close_wall_b" % [f, wx[0]], 3)
					if wx[0] == "clear":
						viewer.low_quality = true
						viewer._apply_quality()
						for i in 10: await process_frame
						await _save("%s_%s_%s_broadcast_low" % [f, wx[0], variant])
						await _closeup(kinds[0] if not kinds.is_empty() else &"wall", "%s_clear_close_low" % f)
				await _close()
	Arena3D.prop_library = null


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for f in fields:
		var m := _fixture(f, &"rain", 2)
		var cases := [
			["HIGH procedural", false, false],
			["HIGH structures", true, false],
			["LOW procedural", false, true],
			["LOW structures", true, true],
		]
		for c in cases:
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
			print("PERF %s %-17s frames %d avg %.2f ms (%.0f fps) p95 %.2f ms draw_calls %d prims %d  props %s" % [
				f, c[0], times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], calls,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), str(ps.stats()) if ps != null else "-"])
			await _close()
	Arena3D.prop_library = null
