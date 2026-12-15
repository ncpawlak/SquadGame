extends SceneTree
## Combine 2.0 station 4, the Ruck Track: the lap logic (CombineRuckRep), its own 3 tries (a CombineDay sub-station of
## the Gauntlet: a ruck lap never spends a Gauntlet try, its score still feeds ENDURANCE), the outer perimeter wall, and
## the station flow in CombineRangeSlice (approach card, sealed doors, the toe line countdown, GO spends the try, the
## scripted lap, the scout card, Abort rep, the back lane out) on the real PilotBody stamina, unarmed.
## Run: godot --headless --path . --script res://tests/combine_ruck_tests.gd   (ONLY=test_a,test_b for a subset)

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


func _slice() -> CombineRangeSlice:
	var s := CombineRangeSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineRangeSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


## Runs `r` round the lap at `speed` m/s from the line (after the count). Returns every event.
func _run_lap(r: CombineRuckRep, speed: float, upto := INF) -> Array[Dictionary]:
	var all: Array[Dictionary] = r.start()
	var d := 0.0
	var guard := 0
	while not r.is_done() and guard < 100000:
		guard += 1
		if r.is_live():
			d = minf(d + speed * DT, upto)
		var at := CombineRuckRep.lap_point(d) if d < CombineRuckRep.lap_length() else Vector2(-0.5, -80)
		all.append_array(r.advance(DT, at))
		if upto < INF and d >= upto and r.is_live():
			all.append_array(r.stop())
	return all


func _types(events: Array[Dictionary]) -> Array:
	return events.map(func(e: Dictionary) -> String: return e["type"])


func _day() -> CombineDay:
	return CombineDay.make(Combine.make(&"marksman", 21), 7, "You", 4)


# --- The lap ----------------------------------------------------------------------------------------------------------

func test_lap_geometry() -> void:
	check(is_equal_approx(CombineRuckRep.lap_length(), 676.0), "lap is 676 m, got %.1f" % CombineRuckRep.lap_length())
	check(is_equal_approx(CombineRuckRep.lap_length(), CombineScoring.RUCK_LAP), "lap matches the scoring lap")
	var want := [83.0, 243.0, 421.0, 581.0]
	for i in 4:
		check(is_equal_approx(CombineRuckRep.corner_dist(i), want[i]), "corner %d at %.0f m" % [i + 1, want[i]])
	check(CombineRuckRep.lap_point(0.0).is_equal_approx(CombineRuckRep.PATH[0]), "the lap starts on the line")
	check(CombineRuckRep.lap_point(676.0).is_equal_approx(CombineRuckRep.PATH[0]), "and ends where it started")
	check(CombineRuckRep.par_pace() < CombineRuckRep.elite_pace(), "par is slower than elite")


func test_lap_countdown_splits_and_finish() -> void:
	var r := CombineRuckRep.new()
	var ev := _run_lap(r, 6.0)
	var types := _types(ev)
	check(types.slice(0, 4) == ["count", "count", "count", "go"], "3-2-1-GO first, got %s" % [types.slice(0, 4)])
	check(types.count("split") == 4, "a split per corner, got %d" % types.count("split"))
	check(types[-1] == "done" and bool(ev[-1]["finished"]), "the lap finishes")
	check(r.finished and is_equal_approx(r.distance(), 676.0), "full distance")
	check(absf(r.secs - 676.0 / 6.0) < 1.5, "about 112.7 s at 6 m/s, got %.1f" % r.secs)
	check(r.splits.size() == 5, "four corners and the finish split")
	var raw: Dictionary = r.raws()[&"ruck"]
	check(is_equal_approx(float(raw["dist"]), 676.0) and float(raw["secs"]) > 100.0, "the raw for the scoring core")


func test_lap_partial_and_off_lane() -> void:
	var r := CombineRuckRep.new()
	_run_lap(r, 6.0, 200.0)
	check(r.is_done() and not r.finished, "stopped short: done, unfinished")
	check(absf(r.distance() - 200.0) < 4.0, "the share covered counts (~200 m), got %.1f" % r.distance())
	var full := CombineScoring.ruck({"dist": 676.0, "secs": 120.0, "lap": 676.0})
	var part := CombineScoring.ruck({"dist": r.distance(), "secs": 120.0, "lap": 676.0})
	check(float(part["score"]) < float(full["score"]), "a partial lap scores less than the full lap")
	# Cutting across the infield gets nothing.
	var c := CombineRuckRep.new()
	c.start()
	c.advance(3.1, Vector2(0, -80))
	check(c.is_live(), "live after the count")
	c.advance(DT, Vector2(-40, 0))
	c.advance(DT, Vector2(95, 80))
	check(c.distance() < 1.0, "the infield shortcut gives no progress, got %.1f" % c.distance())


