## Live-fire lab screenshots (Phase 4): the lab field of only the Meshy props with their collision compounds drawn on top
## (colour by CombatMaterial), then a watched match with every round live (WatchLive), then a soldier taken over (PilotMode)
## by a scripted "person" who aims at the nearest visible enemy and fires.
##   godot --path . --windowed --script res://tools/shot_lab.gd -- [out dir] [WxH] [seed]
## Needs a real window (not --headless).
extends SceneTree

const WIRE := {&"concrete": Color(0.35, 1.0, 0.45), &"wood": Color(1.0, 0.6, 0.15), &"steel": Color(0.3, 0.8, 1.0)}

var out := "shots/live_fire_lab"
var viewer: MatchViewer3D
var _wires: Node3D


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	out = args[0] if args.size() > 0 else out
	var wh: PackedStringArray = str(args[1] if args.size() > 1 else "1600x900").split("x")
	var seed := int(args[2]) if args.size() > 2 else 4242
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	a.auto_lineup()
	b.auto_lineup()
	viewer = LiveFireLab.open_viewer(LiveFireLab.make_match(a, b, seed), s, false)
	viewer.gm_play = false
	root.add_child(viewer)
	for i in 10: await process_frame
	while viewer._hold:   # the scrimmage title
		await process_frame
	await _field()
	await _watch()
	await _play()
	_summary()
	await _slide()
	quit(0)


## The lab menu, then a Sudden Death game driven to its end: the FINISHED slide (REPLAY / EXIT).
func _slide() -> void:
	viewer.queue_free()
	await process_frame
	var host := Control.new()   # as in the app: the lab under a full-window Control
	host.size = Vector2(root.size)
	root.add_child(host)
	var lab := LiveFireLab.new()
	lab.mode_index = MatchEngine.GAME_ORDER.find(MatchEngine.MODE_SUDDEN_DEATH)
	host.add_child(lab)
	for i in 4: await process_frame
	await _save("40_lab_menu")
	lab._start(false)
	var v := lab.viewer
	v.set_process(false)
	v.speed = 5.0
	var guard := 0
	while not v.engine.finished and guard < 40000:
		guard += 1
		v._process(1.0 / 30.0)
		if guard % 16 == 0:
			await process_frame
	for i in 6: await process_frame
	await _save("41_finished_slide")
	print("slide: %s after %d frames, slide %s" % [v.engine._result.games[0]["mode"], guard, lab.done_slide != null])


## The field from above and at an angle, the props' compounds in wireframe.
func _field() -> void:
	viewer.paused = true
	_wires = Node3D.new()
	_wires.name = "LabWires"
	viewer._world.add_child(_wires)
	for body: Node in viewer._live.colliders.find_children("*", "StaticBody3D", true, false):
		if body.has_meta(&"meshy_id"):
			var w := PropColliders.debug_wires(body, WIRE.get(CombatMaterial.kind_of(body), Color.MAGENTA))
			_wires.add_child(w)
	var cam := Camera3D.new()
	viewer._world.add_child(cam)
	cam.fov = 55.0
	cam.position = Vector3(0, 62, 0.01)
	cam.look_at(Vector3.ZERO)
	cam.make_current()
	for i in 4: await process_frame
	await _save("01_field_top_colliders")
	cam.position = Vector3(-40, 14, -30)
	cam.look_at(Vector3(-16, 0, -2))
	for i in 3: await process_frame
	await _save("02_field_angle_colliders")
	cam.position = Vector3(-27, 3.2, -10)
	cam.look_at(Vector3(-20, 0.6, -8))
	for i in 3: await process_frame
	await _save("03_barrier_close")
	cam.position = Vector3(-18.5, 2.6, -21.5)
	cam.look_at(Vector3(-14, 1.2, -16))
	for i in 3: await process_frame
	await _save("04_drum_wall_close")
	_wires.visible = false
	for i in 3: await process_frame
	await _save("05_field_angle_plain")
	cam.queue_free()
	viewer.cam.camera.make_current()
	_wires.visible = false
	viewer.paused = false


## The broadcast watching: every round real.
func _watch() -> void:
	viewer.speed = 1.0
	var t := 0.0
	var marks := [8.0, 16.0, 24.0, 32.0]
	var n := 0
	var kills_seen := 0
	while t < 40.0 and not viewer.engine.finished:
		await process_frame
		t += 1.0 / 60.0
		var k := _kills()
		if k > kills_seen and n < 8:
			kills_seen = k
			await _save("1%d_watch_kill_%d" % [n, k])
			n += 1
		if not marks.is_empty() and t >= marks[0]:
			marks.pop_front()
			await _save("2%d_watch_t%02d" % [4 - marks.size(), int(t)])
	print("watch: %d rounds logged, %d kills" % [viewer.live_log.size(), _kills()])


