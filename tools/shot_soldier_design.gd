## Design sheets for the redesigned soldier (v2): turnarounds of HERO / GAME / LOW, home and away kits, solid versus camo, poses,
## a comparison next to the reference images, and the GAME soldier on a real field at broadcast distance.
##   godot --path . --windowed --script res://tools/shot_soldier_design.gd -- sheets [out dir, default shots/soldier_design]
##   godot --path . --windowed --script res://tools/shot_soldier_design.gd -- field  [out dir]     (real viewer, ten GAME soldiers)
##   godot --path . --windowed --script res://tools/shot_soldier_design.gd -- perf   [seconds]     (frame time High and Low)
## Needs a real window (not --headless). Reference images (optional): pass their folder as a 3rd argument to `sheets`.
extends SceneTree

const CW := 300
const CH := 440
const LEVELS := [["HERO", 0], ["GAME", 1], ["LOW", 2]]
## name: yaw of the model (it faces -Z; the camera looks down -Z from +Z, so PI shows the front)
const VIEWS := [["front", PI], ["3/4 front", PI - 0.75], ["side", -PI / 2.0], ["3/4 back", 0.75], ["back", 0.0]]
const KIT_PAIRS := [["IND", "CHI"], ["SDV", "DET"], ["BOS", "BKN"]]

var out := "res://shots/soldier_design"
var _cam: Camera3D
var _holder: Node3D
var _cover: MeshInstance3D
var app
var hub
var viewer


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	var cmd := args[0] if args.size() > 0 else "sheets"
	if cmd == "perf" or cmd == "field":
		await _viewer_mode(cmd, args)
		quit(0)
		return
	if args.size() > 1:
		out = args[1]
	if cmd == "legs":
		out = ProjectSettings.globalize_path(out)
		DirAccess.make_dir_recursive_absolute(out)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(CW, CH))
		var kits0 := _kits()
		_stage()
		await _legs_sheet(kits0)
		quit(0)
		return
	out = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(CW, CH))
	var kits := _kits()
	_stage()
	var ref_dir: String = args[2] if args.size() > 2 else ""
	await _turnarounds(kits)
	await _kit_sheet(kits)
	await _camo_sheet(kits)
	await _pose_sheet(kits)
	if ref_dir != "":
		await _reference_sheet(kits, ref_dir)
	quit(0)


# --- kits ------------------------------------------------------------------------------------------------------

## {tag: [home {main, trim, base}, away {...}]} from the real teams and TeamKit.
func _kits() -> Dictionary:
	Season.backfill_careers = false
	Season.seed_records = false
	var s := Season.new_franchise(4242, 2)
	var by := {}
	for wk: Array in s.schedule:
		for m: ScheduledMatch in wk:
			by[m.home.abbrev] = m.home
			by[m.away.abbrev] = m.away
	var res := {}
	for pr in KIT_PAIRS:
		if by.has(pr[0]) and by.has(pr[1]):
			res["%s v %s" % [pr[0], pr[1]]] = TeamKit.outfits(by[pr[0]], by[pr[1]])
	return res


# --- stage -----------------------------------------------------------------------------------------------------

func _stage() -> void:
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(60, 60)
	floor_mesh.mesh = pl
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.55, 0.56, 0.58)
	floor_mesh.material_override = fm
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_energy = 1.15
	root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -150, 0)
	fill.light_energy = 0.35
	root.add_child(fill)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.72, 0.74, 0.77)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.68, 0.7, 0.76)
	env.environment.ambient_light_energy = 0.8
	root.add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 30
	root.add_child(_cam)
	_cam.look_at_from_position(Vector3(0, 1.5, 6.4), Vector3(0, 1.2, 0), Vector3.UP)
	_holder = Node3D.new()
	root.add_child(_holder)
	_cover = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.4, 1.3, 0.5)
	_cover.mesh = bm
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.45, 0.4, 0.34)
	_cover.material_override = cm
	_cover.position = Vector3(0, 0.65, -0.9)
	_cover.visible = false
	root.add_child(_cover)


