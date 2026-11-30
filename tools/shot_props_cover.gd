## Cover and small props through the real viewer (MatchViewer3D): before (procedural) vs after (ProceduralProps),
## broadcast, Follow and a close-up camera on one prop of each kind, clear / rain / snow, plus frame cost.
##   godot --path . --windowed --script res://tools/shot_props_cover.gd -- shots <out dir> [FIELD,FIELD]
##   godot --path . --windowed --script res://tools/shot_props_cover.gd -- perf [seconds]
##   godot --path . --windowed --script res://tools/shot_props_cover.gd -- sheet <out dir>   (every variant, side by side)
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/props_cover"
## home team abbrev (its own field is played on): LOU turf (hay planters table fence), BKN asphalt (barrels stall planter),
## SDV sand (sandbags barrels), SEA concrete (containers), STL concrete (stall table planter)
const FIELDS := ["LOU", "BKN", "SDV", "SEA", "STL"]
## kinds worth a close-up on each field
const CLOSE := {"LOU": ["hay", "table", "planter", "fence"], "BKN": ["barrels", "stall", "barrier", "crate"], "SDV": ["sandbags", "barrels"],
	"SEA": ["container", "crate"], "STL": ["stall", "table"]}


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
		if cmd == "sheet":
			await _sheet()
		else:
			await _shots(Array(args[2].split(",")) if args.size() > 2 else FIELDS)
	quit(0)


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


## First prop of `kind` on field `abbrev` (from the field data) as a world position, or null.
func _prop_pos(abbrev: String, kind: String) -> Variant:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/fields.json"))
	var f: Dictionary = d.get(abbrev, {})
	for p in f.get("props", []):
		if p["k"] == kind:
			return Vector3(p["x"], 0.0, p["y"])
	return null


func _closeup(abbrev: String, kind: String, tag: String) -> void:
	var p: Variant = _prop_pos(abbrev, kind)
	if p == null:
		return
	var cam := Camera3D.new()
	viewer._world.add_child(cam)
	cam.fov = 55.0
	var dist := 7.5 if kind != "container" else 11.0
	var from: Vector3 = p + Vector3(0.35, 0.5, 1.0).normalized() * dist + Vector3(0, 2.2, 0)
	cam.look_at_from_position(from, p + Vector3(0, 0.7, 0), Vector3.UP)
	cam.current = true
	for i in 6: await process_frame
	await _save("%s_close_%s" % [tag, kind])
	cam.current = false
	viewer.cam.camera.current = true
	cam.queue_free()


func _shots(fields: Array) -> void:
	var weathers := [["clear", &"", 0], ["rain", &"rain", 2], ["snow", &"snow", 2]]
	for f in fields:
		for wx in weathers:
			var m := _fixture(f, wx[1], wx[2])
			for variant in ["before", "after"]:
				if variant == "before" and wx[0] != "clear":
					continue
				Arena3D.prop_library = ProceduralProps.library() if variant == "after" else null
				await _open(m, false)
				var tag := "%s_%s_%s" % [f, wx[0], variant]
				await _save(tag)
				if variant == "after":
					viewer.set_view(MatchViewer3D.View.FOLLOW)
					for i in 30: await process_frame
					await _save(tag + "_follow")
					viewer.set_view(MatchViewer3D.View.BROADCAST)
					for kind in CLOSE.get(f, []):
						if wx[0] == "clear" or kind == CLOSE[f][0]:
							await _closeup(f, kind, tag)
					if wx[0] == "clear":
						viewer.low_quality = true
						viewer._apply_quality()
						for i in 10: await process_frame
						await _save(tag + "_low")
				elif wx[0] == "clear":
					for kind in CLOSE.get(f, []):
						await _closeup(f, kind, tag)
				await _close()
	Arena3D.prop_library = null


## Every variant of every kind side by side, one image per kind, flat colours on a neutral background.
func _sheet() -> void:
	var m := _fixture("DET", &"", 0)
	await _open(m, false)
	var holder := Node3D.new()
	viewer._world.add_child(holder)
	holder.position = Vector3(0, 80, 0)
	var cam := Camera3D.new()
	holder.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 35, 0)
	holder.add_child(light)
	var lib := ProceduralProps.library()
	var wmat := StandardMaterial3D.new()
	wmat.vertex_color_use_as_albedo = true
	wmat.vertex_color_is_srgb = false
	for kind: StringName in PropsCover.KINDS:
		var vs := lib.variants(kind)
		var x := 0.0
		for mdl: PropModel in vs:
			var mi := MeshInstance3D.new()
			mi.mesh = mdl.mesh
			mi.material_override = wmat
			mi.position = Vector3(x + mdl.size.x * 0.5, 0, 0)
			holder.add_child(mi)
			x += mdl.size.x + 1.2
		var cx := (x - 1.2) * 0.5
		var foot: Vector2 = PropsCover.KINDS[kind][1]
		cam.current = true
		cam.fov = 40.0
		cam.global_position = holder.global_position + Vector3(cx, foot.x * 0.35 + 2.5, maxf(8.0, x * 0.9 + 3.0))
		cam.look_at(holder.global_position + Vector3(cx, 0.7, 0), Vector3.UP)
		for i in 4: await process_frame
		await _save("sheet_%s" % kind)
		for c in holder.get_children():
			if c is MeshInstance3D:
				c.queue_free()
		await process_frame
	await _close()


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for f in ["BKN", "LOU", "SEA"]:
		var m := _fixture(f, &"rain", 2)
		var cases := [
			["HIGH procedural", false, false],
			["HIGH cover props", true, false],
			["LOW procedural", false, true],
			["LOW cover props", true, true],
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
			print("PERF %s %-18s frames %d avg %.2f ms (%.0f fps) p95 %.2f ms draw_calls %d prims %d  props %s" % [
				f, c[0], times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], calls,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), str(ps.stats()) if ps != null else "-"])
			await _close()
	Arena3D.prop_library = null
