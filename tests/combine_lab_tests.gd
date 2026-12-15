extends SceneTree
## Combine 2.0 Weapons Lab (station 2): the rep sequencer (CombineLabRep: reload bay, bench groups, kneeling steel),
## the lab room and its props (CombineLabProps), and the lab run inside the slice (CombineLabStation): enter, rack, the
## three tasks back to back with the walks between, the trolley reveal, the try spent at the coach's first call, the
## card / board, and Abort rep.
## Run: godot --headless --path . --script res://tests/combine_lab_tests.gd   (ONLY=test_a,test_b for a subset)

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


## Plays a CombineLabRep to the end: perfect reloads (or none), tight groups, plates held and rung when `good`.
func _run_rep(r: CombineLabRep, good: bool) -> Array[Dictionary]:
	var all: Array[Dictionary] = r.start()
	var guard := 0
	while not r.is_done() and guard < 20000:
		guard += 1
		var ev := r.advance(DT)
		all.append_array(ev)
		for e in ev:
			if e["type"] == "pop" and good:
				r.reload_hit(int(e["slot"]))
			elif e["type"] == "walk":
				all.append_array(r.arrive())
			elif e["type"] == "reveal":
				all.append_array(r.send_back())
		if not r.is_live():
			continue
		match r.task():
			&"reload":
				if r.reloads_done() < FpsReloadDrill.RELOADS and fmod(r.now, 1.0) < DT:
					r.reload_start(CombineLabRep.MIN_RELOAD)
					if good:
						for m in r.marks:
							r.reload_tap((m.x + m.y) * 0.5)
					r.reload_done()
			&"grouping":
				var k := r.group_fired
				r.group_shot(Vector2(0.004 * k, -0.003 * k) if good else Vector2(0.2 * k, 0.15 * (k % 2)))
			&"sway":
				r.set_aim_error(0.05 if good else 2.0)
				if not good:
					all.append_array(r.plate_shot(2.0, false))
				else:
					r.breathe(DT, not r.refilling())
					if r.breath_phase() == &"steady":
						all.append_array(r.plate_shot(0.05, true))
	return all


# --- CombineLabRep -----------------------------------------------------------------------------------------

func test_rep_runs_three_tasks_in_order() -> void:
	var r := CombineLabRep.new(3)
	var ev := _run_rep(r, true)
	var calls := ev.filter(func(e): return e["type"] == "call")
	check(calls.map(func(e): return e["task"]) == [&"reload", &"grouping", &"sway"], "the coach calls each task in order")
	var walks := ev.filter(func(e): return e["type"] == "walk")
	check(walks.map(func(e): return e["mark"]) == ["bench", "kneel_spot"], "he walks the U: bench, then the barricade")
	check(ev.filter(func(e): return e["type"] == "reveal").size() == CombineLabRep.GROUPS, "the trolley brings in every group")
	check(ev.filter(func(e): return e["type"] == "plate_end").size() == CombineLabRep.PLATES, "three plates")
	check(ev[-1]["type"] == "done" and r.is_done(), "the rep ends with done")
	check(r.raws().keys() == [&"reload", &"grouping", &"sway"], "one raw per task")
	check(r.perfect == FpsReloadDrill.RELOADS, "five perfect reloads")
	check(r.plate_rings == CombineLabRep.PLATES, "every plate rang")


func test_good_rep_outscores_a_poor_one() -> void:
	var good := CombineLabRep.new(7)
	_run_rep(good, true)
	var poor := CombineLabRep.new(7)
	_run_rep(poor, false)
	var day := CombineDay.make(Combine.make(&"marksman", 22), 1, "Test", 12)
	var g := day.record_rep(CombineLabStation.DAY_ID, good.raws(), true)
	var p := day.record_rep(CombineLabStation.DAY_ID, poor.raws(), true)
	check(g.map(func(x): return x["stat"]) == [Stats.RELOAD, Stats.GROUPING, Stats.SWAY], "RELOAD / GROUPING / SWAY rows")
	for i in 3:
		check(float(g[i]["score"]) > float(p[i]["score"]),
			"%s: good %.1f beats poor %.1f" % [g[i]["stat"], float(g[i]["score"]), float(p[i]["score"])])