# --- Tries: the ruck's own three -------------------------------------------------------------------------------------

func test_ruck_has_its_own_tries() -> void:
	var day := _day()
	check(day.tries_left(&"ruck") == Combine.TRIES and day.tries_left(&"gauntlet") == Combine.TRIES, "3 each to start")
	check(day.begin_rep(&"ruck"), "GO spends a ruck try")
	var reps := day.record_rep(&"ruck", {&"ruck": {"dist": 676.0, "secs": 125.0, "lap": 676.0}})
	check(reps.size() == 1 and reps[0]["stat"] == Stats.ENDURANCE, "one ENDURANCE rep")
	check(day.tries_left(&"ruck") == Combine.TRIES - 1, "a ruck try used")
	check(day.tries_left(&"gauntlet") == Combine.TRIES, "a ruck lap doesn't use up a Gauntlet try")
	check(day.station_score(&"gauntlet") >= 0.0, "the ruck's score feeds the Gauntlet")
	day.begin_rep(&"gauntlet")
	day.forfeit_rep(&"gauntlet")
	check(day.tries_left(&"ruck") == Combine.TRIES - 1, "a Gauntlet try doesn't use up a ruck try")
	check(day.tries_left(&"gauntlet") == Combine.TRIES - 1, "the Gauntlet's own try is spent")
	day.record_rep(&"ruck", {&"ruck": {"dist": 676.0, "secs": 110.0, "lap": 676.0}}, true)
	check(day.tries_left(&"ruck") == Combine.TRIES - 1, "practice uses no try")


func test_outer_wall() -> void:
	check(CombineStations.TRACK_OUTER_WALL_H >= 3.0, "the outer wall is a real wall (not the rail)")
	var f := CombineFacility.create(false, false, false)
	root.add_child(f)
	await process_frame
	var space := f.get_world_3d().direct_space_state
	# Out past the west straight at chest height: the wall stops a ray before the open ground.
	var q := PhysicsRayQueryParameters3D.create(Vector3(-83, 2.5, 0), Vector3(-120, 2.5, 0))
	var hit := space.intersect_ray(q)
	check(not hit.is_empty() and float(hit["position"].x) > -90.0, "a wall just outside the track, got %s" % [hit])
	f.queue_free()


# --- The station in the slice -------------------------------------------------------------------------------------

func _to_ruck_gate(s: CombineRangeSlice) -> void:
	var e := s.anchor2("entry_gate", &"ruck")
	s.teleport(e - CombineStations.inward(e) * -1.5)


func test_enter_ruck_unarmed_doors_seal() -> void:
	var s := _slice()
	_to_ruck_gate(s)
	_tick(s, DT)
	check(s.approach_station() == &"ruck", "the approach card is the ruck's, got %s" % s.approach_station())
	check(s.approach_enter(false), "E enters")
	check(s.ruck.owns() and s.objectives.active == &"ruck", "the ruck is active")
	check(s.facility.door_closed(&"ruck"), "the doors seal")
	check(not s.body.armed, "unarmed")
	check(s.day.tries_left(&"ruck") == Combine.TRIES, "entering is free")
	_tick(s, 1.0)
	check(s.hud.briefing.visible, "the coach briefs him")
	check(s.objectives.current_step() == &"toe", "next: the toe line")
	s.queue_free()