func _soldier(level: int, outfit: Dictionary, camo := false, yaw := PI) -> SoldierV2Model:
	var m := SoldierV2Model.create(level, camo)
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	m.rotation.y = yaw
	_holder.add_child(m)
	m.set_outfit(outfit["main"], outfit["trim"], outfit["base"])
	return m


func _grab() -> Image:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


func _clear() -> void:
	for c in _holder.get_children():
		c.queue_free()


func _label(img: Image, text: String, at: Vector2i) -> void:
	# tiny 3x5 pixel-free labelling is not available headlessly; the sheet names carry the information instead
	pass


func _blit(sheet: Image, img: Image, col: int, row: int) -> void:
	sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), CW), mini(img.get_height(), CH)), Vector2i(col * CW, row * CH))


# --- sheets ----------------------------------------------------------------------------------------------------

func _turnarounds(kits: Dictionary) -> void:
	var ind: Dictionary = (kits.values()[0] as Array)[0]
	var chi: Dictionary = (kits.values()[0] as Array)[1]
	var all := Image.create(CW * VIEWS.size(), CH * LEVELS.size() * 2, false, Image.FORMAT_RGBA8)
	var row := 0
	for team in [ind, chi]:
		for lv in LEVELS:
			var sheet := Image.create(CW * VIEWS.size(), CH, false, Image.FORMAT_RGBA8)
			for v in VIEWS.size():
				_clear()
				var m := _soldier(lv[1], team, false, VIEWS[v][1])
				m.set_state(&"idle", false, 0.0, 0.1)
				for i in 30:
					m.advance(1.0 / 60.0)
				var img := await _grab()
				_blit(sheet, img, v, 0)
				_blit(all, img, v, row)
			sheet.save_png("%s/turnaround_%s_%s.png" % [out, lv[0].to_lower(), "home" if team == ind else "away"])
			print("turnaround ", lv[0], " tris ", _tris(lv[1]))
			row += 1
	all.save_png("%s/turnaround_all.png" % out)


func _tris(level: int) -> int:
	_clear()
	var m := SoldierV2Model.create(level)
	_holder.add_child(m)
	return m.triangle_count()


func _kit_sheet(kits: Dictionary) -> void:
	var sheet := Image.create(CW * 4, CH * kits.size(), false, Image.FORMAT_RGBA8)
	var row := 0
	for tag in kits:
		var k: Array = kits[tag]
		var col := 0
		for team in 2:
			for yaw in [PI - 0.6, 0.6]:
				_clear()
				var m := _soldier(0, k[team], false, yaw)
				m.set_state(&"idle", false, 0.0, 0.1)
				for i in 30:
					m.advance(1.0 / 60.0)
				_blit(sheet, await _grab(), col, row)
				col += 1
		row += 1
		print("kits ", tag, " home main ", (k[0]["main"] as Color).to_html(false), " away main ", (k[1]["main"] as Color).to_html(false))
	sheet.save_png("%s/kits_home_away.png" % out)


func _camo_sheet(kits: Dictionary) -> void:
	var sheet := Image.create(CW * 6, CH * 2, false, Image.FORMAT_RGBA8)
	var k: Array = kits.values()[0]
	var row := 0
	for camo in [false, true]:
		var col := 0
		for team in 2:
			for yaw in [PI - 0.6, 0.0, -PI / 2.0]:
				_clear()
				var m := _soldier(0, k[team], camo, yaw)
				m.set_state(&"idle", false, 0.0, 0.1)
				for i in 30:
					m.advance(1.0 / 60.0)
				_blit(sheet, await _grab(), col, row)
				col += 1
		row += 1
	sheet.save_png("%s/solid_vs_camo.png" % out)
	# a dark kit and a light kit in camo too
	if kits.size() > 1:
		var k2: Array = kits.values()[1]
		var s2 := Image.create(CW * 4, CH, false, Image.FORMAT_RGBA8)
		var c := 0
		for team in 2:
			for camo in [false, true]:
				_clear()
				var m := _soldier(0, k2[team], camo, PI - 0.6)
				m.set_state(&"idle", false, 0.0, 0.1)
				for i in 30:
					m.advance(1.0 / 60.0)
				_blit(s2, await _grab(), c, 0)
				c += 1
		s2.save_png("%s/solid_vs_camo_%s.png" % [out, (kits.keys()[1] as String).replace(" ", "_")])


