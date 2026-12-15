## Combine 2.0 Range vertical slice screenshots (CombineRangeSlice + the facility HUD), played on a fixed clock:
##   range_01 the concourse unarmed: COMBINE DAY checklist (x/3) and numbered markers (mockup 6a)
##   range_12 inside the Range: doors sealed, drill steps, RO briefing, rack marker and "E Pick up rifle" (mockup 6c)
##   range_02a..e the pickup from the side, range_02 armed at the arms rack
##   range_03..05 in the booth with the 10 / 25 / 50 m row hot (steps ticking)   range_06 the scout card after the rep
##   range_10 returning the rifle at the exit rack   range_07 the jumbotron with his score
##   range_13 the concourse after a try: Range struck at 1/3, the Lab tracked   range_11 the approach card (mockup 6b)
##   range_08 / range_08b sign close-ups (Range wall sign, Warm-Up post sign)   range_09 the firing line from behind
##   range_14 the pause menu (Abort rep)
##   godot --path . --windowed --script res://tools/shot_combine_range.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/range_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_range"
var size := Vector2i(1600, 900)
var slice: CombineRangeSlice
var vp: SubViewport
var _crowd: CombineNpcCrowd
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	if args.size() > 1 and "x" in args[1]:
		var wh := args[1].split("x")
		size = Vector2i(int(wh[0]), int(wh[1]))
	DirAccess.make_dir_recursive_absolute(out)
	_rng.seed = 7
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

	# 1. The concourse, unarmed, walking toward the Range entry: checklist and markers.
	b.script_input = {"move": Vector2(0, -1)}
	_run(1.2)
	b.pitch = -0.12
	await _save("range_01_concourse_unarmed")
	b.script_input = {}

	# 12. In through the approach card: the doors seal, the RO briefs, the rack has the marker and the prompt.
	var e := slice.anchor2("entry_gate")
	slice.teleport(e + CombineStations.inward(e) * 1.5)
	_run(STEP)
	slice.approach_enter(false)
	_run(CombineRangeSlice.BEAT_SECS + STEP)
	var rack2 := slice.anchor2("arms_rack")
	slice.teleport(rack2 + Vector2(0.6, 2.6), 0.0)
	_run(STEP)
	b.look_at_point(Vector3(rack2.x, 0.9, rack2.y))
	b.pitch = -0.2
	_run(0.1)
	await _save("range_12_inside_briefing")

	# 2. E at the arms rack: the pickup as a frame sequence from the side (standing, bent, hands low, rising, upright).
	slice.hud.briefing.visible = false
	slice.interact()
	b.pitch = -0.28
	var side := Camera3D.new()
	side.fov = 50.0
	slice.add_child(side)
	var st2 := CombineRangeSlice.rack_stand_point(rack2, slice.pos2())
	var stand := Vector3(st2.x, b.global_position.y, st2.y)
	side.position = stand + Vector3(-3.2, 1.2, 0.3)
	side.look_at(Vector3(stand.x, 0.85, (rack2.y + st2.y) * 0.5))
	side.current = true
	var done := 0.0
	for t in [0.5, 1.0, 2.0, 3.0, 4.0]:
		var at: float = t / CombineRangeSlice.RACK_RATE
		_run(at - done)
		done = at
		_pin_clip(b, t)
		side.current = true
		await _save("range_02%s_pickup_%.1fs" % ["abcde"[[0.5, 1.0, 2.0, 3.0, 4.0].find(t)], t])
	(b.actor.model as GltfSoldierModel).animation_player().speed_scale = 1.0
	side.current = false
	cam.current = true
	_run(CombineRangeSlice.RACK_SECS)
	await _save("range_02_rifle_pickup")

	# 3-5. The booth: each row hot in turn, shooting on the way.
	slice.teleport(slice.anchor2("start_mark"))
	_run(STEP)
	slice.interact()
	for i in 3:
		while slice.rep.string_index < i or not slice.rep.is_live() or slice.rep.popped() < 3:
			_run(STEP)
			_shoot(0.9)
		var t := _up_target(i)
		if t != null:
			b.look_at_point(t.global_position + FpsDrillTarget.BULLSEYE)
		b.script_input = {"ads": i == 2}
		_run(0.3)
		await _save("range_%02d_booth_%dm" % [3 + i, CombineRangeRep.ROWS_M[i]])
		b.script_input = {}
	while slice.mode == CombineRangeSlice.Mode.REP:
		_run(STEP)
		_shoot(0.75)

	# 6. The scout card.
	slice.card.finish_animation()
	await _save("range_06_scout_card")

	# 10. The exit rack takes the rifle; the doors open.
	slice.leave_booth()
	slice.teleport(slice.anchor2("return_rack") + Vector2(0.6, -2.2), 0.0)
	_run(STEP)
	b.pitch = -0.28
	slice.interact()
	_run(CombineRangeSlice.RACK_SECS * 0.55)
	_pin_clip(b, 1.9)   # backwards: just past the hands-low moment, the rifle laid on the rack
	await _save("range_10_return_rack")
	(b.actor.model as GltfSoldierModel).animation_player().speed_scale = 1.0
	_run(CombineRangeSlice.RACK_SECS)

	# 7. Back in the concourse: the jumbotron has his score.
	slice.teleport(Vector2(-3.5, -4.0), 0.0)
	_run(STEP)
	b.look_at_point(Vector3(1.5, 6.0, -19.4))
	slice.facility.jumbotron().board.finish_animation()
	_run(0.2)
	await _save("range_07_jumbotron")

	# 13. The checklist after one try: the Range struck (1/3, best), Tab tracks the Lab (off-screen arrow).
	slice.objectives.cycle()
	slice.teleport(Vector2(-6.0, 2.0), deg_to_rad(80.0))
	b.pitch = -0.1
	_run(0.2)
	await _save("range_13_concourse_after_try")

	# 11. The approach card at the Range entry: try 1 starred, COMPLETED, E Enter uses try 2 of 3.
	slice.objectives.track(&"range")
	slice.teleport(e + CombineStations.inward(e) * 2.2, deg_to_rad(90.0))
	_run(STEP)
	b.look_at_point(Vector3(e.x, 1.6, e.y))
	_run(0.1)
	await _save("range_11_approach_card")

	# 8. Sign close-ups: the Range's wall sign beside its entry, and a concourse post sign.
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 50.0
	slice.add_child(free)
	slice.hud.visible = false
	for pair in [["Marksmanship Range", "range_08_sign_range"], ["Warm-Up", "range_08b_sign_warmup"]]:
		for s: Node3D in slice.facility.signs():
			if s.get_meta("text") == pair[0]:
				var front: Vector3 = s.global_basis.z
				free.position = s.global_position + front * 2.6 + Vector3(0, -0.5, 0) + s.global_basis.x * 0.6
				free.look_at(s.global_position)
				free.current = true
				await _save(pair[1])
	slice.hud.visible = true

	# 9. The firing line from behind: his booth, the prospects shooting beside him, the rows downrange.
	slice.teleport(slice.anchor2("start_mark"))
	slice.start_rep(true)
	while not slice.rep.is_live() or slice.rep.popped() < 2:
		_run(STEP)
	free.position = Vector3(-41.5, 4.2, -6.5)
	free.look_at(Vector3(-50, 0.8, -30))
	free.current = true
	await _save("range_09_firing_line")
	free.current = false
	cam.current = true

	# 14. Esc: the pause menu (practice, so Abort is free).
	_run(0.3)
	slice.set_paused(true)
	await _save("range_14_pause_menu")
	quit(0)

