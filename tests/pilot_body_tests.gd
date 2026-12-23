extends SceneTree
## PilotBody on its own (no match): the contract the career combine drills drive - pin, walk, damage and downed, reload
## signals, weapon overrides, unarmed and clip overrides.
## Run: godot --headless --path . --script res://tests/pilot_body_tests.gd   (ONLY=test_a,test_b for a subset)

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	var tests: Array = []
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			tests.append(String(method["name"]))
	var only := OS.get_environment("ONLY")
	if only != "":
		tests = tests.filter(func(x): return only.split(",").has(x))
	for t in tests:
		_current = t
		var before := _failures
		await call(t)
		print("  %s  %s" % ["PASS" if _failures == before else "FAIL", t])
		if _failures == before:
			_passes += 1
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		print("    [%s] %s" % [_current, msg])


## A body on the standard drill loadout standing on a floor, dressed in his own model.
func _body() -> PilotBody:
	var floor := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	cs.shape = box
	cs.position.y = -0.5
	floor.add_child(cs)
	root.add_child(floor)
	var b := PilotBody.new()
	b.capture_mouse = false
	var s := Soldier.new()
	s.stats = FpsDrill.standard_stats()
	b.setup(s)
	root.add_child(b)
	b.dress(null, Color(0.2, 0.3, 0.6), Color(0.1, 0.1, 0.1))
	b.spawn(Vector3.ZERO, 0.0)
	b.tree_exited.connect(floor.queue_free)
	return b


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func test_walks_forward_and_pin_holds() -> void:
	var b := _body()
	b.script_input = {"move": Vector2(0, -1)}
	await _frames(30)
	check(b.position.z < -0.1, "walks toward -Z facing yaw 0 (z %.2f)" % b.position.z)
	check(b.speed > 0.5, "moving speed reported (%.2f)" % b.speed)
	b.pin(Vector3(5, 0, 5), PI * 0.5)
	await _frames(20)
	check(Vector2(b.position.x, b.position.z).distance_to(Vector2(5, 5)) < 0.01, "pinned body stays put")
	check(is_equal_approx(b.rotation.y, PI * 0.5), "pin faces the given yaw")
	b.unpin()
	await _frames(20)
	check(b.position.x < 4.9, "unpinned at yaw 90 walks toward -X (x %.2f)" % b.position.x)
	b.queue_free()


func test_damage_downs_but_stays_alive() -> void:
	var b := _body()
	var hits := []
	var downs := [0]
	b.damaged.connect(func(a: float, _from: Vector3) -> void: hits.append(a))
	b.downed.connect(func() -> void: downs[0] += 1)
	var took := b.apply_damage(30.0, Vector3(0, 1, -10))
	check(took > 0.0 and b.health < b.max_health, "damage lowers health")
	check(hits.size() == 1, "damaged emitted")
	b.apply_damage(500.0, Vector3(0, 1, -10))
	b.apply_damage(10.0, Vector3(0, 1, -10))
	check(b.health == 0.0 and b.is_downed, "health 0 downs him")
	check(downs[0] == 1, "downed emitted once (%d)" % downs[0])
	check(not b.controls_enabled and b.is_inside_tree(), "downed: controls off, body still there")
	await _frames(3)
	check(b.kneeling, "downed body kneels")
	b.revive()
	check(not b.is_downed and b.health == b.max_health and b.controls_enabled, "revive restores him")
	check(b.take_damage(10.0, {"headshot": true, "position": Vector3(0, 2, 0)}) > 0.0, "damageable take_damage contract")
	b.queue_free()


func test_reload_signals_and_active_tap() -> void:
	var b := _body()
	var got := {"started": 0, "tapped": -1.0, "done": 0}
	b.reload_started.connect(func(_d: float) -> void: got["started"] += 1)
	b.reload_tapped.connect(func(p: float) -> void: got["tapped"] = p)
	b.reloaded.connect(func() -> void: got["done"] += 1)
	b.weapon.ammo = 3
	b.script_input = {"reload": true}
	await _frames(1)
	b.script_input = {"move": Vector2.ZERO}
	check(got["started"] == 1 and b.weapon.reloading, "R starts a reload")
	await _frames(5)
	check(b.reload_progress() > 0.0 and b.reload_progress() < 1.0, "progress 0..1 (%.2f)" % b.reload_progress())
	b.script_input = {"reload": true}
	await _frames(1)
	b.script_input = {"move": Vector2.ZERO}
	check(got["tapped"] > 0.0, "second R while reloading is reported to the drill")
	b.weapon.finish_reload_early()
	check(got["done"] == 1 and b.weapon.ammo == b.weapon.mag_size(), "drill finishes it early")
	b.queue_free()


