## Combine 2.0 Shoot House screenshots (CombineShootHouseSlice + its HUD), played on a fixed clock:
##   house_01 the approach card at the entry   house_02 inside: the coach's briefing, the arms rack and its marker
##   house_03 / 04 rooms 1-2 (AWARENESS) live, a chevron toward the one behind him
##   house_05 room 3 (TEAMWORK) from the door: a sign lit, placard targets in front of the cover, the LIT chip
##   house_05b room 3 from the doorway at eye height, all eight colour targets up
##   house_06 room 4 (COMPOSURE): strobes, the alarm card, a sim round's red flash
##   house_07 room 5 (shoot / no-shoot): targets turned, gun vs phone   house_08 the scout card
##   house_09 the return rack by the exit   house_10 the house from above (rooms ring the catwalk)
##   godot --path . --windowed --script res://tools/shot_combine_shoot_house.gd -- <out dir> [WxH] [nonpcs]
## Needs a real window (not --headless). Output: <out dir>/house_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_shoot_house"
var size := Vector2i(1600, 900)
var slice: CombineShootHouseSlice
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
	slice = CombineShootHouseSlice.new()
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

	# 1. The approach card at the entry.
	var e := slice.anchor2("entry_gate")
	slice.teleport(e + CombineStations.inward(e) * 2.2)
	_run(STEP)
	b.look_at_point(Vector3(e.x, 1.6, e.y))
	_run(0.1)
	await _save("house_01_approach_card")

	# 2. Inside: the doors seal, the coach briefs, the arms rack has the marker.
	slice.approach_enter(false)
	_run(CombineShootHouseSlice.BEAT_SECS + STEP)
	var rack := slice.anchor2("arms_rack")
	slice.teleport(rack + Vector2(2.6, 1.2))
	_run(STEP)
	b.look_at_point(Vector3(rack.x, 0.9, rack.y))
	b.pitch = -0.2
	_run(0.1)
	await _save("house_02_inside_briefing")
	slice.hud.briefing.visible = false
	slice.teleport(rack + Vector2(1.2, 0))
	_run(STEP)
	slice.interact()
	_run(CombineShootHouseSlice.RACK_SECS + 0.2)

	# 3-7. The rooms.
	slice.teleport(slice.anchor2("start_mark"))
	_run(STEP)
	slice.interact()
	await _room(0, "house_03_room1_awareness", func() -> bool: return _up(0) >= 2 and _behind_up())
	await _room(1, "house_04_room2_awareness", func() -> bool: return _up(1) >= 3)
	await _room(2, "house_05_room3_lit_colour", func() -> bool: return slice.props.lit != &"" and _up(2) >= 5)
	await _door_view()
	await _room(3, "house_06_room4_composure", func() -> bool:
		return _up(3) >= 2 and slice.props.strobe_on() and slice.pressure > 0.8 and slice.rep.now > 3.0 and slice._shake_t > 0.1)
	await _room(4, "house_07_room5_shoot_no_shoot", func() -> bool: return _turned() >= 3)
	while slice.mode == CombineShootHouseSlice.Mode.REP:
		_advance(true)

	# 8. The scout card.
	slice.card.finish_animation()
	await _save("house_08_scout_card")

	# 9. The return rack by the exit.
	slice.leave_house()
	var ret := slice.anchor2("return_rack")
	slice.teleport(ret + Vector2(-2.6, 1.2))
	_run(STEP)
	b.look_at_point(Vector3(ret.x, 0.9, ret.y))
	b.pitch = -0.2
	_run(0.1)
	await _save("house_09_return_rack")

	# 10. From above: the ring of rooms round the catwalk.
	var free := Camera3D.new()
	free.far = 600.0
	free.fov = 55.0
	slice.add_child(free)
	slice.hud.visible = false
	free.position = Vector3(0, 34, 18)
	free.look_at(Vector3(0, 0, 38))
	free.current = true
	await _save("house_10_overhead")
	quit(0)


