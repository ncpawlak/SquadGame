## Combine 2.0 facility grey-box screenshots: a top-down plan of the whole Combine Center (loops drawn), an oblique
## overview, the concourse (high and at eye level) and one shot per station from its data `shot` camera.
##   godot --path . --windowed --script res://tools/shot_combine_facility.gd -- <out dir> [WxH] [noloops] [npcs]
## npcs: the live NPCs (CombineNpcCrowd) instead, after a few seconds of their schedules and the player's events:
## combine_npc_* top-down, concourse from above and at eye level, the range firing line, the Hill dead zone.
## Needs a real window (not --headless). Output: <out dir>/combine_*.png
extends SceneTree

const STEP := 1.0 / 30.0

var out := "shots/combine_facility"
var size := Vector2i(1600, 1000)
var loops := true
var _crowd: CombineNpcCrowd
var _t := 0.0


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
	var npcs := "npcs" in args
	var facility := CombineFacility.create(loops, true, npcs)
	vp.add_child(facility)
	var cam := Camera3D.new()
	cam.far = 900.0
	vp.add_child(cam)
	cam.current = true
	if npcs:
		await _npc_shots(vp, cam, facility)
		quit(0)
		return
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
	await _shot(vp, cam, "combine_03b_open_air_sky", Vector3(-16, 1.5, 17), Vector3(12, 12, -20))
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


## The live NPCs, stepped by hand on a fixed clock (no LOD, so every one is mid-schedule in every frame).
func _npc_shots(vp: SubViewport, cam: Camera3D, facility: CombineFacility) -> void:
	_crowd = facility.npc_crowd()
	_crowd.lod = false
	_crowd.set_process(false)
	print("npcs: %d" % _crowd.count())
	_run_to(3.0)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = 176.0
	cam.position = Vector3(6, 250, 0)
	cam.look_at(Vector3(6, 0, 0), Vector3(0, 0, -1))
	await _save(vp, "combine_npc_00_top_down")
	cam.size = 46.0
	cam.position = Vector3(0, 120, 0)
	cam.look_at(Vector3(0, 0, 0), Vector3(0, 0, -1))
	await _save(vp, "combine_npc_01_concourse_top")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 70.0
	await _shot(vp, cam, "combine_npc_02_concourse_eye", Vector3(-12, 1.65, 11), Vector3(8, 1.2, -16))
	await _shot(vp, cam, "combine_npc_02b_mingle", Vector3(-3, 7.5, 15), Vector3(8, 0, -3))
	var ro := facility.npc_anchors(CombineStations.ROLE_RANGE_OFFICER)
	if not ro.is_empty():
		var p := ro[0].global_position
		var fwd := -ro[0].global_basis.z
		await _shot(vp, cam, "combine_npc_03_range_firing_line", p - fwd * 5.0 + Vector3(0, 3.0, 0), p + fwd * 12.0)
		await _shot(vp, cam, "combine_npc_04_range_officer", p + fwd * 4.5 + Vector3(0, 2.0, 0), p + Vector3(0, 1.0, 0))
	_run_to(9.0)
	var dz := facility.anchor(&"hill", "dead_zone")
	var c := dz.global_position if dz != null else Vector3(83, 0, 9)
	await _shot(vp, cam, "combine_npc_05_hill_dead_zone", c + Vector3(0, 6, 17), c + Vector3(0, 0.5, 1))
	facility.notify_npcs(&"player_good_rep")
	_run_to(10.5)
	await _shot(vp, cam, "combine_npc_06_concourse_good_rep", Vector3(-12, 1.65, 11), Vector3(8, 1.2, -16))
	_run_to(40.0)
	await _shot(vp, cam, "combine_npc_06b_mingle_later", Vector3(-3, 7.5, 15), Vector3(8, 0, -3))
	var g := _biggest_group()
	var back := (Vector3(0, 0, 4) - g).normalized() * 4.5 if g.distance_to(Vector3(0, 0, 4)) > 1.0 else Vector3(0, 0, 4.5)
	await _shot(vp, cam, "combine_npc_06c_mingle_eye", g + back + Vector3(0, 1.7, 0), g + Vector3(0, 1.0, 0))
	var gest := _gesture_beat(150.0)
	if not gest.is_empty():
		var gc: Vector3 = gest[0]
		var who: Vector3 = gest[1]
		var d := Vector3(who.x - gc.x, 0, who.z - gc.z).normalized()
		var eye := gc - d * 3.2 + d.cross(Vector3.UP) * 1.1 + Vector3(0, 1.6, 0)
		await _shot(vp, cam, "combine_npc_06d_group_gesture", eye, who + Vector3(0, 1.3, 0))
		print("06d gesture: ", gest[2])
	var sc := _seated_laugh(CombineStations.ROLE_SEATED_SCOUT, _t + 400.0)
	if sc != null:
		var f := -sc.global_basis.z.normalized()
		await _shot(vp, cam, "combine_npc_06e_scout_laugh", sc.global_position + f * 2.1 + sc.global_basis.x * 0.25
				+ Vector3(0, 1.5, 0), sc.global_position + Vector3(0, 1.05, 0))
	var rc := _seated_laugh(CombineStations.ROLE_SEATED_RECRUIT, _t + 120.0)
	if rc != null:
		var tc := Vector3(CombineStations.CANTEEN.x, 0, CombineStations.CANTEEN.y)
		if rc.get_meta("table", "") == "bench":
			tc = Vector3(CombineStations.BENCH.x, 0, CombineStations.BENCH.y)
		await _shot(vp, cam, "combine_npc_06f_canteen_laugh", tc + Vector3(3.4, 1.45, 0.6), tc + Vector3(0, 0.8, 0))
	await _recruit_closeups(vp, cam, facility)

