extends SceneTree
## Combine 2.0 Range vertical slice: the rep sequencer (CombineRangeRep), the player's kit (CombineKit) and the slice
## scene (CombineRangeSlice): the racks arm and disarm him, the booth rep records a try through CombineDay, practice uses
## none, and the boards, jumbotron and scout card follow.
## Run: godot --headless --path . --script res://tests/combine_range_tests.gd   (ONLY=test_a,test_b for a subset)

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


## Runs a rep to the end, hitting every target the moment it pops when `shoot`. Returns the events in order.
func _run_rep(r: CombineRangeRep, shoot: bool) -> Array[Dictionary]:
	var all: Array[Dictionary] = r.start()
	var guard := 0
	while not r.is_done() and guard < 10000:
		guard += 1
		var ev := r.advance(DT)
		all.append_array(ev)
		if shoot:
			for e in ev:
				if e["type"] == "pop":
					r.hit(int(e["slot"]), 1.0)
	return all


func _slice() -> CombineRangeSlice:
	var s := CombineRangeSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineRangeSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


## Plays the booth rep to the scout card, shooting each target on the bullseye as it pops when `shoot`.
func _play_rep(s: CombineRangeSlice, shoot: bool) -> Array:
	var rows_seen: Array[int] = []
	var guard := 0
	while s.mode == CombineRangeSlice.Mode.REP and guard < 10000:
		guard += 1
		s.tick(DT)
		if s.rep != null and s.rep.is_live() and (rows_seen.is_empty() or rows_seen[-1] != s.active_row()):
			rows_seen.append(s.active_row())
		if shoot and s.rep != null:
			for row in s.targets:
				for t in row:
					var tg := t as FpsDrillTarget
					if tg.up:
						tg.take_damage(10.0, {"position": tg.global_position + FpsDrillTarget.BULLSEYE})
	return rows_seen


# --- CombineRangeRep ---------------------------------------------------------------------------------------

func test_rep_runs_three_strings_in_row_order() -> void:
	var r := CombineRangeRep.new(5)
	var ev := _run_rep(r, false)
	var calls := ev.filter(func(e): return e["type"] == "call")
	check(calls.size() == 3, "one RO call per string")
	check(calls.map(func(e): return e["row_m"]) == [10, 25, 50], "rows go 10 m, 25 m, 50 m")
	check(calls.map(func(e): return e["task"]) == [&"range_10", &"range_25", &"range_50"], "one task per string")
	for i in 3:
		var pops := ev.filter(func(e): return e["type"] == "pop" and e["string"] == i)
		check(pops.size() == CombineScoring.RANGE_TARGETS, "string %d pops %d targets" % [i, CombineScoring.RANGE_TARGETS])
	# Nothing pops before its string goes live: every pop sits between that string's start and end.
	var live := -1
	for e in ev:
		match e["type"]:
			"string_start":
				live = e["string"]
			"string_end":
				live = -1
			"pop":
				check(e["string"] == live, "pop only while its string is live")
	check(ev[-1]["type"] == "done" and r.is_done(), "the rep ends with done")
	check(r.raws().keys() == [&"range_10", &"range_25", &"range_50"], "one raw per task")


func test_rep_hits_score_and_misses_do_not() -> void:
	var clean := CombineRangeRep.new(9)
	_run_rep(clean, true)
	var miss := CombineRangeRep.new(9)
	_run_rep(miss, false)
	for t in CombineRangeRep.TASKS:
		check(clean.raws()[t]["hits"].size() == CombineScoring.RANGE_TARGETS, "%s: every pop hit" % t)
		check(miss.raws()[t]["hits"].is_empty(), "%s: no hits" % t)
	for sc in clean.string_scores():
		check(sc > 0.9, "instant bullseyes score near the top (%.2f)" % sc)
	for sc in miss.string_scores():
		check(sc == 0.0, "no hits score 0")
	check(not miss.hit(0, 1.0), "no hit counts once the rep is done")


func test_rep_is_seeded() -> void:
	var a := CombineRangeRep.new(3)
	var b := CombineRangeRep.new(3)
	var c := CombineRangeRep.new(4)
	check(_run_rep(a, false) == _run_rep(b, false), "same seed, same rep")
	check(_run_rep(CombineRangeRep.new(3), false) != _run_rep(c, false), "another seed, another schedule")