func _pose_sheet(kits: Dictionary) -> void:
	var k: Array = kits.values()[0]
	var poses := [["at ease", &"idle", false, 0.0], ["aiming", &"aim", true, 0.0], ["running", &"run", false, 2.4], ["sprinting", &"sprint", false, 3.4], ["crouching behind cover", &"crouch", false, 0.0], ["peeking over cover", &"peek", true, 0.0]]
	var sheet := Image.create(CW * poses.size(), CH * 2, false, Image.FORMAT_RGBA8)
	for row in 2:
		for i in poses.size():
			_clear()
			var p: Array = poses[i]
			var yaw := (PI - 0.7) if row == 0 else (-PI / 2.0 - 0.15)
			var m := _soldier(0, k[row], false, yaw)
			_cover.visible = (p[1] == &"crouch" or p[1] == &"peek")
			if _cover.visible:
				m.position = Vector3(0, 0, 0.0)
				m.set_hint({"over": true, "lean_side": 1.0})
				m.rotation.y = yaw
			m.set_state(p[1], p[2], p[3], 0.1)
			if p[1] == &"aim" or p[1] == &"peek":
				m.set_hint({"aim": Vector3(0, 0, -1), "engaged": true, "over": true})
			var t := 0.0
			while t < 1.4:
				m.advance(1.0 / 60.0)
				t += 1.0 / 60.0
			_blit(sheet, await _grab(), i, row)
	_cover.visible = false
	sheet.save_png("%s/poses.png" % out)


## HERO next to each reference image (front and three-quarter), for the style comparison.
func _reference_sheet(kits: Dictionary, ref_dir: String) -> void:
	var k: Array = kits.values()[0]
	var refs: Array = []
	for n in ["2.png", "3.png", "4.png"]:
		var im := Image.load_from_file("%s/%s" % [ref_dir, n])
		if im != null:
			refs.append(im)
	if refs.is_empty():
		return
	var sheet := Image.create(CW * 3, CH * refs.size(), false, Image.FORMAT_RGBA8)
	for r in refs.size():
		var im: Image = refs[r]
		var s := minf(float(CW) / im.get_width(), float(CH) / im.get_height())
		im.convert(Image.FORMAT_RGBA8)
		im.resize(int(im.get_width() * s), int(im.get_height() * s), Image.INTERPOLATE_LANCZOS)
		sheet.fill_rect(Rect2i(0, r * CH, CW, CH), Color(0.9, 0.9, 0.9))
		sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i((CW - im.get_width()) / 2, r * CH + (CH - im.get_height()) / 2))
		for v in 2:
			_clear()
			var m := _soldier(0, k[0], false, PI if v == 0 else PI - 0.7)
			m.set_state(&"idle", false, 0.0, 0.1)
			for i in 30:
				m.advance(1.0 / 60.0)
			_blit(sheet, await _grab(), v + 1, r)
	sheet.save_png("%s/reference_compare.png" % out)


# --- real viewer: field shots and frame time -------------------------------------------------------------------------

