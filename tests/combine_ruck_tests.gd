extends SceneTree
## Combine 2.0 station 4, the Ruck Track: the lap logic (CombineRuckRep), its own 3 tries (a CombineDay sub-station of
## the Gauntlet: a ruck lap never spends a Gauntlet try, its score still feeds ENDURANCE), the outer perimeter wall, and
## the station flow in CombineRangeSlice (approach card, sealed doors, the toe line countdown, GO spends the try, the
## scripted lap, the scout card, Abort rep, the back lane out) on the real PilotBody stamina, unarmed, and the second wind
## (the green band on the stamina meter: a hit is 3 s of free sprint, a miss a cooldown; the band seeded per lap).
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


## The pace verdict is his projected lap time against the other prospects' lap times at this Combine (quartiles).
func test_verdict_is_projected_time_against_the_field() -> void:
	var d := CombineDay.make(Combine.make(&"marksman", 21), 7, "You", 12)
	var times := d.field.ruck_times()
	check(times.size() == 12, "a lap time per prospect (%d)" % times.size())
	for i in times.size():
		check(times[i] > 0.0 and times[i] <= CombineRuckRep.MAX_SECS, "time %d in range (%.1f)" % [i, times[i]])
		if i > 0:
			check(times[i] >= times[i - 1], "fastest first")
	var a := CombineField.ruck_secs_for_score(float(CombineScoring.ruck({"dist": 676.0, "secs": 130.0})["score"]) * 100.0)
	check(absf(a - 130.0) < 1.5, "a score maps back to its lap time (%.1f)" % a)
	var field: Array[float] = [100.0, 110.0, 120.0, 130.0, 140.0, 150.0, 160.0, 170.0]
	check(CombineRuckRep.field_band(field, 105.0) == &"elite", "top quarter: elite")
	check(CombineRuckRep.field_band(field, 125.0) == &"par", "top half: par")
	check(CombineRuckRep.field_band(field, 165.0) == &"below", "bottom half: below par")
	check(CombineRuckRep.field_place(field, 125.0) == 4, "3 faster: 4th (%d)" % CombineRuckRep.field_place(field, 125.0))
	check(CombineRuckRep.field_band([] as Array[float], 125.0) == &"", "no field, no verdict")
	var live := CombineRuckRep.new()
	live.start()
	var dist := 0.0
	for i in int(30.0 / DT):
		if live.is_live():
			dist += 6.0 * DT
		live.advance(DT, CombineRuckRep.lap_point(dist))
	check(absf(live.projected_secs() - 676.0 / 6.0) < 4.0, "at 6 m/s he's projected about 112.7 s (%.1f)" % live.projected_secs())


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
	check(day.station_score(&"ruck") >= 0.0, "the lap posts a Ruck score")
	check(day.station_score(&"gauntlet") == -1.0, "a lap posts no Gauntlet score")
	day.begin_rep(&"gauntlet")
	day.forfeit_rep(&"gauntlet")
	check(day.tries_left(&"ruck") == Combine.TRIES - 1, "a Gauntlet try doesn't use up a ruck try")
	check(day.tries_left(&"gauntlet") == Combine.TRIES - 1, "the Gauntlet's own try is spent")
	day.record_rep(&"ruck", {&"ruck": {"dist": 676.0, "secs": 110.0, "lap": 676.0}}, true)
	check(day.tries_left(&"ruck") == Combine.TRIES - 1, "practice uses no try")


func test_ruck_is_its_own_board_station() -> void:
	var day := _day()
	day.record_rep(&"ruck", {&"ruck": {"dist": 676.0, "secs": 110.0, "lap": 676.0}})
	day.record_rep(&"gauntlet", {&"dash": {"secs": 5.5}})
	var expect := CombineScoring.to_100(float(day.combine.best[Stats.SPEED]) / 3.0)
	check(is_equal_approx(day.station_score(&"gauntlet"), expect),
		"the Gauntlet is its dash, cones and sled only: %s vs %s" % [day.station_score(&"gauntlet"), expect])
	var per: Dictionary = day.player_row()["per_station"]
	check(per.has(&"ruck") and per.has(&"gauntlet") and per.size() == 2, "ruck and Gauntlet are separate columns: %s" % [per])
	check(CombineBoard.columns_for([day.player_row()]).has(&"ruck"), "the board shows a RUCK column")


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


## On the line, through the count, live at the start of the first straight.
func _live_lap(s: CombineRangeSlice) -> void:
	_to_ruck_gate(s)
	_tick(s, DT)
	s.approach_enter(false)
	_tick(s, 1.0)
	s.teleport(s.ruck.toe2(), 0.0)
	_tick(s, DT)
	s.interact()
	_tick(s, 3.6)
	s.teleport(Vector2(-3, -80), PI * 0.5)


