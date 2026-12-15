extends SceneTree
## Combine 2.0 Gauntlet (station 3, unarmed): the rep logic (CombineGauntletRep: the dash clock and split, the cone
## gates in order, cones down, the sled push and its stall, the raws), the prospect runners giving the course up while
## he has it, and the slice (CombineGauntletSlice): enter, the try spent at the go, Abort rep, and one full loop scored
## as dash / cones / sled only through CombineDay.
## Run: godot --headless --path . --script res://tests/combine_gauntlet_tests.gd   (ONLY=test_a,test_b for a subset)

const DT := 1.0 / 30.0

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


## The station's weave (the dirt path through the cones) smoothed as the facility draws it.
func _weave() -> Array:
	var pts: Array = CombineStations.find(&"gauntlet")["weave"]
	return CombineGauntletProps.catmull_rom(pts, 8)


## Runs the rep's position along `pts` at `speed` m/s; returns every event.
func _run_path(r: CombineGauntletRep, pts: Array, speed: float, from := Vector2.INF) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	var p: Vector2 = pts[0] if from == Vector2.INF else from
	for q: Vector2 in pts:
		var guard := 0
		while p.distance_to(q) > 0.001 and guard < 100000:
			guard += 1
			p = p.move_toward(q, speed * DT)
			all.append_array(r.advance(DT, p))
	return all


func _types(ev: Array) -> Array:
	return ev.map(func(e): return e["type"])


## A rep through the dash at `dash_speed` and onto the cones start.
func _through_dash(r: CombineGauntletRep, dash_speed := 7.0) -> Array[Dictionary]:
	r.set_stance()
	var ev := r.go()
	ev.append_array(_run_path(r, [Vector2(32, -64), Vector2(72.5, -64)], dash_speed))
	ev.append_array(_run_path(r, [Vector2(72.5, -64), Vector2(82, -58)], 4.0))
	return ev


# --- Rep -----------------------------------------------------------------------------------------------------

func test_rep_dash_times_the_split_and_the_forty() -> void:
	var r := CombineGauntletRep.new()
	check(r.go().is_empty(), "no go before the stance")
	var ev := _through_dash(r, 8.0)
	var t := _types(ev)
	check(t.slice(0, 3) == ["dash_start", "split", "dash_done"], "dash events in order: %s" % [t])
	check(absf(r.split_secs - 10.0 / 8.0) < 0.1, "10 m split ~1.25 s: %.2f" % r.split_secs)
	check(absf(r.dash_secs - 40.0 / 8.0) < 0.1, "40 m ~5.0 s: %.2f" % r.dash_secs)
	check(r.phase == CombineGauntletRep.Phase.CONES and r.task() == &"cones", "on the cones start the cone clock runs")
	check(r.raws().keys() == [&"dash"], "only the dash is in the raws so far")


func test_rep_dash_times_out() -> void:
	var r := CombineGauntletRep.new()
	r.set_stance()
	r.go()
	for i in int(CombineScoring.DASH_LIMIT / DT) + 2:
		r.advance(DT, Vector2(33, -64))
	check(r.task_done(&"dash") and r.dash_secs < 0.0, "standing still times the dash out")


func test_rep_cones_on_the_path_take_every_gate_clean() -> void:
	var r := CombineGauntletRep.new()
	_through_dash(r)
	var ev := _run_path(r, _weave(), 4.0, Vector2(82, -58))
	var gates := ev.filter(func(e): return e["type"] == "gate").map(func(e): return e["index"])
	check(gates == range(r.gates.size()), "every gate in order: %s" % [gates])
	check(r.cones_hit == 0, "the dirt path clears every cone: %d down" % r.cones_hit)
	check(r.task_done(&"cones") and r.cones_secs > 0.0, "cones done with a time: %.2f" % r.cones_secs)
	check(r.phase == CombineGauntletRep.Phase.TO_SLED, "next is the sled")


func test_rep_cutting_the_course_is_wrong_way_and_cones_down_cost() -> void:
	var r := CombineGauntletRep.new()
	_through_dash(r)
	var ev := _run_path(r, [Vector2(82, -58), Vector2(80, -44), Vector2(82, -20)], 4.0)
	var t := _types(ev)
	check(t.has("wrong_way"), "straight up the middle misses gates: wrong way")
	check(t.has("cone_down") and r.cones_hit >= 1, "running through a cone tips it")
	check(not r.task_done(&"cones"), "the cones are not done until every gate is taken")
	check(is_equal_approx(r.cone_penalty(), CombineScoring.CONE_PENALTY * r.cones_hit), "penalty per cone down")


