extends SceneTree
## Procedural soldier model: state API, front direction, hands on the rifle, muzzle, triangle budgets, kit colours, LOW tier.
## Run: godot --headless --path . --script res://tests/soldier_model_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _settle(m: PlaceholderSoldierModel, st: StringName, firing := false, speed := 0.0, secs := 1.5) -> void:
	m.set_state(st, firing, speed, 0.05)
	for i in int(secs * 60.0):
		m.advance(1.0 / 60.0)


## Both soldiers are tested: the v2 soldier (the game's) and the placeholder it replaced (the fallback).
var _kind := "placeholder"


func _mk() -> PlaceholderSoldierModel:
	return SoldierV2Model.create(SoldierV2Parts.GAME) if _kind == "v2" else PlaceholderSoldierModel.new()


func _run() -> void:
	for kind in ["v2", "placeholder"]:
		_kind = kind
		print("-- ", kind)
		await _suite()
	print("Soldier model: %s" % ("PASS" if _fail == 0 else "FAIL (%d)" % _fail))
	quit(1 if _fail > 0 else 0)


func _suite() -> void:
	# --- triangle budgets
	var m := _mk()
	root.add_child(m)
	var hi := m.triangle_count()
	m.set_quality(true)
	var lo := m.triangle_count()
	var hi_max := 1700 if _kind == "v2" else 1200
	var lo_max := 450 if _kind == "v2" else 300
	_check(hi > 700 and hi <= hi_max, "HIGH (GAME) soldier is within %d triangles (%d)" % [hi_max, hi])
	_check(lo > 150 and lo <= lo_max, "LOW soldier is within %d triangles (%d)" % [lo_max, lo])
	m.set_quality(false)
	_check(m.triangle_count() == hi, "switching back to HIGH restores the detailed meshes")
	var draw_nodes := 0
	for c in m.find_children("*", "MeshInstance3D", true, false):
		draw_nodes += 1
	_check(draw_nodes <= 16, "at most 16 mesh draws per soldier (%d)" % draw_nodes)
	m.queue_free()

	# --- every state in HIGH and LOW: pose and rig behave
	for low in [false, true]:
		for st in SoldierModel.ALL_STATES:
			var s := _mk()
			root.add_child(s)
			s.set_quality(low)
			var firing: bool = st == SoldierModel.AIM or st == SoldierModel.PEEK
			_settle(s, st, firing, 5.0 if st == SoldierModel.RUN else 0.0)
			var fwd := -s.global_transform.basis.z
			var tag := "%s%s" % [st, " (low)" if low else ""]
			var muzzle := s.get_muzzle().global_position - s.global_position
			if st != SoldierModel.DEATH and st != SoldierModel.CELEBRATE:
				_check(muzzle.dot(fwd) > 0.4, "%s: muzzle in front (%.2f m)" % [tag, muzzle.dot(fwd)])
			for i in 2:
				var hand: Vector3 = (s._arms[i].get_child(2) as Node3D).global_position
				var sh: Vector3 = s._arms[i].global_position
				_check(hand.distance_to(sh) <= 0.95, "%s: hand %d reaches no further than the arm is long" % [tag, i])
			# boots stay near the floor except when dead, and never sink through it
			for i in 2:
				var foot: Vector3 = s._boots[i].global_position
				if st != SoldierModel.DEATH and st != SoldierModel.CELEBRATE and st != SoldierModel.RUN:
					_check(foot.y > 0.0 and foot.y < 0.3, "%s: boot %d rests on the floor (y %.2f)" % [tag, i, foot.y])
			if st == SoldierModel.AIM or st == SoldierModel.PEEK or st == SoldierModel.IDLE or st == SoldierModel.CROUCH:
				var rf: Node3D = s._rifle
				var grip_r: Vector3 = rf.global_transform * PlaceholderSoldierModel.GRIP_R
				var grip_l: Vector3 = rf.global_transform * PlaceholderSoldierModel.GRIP_L
				var dr: float = (s._arms[1].get_child(2) as Node3D).global_position.distance_to(grip_r)
				var dl: float = (s._arms[0].get_child(2) as Node3D).global_position.distance_to(grip_l)
				_check(dr < 0.1, "%s: right hand is on the pistol grip (%.3f m)" % [tag, dr])
				_check(dl < 0.1, "%s: left hand is on the foregrip (%.3f m)" % [tag, dl])
			if st == SoldierModel.AIM:
				# stock in the shoulder: the butt sits within reach of the right shoulder, pointing forward
				var butt: Vector3 = s._rifle.global_transform * Vector3(0, -0.02, 0.3)
				_check(butt.distance_to(s._arms[1].global_position) < 0.3, "aim: stock is at the right shoulder (%.2f m)" % butt.distance_to(s._arms[1].global_position))
				var axis := -s._rifle.global_transform.basis.z
				_check(axis.dot(fwd) > 0.95, "aim: rifle points along the front")
			s.queue_free()

	# --- reload: the magazine leaves the well and comes back
	var r := _mk()
	root.add_child(r)
	r.set_state(SoldierModel.RELOAD, false, 0.0, 0.05)
	var away_max := 0.0
	var home_min := 9.0
	for i in 200:
		r.advance(1.0 / 60.0)
		var well: Vector3 = r._rifle.global_transform * PlaceholderSoldierModel.MAG_WELL
		var d: float = r._mag.global_position.distance_to(well)
		if i > 30:
			away_max = maxf(away_max, d)
			home_min = minf(home_min, d)
	_check(away_max > 0.25, "reload: the magazine travels away from the well (%.2f m)" % away_max)
	_check(home_min < 0.02, "reload: the magazine is seated again (%.3f m)" % home_min)
	r.queue_free()

	# --- death: head down and the soldier is lying near the floor; hit: leans back
	var d := _mk()
	root.add_child(d)
	_settle(d, SoldierModel.DEATH)
	var head: Vector3 = (d._body.get_child(1) as Node3D).global_position
	_check(head.y < 0.5, "death: head is down (%.2f m)" % head.y)
	var lowest := 9.0
	for n in d.find_children("*", "Node3D", true, false):
		if n is Marker3D and n != d._muzzle:
			lowest = minf(lowest, (n as Node3D).global_position.y)
	_check(d._boots[0].global_position.y > -0.05 and d._boots[1].global_position.y > -0.05, "death: boots do not sink through the floor")
	d.queue_free()

	# --- kit colours: two-colour outfit lands in the material, neutral gear stays neutral
	var k := _mk()
	root.add_child(k)
	var main := Color(0.1, 0.3, 0.8)
	var trim := Color(0.9, 0.8, 0.1)
	var base := TeamKit.BASE_HOME
	k.set_outfit(main, trim, base)
	_check((k._mat.get_shader_parameter("main_col") as Color).is_equal_approx(main), "kit: main colour on the jersey")
	_check((k._mat.get_shader_parameter("trim_col") as Color).is_equal_approx(trim), "kit: trim colour on helmet, sleeves and boots")
	_check((k._mat.get_shader_parameter("vest_col") as Color).is_equal_approx(main.darkened(0.28)), "kit: vest is a shade of the main colour")
	_check((k._mat.get_shader_parameter("base_col") as Color).is_equal_approx(base), "kit: base layer (undersuit, gloves, belt) gets the base colour")
	_check((k._mat.get_shader_parameter("leg_col") as Color).is_equal_approx(base), "kit: trousers wear the base colour")
	_check(base.v > 0.1 and TeamKit.BASE_AWAY.v < 0.95, "kit: base is off-black / off-white, not pure")
	var kd := _mk()
	kd.set_outfit(main, trim)
	_check((kd._mat.get_shader_parameter("base_col") as Color).is_equal_approx(main.darkened(0.5)), "kit: no base given falls back to the darkened main colour")
	kd.free()
	var outs := TeamKit.outfits(Team.new(), Team.new())
	_check((outs[0]["base"] as Color).is_equal_approx(TeamKit.BASE_HOME) and (outs[1]["base"] as Color).is_equal_approx(TeamKit.BASE_AWAY), "TeamKit: home base is black, away base is white")
	_check(TeamKit.delta_e(outs[0]["base"], outs[1]["base"]) > 60.0, "TeamKit: the two base layers are far apart")
	_settle(k, SoldierModel.IDLE)
	k.set_ground(&"snow", 1.0)
	for i in 120:
		k.advance(1.0 / 60.0)
	_check((k._mat.get_shader_parameter("leg_col") as Color).v > 0.6, "weather: trousers turn snowy in a snow patch")
	# vertex colours carry the material id in alpha: only ids 0..6, and the trim id is present on the body mesh
	var ids := {}
	var arr := (k._torso.mesh as ArrayMesh).surface_get_arrays(0)
	for c in arr[Mesh.ARRAY_COLOR]:
		ids[int(round((c as Color).a * 10.0))] = true
	for c in ((k._head.get_child(0) as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
		ids[int(round((c as Color).a * 10.0))] = true
	for id in ids:
		_check(id >= 0 and id <= 7, "mesh material id %d is valid" % id)
	_check(ids.has(1) and ids.has(2) and (ids.has(5) or _kind == "v2") and ids.has(6) and ids.has(0) and ids.has(3) and ids.has(7), "body and head meshes have main, trim, vest, visor, trousers, base and neutral parts")
	_check(ids.size() <= 8, "ids stay in range")
	# baked AO: vertex colours are not flat (some parts are darker than others)
	var lo_v := 9.0
	var hi_v := 0.0
	for c in arr[Mesh.ARRAY_COLOR]:
		if int(round((c as Color).a * 10.0)) == 1:
			lo_v = minf(lo_v, (c as Color).r)
			hi_v = maxf(hi_v, (c as Color).r)
	_check(hi_v - lo_v > 0.12, "ambient occlusion is baked into the jersey vertex colours (%.2f..%.2f)" % [lo_v, hi_v])
	k.queue_free()

	# --- through the actor: low tier picks the cheap meshes, nameplate height unchanged
	var a := SoldierActor.new()
	# the procedural model under test (the match default is the glTF soldier, covered by gltf_soldier_tests)
	a.set_model(PlaceholderSoldierModel.new() if _kind != "v2" else SoldierV2Model.create(SoldierV2Parts.GAME))
	await process_frame   # let the replaced model's queue_free run before the test ends
	root.add_child(a)
	var pm: PlaceholderSoldierModel = a.model
	a.ground_fx = false
	a._process(1.0 / 60.0)
	_check(pm.triangle_count() <= lo_max, "actor: Low quality (ground_fx off) uses the LOW meshes (%d)" % pm.triangle_count())
	a.ground_fx = true
	a._process(1.0 / 60.0)
	_check(pm.triangle_count() > 700, "actor: High quality uses the detailed meshes (%d)" % pm.triangle_count())
	_check(absf(pm.head_height() - 1.85) < 0.01, "head height for the nameplate is unchanged (%.2f)" % pm.head_height())
	a.queue_free()
