## Combine 2.0 Gauntlet grey-box shots (no HUD): station overview, cone course (one cone tipped) and the push sled.
##   godot --path . --windowed --script res://tools/shot_combine_gauntlet_greybox.gd -- <out dir>
extends SceneTree

var out := "shots/combine_gauntlet_greybox"
var vp: SubViewport
var slice: CombineRangeSlice
var cam: Camera3D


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
	slice.teleport(Vector2(-20, 20), 0.0)   # park the player out of frame
	cam = Camera3D.new()
	cam.far = 600.0
	slice.add_child(cam)
	cam.current = true
	var f := slice.facility
	var cones := f.cones(&"gauntlet")
	print("cones ", cones.size(), " sled ", f.sled(&"gauntlet") != null)

	await _shot("gb_overview", Vector3(14, 30, 6), Vector3(58, 0, -38))
	await _shot("gb_course", Vector3(72, 11, -67), Vector3(83, 0, -42))
	CombineGauntletProps.tip_cone(cones[4], Vector3(78, 0, -44))
	await _wait(0.5)
	await _shot("gb_cones", Vector3(87, 2.6, -63), Vector3(82, 0, -40))
	cam.fov = 45.0
	await _shot("gb_sled", Vector3(69.4, 1.5, -10.3), Vector3(67, 0.5, -12))
	await _shot("gb_sled_side", Vector3(66.6, 1.1, -9.4), Vector3(67, 0.45, -12))
	quit(0)


func _shot(file: String, eye: Vector3, look: Vector3) -> void:
	cam.position = eye
	cam.look_at(look)
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png("%s/%s.png" % [out, file])
	print("saved ", file)


func _wait(secs: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < secs * 1000.0:
		await process_frame
