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
	c.slice.teleport(c.slice.anchor2("check_out", &"concourse") + Vector2(0, CombineStations.KIOSK_HALF + 0.6), 0.0)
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


## The check-out kiosk is a square of desks in the middle of the concourse: he can check out at any side of it, under
## the big icon, and no longer at the old desk by the Shoot House.
func test_check_out_kiosk_in_the_middle_from_every_side() -> void:
	var c := _center()
	var k: Vector2 = c.slice.anchor2("check_out", &"concourse")
	check(k.length() < 6.0, "the kiosk is in the middle of the concourse (%s)" % k)
	for d: Vector2 in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
		c.slice.teleport(k + d * (CombineStations.KIOSK_HALF + 0.5), 0.0)
		_tick(c, 0.1)
		check(c.at_desk(), "at the desk on side %s" % d)
		c._on_interact()
		check(c.checkout.visible, "E on side %s opens the check-out card" % d)
		c.show_checkout(false)
	c.slice.teleport(Vector2(-12, 14), 0.0)
	check(not c.at_desk(), "nothing at the old desk spot by the Shoot House")
	var icon := c.get_node_or_null("CheckOutIcon") as Sprite3D
	check(icon != null and icon.texture != null, "a big icon hangs over the kiosk")
	if icon != null:
		check(Vector2(icon.position.x, icon.position.z).distance_to(k) < 0.01 and icon.position.y > 4.0,
			"right over it, high up (%s)" % icon.position)
		check(icon.billboard == BaseMaterial3D.BILLBOARD_ENABLED and icon.pixel_size * icon.texture.get_width() >= 2.0,
			"billboarded and at least 2 m across")
	var staff: Array = c.slice.facility.npc_anchors(CombineStations.ROLE_STANDING_SCOUT).filter(
		func(m): return Vector2(m.global_position.x, m.global_position.z).distance_to(k) < CombineStations.KIOSK_HALF)
	check(staff.size() == 4, "a staffer behind each desk (%d)" % staff.size())
	c.queue_free()


## He can run everywhere in the Combine: stamina only runs down on the Ruck Track and in the Gauntlet.
func test_stamina_is_unlimited_except_ruck_and_gauntlet() -> void:
	var c := _center()
	var b = c.slice.body
	var full := float(b.move["stamina_max"])
	b.stamina = 1.0
	b._stamina_locked = true
	_tick(c, 0.1)
	check(is_equal_approx(b.stamina, full) and not b._stamina_locked, "in the concourse it refills (%.1f)" % b.stamina)
	for id in [&"range", &"lab"]:
		c.slice.objectives.begin(id)
		b.stamina = 1.0
		_tick(c, 0.1)
		check(is_equal_approx(b.stamina, full), "at %s it stays full" % id)
	for id in [&"ruck", &"gauntlet"]:
		c.slice.objectives.begin(id)
		b.stamina = 1.0
		_tick(c, 0.1)
		check(b.stamina < full * 0.5, "at %s it's his own (%.1f)" % [id, b.stamina])
	c.slice.objectives.end()
	c.queue_free()


## Once every drill is on the board, the banner says so and everything points at the kiosk.
func test_all_done_sends_him_to_check_out() -> void:
	var c := _center()
	var o: CombineObjectives = c.slice.objectives
	check(not o.concourse_markers(c.slice.facility).any(func(m): return m["id"] == CombineObjectives.CHECK_OUT),
		"no check-out marker while drills are left")
	for r in CombineObjectives.ROWS:
		c.day.begin_rep(r["station"])
	_tick(c, 0.1)
	check(o.all_done(), "every drill has a scored try")
	check(c.slice.hud.toast_text().contains("CHECK OUT"), "a toast says where to go (%s)" % c.slice.hud.toast_text())
	var ms: Array = o.concourse_markers(c.slice.facility)
	var out: Array = ms.filter(func(m): return m["id"] == CombineObjectives.CHECK_OUT)
	check(out.size() == 1 and out[0]["state"] == "tracked" and out[0]["label"] == "CHECK OUT",
		"the tracked marker is CHECK OUT")
	check(ms.filter(func(m): return m["state"] == "tracked").size() == 1, "and it's the only tracked one")
	var k: Vector2 = c.slice.anchor2("check_out", &"concourse")
	var t: Node3D = o.concourse_target(c.slice.facility)
	check(t != null and Vector2(t.global_position.x, t.global_position.z).distance_to(k) < 0.01,
		"the checklist measures to the kiosk")
	check(c.slice.hud.checklist.row_texts.has("Check out at the kiosk"), "the checklist has a check-out row: %s" %
		[c.slice.hud.checklist.row_texts])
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


## Gate `id`'s opening, `depth` m into the station (negative: still in the concourse).
func _at_gate(s: Node3D, id: StringName, depth: float) -> void:
	var e: Vector2 = s.anchor2("entry_gate", id)
	s.teleport(e - CombineStations.inward(e) * depth)


