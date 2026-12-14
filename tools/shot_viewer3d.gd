## Launches the real game path (franchise -> hub.watch_match) with the 3D viewer and saves screenshots, or measures
## frame time.
##   godot --path . --windowed --script res://tools/shot_viewer3d.gd -- shots <out dir> [WxH]
##   godot --path . --windowed --script res://tools/shot_viewer3d.gd -- perf [WxH] [seconds]
##   godot --path . --windowed --script res://tools/shot_viewer3d.gd -- killcam <out dir>   (kill cam + highlight reel, High and Low)
##   godot --path . --windowed --script res://tools/shot_viewer3d.gd -- gltfshots <out dir> [WxH] gltf
##   godot --path . --windowed --script res://tools/shot_viewer3d.gd -- anims <out dir> [WxH] [seconds] gltf [basebody parts...]
## Add `gltf` to any command to swap in the imported Meshy soldier (GltfSoldierModel) on every actor; add `basebody` as
## well for the undressed base body (GltfSoldierModel.base_body), and any catalogued part ids with it (PartCatalog, e.g.
## shirt_combat; the old `shirt`, `pants`, `boots`, `helmet` still work) to dress it in that SoldierLoadout.
## Needs a real window (not --headless).
extends SceneTree

var app
var hub
var viewer: MatchViewer3D
var out := "shots/viewer3d"
## `gltf` anywhere in the user args: every actor gets the imported GltfSoldierModel after the viewer opens.
var gltf := false


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	gltf = args.has("gltf")
	args.erase("gltf")
	GltfSoldierModel.base_body = args.has("basebody")
	args.erase("basebody")
	var worn := PackedStringArray()
	const LEGACY := {"shirt": "shirt_combat", "pants": "pants_multicam", "boots": "boots_coyote", "helmet": "helmet_fast"}
	for a in args.duplicate():
		var id: String = LEGACY.get(a, a)
		if PartCatalog.get_part(StringName(id)) != null:
			worn.append(id)
			args.erase(a)
	if not worn.is_empty():
		GltfSoldierModel.default_loadout = SoldierLoadout.of(worn)
	if gltf:
		process_frame.connect(_swap_models)
	var cmd: String = args[0] if args.size() > 0 else "shots"
	var size_arg := ""
	if cmd == "shots" or cmd == "gltfshots" or cmd == "anims" or cmd == "cluster" or cmd == "melee" or cmd == "cues" or cmd == "combat" or cmd == "facing" or cmd == "side" or cmd == "weather" or cmd == "kits" or cmd == "rings" or cmd == "victory" or cmd == "vperf" or cmd == "intro" or cmd == "sizes" or cmd == "replay" or cmd == "killcam" or cmd == "clutch":
		out = args[1] if args.size() > 1 else out
		size_arg = args[2] if args.size() > 2 and cmd != "weather" and cmd != "kits" and cmd != "rings" and cmd != "victory" and cmd != "vperf" and cmd != "intro" and cmd != "sizes" and cmd != "replay" and cmd != "killcam" and cmd != "clutch" else ""
	else:
		size_arg = args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var wh := (size_arg if size_arg != "" else "1600x900").split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	if cmd == "clutch":
		await _clutch_shots()
	elif cmd == "replay":
		await _replay_shots(args[2] if args.size() > 2 else "")
	elif cmd == "killcam":
		await _killcam_shots()
	elif cmd == "rperf":
		await _replay_perf()
	elif cmd == "sizes":
		await _size_shots(args[2] if args.size() > 2 else "")
	elif cmd == "intro":
		await _intro_shots(args[2] if args.size() > 2 else "")
	elif cmd == "iperf":
		await _intro_perf()
	elif cmd == "vperf":
		await _victory_perf()
	elif cmd == "victory":
		await _victory_shots(args[2] if args.size() > 2 else "")
	elif cmd == "rings":
		await _ring_shots()
	elif cmd == "kits":
		await _kit_shots(args[2] if args.size() > 2 else "")
	elif cmd == "weather":
		await _weather_shots(args[2] if args.size() > 2 else "")
	elif cmd == "side":
		await _side()
	elif cmd == "combat":
		await _combat_shots(args[1] if args.size() > 1 else "shots/combat")
	elif cmd == "cues":
		await _cue_shots(args[1] if args.size() > 1 else "shots/cues")
	elif cmd == "melee":
		await _melee_shots(args[1] if args.size() > 1 else "shots/melee")
	elif cmd == "cluster":
		await _cluster_shots(args[1] if args.size() > 1 else "shots/cluster")
	elif cmd == "facestat":
		await _facestat()
	elif cmd == "facing":
		await _facing()
	elif cmd == "perf":
		await _perf(float(args[2]) if args.size() > 2 else 20.0)
	elif cmd == "gltfshots":
		await _gltf_shots()
	elif cmd == "anims":
		await _anim_audit(float(args[3]) if args.size() > 3 else 90.0)
	else:
		await _shots()
	quit(0)


## Start watching a fixture whose seed gives `games` games and (optionally) rain.
func _watch(games: int, rain: bool, low := false) -> void:
	var m: ScheduledMatch = hub.season.matches_for_week(1)[0]
	for s in range(1, 3000):
		m.match_seed = s
		var w := m.weather()
		if rain and (w.kind != Weather.RAIN or w.level < 1):
			continue
		if not rain and not w.is_clear():
			continue
		if MatchEngine.simulate(m.home, m.away, s, m.field(), w, Market.crowd_edge(m.home)).games.size() == games:
			break
	hub.season.settings.viewer_3d = true
	hub.season.settings.viewer_low_quality = low
	hub.watch_match(m)
	await process_frame
	viewer = hub.viewer
	viewer.set_speed(5.0)
	for i in 10: await process_frame


## With the gltf flag, put the imported Meshy soldier on every actor (SoldierActor.set_model frees the default one).
## Connected to process_frame, so actors the viewer adds later get it too.
func _swap_models() -> void:
	if not gltf or not is_instance_valid(viewer):
		return
	for a in viewer.actors.values():
		if not (a.model is GltfSoldierModel):
			a.set_model(GltfSoldierModel.new())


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


## Saves a 3x zoomed crop (400x300 -> 1200x900) centred on `a`.
func _save_crop(name: String, a: Node3D, factor := 4.0) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var ndc: Vector3 = viewer.cam.to_ndc(a.global_position + Vector3(0, 1.0, 0))
	var c := Vector2((ndc.x * 0.5 + 0.5) * img.get_width(), (0.5 - ndc.y * 0.5) * img.get_height())
	var r := Rect2i(Vector2i(c) - Vector2i(150, 110), Vector2i(300, 220)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var crop := img.get_region(r)
	crop.resize(int(crop.get_width() * factor), int(crop.get_height() * factor), Image.INTERPOLATE_LANCZOS)
	crop.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " at ", c)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


## The teamwork cues in a watched match: the faint mark under a soldier the enemy squad has called, and the flinch when fire
## pins a soldier down or catches him from an unseen side: `-- cues <out dir>`.
func _cue_shots(dir: String) -> void:
	out = dir
	DirAccess.make_dir_recursive_absolute(out)
	await _watch(3, false)
	var got := {"called": 0, "suppressed": 0, "surprised": 0}
	var last := {"called": -100.0, "suppressed": -100.0, "surprised": -100.0}
	var frames := 0
	while (got["called"] < 4 or got["suppressed"] < 4 or got["surprised"] < 2) and not viewer.engine.finished and frames < 60000:
		frames += 1
		await process_frame
		if viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		var eng: MatchEngine = viewer.engine
		for c: MatchEngine.Combatant in eng.squads[0] + eng.squads[1]:
			if not c.alive:
				continue
			var kind := ""
			if eng.is_surprised(c):
				kind = "surprised"
			elif eng.is_suppressed(c):
				kind = "suppressed"
			elif eng.is_called(c):
				kind = "called"
			if kind == "" or got[kind] >= 4 or eng.clock_s() - last[kind] < 6.0:
				continue
			last[kind] = eng.clock_s()
			viewer.select_soldier(c.soldier.id)
			for i in (14 if kind == "called" else 3):
				await process_frame
			await _save_crop("%s_%02d" % [kind, got[kind]], viewer.actors[c.soldier.id], 3.0)
			got[kind] += 1
			break
	print("cues saved: ", got)
	await _finish()