func test_reload_marks_are_seeded_late_apart_and_in_the_reload() -> void:
	for sd in [1, 7, 42, 999, 31337]:
		for secs in [CombineLabRep.MIN_RELOAD, 3.2]:
			var a := CombineLabRep.make_marks(sd, secs)
			check(a == CombineLabRep.make_marks(sd, secs), "seeded: the same seed draws the same marks")
			check(a.size() == CombineLabRep.TAPS, "three marks")
			check(a[0].x >= CombineLabRep.TAP_AFTER, "the first mark is after 1 s: %.2f" % a[0].x)
			for i in range(1, a.size()):
				check(a[i].x - a[i - 1].y >= CombineLabRep.TAP_GAP - 0.001, "marks kept apart: %s" % [a])
			check(a[-1].y <= secs - CombineLabRep.TAP_TAIL + 0.001, "all before the reload ends: %s / %.1f" % [a, secs])
	check(CombineLabRep.make_marks(1, 3.2) != CombineLabRep.make_marks(2, 3.2), "a different seed moves them")


func test_a_missed_mark_does_not_block_the_next() -> void:
	var r := CombineLabRep.new(5)
	r.start()
	var guard := 0
	while not (r.is_live() and r.task() == &"reload") and guard < 5000:
		guard += 1
		r.advance(DT)
	var m := r.reload_start(CombineLabRep.MIN_RELOAD)
	check(m.size() == 3, "three marks drawn")
	r.marks.assign([Vector2(1.0, 1.2), Vector2(1.6, 1.8), Vector2(2.1, 2.3)])
	var late := r.reload_tap(1.7)
	check(r.taps[0] == 0.0, "skipping mark 1 is a miss")
	check(int(late["index"]) == 1 and float(late["quality"]) == 1.0, "the press scores on mark 2")
	r.reload_tap(2.2)
	check(r.taps[2] == 1.0 and r.taps_done(), "mark 3 still scores clean")
	r.reload_done()
	check(r.perfect == 0 and r.reload_taps[0][0] == 0.0, "not a perfect reload")
	var s := CombineScoring.score_task(&"reload", {"taps": [[1.0, 1.0, 1.0]], "reloads": 1, "hits": 0})
	var p := CombineScoring.score_task(&"reload", {"taps": [[0.0, 1.0, 1.0]], "reloads": 1, "hits": 0})
	check(float(s["score"]) > float(p["score"]), "all three clean outscores two")
	check(str(s["detail"]).begins_with("3 / 3 marks"), "the scout card counts marks: %s" % s["detail"])


func test_combine_grouping_lift_is_rating_driven() -> void:
	var mid := FpsDrill.standard_stats({Stats.GROUPING: CombineRangeSlice.COMBINE_GROUPING})
	check(CombineRangeSlice.cone_mult(mid) < 0.55, "a mid prospect's cone is about halved: %.2f" % CombineRangeSlice.cone_mult(mid))
	check(CombineRangeSlice.cone_mult({Stats.GROUPING: 99}) < CombineRangeSlice.cone_mult(mid), "99 grouping is tighter still")
	check(CombineRangeSlice.cone_mult({Stats.GROUPING: 30}) > CombineRangeSlice.cone_mult(mid), "a poor grouper is wider")
	var s := _slice()
	var w := s.body.weapon
	var base := FpsWeapon.compute_spread(w.def, s.body.stats, 50.0, 0.0, 0.0, false, false)
	check(w.current_spread(50.0) < base * 0.6, "the player's 50 m cone is tighter: %.4f vs %.4f" % [w.current_spread(50.0), base])
	check(int(s.body.stats[Stats.GROUPING]) == CombineRangeSlice.COMBINE_GROUPING, "he carries the Combine grouping")
	s.free()


func test_rep_is_seeded() -> void:
	var a := _run_rep(CombineLabRep.new(11), false).filter(func(e): return e["type"] == "pop")
	var b := _run_rep(CombineLabRep.new(11), false).filter(func(e): return e["type"] == "pop")
	check(a.size() > 0 and a == b, "same seed, same pop-ups")


func _sway_live(sd := 1) -> CombineLabRep:
	var r := CombineLabRep.new(sd)
	r.start()
	r.task_index = 2
	r.phase = CombineLabRep.Phase.CALL
	r.advance(CombineLabRep.CALL_SECS + 0.01)
	return r


func _hold_to(r: CombineLabRep, ph: StringName) -> void:
	var guard := 0
	while r.breath_phase() != ph and guard < 600:
		guard += 1
		r.breathe(DT, true)