## A person takes a home soldier (as P in the lab does) and fights.
func _play() -> void:
	if viewer.engine.finished:
		return
	var me: MatchEngine.Combatant = null
	for c: MatchEngine.Combatant in viewer.engine.squads[0]:
		if c.alive and me == null:
			me = c
	viewer.pilot_id = me.soldier.id
	PilotMode.seat(viewer)
	var mode: PilotMode = viewer._pilot
	if mode == null:
		print("PLAY: could not seat")
		return
	var t := 0.0
	var shots := 0
	while t < 30.0 and not viewer.engine.finished and viewer._pilot != null:
		await process_frame
		t += 1.0 / 60.0
		var c := mode.pilot.combatant()
		if c == null:
			continue
		var enemy := _visible_enemy(mode, c)
		var near := _nearest_enemy(mode, c)
		var inp := {"move": Vector2.ZERO, "sprint": false, "fire": false, "ads": false, "reload": false}
		if enemy != null:
			mode.look_at_point(enemy.position + Vector3(0, 1.3 * SoldierActor.BODY_SCALE, 0))
			var d := enemy.position.distance_to(mode.body.position)
			inp["fire"] = true
			inp["ads"] = d > 14.0
			inp["move"] = Vector2(sin(t * 1.7), 0.0)
		elif near != null:
			mode.look_at_point(near.position + Vector3(0, 1.6, 0))
			inp["move"] = Vector2(0, -1)
		mode.body.script_input = inp
		if inp["fire"]:
			shots += 1
			if shots == 20 or shots == 140:
				await _save("3%d_play_firing" % (0 if shots == 20 else 1))
		if t > 4.0 and not FileAccess.file_exists("%s/32_play_t4.png" % out):
			await _save("32_play_t4")
	var box: Dictionary = viewer.engine._result.box[me.soldier.id]
	print("PLAY %s: shots %d hits %d heads %d kills %d deaths %d dmg %.0f" % [me.soldier.tag(), box["shots"], box["hits"],
		box["headshots"], box["kills"], box["deaths"], box["damage"]])
	mode.release(true)
	for i in 4: await process_frame
	print("handed back: live %s" % (viewer._live != null))


func _summary() -> void:
	var regions := {}
	var world := 0
	var body := 0
	for e: Dictionary in viewer.live_log:
		if int(e["hit_id"]) >= 0 and not bool(e["friendly"]):
			body += 1
			regions[e["region"]] = int(regions.get(e["region"], 0)) + 1
		elif bool(e["hit"]):
			world += 1
	print("LOG %d rounds, %d body hits %s, %d world" % [viewer.live_log.size(), body, regions, world])


func _kills() -> int:
	var n := 0
	for id in viewer.engine._result.box:
		n += int(viewer.engine._result.box[id]["kills"])
	return n


func _visible_enemy(mode: PilotMode, c: MatchEngine.Combatant) -> SoldierActor:
	var best: SoldierActor = null
	var best_d := 60.0
	var space := mode.body.get_world_3d().direct_space_state
	var eye := mode.body.position + Vector3(0, PilotMode.EYE, 0)
	for e: MatchEngine.Combatant in viewer.engine.squads[1 - c.team]:
		if not e.alive or not viewer.actors.has(e.soldier.id) or e.spawn_safe():
			continue
		var a: SoldierActor = viewer.actors[e.soldier.id]
		var d := a.position.distance_to(mode.body.position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, a.position + Vector3(0, 1.4, 0), PilotMode.LAYER_WORLD)
		if space.intersect_ray(q).is_empty():
			best = a
			best_d = d
	return best


func _nearest_enemy(mode: PilotMode, c: MatchEngine.Combatant) -> SoldierActor:
	var best: SoldierActor = null
	var best_d := INF
	for e: MatchEngine.Combatant in viewer.engine.squads[1 - c.team]:
		if not e.alive or not viewer.actors.has(e.soldier.id):
			continue
		var a: SoldierActor = viewer.actors[e.soldier.id]
		var d := a.position.distance_to(mode.body.position)
		if d < best_d:
			best = a
			best_d = d
	return best


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name)