## A close fight on purpose: one soldier from each side is put 2.5 m apart on open ground a minute into a watched match and
## the fight is photographed as it plays out (they fire at each other, strafe, back away): `-- melee <out dir>`.
func _melee_shots(dir: String) -> void:
	out = dir
	DirAccess.make_dir_recursive_absolute(out)
	await _watch(3, false)
	var frames := 0
	while viewer.engine.clock_s() < 45.0 and not viewer.engine.finished and frames < 20000:
		frames += 1
		await process_frame
		if viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
	var eng: MatchEngine = viewer.engine
	var a: MatchEngine.Combatant = null
	var b: MatchEngine.Combatant = null
	for c: MatchEngine.Combatant in eng.squads[0]:
		if c.alive and a == null:
			a = c
	for c: MatchEngine.Combatant in eng.squads[1]:
		if c.alive and b == null:
			b = c
	var spot := Vector2.ZERO
	for y in range(-14, 15, 2):
		for x in range(-14, 15, 2):
			var p := Vector2(x, y)
			if not eng.arena.blocked(p) and not eng.arena.blocked(p + Vector2(2.5, 0)) and eng.arena.line_of_sight(p, p + Vector2(2.5, 0)) 					and not ArenaMap.in_spawn_zone(0, p) and not ArenaMap.in_spawn_zone(1, p + Vector2(2.5, 0)):
				spot = p
	a.pos = spot
	a.prev_pos = spot
	b.pos = spot + Vector2(2.5, 0)
	b.prev_pos = b.pos
	viewer.actors[a.soldier.id].snap_to(a.pos)
	viewer.actors[b.soldier.id].snap_to(b.pos)
	viewer.select_soldier(a.soldier.id)
	for i in 12:
		for k in 4:
			await process_frame
		a.hp = maxf(a.hp, 60.0)
		b.hp = maxf(b.hp, 60.0)
		print("melee %d: %.1f m apart, A %s B %s (eng %d / %d, mag %d / %d)" % [i, a.pos.distance_to(b.pos), a.posture, b.posture, a.eng, b.eng, a.mag, b.mag])
		await _save_crop("melee_%02d" % i, viewer.actors[a.soldier.id], 3.0)
	await _finish()


## Screenshots of crowded moments in a watched match (three or more soldiers within 4 m of each other) to check
## that soldiers no longer overlap or vibrate: `-- cluster <out dir>`.
func _cluster_shots(dir: String) -> void:
	out = dir
	DirAccess.make_dir_recursive_absolute(out)
	await _watch(3, false)
	var saved := 0
	var last_clock := -100.0
	var tags: Array[String] = []
	var frames := 0
	while saved < 12 and not viewer.engine.finished and frames < 40000:
		frames += 1
		await process_frame
		if viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		var eng: MatchEngine = viewer.engine
		if eng.clock_s() - last_clock < 4.0:
			continue
		var all: Array = eng.squads[0] + eng.squads[1]
		# The tightest pair of live soldiers, with how many others are near it.
		var best_d := INF
		var best_c: MatchEngine.Combatant = null
		for a: MatchEngine.Combatant in all:
			for b: MatchEngine.Combatant in all:
				if a != b and a.alive and b.alive and a.pos.distance_to(b.pos) < best_d:
					best_d = a.pos.distance_to(b.pos)
					best_c = a
		var best_n := 0
		if best_c != null and best_d < 1.8:
			for b: MatchEngine.Combatant in all:
				if b.alive and best_c.pos.distance_to(b.pos) < 4.0:
					best_n += 1
		if best_n >= 2:
			last_clock = eng.clock_s()
			viewer.select_soldier(best_c.soldier.id)
			for i in 3: await process_frame
			var mn := INF
			for a: MatchEngine.Combatant in all:
				for b: MatchEngine.Combatant in all:
					if a != b and a.alive and b.alive:
						mn = minf(mn, a.pos.distance_to(b.pos))
			print("cluster of %d at %s  (G%d %.0fs, closest pair %.2f m)" % [best_n, best_c.pos, eng.game_number(), eng.clock_s(), mn])
			await _save("cluster_%02d_g%d_%s" % [saved, eng.game_number(), str(eng.mode())])
			saved += 1
	await _finish()


## Screenshots of tracers running along walls and containers (no line may cross one) and of reloading soldiers:
## `-- combat <out dir>`. Prints how many shots the engine fired through walls while watching (must be 0).
func _combat_shots(dir: String) -> void:
	out = dir
	DirAccess.make_dir_recursive_absolute(out)
	await _watch(3, false)
	var tracers := 0
	var reloads := 0
	var last_t := -100.0
	var last_r := -100.0
	var frames := 0
	var reloading_in_cover := 0
	var reload_seen := {}
	var reload_starts := 0
	while (tracers < 6 or reloads < 4) and not viewer.engine.finished and frames < 40000:
		frames += 1
		await process_frame
		if viewer._hold and viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		var eng: MatchEngine = viewer.engine
		var all: Array = eng.squads[0] + eng.squads[1]
		for c: MatchEngine.Combatant in all:
			if c.alive and c.reload_ticks > 0 and not reload_seen.has(c):
				reload_seen[c] = true
				reload_starts += 1
				if c.in_cover() or c.ducked() or c.visible.is_empty():
					reloading_in_cover += 1
			elif c.reload_ticks == 0:
				reload_seen.erase(c)
		if tracers < 6 and eng.clock_s() - last_t > 5.0:
			for c: MatchEngine.Combatant in all:
				if not c.alive or c.lane_target == null or not c.lane_target.alive or eng._tick - c.lane_tick > 0:
					continue
				var near := false
				for w in eng.arena.walls:
					if w.grow(2.5).intersects(Rect2(minf(c.pos.x, c.lane_target.pos.x), minf(c.pos.y, c.lane_target.pos.y), absf(c.pos.x - c.lane_target.pos.x), absf(c.pos.y - c.lane_target.pos.y)), true) and ArenaMap.seg_hits_rect(c.pos, c.lane_target.pos, w.grow(2.5)):
						near = true
						break
				if near:
					last_t = eng.clock_s()
					viewer.select_soldier(c.soldier.id)
					for i in 2: await process_frame
					print("tracer near a wall at %s -> %s  clear line: %s" % [c.pos, c.lane_target.pos, eng.arena.line_of_sight(c.pos, c.lane_target.pos)])
					await _save("tracer_%02d" % tracers)
					tracers += 1
					break
		if reloads < 4 and eng.clock_s() - last_r > 6.0:
			for c: MatchEngine.Combatant in all:
				if c.alive and c.reload_ticks >= 3:
					last_r = eng.clock_s()
					viewer.select_soldier(c.soldier.id)
					for i in 2: await process_frame
					print("reloading: %s posture %s in cover %s ammo %d" % [c.soldier.tag(), c.posture, c.in_cover(), c.mag])
					await _save("reload_%02d" % reloads)
					reloads += 1
					break
	print("reloads started while ducked / in cover / out of contact: %d of %d" % [reloading_in_cover, reload_starts])
	await _finish()


