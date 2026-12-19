extends SceneTree
## Soldier animation states and deaths: state selection from snapshots, cover hints (lean side, over or round), strafing,
## the direction of falls, the ragdoll (cap, settling, fade, revival) and the Low tier.
## Run: godot --headless --path . --script res://tests/soldier_anim_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _frames(a: SoldierActor, n: int, dt := 1.0 / 60.0) -> void:
	for i in n:
		a._process(dt)


func _actor() -> SoldierActor:
	var a := SoldierActor.new()
	a.set_model(SoldierV2Model.create(SoldierV2Parts.GAME))    # the procedural model these checks were written for
	root.add_child(a)
	a.snap_to(Vector2.ZERO)
	return a


## An actor that has moved `step` metres along +x over one engine tick (and keeps doing so).
func _mover(step: float, posture: StringName, extra := {}) -> SoldierActor:
	var a := _actor()
	for tick in 4:
		var s := {"pos": Vector2(step * (tick + 1), 0), "prev_pos": Vector2(step * tick, 0), "posture": posture}
		s.merge(extra, true)
		a.push_snapshot(s)
		_frames(a, 24)
	return a


func _run() -> void:
	# --- gait by ground speed (position delta over a 0.5 s tick; SoldierActor RUN_SPEED 3, SPRINT_SPEED 5, RUSH_SPEED 4 m/s)
	_check(_mover(0.6, &"advancing").state == SoldierModel.WALK, "0.6 m per tick (1.2 m/s) walks")
	_check(_mover(2.0, &"advancing").state == SoldierModel.RUN, "2.0 m per tick (4 m/s) jogs")
	_check(_mover(2.8, &"advancing").state == SoldierModel.SPRINT, "2.8 m per tick (5.6 m/s) sprints")
	_check(_mover(2.2, &"bounding").state == SoldierModel.SPRINT, "bounding between cover at 4.4 m/s sprints")
	_check(_mover(1.2, &"bounding").state == SoldierModel.RUN, "bounding slowly (2.4 m/s) still jogs")
	# sprint looks different from the jog: forward lean, rifle low, free arm
	var sp := PlaceholderSoldierModel.new()
	var jg := PlaceholderSoldierModel.new()
	root.add_child(sp)
	root.add_child(jg)
	sp.set_state(SoldierModel.SPRINT, false, 3.5, 0.1)
	jg.set_state(SoldierModel.RUN, false, 2.0, 0.1)
	for i in 90:
		sp.advance(1.0 / 60.0)
		jg.advance(1.0 / 60.0)
	_check(float(sp._pose["lean"]) > float(jg._pose["lean"]) + 0.1, "sprint leans further forward than the jog")
	_check(float(sp._pose["freq"]) > float(jg._pose["freq"]) and float(sp._pose["step"]) > float(jg._pose["step"]), "sprint has a faster, longer stride")
	_check(float(sp._pose["free"]) > 0.9 and float(sp._pose["rifle"]) < 0.1, "sprint carries the rifle low with one arm free")
	sp.queue_free()
	jg.queue_free()

	# --- postures and flags
	var a := _actor()
	a.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"ducked", "target_pos": Vector2(0, -20)})
	_frames(a, 20)
	_check(a.state == SoldierModel.CROUCH, "ducked crouches")
	a.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"peeking", "target_pos": Vector2(0, -20), "firing": true})
	_frames(a, 20)
	_check(a.state == SoldierModel.PEEK, "peeking peeks")
	a.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"advancing", "reload_ticks": 3})
	_frames(a, 20)
	_check(a.state == SoldierModel.RELOAD, "reloading reloads")
	a.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"point", "firing": true, "target_pos": Vector2(0, -20)})
	_frames(a, 20)
	_check(a.state == SoldierModel.AIM, "standing and firing aims")
	a.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"advancing", "hit_recently": true})
	_frames(a, 3)
	_check(a.state == SoldierModel.HIT, "a fresh hit flinches")
	_frames(a, 40)
	_check(a.state == SoldierModel.IDLE, "and then he is idle again")
	a.queue_free()

	# --- cover hints: over a low cover, round a tall one, and the side from the geometry
	for case in [[1.25, Vector2(1.5, -1.0), true, -1.0], [3.0, Vector2(-1.5, -1.0), false, 1.0], [1.15, Vector2(-1.5, -1.0), true, 1.0]]:
		var c := _actor()
		c.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"peeking", "target_pos": Vector2(0, -20), "firing": true,
			"cover_rect": Rect2((case[1] as Vector2) - Vector2(1, 0.5), Vector2(2, 1)), "cover_h": case[0]})
		_frames(c, 20)
		var pm: PlaceholderSoldierModel = c.model
		_check(pm._over == case[2], "cover %.2f m high: peek over = %s" % [case[0], case[2]])
		_check(pm._lean_side == case[3], "cover at %s: leans %s (%.0f)" % [case[1], "right" if case[3] > 0 else "left", pm._lean_side])
		c.queue_free()
	# ducked behind a tall cover with only a threat position: faces the threat
	var th := _actor()
	th.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"ducked", "threat_pos": Vector2(20, 0)})
	_frames(th, 60)
	_check((-th.global_transform.basis.z).x > 0.95, "ducked soldier faces the last known threat")
	th.queue_free()

	# --- strafing and backpedalling while shooting: he keeps facing the target, the model knows the direction
	var st := _actor()
	for tick in 4:
		st.push_snapshot({"pos": Vector2(1.0 * (tick + 1), 0), "prev_pos": Vector2(1.0 * tick, 0), "posture": &"advancing", "firing": true,
			"target_pos": Vector2(1.0 * (tick + 1), -20)})
		_frames(st, 30)
	var sm: PlaceholderSoldierModel = st.model
	_check((-st.global_transform.basis.z).z < -0.95, "strafing soldier keeps facing the target")
	_check(sm._mv.x > 0.8, "strafing right shows in the model's movement direction (%s)" % sm._mv)
	st.queue_free()
	var bp := _actor()
	for tick in 4:
		bp.push_snapshot({"pos": Vector2(0, 0.9 * (tick + 1)), "prev_pos": Vector2(0, 0.9 * tick), "posture": &"advancing", "firing": true,
			"target_pos": Vector2(0, -20)})
		_frames(bp, 30)
	_check((bp.model as PlaceholderSoldierModel)._mv.y > 0.8, "backpedalling shows in the model's movement direction")
	bp.queue_free()

	# --- recoil per shot
	var rc := PlaceholderSoldierModel.new()
	root.add_child(rc)
	rc.kick()
	_check(rc._recoil > 0.9, "kick() starts a recoil")
	rc.advance(0.3)
	_check(rc._recoil < 0.1, "and it dies away")
	rc.queue_free()

	# --- death direction: from the actor (killer position + facing)
	for case in [["front", Vector2(0, -6), Vector2(0, 1)], ["back", Vector2(0, 6), Vector2(0, -1)], ["from the right", Vector2(6, 0), Vector2(-1, 0)], ["from the left", Vector2(-6, 0), Vector2(1, 0)]]:
		var v := _actor()
		v.ragdoll_fx = false
		v.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"point"})
		_frames(v, 5)
		v.notify_kill(case[1], false)
		v.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "alive": false, "hp": 0.0})
		_frames(v, 2)
		var dm: PlaceholderSoldierModel = v.model
		_check(dm._d_dir.distance_to(case[2]) < 0.05, "killer %s: bullet direction %s (%s)" % [case[0], case[2], dm._d_dir])
		v.queue_free()

	# --- the fall follows the bullet
	var front := _fall(Vector2(0, 1), false)
	var back := _fall(Vector2(0, -1), false)
	var right := _fall(Vector2(-1, 0), false)
	var left := _fall(Vector2(1, 0), false)
	_check(front.x > 1.2, "shot from the front: he falls backward (pitch %.2f)" % front.x)
	_check(back.x < -1.2, "shot in the back: he slumps forward (pitch %.2f)" % back.x)
	_check(absf(right.z) > 1.0 and absf(left.z) > 1.0 and right.z * left.z < 0.0, "shot from a flank: he falls sideways, to opposite sides (roll %.2f / %.2f)" % [right.z, left.z])
	_check(absf(right.y) > 0.4 and absf(left.y) > 0.4, "and spins (yaw %.2f / %.2f)" % [right.y, left.y])
	_check(absf(front.y) < 0.05, "a frontal hit does not spin him")
	var slow := _fall(Vector2(0, 1), false, 0.45)
	var fast := _fall(Vector2(0, 1), true, 0.45)
	_check(fast.x > slow.x + 0.3, "a headshot drops him faster (%.2f vs %.2f at 0.45 s)" % [fast.x, slow.x])
	# lying near the floor, rifle tossed away from the hands, dissolved before long
	var dd := PlaceholderSoldierModel.new()
	root.add_child(dd)
	dd.begin_death(Vector2(0, 1), false, false)
	dd.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	for i in 180:
		dd.advance(1.0 / 60.0)
	_check(dd._body.position.y < 0.5, "authored fall ends lying on the floor (hips at %.2f m)" % dd._body.position.y)
	_check(dd._rifle.position.distance_to(dd._arms[1].position) > 0.4, "the rifle has left his hands")
	_check(dd._boots[0].global_position.y > -0.05, "boots do not sink through the floor")
	_check(dd.visible and dd._fade > 0.99, "still lying there, solid, at 3 s")
	for i in 120:
		dd.advance(1.0 / 60.0)
	_check(not dd.visible, "dissolved and hidden after a few seconds (fade %.2f)" % dd._fade)
	dd.set_state(SoldierModel.IDLE, false, 0.0, 0.1)
	_check(dd.visible and dd._fade == 1.0 and dd._body.visible and not dd.has_ragdoll(), "respawn brings him back whole")
	dd.queue_free()

	# --- ragdoll: spawns on the High tier, settles, caps, never on Low
	var rd := PlaceholderSoldierModel.new()
	root.add_child(rd)
	rd.begin_death(Vector2(0, 1), false, true)
	rd.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	for i in 30:
		rd.advance(1.0 / 60.0)
		await physics_frame
	_check(rd.has_ragdoll(), "the ragdoll takes over after the stagger")
	_check(rd._ragdoll.bodies.size() == 11, "ragdoll has 11 body parts (%d)" % rd._ragdoll.bodies.size())
	var torso: RigidBody3D = rd._ragdoll.bodies[0]
	for i in 200:
		rd.advance(1.0 / 60.0)
		await physics_frame
	_check(torso.global_position.y < 0.6 and torso.global_position.y > -0.1, "ragdoll body rests on the floor (torso at %.2f m)" % torso.global_position.y)
	_check(SoldierRagdoll.simulating_count() == 0, "and has settled (frozen) within about two seconds")
	rd.queue_free()
	var cap_models: Array = []
	for i in 7:
		var m := PlaceholderSoldierModel.new()
		m.position = Vector3(i * 3.0, 0, 0)
		root.add_child(m)
		m.begin_death(Vector2(0, 1), i % 2 == 0, true)
		m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
		cap_models.append(m)
	for i in 24:
		for m in cap_models:
			m.advance(1.0 / 60.0)
		await physics_frame
	_check(SoldierRagdoll.simulating_count() <= SoldierRagdoll.MAX_LIVE, "at most %d ragdolls simulate at once (%d of 7)" % [SoldierRagdoll.MAX_LIVE, SoldierRagdoll.simulating_count()])
	var with_ragdoll := 0
	for m in cap_models:
		if m.has_ragdoll():
			with_ragdoll += 1
	_check(with_ragdoll == 7, "every body still has its (retired) ragdoll to lie in (%d)" % with_ragdoll)
	for m in cap_models:
		m.queue_free()
	var lowm := PlaceholderSoldierModel.new()
	root.add_child(lowm)
	lowm.set_quality(true)
	lowm.begin_death(Vector2(0, 1), false, true)
	lowm.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	for i in 40:
		lowm.advance(1.0 / 60.0)
	_check(not lowm.has_ragdoll(), "Low tier never builds a ragdoll")
	lowm.queue_free()
	var noact := _actor()
	noact.ragdoll_fx = false
	noact.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO})
	_frames(noact, 3)
	noact.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "alive": false, "hp": 0.0})
	_frames(noact, 60)
	_check(not (noact.model as PlaceholderSoldierModel).has_ragdoll(), "actor.ragdoll_fx = false uses the authored fall")
	noact.queue_free()

	# --- detail by camera distance: hysteresis, pose kept, Low quality, forced HERO, camo
	var lod := _actor()
	var lm: SoldierV2Model = lod.model
	var cam_at := func(d: float) -> Vector3: return Vector3(0, 0, d)
	var steps := [[20.0, 1, "GAME just outside HERO range"], [16.0, 0, "HERO inside 17 m"], [19.0, 0, "stays HERO at 19 m (hysteresis)"], [22.0, 1, "back to GAME past 21 m"],
		[90.0, 1, "GAME at 90 m"], [100.0, 2, "LOW past 95 m"], [85.0, 2, "stays LOW at 85 m (hysteresis)"], [75.0, 1, "GAME again under 80 m"]]
	for stp in steps:
		lod.update_lod(cam_at.call(stp[0]))
		_check(lm.detail == stp[1], "distance %.0f m: %s (detail %d)" % [stp[0], stp[2], lm.detail])
	lod.queue_free()
	var flick := _actor()
	var fm: SoldierV2Model = flick.model
	var changes := 0
	var last: int = fm.detail
	for i in 400:
		flick.update_lod(Vector3(0, 0, 18.9 + sin(i * 0.37) * 1.6))   # wobbling right on the HERO threshold
		if fm.detail != last:
			changes += 1
			last = fm.detail
	_check(changes <= 2, "a soldier wobbling on a threshold switches at most twice, no flicker (%d switches)" % changes)
	flick.queue_free()
	var keep := _mover(1.0, &"advancing")
	var km: SoldierV2Model = keep.model
	var tris_before := km.triangle_count()
	var phase_before: float = km._phase
	var pose_before: Dictionary = km._pose.duplicate()
	var state_before := keep.state
	keep.update_lod(Vector3(0, 0, 5.0))
	_check(km.triangle_count() > tris_before and km.detail == 0, "swapping to HERO changes only the meshes (%d -> %d triangles)" % [tris_before, km.triangle_count()])
	_check(km._phase == phase_before and km._pose == pose_before and keep.state == state_before, "the stride phase, pose and state are untouched by the swap")
	keep.ground_fx = false
	keep._process(1.0 / 60.0)
	_check(km.triangle_count() <= 450, "Low quality forces LOW whatever the distance (%d triangles)" % km.triangle_count())
	keep.ground_fx = true
	keep._process(1.0 / 60.0)
	_check(km.detail == 0, "and back to the distance level on High")
	keep.update_lod(Vector3(0, 0, 60.0), 0)
	_check(km.detail == 0, "forcing HERO (intro, podium) ignores the distance")
	keep.set_camo(true)
	_check(float(km._mat.get_shader_parameter("camo")) > 0.5, "camo switches on live")
	keep.set_model(SoldierV2Model.create(SoldierV2Parts.GAME))
	_check(float((keep.model as SoldierV2Model)._mat.get_shader_parameter("camo")) > 0.5, "a replaced model keeps the uniform style")
	keep.set_camo(false)
	_check(float((keep.model as SoldierV2Model)._mat.get_shader_parameter("camo")) < 0.5, "and camo switches off again (solid is the default)")
	keep.queue_free()
	_check(not _actor().camo, "solid kits are the default")

	# --- the uniform style setting: default solid, saved and restored
	var fs := FranchiseSettings.new()
	_check(not fs.viewer_camo, "uniform style defaults to Solid")
	fs.viewer_camo = true
	_check(FranchiseSettings.from_dict(fs.to_dict()).viewer_camo, "uniform style survives save and load")
	_check(not FranchiseSettings.from_dict({}).viewer_camo, "an old save without the key loads as Solid")

	print("Soldier animation: %s" % ("PASS" if _fail == 0 else "FAIL (%d)" % _fail))
	quit(1 if _fail > 0 else 0)


## Final body rotation (x pitch, y yaw, z roll) of an authored fall from `shot`, `at` seconds in (default: lying).
func _fall(shot: Vector2, head: bool, at := 2.0) -> Vector3:
	var m := PlaceholderSoldierModel.new()
	root.add_child(m)
	m.begin_death(shot, head, false)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	var t := 0.0
	while t < at:
		m.advance(1.0 / 60.0)
		t += 1.0 / 60.0
	var r := m._body.rotation
	m.queue_free()
	return r
