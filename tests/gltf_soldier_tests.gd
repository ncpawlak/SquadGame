extends SceneTree
## Mixamo-rigged Meshy soldier (GltfSoldierModel): the built asset (41-bone rig with fingers, full-res mesh with no LODs,
## the Pro Rifle Pack clips, in-place loops), state -> clip choice (directional gaits, hit and death variants), the M4 in
## the hands and its muzzle, the team-colour shader, and an actor driving it.
## Run: godot --headless --path . --script res://tests/gltf_soldier_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _bone(sk: Skeleton3D, b: String) -> Vector3:
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b))).origin


func _step(m: GltfSoldierModel, secs: float) -> void:
	for i in int(secs * 60.0):
		m.advance(1.0 / 60.0)
		await process_frame


func _drawn(sk: Skeleton3D, b: String) -> Vector3:
	return sk.global_transform * CombatHitbox.drawn(sk, sk.find_bone("mixamorig_" + b))


## set_state every frame as SoldierActor does; returns the clips in the order they played.
func _hold(m: GltfSoldierModel, state: StringName, secs: float, speed := 0.0, firing := false) -> Array:
	var seen := []
	var was := m.is_driven()
	m.set_driven(true)   # the clips on this clock, not the headless frames'
	for i in int(secs * 60.0):
		m.set_state(state, firing, speed, 0.2)
		if seen.is_empty() or seen[-1] != m.current_clip():
			seen.append(m.current_clip())
		m.advance(1.0 / 60.0)
		await process_frame
	m.set_driven(was)
	return seen


## Going down and getting up on the spot play stand_to_crouch / crouch_to_stand (sped to SHOWN) then the pose; on the
## move or firing he goes straight to the new pose; turning back half way starts the other from where he is.
func _crouch_shift(m: GltfSoldierModel) -> void:
	m.set_hint({"move": Vector2.ZERO})
	await _hold(m, SoldierModel.AIM, 0.3)
	var down := await _hold(m, SoldierModel.CROUCH, GltfCrouchShift.SHOWN[&"stand_to_crouch"] + 0.15)
	_check(down == [&"stand_to_crouch", &"crouch"], "crouching on the spot: stand_to_crouch, then crouch (%s)" % [down])
	var up := await _hold(m, SoldierModel.AIM, GltfCrouchShift.SHOWN[&"crouch_to_stand"] + 0.15)
	_check(up == [&"crouch_to_stand", &"idle_aiming"], "standing up: crouch_to_stand, then idle_aiming (%s)" % [up])
	await _hold(m, SoldierModel.CROUCH, 0.2)
	var back := await _hold(m, SoldierModel.AIM, 1.0 / 30.0)
	var a := m._anim
	_check(back == [&"crouch_to_stand"] and a.current_animation_position > 0.3 * a.current_animation_length,
		"standing back up half way down starts crouch_to_stand part way (%.2f of it)" % (a.current_animation_position / a.current_animation_length))
	await _hold(m, SoldierModel.AIM, 0.6)
	var fire := await _hold(m, SoldierModel.CROUCH, 0.1, 0.0, true)
	_check(fire == [&"crouch_aiming"], "firing as he drops: straight to crouch_aiming (%s)" % [fire])
	m.set_hint({"move": Vector2(0, -1)})
	var walk := await _hold(m, SoldierModel.WALK, 0.1, 2.2)
	walk = await _hold(m, SoldierModel.CROUCH, 0.1, 2.2)
	_check(walk == [&"crouch_walk_forward"], "crouching on the move: straight to crouch_walk (%s)" % [walk])
	m.set_hint({"move": Vector2.ZERO})
	await _hold(m, SoldierModel.AIM, 0.6)


## Standing still while his aim turns: the feet hold and the spine twists (the drawn arms, and so the hitboxes, go with
## the chest); past TURN_AT the feet step round, one at a time without sliding; never more twist than TWIST_MAX.
func _turn_in_place(m: GltfSoldierModel, sk: Skeleton3D) -> void:
	var ts := m._turn_mod
	m.rotation.y = 0.0
	m.set_hint({"move": Vector2.ZERO, "engaged": true})
	m.set_state(SoldierModel.AIM, false, 0.0, 0.0)
	_drawn(sk, "Hips")
	await _step(m, 0.5)
	var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z)
	var arm0: Vector2 = flat.call(_drawn(sk, "RightArm") - _drawn(sk, "LeftArm"))
	var foot0 := _drawn(sk, "LeftFoot")
	m.rotation.y = deg_to_rad(40.0)
	await _step(m, 0.2)
	var arm1: Vector2 = flat.call(_drawn(sk, "RightArm") - _drawn(sk, "LeftArm"))
	_check(absf(rad_to_deg(ts.offset) + 40.0) < 1.0 and not ts.stepping(), "aiming 40° round, his feet hold (twist %.1f°)" % rad_to_deg(ts.offset))
	_check(_drawn(sk, "LeftFoot").distance_to(foot0) < 0.03, "the planted foot does not slide (%.3f m)" % _drawn(sk, "LeftFoot").distance_to(foot0))
	_check(absf(rad_to_deg(absf(arm0.angle_to(arm1))) - 40.0) < 8.0,
		"the drawn shoulders turn with the aim (%.1f°)" % rad_to_deg(arm0.angle_to(arm1)))
	m.rotation.y = deg_to_rad(70.0)
	await _step(m, 0.02)
	_check(ts.stepping() and ts._left_first, "past TURN_AT the feet step round, left foot first")
	var right0 := _drawn(sk, "RightFoot")
	await _step(m, 0.1)
	_check(_drawn(sk, "RightFoot").distance_to(right0) < 0.03, "the trailing foot waits its turn (%.3f m)" % _drawn(sk, "RightFoot").distance_to(right0))
	await _step(m, 0.5)
	_check(not ts.stepping() and absf(ts.offset) < 0.02, "the step ends square to the aim (%.1f°)" % rad_to_deg(ts.offset))
	m.rotation.y = deg_to_rad(70.0 - 150.0)
	await _step(m, 0.02)
	_check(absf(ts.offset) <= GltfTurnStep.TWIST_MAX + 0.001, "a snap turn never twists past TWIST_MAX (%.1f°)" % rad_to_deg(ts.offset))
	await _step(m, 0.6)
	_check(absf(ts.offset) < 0.02, "and the feet come round")
	m.set_hint({"move": Vector2(0, -1)})
	m.set_state(SoldierModel.WALK, false, 2.2, 0.0)
	m.rotation.y = 0.0
	await _step(m, 0.5)
	_check(absf(ts.offset) < 0.05, "walking, the feet follow the body (%.1f°)" % rad_to_deg(ts.offset))
	_check(is_equal_approx(GltfHeadLook.shown(0.5), 0.5) and is_equal_approx(GltfHeadLook.shown(PI * 0.5), GltfHeadLook.LIMIT)
		and GltfHeadLook.shown(PI) == 0.0 and GltfHeadLook.shown(-deg_to_rad(130.0)) < 0.0, "the head look clamps and fades")
	m.rotation.y = 0.0


## The Combine Center clips (tools/combine_clips.json) and the combat clips (tools/combat_clips.json), added with
## --add-clips: every entry and alias is in the scene, empty-handed unless "armed", loops or plays once as listed, loops and stripped one-shots stay in place, slices are cut to length and
## the 8-way jog set moves the way it is named.
func _combine_clips(anim: AnimationPlayer, skel: Skeleton3D) -> void:
	var hips := NodePath("%s:mixamorig_Hips" % anim.get_node(anim.root_node).get_path_to(skel))
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tools/combine_clips.json"))
	entries.append_array(JSON.parse_string(FileAccess.get_file_as_string("res://tools/combat_clips.json")))
	for e: Dictionary in entries:
		for n in [e.name] + e.get("alias", []):
			var a := anim.get_animation(n)
			if a == null:
				_check(false, "clip %s" % n)
				continue
			_check(a.get_meta("unarmed", false) == not e.get("armed", false) and (a.loop_mode != Animation.LOOP_NONE) == e.loop,
					"clip %s: %s, %s" % [n, "armed" if e.get("armed", false) else "empty hands", "loops" if e.loop else "once"])
			var t := a.find_track(hips, Animation.TYPE_POSITION_3D)
			if (e.loop or e.get("strip", false)) and t >= 0:
				var d: Vector3 = a.position_track_interpolate(t, a.length) - a.position_track_interpolate(t, 0.0)
				_check(Vector2(d.x, d.z).length() < 0.05, "%s stays in place (drift %.3f m)" % [n, Vector2(d.x, d.z).length()])
			if e.has("slice"):
				_check(is_equal_approx(a.length, e.slice[1] - e.slice[0]), "%s cut to %.2f s (got %.2f)" % [n, e.slice[1] - e.slice[0], a.length])
	_check(anim.get_animation(&"run_unarmed") == anim.get_animation(&"sprint_unarmed"), "run_unarmed shares the sprint clip")
	for d in GltfSoldierModel.DIRS:
		var a := anim.get_animation("jog_unarmed" if d == "forward" else "jog_%s" % d)
		_check(a != null and (a.get_meta("move", Vector2.ZERO) as Vector2).distance_to(GltfSoldierModel.DIRS[d]) < 0.35,
				"jog_%s moves %s" % [d, d])
	_check(float(anim.get_animation(&"sprint_launch").get_meta("travel", 0.0)) > 1.4, "sprint_launch keeps its 1.6 m travel as a meta")