func _shots() -> void:
	await _watch(3, false)
	# TDM overview a few seconds in
	await _until(func(): return viewer.engine.clock_s() > 25.0)
	await _save("01_tdm")
	# a kill lower-third
	if await _until(func(): return viewer.hud.lower_third.is_busy()):
		for i in 50: await process_frame
		await _save("03_kill_lower_third")
	viewer.set_view(MatchViewer3D.View.TACTICAL)
	for i in 120: await process_frame
	await _save("05_tactical")
	viewer.select_soldier(viewer._best_soldier())
	for i in 150: await process_frame
	await _save("06_follow")
	viewer.set_view(MatchViewer3D.View.CINEMATIC)
	viewer.toggle_pause()
	for i in 30: await process_frame
	await _save("07_paused_box_score")
	viewer.toggle_pause()
	viewer.set_view(MatchViewer3D.View.BROADCAST)
	# KOTH
	await _until(func(): return viewer.engine.mode() == MatchEngine.MODE_KOTH and viewer.engine.hill_state() >= 0 and viewer.engine.clock_s() > 40.0, 12000)
	for i in 30: await process_frame
	await _save("02_koth")
	# intermission card
	await _until(func(): return viewer._hold and viewer.hud.card.visible, 12000)
	for i in 20: await process_frame
	await _save("08_intermission")
	await _finish()
	# rain
	await _watch(2, true)
	await _until(func(): return viewer.engine.clock_s() > 30.0)
	for i in 30: await process_frame
	await _save("04_rain")
	await _finish()


## Meshy glTF soldier review (run with `gltf`): broadcast and tactical wide shots, a follow close-up and a zoomed crop.
func _gltf_shots() -> void:
	await _watch(3, false)
	await _until(func(): return viewer.engine.clock_s() > 12.0)
	for i in 20: await process_frame
	var on_screen := 0
	for a in viewer.actors.values():
		var ndc: Vector3 = viewer.cam.to_ndc(a.global_position + Vector3(0, 1.0, 0))
		if a.visible and absf(ndc.x) < 1.0 and absf(ndc.y) < 1.0:
			on_screen += 1
	print("broadcast: %d/%d soldiers in frame" % [on_screen, viewer.actors.size()])
	await _save("gltf_wide_broadcast")
	viewer.set_view(MatchViewer3D.View.TACTICAL)
	for i in 90: await process_frame
	await _save("gltf_wide_tactical")
	viewer.set_view(MatchViewer3D.View.BROADCAST)
	var id = viewer._best_soldier()
	viewer.select_soldier(id)
	for i in 150: await process_frame
	await _save("gltf_closeup_follow")
	await _save_crop("gltf_closeup_crop", viewer.actors[id], 3.0)
	# Hero close-up: a temporary camera in the viewer's world, three-quarter front of the followed soldier.
	viewer.paused = true
	if not viewer.actors[id]._alive:
		for k in viewer.actors:
			if viewer.actors[k]._alive:
				id = k
				break
	var a: SoldierActor = viewer.actors[id]
	# The subject is parked on the open centre spot (the actor stops driving it) so cover never blocks the camera.
	a.set_process(false)
	a.global_position = Vector3(0.0, a.global_position.y, 0.0)
	var cam := Camera3D.new()
	cam.fov = 35.0
	a.get_parent().add_child(cam)
	var shots := [["closeup_hero_front", SoldierModel.IDLE, false, 0.0, 0.0, 1.25, 4.2],
			["closeup_hero_34", SoldierModel.AIM, true, 0.0, 0.6, 1.25, 4.2],
			["closeup_hero_back", SoldierModel.IDLE, false, 0.0, PI + 0.5, 1.25, 4.2],
			["closeup_arm_L", SoldierModel.IDLE, false, 0.0, -1.1, 1.6, 1.5],
			["closeup_arm_R", SoldierModel.IDLE, false, 0.0, 1.1, 1.6, 1.5],
			["pose_run", SoldierModel.RUN, false, 2.4, 1.2, 1.0, 4.6],
			["pose_crouch_aim", SoldierModel.CROUCH, true, 0.0, 0.7, 0.8, 4.2],
			["pose_reload", SoldierModel.RELOAD, false, 0.0, 0.7, 1.1, 4.2],
			["pose_death", SoldierModel.DEATH, false, 0.0, 0.5, 0.4, 5.0]]
	var times := {"pose_run": 0.3, "pose_crouch_aim": 0.5, "pose_reload": 1.3, "pose_death": 99.0}
	for s in shots:
		var m := a.model
		if s[1] == SoldierModel.DEATH:
			m.begin_death(Vector2(0, 1), false)
		m.set_hint({"move": Vector2(0, -1) if s[3] > 0.0 else Vector2.ZERO, "engaged": s[2]})
		m.set_state(s[1], s[2], s[3], 0.0)
		if m is GltfSoldierModel:
			(m as GltfSoldierModel).pose_at(times.get(s[0], 0.4))
		var focus := a.global_position + Vector3(0, s[5], 0)
		cam.global_position = focus + (-m.global_basis.z).rotated(Vector3.UP, s[4]) * s[6] + Vector3(0, 0.7, 0)
		cam.look_at(focus)
		cam.make_current()
		for i in 6: await process_frame
		await _save("gltf_" + s[0])
	# Skin tones (Look.SKIN, light to dark) on a face close-up, then the camo uniform.
	m_idle(a)
	for k in [0, 3, 5, 7]:
		a.set_skin(Look.SKIN[k])
		var focus := a.global_position + Vector3(0, 2.05, 0)
		cam.global_position = focus + (-a.model.global_basis.z).rotated(Vector3.UP, 0.4) * 1.5
		cam.look_at(focus)
		for i in 4: await process_frame
		await _save("gltf_skin_%d" % k)
	viewer.set_camo(true)
	var cf := a.global_position + Vector3(0, 1.25, 0)
	cam.global_position = cf + (-a.model.global_basis.z).rotated(Vector3.UP, 0.4) * 4.2 + Vector3(0, 0.7, 0)
	cam.look_at(cf)
	for i in 4: await process_frame
	await _save("gltf_closeup_camo")
	a.set_process(true)
	cam.queue_free()
	viewer.paused = false
	viewer.cam.camera.make_current()
	for i in 30: await process_frame
	await _save("gltf_wide_broadcast_camo")
	await _finish()


func m_idle(a: SoldierActor) -> void:
	a.model.set_hint({"move": Vector2.ZERO, "engaged": false})
	a.model.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	if a.model is GltfSoldierModel:
		(a.model as GltfSoldierModel).pose_at(0.4)


