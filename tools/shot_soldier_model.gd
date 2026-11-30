## Contact sheets of the procedural soldier: all nine animation states side by side (HIGH and LOW), seen from the front
## three-quarter, the side and the back, in the home and away kit. Models are stepped by hand, so it is deterministic.
##   godot --path . --windowed --script res://tools/shot_soldier_model.gd -- <out dir, default shots/soldier> [WxH]
## Needs a real window (not --headless).
extends SceneTree

const STATES := [&"idle", &"run", &"aim", &"crouch", &"peek", &"reload", &"hit", &"death", &"celebrate"]
## seconds each state runs before the picture (reload: mid magazine swap)
const WAIT := {&"idle": 1.2, &"run": 1.05, &"aim": 1.2, &"crouch": 1.2, &"peek": 1.2, &"reload": 0.85, &"hit": 0.6, &"death": 1.5, &"celebrate": 0.9}
const HOME := [Color(0.16, 0.36, 0.86), Color(0.95, 0.78, 0.15), Color(0.15, 0.15, 0.17)]
const AWAY := [Color(0.88, 0.2, 0.18), Color(0.93, 0.78, 0.2), Color(0.86, 0.87, 0.89)]

var _models: Array[PlaceholderSoldierModel] = []
var _cam: Camera3D


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var out := ProjectSettings.globalize_path(args[0] if args.size() > 0 else "res://shots/soldier")
	DirAccess.make_dir_recursive_absolute(out)
	var wh := (args[1] if args.size() > 1 else "1800x640").split("x")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	_world()
	for row in [["home_high", HOME, false], ["away_high", AWAY, false], ["home_low", HOME, true]]:
		_set_row(row[1], row[2])
		for view in [["back", -0.45], ["side", -PI / 2.0 - 0.1], ["front", PI - 0.45]]:
			for m in _models:
				m.rotation.y = view[1]
			for i in 4:
				await process_frame
			get_root().get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [out, row[0], view[0]])
	# close-ups (the Follow view): one soldier at a time, front three-quarter and from behind
	_set_row(HOME, false)
	for i in _models.size():
		_models[i].rotation.y = PI - 0.6
	for want in [&"aim", &"reload", &"run", &"crouch", &"celebrate", &"death"]:
		var idx := STATES.find(want)
		var mm := _models[idx]
		for other in _models:
			other.visible = other == mm
		for ang in [["a", PI - 0.6], ["b", -0.5]]:
			mm.rotation.y = ang[1]
			_cam.look_at_from_position(mm.position + Vector3(0, 2.6, 5.6), mm.position + Vector3(0, 1.3, 0), Vector3.UP)
			for k in 4:
				await process_frame
			get_root().get_viewport().get_texture().get_image().save_png("%s/close_%s_%s.png" % [out, want, ang[0]])
	for i in _models.size():
		print("%s: %d triangles" % [STATES[i], _models[i].triangle_count()])
	quit(0)


func _world() -> void:
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(200, 120)
	floor_mesh.mesh = pl
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.34, 0.36)
	floor_mesh.material_override = fm
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.12, 0.16)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	root.add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 40
	root.add_child(_cam)
	_cam.look_at_from_position(Vector3(0, 4.2, 10.5), Vector3(0, 1.0, -1.6), Vector3.UP)


func _set_row(kit: Array, low: bool) -> void:
	for m in _models:
		m.queue_free()
	_models.clear()
	for i in STATES.size():
		var m := PlaceholderSoldierModel.new()
		m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
		m.position = Vector3((i - 2) * 3.0, 0, 0) if i < 5 else Vector3((i - 7) * 3.0 + 1.5, 0, -4.0)
		root.add_child(m)
		m.set_outfit(kit[0], kit[1], kit[2])
		m.set_quality(low)
		var st: StringName = STATES[i]
		var firing := st == &"aim" or st == &"peek"
		m.set_state(st, firing, 5.0 if st == &"run" else 0.0, 0.05)
		var t := 0.0
		while t < float(WAIT[st]):
			m.advance(1.0 / 60.0)
			t += 1.0 / 60.0
		_models.append(m)