func test_rep_rejects_hits_outside_live() -> void:
	var r := CombineRangeRep.new(1)
	r.start()
	check(not r.is_live() and not r.hit(0, 1.0), "no hits during the RO's call")
	while not r.is_live():
		r.advance(DT)
	check(r.up_slots().is_empty() and not r.hit(0, 1.0), "no hit before a target pops")


# --- CombineKit --------------------------------------------------------------------------------------------

func test_kit_is_combine_kit_with_his_face() -> void:
	var s := CombineRangeSlice.default_soldier()
	var l := CombineKit.player_loadout(s)
	var own := SoldierLook3D.loadout_for(s)
	for id in CombineKit.PARTS:
		check(l.part_ids().has(StringName(id)), "wears %s" % id)
	for id in CombineRecruitLook.GEAR:
		check(id.begins_with("pants") or id in CombineKit.PARTS, "shares the recruits' %s" % id)
	check(l.part_in(&"legs") != &"", "wears pants")
	check(l.part_in(&"face") == own.part_in(&"face"), "keeps his own head")
	check(l.part_ids().size() <= CombineKit.PARTS.size() + 3, "only the kit, his pants, head and facial hair: %s" % [l.part_ids()])


# --- The slice ---------------------------------------------------------------------------------------------

func test_slice_starts_unarmed_in_the_concourse() -> void:
	var s := _slice()
	check(s.in_concourse(), "spawns in the concourse")
	check(not s.body.armed, "walks the concourse unarmed")
	check(not s.body.fire_gate.call(), "cannot fire off the line")
	check(s.facility.jumbotron() != null, "the jumbotron screen is live")
	check(s.facility.board_label(&"range").text.contains("TRIES 3/3"), "the station board shows 3 tries")
	check(s.targets.size() == 3 and s.targets[0].size() == 3, "3 pop-ups per row on his lane")
	s.free()


func test_racks_arm_and_disarm() -> void:
	var s := _slice()
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	s.tick(DT)
	check(s.mode == CombineRangeSlice.Mode.RACK, "passing the arms rack starts the pickup")
	check(s.body.lock_movement, "he stands still for the pickup")
	# The low-rack clip: he steps up to the rack face and the rifle changes hands at the hands-low moment (2.0 s of 4.1).
	check(is_equal_approx(CombineRangeSlice.RACK_SECS * CombineRangeSlice.RACK_SWAP * CombineRangeSlice.RACK_RATE, 2.0),
		"the swap is 2.0 s into the clip")
	_tick(s, CombineRangeSlice.RACK_SECS * CombineRangeSlice.RACK_SWAP - 0.1)
	check(not s.body.armed, "still unarmed while bending down")
	check(absf(s.pos2().distance_to(s.anchor2("arms_rack")) - CombineRangeSlice.RACK_STAND) < 0.05,
		"stepped up to the rack")
	check(s.rack_rifles[0].filter(func(r): return r.visible).size() == CombineRangeSlice.RACK_RIFLES,
		"the arms rack is full until the hands-low moment")
	_tick(s, 0.2)
	check(s.body.armed, "armed once his hands reach the rack")
	check(s.rack_rifles[0].filter(func(r): return r.visible).size() == CombineRangeSlice.RACK_RIFLES - 1,
		"he took a rifle off the rack")
	_tick(s, CombineRangeSlice.RACK_SECS)
	check(s.body.armed and s.mode == CombineRangeSlice.Mode.ROAM, "armed after the pickup")
	check(not s.body.lock_movement, "free to walk again")
	s.teleport(s.anchor2("return_rack") + Vector2(0, -2.0))
	s.tick(DT)
	check(s.mode == CombineRangeSlice.Mode.RACK, "the return rack takes the rifle")
	_tick(s, CombineRangeSlice.RACK_SECS + 0.1)
	check(not s.body.armed, "unarmed after the return rack")
	check(s.rack_rifles[1].filter(func(r): return r.visible).size() == 1, "his rifle lies on the return rack")
	# A rifle never leaves the range: walking into the concourse armed checks it back in.
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(s.body.armed, "re-armed at the arms rack")
	s.teleport(Vector2(0, 0))
	s.tick(DT)
	check(not s.body.armed, "the concourse disarms him")
	s.free()


