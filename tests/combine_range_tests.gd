extends SceneTree
## Combine 2.0 Range vertical slice: the rep sequencer (CombineRangeRep), the player's kit (CombineKit) and the slice
## scene (CombineRangeSlice): the racks arm and disarm him, the booth rep records a try through CombineDay, practice uses
## none, the jumbotron and scout card follow, and the facility HUD flow (approach card, sealed doors, live steps, the
## try spent at range hot, Abort rep, the x/3 checklist and markers).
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
	s.tick(DT)
	check(s.hud.checklist.mode == "day" and s.hud.checklist.row_texts[0].contains("Marksmanship Range")
		and s.hud.checklist.row_texts[0].ends_with("0/3"), "the checklist shows the Range at 0/3: %s" % [s.hud.checklist.row_texts])
	check(s.targets.size() == 3 and s.targets[0].size() == 3, "3 pop-ups per row on his lane")
	s.free()


func test_racks_arm_and_disarm() -> void:
	var s := _slice()
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	s.tick(DT)
	check(s.mode == CombineRangeSlice.Mode.ROAM, "walking past the rack does nothing on its own")
	check(s.prompt_text() == "E  Pick up rifle", "the rack prompts E Pick up rifle: %s" % s.prompt_text())
	check(s.interact() and s.mode == CombineRangeSlice.Mode.RACK, "E at the arms rack starts the pickup")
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
	_tick(s, 0.1 + CombineRangeSlice.RACK_SWAP_SLACK + 0.05)
	check(s.body.armed, "armed once his hands reach the rack")
	var g := s.body.actor.model as GltfSoldierModel
	check(g != null and g.current_clip() == CombineRangeSlice.RACK_CLIP and g.rig_targets().x == 0.0,
		"the rack clip carries the rifle in the right hand: no two-hand IK fighting the clip's arms")
	check(s.rack_rifles[0].filter(func(r): return r.visible).size() == CombineRangeSlice.RACK_RIFLES - 1,
		"he took a rifle off the rack")
	_tick(s, CombineRangeSlice.RACK_SECS)
	check(s.body.armed and s.mode == CombineRangeSlice.Mode.ROAM, "armed after the pickup")
	check(not s.body.lock_movement, "free to walk again")
	s.teleport(s.anchor2("return_rack") + Vector2(0, -2.0))
	s.tick(DT)
	check(s.prompt_text() == "E  Return rifle", "the return rack prompts E Return rifle")
	check(s.interact() and s.mode == CombineRangeSlice.Mode.RACK, "E at the return rack takes the rifle")
	_tick(s, CombineRangeSlice.RACK_SECS + 0.1)
	check(not s.body.armed, "unarmed after the return rack")
	check(s.rack_rifles[1].filter(func(r): return r.visible).size() == 1, "his rifle lies on the return rack")
	# A rifle never leaves the range: walking into the concourse armed checks it back in.
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	s.interact()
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
	s.interact()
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
	var row: Dictionary = s.objectives.rows()[0]
	check(row["used"] == 1 and row["struck"] and row["best"] > 0.0, "the checklist row is struck with his best: %s" % [row])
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


# --- Crosshair: opens with spread and sway, sits where the shot goes ------------------------------------------

## Armed on the mark with a practice rep live, so he can fire.
func _live_on_mark() -> CombineRangeSlice:
	var s := _slice()
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	s.interact()
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	s.teleport(s.anchor2("start_mark"))
	s.tick(DT)
	s.start_rep(true)
	var guard := 0
	while not s.rep.is_live() and guard < 2000:
		guard += 1
		s.tick(DT)
	return s


func test_crosshair_opens_after_firing() -> void:
	var s := _live_on_mark()
	var ch := s.hud.crosshair
	check(ch.visible, "armed on the line, the crosshair shows")
	var w := s.body.weapon
	var rest := ch.gap()
	check(rest > CombineCrosshair.GAP_MIN and rest < 40.0, "at rest it is tight but not clamped: %.1f" % rest)
	var shots := [0]
	s.body.shot_fired.connect(func(_h: Dictionary) -> void: shots[0] += 1)
	s.body.script_input = {"fire": true}
	s.tick(DT)
	s.body.script_input = {}
	check(w.bloom > 0.0, "he fired and the shot blooms the spread")
	var fired := ch.gap()
	check(fired > rest, "the crosshair opens after a shot: %.2f -> %.2f" % [rest, fired])
	_tick(s, 1.0)
	check(shots[0] == 1, "his one round landed (%d)" % shots[0])
	check(is_equal_approx(ch.gap(), rest), "and closes again as the bloom recovers: %.2f" % ch.gap())
	s.free()


