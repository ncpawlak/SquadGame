## Combine 2.0 Gauntlet screenshots (CombineGauntletSlice + the facility HUD + CombineGauntletHud), played on a fixed clock:
##   gauntlet_01 the approach card at the entry   gauntlet_02 inside: doors sealed, steps, coach briefing
##   gauntlet_03 the course from above with the prospects running it   gauntlet_04 in the stance on the mark
##   gauntlet_05 the dash HUD mid-sprint   gauntlet_05b/05c a same-foot stumble (shoulder, side)
##   gauntlet_06 the cone course HUD on the weave (a cone clipped)
##   gauntlet_07 the sled push HUD   gauntlet_08 the sled push from the side   gauntlet_09 the scout card
##   gauntlet_10 the pause menu
##   godot --path . --windowed --script res://tools/shot_combine_gauntlet.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/gauntlet_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_gauntlet"
var size := Vector2i(1600, 900)
var slice: CombineGauntletSlice
var vp: SubViewport
var _crowd: CombineNpcCrowd


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	if args.size() > 1 and "x" in args[1]:
		var wh := args[1].split("x")
		size = Vector2i(int(wh[0]), int(wh[1]))
	DirAccess.make_dir_recursive_absolute(out)
	# PilotBody.move_and_slide moves by the engine's delta, not ours: pin both to STEP.
	Engine.physics_ticks_per_second = 30
	Engine.max_fps = 30
	vp = SubViewport.new()
	vp.size = size
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	slice = CombineGauntletSlice.new()
	slice.manual = true
	slice.spawn_npcs = not ("nonpcs" in args)
	vp.add_child(slice)
	_crowd = slice.facility.npc_crowd()
	if _crowd != null:
		_crowd.lod = false
		_crowd.set_process(false)
	var cam := slice.body.camera
	cam.current = true
	cam.far = 600.0
	var b := slice.body
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 55.0
	slice.add_child(free)

	# 1. The approach card at the Gauntlet's entry.
	var e := slice.anchor2("entry_gate")
	slice.teleport(e + CombineStations.inward(e) * 2.2, deg_to_rad(90.0))
	_run(STEP)
	b.look_at_point(Vector3(e.x, 1.6, e.y))
	_run(0.1)
	await _save("gauntlet_01_approach_card")

	# 2. In: the doors seal, the coach briefs, the steps list.
	slice.approach_enter(false)
	_run(CombineGauntletSlice.BEAT_SECS + STEP)
	b.look_at_point(Vector3(23.5, 1.2, -30))
	b.pitch = -0.12
	_run(0.1)
	await _save("gauntlet_02_inside_briefing")
	slice.hud.briefing.visible = false

	# 3. The course from above, the prospects running it while he is off the mark.
	_run(6.0)
	free.position = Vector3(40, 26, -2)
	free.look_at(Vector3(62, 0, -38))
	free.current = true
	await _save("gauntlet_03_course_overview")
	free.current = false
	cam.current = true

	# 4. On the mark, down in the stance: SET, the foot pads dimmed until GO.
	slice.teleport(slice.anchor2("start_mark"), -PI * 0.5)
	_run(STEP)
	slice.interact()
	slice.go_in = 99.0   # hold the GO call for the shot
	b.yaw = -PI * 0.5 + 0.5
	b.pitch = -0.15
	_run(2.0)
	await _save("gauntlet_04_stance")

	# 5. GO: alternate strides (A / D) at ~7 per second, a great launch off the line, the cadence HUD mid-sprint.
	b.yaw = -PI * 0.5
	slice.go()
	_run(STEP)
	var foot := 0
	var since := 1.0
	var shot_launch := false
	var stumbled := false
	while slice.rep.phase == CombineGauntletRep.Phase.DASH:
		if since >= 0.14:
			slice.stride_press(foot)
			foot = 1 - foot
			since = 0.0
		_run(STEP)
		since += STEP
		await process_frame
		if not shot_launch and slice.pos2().x > slice.anchor2("start_mark").x + 3.0:
			shot_launch = true
			await _save("gauntlet_05a_launch")
		if shot_launch and not stumbled and slice.pos2().x >= 55.0:
			await _save("gauntlet_05_dash")
			stumbled = true
			slice.stride_press(1 - foot)   # same foot twice: a stumble
			_run(0.13)   # the trip's peak
			await process_frame
			await _save("gauntlet_05b_stumble")
			var sp := b.global_position
			free.position = sp + Vector3(0.5, 1.1, 3.6)
			free.look_at(sp + Vector3(0.0, 0.85, 0))
			free.current = true
			await _save("gauntlet_05c_stumble_side")
			free.current = false
			cam.current = true

	# 6. The cone course on the dirt weave: steer round the cones, clip one on purpose.
	await _steer([Vector2(78, -62.5), Vector2(82, -58)], false)
	var pts: Array = CombineGauntletProps.catmull_rom(CombineStations.find(&"gauntlet")["weave"], 8)
	var cut := pts.size() * 6 / 10
	await _steer(pts.slice(0, cut), true)
	await _steer([Vector2(80.0, -37.0)], true)   # straight through a slalom cone
	_run(0.2)
	b.yaw = 0.0
	b.pitch = -0.22
	_run(0.05)
	await _save("gauntlet_06_cones")
	await _steer(pts.slice(cut) + [Vector2(82.0, -19.5)], true)
	while slice.rep.phase == CombineGauntletRep.Phase.CONES:
		_run(STEP)
		await process_frame

	# 7-8. The sled: grab the grips and drive it.
	await _steer([Vector2(77, -14), slice.grip2() + Vector2(0.6, 0)], false)
	b.script_input = {}
	slice.teleport(slice.grip2(), PI * 0.5)
	_run(STEP)
	slice.interact()
	var t := 0.0
	while slice.rep.dist < 9.0 and t < 30.0:
		if fmod(t, 0.11) < STEP:
			slice.tap()
		_run(STEP)
		await process_frame
		t += STEP
	b.yaw = PI * 0.5 + 0.35
	b.pitch = -0.18
	_run(STEP)
	await _save("gauntlet_07_sled")
	var bp := b.global_position
	free.position = bp + Vector3(-1.5, 1.4, 4.2)
	free.look_at(bp + Vector3(-1.2, 0.7, 0))
	free.current = true
	await _save("gauntlet_08_sled_side")
	free.current = false
	cam.current = true
	while slice.rep.phase == CombineGauntletRep.Phase.SLED and t < 40.0:
		if fmod(t, 0.11) < STEP:
			slice.tap()
		_run(STEP)
		t += STEP
	_run(CombineGauntletSlice.SLED_OUT_SECS + 0.1)

	# 9. Out the exit gate: the scout card.
	b.script_input = {}
	slice.teleport(Vector2(21.0, -6.0), PI * 0.5)
	_run(STEP)
	slice.teleport(Vector2(20.2, -6.0), PI * 0.5)
	_run(STEP)
	slice.card.finish_animation()
	await _save("gauntlet_09_scout_card")

	# 10. Esc: the pause menu (Again, practice, Abort free).
	slice.again(true)
	slice.teleport(slice.anchor2("start_mark"), -PI * 0.5)
	_run(0.3)
	slice.set_paused(true)
	await _save("gauntlet_10_pause_menu")
	quit(0)


func _run(secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		slice.tick(STEP)
		if _crowd != null:
			_crowd.step(STEP)
		t += STEP


## Runs him along `pts` (yaw toward each point, W held; Shift when `sprint`), awaiting real frames so his clips play.
func _steer(pts: Array, sprint: bool) -> void:
	var b := slice.body
	var i := 0
	var guard := 0
	while i < pts.size() and guard < 1200:
		guard += 1
		# Aim a little down the line (accel limits his turn; chasing each 0.5 m point makes him orbit it).
		while i < pts.size() - 1 and slice.pos2().distance_to(pts[i]) < 1.6:
			i += 1
		var q: Vector2 = pts[i]
		if i == pts.size() - 1 and slice.pos2().distance_to(q) < 0.6:
			break
		var d := q - slice.pos2()
		b.yaw = atan2(-d.x, -d.y)
		b.script_input = {"move": Vector2(0, -1), "sprint": sprint}
		_run(STEP)
		await process_frame


func _save(file: String) -> void:
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file, " ", img.get_size())