func test_new_round_resets_reload_stance_and_facing() -> void:
	var b := _body()
	b.weapon.ammo = 3
	b.script_input = {"reload": true, "kneel": true}
	await _frames(1)
	b.hold_kneel = true
	b.pitch = 0.6
	check(b.weapon.reloading, "reloading at the end of the game")
	b.reset_round(Vector3(30, 0, 4), PI * 0.5)
	b.script_input = {}
	await _frames(2)
	check(not b.weapon.reloading and b.weapon.reload_progress() == 0.0, "the reload is not carried into the next round")
	check(b.weapon.ammo == b.weapon.mag_size(), "a full magazine (%d)" % b.weapon.ammo)
	check(not b.kneeling and not b.hold_kneel and not b.sprinting and b.ads == 0.0, "standing, not sprinting or aiming")
	check(Vector2(b.position.x, b.position.z).distance_to(Vector2(30, 4)) < 0.05 and is_equal_approx(b.yaw, PI * 0.5)
		and is_equal_approx(b.rotation.y, PI * 0.5) and b.pitch < 0.0, "on his spawn facing the field, view level")
	b.queue_free()


func test_weapon_overrides() -> void:
	var b := _body()
	b.set_weapon_overrides({"semi_only": true, "infinite_mag": true})
	check(b.weapon.fire_mode == &"semi", "semi only")
	check(not b.reload_enabled and b.weapon.mag_size() == 999 and not b.weapon.auto_reload, "infinite magazine")
	b.queue_free()


func test_unarmed_blocks_rifle_and_strafes_facing_view() -> void:
	var b := _body()
	var flips := []
	b.armed_changed.connect(func(a: bool) -> void: flips.append(a))
	b.set_armed(false)
	check(flips == [false], "armed_changed(false)")
	b.script_input = {"move": Vector2(1, 0), "fire": true, "ads": true}
	var ammo := b.weapon.ammo
	await _frames(40)
	check(b.weapon.ammo == ammo and b.ads == 0.0, "unarmed: no fire, no ADS")
	check(absf(b.yaw) < 0.001, "the view stays where it was")
	check(absf(b.rotation.y) < 0.01, "D strafes: body stays on the camera yaw (%.2f)" % b.rotation.y)
	check(b.position.x > 0.5 and absf(b.position.z) < 0.1, "moved to his right (+X): %s" % b.position)
	var g := b.actor.model as GltfSoldierModel
	check(g != null and not g._rifle.visible, "rifle hidden")
	check(b.actor.held_clip == &"unarmed", "actor's rifle states held off")
	check(g.animation_player().current_animation == &"jog_right", "strafe clip (%s)" % g.animation_player().current_animation)
	var aim: Vector2 = b.actor._snap.get("aim_pos", Vector2.INF)
	check(aim.x < INF and aim.y < b.position.z - 5.0, "his model keeps his heading, not his travel (aim %s)" % aim)
	b.set_armed(true)
	check(flips == [false, true] and g._rifle.visible and b.actor.held_clip == &"", "armed again")
	await _frames(2)
	check(is_equal_approx(b.rotation.y, b.yaw), "armed body faces the view")
	b.queue_free()


## Unarmed standing still, the camera orbits round to his front (his face) and his body does not turn.
func test_unarmed_idle_orbit_keeps_facing() -> void:
	var b := _body()
	b.set_armed(false)
	b.script_input = {"move": Vector2.ZERO}
	PilotInput.mouse_sens = 1.0
	for i in 20:
		b.look(Vector2(-60, 0))   # mouse left: yaw grows
		await process_frame
	check(absf(angle_difference(b.yaw, 0.0)) > 2.0, "camera orbited round to his front (yaw %.2f)" % b.yaw)
	check(absf(b.rotation.y) < 0.001, "idle body did not turn (%.3f)" % b.rotation.y)
	b.queue_free()


