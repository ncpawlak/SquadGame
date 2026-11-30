## Screenshots ten SoldierActors (two teams) cycling every animation state on a flat floor.
##   godot --path . --windowed --script res://tools/shot_chars.gd -- <out dir, default shots/chars> [WxH]
extends SceneTree

const STATES := ["idle", "run", "aim", "crouch", "peek", "reload", "hit", "death", "respawn", "celebrate"]
const COLORS := [Color(0.2, 0.5, 1.0), Color(1.0, 0.35, 0.2)]
const NAMES := ["VIPER", "KODA", "ASH", "NOVA", "RHINO", "ECHO", "JINX", "TANK", "MOSS", "FLUX"]

var actors: Array[SoldierActor] = []
var base: Array[Vector2] = []

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "res://shots/chars"
	out = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(out)
	var wh := args[1].split("x") if args.size() > 1 else PackedStringArray(["1280", "720"])
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	_build_world()
	for i in 5:
		for team in 2:
			var a := SoldierActor.new()
			a.callsign = NAMES[team * 5 + i]
			a.set_team_color(COLORS[team])
			root.add_child(a)
			var p := Vector2(-6.0 + i * 3.0, -3.5 if team == 0 else 3.5)
			a.snap_to(p)
			actors.append(a)
			base.append(p)
	for i in 20:
		await process_frame
	for st in STATES:
		await _run_state(st, out)
	quit(0)

func _build_world() -> void:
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
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	cam.look_at_from_position(Vector3(0, 11, 16), Vector3(0, 0.8, 0), Vector3.UP)

## Snapshot for actor i in `st` at engine tick n.
func _snap(st: String, i: int, n: int) -> Dictionary:
	var team := i % 2
	var b := base[i]
	var foe: Vector2 = base[i + (1 if team == 0 else -1)]
	var s := {"pos": b, "prev_pos": b, "hp": 100.0 - 8.0 * (i % 5) * 2.0, "alive": true, "posture": &"advancing",
		"reload_ticks": 0, "firing": false, "target_pos": Vector2.INF, "hit_recently": false}
	match st:
		"run":
			var from := b + Vector2(3.0 * (n - 1), 0)
			s["prev_pos"] = from
			s["pos"] = from + Vector2(3.0, 0)
			s["posture"] = &"bounding"
		"aim":
			s["firing"] = true
			s["target_pos"] = foe
			s["posture"] = &"point"
		"crouch":
			s["posture"] = &"ducked"
			s["target_pos"] = foe
		"peek":
			s["posture"] = &"peeking"
			s["firing"] = true
			s["target_pos"] = foe
		"reload":
			s["reload_ticks"] = 4
		"hit":
			s["hit_recently"] = n >= 1
		"death", "respawn":
			s["alive"] = false if st == "death" or n < 2 else true
			s["hp"] = 0.0 if not s["alive"] else 100.0
	return s

func _run_state(st: String, out: String) -> void:
	for i in actors.size():
		actors[i].celebrating = false
		actors[i].snap_to(base[i])
		actors[i].push_snapshot(_snap("idle", i, 0))
	for f in 20:
		await process_frame
	var tick := 0
	var elapsed := 0.0
	var shot_at: float = {"idle": 0.4, "run": 1.4, "aim": 1.1, "crouch": 1.0, "peek": 1.1, "reload": 1.0, "hit": 0.75, "death": 1.2, "respawn": 1.6, "celebrate": 1.4}[st]
	var last := Time.get_ticks_msec()
	while elapsed < shot_at:
		var due := int(elapsed / 0.5)
		if due >= tick:
			for i in actors.size():
				actors[i].celebrating = st == "celebrate"
				actors[i].push_snapshot(_snap(st, i, tick))
			tick += 1
		await process_frame
		var now := Time.get_ticks_msec()
		elapsed += (now - last) / 1000.0
		last = now
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, st])
	var states: Array = []
	for a in actors:
		states.append(a.state)
	print("%s -> %s" % [st, states])