## Live-match animation audit for GltfSoldierModel (run with `gltf`): every frame, every soldier's actor state against
## the clip the model chose and the one the AnimationPlayer plays. Prints the state -> clip table, mismatches, clip
## flicker (a clip replaced within 0.15 s, hits and deaths aside), gait foot slide (ground speed vs the clip's stride at
## its playback rate) and whether worn parts stay skinned to the skeleton; saves one crop per state seen.
func _anim_audit(secs: float) -> void:
	await _watch(3, false)
	viewer.set_speed(2.0)
	var table := {}       # state -> {clip: frames}
	var shot := {}
	var frames := 0
	var mismatch := 0
	var mismatch_ex := []
	var flicker := 0
	var flick_pairs := {}
	var switches := 0
	var gait_frames := 0
	var slide_frames := 0
	var unbound := 0
	var since := {}       # actor id -> seconds on the current clip
	var last := {}
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < t_end and is_instance_valid(viewer):
		if viewer._hold:
			viewer.continue_from_card()
		await process_frame
		var dt := get_root().get_process_delta_time()
		for id in viewer.actors:
			var a: SoldierActor = viewer.actors[id]
			if not (a.model is GltfSoldierModel):
				continue
			var m := a.model as GltfSoldierModel
			var ap := m.animation_player()
			var st := String(a.state)
			var clip := m.current_clip()
			frames += 1
			if not table.has(st):
				table[st] = {}
			table[st][clip] = int(table[st].get(clip, 0)) + 1
			var a_clip: Animation = ap.get_animation(clip) if ap.has_animation(clip) else null
			var playing := ap.current_animation == String(clip) or (a_clip != null and a_clip.loop_mode == Animation.LOOP_NONE and ap.current_animation == "")
			if a_clip == null or not playing:
				mismatch += 1
				if mismatch_ex.size() < 8:
					mismatch_ex.append("%s:%s/%s" % [st, clip, ap.current_animation])
			if last.get(id, &"") != clip:
				var cur := String(last.get(id, ""))
				if cur != "" and float(since.get(id, 9.0)) < 0.15 and not cur.begins_with("hit_") and not String(clip).begins_with("hit_") and not String(clip).begins_with("death_"):
					flicker += 1
					var pair := "%s>%s" % [cur, clip]
					flick_pairs[pair] = int(flick_pairs.get(pair, 0)) + 1
				if cur != "":
					switches += 1
				last[id] = clip
				since[id] = 0.0
			else:
				since[id] = float(since.get(id, 0.0)) + dt
			if a_clip != null and GltfSoldierModel._is_gait(clip) and a._speed > 0.3:
				gait_frames += 1
				var stride: float = a_clip.get_meta("speed", 0.0) * GltfSoldierModel.ACTOR_SCALE * ap.speed_scale
				if stride > 0.0 and absf(a._speed / stride - 1.0) > 0.25:
					slide_frames += 1
			for mi in m.worn_instances():
				if mi.skeleton.is_empty() or mi.get_node_or_null(mi.skeleton) != m.skeleton():
					unbound += 1
			if not shot.has(st) and a.model.is_visible_in_tree():
				shot[st] = true
				viewer.select_soldier(id)
				await _save_crop("anim_%s_%s" % [st.to_lower(), clip], a, 3.0)
	print("ANIM frames %d (soldier-frames), clip switches %d, mismatches %d %s, flicker %d, gait slide >25%%: %d / %d, unbound worn parts %d" % [
		frames, switches, mismatch, mismatch_ex, flicker, slide_frames, gait_frames, unbound])
	var fp := flick_pairs.keys()
	fp.sort_custom(func(x, y): return flick_pairs[x] > flick_pairs[y])
	print("ANIM flicker pairs: ", fp.slice(0, 12).map(func(k): return "%s %d" % [k, flick_pairs[k]]))
	for st in table:
		var row: Dictionary = table[st]
		var parts := []
		for c in row:
			parts.append("%s %d" % [c, row[c]])
		print("ANIM %-10s %s" % [st, ", ".join(parts)])
	await _finish()


func _perf(secs: float) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for low in [false, true]:
		await _watch(3, true, low)
		var times: Array = []
		var draw_calls := 0
		var prims := 0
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
			prims = maxi(prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		times = times.slice(30)
		times.sort()
		var sum := 0.0
		for t in times:
			sum += t
		print("PERF %s 5x rain: frames %d avg %.2f ms (%.0f fps) p95 %.2f ms max %.2f ms draw_calls %d prims %d process %.2f ms" % [
			"LOW" if low else "HIGH", times.size(), sum / times.size(), 1000.0 * times.size() / sum,
			times[int(times.size() * 0.95)], times[-1], draw_calls, prims, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
		await _finish()


## Close-ups in the real viewer: one soldier running toward +x, -x, +z, -z, then one firing at a target.
func _facing() -> void:
	await _watch(3, false)
	viewer.paused = true  # the engine stands still; we drive one actor by hand
	var ids: Array = viewer.actors.keys()
	var me: SoldierActor = viewer.actors[ids[0]]
	var foe: SoldierActor = viewer.actors[ids[5]]
	for k in range(2, 10):  # park everyone else far away
		viewer.actors[ids[k]].snap_to(Vector2(-40 + k * 3, -25))
	viewer.actors[ids[1]].snap_to(Vector2(-40, 25))
	viewer.select_soldier(ids[0])
	viewer.cam.snap()
	for f in 10: await process_frame
	var dirs := {"run_plus_x": Vector2(1, 0), "run_minus_x": Vector2(-1, 0), "run_plus_z": Vector2(0, 1), "run_minus_z": Vector2(0, -1)}
	foe.snap_to(Vector2(30, 30))
	for name in dirs:
		var d: Vector2 = dirs[name]
		me.snap_to(Vector2.ZERO)
		var p := Vector2.ZERO
		for tick in 4:
			me.push_snapshot({"pos": p + d * 3.0, "prev_pos": p, "posture": &"bounding"})
			p += d * 3.0
			for f in 30: await process_frame
			if tick == 2:
				await _save_crop("facing_" + name, me)
	# firing at a target 8 m away on +x, then on -z
	me.snap_to(Vector2.ZERO)
	foe.snap_to(Vector2(8, 0))
	me.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "firing": true, "target_pos": Vector2(8, 0), "posture": &"point"})
	for f in 60: await process_frame
	await _save_crop("facing_fire_plus_x", me)
	foe.snap_to(Vector2(0, -8))
	me.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "firing": true, "target_pos": Vector2(0, -8), "posture": &"point"})
	for f in 60: await process_frame
	await _save_crop("facing_fire_minus_z", me)
	await _finish()


## How often does a moving, non-firing soldier face away from where he is going in a live match?
func _facestat() -> void:
	await _watch(3, false)
	viewer.set_speed(2.0)
	var last := {}
	var n := 0
	var back := 0
	var by_state := {}
	var dbg_id := -1
	var dbg_left := -1
	var tprev := Time.get_ticks_usec()
	for f in 2400:
		await process_frame
		var tnow := Time.get_ticks_usec()
		var dtm := (tnow - tprev) / 1e6
		tprev = tnow
		if viewer._hold:
			viewer.continue_from_card()
		for id in viewer.actors:
			var a: SoldierActor = viewer.actors[id]
			if last.has(id) and a._alive:
				var v: Vector3 = (a.position - last[id]) / maxf(dtm, 0.0001)
				v.y = 0.0
				if v.length() > 2.0:
					var fw := -a.global_transform.basis.z
					var dot := v.normalized().dot(fw)
					n += 1
					var st := String(a.state) + ("+fire" if a._snap.get("firing", false) else "")
					if not by_state.has(st):
						by_state[st] = [0, 0]
					by_state[st][0] += 1
					if dot < -0.3:
						var bucket := "t%d" % int(a._elapsed / a.tick_seconds * 5.0)
						by_state[bucket] = by_state.get(bucket, 0) + 1
						back += 1
						if dbg_left < 0 and String(a.state) == "run" and not a._snap.get("firing", false):
							dbg_id = id
							dbg_left = 40
						by_state[st][1] += 1
			if id == dbg_id and dbg_left > 0:
				dbg_left -= 1
				var mv: Vector3 = (a.position - last.get(id, a.position))
				print("DBG %s st=%s spd=%.2f vel_ang=%.0f yaw=%.0f t=%.2f/%.2f tgt=%s posture=%s" % [id, a.state, a._speed, rad_to_deg(atan2(-mv.x, -mv.z)), rad_to_deg(a._yaw), a._elapsed, a.tick_seconds, a._target, a._snap.get("posture")])
			last[id] = a.position
	print("FACESTAT moving samples %d, facing backward %d  by state [n, back]: %s" % [n, back, by_state])
	await _finish()