## The middle of the concourse minglers' biggest standing group (the concourse centre when there is none).
func _biggest_group() -> Vector3:
	var best := Vector2.ZERO
	var n := 0
	for id in _crowd.mingle.groups:
		var g: Dictionary = _crowd.mingle.groups[id]
		if g["members"].size() > n:
			n = g["members"].size()
			best = g["center"]
	return Vector3(best.x, 0, best.y)


## Faces of a few prospects (random head, facial hair and scalp hair), aimed at the head bone.
func _recruit_closeups(vp: SubViewport, cam: Camera3D, facility: CombineFacility) -> void:
	var shown := 0
	for m in facility.npc_crowd().models():
		if shown >= 4 or not m.get_parent().get_meta("role", &"") in CombineNpcCrowd.RECRUIT_ROLES:
			continue
		var skel := m.skeleton()
		var bone := -1
		for b in skel.get_bone_count():
			if skel.get_bone_name(b).ends_with("Head"):
				bone = b
		var head := skel.global_transform * skel.get_bone_global_pose(bone).origin if bone >= 0 \
				else m.global_position + Vector3(0, 2.1, 0)
		var fwd := -m.global_basis.z.normalized()
		var side := m.global_basis.x.normalized() * (0.5 if shown % 2 == 0 else -0.5)
		await _shot(vp, cam, "combine_npc_%02d_recruit_%d" % [7 + shown, shown + 1],
				head + fwd * 1.4 + side + Vector3(0, 0.15, 0), head)
		shown += 1

## Steps until a grouped mingler plays a hand gesture from the pack: [group centre, that recruit, clip] (empty if none by limit).
func _gesture_beat(limit: float) -> Array:
	const PACK := ["dismiss", "angry_gesture", "happy_gesture", "laugh"]
	while _t < limit:
		_crowd.step(STEP)
		_t += STEP
		for i in _crowd._minglers.size():
			var clip := String(_crowd._minglers[i]["director"].current_clip())
			if clip in PACK and _crowd.mingle.is_grouped(i) and _t > 42.0:
				var peak := _t + 1.0
				while _t < peak and String(_crowd._minglers[i]["director"].current_clip()) == clip:
					_crowd.step(STEP)
					_t += STEP
				var g: Dictionary = _crowd.mingle.groups[_crowd.mingle.agents[i]["group"]]
				var m: Node3D = _crowd._minglers[i]["anchor"]
				return [Vector3(g["center"].x, 0, g["center"].y), m.global_position, clip]
	return []


## Steps until a seated NPC of [param role] is ~2 s into sit_laugh; its anchor (null if none by [param limit]).
func _seated_laugh(role: StringName, limit: float) -> Node3D:
	while _t < limit:
		_crowd.step(STEP)
		_t += STEP
		for n in _crowd._npcs:
			var a: Node3D = n["anchor"]
			if a.get_meta("role", &"") == role and n["director"].current_clip() == &"sit_laugh":
				var peak := _t + 2.0
				while _t < peak:
					_crowd.step(STEP)
					_t += STEP
				print("laugh: %s %s" % [role, a.get_meta("table", "")])
				return a
	return null

func _run_to(t: float) -> void:
	while _t < t:
		_crowd.step(STEP)
		_t += STEP


func _save(vp: SubViewport, file: String) -> void:
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s.png" % [out, file])
	print("saved ", file, " ", img.get_size())