func test_plate_credit_steady_unsteady_miss() -> void:
	var r := _sway_live()
	check(r.is_live() and r.task() == &"sway", "plate 1 live")
	r.breathe(DT, true)
	check(r.breath_phase() == &"settle", "a fresh hold settles first")
	r.plate_shot(0.05, true)
	check(r.plates[0]["credit"] == CombineLabRep.UNSTEADY_CREDIT and not r.plates[0]["steady"], "a hit while settling: half")
	check(r.refilling(), "the shot breathes him out")
	r.advance(CombineLabRep.REST_SECS + 0.01)
	while r.refilling():
		r.breathe(DT, true)
	_hold_to(r, &"steady")
	r.plate_shot(0.05, true)
	check(r.plates[1]["credit"] == 1.0 and r.plates[1]["steady"], "a hit in the green: full credit")
	r.advance(CombineLabRep.REST_SECS + 0.01)
	r.plate_shot(2.0, false)
	check(r.plates[2]["credit"] == 0.0 and r.plate_rings == 2, "a miss: nothing")
	var sc := CombineScoring.score_task(&"sway", r.raws()[&"sway"])
	check(str(sc["detail"]) == "1 of 3 steady hits · 1 unsteady", "the scout card: %s" % sc["detail"])
	var best := CombineScoring.score_task(&"sway", {"plates": [{"credit": 1.0}, {"credit": 1.0}, {"credit": 1.0}]})
	check(float(best["score"]) > float(sc["score"]), "three steady outscores one")


func test_plate_times_out_as_a_miss() -> void:
	var r := _sway_live()
	var ev := r.advance(CombineLabRep.PLATE_CAP + 0.01)
	check(ev.any(func(e): return e["type"] == "plate_end" and e["phase"] == &"timeout"), "no shot in time: a miss")


func test_breath_timeline_settle_steady_shake_out() -> void:
	var r := CombineLabRep.new(1)
	check(r.breath_phase() == &"breathing" and r.steady_mult() == 1.0, "breathing: no help")
	r.breathe(DT, true)
	check(r.breath_phase() == &"settle", "holding: settle")
	_hold_to(r, &"steady")
	check(absf(r.hold_t - CombineLabRep.SETTLE) < 0.05, "steady from 1 s")
	check(r.steady_mult() < 1.0 and r.steady_mult() < FpsSwayDrill.STEADY_WINDED, "steady is the steadiest")
	check(r.steady_left() > 2.0, "about 2.5 s of steady")
	_hold_to(r, &"shaking")
	check(absf(r.hold_t - CombineLabRep.STEADY_END) < 0.05, "shaking from 3.5 s")
	_hold_to(r, &"out")
	check(r.breathless and r.refilling(), "out of breath at 4.5 s")
	var t := 0.0
	while r.refilling():
		r.breathe(DT, true)   # Shift does nothing while he recovers
		t += DT
	check(absf(t - CombineLabRep.OUT_SECS) < 0.05 and r.breath_phase() == &"breathing", "out for 1.5 s: %.2f" % t)
	_hold_to(r, &"steady")
	r.breathe(DT, false)
	check(r.refilling() and r.breath_cursor() > 0.0, "letting go breathes back in")


# --- The lab room ------------------------------------------------------------------------------------------------

func test_lab_room_has_its_props() -> void:
	var s := _slice()
	check(s.lab.props != null, "the lab props are built")
	check(s.lab.trolley() != null and s.lab.paper() != null and s.lab.steel() != null, "trolley, paper and steel")
	var bench := s.anchor2("bench", &"lab")
	var paper := s.lab.paper().global_position
	check(absf(Vector2(paper.x, paper.z).distance_to(bench) - CombineLabRep.BENCH_M) < 0.6,
		"the paper hangs 15 m from the bench")
	var steel := s.lab.steel().global_position
	check(absf(Vector2(steel.x, steel.z).distance_to(s.anchor2("kneel_spot", &"lab")) - CombineLabRep.PLATE_M) < 0.6,
		"the steel stands 25 m from the barricade")
	check(s.lab.popups.size() == CombineLabRep.SLOTS, "three pop-ups across the reload bay")
	check(s.facility.station_node(&"lab").find_children("*", "Label3D", true, false).size() <= 2,
		"no floating 3D text in the lab (signs only)")
	s.free()


# --- The lab in the slice ----------------------------------------------------------------------------------------

func _slice() -> CombineRangeSlice:
	var s := CombineRangeSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineRangeSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