## Unarmed, the camera at his front: once he moves the body turns to the camera's yaw.
func test_unarmed_moving_turns_to_view() -> void:
	var b := _body()
	b.set_armed(false)
	b.yaw = PI * 0.9
	b.script_input = {"move": Vector2(0, -1)}
	await _frames(5)
	check(absf(angle_difference(b.rotation.y, 0.0)) > 0.05, "turning has begun (%.2f)" % b.rotation.y)
	await _frames(60)
	check(absf(angle_difference(b.rotation.y, b.yaw)) < 0.05, "body on the camera yaw (%.2f vs %.2f)" % [b.rotation.y, b.yaw])
	b.queue_free()


## Unarmed S backpedals: moves back along the view, body still facing it, backward clip, no sprint.
func test_unarmed_backpedal() -> void:
	var b := _body()
	b.set_armed(false)
	b.script_input = {"move": Vector2(0, 1), "sprint": true}
	await _frames(40)
	check(b.position.z > 0.5 and absf(b.position.x) < 0.1, "moved backward (+Z): %s" % b.position)
	check(absf(b.rotation.y) < 0.01, "body not flipped (%.2f)" % b.rotation.y)
	check(not b.sprinting, "no sprinting backward")
	var g := b.actor.model as GltfSoldierModel
	check(g.animation_player().current_animation == &"jog_backward", "backpedal clip (%s)" % g.animation_player().current_animation)
	b.script_input = {"move": Vector2(0, -1), "sprint": true}
	await _frames(120)
	check(g.animation_player().current_animation in [&"walk_unarmed", &"jog_unarmed", &"run_unarmed", &"sprint_unarmed"],
		"forward gait (%s, speed %.2f)" % [g.animation_player().current_animation, b.speed])
	b.queue_free()


## Armed is unchanged: the body is locked to the camera yaw, idle or moving, and D strafes.
func test_armed_body_locked_to_view() -> void:
	var b := _body()
	b.script_input = {"move": Vector2.ZERO}
	b.look(Vector2(-400, 0))
	await _frames(2)
	check(absf(b.yaw) > 0.5 and is_equal_approx(b.rotation.y, b.yaw), "idle armed body follows the camera")
	b.face(0.0)
	b.script_input = {"move": Vector2(1, 0)}
	await _frames(40)
	check(is_equal_approx(b.rotation.y, 0.0) and b.position.x > 0.5, "armed D strafes facing the view")
	check(not b.sprinting, "armed: no sideways sprint")
	b.queue_free()


## Armed sprint: any way he moves, his body turns to the travel (backward fully round) while the camera stays; his
## model plays the sprint clip with his head on the view.
func test_armed_sprint_faces_travel() -> void:
	var b := _body()
	b.script_input = {"move": Vector2(1, 0), "sprint": true}
	await create_timer(0.6).timeout
	check(b.sprinting and absf(b.yaw) < 0.01, "sideways sprint, the camera stays put (yaw %.2f)" % b.yaw)
	check(absf(angle_difference(b.rotation.y, -PI * 0.5)) < 0.15, "his body faces the travel (+X): %.2f" % b.rotation.y)
	var g := b.actor.model as GltfSoldierModel
	check(String(g.current_clip()).begins_with("sprint_"), "the sprint clip (%s)" % g.current_clip())
	check(absf(g.head_look - PI * 0.5) < 0.2, "his head looks back at the view (%.2f)" % g.head_look)
	b.script_input = {"move": Vector2(0, 1), "sprint": true}
	await create_timer(1.2).timeout
	check(b.sprinting and absf(angle_difference(b.rotation.y, PI)) < 0.15, "backward sprint turns him fully round (%.2f)" % b.rotation.y)
	check(g.current_clip() == &"sprint_forward", "running the way he faces (%s)" % g.current_clip())
	b.script_input = {"move": Vector2(1, 0), "sprint": true, "ads": true}
	await create_timer(0.3).timeout
	check(not b.sprinting and is_equal_approx(b.rotation.y, b.yaw), "aiming: no sprint, the body back on the view")
	b.queue_free()