func _run() -> void:
	# --- the asset
	var rig: Node3D = GltfSoldierModel.SCENE.instantiate()
	root.add_child(rig)
	var skel: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	_check(skel.get_bone_count() == 41, "41 Mixamo bones (got %d)" % skel.get_bone_count())
	for b in ["mixamorig_Hips", "mixamorig_Head", "mixamorig_RightHand", "mixamorig_RightHandIndex1", "mixamorig_LeftHandThumb1"]:
		_check(skel.find_bone(b) >= 0, "bone %s" % b)
	var mi: MeshInstance3D = skel.find_children("*", "MeshInstance3D", false, false)[0]
	var tris: int = mi.mesh.surface_get_array_index_len(0) / 3
	_check(tris >= 36000, "full-resolution mesh kept (%d tris)" % tris)
	_check(RenderingServer.mesh_get_surface(mi.mesh.get_rid(), 0).get("lods", []).size() == 0, "no generated LODs")
	var anim: AnimationPlayer = rig.find_children("*", "AnimationPlayer", true, false)[0]
	_check(anim.get_animation_list().size() == 146, "146 clips (got %d)" % anim.get_animation_list().size())
	_combine_clips(anim, skel)
	var wu := anim.get_animation(GltfSoldierModel.WALK_UNARMED)
	_check(wu != null and wu.loop_mode != Animation.LOOP_NONE and float(wu.get_meta("speed", 0.0)) > 0.5,
			"walk_unarmed loops in place with a walking speed")
	for g in ["walk", "run", "sprint", "crouch_walk"]:
		for d in GltfSoldierModel.DIRS:
			var a := anim.get_animation("%s_%s" % [g, d])
			if a == null or a.loop_mode != Animation.LOOP_LINEAR:
				_check(false, "%s_%s exists and loops" % [g, d])
				continue
			# in place: the hips end where they start (no root drift for the actor's positions to fight)
			var t := a.find_track(NodePath("%s:mixamorig_Hips" % anim.get_node(anim.root_node).get_path_to(skel)), Animation.TYPE_POSITION_3D)
			if t >= 0:
				var drift: Vector3 = a.position_track_interpolate(t, a.length) - a.position_track_interpolate(t, 0.0)
				_check(Vector2(drift.x, drift.z).length() < 0.05, "%s_%s stays in place (drift %.3f m)" % [g, d, Vector2(drift.x, drift.z).length()])
			_check((a.get_meta("move", Vector2.ZERO) as Vector2).distance_to(GltfSoldierModel.DIRS[d]) < 0.35, "%s_%s moves %s" % [g, d, d])
	for c in ["idle", "idle_aiming", "crouch", "crouch_aiming", "reload", "victory", "hit_standing", "hit_crouched",
			"hit_walking", "hit_sprinting", "hit_headshot", "death_front", "death_back", "death_right",
			"death_front_headshot", "death_back_headshot", "death_crouch_headshot", "breathing_idle"]:
		_check(anim.has_animation(c), "clip %s" % c)
	anim.play(&"idle")
	anim.seek(0.5, true)
	var top := _bone(skel, "mixamorig_HeadTop_End").y
	_check(top > 1.65 and top < 1.95, "stands about 1.8 m tall in idle (head top %.2f)" % top)
	_check(_bone(skel, "mixamorig_LeftToeBase").y < 0.15, "feet on the ground in idle")
	# where each death clip's head ends up (the rig faces +Z, his left is +X): CombatReactions.death_clip relies on these
	CombatReactions.add_mirrors(anim)
	var falls := {&"death_front_headshot": Vector3(0, 0, -1), &"death_back": Vector3(0, 0, 1),
		&"death_back_headshot": Vector3(0, 0, 1), &"death_crouch_headshot": Vector3(0, 0, 1), &"death_right": Vector3(1, 0, 0),
		&"death_fall_back": Vector3(0, 0, -1), &"death_crouch_back": Vector3(0, 0, -1), &"death_running": Vector3(0, 0, 1),
		&"death_front": Vector3(0, 0, 1), CombatReactions.DEATH_LEFT: Vector3(-1, 0, 0)}
	for c in falls:
		anim.play(c)
		anim.seek(0.0, true)
		var h0 := _bone(skel, "mixamorig_Head")
		anim.seek(anim.get_animation(c).length, true)
		var fell := _bone(skel, "mixamorig_Head") - h0
		fell.y = 0.0
		_check(fell.dot(falls[c]) > 0.4, "%s falls %s (head moved %s)" % [c, falls[c], fell])
	rig.queue_free()

	# --- clip choice (pure, deterministic)
	_check(GltfSoldierModel.nearest_dir(Vector2(0, -1)) == "forward", "forward")
	_check(GltfSoldierModel.nearest_dir(Vector2(0.1, 1)) == "backward", "backpedal")
	_check(GltfSoldierModel.nearest_dir(Vector2(1, -0.1)) == "right", "strafe right")
	var edge := Vector2(0.906, -0.423)    # 25 degrees off right, just past the 22.5 degree boundary
	_check(GltfSoldierModel.nearest_dir(edge, "right") == "right" and GltfSoldierModel.nearest_dir(edge, "forward_right") == "forward_right",
		"hysteresis keeps the current direction near a boundary")
	var CR := CombatReactions
	_check(CR.hit_clip(SoldierModel.CROUCH) == &"hit_crouched" and CR.hit_clip(SoldierModel.SPRINT) == &"hit_sprinting" \
		and CR.hit_clip(SoldierModel.RUN) == &"hit_walking" and CR.hit_clip(SoldierModel.AIM) == &"hit_standing", "hit variant by state")
	_check(CR.hit_clip(SoldierModel.RUN, true) == &"hit_headshot" and CR.hit_clip(SoldierModel.AIM, true) == &"hit_headshot" \
		and CR.hit_clip(SoldierModel.CROUCH, true) == &"hit_crouched", "a head hit snaps back, except crouched (the flinch snaps it)")
	# every death falls away from the shooter (see CombatReactions for which way each clip really falls)
	var front := Vector2(0, 1)
	var back := Vector2(0, -1)
	_check(CR.death_clip(front, false, false) == &"death_fall_back", "standing body shot from the front falls backward")
	_check(CR.death_clip(front, true, false) == &"death_front_headshot", "standing headshot from the front")
	_check(CR.death_clip(front, false, false, false, HitRegions.HEAD) == &"death_front_headshot", "the head region is a headshot")
	_check(CR.death_clip(front, false, true) == &"death_crouch_back", "crouched body shot from the front falls backward")
	_check(CR.death_clip(front, true, true) == &"death_crouch_headshot", "crouched headshot from the front")
	_check(CR.death_clip(back, false, false) == &"death_back", "shot from behind")
	_check(CR.death_clip(back, false, false, false, HitRegions.LEG) == &"death_front", "legs shot from behind")
	_check(CR.death_clip(back, false, false, true) == &"death_running", "shot from behind on the run")
	_check(CR.death_clip(back, true, false) == &"death_back_headshot", "standing headshot from behind")
	_check(CR.death_clip(back, true, true) == &"death_crouch_headshot" and CR.death_clip(back, false, true) == &"death_crouch_headshot",
		"crouched from behind: the nearest forward fall")
	_check(CR.wants_ragdoll(back, true, true) and not CR.wants_ragdoll(front, true, true) and not CR.wants_ragdoll(back, true, false),
		"only a crouched headshot from behind ragdolls")
	_check(CR.death_clip(Vector2(-1, 0), false, false) == &"death_right", "shot from the right")
	_check(CR.death_clip(Vector2(1, 0), false, false, false, &"", true) == CR.DEATH_LEFT and CR.death_turn(Vector2(1, 0), true) == 0.0,
		"shot from the left: the mirrored fall, no turn")
	_check(CR.death_clip(Vector2(1, 0), false, false) == &"death_front_headshot" and CR.death_turn(Vector2(1, 0)) > 1.5,
		"shot from the left, no mirror: turns to face it, falls backward")
	_check(CR.death_turn(front) == 0.0 and CR.death_turn(Vector2(-1, 0)) == 0.0, "no turn otherwise")
	_check(CR.big_hit(HitRegions.CHEST, 5.0) and not CR.big_hit(HitRegions.ARM, 10.0) and CR.big_hit(HitRegions.LEG, 30.0),
		"torso hits always play the hit clip, limbs only big ones")
	_check(CR.flinch_bone(HitRegions.HEAD) == "Head" and CR.flinch_bone(HitRegions.ARM, "mixamorig_LeftForeArm") == "LeftForeArm",
		"the flinch lands on the hit bone, else the region's")
	var wounded := MatchEngine.Combatant.new()
	CR.wound(wounded, HitRegions.CHEST)
	var unhurt := wounded.limp
	CR.wound(wounded, HitRegions.LEG)
	_check(unhurt == 1.0 and wounded.limp == CR.LIMP_RATE, "a leg wound slows him (limp %.2f)" % wounded.limp)

	# --- the model
	var m := GltfSoldierModel.new()
	root.add_child(m)
	await process_frame
	var ap: AnimationPlayer = m.find_children("*", "AnimationPlayer", true, false)[0]
	m.set_hint({"move": Vector2(1, 0)})
	m.set_state(SoldierModel.RUN, false, 2.2, 0.1)
	_check(m.current_clip() == &"walk_right", "a sim-speed run sideways strides with walk_right (%s)" % m.current_clip())
	var mskel0: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
	var foot: float = ap.speed_scale * GltfSoldierModel.stride_speed(ap.get_animation(m.current_clip()), mskel0) * GltfSoldierModel.ACTOR_SCALE
	_check(absf(foot - 2.2) < 0.05, "stride speed matches the ground speed, no foot slide (%.2f m/s)" % foot)
	m.set_state(SoldierModel.RUN, false, 6.0, 0.1)
	_check(m.current_clip() == &"walk_right", "a gait flip within GAIT_HOLD is ignored (%s)" % m.current_clip())
	m.advance(GltfSoldierModel.GAIT_HOLD)
	m.set_state(SoldierModel.RUN, false, 6.0, 0.1)
	_check(m.current_clip() == &"run_right", "a fast run plays run_right (%s)" % m.current_clip())
	var slow := ap.speed_scale
	m.set_hint({"move": Vector2(0, -1)})
	m.advance(GltfSoldierModel.GAIT_HOLD)
	m.set_state(SoldierModel.SPRINT, false, 10.0, 0.1)
	_check(m.current_clip() == &"sprint_forward" and ap.speed_scale > slow, "sprint forward, faster playback (%.2f -> %.2f)" % [slow, ap.speed_scale])
	_check(m.rig_targets().x == 0.0, "sprinting, the left hand leaves the foregrip (the arm pumps, not IK'd into his chest)")
	var nat := [2.55, 6.38, 9.56]
	_check(GltfSoldierModel.gait_for(4.2, nat, "walk") == "walk" and GltfSoldierModel.gait_for(4.2, nat, "run") == "run", "gait switch has hysteresis")
	_check(GltfSoldierModel.gait_for(3.0, nat, "sprint") == "walk", "gait drops straight to walk when slow")
	m.set_hint({"move": Vector2.ZERO, "engaged": true})
	var drop := await _hold(m, SoldierModel.CROUCH, 0.6)
	_check(drop[-1] == &"crouch_aiming", "engaged crouch aims (%s)" % [drop])
	m.set_state(SoldierModel.HIT, false, 0.0, 0.05)
	_check(m.current_clip() == &"hit_crouched" and ap.speed_scale >= 1.0, "hit while crouched")
	m.set_hint({"move": Vector2.ZERO, "crouched": true})
	m.set_state(SoldierModel.RELOAD, false, 0.0, 0.05)
	m.set_state(SoldierModel.HIT, false, 0.0, 0.05)
	_check(m.current_clip() == &"hit_crouched", "hit in a crouched reload stays down (%s)" % m.current_clip())
	for st in [SoldierModel.IDLE, SoldierModel.AIM, SoldierModel.PEEK, SoldierModel.RELOAD, SoldierModel.CELEBRATE, SoldierModel.WALK]:
		m.set_state(st, false, 0.5, 0.1)
		_check(ap.has_animation(m.current_clip()) and ap.current_animation == m.current_clip(), "%s plays %s" % [st, m.current_clip()])

	# rifle and hands
	m.set_hint({"move": Vector2.ZERO, "engaged": true})
	m.set_state(SoldierModel.AIM, true, 0.0, 0.0)
	await _step(m, 0.3)
	var muzzle := m.get_muzzle()
	_check(muzzle != null and muzzle.is_inside_tree(), "muzzle exists")
	_check(muzzle.global_basis.get_scale().is_equal_approx(Vector3.ONE), "muzzle has unit scale (shot fx parent to it)")
	var mskel: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
	var rifle_mi: MeshInstance3D = m.find_child("M4", true, false)
	var length: float = rifle_mi.get_aabb().size.x * rifle_mi.global_basis.get_scale().x
	_check(absf(length - 0.85) < 0.05, "rifle about 0.85 m long (%.2f)" % length)
	var rhand := _bone(mskel, "mixamorig_RightHand")
	_check(rhand.distance_to(muzzle.global_position) > 0.5, "muzzle well ahead of the grip hand")
	_check((-muzzle.global_basis.z).dot(Vector3(0, 0, -1)) > 0.7, "muzzle points forward (-Z) when aiming")
	var rifle: Transform3D = m._rifle.transform    # skeleton space, like the palms
	var s := GltfSoldierModel.RIFLE_SCALE
	# Skeleton3D restores the animated pose after its modifiers, so read the IK'd hands while the update is live.
	var seen := {}
	var grab := func() -> void:
		seen.r = m._palm("Right")
		seen.l = m._palm("Left")
	mskel.skeleton_updated.connect(grab)
	await process_frame
	await process_frame
	mskel.skeleton_updated.disconnect(grab)
	rifle = m._rifle.transform
	var grip: float = seen.r.distance_to(rifle * (GltfSoldierModel.RIFLE_GRIP * s))
	var guard: float = seen.l.distance_to(rifle * (GltfSoldierModel.LEFT_PALM * s))
	_check(grip < 0.03, "right palm on the pistol grip (%.3f m)" % grip)
	_check(guard < 0.03, "left palm on the foregrip (%.3f m)" % guard)
	var shoulder := _bone(mskel, "mixamorig_RightArm")
	var butt := mskel.global_transform * (rifle * (GltfSoldierModel.RIFLE_BUTT * s))
	_check(butt.distance_to(shoulder) < 0.15, "stock in the shoulder while aiming (%.3f m)" % butt.distance_to(shoulder))
	m.set_state(SoldierModel.RELOAD, false, 0.0, 0.0)
	m.pose_at(0.8)
	await process_frame
	await process_frame
	var in_hand := mskel.get_bone_global_pose(mskel.find_bone("mixamorig_RightHand")) * GltfSoldierModel._rifle_in_hand
	_check(m._rifle.transform.origin.distance_to(in_hand.origin) < 0.01, "reload carries the rifle in the right hand")
	# reloading on the move: the upper body reloads, the legs keep striding (no sliding)
	m.set_state(SoldierModel.AIM, true, 0.0, 0.0)
	m.set_hint({"move": Vector2(0, -1)})
	m.set_state(SoldierModel.WALK, false, 2.2, 0.0)
	await _step(m, 0.3)
	var walk_phase := ap.current_animation_position / ap.current_animation_length
	m.set_state(SoldierModel.RELOAD, false, 2.2, 0.0)
	_check(absf(m._legs_phase - walk_phase) < 0.02, "the leg layer starts in step with the walk")
	await _step(m, 0.4)
	var ll := m.leg_layer()
	_check(m.current_clip() == &"reload" and is_equal_approx(ll[0], 1.0) and ll[1] == &"walk_forward",
			"a moving reload layers walk_forward legs under it (%s, %.2f)" % [ll[1], ll[0]])
	var upleg := mskel.find_bone("mixamorig_LeftUpLeg")
	var rots: Array[Quaternion] = []
	var grab_leg := func() -> void: rots.append(mskel.get_bone_pose_rotation(upleg))
	mskel.skeleton_updated.connect(grab_leg)
	await _step(m, 0.5)
	mskel.skeleton_updated.disconnect(grab_leg)
	var swing := 0.0
	for q in rots:
		swing = maxf(swing, rots[0].angle_to(q))
	_check(swing > 0.3, "the thigh swings while reloading on the move (%.2f rad)" % swing)
	var lphase := m._legs_phase
	m.set_state(SoldierModel.WALK, false, 2.2, 0.0)
	_check(absf(ap.current_animation_position / ap.current_animation_length - lphase) < 0.02, "back to walking in step")
	m.set_hint({"move": Vector2.ZERO})
	m.set_state(SoldierModel.RELOAD, false, 0.0, 0.0)
	await _step(m, 0.3)
	_check(m.leg_layer()[0] == 0.0, "a standing reload keeps the clip's own legs")
	await _turn_in_place(m, mskel)
	await _crouch_shift(m)
	m.set_hint({"move": Vector2.ZERO, "engaged": true})
	m.set_state(SoldierModel.AIM, true, 0.0, 0.0)

	# team colour (muted to cloth), camo, skin
	m.set_outfit(Color.RED, Color.YELLOW, Color(0.15, 0.15, 0.15))
	var body: MeshInstance3D = mskel.find_children("*", "MeshInstance3D", false, false)[0]
	var kit := body.material_override as ShaderMaterial
	var main_c: Color = kit.get_shader_parameter("main_col")
	_check(kit != null and is_equal_approx(main_c.h, 0.0) and main_c.s <= GltfSoldierModel.MUTE_MAIN.x + 0.001
			and main_c.v <= GltfSoldierModel.MUTE_MAIN.z + 0.001, "shirt takes the main colour, muted to cloth")
	_check((kit.get_shader_parameter("second_col") as Color).is_equal_approx(Color(0.15, 0.15, 0.15)), "trousers take the base colour")
	m.set_outfit(Color.BLUE, Color.YELLOW)
	var sec: Color = kit.get_shader_parameter("second_col")
	_check(is_equal_approx(sec.h, Color.YELLOW.h), "trousers fall back to the trim")
	m.set_camo(true)
	_check(kit.get_shader_parameter("camo") == 1.0, "camo switches the trousers' pattern on")
	m.set_camo(false)
	m.set_skin(GltfSoldierModel.SKIN_BAKED)
	_check((kit.get_shader_parameter("skin_ratio") as Vector3).is_equal_approx(Vector3.ONE), "the baked tone keeps the bake")
	m.set_skin(Look.SKIN[Look.SKIN.size() - 1])
	var sr: Vector3 = kit.get_shader_parameter("skin_ratio")
	_check(sr.x < 0.5 and sr.x > 0.05 and sr.z < sr.x, "a dark tone darkens and warms the skin")
	var mask := (kit.get_shader_parameter("mask_tex") as Texture2D).get_image()
	if mask.is_compressed():
		mask.decompress()
	var has := [false, false, false, false]
	for y in range(0, mask.get_height(), 4):
		for x in range(0, mask.get_width(), 4):
			var px := mask.get_pixel(x, y)
			for ch in 4:
				has[ch] = has[ch] or px[ch] > 0.9
	_check(has.all(func(h): return h), "mask has shirt, trousers, skin and armband texels %s" % [has])

	# death and respawn
	m.begin_death(Vector2(1, 0), false)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	await _step(m, 0.5)
	_check(m.current_clip() == CombatReactions.DEATH_LEFT and absf(angle_difference(m._rig.rotation.y, PI)) < 0.1,
			"shot from his left: the mirrored death_right, no turn (%s, yaw %.2f)" % [m.current_clip(), m._rig.rotation.y])
	m.begin_death(Vector2(0, -1), false)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	_check(m.current_clip() == &"death_back", "death plays the chosen clip")
	m.pose_at(99.0)
	await process_frame
	_check(_bone(mskel, "mixamorig_Head").y < 0.6, "death ends on the ground (head y %.2f)" % _bone(mskel, "mixamorig_Head").y)
	m.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	ap.speed_scale = 1.0
	await _step(m, 0.3)
	_check(_bone(mskel, "mixamorig_Head").y > 1.4, "respawn stands him back up")
	_check(is_equal_approx(m._rig.rotation.y, PI), "respawn faces him forward again")
	# headshots crouched and standing each have their own death
	m.set_state(SoldierModel.CROUCH, false, 0.0, 0.0)
	await _step(m, 0.1)
	m.begin_death(Vector2(0, 1), true)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	_check(m.current_clip() == &"death_crouch_headshot", "crouched headshot: death_crouch_headshot (%s)" % m.current_clip())
	m.set_state(SoldierModel.AIM, true, 0.0, 0.0)
	await _step(m, 0.1)
	m.begin_death(Vector2(0, 1), false, false, HitRegions.HEAD)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	_check(m.current_clip() == &"death_front_headshot", "standing headshot: death_front_headshot (%s)" % m.current_clip())
	m.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	await _step(m, 0.2)
	# a hit bone flinches over the clip, then springs back
	var fb := mskel.find_bone("mixamorig_Head")
	m.flinch("Head", m.global_basis.z, CombatReactions.KICK_BIG)
	await _step(m, 0.08)
	var bent: float = m._flinch_mod.angle(fb)
	await _step(m, 1.0)
	_check(bent > 0.1 and m._flinch_mod.angle(fb) < 0.02, "a head hit snaps the head (%.2f rad) and it springs back (%.3f)" % [bent, m._flinch_mod.angle(fb)])
	# a leg wound: limp_walk legs under the rifle upper body
	m.set_hint({"move": Vector2(0, -1), "limp": true})
	m.set_state(SoldierModel.RUN, false, 1.2, 0.1)
	await _step(m, 0.5)
	var lw := m.leg_layer()
	_check(m.current_clip() == &"idle" and lw[1] == &"limp_walk" and float(lw[0]) > 0.5,
		"limping: limp_walk legs (%s, %.2f) under %s" % [lw[1], lw[0], m.current_clip()])
	m.set_hint({"move": Vector2.ZERO, "engaged": true})
	m.set_state(SoldierModel.AIM, true, 0.0, 0.0)
	await _step(m, 0.4)
	var aim_fwd := -m.get_muzzle().global_basis.z.normalized()
	m.set_hint({"move": Vector2(0, -1), "engaged": true, "limp": true})
	for i in 30:
		m.set_state(SoldierModel.RUN, true, 1.5, 0.1)
		await _step(m, 1.0 / 60.0)
	var limp_fwd := -m.get_muzzle().global_basis.z.normalized()
	_check(m.current_clip() == &"idle_aiming" and rad_to_deg(aim_fwd.angle_to(limp_fwd)) < 10.0,
		"limping and firing he keeps the rifle up on the aim (%.1f deg off)" % rad_to_deg(aim_fwd.angle_to(limp_fwd)))
	m.set_hint({})
	m.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	await _step(m, 0.2)

	# driven (the replay): the clips only move on the caller's clock, at the player's speed scale
	m.set_driven(true)
	m.set_state(SoldierModel.AIM, true, 0.0, 0.1)
	m.advance(0.1)
	var p0 := ap.current_animation_position
	for i in 10:
		await process_frame
	var still := is_equal_approx(ap.current_animation_position, p0)
	ap.speed_scale = 0.25
	m.advance(0.4)
	var stepped := ap.current_animation_position - p0
	if stepped < 0.0:
		stepped += ap.get_animation(ap.current_animation).length
	_check(m.is_driven() and still and absf(stepped - 0.1) < 0.01, "driven: frozen between steps, 0.4 s at 0.25x moves the clip 0.1 s (moved %.3f)" % stepped)
	# a restored death lies in its final pose at once, no fall
	m.begin_death(Vector2(0, 1), true)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	m.settle_death()
	m.advance(1.0 / 60.0)
	await process_frame
	_check(m.current_clip() == &"death_front_headshot" and _bone(mskel, "mixamorig_Head").y < 0.6,
		"settle_death: the death clip's last frame straight away (%s, head y %.2f)" % [m.current_clip(), _bone(mskel, "mixamorig_Head").y])
	m.set_driven(false)
	ap.speed_scale = 1.0
	m.queue_free()

	# --- ragdoll (High): a crouched headshot from behind falls in physics onto the ground, keeps his size, freezes, and
	# goes away when he lives again
	var rmover := Node3D.new()
	rmover.scale = Vector3.ONE * GltfSoldierModel.ACTOR_SCALE
	root.add_child(rmover)
	var rd := GltfSoldierModel.new()
	rmover.add_child(rd)
	await process_frame
	var rskel: Skeleton3D = rd.find_children("*", "Skeleton3D", true, false)[0]
	rd.set_state(SoldierModel.CROUCH, false, 0.0, 0.0)
	await _step(rd, 0.3)
	var span0 := _bone(rskel, "mixamorig_Head").distance_to(_bone(rskel, "mixamorig_Hips"))
	var head0 := _bone(rskel, "mixamorig_Head")
	rd.begin_death(Vector2(0, -1), true, true)
	rd.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	var rag := rskel.get_node_or_null("Ragdoll") as GltfRagdoll
	_check(rag != null and rd.current_clip() == &"death_crouch_headshot", "a crouched headshot from behind ragdolls (High) over death_crouch_headshot")
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2600:
		rd.advance(1.0 / 60.0)
		await physics_frame
	var head1 := _bone(rskel, "mixamorig_Head")
	var span1 := head1.distance_to(_bone(rskel, "mixamorig_Hips"))
	_check(head1.y > -0.1 and head1.y < head0.y - 0.3, "the ragdoll falls onto the ground (head y %.2f -> %.2f)" % [head0.y, head1.y])
	_check(head1.z < head0.z - 0.1, "and forward, along the round (head z %.2f -> %.2f)" % [head0.z, head1.z])
	_check(absf(span1 - span0) < span0 * 0.35, "and keeps his size (head to hips %.2f -> %.2f m)" % [span0, span1])
	_check(rag != null and is_instance_valid(rag) and rag.is_frozen(), "then freezes where he lies")
	rd.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	await _step(rd, 0.2)
	_check(rskel.get_node_or_null("Ragdoll") == null and _bone(rskel, "mixamorig_Head").y > 1.0, "respawn drops the ragdoll and stands him up")
	rmover.queue_free()
	var lowm := GltfSoldierModel.new()
	root.add_child(lowm)
	await process_frame
	lowm.set_state(SoldierModel.CROUCH, false, 0.0, 0.0)
	lowm.begin_death(Vector2(0, -1), true, false)
	lowm.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	_check(lowm.find_children("Ragdoll", "", true, false).is_empty() and lowm.current_clip() == &"death_crouch_headshot",
		"Low: no ragdoll, death_crouch_headshot")
	lowm.queue_free()

	# --- foot plant: walking at sim speed, a planted toe holds its spot on the ground
	var mover := Node3D.new()
	mover.scale = Vector3.ONE * GltfSoldierModel.ACTOR_SCALE    # as SoldierActor carries him
	root.add_child(mover)
	var fp := GltfSoldierModel.new()
	mover.add_child(fp)
	await process_frame
	var fskel: Skeleton3D = fp.find_children("*", "Skeleton3D", true, false)[0]
	var pm: GltfFootPlant = fp.foot_plant()
	fp.set_hint({"move": Vector2(0, -1)})
	fp.set_state(SoldierModel.RUN, false, 2.2, 0.1)
	var fap: AnimationPlayer = fp.find_children("*", "AnimationPlayer", true, false)[0]
	fap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL    # headless frames aren't 1/60 s
	var slip := {"held": 0, "worst": 0.0}
	var toe_last := [null, null]
	var on_update := func() -> void:
		for i in pm._legs.size():
			var toe: Vector3 = fskel.global_transform * fskel.get_bone_global_pose(pm._legs[i][3]).origin
			if pm._locked[i] and toe_last[i] != null and pm.weight >= 1.0:    # steady stride, past the fade-in
				slip.held += 1
				slip.worst = maxf(slip.worst, Vector2(toe.x - toe_last[i].x, toe.z - toe_last[i].z).length())
			toe_last[i] = toe if pm._locked[i] else null
	fskel.skeleton_updated.connect(on_update)
	for i in 90:
		mover.position.z -= 2.2 / 60.0
		fp.advance(1.0 / 60.0)
		fap.advance(1.0 / 60.0)
		await process_frame
	fskel.skeleton_updated.disconnect(on_update)
	_check(pm.weight > 0.99 and slip.held > 30 and slip.worst < 0.01, "a planted foot stays put while he walks (%d frames held, worst slip %.3f m)" % [slip.held, slip.worst])
	fap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	fp.set_state(SoldierModel.IDLE, false, 0.0, 0.1)
	await _step(fp, 0.5)
	_check(pm.weight == 0.0, "foot plant lets go when he stops striding")
	mover.queue_free()

	# --- standby (menus, line-ups): breathing idle with random fidgets, or rifle_idle armed
	var sm := GltfSoldierModel.new()
	root.add_child(sm)
	await process_frame
	var sap: AnimationPlayer = sm.find_children("*", "AnimationPlayer", true, false)[0]
	for f: StringName in GltfSoldierModel.STANDBY_FIDGETS:
		_check(sap.has_animation(f) and sap.get_animation(f).loop_mode == Animation.LOOP_NONE, "fidget %s plays once" % f)
	_check(sap.has_animation(&"rifle_idle") and sap.get_animation(&"rifle_idle").loop_mode == Animation.LOOP_LINEAR, "rifle_idle loops")
	sm.set_standby(GltfSoldierModel.Standby.UNARMED)
	_check(sm.current_clip() == &"breathing_idle" and not sm._rifle.visible and not sm._rig_mod.active, "unarmed standby: breathing, rifle away")
	sm._standby_wait = 0.01
	sm._process(0.05)
	var fid := sm.current_clip()
	_check(fid in GltfSoldierModel.STANDBY_FIDGETS, "after the gap a fidget plays (%s)" % fid)
	sap.seek(sap.current_animation_length - 0.1, true)
	sm._process(0.016)
	_check(sm.current_clip() == &"breathing_idle", "and it settles back to breathing at its end")
	_check(sm._standby_wait >= GltfSoldierModel.STANDBY_GAP.x and sm._standby_wait <= GltfSoldierModel.STANDBY_GAP.y, "next gap within 2-6 s")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var repeats := 0
	var last := &""
	for i in 200:
		var n := GltfSoldierModel.next_fidget(last, rng)
		repeats += int(n == last)
		last = n
	_check(repeats == 0, "never the same fidget twice in a row")
	sm._standby_wait = 0.01
	sm._process(0.05)
	sm.standby_settle()
	_check(sm.current_clip() == &"breathing_idle", "standby_settle cuts a fidget short")
	sm.set_standby(GltfSoldierModel.Standby.ARMED)
	_check(sm.current_clip() == &"rifle_idle" and sm._rifle.visible and sm._rig_mod.active, "armed standby: rifle_idle with the rifle")
	sm._standby_wait = 0.0
	sm._process(1.0)
	_check(sm.current_clip() == &"rifle_idle", "armed standby does not fidget")
	sm.stroll(1.8)
	sm._process(30.0)
	_check(sm.current_clip() == GltfSoldierModel.WALK_UNARMED and not sm._rifle.visible, "stroll: the empty-handed walk, no fidget over it")
	sm.set_standby(GltfSoldierModel.Standby.UNARMED)
	_check(sm.current_clip() == &"breathing_idle", "standby settles a stroll")
	# celebrations (pregame star, postgame MVP)
	for c: StringName in GltfSoldierModel.CHEERS:
		_check(sap.has_animation(c) and sap.get_animation(c).loop_mode == Animation.LOOP_NONE, "cheer %s plays once" % c)
	sm.set_standby(GltfSoldierModel.Standby.CHEER)
	var ch := sm.current_clip()
	_check(ch in GltfSoldierModel.CHEERS and not sm._rifle.visible, "cheer standby: a celebration, empty hands (%s)" % ch)
	var chained := 0
	for i in 6:
		var before := sm.current_clip()
		sap.seek(sap.current_animation_length - 0.05, true)
		sm._process(0.016)
		chained += int(sm.current_clip() in GltfSoldierModel.CHEERS and (sm.current_clip() != before or before == &"cheer_clap"))
	_check(chained == 6, "cheer standby chains one celebration after another")
	var crep := 0
	var clast := &""
	for i in 200:
		var n2 := GltfSoldierModel.next_cheer(clast, rng)
		crep += int(n2 == clast)
		clast = n2
	_check(crep == 0, "never the same cheer twice in a row (a clap repeats on its own)")
	sm.set_standby(GltfSoldierModel.Standby.UNARMED)
	sm.flourish(&"cheer_fist_pump")
	_check(sm.current_clip() == &"cheer_fist_pump", "flourish plays a celebration over the unarmed standby")
	sap.seek(sap.current_animation_length - 0.1, true)
	sm._process(0.016)
	_check(sm.current_clip() == &"breathing_idle", "and he settles back to breathing after it")
	sm.set_state(SoldierModel.WALK, false, 1.5, 0.2)
	_check(sm.standby() == GltfSoldierModel.Standby.OFF and sm.current_clip() != &"rifle_idle", "set_state takes him out of standby")
	sm.queue_free()

	# --- an actor driving it
	var a := SoldierActor.new()
	root.add_child(a)
	a.set_model(GltfSoldierModel.new())
	a.set_outfit(Color.BLUE, Color.YELLOW)
	for i in 30:
		await process_frame
	_check(a.model is GltfSoldierModel and a.model.get_muzzle() != null, "SoldierActor runs with the glTF model")
	a.notify_headshot()
	for i in 3:
		await process_frame
	_check(a.model.current_clip() == &"hit_headshot", "a non-lethal headshot plays hit_headshot (%s)" % a.model.current_clip())
	await create_timer(0.6).timeout
	await process_frame
	_check(a.model.current_clip() != &"hit_headshot", "and recovers after the hit (%s)" % a.model.current_clip())
	var rl: float = a.model.animation_player().get_animation(&"reload").length
	a._sync_reload({"reload_ticks": 4, "reload_secs": 2.0})
	_check(is_equal_approx(a.model._rate(&"reload"), rl / 2.0), "the reload clip lasts his reload (2 s: rate %.2f)" % a.model._rate(&"reload"))
	a._sync_reload({})
	a._sync_reload({"reload_ticks": 10})
	_check(is_equal_approx(a.model._rate(&"reload"), rl / (10 * MatchEngine.TICK_SECONDS)), "without reload_secs: the engine's ticks")
	a._sync_reload({})
	var hit_rate: float = a.model._rate(&"hit_headshot")
	a.set_action_ratings(Stats.make_uniform(99))
	_check(a.model._rate(&"hit_headshot") > hit_rate and float(a.model.get_meta(&"quickness")) > 1.0,
		"a tough man's hit clip is shorter, an agile man crouches quicker")
	a.standby = GltfSoldierModel.Standby.ARMED
	for i in 3:
		await process_frame
	_check(a.model.current_clip() == &"rifle_idle", "an actor on standby holds rifle_idle while idle (%s)" % a.model.current_clip())
	a.standby = GltfSoldierModel.Standby.OFF
	for i in 3:
		await process_frame
	_check(a.model.current_clip() != &"rifle_idle", "and is back on the match clips when it ends (%s)" % a.model.current_clip())
	a.queue_free()
	await process_frame

	# --- the menu stage (player card): base body in his look, unarmed standby
	var stage := SoldierStage.make(Soldier.new(), null, Vector2(200, 300))
	root.add_child(stage)
	await process_frame
	_check(stage.model.standby() == GltfSoldierModel.Standby.UNARMED and stage.model.current_clip() == &"breathing_idle"
		and not stage.model._rifle.visible, "SoldierStage: he stands breathing, empty-handed")
	_check(stage.model._skel.find_children("*", "MeshInstance3D", false, false).size() > 1, "SoldierStage: he wears his 3D look")
	stage.queue_free()
	await process_frame

	# --- a fitted garment on the base body
	var shirt: ArrayMesh = PartCatalog.get_part(&"shirt_combat").mesh
	var hide: PackedInt32Array = shirt.get_meta("hide_body", PackedInt32Array())
	_check(hide.size() > 0, "shirt hides the body under it (%d tris)" % hide.size())
	GltfSoldierModel.base_body = true
	var naked := GltfSoldierModel.new()
	root.add_child(naked)
	var nbody: MeshInstance3D = naked._skel.find_children("*", "MeshInstance3D", false, false)[0]
	var nbind: int = nbody.skin.get_bind_count()
	var ntris: int = nbody.mesh.surface_get_array_index_len(0) / 3
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat"])
	var dressed := GltfSoldierModel.new()
	root.add_child(dressed)
	var dskel: Skeleton3D = dressed._skel
	var shirt_mi := dskel.get_node_or_null("shirt_combat") as MeshInstance3D
	_check(shirt_mi != null and shirt_mi.skin != null, "the shirt is skinned to the body's skeleton")
	var sbones: PackedInt32Array = shirt.surface_get_arrays(0)[Mesh.ARRAY_BONES]
	var maxb := 0
	for b in sbones:
		maxb = maxi(maxb, b)
	_check(maxb < nbind, "shirt bone indices lie within the body skin (max %d of %d)" % [maxb, nbind])
	var sw: PackedFloat32Array = shirt.surface_get_arrays(0)[Mesh.ARRAY_WEIGHTS]
	var on_leg := 0
	for k in sbones.size():
		var bn := nbody.skin.get_bind_name(sbones[k])
		if bn == "":
			bn = naked._skel.get_bone_name(nbody.skin.get_bind_bone(sbones[k]))
		if sw[k] > 0.0 and (bn.contains("UpLeg") or bn.ends_with("Leg")):
			on_leg += 1
	_check(on_leg == 0, "the shirt hangs from the hips, not the thighs (%d leg weights)" % on_leg)
	var dbody: MeshInstance3D = dskel.find_children("*", "MeshInstance3D", false, false)[0]
	var dtris: int = dbody.mesh.surface_get_array_index_len(0) / 3
	_check(dtris == ntris - hide.size(), "the covered body triangles are dropped (%d -> %d)" % [ntris, dtris])

	# --- fitted trousers: each leg follows its own leg; shirt + pants drop the union of what they cover
	var pants: ArrayMesh = PartCatalog.get_part(&"pants_multicam").mesh
	var phide: PackedInt32Array = pants.get_meta("hide_body", PackedInt32Array())
	var leg_u: PackedFloat32Array = pants.get_meta("leg_u", PackedFloat32Array())
	var pa := pants.surface_get_arrays(0)
	var pv: PackedVector3Array = pa[Mesh.ARRAY_VERTEX]
	var pb: PackedInt32Array = pa[Mesh.ARRAY_BONES]
	var pw: PackedFloat32Array = pa[Mesh.ARRAY_WEIGHTS]
	_check(leg_u.size() == pv.size(), "pants carry a leg_u per vertex")
	var wrong_leg := 0
	var on_arm := 0
	var leg_verts := 0
	for i in pv.size():
		if leg_u[i] >= 0.0:
			leg_verts += 1
		for k in 4:
			if pw[i * 4 + k] <= 0.0:
				continue
			var bn := nbody.skin.get_bind_name(pb[i * 4 + k])
			if bn == "":
				bn = naked._skel.get_bone_name(nbody.skin.get_bind_bone(pb[i * 4 + k]))
			if bn.contains("Arm") or bn.contains("Hand") or bn.contains("Shoulder"):
				on_arm += 1
			# (the body itself bleeds a little of the far thigh into the inner crotch)
			if leg_u[i] > 0.1 and pw[i * 4 + k] > 0.1 and (bn.contains("Leg") or bn.contains("Foot") or bn.contains("Toe")):
				# the body's left side is +x
				if bn.contains("Left") != (pv[i].x > 0.0):
					wrong_leg += 1
	_check(leg_verts > pv.size() / 2, "most of the pants are leg tubes (%d of %d)" % [leg_verts, pv.size()])
	_check(on_arm == 0, "pants take no arm weights (%d)" % on_arm)
	_check(wrong_leg == 0, "each trouser leg follows its own leg (%d crossed weights)" % wrong_leg)
	var both := {}
	for t in hide:
		both[t] = true
	for t in phide:
		both[t] = true
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat", "pants_multicam"])
	var suited := GltfSoldierModel.new()
	root.add_child(suited)
	var pants_mi := suited._skel.get_node_or_null("pants_multicam") as MeshInstance3D
	_check(pants_mi != null and pants_mi.skin != null, "the pants are skinned to the body's skeleton")
	var sbody: MeshInstance3D = suited._skel.find_children("*", "MeshInstance3D", false, false)[0]
	var stris: int = sbody.mesh.surface_get_array_index_len(0) / 3
	_check(stris == ntris - both.size(), "shirt + pants drop the union of their covered triangles (%d -> %d)" % [
			ntris, stris])
	suited.queue_free()

	# --- fitted boots: one per foot, each rides its own leg/foot/toe, and the bare feet under them are dropped
	var boots: ArrayMesh = PartCatalog.get_part(&"boots_coyote").mesh
	var bhide: PackedInt32Array = boots.get_meta("hide_body", PackedInt32Array())
	_check(bhide.size() > 0, "boots hide the feet under them (%d tris)" % bhide.size())
	var ba := boots.surface_get_arrays(0)
	var bv: PackedVector3Array = ba[Mesh.ARRAY_VERTEX]
	var bb: PackedInt32Array = ba[Mesh.ARRAY_BONES]
	var bw: PackedFloat32Array = ba[Mesh.ARRAY_WEIGHTS]
	var sides := Vector2i.ZERO
	var off_leg := 0
	var crossed := 0
	for i in bv.size():
		if bv[i].x > 0.0:
			sides.x += 1
		else:
			sides.y += 1
		for k in 4:
			if bw[i * 4 + k] <= 0.01:
				continue
			var bn := nbody.skin.get_bind_name(bb[i * 4 + k])
			if bn == "":
				bn = naked._skel.get_bone_name(nbody.skin.get_bind_bone(bb[i * 4 + k]))
			if not (bn.ends_with("Leg") or bn.contains("Foot") or bn.contains("Toe")):
				off_leg += 1
			elif bn.contains("Left") != (bv[i].x > 0.0):
				crossed += 1
	_check(sides.x > bv.size() / 3 and sides.y > bv.size() / 3, "a boot on each foot (%d left, %d right)" % [sides.x, sides.y])
	_check(off_leg == 0, "boots ride only the leg, foot and toe bones (%d other weights)" % off_leg)
	_check(crossed == 0, "each boot follows its own foot (%d crossed weights)" % crossed)
	var bbox := boots.get_aabb()
	_check(bbox.size.y > 0.2 and bbox.size.y < 0.4 and bbox.position.y < nbody.mesh.get_aabb().position.y + 0.02,
			"boots sit on the ground, shin-high (%s)" % bbox)
	for t in bhide:
		both[t] = true
	# Tucked in, the trousers sit inside the shins' skin, so the boots also hide the skin up to just above the blousing.
	var bth: Dictionary = boots.get_meta("tuck_hide", {})
	_check((bth.get("pants_multicam", PackedInt32Array()) as PackedInt32Array).size() > bhide.size(),
			"boots hide more of the legs when the trousers are tucked in")
	for t in bth.get("pants_multicam", PackedInt32Array()):
		both[t] = true
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat", "pants_multicam", "boots_coyote"])
	var shod := GltfSoldierModel.new()
	root.add_child(shod)
	var boots_mi := shod._skel.get_node_or_null("boots_coyote") as MeshInstance3D
	_check(boots_mi != null and boots_mi.skin != null, "the boots are skinned to the body's skeleton")
	var fbody: MeshInstance3D = shod._skel.find_children("*", "MeshInstance3D", false, false)[0]
	_check(fbody.mesh.surface_get_array_index_len(0) / 3 == ntris - both.size(), "shirt + pants + boots drop the union of their covered triangles")
	# Nothing of the bare feet is left to poke through the rigid boots.
	var fa := fbody.mesh.surface_get_arrays(0)
	var fv: PackedVector3Array = fa[Mesh.ARRAY_VERTEX]
	var low := 0
	for i in fa[Mesh.ARRAY_INDEX]:
		if fv[i].y < bbox.end.y - 0.05:
			low += 1
	_check(low == 0, "no body left inside the boots (%d indices below the shaft tops)" % low)
	# The trousers blouse over the (rigid) boots: only the lower legs move, a little, and only when both are worn.
	var pants_res: ArrayMesh = PartCatalog.get_part(&"pants_multicam").mesh
	var tucked_mi := shod._skel.get_node_or_null("pants_multicam") as MeshInstance3D
	_check(tucked_mi != null and tucked_mi.mesh != pants_res, "with boots on, the trousers use their tucked shape")
	if tucked_mi != null:
		var pv0: PackedVector3Array = pants_res.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var pv1: PackedVector3Array = tucked_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var moved := 0
		var bad := 0
		for i in mini(pv0.size(), pv1.size()):
			if pv0[i].distance_to(pv1[i]) > 1e-5:
				moved += 1
				if pv0[i].y > bbox.end.y + 0.15 or pv0[i].distance_to(pv1[i]) > 0.1:
					bad += 1
		_check(pv0.size() == pv1.size() and moved > 0 and bad == 0,
				"the tuck moves only the lower legs, a little (%d moved, %d off)" % [moved, bad])
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["pants_multicam"])
	var bare_pants := GltfSoldierModel.new()
	root.add_child(bare_pants)
	var p_only := bare_pants._skel.get_node_or_null("pants_multicam") as MeshInstance3D
	_check(p_only != null and p_only.mesh == pants_res, "without boots the trousers keep their fitted shape")
	bare_pants.queue_free()
	shod.queue_free()

	# --- fitted helmet: rigid on the Head bone, seated on the skull over the brow, strap cut, scalp (not face) dropped
	var helmet: ArrayMesh = PartCatalog.get_part(&"helmet_fast").mesh
	var ha := helmet.surface_get_arrays(0)
	var hv: PackedVector3Array = ha[Mesh.ARRAY_VERTEX]
	var hb: PackedInt32Array = ha[Mesh.ARRAY_BONES]
	var hw: PackedFloat32Array = ha[Mesh.ARRAY_WEIGHTS]
	var off_head := 0
	for i in hv.size():
		for k in 4:
			if hw[i * 4 + k] > 0.01:
				var bn := nbody.skin.get_bind_name(hb[i * 4 + k])
				if bn == "":
					bn = naked._skel.get_bone_name(nbody.skin.get_bind_bone(hb[i * 4 + k]))
				if not bn.ends_with("Head"):
					off_head += 1
	_check(off_head == 0, "the helmet rides only the Head bone (%d other weights)" % off_head)
	var na := nbody.mesh.surface_get_arrays(0)
	var nv: PackedVector3Array = na[Mesh.ARRAY_VERTEX]
	var ni: PackedInt32Array = na[Mesh.ARRAY_INDEX]
	var head_top := -INF
	for p in nv:
		head_top = maxf(head_top, p.y)
	var hbox := helmet.get_aabb()
	_check(hbox.end.y > head_top and hbox.end.y < head_top + 0.06, "the helmet covers the top of the head, seated (%s, head top %.3f)" % [hbox, head_top])
	_check(hbox.position.y > 0.68, "no chin strap hangs below the jaw (lowest %.3f)" % hbox.position.y)
	_check(hbox.size.x > 0.22 and hbox.size.x < 0.32, "helmet-sized: %.2f m wide" % hbox.size.x)
	var front_rim := INF
	for p in hv:
		if p.z > 0.06 and absf(p.x) < 0.04:
			front_rim = minf(front_rim, p.y)
	_check(front_rim > 0.80 and front_rim < 0.86, "the front rim sits over the brow, above the eyes (%.3f)" % front_rim)
	var hhide: PackedInt32Array = helmet.get_meta("hide_body", PackedInt32Array())
	var face := 0
	for t in hhide:
		for k in 3:
			if nv[ni[t * 3 + k]].y < 0.79 and nv[ni[t * 3 + k]].z > 0.06:
				face += 1
	_check(hhide.size() > 100 and face == 0, "the helmet drops the scalp under it, not the face (%d tris, %d low)" % [hhide.size(), face])
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat", "pants_multicam", "boots_coyote", "helmet_fast"])
	var helmeted := GltfSoldierModel.new()
	root.add_child(helmeted)
	var helmet_mi := helmeted._skel.get_node_or_null("helmet_fast") as MeshInstance3D
	_check(helmet_mi != null and helmet_mi.skin != null, "the helmet is skinned to the body's skeleton")
	helmeted.queue_free()

	# --- the parts framework
	var cat := PartCatalog.all()
	_check(cat.size() >= 4 and PartCatalog.get_part(&"shirt_combat") != null and PartCatalog.get_part(&"helmet_fast") != null,
			"the catalog finds the fitted parts (%d)" % cat.size())
	_check(PartCatalog.for_slot(&"sleeve_L").has(PartCatalog.get_part(&"shirt_combat")), "the shirt fills the sleeves too")
	var hcov := PartCatalog.get_part(&"helmet_fast").covers
	_check("head" in hcov and not "face" in hcov, "the helmet covers the head, not the face (%s)" % hcov)
	var sleeve := SoldierPart.new()
	sleeve.id = &"t_sleeve"
	sleeve.slots = PackedStringArray(["sleeve_L"])
	sleeve.mesh = PartCatalog.get_part(&"shirt_combat").mesh
	var lo := SoldierLoadout.of(["shirt_combat", "pants_multicam"])
	lo.equip(sleeve)
	_check(lo.part_in(&"torso") == &"shirt_combat_torso" and lo.part_in(&"sleeve_R") == &"shirt_combat_sleeve_long_R"
			and lo.part_in(&"sleeve_L") == &"t_sleeve" and lo.part_in(&"legs") == &"pants_multicam",
			"a sleeve on its own swaps the whole shirt for its torso and other sleeve")
	# --- the shirt split into torso + sleeves (tools/split_top.gd)
	var whole := PartCatalog.get_part(&"shirt_combat")
	var piece := func(id: String) -> SoldierPart: return PartCatalog.get_part(StringName("shirt_combat_" + id))
	var hide_of := func(p: SoldierPart) -> PackedInt32Array: return p.mesh.get_meta("hide_body", PackedInt32Array())
	var whole_hide: PackedInt32Array = hide_of.call(whole).duplicate()
	whole_hide.sort()
	var parts_hide := PackedInt32Array()
	var parts_tris := 0
	for id in ["torso", "sleeve_long_L", "sleeve_long_R"]:
		parts_hide.append_array(hide_of.call(piece.call(id)))
		parts_tris += (piece.call(id) as SoldierPart).tri_count
	parts_hide.sort()
	# The armhole clip splits the triangles it cuts, so the pieces may add a few.
	_check(parts_tris >= whole.tri_count and parts_tris <= whole.tri_count * 1.05 and parts_hide == whole_hide,
			"torso + both long sleeves are the whole shirt (%d / %d tris, %d / %d hidden)" % [parts_tris, whole.tri_count,
			parts_hide.size(), whole_hide.size()])
	var split_root := (load("res://assets/characters/soldier/soldier_base_body.scn") as PackedScene).instantiate()
	var split_skel: Skeleton3D = split_root.find_children("*", "Skeleton3D", true, false)[0]
	for sfx in ["L", "R"]:
		var side := 1 if sfx == "L" else -1
		var lng: SoldierPart = piece.call("sleeve_long_" + sfx)
		var rol: SoldierPart = piece.call("sleeve_rolled_" + sfx)
		var sho: SoldierPart = piece.call("sleeve_short_" + sfx)
		var lset := {}
		for t in hide_of.call(lng):
			lset[t] = true
		var subset := true
		for p in [rol, sho]:
			for t in hide_of.call(p):
				subset = subset and lset.has(t)
		_check(subset and (hide_of.call(sho) as PackedInt32Array).size() < (hide_of.call(rol) as PackedInt32Array).size()
				and (hide_of.call(rol) as PackedInt32Array).size() < (hide_of.call(lng) as PackedInt32Array).size(),
				"%s: short < rolled < long sleeve in hidden skin, each within the long's" % sfx)
		_check(("forearm_" + sfx) in lng.covers and not ("forearm_" + sfx) in rol.covers,
				"%s: the long sleeve covers the forearm, the rolled one leaves it bare" % sfx)
		for cut in [["rolled", rol, "mid_forearm"], ["short", sho, "mid_bicep"]]:
			var su: PackedFloat32Array = (cut[1] as SoldierPart).mesh.get_meta("sleeve_u")
			var u_end := -1.0
			for u in su:
				u_end = maxf(u_end, u)
			var want := SeamRings.arm_u(split_skel, side, cut[2])
			_check(absf(u_end - want) < 0.002, "%s: the %s sleeve ends on its seam ring (u %.3f, ring %.3f)" % [sfx, cut[0], u_end, want])
		_check(lng.hides_slots.has("wrist_" + sfx) and rol.hides_slots.is_empty() and sho.hides_slots.is_empty(),
				"%s: only the long sleeve hides the wrist slot" % sfx)
	split_root.free()
	var mixed := SoldierLoadout.of(["shirt_combat", "pants_multicam"])
	mixed.equip("shirt_combat_sleeve_rolled_L")
	_check(mixed.part_ids() == [&"pants_multicam", &"shirt_combat_sleeve_long_R", &"shirt_combat_sleeve_rolled_L",
			&"shirt_combat_torso"], "rolling one sleeve keeps the rest of the shirt (%s)" % [mixed.part_ids()])
	mixed.equip("shirt_combat")
	_check(mixed.part_ids() == [&"pants_multicam", &"shirt_combat"], "the whole shirt replaces its pieces")
	mixed.clear_slot(&"sleeve_L")
	mixed.clear_slot(&"sleeve_R")
	_check(mixed.part_ids() == [&"pants_multicam", &"shirt_combat_torso"],
			"clearing both sleeves of a whole shirt leaves its torso (%s)" % [mixed.part_ids()])
	var arm_root := (load("res://assets/characters/soldier/soldier_base_body.scn") as PackedScene).instantiate()
	var arm_skel: Skeleton3D = arm_root.find_children("*", "Skeleton3D", true, false)[0]
	var arm_body: MeshInstance3D = arm_skel.find_children("*", "MeshInstance3D", false, false)[0]
	var arm_bind := {}
	for b in arm_body.skin.get_bind_count():
		var bn := arm_body.skin.get_bind_name(b)
		if bn == "":
			bn = arm_skel.get_bone_name(arm_body.skin.get_bind_bone(b))
		if (bn.contains("Arm") or bn.contains("Hand")) and not bn.contains("Shoulder"):
			arm_bind[b] = true
	var arm_arrays := arm_body.mesh.surface_get_arrays(0)
	var arm_bones: PackedInt32Array = arm_arrays[Mesh.ARRAY_BONES]
	var arm_wts: PackedFloat32Array = arm_arrays[Mesh.ARRAY_WEIGHTS]
	var arm_idx: PackedInt32Array = arm_arrays[Mesh.ARRAY_INDEX]
	var arm_nb := arm_bones.size() / (arm_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var arm_past := 0
	for t in hide_of.call(piece.call("torso")):
		for j in 3:
			var v := arm_idx[t * 3 + j]
			var w := 0.0
			for k in arm_nb:
				w += arm_wts[v * arm_nb + k] if arm_bind.has(arm_bones[v * arm_nb + k]) else 0.0
			if w >= 0.15:  # split_top.gd ARMHOLE
				arm_past += 1
				break
	arm_root.free()
	_check(arm_past == 0, "a sleeveless torso hides no skin past the armhole (%d triangles would show holes)" % arm_past)
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat_torso", "shirt_combat_sleeve_rolled_L",
			"shirt_combat_sleeve_short_R"])
	var split_m := GltfSoldierModel.new()
	root.add_child(split_m)
	var split_body: MeshInstance3D = split_m._skel.find_children("*", "MeshInstance3D", false, false)[0]
	var split_hidden := {}
	for id in ["torso", "sleeve_rolled_L", "sleeve_short_R"]:
		_check(split_m._skel.get_node_or_null("shirt_combat_" + id) != null, "the mixed-sleeve soldier wears %s" % id)
		for t in hide_of.call(piece.call(id)):
			split_hidden[t] = true
	_check(split_body.mesh.surface_get_array_index_len(0) / 3 == ntris - split_hidden.size(),
			"the mixed-sleeve soldier hides exactly its pieces' skin")
	split_m.queue_free()
	GltfSoldierModel.default_loadout = null
	var rt := SoldierLoadout.from_dict(SoldierLoadout.of(["shirt_combat", "boots_coyote"]).to_dict())
	_check(rt.part_ids() == [&"boots_coyote", &"shirt_combat"] and rt.part_in(&"sleeve_R") == &"shirt_combat",
			"a loadout survives to_dict / from_dict")
	var band := SoldierPart.new()
	band.id = &"t_band"
	band.slots = PackedStringArray(["wrist_L"])
	band.mesh = sleeve.mesh
	var long := SoldierPart.new()
	long.id = &"t_long"
	long.slots = PackedStringArray(["sleeve_L"])
	long.hides_slots = PackedStringArray(["wrist_L"])
	long.mesh = sleeve.mesh
	var plate := SoldierPart.new()
	plate.id = &"t_plate"
	plate.slots = PackedStringArray(["wrist_R"])
	plate.layer = SoldierPart.Layer.ARMOUR
	plate.mesh = sleeve.mesh
	var long_r := SoldierPart.new()
	long_r.id = &"t_long_r"
	long_r.slots = PackedStringArray(["sleeve_R"])
	long_r.hides_slots = PackedStringArray(["wrist_R"])
	long_r.mesh = sleeve.mesh
	var mount := SoldierPart.new()
	mount.id = &"t_mount"
	mount.slots = PackedStringArray(["ears"])
	mount.requires = {"headgear": "mount"}
	mount.mesh = sleeve.mesh
	var bare := SoldierPart.new()
	bare.id = &"t_bare"
	bare.slots = PackedStringArray(["hair"])
	bare.requires = {"headgear": ""}
	bare.mesh = sleeve.mesh
	for tp in [band, long, plate, long_r, mount, bare]:
		PartCatalog._parts[tp.id] = tp
	var ids_of := func(l: SoldierLoadout) -> Array:
		return OutfitAssembler.resolve(l).map(func(p): return String(p.id))
	var drawn: Array = ids_of.call(SoldierLoadout.of(["t_band", "t_long", "t_plate", "t_long_r"]))
	_check(drawn == ["t_long", "t_long_r", "t_plate"], "a long sleeve hides the wristband, not the armour plate (%s)" % [drawn])
	drawn = ids_of.call(SoldierLoadout.of(["t_mount", "t_bare"]))
	_check(drawn == ["t_bare"], "requires: a mount needs headgear tagged mount; bare hair needs no headgear (%s)" % [drawn])
	PartCatalog.get_part(&"helmet_fast").tags.append("mount")
	drawn = ids_of.call(SoldierLoadout.of(["t_mount", "t_bare", "helmet_fast"]))
	_check(drawn == ["helmet_fast", "t_mount"], "with a mount helmet on, the mount shows and bare hair doesn't (%s)" % [drawn])
	var mtags := PartCatalog.get_part(&"helmet_fast").tags
	mtags.remove_at(mtags.find("mount"))
	PartCatalog.get_part(&"helmet_fast").tags = mtags
	for tp in [band, long, plate, long_r, mount, bare]:
		PartCatalog._parts.erase(tp.id)
	# Two soldiers in the same loadout share one covered body; swapping a loadout at runtime redresses.
	GltfSoldierModel.default_loadout = SoldierLoadout.of(["shirt_combat", "pants_multicam"])
	var twin_a := GltfSoldierModel.new()
	var twin_b := GltfSoldierModel.new()
	root.add_child(twin_a)
	root.add_child(twin_b)
	var body_a: MeshInstance3D = twin_a._skel.find_children("*", "MeshInstance3D", false, false)[0]
	var body_b: MeshInstance3D = twin_b._skel.find_children("*", "MeshInstance3D", false, false)[0]
	_check(body_a.mesh == body_b.mesh, "soldiers in the same loadout share one covered body")
	twin_b.loadout.equip("boots_coyote")
	twin_b.set_loadout(twin_b.loadout)
	await process_frame
	_check(twin_a.loadout.part_in(&"feet") == &"", "each soldier gets its own copy of the default loadout")
	_check(twin_b._skel.get_node_or_null("boots_coyote") != null and body_b.mesh != body_a.mesh,
			"set_loadout redresses at runtime")
	# Team kit on worn parts: shared per-part materials, colours per soldier, masked; vest, helmet and boots stay baked.
	twin_a.set_outfit(Color.RED, Color.WHITE, Color(0.2, 0.2, 0.25))
	twin_b.set_outfit(Color.BLUE, Color.WHITE)
	var shirt_a: MeshInstance3D = twin_a._skel.get_node("shirt_combat")
	var shirt_b: MeshInstance3D = twin_b._skel.get_node("shirt_combat")
	var ca: Color = shirt_a.get_instance_shader_parameter(&"tint_col")
	var cb: Color = shirt_b.get_instance_shader_parameter(&"tint_col")
	_check(shirt_a.material_override is ShaderMaterial and shirt_a.material_override == shirt_b.material_override
			and is_equal_approx(ca.h, 0.0) and is_equal_approx(cb.h, Color.BLUE.h) and shirt_a.get_instance_shader_parameter(&"tint_on") == 1.0,
			"each soldier's shirt takes his main colour on a shared material")
	var shirt_mat := shirt_a.material_override as ShaderMaterial
	var pants_mat := twin_a._skel.get_node("pants_multicam").material_override as ShaderMaterial
	_check(shirt_mat.get_shader_parameter("mask_tex") is Texture2D and pants_mat != null
			and pants_mat.get_shader_parameter("mask_tex") is Texture2D, "shirt and trousers tint through their masks")
	_check((twin_a._skel.get_node("pants_multicam").get_instance_shader_parameter(&"tint_col") as Color).is_equal_approx(
			ca), "the trousers' camo specks take the main colour")
	var baked := true
	for id in [&"boots_coyote", &"helmet_mich", &"vest_plate_carrier_split"]:
		var n := twin_b._skel.get_node_or_null(NodePath(String(id)))
		baked = baked and (n == null or (n as MeshInstance3D).material_override is StandardMaterial3D)
	_check(baked, "vest, helmet and boots stay as baked")
	var lum := shirt_mat.get_shader_parameter("mean_lum") as float
	_check(lum > 0.01 and lum < 0.6, "the shirt's masked mean luminance is measured (%.3f)" % lum)
	_check(PartCatalog.get_part(&"helmet_mich").tint_role() == "none" and PartCatalog.get_part(&"glove_shell_L").tint_role() == "none"
			and PartCatalog.get_part(&"shirt_combat_sleeve_rolled_L").tint_role() == "main", "tint roles by slot")
	var od_guard := PartCatalog.get_part(&"forearm_guard_od_L")
	_check(od_guard.tint_role() == "base" and OutfitAssembler.tint_mask(od_guard) != null,
			"the forearm guards' OD plates tint through a mask")
	twin_b.set_loadout(twin_b.loadout)
	_check((twin_b._skel.get_node("shirt_combat").get_instance_shader_parameter(&"tint_col") as Color).is_equal_approx(cb),
			"redressing keeps the kit colours")
	twin_b.set_loadout(SoldierLoadout.new())
	await process_frame
	_check(twin_b._skel.get_node_or_null("shirt_combat") == null and body_b.mesh.surface_get_array_index_len(0) / 3 == ntris,
			"an empty loadout leaves the bare body")
	twin_a.queue_free()
	twin_b.queue_free()
	GltfSoldierModel.default_loadout = null
	GltfSoldierModel.base_body = false
	naked.queue_free()
	dressed.queue_free()
	await process_frame

	print("glTF soldier: %s" % ("PASS" if _fail == 0 else "FAIL (%d)" % _fail))
	quit(1 if _fail > 0 else 0)