func _viewer_mode(cmd: String, args: Array) -> void:
	if cmd == "field" and args.size() > 1:
		out = args[1]
	out = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5:
		await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20:
		await process_frame
	if cmd == "perf":
		var secs := float(args[1]) if args.size() > 1 else 12.0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		for v2 in [false, true]:
			for low in [false, true]:
				await _watch(low, v2)
				var times: Array = []
				var draw_calls := 0
				var last := Time.get_ticks_usec()
				var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
				while Time.get_ticks_msec() < t_end:
					if viewer._hold:
						viewer.continue_from_card()
					await process_frame
					var now := Time.get_ticks_usec()
					times.append((now - last) / 1000.0)
					last = now
					draw_calls = maxi(draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
				times = times.slice(30)
				times.sort()
				var sum := 0.0
				for t in times:
					sum += t
				print("PERF %s %s: frames %d avg %.2f ms (%.0f fps) p95 %.2f ms draw_calls %d" % ["v2 GAME" if v2 else "current", "LOW" if low else "HIGH", times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], draw_calls])
				await _finish()
		return
	# field: ten GAME soldiers at broadcast distance, then a closer view
	await _watch(false, true)
	await _until(func(): return viewer.engine.clock_s() > 14.0)
	for i in 20:
		await process_frame
	await _save("field_broadcast_game")
	var ids: Array = viewer.actors.keys()
	var shown := 0
	for id in ids:
		var act: SoldierActor = viewer.actors[id]
		if not act.model.visible or shown >= 4:
			continue
		await _save_crop("field_broadcast_crop_%d" % shown, act, 4.0)
		shown += 1
	viewer.set_view(MatchViewer3D.View.TACTICAL)
	for i in 100:
		await process_frame
	await _save("field_tactical_game")
	viewer.select_soldier(viewer._best_soldier())
	for i in 140:
		await process_frame
	await _save("field_follow_game")
	await _finish()
	await _watch(false, false)
	await _until(func(): return viewer.engine.clock_s() > 14.0)
	for i in 20:
		await process_frame
	await _save("field_broadcast_current")
	await _finish()


func _watch(low: bool, v2: bool) -> void:
	var m: ScheduledMatch = hub.season.matches_for_week(1)[0]
	for s in range(1, 3000):
		m.match_seed = s
		var w := m.weather()
		if not w.is_clear():
			continue
		if MatchEngine.simulate(m.home, m.away, s, m.field(), w, Market.crowd_edge(m.home)).games.size() == 3:
			break
	hub.season.settings.viewer_3d = true
	hub.season.settings.viewer_low_quality = low
	hub.watch_match(m)
	await process_frame
	viewer = hub.viewer
	viewer.set_speed(5.0)
	if v2:
		for a: SoldierActor in viewer.actors.values():
			a.set_model(SoldierV2Model.create(SoldierV2Parts.GAME))
	for i in 10:
		await process_frame


func _finish() -> void:
	if is_instance_valid(viewer):
		viewer.queue_free()
	hub.viewer = null
	hub._root.visible = true
	await process_frame


func _until(cond: Callable, max_frames := 6000) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		if viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		await process_frame
	return false


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func _save_crop(name: String, a: Node3D, factor := 3.0) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var ndc: Vector3 = viewer.cam.to_ndc(a.global_position + Vector3(0, 1.0, 0))
	var c := Vector2((ndc.x * 0.5 + 0.5) * img.get_width(), (0.5 - ndc.y * 0.5) * img.get_height())
	var r := Rect2i(Vector2i(c) - Vector2i(150, 110), Vector2i(300, 220)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var crop := img.get_region(r)
	crop.resize(int(crop.get_width() * factor), int(crop.get_height() * factor), Image.INTERPOLATE_LANCZOS)
	crop.save_png("%s/%s.png" % [out, name])
	print("saved ", name)


## Close-ups of knees, shins, ankles and boots: front, 3/4, side and back at HERO and GAME, standing and mid-stride.
func _legs_sheet(kits: Dictionary) -> void:
	var k: Array = kits.values()[0]
	_cam.look_at_from_position(Vector3(0, 0.75, 3.4), Vector3(0, 0.55, 0), Vector3.UP)
	var sheet := Image.create(CW * 5, CH * 3, false, Image.FORMAT_RGBA8)
	var row := 0
	for case in [[0, &"idle", 0.0], [1, &"idle", 0.0], [0, &"run", 2.4]]:
		for v in VIEWS.size():
			_clear()
			var m := _soldier(case[0], k[1], false, VIEWS[v][1])
			m.set_state(case[1], false, case[2], 0.1)
			for i in 40:
				m.advance(1.0 / 60.0)
			_blit(sheet, await _grab(), v, row)
		row += 1
	sheet.save_png("%s/legs_closeup.png" % out)
