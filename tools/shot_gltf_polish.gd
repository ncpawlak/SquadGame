## Contact sheets of the live soldier (SoldierActor with the base-body GltfSoldierModel in a match kit) for checking the
## foot plant and the death falls:
##   run_<gait>.png       side-on frames of him crossing a 0.5 m grid at sim speed under a fixed camera;
##   run_<gait>_toes.png  each toe's ground contacts over 0.8 s drawn on the grid (left yellow, right magenta): a planted
##                        toe prints one dot, a sliding one a streak; the mean planted-toe slip is printed;
##   death_<from>.png     frames of the fall after a killing shot from a shooter (red post) in front, behind or on a
##                        flank; he should fall away from the post.
##   godot --path . --windowed --fixed-fps 60 --script res://tools/shot_gltf_polish.gd -- <out dir> [run|death]
## Frame-driven (--fixed-fps 60 makes every frame 1/60 s, so the animation player and the actor step together).
## Needs a real window (not --headless).
extends SceneTree

const W := 420
const H := 300
const DT := 1.0 / 60.0
const KIT := [Color("#102A43"), Color("#00B8B0"), Color(0.15, 0.15, 0.17)]
## name: [sim speed m/s, posture]
const RUNS := {"walk": [1.2, &"advancing"], "run": [2.2, &"advancing"], "sprint": [3.4, &"bounding"]}
const RUN_TIMES := [0.0, 0.1, 0.2, 0.3, 0.4, 0.5]
## name: [shooter position (he stands at the origin facing +x), headshot]
const DEATHS := {
	"front": [Vector2(6, 0), false], "back": [Vector2(-6, 0), false],
	"his_left": [Vector2(0, -6), false], "his_right": [Vector2(0, 6), false],
	"front_headshot": [Vector2(6, 0), true], "back_headshot": [Vector2(-6, 0), true],
}
const DEATH_TIMES := [0.15, 0.4, 0.7, 1.1, 1.6, 2.6]

var _cam: Camera3D
var _out := ""
var _tick := 0.0      # seconds since the last snapshot
var _n := 0           # snapshots pushed


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	_out = ProjectSettings.globalize_path(args[0] if args.size() > 0 else "res://shots/gltf_polish")
	var only: String = args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(_out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(W, H))
	var l := SoldierLoadout.new()
	for id in SoldierLook3D.KIT + ["headset_shell", "pants_multicam_straight", "shirt_combat_sleeve_rolled_L",
			"shirt_combat_sleeve_rolled_R"]:
		if PartCatalog.get_part(StringName(id)) != null:
			l.equip(id)
	GltfSoldierModel.default_loadout = l
	_world()
	if only == "" or only == "run":
		for n in RUNS:
			await _run(n, RUNS[n][0], RUNS[n][1])
	if only == "" or only == "death":
		for n in DEATHS:
			await _death(n, DEATHS[n][0], DEATHS[n][1])
	quit(0)


func _world() -> void:
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	img.fill(Color(0.34, 0.36, 0.38))
	for i in 256:
		for k in 4:
			img.set_pixel(k, i, Color(0.9, 0.9, 0.9))
			img.set_pixel(i, k, Color(0.9, 0.9, 0.9))
	img.generate_mipmaps()
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(80, 80)
	floor_mesh.mesh = pl
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ImageTexture.create_from_image(img)
	fm.uv1_scale = Vector3(160, 160, 1)   # 0.5 m squares
	floor_mesh.material_override = fm
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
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
	root.add_child(_cam)


func _actor() -> SoldierActor:
	var a := SoldierActor.new()
	a.ragdoll_fx = false
	root.add_child(a)
	a.set_outfit(KIT[0], KIT[1], KIT[2])
	a.update_lod(Vector3.ZERO, 0)
	a.snap_to(Vector2.ZERO)
	_tick = 0.0
	_n = 0
	return a


