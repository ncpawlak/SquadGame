## Close-ups of every Meshy prop (PropsMeshy.PACK) through the real viewer, on the first field that has that kind:
## textured pack vs the procedural one, HIGH and LOW quality. An `add` entry is shot on its own (the kind's
## procedural variants removed) so the close-up shows it. Optional kinds (comma separated) limit the run.
##   godot --path . --windowed --script res://tools/shot_props_meshy.gd -- <out dir> [kinds]
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/props_meshy"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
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
	var fields: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/fields.json"))
	var done := {}
	var only: PackedStringArray = args[1].split(",") if args.size() > 1 else PackedStringArray()
	for e: Dictionary in PropsMeshy.PACK:
		var kind := String(e["kind"])
		if done.has(kind) or (not only.is_empty() and kind not in only):
			continue
		done[kind] = true
		var hit := _find(fields, kind)
		if hit.is_empty():
			print("no field has ", kind)
			continue
		for variant in ["procedural", "meshy"]:
			for low in [false, true]:
				Arena3D.prop_library = ProceduralProps.library()
				if variant == "meshy":
					if e.get("add", false):
						Arena3D.prop_library.clear(e["kind"])
					PropsMeshy.over(Arena3D.prop_library)
				await _open(hit["field"], low)
				await _closeup(hit["pos"], "%s_%s_%s_%s" % [kind, hit["field"], variant, "low" if low else "high"],
					2.5 if kind == "wall" else 1.0)
				await _close()
				Arena3D.prop_library = null
	quit(0)


func _find(fields: Dictionary, kind: String) -> Dictionary:
	for abbrev: String in fields:
		if _team(abbrev) == null:
			continue
		for p in (fields[abbrev] as Dictionary).get("props", []):
			if p["k"] == kind:
				return {"field": abbrev, "pos": Vector3(p["x"], 0.0, p["y"])}
	return {}


func _team(abbrev: String) -> Team:
	for t: Team in hub.season.league.teams:
		if t.abbrev == abbrev:
			return t
	return null


func _open(abbrev: String, low: bool) -> void:
	var m := ScheduledMatch.new()
	m.home = _team(abbrev)
	m.away = _team("CHI" if abbrev != "CHI" else "IND")
	for s in range(1, 20000):
		m.match_seed = s
		if m.weather().is_clear():
			break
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


func _closeup(p: Vector3, name: String, dist := 1.0) -> void:
	var cam := Camera3D.new()
	viewer._world.add_child(cam)
	cam.fov = 50.0
	cam.look_at_from_position(p + Vector3(2.6, 1.7, 3.4) * dist, p + Vector3(0, 0.5 * dist, 0), Vector3.UP)
	cam.current = true
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)
	cam.current = false
	viewer.cam.camera.current = true
	cam.queue_free()
