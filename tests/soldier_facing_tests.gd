extends SceneTree
## SoldierActor facing: a running actor's forward (-Z of the actor, where the model's visor and rifle point) must match
## its velocity direction, and a firing actor must face its target, for all four ground directions.
## Run: godot --headless --path . --script res://tests/soldier_facing_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var dirs := {"+x": Vector2(1, 0), "-x": Vector2(-1, 0), "+z": Vector2(0, 1), "-z": Vector2(0, -1), "diag": Vector2(1, 1).normalized()}
	for name in dirs:
		var d: Vector2 = dirs[name]
		var a := _v2_actor()
		root.add_child(a)
		a.snap_to(Vector2.ZERO)
		for tick in 6:  # keep running for a few engine ticks
			a.push_snapshot({"pos": d * 3.0 * (tick + 1), "prev_pos": d * 3.0 * tick, "posture": &"bounding"})
			_frames(a, 30)
		var fwd := _forward(a)
		_check(fwd.dot(d) > 0.95, "running %s: forward %s vs velocity %s (state %s)" % [name, fwd, d, a.state])
		# visor and muzzle sit in front of the body along that forward
		var muzzle := a.model.get_muzzle().global_position - a.global_position
		_check(Vector2(muzzle.x, muzzle.z).normalized().dot(d) > 0.9, "running %s: muzzle is in front (%s)" % [name, muzzle])
		a.queue_free()
		# standing and firing at a target
		var b := _v2_actor()
		root.add_child(b)
		b.snap_to(Vector2.ZERO)
		b.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "firing": true, "target_pos": d * 20.0, "posture": &"point"})
		_frames(b, 60)
		_check(_forward(b).dot(d) > 0.95, "firing toward %s: forward %s" % [name, _forward(b)])
		b.queue_free()
	# Slow runner at a high frame rate (1 m per 0.5 s tick, 240 fps): per-frame steps are only 4 mm.
	for name in dirs:
		var d2: Vector2 = dirs[name]
		var c := _v2_actor()
		root.add_child(c)
		c.snap_to(Vector2.ZERO)
		for tick in 4:
			c.push_snapshot({"pos": d2 * 1.0 * (tick + 1), "prev_pos": d2 * 1.0 * tick, "posture": &"bounding"})
			_frames(c, 120, 1.0 / 240.0)
		_check(_forward(c).dot(d2) > 0.95, "slow run at 240 fps %s: forward %s" % [name, _forward(c)])
		c.queue_free()
	_pose_checks()
	_aim_checks()
	print("Soldier facing: %s" % ("PASS" if _fail == 0 else "FAIL"))
	quit(1 if _fail > 0 else 0)


## Steps the actor by hand at 60 fps (headless frames have no useful delta).
func _frames(a: SoldierActor, n: int, dt := 1.0 / 60.0) -> void:
	for i in n:
		a._process(dt)


func _forward(a: Node3D) -> Vector2:
	var f := -a.global_transform.basis.z
	return Vector2(f.x, f.z).normalized()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


## Pose against the model's front (-Z): hands in front of the shoulders and near the rifle when carrying / aiming,
## overhead when celebrating, and the lean tips the head forward.
func _pose_checks() -> void:
	for kind in ["placeholder", "v2"]:
		_pose_checks_for(kind)


func _pose_checks_for(kind: String) -> void:
	for st in [SoldierModel.IDLE, SoldierModel.RUN, SoldierModel.AIM, SoldierModel.CROUCH, SoldierModel.PEEK, SoldierModel.RELOAD, SoldierModel.CELEBRATE, SoldierModel.HIT, SoldierModel.DEATH]:
		var m: PlaceholderSoldierModel = PlaceholderSoldierModel.new() if kind == "placeholder" else SoldierV2Model.create(SoldierV2Parts.HERO)
		root.add_child(m)
		var firing: bool = st == SoldierModel.AIM or st == SoldierModel.PEEK
		m.set_state(st, firing, 5.0 if st == SoldierModel.RUN else 0.0, 0.05)
		for i in 90:
			m.advance(1.0 / 60.0)
		var fwd := -m.global_transform.basis.z
		for i in 2:
			var sh: Node3D = m._arms[i]
			var hand: Node3D = sh.get_child(2)
			var rel: Vector3 = hand.global_position - sh.global_position
			var ahead := rel.dot(fwd)
			match st:
				SoldierModel.AIM, SoldierModel.PEEK, SoldierModel.RUN, SoldierModel.IDLE, SoldierModel.CROUCH:
					_check(ahead > 0.15, "%s: hand %d is in front of its shoulder (%.2f m)" % [st, i, ahead])
				SoldierModel.CELEBRATE:
					_check(rel.y > 0.3, "celebrate: hand %d is overhead (%.2f m above shoulder)" % [i, rel.y])
		if st == SoldierModel.AIM or st == SoldierModel.PEEK:
			var grip: Vector3 = m._rifle.global_position + fwd * -0.1
			for i in 2:
				var hd: Vector3 = (m._arms[i].get_child(2) as Node3D).global_position
				_check(hd.distance_to(m._rifle.global_position + fwd * 0.4) < 0.5, "%s: hand %d is near the rifle (%.2f m)" % [st, i, hd.distance_to(m._rifle.global_position + fwd * 0.4)])
			_check((m._muzzle.global_position - m.global_position).dot(fwd) > 0.5, "%s: muzzle is out in front" % st)
		if st == SoldierModel.RUN or st == SoldierModel.AIM:
			var head_off: float = (m._body.get_child(1) as Node3D).global_position.dot(fwd) - m.global_position.dot(fwd)
			_check(head_off > 0.02, "%s: lean puts the head forward of the feet (%.2f m)" % [st, head_off])
		if st == SoldierModel.HIT:
			var head_off2: float = (m._body.get_child(1) as Node3D).global_position.dot(fwd) - m.global_position.dot(fwd)
			_check(head_off2 < 0.0, "hit: flinch leans the head back (%.2f m)" % head_off2)
		if st == SoldierModel.DEATH:
			_check((m._body.get_child(1) as Node3D).global_position.y < 0.5, "death: head is down")
		m.queue_free()


