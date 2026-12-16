extends SceneTree
## The career Combine Center (CombineCenter): the walkable facility opens in the Range scene; a station another
## scene runs is swapped in at his spot (sharing the one CombineDay) and entered; the check-out desk opens the
## check-out card; leaving sims every untried drill to an average-to-below-average mark and the Combine finalizes.
## Run: godot --headless --path . --script res://tests/career_combine_center_tests.gd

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


func _center() -> CombineCenter:
	var c := CombineCenter.new()
	c.soldier = CombineRangeSlice.default_soldier()
	c.combine = Combine.make(&"marksman", c.soldier.age)
	c.manual = true
	c.spawn_npcs = false
	root.add_child(c)
	return c


func _tick(c: CombineCenter, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		c.tick(DT)


func test_opens_in_the_range_scene_in_the_concourse() -> void:
	var c := _center()
	check(c.slice is CombineRangeSlice, "the Range scene hosts the concourse")
	check(c.slice.get("day") == c.day, "the scene shares the Center's day")
	check(c.slice.objectives.active == &"", "in the concourse")
	c.queue_free()


func test_a_station_in_another_scene_is_swapped_in_at_his_spot() -> void:
	var c := _center()
	var first: Node3D = c.slice
	var e: Vector2 = c.slice.anchor2("entry_gate", &"gauntlet")
	c.slice.teleport(e + CombineStations.inward(e) * 1.5)
	var spot: Vector2 = c.slice.pos2()
	check(c.slice.approach_station() == &"gauntlet", "the gauntlet approach card is up")
	check(c.slice.approach_enter(false), "E at the gauntlet routes")
	await process_frame
	check(c.slice is CombineGauntletSlice, "the Gauntlet scene is live")
	check(c.slice != first and (not is_instance_valid(first) or first.is_queued_for_deletion()), "the Range scene is gone")
	check(c.slice.get("day") == c.day, "same CombineDay across the swap")
	check(c.slice.objectives.active == &"gauntlet", "entered the gauntlet")
	check(c.slice.pos2().distance_to(spot) < 6.0, "he stays where he was (near the gauntlet entry)")
	c.queue_free()


func test_check_out_desk_opens_the_card() -> void:
	var c := _center()
	c.slice.teleport(c.slice.anchor2("check_in", &"concourse"), 0.0)
	_tick(c, 0.2)
	check(c.at_desk(), "at the desk")
	check(c.slice.hud.prompt_text() == CombineCenter.DESK_PROMPT, "the desk prompt shows: %s" % c.slice.hud.prompt_text())
	c._on_interact()
	check(c.checkout.visible, "E opens the check-out card")
	check(not c.slice.body.controls_enabled, "he's held while it's up")
	check(c.checkout_text().contains("Weapons Lab"), "the card lists what will be simmed")
	c.show_checkout(false)
	check(c.slice.body.controls_enabled, "Keep going hands control back")
	c.slice.teleport(c.slice.anchor2("player_spawn", &"concourse") + Vector2(0, -4), 0.0)
	check(not c.at_desk(), "away from the desk no prompt")
	c.queue_free()


func test_leaving_sims_every_untried_drill_low_and_finalizes() -> void:
	var c := _center()
	var tries_before := {}
	for st in CombineScoring.STATION_ORDER:
		tries_before[st] = c.day.tries_left(st)
	var got := {"simmed": []}
	c.left.connect(func(simmed: Array) -> void: got["simmed"] = simmed)
	var simmed := c.leave()
	check((got["simmed"] as Array).size() == 16 and simmed.size() == 16, "every drill simmed and signalled: %d" % simmed.size())
	var lo := pow(CombineDay.SIM_SHARE.x, 1.0 / Combine.CURVE) - 0.0001
	var hi := pow(CombineDay.SIM_SHARE.y, 1.0 / Combine.CURVE) + 0.0001
	for t in simmed:
		var v := float(c.combine.best[t["stat"]])
		check(v >= lo and v <= hi, "%s simmed in the band: %f" % [t["stat"], v])
	for st in CombineScoring.STATION_ORDER:
		check(c.day.tries_left(st) == tries_before[st], "no tries spent at %s" % st)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	c.combine.finalize(c.soldier, rng)
	check(int(c.soldier.stats.get(Stats.SHORT_ACC, 0)) > 0, "finalized into ratings")
	c.queue_free()


func test_leaving_is_deterministic() -> void:
	var a := _center()
	var b := _center()
	a.leave()
	b.leave()
	check(a.combine.best == b.combine.best, "same seed, same simmed marks")
	a.queue_free()
	b.queue_free()
