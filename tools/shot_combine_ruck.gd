## Combine 2.0 Ruck Track screenshots (CombineRuckStation + CombineRuckHud), played on a fixed clock, over the shoulder:
##   ruck_01 the approach card at the concourse gate   ruck_02 inside: doors sealed, Coach Okafor's briefing, steps
##   ruck_03 the 3-2-1 on the toe line   ruck_04 on track mid-lap (pace, stamina with the second-wind band, lap map, tags)
##   ruck_05 gassed (stamina locked under 25%)   ruck_08 the second wind hit off the green band   ruck_06 the scout card
##   after the lap   ruck_07 the outer wall
##   godot --path . --windowed --script res://tools/shot_combine_ruck.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/ruck_*.png
extends SceneTree

const STEP := 1.0 / 60.0   # the physics tick: move_and_slide integrates at it

var out := "shots/combine_ruck"
var size := Vector2i(1600, 900)
var slice: CombineRangeSlice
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
	vp = SubViewport.new()
	vp.size = size
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	slice = CombineRangeSlice.new()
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
	var ruck := slice.ruck

	# 1. The approach card at the ruck gate on the concourse wall.
	var e := slice.anchor2("entry_gate", &"ruck")
	slice.teleport(e + CombineStations.inward(e) * 2.2)
	_run(STEP)
	b.look_at_point(Vector3(e.x, 1.6, e.y))
	_run(0.1)
	await _save("ruck_01_approach_card")

	# 2. In: the doors seal, the coach briefs, the out lane leads to the toe line.
	slice.teleport(e + CombineStations.inward(e) * 1.5)
	_run(STEP)
	slice.approach_enter(false)
	_run(CombineRuckStation.BEAT_SECS + 0.2)
	var t := ruck.toe2()
	slice.teleport(t + Vector2(0, 9.0), 0.0)
	_run(STEP)
	b.pitch = -0.1
	_run(0.1)
	await _save("ruck_02_inside_briefing")

	# 3. On the toe line: E starts the 3-2-1.
	slice.teleport(t, 0.0)
	_run(STEP)
	slice.interact()
	_run(1.3)
	await _save("ruck_03_countdown")
	while not ruck.rep.is_live():
		_run(STEP)

	# 4. On track: a steady jog-sprint mix up the west straight, pacers around him.
	_drive(120.0, false)
	_drive(150.0, true)
	await _save("ruck_04_on_track")

	# 5. Gassed: sprint until the tank locks.
	while not b._stamina_locked and ruck.mode == CombineRuckStation.Mode.RUN:
		_drive(ruck.rep.distance() + 2.0, true)
	_drive(ruck.rep.distance() + 3.0, false)
	await _save("ruck_05_gassed")

	# 8. The second wind: refilling into the green band, E, sprinting free.
	var guard := 0
	while ruck.mode == CombineRuckStation.Mode.RUN and guard < 1200:
		guard += 1
		var f := b.stamina_fraction()
		if ruck.wind_cd <= 0.0 and f >= ruck.wind.x + 0.02 and f <= ruck.wind.y:
			break
		_drive(ruck.rep.distance() + 0.1, false)
	slice.interact()
	_drive(ruck.rep.distance() + 2.5, true)
	await _save("ruck_08_second_wind")

	# 6. Home: the rest of the lap and the scout card.
	while ruck.mode == CombineRuckStation.Mode.RUN:
		_drive(ruck.rep.distance() + 2.0, not b._stamina_locked and b.stamina_fraction() > 0.5)
	ruck.card.finish_animation()
	await _save("ruck_06_scout_card")

	# 7. The outer wall: from the NW corner, looking along the west straight.
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 60.0
	slice.add_child(free)
	slice.hud.visible = false
	free.position = Vector3(-74.0, 7.0, -72.0)
	free.look_at(Vector3(-86.0, 1.5, 10.0))
	free.current = true
	await _save("ruck_07_outer_wall")
	quit(0)


## Runs him round the lap (centre line, steering a few metres ahead) until the lap distance reaches `to`.
func _drive(to: float, sprint: bool) -> void:
	var b := slice.body
	var ruck := slice.ruck
	var guard := 0
	while ruck.mode == CombineRuckStation.Mode.RUN and ruck.rep.distance() < to and guard < 20000:
		guard += 1
		var ahead := CombineRuckRep.lap_point(minf(ruck.rep.distance() + 5.0, CombineRuckRep.lap_length() + 3.0))
		if ruck.rep.distance() + 5.0 > CombineRuckRep.lap_length():
			ahead = Vector2(-4.0, -80.0)
		if ruck.rep.leg == 0 and slice.pos2().y > -78.5:
			ahead = Vector2(slice.pos2().x, -82.0)   # up the out lane onto the track first
		b.look_at_point(Vector3(ahead.x, 1.6, ahead.y))
		b.pitch = -0.08
		b.script_input = {"move": Vector2(0, -1), "sprint": sprint}
		_run(STEP)
	b.script_input = {}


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
	print("saved ", file, " ", img.get_size())