## Engaged soldiers keep the weapon on the enemy whatever way the legs go: toward, away, left, right and the diagonals,
## the rifle's forward vector is within a few degrees of the direction to the target on firing ticks; running away
## fast with nothing to shoot he turns and runs, and the moment he fires again he turns back; retargeting swings
## smoothly (the head first) and not-engaged soldiers still face their travel.
func _aim_checks() -> void:
	var target := Vector2(0, -20)
	var travels := {"toward": Vector2(0, -1), "away": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0),
		"diag back-right": Vector2(1, 1).normalized(), "diag fwd-left": Vector2(-1, -1).normalized()}
	for name in travels:
		var d: Vector2 = travels[name]
		var a := _v2_actor()
		root.add_child(a)
		a.snap_to(Vector2.ZERO)
		var worst := 0.0
		var worst_pitch := 0.0
		var worst_face := 0.0
		var samples := 0
		for tick in 7:
			var from := d * 1.0 * tick
			a.push_snapshot({"pos": from + d, "prev_pos": from, "posture": &"advancing", "firing": true, "target_pos": target,
				"aim_pos": target})
			for f in 30:
				a._process(1.0 / 60.0)
				if tick >= 3 and f % 5 == 4:
					var muzzle: Vector3 = a.model.get_muzzle().global_position
					var want := Vector3(target.x, 1.44, target.y) - muzzle
					var fwd: Vector3 = -(a.model._rifle as Node3D).global_transform.basis.z
					var h := Vector2(fwd.x, fwd.z).angle_to(Vector2(want.x, want.z))
					worst = maxf(worst, absf(rad_to_deg(h)))
					worst_pitch = maxf(worst_pitch, absf(rad_to_deg(asin(clampf(fwd.y, -1, 1)) - asin(clampf(want.normalized().y, -1, 1)))))
					var body := -a.global_transform.basis.z
					var to_t := Vector3(target.x - a.position.x, 0, target.y - a.position.z).normalized()
					worst_face = maxf(worst_face, rad_to_deg(acos(clampf(body.dot(to_t), -1, 1))))
					samples += 1
		_check(worst < 3.0, "moving %s, firing: rifle points at the target within %.1f degrees (limit 3)" % [name, worst])
		_check(worst_pitch < 8.0, "moving %s, firing: rifle elevation is within %.1f degrees of the line to the target" % [name, worst_pitch])
		_check(worst_face < 4.0, "moving %s, firing: the body faces the target (%.1f degrees off)" % [name, worst_face])
		_check(a.state == SoldierModel.RUN or a.state == SoldierModel.WALK, "moving %s with the rifle up jogs or walks, never sprints (%s)" % [name, a.state])
		a.queue_free()
	# engaged but not firing between bursts: he keeps facing the enemy, no flipping back to his travel
	for name in ["toward", "away", "left", "right"]:
		var d2: Vector2 = travels[name]
		var b := _v2_actor()
		root.add_child(b)
		b.snap_to(Vector2.ZERO)
		var flips := 0
		var last := 0.0
		for tick in 6:
			b.push_snapshot({"pos": d2 * 0.9 * (tick + 1), "prev_pos": d2 * 0.9 * tick, "posture": &"advancing", "target_pos": target, "aim_pos": target, "firing": tick == 0})
			for f in 30:
				b._process(1.0 / 60.0)
				if tick >= 2:
					var to_t2 := Vector3(target.x - b.position.x, 0, target.y - b.position.z).normalized()
					var off := rad_to_deg(acos(clampf((-b.global_transform.basis.z).dot(to_t2), -1, 1)))
					last = off
					if off > 8.0:
						flips += 1
		_check(flips == 0, "moving %s between bursts (engaged, not firing): keeps facing the enemy (last %.1f degrees off)" % [name, last])
		b.queue_free()
	# running away fast with nothing to shoot: turns and runs; firing again turns him back round
	var c := _v2_actor()
	root.add_child(c)
	c.snap_to(Vector2.ZERO)
	for tick in 6:
		c.push_snapshot({"pos": Vector2(0, 2.2 * (tick + 1)), "prev_pos": Vector2(0, 2.2 * tick), "posture": &"falling back", "aim_pos": target})
		for f in 30:
			c._process(1.0 / 60.0)
	_check((-c.global_transform.basis.z).z > 0.9, "running away fast with no shot to take: he turns and runs (facing %s)" % (-c.global_transform.basis.z))
	_check(c.state == SoldierModel.SPRINT, "and sprints with the rifle low (%s)" % c.state)
	c.push_snapshot({"pos": Vector2(0, 2.2 * 7), "prev_pos": Vector2(0, 2.2 * 6), "posture": &"falling back", "aim_pos": target, "target_pos": target, "firing": true})
	for f in 25:
		c._process(1.0 / 60.0)
	_check((-c.global_transform.basis.z).z < -0.9, "when he fires he turns round and shoots, backpedalling")
	_check(c.state == SoldierModel.RUN or c.state == SoldierModel.WALK, "backpedalling with the rifle up (%s)" % c.state)
	c.queue_free()
	# not engaged: faces his travel, sprint stays lowered (as before)
	var e := _v2_actor()
	root.add_child(e)
	e.snap_to(Vector2.ZERO)
	for tick in 5:
		e.push_snapshot({"pos": Vector2(2.2 * (tick + 1), 0), "prev_pos": Vector2(2.2 * tick, 0), "posture": &"bounding", "aim_pos": Vector2.INF})
		for f in 30:
			e._process(1.0 / 60.0)
	_check((-e.global_transform.basis.z).x > 0.95 and e.state == SoldierModel.SPRINT, "not engaged: he faces his travel and sprints")
	e.queue_free()
	# retargeting swings smoothly, the head first
	var g := _v2_actor()
	root.add_child(g)
	g.snap_to(Vector2.ZERO)
	g.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"point", "target_pos": Vector2(0, -20), "aim_pos": Vector2(0, -20), "firing": true})
	for f in 60:
		g._process(1.0 / 60.0)
	g.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"point", "target_pos": Vector2(20, 0), "aim_pos": Vector2(20, 0), "firing": true})
	g._process(1.0 / 60.0)
	g._process(1.0 / 60.0)
	g._process(1.0 / 60.0)
	var swing := rad_to_deg(acos(clampf((-g.global_transform.basis.z).dot(Vector3(1, 0, 0)), -1, 1)))
	_check(swing > 45.0, "retarget: no instant snap, still %.0f degrees from the new enemy after 3 frames" % swing)
	_check(absf(g.model._head_yaw) > 0.3, "retarget: the head is already turning (%.2f rad)" % g.model._head_yaw)
	for f in 60:
		g._process(1.0 / 60.0)
	_check((-g.global_transform.basis.z).x > 0.98, "and he is on the new enemy a second later")
	g.queue_free()
	# live fire, the player's rules: a round squares him up to its point and holds the rifle there; none out of a sprint
	var s := SoldierActor.new()   # the glTF soldier: his rig turns the rifle onto aim_point
	root.add_child(s)
	s.snap_to(Vector2.ZERO)
	s.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "posture": &"point", "aim_pos": Vector2(0, -20)})
	_frames(s, 30)
	s.aim_shot(Vector3(20, 1.4, 0))
	_check((-s.global_transform.basis.z).x > 0.99, "live round: he faces where it goes at once")
	_frames(s, 20)
	_check((-s.global_transform.basis.z).x > 0.98 and (s.model as GltfSoldierModel).aim_point.is_equal_approx(Vector3(20, 1.4, 0)),
		"and his body and rifle stay on it (%s)" % (s.model as GltfSoldierModel).aim_point)
	_check(s.can_fire(), "standing, he can fire")
	s.state = SoldierModel.SPRINT
	s._since_sprint = 0.0
	_check(not s.can_fire(), "sprinting, he can't")
	s.state = SoldierModel.RUN
	s._since_sprint = PilotBody.fire_delay(0.5) * 0.5
	_check(not s.can_fire(0.5), "nor within the sprint-to-fire delay")
	s._since_sprint = PilotBody.fire_delay(0.5) + 0.01
	_check(s.can_fire(0.5), "and he can once it has passed")
	s.queue_free()


## An actor on the procedural v2 soldier these checks were written for (its rifle and head are posed in _process; the
## match default, the glTF soldier, is covered by gltf_soldier_tests).
func _v2_actor() -> SoldierActor:
	var a := SoldierActor.new()
	a.set_model(SoldierV2Model.create(SoldierV2Parts.GAME))
	return a
