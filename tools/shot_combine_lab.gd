## Combine 2.0 Weapons Lab screenshots (station 2 in CombineRangeSlice + CombineLabHud), played on a fixed clock:
##   lab_01 the U from above (reload bay, divider, bench, trolley rail, barricade, steel)   lab_02 the prospects drilling
##   lab_03 inside: steps, coach briefing, rack marker   lab_04 the reload bay mid-reload (active-reload bar)
##   lab_05 the bench firing at the 15 m paper   lab_06 the group reveal (trolley in, camera on the paper, group card)
##   lab_07 kneeling at the barricade on the 25 m steel, settling on plate 1 (ring, breath card, how-to card)
##   lab_07b STEADY - FIRE   lab_07c the STEADY HIT chip   lab_07d SHAKING on plate 2   lab_07e the HIT · UNSTEADY chip
##   lab_08 the scout card
##   lab_09 the wall sign beside the entry
##   godot --path . --windowed --script res://tools/shot_combine_lab.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/lab_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_lab"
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
	var lab := slice.lab
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 55.0
	slice.add_child(free)

	# 1. The U from above.
	_run(1.0)
	slice.hud.visible = false
	free.position = Vector3(-41, 46, 30)
	free.look_at(Vector3(-41, 0, 22))
	free.current = true
	await _save("lab_01_overview")

	# 2. The prospects looping the drill before he arrives.
	_run(2.0)
	free.position = Vector3(-23, 3.4, 8.5)
	free.look_at(Vector3(-36, 0.9, 5.0))
	await _save("lab_02_prospects_drill")
	free.current = false
	cam.current = true
	slice.hud.visible = true

	# 3. In through the approach card: doors sealed, steps, the coach's briefing, the rack marker.
	var e := slice.anchor2("entry_gate", &"lab")
	slice.teleport(e + CombineStations.inward(e) * 1.5)
	_run(STEP)
	slice.approach_enter(false)
	_run(CombineRangeSlice.BEAT_SECS + STEP)
	var rack := slice.anchor2("arms_rack")
	slice.teleport(rack + Vector2(-0.4, 2.4))
	_run(STEP)
	b.look_at_point(Vector3(rack.x, 0.9, rack.y))
	_run(0.1)
	await _save("lab_03_inside_briefing")
	slice.hud.briefing.visible = false
	slice.teleport(rack + Vector2(0, 2.0))
	_run(STEP)
	slice.interact()
	_run(CombineRangeSlice.RACK_SECS + 0.2)

	# 4. The reload bay: the active-reload bar mid-reload, on the way to the seat window.
	slice.teleport(slice.anchor2("reload_bay"))
	_run(STEP)
	slice.interact()
	_play_until(func() -> bool: return lab.rep.task() == &"reload" and lab.rep.reloads_done() >= 1 and b.weapon.reloading and b.weapon.reload_progress() > 0.35, false)
	await _save("lab_04_reload_bay")

	# 5. The bench: shooting the 15 m paper.
	_play_until(func() -> bool: return lab.rep.task() == &"grouping" and lab.rep.is_live() and lab.rep.group_fired >= 3)
	b.look_at_point(lab.paper().global_position)
	b.script_input = {"ads": true}
	_run(0.3)
	b.script_input = {}
	await _save("lab_05_bench")

	# 6. The reveal: the trolley brings the paper in, the camera holds on it, the group card shows.
	_play_until(func() -> bool: return lab.rep.is_revealing() and lab.rep.reveal_stage() == 1)
	_run(0.4)
	await _save("lab_06_group_reveal")

	# 7. Kneeling at the barricade, holding his breath on the steel.
	_play_until(func() -> bool: return _plate(0) and lab.rep.breath_phase() == &"settle" and lab.rep.hold_t > 0.6)
	await _save("lab_07_kneel_steel")
	_play_until(func() -> bool: return _plate(0) and lab.rep.hold_t > 1.8)
	await _save("lab_07b_steady")
	_play_until(func() -> bool: return lab.rep.plates.size() == 1)
	_run(0.35)
	await _save("lab_07c_steady_hit")
	_play_until(func() -> bool: return _plate(1) and lab.rep.breath_phase() == &"shaking" and lab.rep.hold_t > 3.8)
	await _save("lab_07d_shaking")
	_play_until(func() -> bool: return lab.rep.plates.size() == 2)
	_run(0.35)
	await _save("lab_07e_unsteady_hit")

	# 8. The scout card.
	_play_until(func() -> bool: return false)
	b.script_input = {}
	slice.card.finish_animation()
	await _save("lab_08_scout_card")

	# 9. The wall sign beside the entry.
	slice.hud.visible = false
	for s: Node3D in slice.facility.signs():
		if String(s.get_meta("text", "")).contains("Lab"):
			var front: Vector3 = s.global_basis.z
			free.position = s.global_position + front * 2.6 + Vector3(0, -0.5, 0) + s.global_basis.x * 0.6
			free.look_at(s.global_position)
			free.current = true
			await _save("lab_09_sign")
			break
	quit(0)


## Plays the lab rep like the tests do (hits, perfect reloads, a tight group, held breath on the plate) until `stop`.
## `tap` false holds the reload tap off so a still can catch the bar moving.
func _play_until(stop: Callable, tap := true) -> void:
	var lab := slice.lab
	var b := slice.body
	var guard := 0
	while guard < 30000 and slice.mode == CombineRangeSlice.Mode.REP and not stop.call():
		guard += 1
		_run(STEP)
		var r := lab.rep
		if r == null or r.is_done():
			continue
		if lab.walk_mark() != "":
			slice.teleport(slice.anchor2(lab.walk_mark(), &"lab"))
			continue
		var w := b.weapon
		match r.task():
			&"reload":
				for t in lab.popups:
					if t.up and r.now - t.popped_at > 0.5:
						b.look_at_point(t.global_position + FpsDrillTarget.BULLSEYE)
						t.take_damage(10.0, {"position": t.global_position + FpsDrillTarget.BULLSEYE})
				if r.is_live() and not w.reloading and r.reloads_done() < FpsReloadDrill.RELOADS:
					w.ammo = 0
					lab._on_shot({})
				var at := w.reload_progress() * w.reload_total
				var nx := r.taps.find(-1.0) if w.reloading else -1
				if tap and nx >= 0 and at > r.marks[nx].x + 0.03 and at < r.marks[nx].y - 0.03:
					w.reload_tap()
			&"grouping":
				if r.is_live() and r.group_fired < CombineLabRep.GROUP_SHOTS and _rng.randf() < 0.1:
					var pp := lab.paper()
					var off := Vector3(_rng.randfn(0, 0.012), _rng.randfn(0, 0.012), 0)
					lab._on_shot({"collider": pp, "position": pp.to_global(off)})
				if r.is_revealing() and r.reveal_stage() == 1 and r.now > 0 and _rng.randf() < 0.01:
					slice.interact()
			&"sway":
				var st := lab.steel().global_position
				b.look_at_point(Vector3(st.x, CombineStations.LAB_PLATE_Y, st.z))
				b.script_input = {"breath": not r.refilling()}
				# plates 1 and 3 fire in the green; plate 2 holds on into the shake for the unsteady chip
				if r.is_live() and r.hold_t >= (4.0 if r.plate_index == 1 else 2.2):
					lab._on_shot({"collider": lab.steel(), "position": Vector3(st.x, CombineStations.LAB_PLATE_Y, st.z)})
	b.script_input = {}

func _plate(i: int) -> bool:
	var r := slice.lab.rep
	return r.task() == &"sway" and r.is_live() and r.plate_index == i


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
