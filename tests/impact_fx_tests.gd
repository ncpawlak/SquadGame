extends SceneTree
## ImpactFx (shell casings, dust, scuffs): casings fall, bounce and lie on the floor then disappear, the pools recycle without
## growing, the Low tier switch spawns nothing and clears what was there.
## Run: godot --headless --path . --script res://tests/impact_fx_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var fx := ImpactFx.new()
	root.add_child(fx)
	fx.casing(Vector2(3, 4), Vector2(1, 0), rng)
	var start_y: float = fx._cas.pos[0].y
	_check(start_y > 1.0, "a casing leaves at weapon height")
	for i in 60:
		fx.update(1.0 / 60.0)
	_check(fx._cas.pos[0].y < start_y, "the casing falls")
	for i in 180:
		fx.update(1.0 / 60.0)
	_check(fx._cas.landed[0] == 1 and fx._cas.pos[0].y < 0.1, "the casing comes to rest on the floor")
	var rest: Vector3 = fx._cas.pos[0]
	for i in 60:
		fx.update(1.0 / 60.0)
	_check(fx._cas.pos[0].is_equal_approx(rest), "a resting casing stays put")
	for i in int(ImpactFx.CASING_LIFE * 60.0):
		fx.update(1.0 / 60.0)
	_check(fx._cas.age[0] >= fx._cas.life[0], "the casing is gone after its life")

	fx.dust(Vector2(0, 0), 4, rng)
	fx.scuff(Vector2(1, 1), rng)
	_check(fx._puf.age[0] < fx._puf.life[0] and fx._scu.age[0] < fx._scu.life[0], "dust and a scuff are alive after spawning")
	for i in 120:
		fx.update(1.0 / 60.0)
	_check(fx._puf.age[0] >= fx._puf.life[0], "the dust fades away")

	for i in 500:
		fx.casing(Vector2(0, 0), Vector2(0, 1), rng)
		fx.dust(Vector2(0, 0), 3, rng)
		fx.scuff(Vector2(0, 0), rng)
		fx.update(1.0 / 60.0)
	_check(fx._cas.age.size() == ImpactFx.CASINGS and fx._puf.age.size() == ImpactFx.PUFFS and fx._scu.age.size() == ImpactFx.SCUFFS, "the pools recycle instead of growing")

	fx.enabled = false
	var alive := 0
	for i in ImpactFx.CASINGS:
		if fx._cas.age[i] < fx._cas.life[i]:
			alive += 1
	_check(alive == 0, "switching it off (Low tier) clears the casings")
	var before: float = fx._cas.age[fx._cas.next]
	fx.casing(Vector2(0, 0), Vector2(1, 0), rng)
	fx.dust(Vector2(0, 0), 3, rng)
	_check(fx._cas.age[fx._cas.next] == before, "nothing spawns while it is off")
	print("impact_fx_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
