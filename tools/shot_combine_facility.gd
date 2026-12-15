## Combine 2.0 facility grey-box screenshots: a top-down plan of the whole Combine Center (loops drawn), an oblique
## overview, the concourse (high and at eye level) and one shot per station from its data `shot` camera.
##   godot --path . --windowed --script res://tools/shot_combine_facility.gd -- <out dir> [WxH] [noloops]
## Needs a real window (not --headless). Output: <out dir>/combine_*.png
extends SceneTree

var out := "shots/combine_facility"
var size := Vector2i(1600, 1000)
var loops := true


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	if args.size() > 1 and "x" in args[1]:
		var wh := args[1].split("x")
		size = Vector2i(int(wh[0]), int(wh[1]))
	loops = not ("noloops" in args)
	DirAccess.make_dir_recursive_absolute(out)
	var vp := SubViewport.new()
	vp.size = size
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	CombineFacility.add_environment(vp)
	var facility := CombineFacility.create(loops)
	vp.add_child(facility)
	var cam := Camera3D.new()
	cam.far = 900.0
	vp.add_child(cam)
	cam.current = true
	# Top-down plan, north (-Z) up.
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = 176.0
	cam.position = Vector3(6, 250, 0)
	cam.look_at(Vector3(6, 0, 0), Vector3(0, 0, -1))
	await _save(vp, "combine_00_top_down")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 55.0
	await _shot(vp, cam, "combine_01_overview", Vector3(6, 125, 175), Vector3(6, 0, 4))
	var con := CombineStations.concourse()
	await _shot(vp, cam, "combine_02_concourse", con["shot"]["eye"], con["shot"]["look"])
	cam.fov = 70.0
	await _shot(vp, cam, "combine_03_concourse_eye", Vector3(-12, 1.65, 11), Vector3(8, 1.2, -16))
	cam.fov = 55.0
	var i := 4
	for s in CombineStations.all():
		await _shot(vp, cam, "combine_%02d_%s" % [i, s["id"]], s["shot"]["eye"], s["shot"]["look"])
		i += 1
	cam.fov = 70.0
	await _shot(vp, cam, "combine_%02d_range_firing_line" % i, Vector3(-48, 1.65, -11.5), Vector3(-48, 1.2, -40))
	await _shot(vp, cam, "combine_%02d_hill_attack" % (i + 1), Vector3(34, 1.65, 6), Vector3(56, 3.5, 32))
	quit(0)


func _shot(vp: SubViewport, cam: Camera3D, file: String, eye: Vector3, look: Vector3) -> void:
	cam.position = eye
	cam.look_at(look)
	await _save(vp, file)


func _save(vp: SubViewport, file: String) -> void:
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file, " ", img.get_size())
