## Vehicles group (car, truck, bus, boat): a model sheet, screenshots through the real viewer and frame cost.
##   godot --path . --windowed --script res://tools/shot_props_vehicles.gd -- sheet <out dir>
##   godot --path . --windowed --script res://tools/shot_props_vehicles.gd -- shots <out dir>   (broadcast + Follow, clear/rain/snow, REN LAS SDV MIA)
##   godot --path . --windowed --script res://tools/shot_props_vehicles.gd -- perf [seconds]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/props_vehicles"
var app
var hub
var viewer: MatchViewer3D
const FIELDS := ["REN", "LAS", "SDV", "MIA"]
const KINDS: Array[StringName] = [&"car", &"truck", &"bus", &"boat"]


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "sheet"
	out = args[1] if args.size() > 1 else out
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	if cmd == "sheet":
		await _sheet()
	else:
		await _boot()
		if cmd == "perf":
			await _perf(float(args[1]) if args.size() > 1 else 8.0)
		else:
			await _shots()
	quit(0)


func _boot() -> void:
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	app.visible = false


func _team(abbrev: String) -> Team:
	for t: Team in hub.season.league.teams:
		if t.abbrev == abbrev:
			return t
	return null


func _fixture(home: String, kind: StringName, level: int) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.home = _team(home)
	m.away = _team("CHI" if home != "CHI" else "IND")
	for sd in range(1, 20000):
		m.match_seed = sd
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


## A soldier next to a vehicle (first prop of `kind` inside the play area), followed from close.
func _follow_vehicle(kind: StringName, which: int) -> bool:
	var cands: Array = []
	for p in viewer.arena3d.arena.props:
		if p["k"] == kind and absf((p["rect"] as Rect2).get_center().x) < 30.0:
			cands.append(p)
	if cands.is_empty():
		return false
	var p: Dictionary = cands[which % cands.size()]
	var r: Rect2 = p["rect"]
	viewer.paused = true
	var ids: Array = viewer.actors.keys()
	for k in range(1, ids.size()):
		viewer.actors[ids[k]].snap_to(Vector2(-44 + k * 3, -27))
	var me: SoldierActor = viewer.actors[ids[0]]
	var c := r.get_center()
	var side := Vector2(0, 3.2) if r.size.x >= r.size.y else Vector2(3.2, 0)
	if c.y > 0.0 and r.size.x >= r.size.y:
		side = -side
	var from := c + side - Vector2(1.5, 0)
	me.snap_to(from)
	viewer.select_soldier(ids[0])
	viewer.cam.follow_distance = 11.0
	viewer.cam.snap()
	for tick in 3:
		me.push_snapshot({"pos": from + Vector2(1.5, 0), "prev_pos": from, "posture": &"bounding", "ground": &"", "ground_depth": 0.0})
		for f in 25: await process_frame
	return true


func _shots() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var weathers := [["clear", &"", 0], ["rain", &"rain", 2], ["snow", &"snow", 2]]
	var follow_kind := {"REN": [&"car", &"bus"], "LAS": [&"truck", &"bus"], "SDV": [&"boat"], "MIA": [&"boat", &"car"]}
	for f in FIELDS:
		for wx in weathers:
			var m := _fixture(f, wx[1], wx[2])
			for variant in ["before", "after"]:
				if variant == "before" and wx[0] != "clear":
					continue
				Arena3D.prop_library = ProceduralProps.library() if variant == "after" else null
				await _open(m, false)
				await _save("%s_%s_%s_broadcast" % [f, wx[0], variant])
				if variant == "after":
					var n := 0
					for kind: StringName in follow_kind[f]:
						if await _follow_vehicle(kind, 0):
							for i in 10: await process_frame
							await _save("%s_%s_%s_follow_%s" % [f, wx[0], variant, kind])
							n += 1
					if wx[0] == "clear":
						viewer.paused = false
						viewer.low_quality = true
						viewer._apply_quality()
						viewer.set_view(MatchViewer3D.View.BROADCAST)
						for i in 20: await process_frame
						await _save("%s_clear_%s_broadcast_low" % [f, variant])
				await _close()
	Arena3D.prop_library = null


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var m := _fixture("REN", &"rain", 2)
	var cases := [
		["HIGH current props", false, PropSet.Mode.MULTIMESH, false],
		["HIGH vehicles MULTIMESH", true, PropSet.Mode.MULTIMESH, false],
		["HIGH vehicles BAKED", true, PropSet.Mode.BAKED, false],
		["LOW current props", false, PropSet.Mode.BAKED, true],
		["LOW vehicles BAKED", true, PropSet.Mode.BAKED, true],
		["LOW vehicles MULTIMESH", true, PropSet.Mode.MULTIMESH, true],
	]
	for c in cases:
		Arena3D.prop_library = ProceduralProps.library() if c[1] else null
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


func _tinted(m: ArrayMesh, tint: Color) -> ArrayMesh:
	var arr := m.surface_get_arrays(0)
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var t := tint.srgb_to_linear()
	for i in cs.size():
		var c := cs[i]
		cs[i] = Color(c.r * lerpf(1.0, t.r, c.a), c.g * lerpf(1.0, t.g, c.a), c.b * lerpf(1.0, t.b, c.a), 1.0)
	arr[Mesh.ARRAY_COLOR] = cs
	var o := ArrayMesh.new()
	o.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return o


func _sheet() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var w := Node3D.new()
	root.add_child(w)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.62)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.72, 0.78)
	env.environment.ambient_light_energy = 0.8
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	w.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.45, 0.45, 0.47)
	ground.material_override = gm
	w.add_child(ground)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	var cam := Camera3D.new()
	cam.fov = 35
	w.add_child(cam)
	var tints := {&"car": [Color("#2f5fa8"), Color("#b3392f"), Color("#e0b83a")], &"truck": [Color("#c9c9c9"), Color("#d9822b"), Color("#2f8f5b")],
		&"bus": [Color("#c9c9c9"), Color("#e0b83a")], &"boat": [Color("#2f5fa8"), Color("#c9c9c9")]}
	for kind: StringName in PropsVehicles.VARIANTS:
		var n: int = PropsVehicles.VARIANTS[kind]
		for pass_i in 3:   # 0 HIGH 3/4 front, 1 HIGH 3/4 rear, 2 LOW 3/4 front
			var holder := Node3D.new()
			w.add_child(holder)
			var spacing: float = PropsVehicles.FOOT[kind].x + 1.5
			for v in n:
				var mi := MeshInstance3D.new()
				var m := PropsVehicles.mesh(kind, v, pass_i != 2)
				mi.mesh = _tinted(m, tints[kind][v % tints[kind].size()])
				mi.material_override = mat
				mi.position = Vector3(0, 0, (v - (n - 1) * 0.5) * (PropsVehicles.FOOT[kind].y + 1.8))
				holder.add_child(mi)
				var pl := PropModel.count_triangles(m)
				print("%s %s %s tris %d size %s" % [kind, PropsVehicles.NAMES[kind][v], "HIGH" if pass_i != 2 else "LOW", pl, str(m.get_aabb().size)])
			var d: float = 7.0 + n * 2.2 + PropsVehicles.FOOT[kind].x * 0.6
			var ang := deg_to_rad(35.0 if pass_i != 1 else 215.0)
			cam.position = Vector3(cos(ang), 0.0, sin(ang)) * d + Vector3(0, d * 0.55, 0)
			cam.look_at(Vector3(0, 0.8, 0))
			await RenderingServer.frame_post_draw
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_viewport().get_texture().get_image().save_png("%s/sheet_%s_%d.png" % [out, kind, pass_i])
			holder.queue_free()
