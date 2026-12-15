## Player mode spike screenshots: opens a real franchise fixture in the 3D viewer with one of the user team's starters driven
## by PilotMode (a scripted "person": walks / sprints at the nearest enemy, aims at the one it can see, hip-fires or ADS),
## saves frames at the interesting moments and prints the piloted soldier's box score.
##   godot --path . --windowed --script res://tools/shot_pilot.gd -- [out dir] [WxH] [seconds] [die]
## "die": from 8 s on he walks at them with 5 HP and holds fire, to capture the death camera, spectating and his respawn.
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/player_mode"
var app
var hub
var viewer: MatchViewer3D
var mode: PilotMode
var _saved := {}
var _t := 0.0
var _die := false


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := Array(OS.get_cmdline_user_args())
	out = args[0] if args.size() > 0 else out
	var wh: PackedStringArray = str(args[1] if args.size() > 1 else "1600x900").split("x")
	var secs := float(args[2]) if args.size() > 2 else 75.0
	_die = args.size() > 3 and args[3] == "die"
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	hub = app.screen
	for i in 20: await process_frame
	_open()
	for i in 10: await process_frame
	var sid := mode.pilot.soldier_id
	if args.size() > 3 and args[3] == "menu":
		await _menu_run()
		quit(0)
		return
	await _drive(secs)
	var c: MatchEngine.Combatant = viewer._by_id.get(sid)
	var box: Dictionary = viewer.engine._result.box[sid]
	print("PILOT %s  shots %d hits %d heads %d kills %d deaths %d damage %.0f" % [c.soldier.tag() if c else "?",
		box["shots"], box["hits"], box["headshots"], box["kills"], box["deaths"], box["damage"]])
	quit(0)


## The user team's week-1 fixture, as watch_match opens it, with its first starter piloted.
func _open() -> void:
	var m: ScheduledMatch = hub.season.matches_for_week(1)[0]
	var v3 := MatchViewer3D.new()
	v3.season = hub.season
	v3.user_team = hub.season.user_team()
	TeamKit.choice = hub.outfit_picks.duplicate()
	v3.setup(m)
	var team := 0 if m.home == v3.user_team else 1
	v3.pilot_id = v3.engine.squads[team][0].soldier.id
	v3.set_anchors_preset(Control.PRESET_FULL_RECT)
	hub._root.visible = false
	hub.add_child(v3)
	hub.viewer = v3
	viewer = v3
	mode = v3._pilot as PilotMode
	print("piloting ", v3.engine.squads[team][0].soldier.tag(), " for ", v3.user_team.abbrev)


## "menu": the HUD with shots coming in and enemies off screen, then the Esc menu, then Hand over to AI (watching again).
func _menu_run() -> void:
	var c := mode.pilot.combatant()
	for i in 150: await process_frame   # past the round start
	c.hp = 62.0
	mode.weapon.ammo = 4
	var foes: Array = viewer.engine.squads[1 - c.team]
	mode.body.yaw = atan2(-(foes[0].pos.x - c.pos.x), -(foes[0].pos.y - c.pos.y)) + PI * 0.75   # enemies behind-left
	for k in 3:
		mode.hud.incoming(foes[k].pos, k != 2)
	for i in 4: await process_frame
	await _save("16_hud")
	mode.weapon.reload()
	for i in 20: await process_frame
	await _save("17_reload")
	mode.open_menu()
	for i in 10: await process_frame
	await _save("18_menu")
	print("paused ", viewer.paused, " body locked ", not mode.body.controls_enabled)
	var sid := mode.pilot.soldier_id
	mode.menu._hand_over()
	for i in 240: await process_frame
	await _save("19_handed_over")
	print("released ", viewer._pilot == null, " paused ", viewer.paused, " engine pilot ", viewer.engine.get("pilot"),
		" alive ", viewer._by_id[sid].alive)


