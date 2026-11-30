## Soldier moving toward, away from, left and right of an enemy while firing (and a diagonal, and one running away with
## nothing to shoot): top-down row and oblique row, 5 frames each. The red post is the enemy; the soldier must keep the rifle
## on it whatever way his legs go.
##   godot --path . --windowed --script res://tools/shot_soldier_aim.gd -- <out dir, default shots/soldier_aim>
## Needs a real window (not --headless).
extends SceneTree

const W := 360
const H := 360
const TARGET := Vector2(0, -14)
const CASES := {
	"toward": [Vector2(0, -1), true, &"advancing"],
	"away": [Vector2(0, 1), true, &"advancing"],
	"left": [Vector2(-1, 0), true, &"advancing"],
	"right": [Vector2(1, 0), true, &"advancing"],
	"diag_back_right": [Vector2(1, 1), true, &"advancing"],
	"fleeing_no_shot": [Vector2(0, 1), false, &"falling back"],
}

var _cam: Camera3D
var _post: MeshInstance3D


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var out := ProjectSettings.globalize_path(args[0] if args.size() > 0 else "res://shots/soldier_aim")
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(W, H))
	_world()
	for n in CASES:
		await _sheet(out, n, CASES[n][0], CASES[n][1], CASES[n][2])
	quit(0)


func _world() -> void:
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(100, 100)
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
	root.add_child(_cam)
	_post = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 3.0, 0.6)
	_post.mesh = bm
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.9, 0.1, 0.1)
	_post.material_override = pm
	_post.position = Vector3(TARGET.x, 1.5, TARGET.y)
	root.add_child(_post)


func _sheet(out: String, name: String, d: Vector2, firing: bool, posture: StringName) -> void:
	var a := SoldierActor.new()
	root.add_child(a)
	a.set_outfit(Color(0.16, 0.36, 0.86), Color(0.95, 0.78, 0.15), Color(0.15, 0.15, 0.17))
	a.show_nameplate = false
	a.ragdoll_fx = false
	var start := Vector2(0, 0) if d.y <= 0 else Vector2(0, -2)
	a.snap_to(start)
	var step := 1.0 if posture != &"falling back" else 1.3
	var sheet := Image.create(W * 5, H * 2, false, Image.FORMAT_RGBA8)
	var frame := 0
	for tick in 9:
		var from := start + d.normalized() * step * tick
		a.push_snapshot({"pos": from + d.normalized() * step, "prev_pos": from, "posture": posture, "firing": firing,
			"target_pos": TARGET if firing else Vector2.INF, "aim_pos": TARGET})
		for f in 30:
			a._process(1.0 / 60.0)
			if tick >= 3 and tick <= 7 and f == 15:
				for view in 2:
					var p := a.position
					if view == 0:
						_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
						_cam.size = 7.0
						_cam.look_at_from_position(p + Vector3(0, 12, 0.01), p, Vector3.UP)
					else:
						_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
						_cam.fov = 40
						_cam.look_at_from_position(p + Vector3(4.5, 3.5, 6.0), p + Vector3(0, 1.2, 0), Vector3.UP)
					await process_frame
					await process_frame
					var img := root.get_viewport().get_texture().get_image()
					if img.get_format() != Image.FORMAT_RGBA8:
						img.convert(Image.FORMAT_RGBA8)
					sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), W), mini(img.get_height(), H)), Vector2i((tick - 3) * W, view * H))
	sheet.save_png("%s/%s.png" % [out, name])
	print("%s: state %s" % [name, a.state])
	a.queue_free()
	await process_frame
