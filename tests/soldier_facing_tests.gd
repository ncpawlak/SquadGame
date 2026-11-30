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
