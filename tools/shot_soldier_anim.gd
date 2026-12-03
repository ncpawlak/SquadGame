## Animation contact sheets of the procedural soldier: one PNG per animation with several frames over time, seen from a
## side-on camera (the soldier faces the right of the picture). Deaths come from the front, back, either flank and as
## headshots, with the authored fall (`_authored`) and with the physics ragdoll (`_ragdoll`).
##   godot --path . --windowed --script res://tools/shot_soldier_anim.gd -- <out dir, default shots/soldier_anim> [name filter]
## The soldier is the v2 model at HERO detail (pass `old` as the last argument for the placeholder fallback).
## Needs a real window (not --headless).
extends SceneTree

const W := 330
const H := 420
const HOME := [Color(0.16, 0.36, 0.86), Color(0.95, 0.78, 0.15), Color(0.15, 0.15, 0.17)]

## name: [state, firing, speed, hint, frame times (seconds), lead-in state]
const ANIMS := {
	"idle": [&"idle", false, 0.0, {}, [0.2, 0.9, 1.6, 2.3]],
	"walk": [&"walk", false, 1.2, {"move": Vector2(0, -1)}, [0.3, 0.45, 0.6, 0.75, 0.9, 1.05]],
	"run": [&"run", false, 2.4, {"move": Vector2(0, -1)}, [0.4, 0.5, 0.6, 0.7, 0.8, 0.9]],
	"sprint": [&"sprint", false, 3.4, {"move": Vector2(0, -1)}, [0.5, 0.58, 0.66, 0.74, 0.82, 0.9]],
	"strafe_right_shooting": [&"run", true, 2.0, {"move": Vector2(1, 0)}, [0.4, 0.5, 0.6, 0.7, 0.8, 0.9]],
	"backpedal_shooting": [&"walk", true, 1.4, {"move": Vector2(0, 1)}, [0.4, 0.55, 0.7, 0.85, 1.0, 1.15]],
	"aim": [&"aim", true, 0.0, {"aim": Vector3(-0.2, 0.0, -1.0)}, [0.3, 0.5, 0.7, 0.9]],
	"crouch_transition": [&"crouch", false, 0.0, {}, [0.05, 0.15, 0.25, 0.4, 0.7, 1.2]],
	"peek_over_low_cover": [&"peek", true, 0.0, {"over": true, "lean_side": 1.0}, [0.05, 0.15, 0.3, 0.5, 0.9]],
	"peek_lean_left": [&"peek", true, 0.0, {"over": false, "lean_side": -1.0}, [0.05, 0.15, 0.3, 0.5, 0.9]],
	"peek_lean_right": [&"peek", true, 0.0, {"over": false, "lean_side": 1.0}, [0.05, 0.15, 0.3, 0.5, 0.9]],
	"reload": [&"reload", false, 0.0, {}, [0.1, 0.3, 0.5, 0.7, 0.9, 1.1, 1.3, 1.6]],
	"reload_seen_from_left": [&"reload", false, 0.0, {"flip": true}, [0.1, 0.3, 0.5, 0.7, 0.9, 1.1, 1.3, 1.6]],
	"hit": [&"hit", false, 0.0, {}, [0.05, 0.12, 0.2, 0.3, 0.45]],
	"celebrate": [&"celebrate", false, 0.0, {}, [0.3, 0.45, 0.6, 0.75, 0.9]],
}
## name: [shot direction in the model's frame (x right, y back), headshot, camera yaw]
const DEATHS := {
	"death_front": [Vector2(0, 1), false, 0.0],
	"death_back": [Vector2(0, -1), false, 0.0],
	"death_flank_left": [Vector2(1, 0), false, 1.5708],
	"death_flank_right": [Vector2(-1, 0), false, 1.5708],
	"death_headshot_front": [Vector2(0, 1), true, 0.0],
	"death_headshot_back": [Vector2(0, -1), true, 0.0],
}
const DEATH_TIMES := [0.1, 0.25, 0.4, 0.6, 0.8, 1.1, 1.6, 2.6, 3.7]

var _cam: Camera3D
var _out := ""


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	_out = ProjectSettings.globalize_path(args[0] if args.size() > 0 else "res://shots/soldier_anim")
	var only: String = args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(_out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(W, H))
	_world()
	for n in ANIMS:
		if only != "" and not n.contains(only):
			continue
		var a: Array = ANIMS[n]
		await _sheet(n, a[0], a[1], a[2], a[3], a[4], false, Vector2(0, 1), false, 0.0)
	for n in DEATHS:
		for rag in [false, true]:
			var nm: String = n + ("_ragdoll" if rag else "_authored")
			if only != "" and not nm.contains(only):
				continue
			var d: Array = DEATHS[n]
			await _sheet(nm, &"death", false, 0.0, {}, DEATH_TIMES, rag, d[0], d[1], d[2])
	quit(0)


func _world() -> void:
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(80, 80)
	floor_mesh.mesh = pl
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.34, 0.36)
	floor_mesh.material_override = fm
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.12, 0.16)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	root.add_child(env)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = 4.6
	root.add_child(_cam)


func _sheet(name: String, state: StringName, firing: bool, speed: float, hint: Dictionary, times: Array,
		ragdoll: bool, shot: Vector2, head: bool, cam_yaw: float) -> void:
	var m: PlaceholderSoldierModel = PlaceholderSoldierModel.new() if OS.get_cmdline_user_args().has("old") else SoldierV2Model.create(SoldierV2Parts.HERO)
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	root.add_child(m)
	m.set_outfit(HOME[0], HOME[1], HOME[2])
	# camera: side-on (soldier faces screen right), or from the front for the flank falls
	var from := Vector3(-10 if hint.has("flip") else 10, 1.5, 0) if cam_yaw == 0.0 else Vector3(0, 1.5, 10)
	var zoom := OS.get_cmdline_user_args().has("zoom")
	_cam.size = 2.5 if zoom else 4.6
	var focus := Vector3(0, 1.75 if zoom else 1.4, 0)
	if state == &"death":
		focus = Vector3(shot.x * 0.7, 0.9, shot.y * 0.7)
		from += Vector3(0, 0, focus.z) if cam_yaw == 0.0 else Vector3(focus.x, 0, 0)
	_cam.look_at_from_position(from, focus, Vector3.UP)
	m.set_hint(hint)
	if state == &"crouch":
		m.set_state(&"idle", false, 0.0, 0.1)
		for i in 30:
			m.advance(1.0 / 60.0)
	if state == &"death":
		m.set_state(&"idle", false, 0.0, 0.1)
		for i in 30:
			m.advance(1.0 / 60.0)
		m.begin_death(shot, head, ragdoll)
	m.set_state(state, firing, speed, 0.2)
	var sheet := Image.create(W * times.size() / 1, H, false, Image.FORMAT_RGBA8)
	# Size the capture window to one frame; every picture is placed side by side.
	var t := 0.0
	var step := 1.0 / 60.0
	for k in times.size():
		while t < float(times[k]):
			m.advance(step)
			t += step
			if ragdoll:
				await physics_frame
		await process_frame
		await process_frame
		var img := root.get_viewport().get_texture().get_image()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), W), mini(img.get_height(), H)), Vector2i(k * W, 0))
	sheet.save_png("%s/%s.png" % [_out, name])
	print("%s -> %d frames, tris %d" % [name, times.size(), m.triangle_count()])
	m.queue_free()
	await process_frame
