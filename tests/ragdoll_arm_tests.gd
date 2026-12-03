extends SceneTree
## The physics ragdoll must not fling its arms: after a hit (front, flank, back) the arm and forearm bodies stay under a sane
## spin. Before the hinge-limit fix a limb caught past a limit at hand-over snapped at 100-200 rad/s.
## Run: godot --headless --path . --script res://tests/ragdoll_arm_tests.gd

const LIMIT := 30.0
var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for st in [&"idle", &"aim", &"run", &"crouch"]:
		for shot in [Vector2(0, 1), Vector2(0.7, 0.7), Vector2(0, -1)]:
			var peak := await _peak(st, shot)
			var ok := peak > 0.0 and peak < LIMIT
			if not ok:
				_fail += 1
			print("  %s  %s shot %s: peak arm spin %.1f rad/s" % ["ok  " if ok else "FAIL", st, shot, peak])
	print("ragdoll_arm_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)


func _peak(st: StringName, shot: Vector2) -> float:
	var m := SoldierV2Model.create(SoldierV2Parts.HERO)
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	root.add_child(m)
	m.set_state(st, st == &"aim", 3.0 if st == &"run" else 0.0, 0.1)
	for i in 40:
		m.advance(1.0 / 60.0)
	m.begin_death(shot, false, true)
	var peak := 0.0
	for i in 150:
		m.advance(1.0 / 60.0)
		await physics_frame
		if m.has_ragdoll():
			var r: SoldierRagdoll = m._ragdoll
			for k in [3, 4, 7, 8]:   # upper arm, forearm of each side
				peak = maxf(peak, (r.bodies[k] as RigidBody3D).angular_velocity.length())
	m.queue_free()
	await process_frame
	return peak