func test_rep_sled_finishes_with_taps_and_stalls_without() -> void:
	var r := CombineGauntletRep.new()
	_through_dash(r)
	_run_path(r, _weave(), 4.0, Vector2(82, -58))
	r.tap()
	check(r.force == 0.0, "no taps before the grips")
	check(not r.grab_sled().is_empty(), "grab at the sled")
	var ev: Array[Dictionary] = []
	var t := 0.0
	while r.phase == CombineGauntletRep.Phase.SLED and t < 40.0:
		if fmod(t, 0.12) < DT:
			r.tap()
		ev.append_array(r.advance(DT, Vector2(66, -12)))
		t += DT
	check(r.sled_finished and r.dist >= FpsSledDrill.LANE_LENGTH, "steady taps drive it 20 m")
	check(r.sled_secs < CombineScoring.SLED_LIMIT, "inside the limit: %.1f" % r.sled_secs)
	var stall := CombineGauntletRep.new()
	stall.phase = CombineGauntletRep.Phase.TO_SLED
	stall.grab_sled()
	for i in int(CombineScoring.SLED_LIMIT / DT) + 2:
		stall.advance(DT, Vector2(66, -12))
	check(stall.task_done(&"sled") and not stall.sled_finished and stall.dist < 1.0, "no taps: stalled at the limit")


func test_rep_exit_gate_ends_it_with_all_three_raws() -> void:
	var r := CombineGauntletRep.new()
	_through_dash(r)
	_run_path(r, _weave(), 4.0, Vector2(82, -58))
	r.grab_sled()
	var t := 0.0
	while r.phase == CombineGauntletRep.Phase.SLED and t < 40.0:
		if fmod(t, 0.12) < DT:
			r.tap()
		r.advance(DT, Vector2(66, -12))
		t += DT
	var ev := _run_path(r, [Vector2(46, -12), Vector2(34, -6), Vector2(19.5, -6)], 4.0)
	check(_types(ev).has("done") and r.is_done(), "through the exit gate ends the rep")
	var raws := r.raws()
	check(raws.keys() == [&"dash", &"cones", &"sled"], "dash / cones / sled raws: %s" % [raws.keys()])
	check(raws[&"cones"].has("cones_hit") and raws[&"sled"]["limit"] == CombineScoring.SLED_LIMIT, "raw shapes")


# --- Runners -------------------------------------------------------------------------------------------------

func test_runners_give_up_the_course_on_hold() -> void:
	var n := CombineGauntletRunners.new()
	n.manual = true
	root.add_child(n)
	for i in 90:
		n.step(DT)
	n.hold = true
	for i in int(30.0 / DT):
		n.step(DT)
	for i in 2:
		var p := n.pos_of(i)
		check(n.state_of(i) in [CombineGauntletRunners.State.PARK, CombineGauntletRunners.State.QUEUE],
			"runner %d parks while he has the course: %s" % [i, n.state_of(i)])
		check(p.x < 40.0 and p.y > -60.0, "runner %d off the dash lane: %s" % [i, p])
	n.queue_free()


# --- Slice ---------------------------------------------------------------------------------------------------

func _strides(d: CombineDashStride, rate: float, secs: float, foot0 := 0) -> void:
	var gap := 1.0 / rate
	var since := gap
	var foot := foot0
	var t := 0.0
	while t < secs:
		if since >= gap:
			d.press(foot)
			foot = 1 - foot
			since -= gap
		d.step(DT)
		since += DT
		t += DT


func test_stride_cadence_drives_speed_up_to_the_cap() -> void:
	var fast := CombineDashStride.new(8.0)
	fast.start_go()
	_strides(fast, 10.0, 3.0)
	check(is_equal_approx(fast.speed, 8.0), "mashing at 10/s tops out at his cap (%.2f)" % fast.speed)
	check(fast.asked() > fast.cap, "and asks past the cap (nothing gained)")
	var slow := CombineDashStride.new(8.0)
	slow.start_go()
	_strides(slow, 3.0, 3.0)
	check(slow.speed < 5.0 and slow.speed > 2.0, "3 strides/s runs well short (%.2f)" % slow.speed)
	var v := fast.speed
	for i in 30:
		fast.step(DT)
	check(fast.speed < v - 1.0, "stopping the strides slows him")