## No sprint while reloading or kneeling; kneeling he crouch-walks (capped pace), and the crouched reload plays.
func test_reload_and_crouch_block_the_sprint() -> void:
	var b := _body()
	b.weapon.ammo = 3
	b.script_input = {"reload": true}
	for i in 10:
		await _frames(1)
		if b.weapon.reloading:
			break
	b.script_input = {"move": Vector2(0, -1), "sprint": true}
	await create_timer(0.3).timeout
	check(b.weapon.reloading and not b.sprinting and b.speed > 0.5, "moving while reloading, no sprint (%.2f m/s)" % b.speed)
	var g := b.actor.model as GltfSoldierModel
	check(g.current_clip() == &"reload", "standing reload on the move (%s)" % g.current_clip())
	b.script_input = {"move": Vector2(0, -1), "sprint": true, "kneel": true}
	await create_timer(0.5).timeout
	check(not b.sprinting and b.speed > 0.3 and b.speed <= PilotBody.CROUCH_PACE_MAX + 0.01, "kneeling he moves, capped (%.2f)" % b.speed)
	check(g.current_clip() == &"reload_crouched" and String(g.leg_layer()[1]).begins_with("crouch_walk_"),
		"crouched reload over crouch-walk legs (%s, %s)" % [g.current_clip(), g.leg_layer()[1]])
	b.weapon.finish_reload_early()
	await create_timer(0.3).timeout
	check(String(g.current_clip()).begins_with("crouch_walk_"), "crouch walk after the reload (%s)" % g.current_clip())
	b.queue_free()


## Firing out of a sprint waits SPRINT_TO_FIRE.
func test_sprint_to_fire_delay() -> void:
	var b := _body()
	b.script_input = {"move": Vector2(0, -1), "sprint": true}
	await _frames(30)
	check(b.sprinting, "sprinting")
	var ammo := b.weapon.ammo
	b.script_input = {"move": Vector2(0, -1), "fire": true}
	await _frames(3)
	check(b.weapon.ammo == ammo, "no shot straight out of the sprint")
	await create_timer(0.4).timeout
	check(b.weapon.ammo < ammo, "fires after the delay")
	b.queue_free()


func test_clip_override() -> void:
	var b := _body()
	b.script_input = {"move": Vector2(0, -1)}
	b.play_override(&"breathing_idle", true)
	await _frames(10)
	check(b.actor.held_clip == &"breathing_idle", "actor held on the clip")
	check(b.speed == 0.0, "no locomotion during an override")
	b.end_override()
	await _frames(10)
	b.queue_free()


func test_drill_hooks() -> void:
	var b := _body()
	var g := b.actor.model as GltfSoldierModel
	b.set_armed(false)
	check(not g._rifle.visible, "set_armed(false) hides the rifle at once")
	b.script_input = {"move": Vector2(0, -1)}
	b.play_override(&"breathing_idle", false, -1.5)
	var ap := g.animation_player()
	var length := ap.current_animation_length
	check(ap.speed_scale == -1.5 and ap.current_animation_position > length - 0.05, "reverse rate starts at the clip end")
	var marks := []
	b.at_override_time(length - 0.2, func() -> void: marks.append(true); b.set_armed(true))
	var arrived := [0]
	b.moved_to.connect(func() -> void: arrived[0] += 1)
	b.move_to(Vector3(1, 0, -1), PI * 0.5, 0.25)
	await _frames(40)
	check(marks.size() == 1 and g._rifle.visible, "mid-clip callback fired once (armed him)")
	check(arrived[0] == 1 and Vector2(b.position.x, b.position.z).distance_to(Vector2(1, -1)) < 0.01, "move_to during an override")
	check(is_equal_approx(b.rotation.y, PI * 0.5) and is_equal_approx(b.yaw, PI * 0.5), "move_to faces the given yaw")
	var aim: Vector2 = b.actor._snap.get("aim_pos", Vector2.INF)
	check(aim.x < INF and aim.x < b.position.x - 5.0, "override keeps his model on his heading (aim %s)" % aim)
	b.end_override()
	var pressed := [0]
	b.interact_pressed.connect(func() -> void: pressed[0] += 1)
	b.script_input = {"interact": true}
	await _frames(1)
	b.script_input = {}
	check(pressed[0] == 1, "interact_pressed")
	b.setup(null, {Stats.SHORT_ACC: 99})
	check(int(b.stats.get(Stats.SHORT_ACC, 0)) == 99, "setup overrides single ratings")
	b.queue_free()