func test_crosshair_opens_with_heavy_sway_only_on_screen() -> void:
	var s := _live_on_mark()
	var ch := s.hud.crosshair
	var w := s.body.weapon
	check(is_equal_approx(CombineCrosshair.display_spread(w), w.current_spread(CombineCrosshair.SPREAD_AT)),
		"idle sway adds nothing: standing still the crosshair is the shot cone")
	var rest := ch.gap()
	var cone := w.current_spread(CombineCrosshair.SPREAD_AT)
	w.sway_mult = FpsSwayDrill.SWAY_MULT
	check(ch.gap() > rest + 4.0, "heavy sway opens the crosshair: %.1f -> %.1f" % [rest, ch.gap()])
	check(is_equal_approx(w.current_spread(CombineCrosshair.SPREAD_AT), cone), "the shot cone is unchanged (display only)")
	w.steady = 1.0 / FpsSwayDrill.SWAY_MULT
	check(is_equal_approx(ch.gap(), rest), "a held breath that steadies the sway closes it again")
	s.free()


func test_crosshair_follows_the_aim_offset() -> void:
	var s := _live_on_mark()
	var ch := s.hud.crosshair
	var w := s.body.weapon
	var mid := ch._view() * 0.5
	w.recoil = Vector2(2.0, -1.0)
	var want := mid + FpsHud.aim_to_pixels(w.aim_offset(), s.body.camera.fov, ch._view().y)
	check(ch.aim_point().distance_to(want) < 0.01, "drawn at the centre plus the aim offset")
	check(ch.aim_point().y < mid.y - 10.0, "recoil climb lifts it")
	check(ch.aim_point().x > mid.x + 5.0, "a negative yaw offset moves it right, as the shot goes")
	# The shot line through the drawn point: the aim transform's forward projects onto the crosshair.
	var cam := s.body.camera
	var fwd := -w.aim_transform().basis.z
	var local := cam.global_basis.inverse() * fwd
	var k := ch._view().y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var proj := mid + Vector2(local.x / -local.z, -local.y / -local.z) * k
	check(proj.distance_to(ch.aim_point()) < 1.5, "the shot goes where the crosshair is: %s vs %s" % [proj, ch.aim_point()])
	s.free()


# --- Hit marker: the match marker over the crosshair --------------------------------------------------------

## The first pop-up standing in the live row.
func _up_target(s: CombineRangeSlice) -> FpsDrillTarget:
	var guard := 0
	while guard < 2000:
		guard += 1
		for t in s.targets[s.active_row()]:
			if (t as FpsDrillTarget).up:
				return t
		s.tick(DT)
	return null


## Aims at `at` (ADS, settled) and fires one round. Returns the shot result. His live round leaves the rifle's muzzle,
## and the skeleton (so the muzzle's bone attachment) only poses on a process frame, so it holds the aim over a few.
func _fire_at(s: CombineRangeSlice, at: Vector3) -> Dictionary:
	var shots: Array = []
	var f := func(h: Dictionary) -> void: shots.append(h)
	s.body.shot_fired.connect(f)
	s.body.script_input = {"ads": true}
	_tick(s, 0.6)
	for i in 4:
		s.body.look_at_point(at)
		s.body.drive_actor()
		await process_frame
	s.body.look_at_point(at)
	s.body.weapon.recoil = Vector2.ZERO
	s.body.weapon.bloom = 0.0
	s.body.script_input = {"ads": true, "fire": true}
	s.tick(DT)
	s.body.script_input = {}
	_land(s, shots)
	s.body.shot_fired.disconnect(f)
	return shots[0] if not shots.is_empty() else {}


## Ticks until his live round lands (shot_fired reports it there), at most a second.
func _land(s: CombineRangeSlice, shots: Array) -> void:
	var guard := 0
	while shots.is_empty() and guard < 60:
		guard += 1
		s.tick(DT)


func test_hit_marker_on_a_hit_not_a_miss() -> void:
	var s := _live_on_mark()
	var m := s.hud.crosshair.marker
	var t := _up_target(s)
	check(t != null, "a target is up")
	t.sticky = true   # stays up when hit: a hit that is not a kill
	var miss := await _fire_at(s, t.global_position + FpsDrillTarget.BULLSEYE + Vector3(3.0, 0, 0))
	check(miss.get("fired", false) and miss.get("target", null) == null, "the wide shot hits nothing damageable")
	check(not m.active(), "a miss shows no hit marker")
	var hit := await _fire_at(s, t.global_position + FpsDrillTarget.BULLSEYE)
	check(hit.get("target", null) == t, "the aimed shot hits the target: %s" % hit.get("target", null))
	check(m.active() and not m.kill and not m.head and m.color == FpsHitMarker.BODY, "a body hit shows the white marker")
	check(is_equal_approx(m.t, FpsHitMarker.HIT_S), "for the match marker's time")
	m.tick(FpsHitMarker.HIT_S)
	check(not m.active(), "and fades")
	s.free()