## Through the lab's approach card and the rack: armed, past the briefing beat.
func _enter_lab(s: CombineRangeSlice) -> void:
	var g := s.anchor2("entry_gate", &"lab")
	s.teleport(g + CombineStations.inward(g) * 1.5)
	s.tick(DT)
	check(s.approach_station() == &"lab" and s.hud.approach.title_label.text == "WEAPONS LAB", "the lab's approach card")
	check(s.approach_enter(false) and s.station == &"lab", "E enters the lab")
	check(s.facility.door_closed(&"lab"), "the lab doors seal")
	_tick(s, CombineRangeSlice.BEAT_SECS + DT)
	check(s.hud.checklist.row_texts[0] == "Enter the lab", "the lab's steps")
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.0))
	s.tick(DT)
	check(s.interact() and s.mode == CombineRangeSlice.Mode.RACK, "E at the lab's arms rack")
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(s.body.armed and s.objectives.current_step() == &"reload", "armed: the reload bay is next")


## Drives the lab rep to the card: hits each pop-up, a perfect active reload each time, five tight shots a string,
## sends each group back, walks to each mark, and rings each plate on the cue. Returns the steps seen.
func _play_lab(s: CombineRangeSlice) -> Dictionary:
	var seen := {"steps": [], "reveal_held": false, "group_shown": false, "kneel": false, "reload_bar": false,
		"perfect_pips": 0}
	var lab := s.lab
	var guard := 0
	while s.mode == CombineRangeSlice.Mode.REP and guard < 30000:
		guard += 1
		s.tick(DT)
		var c := s.objectives.current_step()
		if seen["steps"].is_empty() or seen["steps"][-1] != c:
			seen["steps"].append(c)
		var r := lab.rep
		if r == null or r.is_done():
			continue
		if lab.walk_mark() != "":
			s.teleport(s.anchor2(lab.walk_mark(), &"lab"))
			continue
		var w := s.body.weapon
		match r.task():
			&"reload":
				for t in lab.popups:
					if t.up:
						t.take_damage(10.0, {"position": t.global_position + FpsDrillTarget.BULLSEYE})
				if r.is_live() and not w.reloading and r.reloads_done() < FpsReloadDrill.RELOADS:
					w.ammo = 0
					lab._on_shot({})
				if w.reloading:
					seen["reload_bar"] = seen["reload_bar"] or s.hud.lab.visible
					seen["marks_drawn"] = seen.get("marks_drawn", false) or lab.reload_marks().size() == CombineLabRep.TAPS
					var at := w.reload_progress() * w.reload_total
					var nx := r.taps.find(-1.0)
					if nx >= 0 and at > r.marks[nx].x + 0.03 and at < r.marks[nx].y - 0.03:
						w.reload_tap()
						seen["perfect_pips"] = lab.pips.count("perfect")
			&"grouping":
				if r.is_live() and r.group_fired < CombineLabRep.GROUP_SHOTS:
					var pp := lab.paper()
					var k := r.group_fired
					lab._on_shot({"collider": pp, "position": pp.to_global(Vector3(0.005 * k, 0.004 * k, 0.0))})
				if r.is_revealing():
					seen["reveal_held"] = s.body.camera_hold
					seen["group_shown"] = s.hud.lab.group_shown()
					check(s.interact(), "E sends the paper back")
			&"sway":
				seen["kneel"] = seen["kneel"] or s.body.hold_kneel
				s.body.script_input = {"breath": not r.refilling()}   # Shift: hold, fire in the green
				var st0 := lab.steel().global_position
				s.body.look_at_point(Vector3(st0.x, CombineStations.LAB_PLATE_Y, st0.z))
				seen["aim"] = minf(float(seen.get("aim", 99.0)), lab.aim_error())
				if r.is_live():
					seen["breath_card"] = seen.get("breath_card", false) or s.hud.lab.breath_card.visible
					seen["how"] = seen.get("how", false) or s.hud.lab.how_card.visible
				if r.is_live() and r.breath_phase() == &"steady":
					var st := lab.steel()
					lab._on_shot({"collider": st, "position": Vector3(st.global_position.x, CombineStations.LAB_PLATE_Y,
						st.global_position.z)})
	s.body.script_input = {}
	seen["steps"].append(s.objectives.current_step())
	return seen