func test_lap_flow_spends_try_and_shows_card() -> void:
	var s := _slice()
	_to_ruck_gate(s)
	_tick(s, DT)
	s.approach_enter(false)
	_tick(s, 1.0)
	s.teleport(s.ruck.toe2(), 0.0)
	_tick(s, DT)
	check(s.prompt_text().begins_with("E  Start lap"), "the toe line prompt, got '%s'" % s.prompt_text())
	check(s.interact(), "E on the line starts the count")
	check(s.body.lock_movement, "pinned for the count")
	_tick(s, 1.5)
	check(s.day.tries_left(&"ruck") == Combine.TRIES, "no try during the count")
	_tick(s, 2.0)
	check(s.ruck.rep.is_live() and not s.body.lock_movement, "GO frees him")
	check(s.day.tries_left(&"ruck") == Combine.TRIES - 1, "GO spends the try")
	check(s.ruck.hud.visible and s.ruck.hud.state.get("live", false), "the lap HUD is live")
	# Real movement on the stamina system: sprint west down the first straight.
	s.teleport(Vector2(-3, -80), PI * 0.5)
	var full := s.body.stamina
	s.body.script_input = {"move": Vector2(0, -1), "sprint": true}
	_tick(s, 4.0)
	s.body.script_input = {}
	check(s.ruck.rep.distance() > 15.0, "sprinting covers ground, got %.1f m" % s.ruck.rep.distance())
	check(s.body.stamina < full, "and drains stamina")
	# Scripted rest of the lap.
	var d := s.ruck.rep.distance()
	var guard := 0
	while s.ruck.mode == CombineRuckStation.Mode.RUN and guard < 20000:
		guard += 1
		d += 6.0 * DT
		s.teleport(CombineRuckRep.lap_point(d) if d < 676.0 else Vector2(-0.5, -80))
		s.tick(DT)
	check(s.ruck.mode == CombineRuckStation.Mode.CARD and s.ruck.card != null, "the scout card shows")
	check(s.ruck.last_reps.size() == 1 and s.ruck.last_reps[0]["stat"] == Stats.ENDURANCE, "one ENDURANCE rep")
	check(s.ruck.card.again_button != null and s.ruck.card.again_button.text == "Ruck again (2 left)", "Ruck again (2 left)")
	check(s.day.tries_left(&"gauntlet") == Combine.TRIES, "no Gauntlet try spent")
	check(s.objectives.is_done(&"finish"), "the finish step ticked")
	check(s.ruck.step_bests().has(&"corner_1"), "splits on the steps widget")
	# Back to concourse: the doors open and the back lane walks him out.
	s.ruck.leave_track()
	check(not s.facility.door_closed(&"ruck"), "the doors open")
	s.teleport(Vector2(0, 0))
	_tick(s, DT)
	check(not s.ruck.owns() and s.objectives.active == &"", "out in the concourse: done")
	s.queue_free()


func test_abort_before_go_is_free_after_forfeits() -> void:
	var s := _slice()
	_to_ruck_gate(s)
	_tick(s, DT)
	s.approach_enter(false)
	_tick(s, 1.0)
	s.teleport(s.ruck.toe2(), 0.0)
	s.interact()
	_tick(s, 1.0)
	check(s.ruck.pause_cost().begins_with("Free"), "free before GO")
	s.abort_rep()
	check(s.day.tries_left(&"ruck") == Combine.TRIES, "abort before GO costs nothing")
	check(not s.ruck.owns() and s.in_concourse(), "back in the concourse")
	_to_ruck_gate(s)
	_tick(s, DT)
	s.approach_enter(false)
	_tick(s, 1.0)
	s.teleport(s.ruck.toe2(), 0.0)
	s.interact()
	_tick(s, 3.5)
	check(s.day.is_live(&"ruck"), "live after GO")
	check(s.ruck.pause_cost().begins_with("The lap is live"), "pause says it costs the try")
	s.abort_rep()
	check(s.day.tries_left(&"ruck") == Combine.TRIES - 1, "abort after GO forfeits the try")
	check(s.day.runs(&"ruck")[0]["state"] == "forfeit", "logged as forfeit")
	s.queue_free()


func test_hold_e_practice_uses_no_try() -> void:
	var s := _slice()
	_to_ruck_gate(s)
	_tick(s, DT)
	s.approach_enter(true)
	check(s.objectives.practice, "practice")
	_tick(s, 1.0)
	s.teleport(s.ruck.toe2(), 0.0)
	check(s.prompt_text() == "E  Practice lap (unscored)", "practice prompt, got '%s'" % s.prompt_text())
	s.interact()
	_tick(s, 3.5)
	check(s.day.tries_left(&"ruck") == Combine.TRIES, "practice: GO spends nothing")
	s.queue_free()


func test_range_station_unaffected() -> void:
	var s := _slice()
	check(not s.ruck.owns(), "the ruck is idle at the start")
	var e := s.anchor2("entry_gate")
	s.teleport(e - CombineStations.inward(e) * -1.5)
	_tick(s, DT)
	check(s.approach_station() == &"range", "the range card still works")
	check(s.approach_enter(false) and s.objectives.active == &"range" and not s.ruck.owns(), "the range enters")
	s.queue_free()