## house_05b: room 3 as he sees it from the doorway (eye height, wide lens) with all eight colour targets up.
func _door_view() -> void:
	var colours := [&"blue", &"green", &"red", &"yellow"]
	for slot in slice.props.targets[2].size():
		slice.props.pop(2, slot, slice.rep.now, colours[slot % 4])
	var cam := Camera3D.new()
	cam.fov = 100.0
	cam.far = 600.0
	slice.add_child(cam)
	var d: Vector2 = CombineShootHouseProps.FACE[2] + Vector2(-1.0, 0)
	cam.position = Vector3(d.x, 1.6, d.y)
	cam.look_at(Vector3(4, 1.1, 47))
	cam.current = true
	slice.hud.visible = false
	slice.body.visible = false
	await _save("house_05b_room3_from_door")
	slice.body.visible = true
	slice.hud.visible = true
	slice.body.camera.current = true
	cam.queue_free()
	for slot in slice.props.targets[2].size():
		var st := slice.rep.standing(slot)
		if st.is_empty():
			slice.props.drop(2, slot)
		else:
			slice.props.pop(2, slot, slice.rep.now, st["colour"])


## Walks into room `i` once it opens, plays until `ready` (shooting slowly), aims at a standing target and saves.
func _room(i: int, file: String, ready: Callable) -> void:
	var guard := 0
	while (slice.rep.room != i or not slice.rep.is_live()) and guard < 3000:
		guard += 1
		if slice.rep.next_room() == i:
			slice.teleport(CombineShootHouseProps.FACE[2] if i == 2 else slice.anchor2("room_%d" % (i + 1)))
		_advance(true)
	guard = 0
	while not ready.call() and slice.rep.is_live() and guard < 1200:
		guard += 1
		_advance(i < 2, 0.08)
	var b := slice.body
	if i == 2 and slice.props.lit != &"":
		var sg: Node3D = slice.props.signs[slice.props.lit]
		var t := _first_up(i)
		var look := sg.global_position.lerp(t.global_position + Vector3(0, 0.9, 0), 0.65) if t != null else sg.global_position
		b.look_at_point(look)
	else:
		var t := _first_up(i, true)
		if t != null:
			b.look_at_point(t.global_position + Vector3(0, 0.9, 0))
	b.script_input = {"ads": false}
	slice.tick(STEP)
	await _save(file)
	b.script_input = {}


## One step; shoots wanted standing targets a beat after they pop (`chance` per frame).
func _advance(shoot: bool, chance := 0.25) -> void:
	_run(STEP)
	if not shoot or slice.rep == null or not slice.rep.is_live():
		return
	var r := slice.rep
	for slot in slice.props.targets[r.room].size():
		var tg := slice.props.target(r.room, slot)
		var st := r.standing(slot)
		if not tg.up or st.is_empty() or r.now - tg.popped_at < 0.45 or _rng.randf() > chance:
			continue
		if r.room == 2 and st["colour"] != r.lit:
			continue
		if r.room == 4 and not (st["kind"] == CombineShootHouseRep.KIND_GUN and st["turned"]):
			continue
		slice.body.shot_fired.emit({})
		tg.take_damage(10.0, {"position": tg.global_position + FpsDrillTarget.BULLSEYE})


func _up(room: int) -> int:
	return slice.props.targets[room].filter(func(t: FpsDrillTarget) -> bool: return t.up).size()


func _behind_up() -> bool:
	return slice.rep.live.any(func(t: Dictionary) -> bool: return t["up"] and t["behind"])


func _turned() -> int:
	return slice.rep.live.filter(func(t: Dictionary) -> bool: return t["up"] and t["turned"]).size()


## A standing target in front of him (not the one behind) when `front`.
func _first_up(room: int, front := false) -> FpsDrillTarget:
	for slot in slice.props.targets[room].size():
		var t := slice.props.target(room, slot)
		if t.up and not (front and room < 2 and slot == CombineShootHouseRep.BEHIND_SLOT):
			return t
	return null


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