## Side-on close-ups (camera 4 m off to the +z side, low) of one soldier: run (+x), aim (+x), reload, celebrate, hit,
## then the same soldier under the normal broadcast camera. Real viewer, HUD hidden for the side views.
func _side() -> void:
	await _watch(3, false)
	viewer.paused = true
	var ids: Array = viewer.actors.keys()
	var me: SoldierActor = viewer.actors[ids[0]]
	var foe: SoldierActor = viewer.actors[ids[5]]
	for k in range(1, 10):
		viewer.actors[ids[k]].snap_to(Vector2(-40 + k * 3, -25))
	var side_cam := Camera3D.new()
	side_cam.fov = 35.0
	viewer._world.add_child(side_cam)
	viewer.hud.visible = false
	viewer._bar.visible = false
	viewer.get_node("RosterAway").visible = false
	viewer.get_node("RosterHome").visible = false
	viewer.cam.camera.current = false
	side_cam.current = true
	foe.snap_to(Vector2(10, 0))
	var base := {"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "target_pos": Vector2(10, 0), "posture": &"point"}
	var cases := {
		"run": {"pos": Vector2(3, 0), "prev_pos": Vector2.ZERO, "posture": &"bounding"},
		"aim": {"firing": true, "target_pos": Vector2(10, 0)},
		"reload": {"reload_ticks": 4},
		"crouch": {"posture": &"ducked", "target_pos": Vector2(10, 0)},
		"peek": {"posture": &"peeking", "firing": true, "target_pos": Vector2(10, 0)},
		"celebrate": {},
	}
	for name in cases:
		var snap: Dictionary = base.duplicate()
		snap.merge(cases[name], true)
		me.snap_to(snap["prev_pos"])
		me.celebrating = name == "celebrate"
		me.push_snapshot(snap)
		var t_end := Time.get_ticks_msec() + 380
		while Time.get_ticks_msec() < t_end or name != "run" and Time.get_ticks_msec() < t_end + 600:
			if name == "run" and Time.get_ticks_msec() > t_end:
				break
			await process_frame
			var c := me.position + Vector3(0, 1.0, 0)
			side_cam.look_at_from_position(Vector3(c.x, 1.2, c.z + 4.5), c, Vector3.UP)
		for f in 3: await process_frame
		var c2 := me.position + Vector3(0, 1.0, 0)
		side_cam.look_at_from_position(Vector3(c2.x, 1.2, c2.z + 4.5), c2, Vector3.UP)
		await RenderingServer.frame_post_draw
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/side_%s.png" % [out, name])
		print("saved side_", name)
	me.celebrating = false
	# the broadcast camera, soldier running toward +x, cropped
	side_cam.current = false
	viewer.cam.camera.current = true
	viewer.hud.visible = true
	me.snap_to(Vector2(-10, 0))
	viewer.select_soldier(ids[0])
	viewer.cam.snap()
	for f in 30: await process_frame
	me.push_snapshot({"pos": Vector2(-7, 0), "prev_pos": Vector2(-10, 0), "posture": &"bounding"})
	for f in 20: await process_frame
	await _save_crop("side_broadcast_follow_run", me)
	await _finish()


## Start watching a fixture whose weather is (kind, level) (kind &"" = clear).
func _watch_weather(kind: StringName, level: int, low := false) -> void:
	var m: ScheduledMatch = hub.season.matches_for_week(1)[0]
	for s in range(1, 20000):
		m.match_seed = s
		var w := m.weather()
		if kind == &"" and w.is_clear():
			break
		if kind != &"" and w.kind == kind and w.level == level and (level == 1 or w.coverage > 0.3):
			break
	hub.season.settings.viewer_3d = true
	hub.season.settings.viewer_low_quality = low
	hub.watch_match(m)
	await process_frame
	viewer = hub.viewer
	viewer.set_speed(5.0)
	for i in 10: await process_frame


## Broadcast + close-follow shots for light/inclement rain and snow, and a clear match. `only` = e.g. "rain2".
func _weather_shots(only: String) -> void:
	var cases := [["clear", &"", 0], ["rain1", &"rain", 1], ["rain2", &"rain", 2], ["snow1", &"snow", 1], ["snow2", &"snow", 2]]
	for c in cases:
		if only != "" and only != c[0]:
			continue
		await _watch_weather(c[1], c[2])
		await _until(func(): return viewer.engine.clock_s() > 15.0)
		for i in 20: await process_frame
		await _save("wx_%s_broadcast" % c[0])
		# one soldier on the deepest patch cell, running, followed up close
		viewer.paused = true
		var w: Weather = viewer.engine.weather
		var best := Vector2.ZERO
		var best_d := -1.0
		for y in Weather.ROWS:
			for x in Weather.COLS:
				var d := w.cell_depth(x, y)
				var p := Vector2(x + 0.5 - ArenaMap.HALF.x, y + 0.5 - ArenaMap.HALF.y)
				if d > best_d and absf(p.x) < 30.0 and absf(p.y) < 20.0:
					best_d = d
					best = p
		var ids: Array = viewer.actors.keys()
		var me: SoldierActor = viewer.actors[ids[0]]
		for k in range(1, 10):
			viewer.actors[ids[k]].snap_to(Vector2(-40 + k * 3, -27))
		viewer.select_soldier(ids[0])
		me.snap_to(best + Vector2(-3, 0))
		viewer.cam.snap()
		var kind: StringName = w.kind if not w.is_clear() else &""
		for tick in 4:
			var from := best + Vector2(-3 + tick * 1.5, 0)
			me.push_snapshot({"pos": from + Vector2(1.5, 0), "prev_pos": from, "posture": &"bounding", "ground": kind, "ground_depth": 1.0})
			for f in 30: await process_frame
		await _save_crop("wx_%s_follow" % c[0], me)
		await _finish()


const KIT_PAIRS := [["DET", "SDV"], ["ATL", "NSH"], ["CHI", "IND"], ["REN", "BOS"], ["NSH", "DEN"], ["BKN", "CHI"]]


## Broadcast, tactical and follow shots for matchups whose default kits clash (home abbrev, away abbrev).
func _kit_shots(only: String) -> void:
	var by_abbrev := {}
	for wk: Array in hub.season.schedule:
		for m: ScheduledMatch in wk:
			by_abbrev[m.home.abbrev] = m.home
			by_abbrev[m.away.abbrev] = m.away
	app.visible = false
	for pr in KIT_PAIRS:
		var tag: String = "%s_v_%s" % [pr[1], pr[0]]  # AWAY @ HOME
		if only != "" and only != tag:
			continue
		var m := ScheduledMatch.new()
		m.home = by_abbrev[pr[0]]
		m.away = by_abbrev[pr[1]]
		m.match_seed = 77
		viewer = MatchViewer3D.new()
		viewer.setup(m)
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(viewer)
		for i in 5: await process_frame
		viewer.set_speed(5.0)
		await _until(func(): return viewer.engine.clock_s() > 14.0)
		for i in 20: await process_frame
		var k := TeamKit.outfits(m.home, m.away)
		print("KIT %s: home main %s trim %s | away main %s trim %s | dE %.1f" % [tag, k[0]["main"].to_html(false), k[0]["trim"].to_html(false), k[1]["main"].to_html(false), k[1]["trim"].to_html(false), TeamKit.delta_e(k[0]["main"], k[1]["main"])])
		await _save("kit_%s_broadcast" % tag)
		viewer.set_view(MatchViewer3D.View.TACTICAL)
		for i in 100: await process_frame
		await _save("kit_%s_tactical" % tag)
		viewer.select_soldier(viewer._best_soldier())
		for i in 120: await process_frame
		await _save("kit_%s_follow" % tag)
		viewer.paused = true
		var home_id: int = viewer.engine.squads[0][0].soldier.id
		var away_id: int = viewer.engine.squads[1][0].soldier.id
		viewer.cam.follow(home_id)
		viewer.cam.follow_distance = 9.0
		viewer.cam.snap()
		for i in 15: await process_frame
		await _save_crop("kit_%s_close_home" % tag, viewer.actors[home_id])
		viewer.cam.follow(away_id)
		viewer.cam.snap()
		for i in 15: await process_frame
		await _save_crop("kit_%s_close_away" % tag, viewer.actors[away_id])
		viewer.queue_free()
		await process_frame
		await process_frame


## Ground rings: broadcast in rain, a cluster of mixed-HP soldiers (full, hurt, critical, dead) close up, and follow.
func _ring_shots() -> void:
	await _watch_weather(&"rain", 2)
	await _until(func(): return viewer.engine.clock_s() > 12.0)
	for i in 20: await process_frame
	await _save("ring_rain_broadcast")
	viewer.paused = true
	var ids: Array = viewer.actors.keys()
	var cluster := Vector2(0, 8)
	for k in ids.size():
		viewer.actors[ids[k]].snap_to(Vector2(-40 + k * 3, -27))
	var hps := [100.0, 70.0, 45.0, 22.0, 6.0, 100.0, 60.0, 30.0]
	for k in hps.size():
		var a: SoldierActor = viewer.actors[ids[k]]
		var p := cluster + Vector2(cos(k * 0.8) * (1.3 + 0.5 * (k % 3)), sin(k * 0.8) * (1.3 + 0.5 * (k % 3)))
		a.snap_to(p)
		a.push_snapshot({"pos": p, "prev_pos": p, "hp": 100.0, "alive": true, "posture": &"point"})
	for f in 30: await process_frame
	for k in hps.size():
		var a: SoldierActor = viewer.actors[ids[k]]
		a.push_snapshot({"pos": Vector2(a.position.x, a.position.z), "prev_pos": Vector2(a.position.x, a.position.z), "hp": hps[k], "alive": true, "posture": &"point"})
	viewer.actors[ids[8]].push_snapshot({"pos": Vector2(0, 8), "prev_pos": Vector2(0, 8), "hp": 0.0, "alive": false})
	viewer.actors[ids[8]].snap_to(cluster + Vector2(2.5, 0.5))
	viewer.select_soldier(ids[2])
	viewer.cam.snap()
	for f in 8: await process_frame
	await _save_crop("ring_cluster_trail", viewer.actors[ids[2]], 3.0)
	for f in 60: await process_frame
	await _save_crop("ring_cluster", viewer.actors[ids[2]], 3.0)
	await _save("ring_follow_full")
	await _finish()


## [tag, home abbrev, away abbrev, wanted games, wanted winner index (0 home, 1 away)]
const VICTORY_CASES := [
	["home_win_koth", "BKN", "BOS", 2, 0],
	["away_win_sd", "CHI", "IND", 3, 1],
	["away_win_2", "BOS", "BKN", 2, 1],
	["clash_dark", "DET", "SDV", 2, 1],
]


## Storyboard of the victory screen through the real viewer: FINAL slam, celebration, MVP start / end of the
## count-up, leaders. Matches are picked by seed so a home win, an away win in sudden death and a KOTH final show up.
func _victory_shots(only: String) -> void:
	var by_abbrev := {}
	for wk: Array in hub.season.schedule:
		for m: ScheduledMatch in wk:
			by_abbrev[m.home.abbrev] = m.home
			by_abbrev[m.away.abbrev] = m.away
	app.visible = false
	for vc in VICTORY_CASES:
		if only != "" and only != vc[0]:
			continue
		var m := ScheduledMatch.new()
		m.home = by_abbrev[vc[1]]
		m.away = by_abbrev[vc[2]]
		var found := false
		for sd in range(1, 4000):
			m.match_seed = sd   # the weather is rolled from the seed
			var r := MatchEngine.simulate(m.home, m.away, sd, m.field(), m.weather(), Market.crowd_edge(m.home))
			if r.games.size() == vc[3] and r.winner_index == vc[4]:
				found = true
				break
		print("seed found: ", found)
		viewer = MatchViewer3D.new()
		viewer.low_quality = only == "" and false
		viewer.setup(m)
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(viewer)
		for i in 5: await process_frame
		viewer.engine.record = false
		viewer.engine.visual_events.clear()
		while viewer.engine.step():
			pass
		viewer.engine.record = true
		viewer._push_all(true)
		viewer.cam.snap()
		viewer.hud.push_events([{"t": "match_end"}])
		viewer._hold = true
		var v: BroadcastVictory = viewer.victory
		var res := viewer.engine.result()
		print("VICTORY %s: %s v %s, series %s, final game %s, mvp %s" % [vc[0], vc[2], vc[1], res.score, res.games[-1]["mode"], res.mvp_id])
		var tag: String = vc[0]
		while v._t < 0.62: await process_frame
		await _save("vic_%s_1a_slam" % tag)
		while v._t < 2.0: await process_frame
		await _save("vic_%s_1b_final" % tag)
		v.seek(3.2)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 1500: await process_frame
		await _save("vic_%s_2_celebration" % tag)
		# confetti: three frames 120 ms apart, cropped to the upper middle where the pieces fall
		for k in 3:
			t0 = Time.get_ticks_msec()
			while Time.get_ticks_msec() - t0 < 120: await process_frame
			await RenderingServer.frame_post_draw
			var cimg := root.get_viewport().get_texture().get_image().get_region(Rect2i(300, 80, 700, 330))
			cimg.save_png("%s/vic_%s_2c%d_confetti.png" % [out, tag, k])
		v.seek(6.4)
		t0 = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 900: await process_frame
		await _save("vic_%s_3a_mvp_start" % tag)
		while v._t < BroadcastVictory.BEAT_AT[2] + 3.55: await process_frame
		await _save("vic_%s_3b_mvp_end" % tag)
		v.seek(10.5)
		while v._t < 12.6: await process_frame
		await _save("vic_%s_4_leaders" % tag)
		viewer.queue_free()
		await process_frame
		await process_frame


## Frame time over the whole victory screen (about 12 s) in High and Low quality.
func _victory_perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var by_abbrev := {}
	for wk: Array in hub.season.schedule:
		for m: ScheduledMatch in wk:
			by_abbrev[m.home.abbrev] = m.home
			by_abbrev[m.away.abbrev] = m.away
	app.visible = false
	for low in [false, true]:
		var m := ScheduledMatch.new()
		m.home = by_abbrev["CHI"]
		m.away = by_abbrev["IND"]
		m.match_seed = 5
		viewer = MatchViewer3D.new()
		viewer.low_quality = low
		viewer.setup(m)
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(viewer)
		for i in 5: await process_frame
		viewer.engine.record = false
		while viewer.engine.step():
			pass
		viewer.engine.record = true
		viewer._push_all(true)
		viewer.cam.snap()
		viewer.hud.push_events([{"t": "match_end"}])
		viewer._hold = true
		var v: BroadcastVictory = viewer.victory
		var times: Array = []
		var calls := 0
		var last := Time.get_ticks_usec()
		while v._t < 13.0:
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
			calls = maxi(calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		times = times.slice(10)
		times.sort()
		var sum := 0.0
		for t in times:
			sum += t
		print("VPERF %s: frames %d avg %.2f ms (%.0f fps) p95 %.2f ms max %.2f ms draw_calls %d" % ["LOW" if low else "HIGH", times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], times[-1], calls])
		viewer.queue_free()
		await process_frame


func _teams_by_abbrev() -> Dictionary:
	var by := {}
	for t: Team in hub.season.league.teams:
		by[t.abbrev] = t
	return by


func _fixture(home: Team, away: Team, week: int, stage: StringName, seed_value: int) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.home = home
	m.away = away
	m.week = week
	m.stage = stage
	m.match_seed = seed_value
	return m


## Storyboard of the broadcast intro for a named-rivalry game, a playoff game, a plain game, a clash-prone pair in rain.
func _intro_shots(only: String) -> void:
	var season: Season = hub.season
	app.visible = false
	var by := _teams_by_abbrev()
	var cases: Array = []
	if only == "" or only == "named" or only == "plain" or only == "rain":
		for i in 6:
			season.sim_week()
	var week := season.week
	var rain_seed := 1
	var probe := _fixture(by["CHI"], by["IND"], week, Season.STAGE_REGULAR, 1)
	for sd in range(1, 4000):
		probe.match_seed = sd
		var w := probe.weather()
		if w.kind == Weather.RAIN and w.level >= 1:
			rain_seed = sd
			break
	cases.append(["named", _fixture(by["LOU"], by["IND"], week, Season.STAGE_REGULAR, 5)])
	cases.append(["plain", season.matches_for_week(week)[0]])
	cases.append(["rain_clash", _fixture(by["CHI"], by["IND"], week, Season.STAGE_REGULAR, rain_seed)])
	if only == "" or only == "playoff":
		season.sim_to_end_of_regular_season()
		var po: Array = season.matches_for_week(season.regular_weeks + 1)
		if not po.is_empty():
			cases.append(["playoff", po[0]])
	for c in cases:
		if only != "" and only != c[0] and not (only == "named" and c[0] == "rain_clash"):
			if only != "all":
				continue
		var m: ScheduledMatch = c[1]
		viewer = MatchViewer3D.new()
		viewer.season = season
		viewer.intro_enabled = true
		viewer.setup(m)
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(viewer)
		for i in 6: await process_frame
		var it: BroadcastIntro = viewer.intro
		var ba: Array = it._beat_at
		var ncards: int = it._cards.size()
		var kinds: Array = []
		for cd in it._cards:
			kinds.append(cd["kind"])
		print("INTRO %s: %s at %s, cards %s, length %.1f s" % [c[0], m.away.abbrev, m.home.abbrev, kinds, it.duration()])
		var B := BroadcastIntro.Beat
		var shots: Array = [["1_open", 1.9], ["2_clash", ba[B.CLASH] + 0.85], ["2_clash_names", ba[B.CLASH] + 2.4], ["2_matchup", ba[B.MATCHUP] + 2.0],
			["3_home_lineup_a", ba[B.HOME] + 1.2], ["3_home_lineup_b", ba[B.HOME] + 3.6], ["3_away_lineup", ba[B.AWAY] + 3.6]]
		for k in it.star_count():
			shots.append(["3s_star%d_a" % k, it.star_start(k) + 0.9])   # the push-in
			shots.append(["3s_star%d_b" % k, it.star_start(k) + 2.8])   # all the lines in
		for k in ncards:
			shots.append(["4_card%d" % k, it.card_start(k) + 1.2])
		shots.append(["5_game1", ba[B.FINISH] + 1.2])
		for sh in shots:
			it.seek(sh[1])
			if viewer.istage != null:
				viewer.istage.seek(sh[1])
			for i in 5: await process_frame
			await _save("intro_%s_%s" % [c[0], sh[0]])
		viewer.queue_free()
		await process_frame
		await process_frame


## Frame time while the intro plays (High and Low).
func _intro_perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var season: Season = hub.season
	app.visible = false
	var by := _teams_by_abbrev()
	for low in [false, true]:
		viewer = MatchViewer3D.new()
		viewer.low_quality = low
		viewer.season = season
		viewer.intro_enabled = true
		viewer.setup(_fixture(by["CHI"], by["IND"], season.week, Season.STAGE_REGULAR, 7))
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(viewer)
		for i in 5: await process_frame
		var it: BroadcastIntro = viewer.intro
		var times: Array = []
		var calls := 0
		var last := Time.get_ticks_usec()
		while viewer.intro != null:
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
			calls = maxi(calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		times = times.slice(10)
		times.sort()
		var sum := 0.0
		for t in times:
			sum += t
		print("IPERF %s: frames %d avg %.2f ms (%.0f fps) p95 %.2f ms max %.2f ms draw_calls %d" % ["LOW" if low else "HIGH", times.size(), sum / times.size(), 1000.0 * times.size() / sum, times[int(times.size() * 0.95)], times[-1], calls])
		viewer.queue_free()
		await process_frame


## Canvas sizes the project's stretch settings (canvas_items, expand, 1600x900 design) produce for real displays:
## [label, display, canvas w, canvas h]. A SubViewport of the canvas size stands in for the window.
const CANVASES := [
	["16x9", "1920x1080", 1600, 900],
	["16x10", "1920x1200", 1600, 1000],
	["21x9", "2560x1080", 2133, 900],
	["32x9", "3440x1440", 2150, 900],
	["3x2", "2256x1504", 1600, 1067],
	["4x3", "1600x1200", 1600, 1200],
]


func _canvas_save(sv: SubViewport, name: String) -> void:
	await RenderingServer.frame_post_draw
	sv.get_texture().get_image().save_png("%s/size_%s.png" % [out, name])
	print("saved size_", name, " ", sv.size)


## Intro beats, the in-match HUD and the victory screen at each canvas size.
func _size_shots(only: String) -> void:
	var season: Season = hub.season
	app.visible = false
	var by := _teams_by_abbrev()
	for cv in CANVASES:
		if only != "" and only != cv[0]:
			continue
		var tag: String = cv[0]
		var sv := SubViewport.new()
		sv.size = Vector2i(cv[2], cv[3])
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(sv)
		var m := _fixture(by["LOU"], by["IND"], season.week, Season.STAGE_REGULAR, 5)
		viewer = MatchViewer3D.new()
		viewer.season = season
		viewer.intro_enabled = true
		viewer.setup(m)
		viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
		sv.add_child(viewer)
		for i in 6: await process_frame
		var it: BroadcastIntro = viewer.intro
		var ba: Array = it._beat_at
		var B := BroadcastIntro.Beat
		for sh in [["intro_open", ba[B.OPEN] + 2.15], ["intro_clash", ba[B.CLASH] + 2.4], ["intro_matchup", ba[B.MATCHUP] + 3.0], ["intro_lineup", ba[B.HOME] + 3.6], ["intro_star", it.star_start(it.star_count() - 1) + 2.8], ["intro_card", it.card_start(0) + 1.2], ["intro_finish", ba[B.FINISH] + 1.2]]:
			it.seek(sh[1])
			if viewer.istage != null:
				viewer.istage.seek(sh[1])
			for i in 5: await process_frame
			await _canvas_save(sv, "%s_%s" % [tag, sh[0]])
		it.seek(ba[-1] - 0.05)
		for i in 90: await process_frame
		await _canvas_save(sv, "%s_hud" % tag)
		# finish the match instantly and play the victory screen
		viewer.engine.record = false
		viewer.engine.visual_events.clear()
		while viewer.engine.step():
			pass
		viewer.engine.record = true
		viewer._push_all(true)
		viewer.cam.snap()
		viewer.hud.push_events([{"t": "match_end"}])
		viewer._hold = true
		var v: BroadcastVictory = viewer.victory
		for i in 3: await process_frame
		v.seek(1.9)
		for i in 5: await process_frame
		await _canvas_save(sv, "%s_final" % tag)
		v.seek(3.4)
		var tc := Time.get_ticks_msec()
		while Time.get_ticks_msec() - tc < 1500: await process_frame
		await _canvas_save(sv, "%s_celebration" % tag)
		v.seek(6.4)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 2200: await process_frame
		await _canvas_save(sv, "%s_mvp" % tag)
		v.seek(12.6)
		for i in 20: await process_frame
		await _canvas_save(sv, "%s_leaders" % tag)
		viewer.queue_free()
		sv.queue_free()
		await process_frame
		await process_frame


# --- round replay storyboard + perf --------------------------------------------------------------------------

func _waitf(cond: Callable, max_frames := 4000) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await process_frame
	return false


## A viewer on a 3-game match (TDM, KOTH, sudden death) with replays on and no intro, speed 5.
func _replay_viewer(low: bool, seed_value := -1) -> void:
	app.visible = false
	var by := _teams_by_abbrev()
	var m := _fixture(by["CHI"], by["IND"], 1, &"regular", 5)
	var seed_found := seed_value
	if seed_found < 0:
		for sd in range(1, 4000):
			m.match_seed = sd
			var r := MatchEngine.simulate(m.home, m.away, sd, m.field(), m.weather(), Market.crowd_edge(m.home))
			if r.games.size() == 3 and r.games[2]["rounds"].size() >= 3 and m.weather().is_clear():
				seed_found = sd
				break
	m.match_seed = seed_found
	print("replay seed ", seed_found)
	viewer = MatchViewer3D.new()
	viewer.low_quality = low
	viewer.replay_enabled = true
	viewer.setup(m)
	viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(viewer)
	for i in 5: await process_frame
	viewer.set_speed(5.0)


## Runs the live match until a replay starts (continuing past cards), returns false if none came.
func _to_next_replay() -> bool:
	for i in 400000:
		if viewer._rp != MatchViewer3D.Replay.NONE:
			return true
		if viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
			viewer.continue_from_card()
		if viewer.engine.finished and viewer.victory != null:
			return false
		await process_frame
	return false


func _story(tag: String) -> void:
	var st := "%s" % tag
	print("REPLAY %s: %s | %s | %s" % [tag, viewer.last_plan.get("title"), viewer.last_plan.get("headline"), viewer.last_plan.get("desc")])
	await _waitf(func(): return viewer._rp_ui != null and viewer._rp_ui.enter_p > 0.3)
	await _save("rp_%s_1_enter" % st)
	await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot in [&"track", &"ots"] and viewer._rp_ui.play_t > 1.0)
	await _save("rp_%s_2_track" % st)
	await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot in [&"push", &"victim"] and viewer._rp_stage.rate < 0.4 and viewer._rp_stage.shake_age > 5.0)
	await _save("rp_%s_3_slowmo" % st)
	await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shake_age < 0.2)
	await _save("rp_%s_4_shake" % st)
	await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot == &"pull" and viewer._rp_stage.rt > viewer._rp_stage.key_time + 1.6)
	await _save("rp_%s_5_pull" % st)
	await _waitf(func(): return viewer._rp_ui != null and viewer._rp_ui.exit_p > 0.3)
	await _save("rp_%s_6_exit" % st)
	await _waitf(func(): return viewer._rp == MatchViewer3D.Replay.NONE)