func test_hit_marker_kill_variant_when_the_target_drops() -> void:
	var s := _live_on_mark()
	var m := s.hud.crosshair.marker
	var t := _up_target(s)
	var hit := await _fire_at(s, t.global_position + FpsDrillTarget.BULLSEYE)
	check(hit.get("target", null) == t and not t.up, "the shot drops the pop-up")
	check(hit.get("killed", false), "the shot result says it dropped it")
	check(m.active() and m.kill and m.color == FpsHitMarker.KILL, "a drop shows the red kill marker")
	check(is_equal_approx(m.t, FpsHitMarker.KILL_S), "held for the match kill time")
	s.free()


func test_hit_marker_matches_the_match_hud() -> void:
	# The career match HUD and the Combine crosshair draw the same marker.
	var hud := PilotHud.new()
	hud.hit_marker(true, false)
	check(hud.marker.active() and hud.marker.color == FpsHitMarker.HEAD, "PilotHud: a headshot is the gold marker")
	hud.hit_marker(false, true)
	check(hud.marker.color == FpsHitMarker.KILL and is_equal_approx(hud.marker.t, FpsHitMarker.KILL_S), "and a kill the red one")
	hud.free()
	var ch := CombineCrosshair.new()
	ch.hit_marker(true, false)
	check(ch.marker.color == FpsHitMarker.HEAD, "a station-resolved headshot is gold too")
	check(not FpsHitMarker.new().shot({"fired": true, "hit": true, "target": null}), "a wall hit is not a hit")
	ch.free()


# --- Facility flow: approach, doors, steps, try at range hot, abort -----------------------------------------

## Through the approach card's E: inside the Range, doors sealed, past the short beat.
func _enter(s: CombineRangeSlice, practice := false) -> void:
	s.teleport(s.anchor2("entry_gate") + CombineStations.inward(s.anchor2("entry_gate")) * 1.5)
	s.tick(DT)
	check(s.approach_station() == &"range", "the approach card shows at the Range entry")
	s.approach_enter(practice)
	_tick(s, CombineRangeSlice.BEAT_SECS + DT)


func test_approach_card_and_doors() -> void:
	var s := _slice()
	s.teleport(s.anchor2("entry_gate") + CombineStations.inward(s.anchor2("entry_gate")) * 1.5)
	s.tick(DT)
	check(s.hud.approach.visible and s.hud.approach.title_label.text == "MARKSMANSHIP RANGE", "the approach card is up")
	check(s.hud.approach.enter_prompt != null and not s.hud.approach.badge_label.visible, "E Enter, not yet completed")
	check(s.objectives.approach(&"range")["enter_text"].contains("try 1 of 3"), "entering uses try 1 of 3")
	check(s.approach_enter(false), "E enters the Range")
	check(s.facility.door_closed(&"range") and s.mode == CombineRangeSlice.Mode.BEAT, "the doors seal behind him")
	check(s.day.tries_left(&"range") == 3, "entering spends no try")
	_tick(s, CombineRangeSlice.BEAT_SECS + DT)
	check(s.mode == CombineRangeSlice.Mode.ROAM and s.hud.briefing.visible, "after the beat the RO briefs him")
	check(not s.hud.approach.visible, "the approach card is gone inside")
	check(s.hud.checklist.mode == "steps" and s.hud.checklist.row_texts[0] == "Enter the range", "the steps replace the checklist")
	s.free()
	# Another station: its card shows but it is not built yet.
	var t := _slice()
	t.teleport(t.anchor2("entry_gate", &"gauntlet") + CombineStations.inward(t.anchor2("entry_gate", &"gauntlet")) * 1.5)
	t.tick(DT)
	check(t.approach_station() == &"gauntlet" and t.hud.approach.visible, "every station has an approach card")
	check(not t.approach_enter(false) and t.objectives.active == &"", "the gauntlet is not built yet")
	t.free()


func test_steps_tick_in_order_and_doors_reopen() -> void:
	var s := _slice()
	_enter(s)
	check(s.objectives.current_step() == &"rifle", "first: the rifle")
	check(s.marker_list().size() == 1 and s.marker_list()[0]["id"] == &"rifle", "the rack gets the marker")
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 2.4))
	s.interact()
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(s.objectives.current_step() == &"booth", "then the booth")
	s.teleport(s.anchor2("start_mark"))
	s.tick(DT)
	check(s.objectives.is_done(&"booth") and s.objectives.current_step() == &"string_1", "on the mark: string 1 next")
	s.interact()
	var seen: Array = []
	while s.mode == CombineRangeSlice.Mode.REP:
		s.tick(DT)
		var c := s.objectives.current_step()
		if seen.is_empty() or seen[-1] != c:
			seen.append(c)
	check(seen == [&"string_1", &"string_2", &"string_3", &"return"], "strings tick off live: %s" % [seen])
	s.card.concourse_pressed.emit()
	s.teleport(s.anchor2("return_rack") + Vector2(0, -2.0))
	s.tick(DT)
	check(s.facility.door_closed(&"range"), "doors stay sealed until the rifle is back")
	s.interact()
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(not s.facility.door_closed(&"range") and s.objectives.active == &"", "the rifle racked, the doors open")
	s.tick(DT)
	check(s.hud.checklist.mode == "day", "back to the COMBINE DAY checklist")
	s.free()


