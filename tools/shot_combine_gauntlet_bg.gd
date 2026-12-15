## Combine 2.0 Gauntlet mockup backgrounds (no HUD): the dash lane, the cone course, the sled lanes and a top-down view.
##   godot --path . --windowed --script res://tools/shot_combine_gauntlet_bg.gd -- <out dir>
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_gauntlet_bg"
var vp: SubViewport
var slice: CombineRangeSlice
var _crowd: CombineNpcCrowd


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	vp = SubViewport.new()
	vp.size = Vector2i(1600, 900)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	slice = CombineRangeSlice.new()
	slice.manual = true
	vp.add_child(slice)
	slice.hud.visible = false
	_crowd = slice.facility.npc_crowd()
	if _crowd != null:
		_crowd.lod = false
		_crowd.set_process(false)
	var b := slice.body
	b.camera.current = true
	b.camera.far = 600.0

	# Dash: sprinting down the lane past the 10 m split.
	slice.teleport(Vector2(30.5, -64), -PI * 0.5)
	b.script_input = {"move": Vector2(0, -1), "sprint": true}
	_run(1.4)
	b.look_at_point(Vector3(72, 1.0, -64))
	_run(STEP)
	await _save("bg_dash")

	# Cones: cutting round the first cone of the L.
	slice.teleport(Vector2(80.5, -58.5), PI * 0.8)
	b.script_input = {"move": Vector2(0.6, -1), "sprint": true}
	_run(0.6)
	b.look_at_point(Vector3(84, 0.3, -48))
	_run(STEP)
	await _save("bg_cones")

	# Sled: behind the sled at the start of the lane, facing the finish.
	slice.teleport(Vector2(70.5, -12), PI * 0.5)
	b.script_input = {"move": Vector2(0, -1)}
	_run(0.5)
	b.script_input = {}
	_run(0.4)
	b.look_at_point(Vector3(46, 0.6, -12))
	b.pitch = -0.12
	_run(STEP)
	await _save("bg_sled")

	# Top-down over the whole station (plus the concourse's east wall).
	var top := Camera3D.new()
	top.projection = Camera3D.PROJECTION_ORTHOGONAL
	top.size = 84.0
	top.far = 400.0
	slice.add_child(top)
	top.position = Vector3(55, 120, -38)
	top.rotation = Vector3(-PI * 0.5, 0, 0)
	top.current = true
	await _save("bg_top")
	quit(0)


func _run(secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		slice.tick(STEP)
		if _crowd != null:
			_crowd.step(STEP)
		t += STEP


func _save(file: String) -> void:
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file)