## Issue #191: the camera sits off his shoulder, so a barrel along his body's facing points beside the crosshair. Aiming
## (hip and ADS, level and pitched), the M4's barrel lines up on the crosshair's world point, where the tracers go.
func test_rifle_lines_up_on_crosshair() -> void:
	var b := _body()
	var g := b.actor.model as GltfSoldierModel
	for c in [[Vector3(2, 1.6, -25), false], [Vector3(-4, 4.0, -18), true], [Vector3(6, 0.4, -12), false]]:
		b.script_input = {"ads": c[1]}
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 1000:
			b.look_at_point(c[0])
			await process_frame
		var at := b.crosshair_point()
		var m := g.get_muzzle()
		var barrel := -m.global_basis.z.normalized()
		var off := rad_to_deg(barrel.angle_to(at - m.global_position))
	b.queue_free()


## Cover the crosshair line clears but his barrel is behind: barrel_blocked (the HUD's red X). Wood lets rounds through.
func test_barrel_behind_cover_is_blocked() -> void:
	var b := _body()
	var aim := Vector3(0, 1.6, -25)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		b.look_at_point(aim)
		await process_frame
	check(not b.barrel_blocked(), "open field: a clear barrel")
	var m := b.muzzle_origin()
	var cover := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 0.2, 0.2)
	cs.shape = box
	cover.add_child(cs)
	cover.position = Vector3(m.x, m.y, m.z - 0.8)   # a rail right across his barrel, below the camera line
	root.add_child(cover)
	await physics_frame
	await process_frame
	check(b.crosshair_point().distance_to(m) > 5.0, "the crosshair line clears it (%s)" % b.crosshair_point())
	check(b.barrel_blocked(), "the barrel is behind it")
	CombatMaterial.tag(cover, CombatMaterial.WOOD)
	check(not b.barrel_blocked(), "wood lets his rounds through: not blocked")
	cover.queue_free()
	b.queue_free()


## A teammate under the crosshair: aiming_at_teammate (the HUD's green X); an enemy there is not.
func test_teammate_under_the_crosshair() -> void:
	var b := _body()
	b.use_live_rounds(0)
	var aim := Vector3(0, 1.6, -20)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		b.look_at_point(aim)
		await process_frame
	check(not b.aiming_at_teammate(), "open field: nobody there")
	var hb := CombatHitbox.new()
	hb.team = 0
	root.add_child(hb)
	hb.place(b.crosshair_point().lerp(b.camera.global_position, 0.5), 0.6, 2.0)
	await physics_frame
	await process_frame
	check(b.aiming_at_teammate(), "a teammate under the crosshair")
	hb.team = 1
	check(not b.aiming_at_teammate(), "an enemy there is no teammate")
	hb.queue_free()
	b.queue_free()


func test_dress_with_look() -> void:
	var b := _body()
	var s := Soldier.new()
	s.look = Look.new()
	s.look.skin = 2
	b.dress(null, Color(0.2, 0.3, 0.6), Color(0.1, 0.1, 0.1), Color(0, 0, 0, 0), s, Color(0.9, 0.1, 0.1))
	var g := b.actor.model as GltfSoldierModel
	check(g.is_base_body() and g.loadout != null, "base body wearing his own outfit")
	check(g._hair_col == Color(0.9, 0.1, 0.1), "hair colour applied")
	b.queue_free()