func _drive(secs: float) -> void:
	var kills := 0
	var dead_at := -1.0
	var hit_once := false
	var fired_once := false
	var ads_once := false
	while _t < secs and not viewer.engine.finished:
		await process_frame
		_t += 1.0 / 60.0
		var c := mode.pilot.combatant()
		if c == null:
			continue
		var enemy := _visible_enemy(c)
		var near := _nearest_enemy(c)
		var inp := {"move": Vector2.ZERO, "sprint": false, "fire": false, "ads": false, "reload": false}
		if enemy != null:
			var at := enemy.position + Vector3(0, 1.3 * SoldierActor.BODY_SCALE, 0)
			mode.look_at_point(at)
			var d := enemy.position.distance_to(mode.body.position)
			inp["fire"] = true
			inp["ads"] = d > 18.0
			inp["move"] = Vector2(sin(_t * 1.7), -1.0 if d > 22.0 else 0.0)   # close in, strafe while shooting
		elif near != null:
			mode.look_at_point(near.position + Vector3(0, 1.6, 0))
			inp["move"] = Vector2(0, -1)
			inp["sprint"] = _t > 3.0 and _t < 8.0
		if _die:
			_dying(c, inp)
		mode.body.script_input = inp
		if _t > 1.5:
			_shot("01_spawn")
		if bool(inp["sprint"]) and _t > 4.5:
			_shot("02_sprint")
		var box: Dictionary = viewer.engine._result.box[mode.pilot.soldier_id]
		if inp["fire"] and not inp["ads"] and mode.weapon.ammo < mode.weapon.mag_size() - 3 and not fired_once:
			fired_once = true
			_shot("03_hipfire")
		if inp["fire"] and inp["ads"] and mode.body.ads > 0.95 and not ads_once:
			ads_once = true
			_shot("04_ads")
		if int(box["kills"]) > kills:
			kills = int(box["kills"])
			_shot_later("05_kill_%d" % kills, 0.5)
		if c.alive and c.hp < 75.0 and not hit_once:
			hit_once = true
			_shot("06_hit")
		if not c.alive and dead_at < 0.0:
			dead_at = _t
			_shot_later("07_down", 0.8)
		if c.alive:
			dead_at = -1.0
		if _t > 20.0 and not _saved.has("08_left_shoulder"):
			mode.body.shoulder = -1.0
			_shot_later("08_left_shoulder", 0.3)
		if _t > 21.0:
			mode.body.shoulder = 1.0
		if mode.weapon.reloading and not _saved.has("09_reload"):
			_shot_later("09_reload", 0.4)


var _down_t := -1.0
var _was_dead := false


func _dying(c: MatchEngine.Combatant, inp: Dictionary) -> void:
	if _t > 8.0 and c.alive and not _was_dead:
		c.hp = minf(c.hp, 5.0)
		inp["fire"] = false
		var near := _nearest_enemy(c)
		if near != null:
			mode.look_at_point(near.position + Vector3(0, 1.6, 0))
		inp["move"] = Vector2(0, -1)
	if not c.alive and not _was_dead:
		_was_dead = true
		_down_t = mode._clock
	if _was_dead and _down_t > 0.0:
		var s := mode._clock - _down_t
		if s > 0.4: _shot("10_down_pull")
		if s > 1.6: _shot("11_down_body")
		if s > 3.2: _shot("12_down_hold")
		if s > 5.0: _shot("13_spectate")
		if s > 6.0 and not _saved.has("14_switch"):
			mode.spectate.cycle(1)
			_shot_later("14_switch", 1.0)
		if c.alive:
			_shot_later("15_respawn", 1.0)
			_down_t = -1.0


func _visible_enemy(c: MatchEngine.Combatant) -> SoldierActor:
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


func _nearest_enemy(c: MatchEngine.Combatant) -> SoldierActor:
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


func _shot(name: String) -> void:
	if _saved.has(name):
		return
	_saved[name] = true
	_save(name)


func _shot_later(name: String, after: float) -> void:
	if _saved.has(name):
		return
	_saved[name] = true
	get_root().get_tree().create_timer(after).timeout.connect(_save.bind(name))


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " t=%.1f" % _t)
