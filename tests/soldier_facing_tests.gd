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
		var a := SoldierActor.new()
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
		var b := SoldierActor.new()
		root.add_child(b)
		b.snap_to(Vector2.ZERO)
		b.push_snapshot({"pos": Vector2.ZERO, "prev_pos": Vector2.ZERO, "firing": true, "target_pos": d * 20.0, "posture": &"point"})
		_frames(b, 60)
		_check(_forward(b).dot(d) > 0.95, "firing toward %s: forward %s" % [name, _forward(b)])
		b.queue_free()
	# Slow runner at a high frame rate (1 m per 0.5 s tick, 240 fps): per-frame steps are only 4 mm.
	for name in dirs:
		var d2: Vector2 = dirs[name]
		var c := SoldierActor.new()
		root.add_child(c)
		c.snap_to(Vector2.ZERO)
		for tick in 4:
			c.push_snapshot({"pos": d2 * 1.0 * (tick + 1), "prev_pos": d2 * 1.0 * tick, "posture": &"bounding"})
			_frames(c, 120, 1.0 / 240.0)
		_check(_forward(c).dot(d2) > 0.95, "slow run at 240 fps %s: forward %s" % [name, _forward(c)])
		c.queue_free()
	_pose_checks()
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
	for st in [SoldierModel.IDLE, SoldierModel.RUN, SoldierModel.AIM, SoldierModel.CROUCH, SoldierModel.PEEK, SoldierModel.RELOAD, SoldierModel.CELEBRATE, SoldierModel.HIT, SoldierModel.DEATH]:
		var m := PlaceholderSoldierModel.new()
		root.add_child(m)
		var firing: bool = st == SoldierModel.AIM or st == SoldierModel.PEEK
		m.set_state(st, firing, 5.0 if st == SoldierModel.RUN else 0.0, 0.05)
		for i in 90:
			m.advance(1.0 / 60.0)
		var fwd := -m.global_transform.basis.z
		for i in 2:
			var sh: Node3D = m._arms[i]
			var hand: Node3D = sh.get_child(1)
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
				var hd: Vector3 = (m._arms[i].get_child(1) as Node3D).global_position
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