func test_lab_rep_runs_the_u_and_records_a_try() -> void:
	var s := _slice()
	_enter_lab(s)
	s.teleport(s.anchor2("reload_bay"))
	s.tick(DT)
	check(s.prompt_text().begins_with("E  Start rep 1"), "the reload-bay mark offers rep 1: %s" % s.prompt_text())
	check(s.day.tries_left(CombineLabStation.DAY_ID) == 3, "no try spent yet")
	check(s.interact() and s.mode == CombineRangeSlice.Mode.REP and s.lab.is_running(), "E starts the lab rep")
	check(s.day.is_live(CombineLabStation.DAY_ID), "the coach's first call spends the try")
	check(s.body.lock_movement and not s.body.fire_gate.call(), "pinned on the bay, no firing during the call")
	var seen := _play_lab(s)
	check(seen["steps"] == [&"reload", &"grouping", &"sway", &"return"], "the steps tick off live: %s" % [seen["steps"]])
	check(seen["reload_bar"] and seen.get("marks_drawn", false) and seen["perfect_pips"] == FpsReloadDrill.RELOADS,
		"the active-reload bar with three marks, five perfects")
	check(seen["reveal_held"] and seen["group_shown"], "the camera holds on the paper and the group card shows")
	check(seen["kneel"], "he kneels at the barricade")
	check(float(seen.get("aim", 99.0)) < FpsSwayDrill.RING, "aimed at the plate, the ring is in: %.2f" % float(seen.get("aim", 99.0)))
	check(seen.get("breath_card", false) and seen.get("how", false), "the breath card and the how-to card show")
	check(s.lab.plate_pips == ["steady", "steady", "steady"], "three steady hits: %s" % [s.lab.plate_pips])
	check(s.mode == CombineRangeSlice.Mode.CARD and s.card != null, "the scout card follows")
	check(s.last_reps.map(func(r): return r["stat"]) == [Stats.RELOAD, Stats.GROUPING, Stats.SWAY], "three stat rows")
	for r in s.last_reps:
		check(float(r["score"]) > 60.0, "a clean rep scores well (%s %.1f)" % [r["stat"], float(r["score"])])
	check(s.day.tries_left(CombineLabStation.DAY_ID) == 2, "one try used")
	check(s.day.runs(CombineLabStation.DAY_ID)[0]["state"] == "done", "try 1 is done")
	var board := s.facility.jumbotron().board
	var mine: Array = board.rows.filter(func(r): return r["is_player"])
	check(mine.size() == 1 and mine[0]["per_station"].has(CombineLabStation.DAY_ID), "the jumbotron has his lab score")
	check(not s.body.hold_kneel and not s.body.camera_hold, "back on his feet, camera his own")
	s.card.concourse_pressed.emit()
	s.teleport(s.anchor2("return_rack") + Vector2(0, 1.8))
	s.tick(DT)
	check(s.prompt_text() == "E  Return rifle", "the lab's return rack: %s" % s.prompt_text())
	s.interact()
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(not s.body.armed and not s.facility.door_closed(&"lab") and s.objectives.active == &"", "racked: the doors open")
	s.free()


func test_lab_abort_after_the_call_forfeits_and_resets() -> void:
	var s := _slice()
	_enter_lab(s)
	s.teleport(s.anchor2("reload_bay"))
	s.interact()
	_tick(s, CombineLabRep.CALL_SECS + 1.5)
	check(s.lab.rep.is_live(), "the reload bay is live")
	s.set_paused(true)
	check(s.hud.pause_cost.text.contains("costs try 1"), "the menu says the abort costs the try: %s" % s.hud.pause_cost.text)
	s.abort_rep()
	check(s.lab.rep == null and not s.lab.is_running(), "the lab rep is gone")
	check(s.day.runs(CombineLabStation.DAY_ID)[0]["state"] == "forfeit", "try 1 forfeited")
	check(s.lab.popups.all(func(t): return not t.up), "the pop-ups are down")
	check(s.in_concourse() and not s.body.armed and not s.facility.door_closed(&"lab"), "back in the concourse, unarmed")
	check(not s.lab.prospects_out, "the prospects go back to their drill")
	s.free()


func test_lab_kit_is_reset_outside_the_reload_bay() -> void:
	var s := _slice()
	_enter_lab(s)
	s.teleport(s.anchor2("reload_bay"))
	s.interact()
	_tick(s, CombineLabRep.CALL_SECS + 0.2)
	check(s.body.reload_enabled and s.body.weapon.mag_size() == FpsReloadDrill.MAG, "three-round mags in the bay")
	s.abort_rep()
	check(s.body.weapon.mag_size() == 999 and is_equal_approx(s.body.weapon.sway_mult, 1.0), "the range kit is back")
	s.free()