func _run(secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		slice.tick(STEP)
		if _crowd != null:
			_crowd.step(STEP)
		t += STEP


## Shoots the targets that are up, a little off the bullseye (spread `skill` 0..1), after a human-ish reaction.
func _shoot(skill: float) -> void:
	for row in slice.targets:
		for t in row:
			var tg := t as FpsDrillTarget
			if tg.up and slice.rep.now - tg.popped_at > 0.45 + _rng.randf() * 0.4 and _rng.randf() < 0.25:
				var off := Vector3(_rng.randfn(0, 0.14 * (1.2 - skill)), _rng.randfn(0, 0.14 * (1.2 - skill)), 0)
				tg.take_damage(10.0, {"position": tg.global_position + FpsDrillTarget.BULLSEYE + off})


func _up_target(row: int) -> FpsDrillTarget:
	for t in slice.targets[row]:
		if (t as FpsDrillTarget).up:
			return t
	return slice.targets[row][1]


func _save(file: String) -> void:
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file, " ", img.get_size())


## The model's AnimationPlayer runs on real frames, not slice.tick: pins the rack clip at `t` s for a still, then steps once
## so PilotBody's at_override_time mark sees it (the rifle changes hands from 2.0 s).
func _pin_clip(b: PilotBody, t: float) -> void:
	var ap := (b.actor.model as GltfSoldierModel).animation_player()
	ap.play(CombineRangeSlice.RACK_CLIP, 0.0)
	ap.speed_scale = 0.0
	ap.seek(t, true)
	_run(0.001)