## Watch until a clutch moment starts (slow-mo + punch-in) and capture it mid-way.
func _clutch_shots() -> void:
	await _watch(2, false)
	var guard := 0
	while not viewer.clutch_active() and guard < 60000:
		guard += 1
		await process_frame
	for i in 36: await process_frame   # into the hold of the slow-mo
	root.get_viewport().get_texture().get_image().save_png("%s/clutch.png" % out)
	print("clutch scale %.2f" % viewer.clutch_time_scale())


func _replay_shots(only: String) -> void:
	await _replay_viewer(false)
	var n := 0
	while true:
		var got: bool = await _to_next_replay()
		if not got:
			break
		n += 1
		var plan: Dictionary = viewer.last_plan
		var game := viewer.engine.game_number()
		var tag := ""
		if String(plan.get("scope")) == "round":
			tag = "sd_round%d" % viewer._rec.round_no
		else:
			tag = "g%d_%s" % [game, String(MatchEngine.MODE_SHORT.get(viewer.engine.mode(), "")).to_lower()]
		if only == "" or tag.begins_with(only) or only == "all":
			await _story(tag)
		else:
			await _waitf(func(): return viewer._rp == MatchViewer3D.Replay.NONE, 20000)
	viewer.queue_free()
	await process_frame


## The kill cam and the postgame highlight reel, High then Low: the first kill replay's over-the-shoulder and victim
## close-up, the victory's WATCH HIGHLIGHTS button, and a reel play's opening and kill cam: `-- killcam <out dir>`.
func _killcam_shots() -> void:
	for low in [false, true]:
		var q := "low" if low else "high"
		await _replay_viewer(low)
		var done := false
		while not done:
			if not await _to_next_replay():
				break
			if int(viewer.last_plan.get("victim", -1)) < 0:
				viewer.skip_replay()
				continue
			print("KILLCAM %s: %s" % [q, viewer.last_plan.get("headline")])
			if await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot == &"ots" and viewer._rp_stage.rt > viewer._rp_stage.key_time - 0.6):
				await _save("kc_%s_1_ots" % q)
			if await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot == &"victim" and viewer._rp_stage.rt > viewer._rp_stage.key_time + 1.0):
				await _save("kc_%s_2_victim" % q)
				done = true
			await _waitf(func(): return viewer._rp == MatchViewer3D.Replay.NONE, 20000)
		# to the end of the match, skipping the replays
		for i in 600000:
			if viewer.victory != null:
				break
			if viewer._rp != MatchViewer3D.Replay.NONE:
				viewer.skip_replay()
			elif viewer.hud.card.visible and viewer.hud._card_kind == "intermission":
				viewer.continue_from_card()
			await process_frame
		viewer.victory.seek(BroadcastVictory.BEAT_AT[3] + 2.0)
		for i in 30: await process_frame
		await _save("kc_%s_3_leaders_button" % q)
		viewer.play_highlights()
		await _waitf(func(): return viewer._rp_ui != null and viewer._rp_ui.enter_p >= 1.0 and viewer._rp_ui.play_t > 1.2)
		await _save("kc_%s_4_reel_open" % q)
		if await _waitf(func(): return viewer._rp_stage != null and viewer._rp_stage.shot in [&"ots", &"victim"] and viewer._rp_stage.rate < 0.5, 20000):
			await _save("kc_%s_5_reel_killcam" % q)
		viewer.end_highlights()
		for i in 10: await process_frame
		viewer.queue_free()
		await process_frame


## Frame time while a replay plays (the whole PLAY phase, High and Low).
func _replay_perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for low in [false, true]:
		await _replay_viewer(low)
		var all: Array = []
		var replays := 0
		while replays < 2:
			var got: bool = await _to_next_replay()
			if not got:
				break
			replays += 1
			var times: Array = []
			var last := Time.get_ticks_usec()
			var calls := 0
			while viewer._rp != MatchViewer3D.Replay.NONE:
				await process_frame
				var now := Time.get_ticks_usec()
				times.append((now - last) / 1000.0)
				last = now
				calls = maxi(calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			times = times.slice(5)
			all.append_array(times)
			print("RPERF %s replay %d: %d frames, draw_calls %d" % ["LOW" if low else "HIGH", replays, times.size(), calls])
		all.sort()
		var sum := 0.0
		for t in all:
			sum += t
		print("RPERF %s: frames %d avg %.2f ms (%.0f fps) p95 %.2f ms max %.2f ms" % ["LOW" if low else "HIGH", all.size(), sum / maxf(all.size(), 1), 1000.0 * all.size() / maxf(sum, 0.001), all[int(all.size() * 0.95)], all[-1]])
		viewer.queue_free()
		await process_frame
