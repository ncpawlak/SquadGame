## Combine 2.0 Hill (Station 6) screenshots (CombineHillSlice + CombineHillHud), played on a fixed clock:
##   hill_01 approach card at the Hill entry   hill_02 inside: briefing, rack marker, "E Pick up rifle"
##   hill_03 the assault from the foot of the hill   hill_04 an OPFOR defender close up (red helmet cover, armbands)
##   hill_05 ring A capturing   hill_06 the hold (lane card, hit arcs)   hill_07 downed
##   hill_08 the radio call (route card)   hill_09 the retake in the trench   hill_10 the scout card
##   hill_11 the hill from above   hill_12 the pause menu
##   hill_13 an assault kill with the full-auto rifle   hill_14 the hold under fire (waves)   hill_15 a reload
##   godot --path . --windowed --script res://tools/shot_combine_hill.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/hill_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_hill"
var size := Vector2i(1600, 900)
var slice: CombineHillSlice
var vp: SubViewport
var invuln := true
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
	slice = CombineHillSlice.new()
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

	# 1. The approach card at the Hill entry.
	var e := slice.anchor2("entry_gate")
	slice.teleport(e + CombineStations.inward(e) * 2.2)
	_run(STEP)
	b.look_at_point(Vector3(e.x, 1.6, e.y))
	_run(0.1)
	await _save("hill_01_approach_card")

	# 2. In: the lanes seal, the coach briefs, the rack has the marker and the prompt.
	slice.approach_enter(false)
	_run(CombineHillSlice.BEAT_SECS + STEP)
	var rack := slice.anchor2("arms_rack")
	slice.teleport(rack + Vector2(0.4, 2.6))
	_run(STEP)
	b.look_at_point(Vector3(rack.x, 0.9, rack.y))
	_run(0.1)
	await _save("hill_02_inside_briefing")
	slice.hud.briefing.visible = false
	slice.interact()
	_run(CombineRangeSlice.RACK_SECS + 0.2)

	# 3. The assault from the mark: the defenders on the top.
	slice.teleport(slice.anchor2("start_mark"))
	_run(STEP)
	slice.interact()
	_run(2.5)
	var a := CombineHillRep.ring_a()
	_look(a, 1.0)
	_run(0.6)
	b.script_input = {"ads": false}
	slice.hill_hud.hit_from(-PI * 0.3)
	await _save("hill_03_assault")
	b.script_input = {}

	# 4. One defender close up.
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 45.0
	slice.add_child(free)
	var f := slice.live_figures()[0] as CombineOpforFigure
	var o := slice.rep.find_opfor(f.id)
	var fp := Vector3(o.pos.x, CombineStations.ground_height(o.pos.x, o.pos.y), o.pos.y)
	var toward := (Vector2(b.global_position.x, b.global_position.z) - o.pos).normalized()
	free.position = fp + Vector3(toward.x * 3.2, 1.6, toward.y * 3.2) + Vector3(toward.y, 0, -toward.x) * 1.0
	free.look_at(fp + Vector3(0, 1.0, 0))
	free.current = true
	slice.hud.visible = false
	await _save("hill_04_opfor_closeup")
	slice.hud.visible = true
	free.current = false
	cam.current = true

	# 13. An assault kill: the real rifle, full-auto, from the slope; he goes down.
	var kp := o.pos + toward * 9.0
	slice.teleport(kp)
	_run(STEP)
	var gun := 0
	while o.alive and gun < 240:
		gun += 1
		b.look_at_point(f.target.global_position + Vector3(0, 0.2, 0))
		b.script_input = {"fire": true}
		_run(STEP)
		await physics_frame
	b.script_input = {}
	_run(0.2)
	await _save("hill_13_assault_kill", 110)

	# 5. All down, standing in ring A: the capture dial fills.
	_kill_all()
	_run(0.5)
	slice.teleport(a + Vector2(-1.5, -1.5))
	_run(STEP)
	_look(CombineHillRep.ring_b(), 0.6)
	_run(CombineHillRep.CAPTURE_SECS * 0.55)
	await _save("hill_05_ring_a_capture", 150)

	# 6. The hold: attackers coming up the lanes, a round in from the side.
	while slice.rep.phase != CombineHillRep.Phase.ANCHOR:
		_run(STEP)
	_run(14.0)
	slice.teleport(a)
	var lane: Vector2 = CombineStations.HILL_LANES[0][0]
	_look(lane, 0.9)
	slice.hill_hud.hit_from(PI * 0.1)
	_run(0.25)
	await _save("hill_06_hold", 150)

	# 14. Deeper into the hold: the waves keep coming and firing; hit arcs from their real rounds.
	_run(8.0)
	var near: CombineOpfor = null
	for q in slice.rep.opfor:
		if q.alive and (near == null or q.pos.distance_to(a) < near.pos.distance_to(a)):
			near = q
	if near != null:
		_look(near.pos, 1.2)
	b.script_input = {"fire": true}
	for k in 6:
		_run(STEP)
		await physics_frame
	await _save("hill_14_hold_under_fire", 20)

	# 15. Dry: R, the reload (the crosshair ring and the rifle card).
	while b.weapon.ammo > 0:
		_run(STEP)
		await physics_frame
	b.script_input = {"reload": true}
	_run(STEP)
	b.script_input = {}
	_run(b.weapon.reload_total * 0.45)
	await _save("hill_15_reload", 30)

	# 7. Downed: the hold ends early.
	invuln = false
	b.apply_damage(500.0, Vector3(lane.x, 2.0, lane.y))
	_run(0.6)
	await _save("hill_07_downed")
	invuln = true

	# 8. The radio call: B is falling, the route card.
	while slice.rep.phase != CombineHillRep.Phase.RADIO:
		_run(STEP)
	_run(0.8)
	_look(CombineHillRep.ring_b(), 0.8)
	_run(0.1)
	await _save("hill_08_radio_routes")

	# 9. The retake: in the covered trench, B ahead.
	while slice.rep.phase != CombineHillRep.Phase.RETAKE:
		_run(STEP)
	var tr: Array = CombineStations.HILL_ROUTES[&"trench"]
	for i in range(1, tr.size() - 1):
		slice.teleport(tr[i])
		_run(0.3)
	_look(CombineHillRep.ring_b(), 1.0)
	slice.hud.briefing.visible = false  # walking in hides it; teleports don't
	_run(0.3)
	await _save("hill_09_retake_trench", 150)

	# 10. B retaken: the scout card.
	slice.teleport(CombineHillRep.ring_b())
	while slice.mode == CombineHillSlice.Mode.REP:
		_kill_all()
		_run(STEP)
	await _settle(120)
	slice.card.finish_animation()
	await _save("hill_10_scout_card")

	# 11. The hill from above.
	slice.hud.visible = false
	free.fov = 55.0
	free.position = Vector3(30, 70, 95)
	free.look_at(Vector3(62, 0, 36))
	free.current = true
	await _save("hill_11_overview")
	free.current = false
	cam.current = true
	slice.hud.visible = true

	# 12. Esc: the pause menu.
	slice.start_rep(true)
	_run(0.3)
	slice.set_paused(true)
	await _save("hill_12_pause_menu")
	quit(0)


func _run(secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		if invuln:
			slice.body.health = slice.body.max_health
		slice.tick(STEP)
		if _crowd != null:
			_crowd.step(STEP)
		t += STEP


func _look(p: Vector2, up: float) -> void:
	slice.body.look_at_point(Vector3(p.x, CombineStations.ground_height(p.x, p.y) + up, p.y))


func _kill_all() -> void:
	for f in slice.live_figures():
		var fig := f as CombineOpforFigure
		fig.target.call(&"take_damage", 1000.0, {"position": fig.target.global_position})


func _settle(frames: int) -> void:
	for k in frames:
		await process_frame


func _save(file: String, frames := 6) -> void:
	for k in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file, " ", img.get_size())