func test_band_rolls_where_the_tank_is_heading() -> void:
	var rng := RandomNumberGenerator.new()
	for i in 200:
		rng.seed = i
		var any := CombineRuckStation.roll_wind(rng, -1.0)
		check(any.x >= CombineRuckStation.WIND_SPAN.x and any.y <= CombineRuckStation.WIND_SPAN.y + 0.001, "in the span")
		check(is_equal_approx(any.y - any.x, CombineRuckStation.WIND_WIDTH), "the band's width")
		check(CombineRuckStation.roll_wind(rng, 0.7, -1).y < 0.7, "draining: below him")
		check(CombineRuckStation.roll_wind(rng, 0.3, 1).x > 0.3, "refilling: above him")
		check(CombineRuckStation.roll_wind(rng, 0.05, 0).y <= 0.27, "gassed: by the 25% unlock")
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 42
	b.seed = 42
	check(CombineRuckStation.roll_wind(a, -1.0) == CombineRuckStation.roll_wind(b, -1.0), "seeded: the same band")


func test_second_wind_hit_sprints_free_for_three_seconds() -> void:
	var s := _slice()
	_live_lap(s)
	var r := s.ruck
	check(r.rep.is_live(), "live")
	check(r.hud.state.get("wind", Vector2.ZERO) == r.wind and r.hud.state.get("wind_key", "") == "E / A",
		"the band and its key are on the meter")
	# Drained into the band and gassed: the hit lifts the lock and holds the tank where it is.
	r.wind = Vector2(0.1, 0.24)
	s.body.stamina = s.body.move["stamina_max"] * 0.15
	s.body._stamina_locked = true
	var held := s.body.stamina
	check(s.interact(), "E on a live lap is the second wind")
	check(r.wind_t == CombineRuckStation.WIND_SECS and r.wind_hits == 1, "a hit: 3 s of second wind")
	s.body.script_input = {"move": Vector2(0, -1), "sprint": true}
	_tick(s, 1.0)
	check(s.body.sprinting and not s.body._stamina_locked, "sprinting, ungassed")
	check(is_equal_approx(s.body.stamina, held), "the tank doesn't drain (%.1f vs %.1f)" % [s.body.stamina, held])
	check(s.ruck.hud.state["wind_t"] > 0.0 and s.ruck.hud.state["wind_hit"], "the HUD counts it down")
	check(not r.second_wind(), "a press during the wind does nothing")
	check(r.wind_hits == 1 and r.wind_misses == 0, "nor counts")
	_tick(s, 2.2)
	check(r.wind_t == 0.0 and r.wind_cd > 0.0, "over after 3 s, then the band re-arms")
	check(s.body.stamina < held, "draining again")
	_tick(s, CombineRuckStation.WIND_REARM)
	check(r.wind_cd == 0.0 and r.wind != Vector2(0.1, 0.24), "back at a new spot")
	s.body.script_input = {}
	s.queue_free()


func test_second_wind_miss_cools_down_and_moves() -> void:
	var s := _slice()
	_live_lap(s)
	var r := s.ruck
	r.wind = Vector2(0.3, 0.44)
	s.body.stamina = s.body.move["stamina_max"] * 0.9
	check(not r.second_wind(), "out of the band: a miss")
	check(r.wind_misses == 1 and r.wind_t == 0.0 and r.wind_cd == CombineRuckStation.WIND_COOLDOWN, "the 2 s cooldown")
	s.body.stamina = s.body.move["stamina_max"] * 0.35
	check(not r.second_wind() and r.wind_misses == 1, "mashing in the cooldown does nothing, even in the band")
	_tick(s, CombineRuckStation.WIND_COOLDOWN + 0.1)
	check(r.wind_cd == 0.0 and r.wind != Vector2(0.3, 0.44), "after the cooldown the band moves")
	s.queue_free()


func test_second_wind_band_seeded_per_lap() -> void:
	var s := _slice()
	var r := s.ruck
	r.reset_wind(("ruck_wind_%d_%d" % [1, 0]).hash())
	var first := r.wind
	r.reset_wind(("ruck_wind_%d_%d" % [1, 0]).hash())
	check(r.wind == first, "the same lap seed: the same band")
	r.reset_wind(("ruck_wind_%d_%d" % [2, 1]).hash())
	var other := r.wind
	r.reset_wind(("ruck_wind_%d_%d" % [3, 2]).hash())
	check(r.wind != first or other != first, "other laps: other bands")
	check(r.wind_hits == 0 and r.wind_t == 0.0 and r.wind_cd == 0.0, "a fresh lap starts clean")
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