func test_out_of_order_station_shows_its_check_and_carries_across_swaps() -> void:
	var c := _center()
	_at_gate(c.slice, &"gauntlet", -1.5)
	c.slice.approach_enter(false)
	await process_frame
	check(c.slice is CombineGauntletSlice, "the Gauntlet scene is live")
	c.day.begin_rep(&"gauntlet")
	var o: CombineObjectives = c.slice.objectives
	check(o.marker_state(&"gauntlet") == "done", "a scored try in: the gauntlet shows its check (%s)" % o.marker_state(&"gauntlet"))
	o.end()
	check(o.tracked_id() == &"ruck", "done: tracks the next station not yet run (%s)" % o.tracked_id())
	var struck := o.rows().filter(func(r: Dictionary) -> bool: return r["struck"]).map(func(r: Dictionary) -> StringName: return r["id"])
	check(struck == [&"gauntlet"], "only the gauntlet row is struck: %s" % [struck])
	o.track(&"lab")
	c.open(&"hill", true)
	check(c.slice.objectives.tracked_id() == &"lab", "the tracked row survives the swap (%s)" % c.slice.objectives.tracked_id())
	check(c.slice.objectives.marker_state(&"gauntlet") == "done", "the gauntlet check shows in the Hill scene too")
	c.open(&"range", true)
	check(c.slice.objectives.tracked_id() == &"lab", "and back in the Range scene (%s)" % c.slice.objectives.tracked_id())
	c.queue_free()


func test_walking_through_a_gate_starts_nothing() -> void:
	var c := _center()
	for id in [&"range", &"gauntlet", &"ruck", &"lab"]:
		for depth in [-0.3, 0.2, 0.4]:
			_at_gate(c.slice, id, depth)
			_tick(c, 0.2)
			check(c.slice.objectives.active == &"", "%s at %.1f m: not entered" % [id, depth])
			check(c.slice.in_concourse(), "%s at %.1f m: held in the concourse" % [id, depth])
			check(c.slice.approach_station() == id, "%s at %.1f m: its approach card is up (%s)" % [id, depth, c.slice.approach_station()])
	c.open(&"shoot_house", true)
	for id in [&"shoot_house", &"hill"]:
		_at_gate(c.slice, id, 0.3)
		_tick(c, 0.2)
		check(c.slice.objectives.active == &"", "%s (swapped scene): not entered" % id)
		check(c.slice.approach_station() == id, "%s (swapped scene): its approach card is up" % id)
	for st in CombineScoring.STATION_ORDER:
		check(c.day.tries_used(st) == 0, "no try spent at %s" % st)
	c.queue_free()


func test_back_in_after_a_scored_try_starts_at_the_mark_with_a_rifle() -> void:
	var c := _center()
	for id in [&"range", &"shoot_house", &"hill"]:
		c.open(id, false)
		c.day.begin_rep(CombineObjectives.row_def(id)["station"])
		_at_gate(c.slice, id, -1.5)
		check(c.slice.approach_enter(false), "%s: E enters" % id)
		var o: CombineObjectives = c.slice.objectives
		check(o.active == id and o.is_done(&"enter") and o.is_done(&"rifle"), "%s: enter and rifle stay ticked" % id)
		check(c.slice.body.armed, "%s: rifle in hand" % id)
		check(c.slice.pos2().distance_to(c.slice.anchor2("start_mark", id)) < 0.5, "%s: on the start mark" % id)
		check(not c.slice.body.lock_movement, "%s: free to start" % id)
		check(c.day.tries_used(CombineObjectives.row_def(id)["station"]) == 1, "%s: entering spends no try" % id)
	c.queue_free()

func test_back_in_the_gauntlet_or_ruck_after_a_scored_try_starts_at_the_line() -> void:
	var c := _center()
	for id in [&"ruck", &"gauntlet"]:
		c.open(id, false)
		c.day.begin_rep(id)
		_at_gate(c.slice, id, -1.5)
		check(c.slice.approach_enter(false), "%s: E enters" % id)
		check(c.slice.objectives.active == id, "%s: entered" % id)
		var m: Vector2 = c.slice.anchor2("start_mark", id) - (Vector2(2, 0) if id == &"gauntlet" else Vector2.ZERO)
		check(c.slice.pos2().distance_to(m) < 0.5, "%s: at the start line (%s)" % [id, c.slice.pos2()])
		check(not c.slice.body.lock_movement, "%s: free to start" % id)
		check(c.day.tries_used(id) == 1, "%s: entering spends no try" % id)
	c.queue_free()


func test_e_is_always_a_scored_try_and_p_is_practice() -> void:
	PilotInput.ensure_actions()
	for id in [&"range", &"shoot_house"]:
		for use_p in [false, true]:
			var c := _center()
			c.open(id, true)
			_at_gate(c.slice, id, 0.3)
			_tick(c, 0.2)
			c.slice.hud.briefing.visible = false
			check(c.slice.approach_station() == id, "%s: at the approach card" % id)
			check(String(c.slice.objectives.approach(id)["practice_text"]).begins_with("P  "), "%s: the card says P for practice" % id)
			if use_p:
				var ev := InputEventAction.new()
				ev.action = &"combine_practice"
				ev.pressed = true
				c.slice._input(ev)
			else:
				c.slice._on_interact()
			_tick(c, 0.1)
			var o: CombineObjectives = c.slice.objectives
			check(o.active == id, "%s (%s): entered at once, no hold" % [id, "P" if use_p else "E"])
			check(o.practice == use_p, "%s: %s" % [id, "P is practice" if use_p else "E is scored, however long it is held"])
			c.queue_free()