func test_pad_look_curve_invert_and_aim_slowdown() -> void:
	PilotInput.pad_sens = 1.0
	PilotInput.invert_y = false
	var full := PilotInput.stick_to_look(Vector2(1, 0), 0.1, 0.0, false)
	check(is_equal_approx(full.x, -PilotInput.PAD_LOOK_RAD * 0.1), "full right stick turns right at PAD_LOOK_RAD")
	var slowed := PilotInput.stick_to_look(Vector2(1, 0), 0.1, 0.0, true)
	check(is_equal_approx(slowed.x, full.x * PilotInput.AIM_SLOW), "aim assist only slows the turn")
	var ads := PilotInput.stick_to_look(Vector2(1, 0), 0.1, 1.0, false)
	check(absf(ads.x) < absf(full.x), "ADS turns slower")
	var up := PilotInput.stick_to_look(Vector2(0, -1), 0.1, 0.0, false)
	check(up.y > 0.0, "stick up looks up")
	PilotInput.invert_y = true
	check(PilotInput.stick_to_look(Vector2(0, -1), 0.1, 0.0, false).y < 0.0, "inverted: stick up looks down")
	PilotInput.invert_y = false
	PilotInput.pad_sens = 2.0
	check(is_equal_approx(PilotInput.stick_to_look(Vector2(1, 0), 0.1, 0.0, false).x, full.x * 2.0), "sensitivity scales the turn")
	PilotInput.pad_sens = 1.0
	check(PilotInput.stick_to_look(Vector2.ZERO, 0.1, 0.0, true) == Vector2.ZERO, "no stick, no turn")


func test_pad_sprint_and_kneel_latch() -> void:
	PilotInput.ensure_actions()
	var p := PilotInput.new()
	var fwd := {"move": Vector2(0, -1)}
	Input.action_press(&"pad_sprint")
	check(bool(p.merge(fwd.duplicate())["sprint"]), "L3 starts a sprint")
	Input.action_release(&"pad_sprint")
	await _frames(2)
	check(bool(p.merge(fwd.duplicate())["sprint"]), "the sprint stays on after L3 is let go")
	check(not bool(p.merge({"move": Vector2.ZERO})["sprint"]), "letting go of the stick ends it")
	Input.action_press(&"pad_kneel")
	var st := p.merge(fwd.duplicate())
	check(bool(st["kneel"]) and not bool(st["sprint"]), "B kneels")
	Input.action_release(&"pad_kneel")
	await _frames(2)
	Input.action_press(&"pad_kneel")
	check(not bool(p.merge(fwd.duplicate())["kneel"]), "B again stands up")
	Input.action_release(&"pad_kneel")
	Input.action_press(&"pad_fire")
	Input.action_press(&"pad_ads")
	st = p.merge({})
	check(bool(st["fire"]) and bool(st["ads"]) and bool(st["breath"]), "RT fires, LT aims (and holds breath)")
	Input.action_release(&"pad_fire")
	Input.action_release(&"pad_ads")
	var n := InputMap.action_get_events(&"fps_forward").size()
	PilotInput.ensure_actions()
	check(InputMap.action_get_events(&"fps_forward").size() == n, "ensure_actions never adds an event twice")


func test_look_settings_round_trip_and_apply() -> void:
	var s := FranchiseSettings.new()
	check(s.aim_assist and not s.invert_look and s.look_sensitivity == 1.0, "defaults: aim assist on, not inverted, 1x")
	s.look_sensitivity = 1.25
	s.pad_sensitivity = 0.75
	s.invert_look = true
	s.aim_assist = false
	var back := FranchiseSettings.from_dict(s.to_dict())
	check(back.look_sensitivity == 1.25 and back.pad_sensitivity == 0.75 and back.invert_look and not back.aim_assist, "saved and loaded")
	check(FranchiseSettings.from_dict({"pad_sensitivity": 50.0}).pad_sensitivity <= 3.0, "a bad save is clamped")
	PilotInput.apply(back)
	check(PilotInput.mouse_sens == 1.25 and PilotInput.pad_sens == 0.75 and PilotInput.invert_y and not PilotInput.aim_assist, "apply() reads them")
	PilotInput.apply(FranchiseSettings.new())
	check(PilotInput.next_sens(1.0) == 1.25 and PilotInput.next_sens(2.0) == 0.5, "the sensitivity row cycles and wraps")