func test_try_is_spent_at_range_hot() -> void:
	var s := _slice()
	_enter(s)
	s.teleport(s.anchor2("start_mark"))
	check(s.day.tries_left(&"range") == 3 and not s.day.is_live(&"range"), "no try spent before the call")
	s.start_rep(false)
	check(s.day.tries_left(&"range") == 2 and s.day.is_live(&"range"), "the RO's range-hot call spends the try")
	_play_rep(s, true)
	check(s.day.tries_left(&"range") == 2 and not s.day.is_live(&"range"), "the rep records into that same try")
	check(s.day.runs(&"range")[0]["state"] == "done", "try 1 is done")
	s.free()


func test_abort_before_hot_is_free() -> void:
	var s := _slice()
	_enter(s)
	s.set_paused(true)
	check(s.hud.is_paused() and s.hud.pause_cost.text.begins_with("Free"), "pause: abort is free before range hot")
	s.abort_rep()
	check(s.day.tries_left(&"range") == 3, "no try used")
	check(s.in_concourse() and not s.body.armed and s.objectives.active == &"", "back in the concourse, unarmed")
	check(not s.facility.door_closed(&"range") and not s.hud.is_paused(), "doors open, menu closed")
	s.free()


func test_abort_after_hot_costs_the_try() -> void:
	var s := _slice()
	_enter(s)
	s.start_rep(false)
	_play_rep(s, true)
	var best := s.day.station_score(&"range")
	s.card.again_pressed.emit()
	_tick(s, 0.5)
	check(s.day.is_live(&"range"), "try 2 is live")
	s.set_paused(true)
	var at := s.rep.now
	_tick(s, 1.0)
	check(s.rep.now == at, "the rep is frozen while paused")
	check(s.hud.pause_cost.text.contains("costs try 2"), "the menu says the abort costs the try")
	s.abort_rep()
	check(s.day.tries_left(&"range") == 1, "the aborted try is gone")
	check(s.day.station_score(&"range") == best, "the best is unchanged")
	check(s.day.runs(&"range")[1]["state"] == "forfeit", "try 2 is forfeited")
	check(s.rack_rifles[0].filter(func(r): return r.visible).size() == CombineRangeSlice.RACK_RIFLES, "rifle back on the rack")
	var card := s.objectives.approach(&"range")
	check(card["runs"][0]["best"] and card["completed"], "the approach card stars try 1 and says completed")
	s.free()


func test_checklist_shows_attempts_and_markers() -> void:
	var s := _slice()
	s.tick(DT)
	for t in s.hud.checklist.row_texts:
		check(t.ends_with("/3"), "every row shows x/3: %s" % t)
	var badges := s.marker_list().map(func(m): return m["badge"])
	var rows := s.hud.checklist.row_texts.map(func(t: String): return t.get_slice(" ", 0))
	check(badges == ["1", "2", "3", "4", "5", "6"] and rows == badges,
		"stations numbered 1-6 with no gaps, the same on the checklist and the markers: %s / %s" % [rows, badges])
	check(s.hud.checklist.row_texts[3].begins_with("4  Ruck Track"), "the Ruck Track is number 4")
	var states := s.marker_list().map(func(m): return m["state"])
	check(states.size() == CombineObjectives.ROWS.size() and states[0] == "tracked" and states.count("tracked") == 1,
		"one marker per station, the Range tracked: %s" % [states])
	s.start_rep(false)
	_play_rep(s, false)
	s.leave_booth()
	s.objectives.end()
	s.teleport(Vector2.ZERO)
	s.tick(DT)
	check(s.hud.checklist.row_texts[0].ends_with("1/3"), "struck, still showing 1/3: %s" % s.hud.checklist.row_texts[0])
	check(s.objectives.tracked_id() == &"lab", "done: the next station not yet run is tracked")
	s.tick(DT)
	var m := s.marker_list()
	check(m[0]["state"] == "done" and m[1]["state"] == "tracked", "done Range gets a check, the Lab is tracked")
	for i in 2:
		s.start_rep(false)
		_play_rep(s, false)
	var a := s.objectives.approach(&"range")
	check(a["practice_only"] and a["enter_text"] == "", "no tries left: practice only")
	s.free()