func test_stride_same_foot_stumbles_and_locks() -> void:
	var d := CombineDashStride.new(8.0)
	d.start_go()
	_strides(d, 7.0, 2.0)
	var v := d.speed
	var foot := d.next_foot
	var e := d.press(1 - foot)
	check(e.get("type") == "stumble", "the same foot twice stumbles")
	check(is_equal_approx(d.speed, v * (1.0 - CombineDashStride.STUMBLE_LOSS)), "and costs 35% of his pace")
	check(d.press(foot).is_empty(), "presses are ignored while he recovers")
	check(d.rhythm.back() == CombineDashStride.Mark.STUMBLE and d.flash > 0.0, "logged red and flashed")
	for i in 12:
		d.step(DT)
	check(d.press(0).get("type") == "stride", "either foot picks him back up after the lock")


func test_stride_launch_grades_and_false_start() -> void:
	var early := CombineDashStride.new(8.0)
	check(early.press(0).get("type") == "false_start", "a stride before GO is a false start")
	var grades := {}
	for wait in [0.1, 0.4, 0.8]:
		var d := CombineDashStride.new(8.0)
		d.start_go()
		d.step(wait)
		var e := d.press(1)
		grades[wait] = [e.get("grade"), e.get("bonus")]
	check(grades[0.1] == ["great", CombineDashStride.GREAT_BONUS], "inside 0.25 s is great (-0.08): %s" % [grades[0.1]])
	check(grades[0.4] == ["good", CombineDashStride.GOOD_BONUS], "inside 0.5 s is good (-0.03)")
	check(grades[0.8] == ["late", 0.0], "later earns nothing")


func _slice() -> CombineGauntletSlice:
	var s := CombineGauntletSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineGauntletSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


## Walks him (position only) along `pts` at `speed` m/s, ticking the slice.
func _walk(s: CombineGauntletSlice, pts: Array, speed: float) -> void:
	for q: Vector2 in pts:
		var guard := 0
		while s.pos2().distance_to(q) > 0.05 and guard < 100000:
			guard += 1
			var p := s.pos2().move_toward(q, speed * DT)
			s.body.position = Vector3(p.x, 0, p.y)
			s.tick(DT)


func _enter(s: CombineGauntletSlice, practice := false) -> void:
	var e := s.anchor2("entry_gate")
	s.teleport(e - CombineStations.inward(e) * -1.5)
	s.teleport(e + CombineStations.inward(e) * 1.5)
	check(s.approach_station() == &"gauntlet", "the approach card is up at the entry")
	check(s.approach_enter(practice), "E enters")
	_tick(s, 1.0)


func test_slice_starts_unarmed_and_others_stay_shut() -> void:
	var s := _slice()
	check(not s.body.armed, "unarmed")
	check(s.objectives.active == &"", "in the concourse")
	var e := s.anchor2("entry_gate", &"range")
	s.teleport(e + CombineStations.inward(e) * 1.5)
	if s.approach_station() == &"range":
		check(not s.approach_enter(false), "the range does not open from this scene")
	s.queue_free()


## Standard PilotBody locomotion (as on main and the other stations): A/D strafe without touching yaw or the
## camera, the body turns smoothly to his travel without snapping, and the mouse turns him.
func test_slice_strafe_keeps_yaw_and_camera_and_mouse_turns() -> void:
	var s := _slice()
	var b := s.body
	_enter(s)
	_tick(s, 0.5)
	var max_turn := PI * (1.0 - exp(-PilotBody.UNARMED_TURN * DT)) + 0.01
	var e := s.anchor2("entry_gate")
	var home := e + CombineStations.inward(e) * 5.0
	for input in [{"move": Vector2(0.7, -0.7)}, {"move": Vector2(1, 0)}, {"move": Vector2(-0.7, -0.7)}]:
		b.script_input = {}
		s.teleport(home)
		_tick(s, 0.3)
		b.script_input = {"move": input["move"], "sprint": false}
		var y0 := b.yaw
		var cam0 := b.camera.global_basis.z
		var last := b.rotation.y
		var worst := 0.0
		for i in 15:
			s.tick(DT)
			worst = maxf(worst, absf(angle_difference(last, b.rotation.y)))
			last = b.rotation.y
		check(is_equal_approx(b.yaw, y0), "%s does not change yaw (%.3f -> %.3f)" % [input["move"], y0, b.yaw])
		check(b.camera.global_basis.z.is_equal_approx(cam0), "%s does not swing the camera" % [input["move"]])
		check(worst <= max_turn, "%s: the body eases round, no snap (worst %.2f rad/frame)" % [input["move"], worst])
		var side := b.velocity.dot(Basis(Vector3.UP, y0) * Vector3.RIGHT)
		check(signf(side) == signf(input["move"].x) and absf(side) > 0.5, "%s strafes along camera right (%.2f m/s)" % [input["move"], side])
	b.script_input = {"move": Vector2(0, -1), "sprint": false}
	var y1 := b.yaw
	for i in 15:
		b.look(Vector2(20, 0))
		s.tick(DT)
	check(b.yaw < y1 - 0.3, "mouse look turns him while walking inside the Gauntlet")
	s.queue_free()


