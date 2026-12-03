## Renders BroadcastCamera over a placeholder floor and saves screenshots per mode into shots/camera/.
##   godot --path . --script res://tools/shot_camera.gd -- [out dir]      (needs a display, not --headless)
extends SceneTree

const Cam := preload("res://scripts/ui/franchise/cam/broadcast_camera.gd")
const Scn := preload("res://tools/cam_scenario.gd")
const DT := 1.0 / 60.0
## [label, mode, aspect, sample times]
const RUNS := [
	["broadcast", Cam.Mode.BROADCAST, 16.0 / 9.0, [4.0, 14.0, 22.0, 30.0, 40.0, 45.0, 55.0]],
	["broadcast_21x9", Cam.Mode.BROADCAST, 21.0 / 9.0, [4.0, 14.0, 30.0, 45.0, 55.0]],
	["tactical", Cam.Mode.TACTICAL, 16.0 / 9.0, [4.0, 30.0]],
	["tactical_21x9", Cam.Mode.TACTICAL, 21.0 / 9.0, [30.0]],
	["follow", Cam.Mode.FOLLOW, 16.0 / 9.0, [4.0, 14.0, 30.0, 44.0]],
	["cinematic", Cam.Mode.CINEMATIC, 16.0 / 9.0, [29.0, 31.0, 31.6, 32.4, 34.0, 36.0, 39.0]],
]
const H := 720

var out_dir := "res://shots/camera"
var vp: SubViewport
var soldiers_root: Node3D
var cam: Node3D

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	_run.call_deferred()

func _build_world(aspect: float) -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(int(H * aspect), H)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.08, 0.09, 0.11)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.75, 0.85)
	e.ambient_light_energy = 0.6
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	# floor with a 10 m checker, hill, start zones
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(110, 70)
	floor_mi.mesh = pm
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(0.30, 0.32, 0.30)); img.set_pixel(1, 1, Color(0.30, 0.32, 0.30))
	img.set_pixel(1, 0, Color(0.36, 0.38, 0.36)); img.set_pixel(0, 1, Color(0.36, 0.38, 0.36))
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ImageTexture.create_from_image(img)
	fm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	fm.uv1_scale = Vector3(110.0 / 10.0, 70.0 / 10.0, 1)
	fm.uv1_offset = Vector3(0, 0, 0)
	floor_mi.material_override = fm
	vp.add_child(floor_mi)
	_box(Vector3(0, 0.05, 0), Vector3(10, 0.1, 10), Color(0.9, 0.8, 0.2))
	_box(Vector3(-41.5, 0.05, 0), Vector3(13, 0.1, 60), Color(0.2, 0.35, 0.8))
	_box(Vector3(41.5, 0.05, 0), Vector3(13, 0.1, 60), Color(0.8, 0.25, 0.2))
	# field border walls and a few cover boxes (mirrored)
	for q in [Vector2(-30, -13), Vector2(-14, -6), Vector2(-12, -22), Vector2(-22, -2.5), Vector2(0, -9)]:
		_box(Vector3(q.x, 1.0, q.y), Vector3(2.5, 2.0, 2.5), Color(0.5, 0.5, 0.55))
		_box(Vector3(-q.x, 1.0, -q.y), Vector3(2.5, 2.0, 2.5), Color(0.5, 0.5, 0.55))
	_box(Vector3(0, 1.0, -30.5), Vector3(97, 2.0, 1), Color(0.25, 0.25, 0.28))
	_box(Vector3(0, 1.0, 30.5), Vector3(97, 2.0, 1), Color(0.25, 0.25, 0.28))
	_box(Vector3(-48.5, 1.0, 0), Vector3(1, 2.0, 62), Color(0.25, 0.25, 0.28))
	_box(Vector3(48.5, 1.0, 0), Vector3(1, 2.0, 62), Color(0.25, 0.25, 0.28))
	soldiers_root = Node3D.new()
	vp.add_child(soldiers_root)
	for i in 10:
		var mi := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.4
		cm.height = 1.8
		mi.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.3, 0.55, 1.0) if i < 5 else Color(1.0, 0.4, 0.3)
		mi.material_override = m
		soldiers_root.add_child(mi)
	cam = Cam.new()
	cam.aspect_override = aspect
	vp.add_child(cam)
	cam.setup(Scn.BOUNDS, Scn.HILL)
	cam.camera.current = true

func _box(pos: Vector3, size: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	mi.material_override = m
	vp.add_child(mi)

func _place(sl: Array, follow_id: int) -> void:
	for i in 10:
		var sd: Dictionary = sl[i]
		var mi: MeshInstance3D = soldiers_root.get_child(i)
		mi.position = Vector3(sd.pos.x, 0.9, sd.pos.y)
		mi.visible = true
		var m: StandardMaterial3D = mi.material_override
		var base := Color(0.3, 0.55, 1.0) if i < 5 else Color(1.0, 0.4, 0.3)
		if not sd.alive:
			mi.rotation_degrees = Vector3(0, 0, 90)
			mi.position.y = 0.4
			base = base.darkened(0.6)
		else:
			mi.rotation_degrees = Vector3.ZERO
			if sd.firing:
				base = base.lightened(0.5)
		if i == follow_id:
			base = Color(1, 1, 0.3)
		m.albedo_color = base

func _run() -> void:
	for run in RUNS:
		var label: String = run[0]
		var mode: int = run[1]
		var aspect: float = run[2]
		var times: Array = run[3]
		_build_world(aspect)
		cam.set_mode(mode)
		if mode == Cam.Mode.FOLLOW:
			cam.follow(3)
		var t := 0.0
		var ti := 0
		var tmax: float = times.back()
		while t <= tmax + 0.001 and ti < times.size():
			var sl := Scn.soldiers_at(t)
			for ev in Scn.events_between(t - DT, t):
				cam.notify_event(ev[0], ev[1])
			cam.update(DT, sl)
			t += DT
			if ti < times.size() and t >= float(times[ti]):
				_place(sl, 3 if mode == Cam.Mode.FOLLOW else -1)
				await process_frame
				await process_frame
				var path := "%s/%s_t%05.1f.png" % [out_dir, label, times[ti]]
				vp.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
				print("saved ", path, "  state ", cam.get_state())
				ti += 1
		vp.queue_free()
		await process_frame
	quit(0)