## Runs `secs` of frames; every engine tick pushes `snap` with, when `speed` > 0, him `speed` m/s further along +x.
func _frames(a: SoldierActor, secs: float, snap: Dictionary, speed := 0.0) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		if _tick >= a.tick_seconds - 0.0001:
			_tick = 0.0
			_n += 1
			var s := snap.duplicate()
			if speed > 0.0:
				var p := Vector2(speed * a.tick_seconds * _n, 0)
				s["pos"] = p
				s["prev_pos"] = p - Vector2(speed * a.tick_seconds, 0)
			a.push_snapshot(s)
		await process_frame
		_tick += DT
		t += DT


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	_tick += DT
	var img := root.get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _run(name: String, speed: float, posture: StringName) -> void:
	var a := _actor()
	var snap := {"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": posture}
	a.push_snapshot(snap)
	await _frames(a, 2.0, snap, speed)
	# fixed camera, side-on from +z, framing him and the grid
	var c := a.position + Vector3(speed * 0.25, 1.15, 0)
	_cam.size = 2.7
	_cam.look_at_from_position(c + Vector3(0, 0.5, 6), c, Vector3.UP)
	var sheet := Image.create(W * RUN_TIMES.size(), H, false, Image.FORMAT_RGBA8)
	var t := 0.0
	for k in RUN_TIMES.size():
		await _frames(a, float(RUN_TIMES[k]) - t, snap, speed)
		t = float(RUN_TIMES[k])
		var img := await _grab()
		sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), W), mini(img.get_height(), H)), Vector2i(k * W, 0))
	sheet.save_png("%s/run_%s.png" % [_out, name])
	# toe trail: each toe's world position (post-modifier, read in skeleton_updated) every frame for 0.8 s while it is
	# on the ground
	var skel: Skeleton3D = a.model.get("_skel")
	var toes := [skel.find_bone("mixamorig_LeftToeBase"), skel.find_bone("mixamorig_RightToeBase")]
	var now := [Vector3.INF, Vector3.INF]
	var read := func() -> void:
		for i in 2:
			now[i] = skel.global_transform * skel.get_bone_global_pose(toes[i]).origin
	skel.skeleton_updated.connect(read)
	var trail := [[], []]
	for k in 48:
		await _frames(a, DT, snap, speed)
		for i in 2:
			trail[i].append(now[i])
	skel.skeleton_updated.disconnect(read)
	# on the ground = within 2.5 cm of the lowest the toe got (the swing toe skims a few cm higher)
	var floor_y := INF
	for i in 2:
		for p in trail[i]:
			floor_y = minf(floor_y, p.y)
	var dots := []
	var slip := 0.0
	var n := 0
	for i in 2:
		for k in trail[i].size():
			var p: Vector3 = trail[i][k]
			if p.y >= floor_y + 0.025:
				continue
			dots.append([i, p])
			var q: Vector3 = trail[i][k - 1] if k > 0 else Vector3.INF
			if q.y < floor_y + 0.025:
				slip += Vector2(p.x - q.x, p.z - q.z).length() / DT
				n += 1
	var lo := INF
	var hi := -INF
	for d in dots:
		lo = minf(lo, d[1].x)
		hi = maxf(hi, d[1].x)
	var f := Vector3((lo + hi) * 0.5, 0.35, 0)
	_cam.size = maxf(hi - lo + 0.8, 1.6) * float(H) / float(W)
	_cam.look_at_from_position(f + Vector3(0, 0.25, 6), f, Vector3.UP)
	var frame: Image = await _grab()
	var size := Vector2(root.get_viewport().get_visible_rect().size)
	for d in dots:
		var s := _cam.unproject_position(d[1]) * Vector2(frame.get_width(), frame.get_height()) / size
		var col := Color(1, 0.9, 0) if d[0] == 0 else Color(1, 0, 0.9)
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var px := int(s.x) + dx
				var py := int(s.y) + dy
				if px >= 0 and py >= 0 and px < frame.get_width() and py < frame.get_height():
					frame.set_pixel(px, py, col)
	frame.save_png("%s/run_%s_toes.png" % [_out, name])
	print("run_%s: %.1f m/s, clip %s, planted-toe slip %.2f m/s over %d samples" % [name, speed,
			a.model.get("_legs_clip") if float(a.model.leg_layer()[0]) > 0.0 else a.model.get("_clip"), slip / maxf(n, 1), n])
	a.queue_free()
	await process_frame


func _death(name: String, shooter: Vector2, head: bool) -> void:
	var a := _actor()
	var post := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.06
	cm.height = 2.2
	post.mesh = cm
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.9, 0.1, 0.1)
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	post.material_override = pm
	root.add_child(post)
	# the post stands 2.5 m out toward the shooter, so it is in frame
	var d := shooter.normalized() * 2.5
	post.position = Vector3(d.x, 1.1, d.y)
	var live := {"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"advancing", "target_pos": Vector2(10, 0)}
	a.push_snapshot(live)
	await _frames(a, 1.0, live)
	a.notify_kill(shooter, head)
	var dead := live.duplicate()
	dead["alive"] = false
	a.push_snapshot(dead)
	_tick = 0.0
	# side-on (from +z) for shots from in front or behind, from behind him (-x) for the flanks
	var side := absf(shooter.x) > absf(shooter.y)
	_cam.size = 3.6
	var focus := Vector3(0, 0.9, 0)
	_cam.look_at_from_position(focus + (Vector3(0, 0.8, 8) if side else Vector3(-8, 0.8, 0)), focus, Vector3.UP)
	var sheet := Image.create(W * DEATH_TIMES.size(), H, false, Image.FORMAT_RGBA8)
	var t := 0.0
	for k in DEATH_TIMES.size():
		await _frames(a, float(DEATH_TIMES[k]) - t, dead)
		t = float(DEATH_TIMES[k])
		var img := await _grab()
		sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), W), mini(img.get_height(), H)), Vector2i(k * W, 0))
	sheet.save_png("%s/death_%s.png" % [_out, name])
	print("death_%s: %s" % [name, a.model.get("_clip")])
	a.queue_free()
	post.queue_free()
	await process_frame