func test_enter_seals_doors_and_the_try_is_spent_at_go() -> void:
	var s := _slice()
	_enter(s)
	check(s.objectives.active == &"gauntlet" and s.facility.door_closed(&"gauntlet"), "in with the doors sealed")
	check(s.day.tries_used(&"gauntlet") == 0, "entering costs nothing")
	s.teleport(s.anchor2("start_mark"))
	_tick(s, 0.1)
	check(s.at_mark() and s.interact(), "E on the mark takes the stance")
	check(s.rep.phase == CombineGauntletRep.Phase.SET and s.day.tries_used(&"gauntlet") == 0, "set: still free")
	s.go()
	check(s.day.tries_used(&"gauntlet") == 1 and s.day.is_live(&"gauntlet"), "the go spends try 1")
	s.queue_free()


func test_abort_before_go_is_free_and_after_costs_the_try() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	s.interact()
	s.abort_rep()
	check(s.day.tries_used(&"gauntlet") == 0 and s.objectives.active == &"", "free abort back to the concourse")
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	s.interact()
	s.go()
	_tick(s, 0.5)
	s.abort_rep()
	check(s.day.tries_used(&"gauntlet") == 1 and not s.day.is_live(&"gauntlet"), "abort after go forfeits the try")
	s.queue_free()


func test_full_loop_records_dash_cones_sled() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	s.interact()
	s.go()
	_tick(s, CombineGauntletSlice.LAUNCH_SECS + 0.1)
	_walk(s, [Vector2(73, -64)], 7.0)
	check(s.objectives.step_rows().any(func(r): return r["id"] == &"dash" and r["state"] == "done"), "dash ticked")
	check(s.drill_state().get("task") == &"cones", "the HUD moves to the cones")
	_walk(s, [Vector2(78, -62.5)], 4.0)
	_walk(s, _weave(), 4.2)
	check(s.rep.task_done(&"cones") and s.rep.cones_hit == 0, "clean cones on the path")
	_walk(s, [Vector2(77, -14), s.grip2()], 4.0)
	check(s.near_sled() and s.interact(), "E at the grips takes the sled")
	var t := 0.0
	while s.rep.phase == CombineGauntletRep.Phase.SLED and t < 40.0:
		if fmod(t, 0.12) < DT:
			s.tap()
		s.tick(DT)
		t += DT
	check(s.rep.sled_finished, "sled driven 20 m")
	check(absf(s.sled_node().position.x - (67.0 - FpsSledDrill.LANE_LENGTH)) < 0.05, "the sled moved down its lane")
	check(not s.facility.door_closed(&"gauntlet"), "the exit opens after the sled")
	_tick(s, CombineGauntletSlice.SLED_OUT_SECS + 0.1)
	var reps: Array = []
	s.rep_finished.connect(func(r): reps.append_array(r))
	_walk(s, [Vector2(40, -8.5), Vector2(34, -6), Vector2(19.5, -6)], 4.0)
	check(s.mode == CombineGauntletSlice.Mode.CARD and s.card != null, "the scout card follows")
	var tasks := reps.map(func(r): return r["task"])
	check(tasks.size() == 3 and tasks.has(&"dash") and tasks.has(&"cones") and tasks.has(&"sled"),
		"scored dash / cones / sled only: %s" % [tasks])
	check(s.day.tries_used(&"gauntlet") == 1 and not s.day.is_live(&"gauntlet"), "one try used and recorded")
	s.again(false)
	check(absf(s.sled_node().position.x - 67.0) < 0.01, "Again puts the sled back")
	s.queue_free()


func test_practice_uses_no_try() -> void:
	var s := _slice()
	_enter(s, true)
	s.teleport(s.anchor2("start_mark"))
	s.interact()
	s.go()
	_tick(s, 0.5)
	check(s.day.tries_used(&"gauntlet") == 0 and s.rep.practice, "practice spends nothing")
	s.queue_free()


