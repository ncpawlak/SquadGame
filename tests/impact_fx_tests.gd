extends SceneTree
## ImpactFx (shell casings, dust, scuffs): casings fall, bounce and then lie on the floor for the match (a replay's fade),
## the floor recycles its oldest past its cap, the pools recycle without growing, the Low tier switch spawns no dust or
## scuffs and clears them, but casings still fly and the floor keeps its casings.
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
	_check(fx._cas.age[0] >= fx._cas.life[0] and fx.resting() == 1, "once still it leaves the airborne pool for the floor")
	for i in int(ImpactFx.CASING_LIFE * 60.0) * 2:
		fx.update(1.0 / 60.0)
	var mm: MultiMesh = fx._rest[0]
	_check(fx.resting() == 1 and mm.visible_instance_count == 1, "it still lies on the floor long after")

	fx.casing(Vector2(3, 4), Vector2(1, 0), rng, false)
	var r := fx._cas.next - 1
	for i in int(ImpactFx.CASING_LIFE * 60.0) + 10:
		fx.update(1.0 / 60.0)
	_check(fx._cas.age[r] >= fx._cas.life[r] and fx.resting() == 1, "a replay's casing fades and does not stay")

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
	for i in 120:
		fx.update(1.0 / 60.0)
	_check(fx.resting() == 501, "every kept casing lies on the floor (%d)" % fx.resting())

	var n0 := fx.resting()
	for i in ImpactFx.CASINGS * 3:
		fx.casing(Vector2(0, 0), Vector2(0, 1), rng)
	_check(fx.resting() == n0 + ImpactFx.CASINGS * 2, "a full airborne pool lays its oldest down rather than losing it")

	fx.enabled = false
	var lying := fx.resting()
	fx.dust(Vector2(0, 0), 3, rng)
	var p := (fx._puf.next + ImpactFx.PUFFS - 1) % ImpactFx.PUFFS
	_check(fx._puf.age[p] >= fx._puf.life[p], "no dust while it is off (Low tier)")
	fx.casing(Vector2(0, 0), Vector2(1, 0), rng)
	_check(fx._cas.age[(fx._cas.next + ImpactFx.CASINGS - 1) % ImpactFx.CASINGS] < 1.0, "casings still fly on the Low tier")
	for i in 240:
		fx.update(1.0 / 60.0)
	_check(fx.resting() > lying, "and lie on the floor there too, which the switch did not clear")

	var cap := ImpactFx.new()
	root.add_child(cap)
	cap.rest_cap = 100
	for i in 250:
		cap.lay_casing(Vector2(i, 0), 0.0)
	var shown := 0
	for m: MultiMesh in cap._rest:
		shown += m.visible_instance_count
	_check(cap.resting() == 100 and shown == 100, "past the cap the floor holds the cap (%d shown)" % shown)
	_check((cap.rested - 1) % cap.rest_cap == 249 % 100, "the newest casing took the oldest's place")
	cap.rest_cap = 30
	shown = 0
	for m: MultiMesh in cap._rest:
		shown += m.visible_instance_count
	_check(cap.resting() == 30 and shown == 30, "a lower cap (quality to Low) keeps that many")
	cap.lay_casing(Vector2(0, 0), 0.0)
	_check(cap.resting() == 30, "and recycles from there")
	cap.rest_cap = 20000
	for i in 3000:
		cap.lay_casing(Vector2(0, 0), 0.0)
	_check(cap.resting() == 3030 and cap._rest.size() == 3, "a big floor grows in chunks of %d" % ImpactFx.REST_CHUNK)
	print("impact_fx_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