func test_mark_needs_a_rifle() -> void:
	var s := _slice()
	s.teleport(s.anchor2("start_mark"))
	check(s.at_mark() and not s.interact(), "E does nothing without a rifle")
	check(s.prompt_text().contains("rifle"), "the prompt sends him to the rack")
	s.free()


func test_booth_rep_records_a_try() -> void:
	var s := _slice()
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	s.teleport(s.anchor2("start_mark"))
	s.tick(DT)
	check(s.prompt_text().begins_with("E  Start rep 1"), "the mark offers rep 1")
	check(s.interact(), "E starts the rep")
	check(s.body.lock_movement, "pinned in the booth")
	check(not s.body.fire_gate.call(), "no firing during the RO's call")
	var rows := _play_rep(s, true)
	check(rows == [0, 1, 2], "lane lights follow the strings: %s" % [rows])
	check(s.mode == CombineRangeSlice.Mode.CARD and s.card != null, "the scout card follows the rep")
	check(s.day.tries_left(&"range") == 2, "a scored rep uses a try")
	check(s.last_reps.size() == 3, "one rep row per task")
	check(s.last_reps.map(func(r): return r["stat"]) == [Stats.SHORT_ACC, Stats.MEDIUM_ACC, Stats.LONG_ACC],
		"strings score SHORT / MEDIUM / LONG accuracy")
	for r in s.last_reps:
		check(float(r["score"]) > 60.0, "bullseyes score well (%s %.1f)" % [r["stat"], float(r["score"])])
		check(not r["practice"], "a scored rep")
	check(s.card.tries_left == 2 and s.card.again_button != null, "the card offers Again (2 left)")
	check(s.facility.board_label(&"range").text.contains("TRIES 2/3"), "the board shows 2 tries")
	check(not s.facility.board_label(&"range").text.contains("BEST  --"), "the board shows his best")
	var board := s.facility.jumbotron().board
	var mine: Array = board.rows.filter(func(r): return r["is_player"])
	check(mine.size() == 1 and mine[0]["per_station"].has(&"range"), "the jumbotron has his range score")
	check(s.active_row() == -1, "the lane lights go out")
	s.free()


func test_practice_uses_no_try() -> void:
	var s := _slice()
	s.teleport(s.anchor2("start_mark"))
	s.start_rep(false)
	_play_rep(s, true)
	var best := s.day.station_score(&"range")
	s.card.practice_pressed.emit()
	check(s.mode == CombineRangeSlice.Mode.REP and s.rep.practice, "Practice runs an unscored rep")
	_play_rep(s, false)
	check(s.day.tries_left(&"range") == 2, "practice leaves the tries")
	check(s.last_reps.size() == 3 and s.last_reps[0]["practice"], "practice rows are marked")
	check(s.day.station_score(&"range") == best, "practice does not touch the best")
	s.card.again_pressed.emit()
	check(s.mode == CombineRangeSlice.Mode.REP and not s.rep.practice, "Again runs a scored rep")
	_play_rep(s, false)
	check(s.day.tries_left(&"range") == 1, "Again uses a try")
	s.free()


func test_out_of_tries_runs_practice() -> void:
	var s := _slice()
	for i in Combine.TRIES:
		s.start_rep(false)
		_play_rep(s, false)
	check(s.day.tries_left(&"range") == 0, "three tries used")
	check(s.card.again_button == null, "no Again once the tries are gone")
	s.leave_booth()
	s.teleport(s.anchor2("start_mark"))
	check(s.prompt_text().contains("Practice"), "the mark offers practice")
	s.start_rep(false)
	check(s.rep.practice, "a rep with no tries left is practice")
	s.free()


func test_back_to_concourse_unpins() -> void:
	var s := _slice()
	s.start_rep(false)
	_play_rep(s, false)
	s.card.concourse_pressed.emit()
	check(s.mode == CombineRangeSlice.Mode.ROAM and s.card == null, "card closed")
	check(not s.body.lock_movement and s.body.controls_enabled, "free to walk to the OUT gate")
	check(s.body.armed, "still carrying the rifle to the return rack")
	s.free()