func test_dash_waits_for_go_and_runs_on_strides() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	_tick(s, 0.1)
	s.interact()
	check(s.go_in >= CombineGauntletSlice.GO_DELAY_MIN and s.go_in <= CombineGauntletSlice.GO_DELAY_MAX,
		"the stance arms a random GO (%.2f s)" % s.go_in)
	check(s.stride_press(0), "a stride before GO is taken...")
	check(s.rep.phase == CombineGauntletRep.Phase.SET and s.day.tries_used(&"gauntlet") == 0,
		"...as a false start: still set, no try spent")
	check(not s.tap() and s.rep.phase == CombineGauntletRep.Phase.SET, "Space does not go any more")
	var t := 0.0
	while s.rep.phase == CombineGauntletRep.Phase.SET and t < 3.0:
		s.tick(DT)
		t += DT
	check(s.rep.phase == CombineGauntletRep.Phase.DASH and s.day.tries_used(&"gauntlet") == 1, "GO comes and spends the try")
	var x0 := s.pos2().x
	_tick(s, 0.6)
	check(absf(s.pos2().x - x0) < 0.01, "he stays down in the stance until his first stride")
	s.body.script_input = {}
	var foot := 0
	t = 0.0
	var since := 1.0
	while s.rep.phase == CombineGauntletRep.Phase.DASH and t < 12.0:
		if since >= 0.13:
			s.stride_press(foot)
			foot = 1 - foot
			since = 0.0
		s.tick(DT)
		since += DT
		t += DT
		if s.rep.phase == CombineGauntletRep.Phase.DASH and absf(s.pos2().y - s.anchor2("start_mark").y) > 0.6:
			check(false, "the strides keep him in his lane")
			break
	check(s.rep.dash_secs > 0.0 and s.rep.dash_secs < CombineScoring.DASH_LIMIT,
		"alternating strides run the 40 (%.2f s)" % s.rep.dash_secs)
	check(is_equal_approx(s.rep.launch_bonus, 0.0), "a late first stride (0.6 s) earns no launch bonus")
	check(s.body.script_input.is_empty() and not s.body.pace_hook.is_valid(), "control is his again after the 40")
	s.queue_free()


func test_dash_great_launch_takes_off_its_bonus() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	_tick(s, 0.1)
	s.interact()
	s.go()
	s.tick(DT)
	s.stride_press(1)
	check(s.rep.launch_bonus == CombineDashStride.GREAT_BONUS, "a stride right on GO is a great launch")
	s.queue_free()


func test_dash_same_foot_stumbles_and_recovers_to_the_run() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	_tick(s, 0.1)
	s.interact()
	s.go()
	s.tick(DT)
	var lane := s.anchor2("start_mark").y
	var foot := 1
	for i in 30:
		if i % 4 == 0:
			s.stride_press(foot)
			foot = 1 - foot
		s.tick(DT)
	var m := s._model()
	check(m != null and not s.stumble.active(), "running clean, no stumble")
	var before := s.stride.speed
	s.stride_press(1 - foot)
	check(s.stumble.active() and s.stride.stumble_t > 0.0, "the same foot twice trips him (stumble state)")
	var deepest := 0.0
	var off_lane := 0.0
	for i in 8:
		s.tick(DT)
		deepest = minf(deepest, m.rotation.x)
		off_lane = maxf(off_lane, absf(s.pos2().y - lane))
		check(is_equal_approx(s.body.yaw, CombineGauntletSlice.LANE_YAW), "the stumble never turns him")
	check(deepest < -0.25, "he pitches forward (%.2f rad)" % deepest)
	check(s.stride.speed < before, "and loses pace (%.2f -> %.2f m/s)" % [before, s.stride.speed])
	var low := s.stride.speed
	for i in 30:
		if i % 4 == 0:
			s.stride_press(foot)
			foot = 1 - foot
		s.tick(DT)
		off_lane = maxf(off_lane, absf(s.pos2().y - lane))
	check(not s.stumble.active() and is_zero_approx(m.rotation.x) and is_zero_approx(m.rotation.z)
		and is_zero_approx(m.position.y), "the trip ends and he is upright again")
	check(s.stride != null and s.stride.speed > low,
		"back into the run (%.2f -> %.2f m/s)" % [low, s.stride.speed])
	check(off_lane < 0.05, "and still on the lane line (%.3f m off)" % off_lane)
	s.queue_free()
