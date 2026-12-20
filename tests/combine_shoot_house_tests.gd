extends SceneTree
## Combine 2.0 Shoot House (station 5): the seeded five-room rep (CombineShootHouseRep), its scoring through
## CombineScoring (rooms / colour call / strobe) and the slice (CombineShootHouseSlice): racks, the mark, rooms going
## live as he walks in, doors opening on a clear, the lit-colour room, the instructors' sim rounds, shoot / no-shoot,
## the scout card, the try spent at room 1 and Abort rep.
## Run: godot --headless --path . --script res://tests/combine_shoot_house_tests.gd   (ONLY=test_a,test_b for a subset)

const DT := 1.0 / 30.0
const STATION := &"shoot_house"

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


## Whether the standing target in `slot` is one he should shoot (lit colour in R3, a turned gun in R5).
static func _wanted(r: CombineShootHouseRep, slot: int) -> bool:
	var t := r.standing(slot)
	if t.is_empty():
		return false
	match r.room:
		2:
			return t["colour"] == r.lit
		4:
			return t["kind"] == CombineShootHouseRep.KIND_GUN and t["turned"]
	return true


## Runs the pure rep through every room. `mode`: "clean" shoots only wanted targets, "spray" shoots everything that
## stands, "none" shoots nothing. Returns the events in order.
func _run_rep(r: CombineShootHouseRep, mode: String) -> Array[Dictionary]:
	var all: Array[Dictionary] = r.start()
	var guard := 0
	while not r.is_done() and guard < 20000:
		guard += 1
		if r.next_room() >= 0:
			all.append_array(r.enter_room(r.next_room()))
		all.append_array(r.advance(DT))
		if mode == "none" or not r.is_live():
			continue
		for t in r.live.duplicate():
			if t["up"] and (mode == "spray" or _wanted(r, int(t["slot"]))):
				r.shot()
				all.append_array(r.hit(int(t["slot"])))
	return all


func _types(ev: Array[Dictionary], type: String) -> Array:
	return ev.filter(func(e): return e["type"] == type)


func test_rep_runs_five_rooms_in_order() -> void:
	var r := CombineShootHouseRep.new(7)
	var ev := _run_rep(r, "clean")
	check(r.is_done(), "the rep finishes")
	check(_types(ev, "room_start").map(func(e): return e["room"]) == [0, 1, 2, 3, 4], "rooms start in ring order")
	check(_types(ev, "room_clear").size() == 5 and ev[-1]["type"] == "done", "five clears then done")
	var behind := _types(ev, "pop").filter(func(e): return e["behind"])
	check(behind.size() == 2, "one target behind him in each awareness room")
	check(_types(ev, "fire").size() >= 3, "the R4 instructors fire sim rounds: %d" % _types(ev, "fire").size())
	check(r.r3_rounds.size() == CombineShootHouseRep.R3_ROUNDS, "three colour rounds")
	check(_types(ev, "light").any(func(e): return e["switch"]), "the last colour round switches mid-wave")
	check(_types(ev, "turn").size() > 0, "R5 targets turn")
	for i in [0, 1, 3]:
		var raw := r.room_raw(i)
		check(raw["hits"] == raw["targets"] and raw["targets"] > 0, "room %d cleared: %s" % [i + 1, raw])


func test_rep_waits_for_him_to_walk_in() -> void:
	var r := CombineShootHouseRep.new(3)
	r.start()
	check(r.enter_room(2).is_empty(), "rooms cannot be skipped")
	while r.is_live():
		r.advance(DT)
		for t in r.live.duplicate():
			if t["up"]:
				r.hit(int(t["slot"]))
	check(r.next_room() == 1 and not r.is_live(), "room 1 clear: room 2 waits for him")
	r.advance(5.0)
	check(not r.is_live() and r.room == 0, "nothing runs until he walks in")
	check(r.enter_room(1).size() == 1 and r.is_live(), "walking in starts room 2")


func test_rep_is_seeded() -> void:
	var a := _run_rep(CombineShootHouseRep.new(42), "clean")
	var b := _run_rep(CombineShootHouseRep.new(42), "clean")
	var c := _run_rep(CombineShootHouseRep.new(43), "clean")
	check(str(a) == str(b), "same seed, same house")
	check(str(a) != str(c), "a different seed lays it out differently")


func test_wrong_colour_and_no_shoot_are_penalised() -> void:
	var clean := CombineShootHouseRep.new(11)
	_run_rep(clean, "clean")
	var spray := CombineShootHouseRep.new(11)
	var ev := _run_rep(spray, "spray")
	check(int(clean.results[2]["wrong"]) == 0 and int(spray.results[2]["wrong"]) > 0, "spraying R3 hits wrong colours")
	check(_types(ev, "wrong").size() == int(spray.results[2]["wrong"]), "each wrong colour is an event")
	check(int(clean.room_raw(4)["no_shoot_hits"]) == 0 and int(spray.room_raw(4)["no_shoot_hits"]) > 0,
		"spraying R5 hits unarmed targets")
	var cs := CombineScoring.buddy(clean.raws()[&"buddy"])
	var ss := CombineScoring.buddy(spray.raws()[&"buddy"])
	check(float(cs["score"]) > float(ss["score"]), "colour call: clean %.1f > spray %.1f" % [cs["score"], ss["score"]])
	var cr := CombineScoring.rooms(clean.raws()[&"rooms"])
	var sr := CombineScoring.rooms(spray.raws()[&"rooms"])
	check(float(cr["score"]) > float(sr["score"]), "rooms: clean %.1f > spray %.1f" % [cr["score"], sr["score"]])
	for rd in clean.r3_rounds:
		check(float(rd["reaction"]) >= CombineShootHouseRep.R3_LEAD - 0.01, "reaction is measured from light-on")


func test_raws_score_through_combine_scoring() -> void:
	var good := CombineShootHouseRep.new(5)
	_run_rep(good, "clean")
	var idle := CombineShootHouseRep.new(5)
	_run_rep(idle, "none")
	for task in [&"rooms", &"buddy", &"strobe"]:
		check(good.raws().has(task), "raws carry %s" % task)
	var g := CombineScoring.rooms(good.raws()[&"rooms"])
	var i := CombineScoring.rooms(idle.raws()[&"rooms"])
	check(float(g["score"]) > 0.6 and float(g["score"]) > float(i["score"]), "clearing scores: %.1f vs %.1f" % [g["score"], i["score"]])
	check(float(CombineScoring.buddy(good.raws()[&"buddy"])["score"]) > 0.6, "a clean colour room scores well")
	var st := CombineScoring.strobe(good.raws()[&"strobe"])
	check(float(st["score"]) > 0.5, "steady under the strobes keeps retention: %.1f" % st["score"])
	check(String(CombineScoring.buddy(good.raws()[&"buddy"]).get("detail", "")).contains("react"), "the detail shows reaction")


# --- Slice ---------------------------------------------------------------------------------------------------

func _slice() -> CombineShootHouseSlice:
	var s := CombineShootHouseSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineShootHouseSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


func _enter(s: CombineShootHouseSlice, practice := false) -> void:
	var e := s.anchor2("entry_gate")
	s.teleport(e + CombineStations.inward(e) * 1.5)
	s.tick(DT)
	check(s.approach_station() == STATION, "the approach card shows at the shoot house entry")
	s.approach_enter(practice)
	_tick(s, CombineShootHouseSlice.BEAT_SECS + DT)


func _arm(s: CombineShootHouseSlice) -> void:
	s.teleport(s.anchor2("arms_rack") + Vector2(1.5, 0))
	s.tick(DT)
	check(s.prompt_text() == "E  Pick up rifle", "the arms rack prompts: %s" % s.prompt_text())
	s.interact()
	_tick(s, CombineShootHouseSlice.RACK_SECS + 0.2)
	check(s.body.armed, "armed at the rack")


## Plays the rep from the mark: walks into each room as it opens and shoots (`mode` as in _run_rep) on the bullseye.
## Returns the rooms he was in when each went live.
func _play_rep(s: CombineShootHouseSlice, mode: String) -> Array:
	var seen: Array = []
	var guard := 0
	while s.mode == CombineShootHouseSlice.Mode.REP and guard < 20000:
		guard += 1
		if s.rep.next_room() >= 0:
			s.teleport(s.anchor2("room_%d" % (s.rep.next_room() + 1)))
		s.tick(DT)
		if s.rep == null or not s.rep.is_live():
			continue
		if seen.is_empty() or seen[-1] != s.rep.room:
			seen.append(s.rep.room)
		if mode == "none":
			continue
		for slot in s.props.targets[s.rep.room].size():
			var t := s.props.target(s.rep.room, slot)
			if t.up and (mode == "spray" or _wanted(s.rep, slot)):
				s.body.shot_fired.emit({})
				t.take_damage(10.0, {"position": t.global_position + FpsDrillTarget.BULLSEYE})
	return seen


func test_slice_starts_in_the_concourse() -> void:
	var s := _slice()
	check(s.in_concourse() and not s.body.armed, "unarmed in the concourse")
	check(not s.body.fire_gate.call(), "cannot fire")
	check(s.props.targets.size() == 5, "targets in five rooms")
	for i in 5:
		check(s.props.targets[i].size() == CombineShootHouseRep.SPOTS[i], "room %d has its spots" % (i + 1))
		check(CombineShootHouseProps.room_at(s.anchor2("room_%d" % (i + 1))) == i, "room_%d anchor is in room %d" % [i + 1, i + 1])
	check(s.props.signs.size() == 4, "four colour signs in room 3")
	s.free()


func test_full_house_end_to_end() -> void:
	var s := _slice()
	_enter(s)
	check(s.facility.door_closed(STATION) and s.hud.briefing.visible, "doors sealed and the coach briefs him")
	check(s.objectives.current_step() == &"rifle", "first the rifle")
	_arm(s)
	s.teleport(s.anchor2("start_mark"))
	s.tick(DT)
	check(s.prompt_text().begins_with("E  Start rep 1"), "the mark offers rep 1: %s" % s.prompt_text())
	check(s.day.tries_left(STATION) == 3, "no try spent before room 1")
	check(s.interact() and s.mode == CombineShootHouseSlice.Mode.REP, "E on the mark starts the rep")
	check(s.day.is_live(STATION) and s.day.tries_left(STATION) == 2, "room 1 going live spends the try")
	check(not s.body.lock_movement, "he moves through the house")
	check(s.props.door_open.all(func(o): return not o), "inner doors start shut")
	var lit_seen := {}
	var flinched := [0]
	s.body.damaged.connect(func(_a = null, _b = null): flinched[0] += 1)
	var seen: Array = []
	var guard := 0
	var opened_after: Array = []
	while s.mode == CombineShootHouseSlice.Mode.REP and guard < 20000:
		guard += 1
		if s.rep.next_room() >= 0:
			opened_after.append(s.props.door_open[s.rep.next_room() - 1])
			s.teleport(s.anchor2("room_%d" % (s.rep.next_room() + 1)))
		s.tick(DT)
		if s.rep == null or not s.rep.is_live():
			continue
		if seen.is_empty() or seen[-1] != s.rep.room:
			seen.append(s.rep.room)
			s.tick(DT)
			check(s.house_hud.timer_card.visible, "room %d shows the timer card" % (s.rep.room + 1))
		if s.rep.room == 2 and s.props.lit != &"":
			lit_seen[s.props.lit] = true
			check(s.props.sign_lit(s.props.lit) and s.house_hud.lit_chip.visible, "the lit sign and the LIT chip agree")
		if s.rep.room == 3:
			check(s.house_hud.timer_title.text.contains("ALARM"), "room 4 timer shows the alarm")
		for slot in s.props.targets[s.rep.room].size():
			var t := s.props.target(s.rep.room, slot)
			if t.up and _wanted(s.rep, slot):
				s.body.shot_fired.emit({})
				t.take_damage(10.0, {"position": t.global_position + FpsDrillTarget.BULLSEYE})
	check(seen == [0, 1, 2, 3, 4], "rooms went live as he walked in: %s" % [seen])
	check(opened_after.size() >= 4 and opened_after.all(func(o): return o), "each door opened on the clear")
	check(lit_seen.size() >= 2, "room 3 lit more than one colour: %s" % [lit_seen.keys()])
	check(s.rounds_taken >= 3 and s.body.health == s.body.max_health, "sim rounds hit him (%d) but cost no health" % s.rounds_taken)
	check(s.mode == CombineShootHouseSlice.Mode.CARD and s.card != null, "the scout card follows")
	check(s.last_reps.size() == 3, "three rep rows: rooms, colour call, strobe")
	for r in s.last_reps:
		check(float(r["score"]) > 50.0, "a clean house scores (%s %.1f)" % [r["stat"], float(r["score"])])
	for st in [&"room_1", &"room_2", &"room_3", &"room_4", &"room_5"]:
		check(s.objectives.is_done(st), "%s ticked" % st)
	check(s.objectives.current_step() == &"return", "then the return rack")
	var board := s.facility.jumbotron().board
	var mine: Array = board.rows.filter(func(r): return r["is_player"])
	check(mine.size() == 1 and mine[0]["per_station"].has(STATION), "the jumbotron has his shoot house score")
	s.card.concourse_pressed.emit()
	check(s.mode == CombineShootHouseSlice.Mode.ROAM and s.body.armed, "card closed, still carrying the rifle")
	s.teleport(s.anchor2("return_rack") + Vector2(-1.5, 0))
	s.tick(DT)
	check(s.prompt_text() == "E  Return rifle", "the return rack prompts: %s" % s.prompt_text())
	check(s.facility.door_closed(STATION), "doors sealed until the rifle is back")
	s.interact()
	_tick(s, CombineShootHouseSlice.RACK_SECS + 0.2)
	check(not s.body.armed and not s.facility.door_closed(STATION) and s.objectives.active == &"", "racked: the doors open")
	s.free()


func test_return_rack_waits_for_the_house() -> void:
	var s := _slice()
	_enter(s)
	_arm(s)
	s.teleport(s.anchor2("return_rack") + Vector2(-1.5, 0))
	s.tick(DT)
	check(s.prompt_text() == "", "no return prompt before the house is clear")
	check(s.interact() and s.body.armed and s.mode == CombineShootHouseSlice.Mode.ROAM, "the coach sends him back")
	s.free()


func test_practice_and_again() -> void:
	var s := _slice()
	_enter(s)
	_arm(s)
	s.start_rep(false)
	_play_rep(s, "clean")
	var best := s.day.station_score(STATION)
	s.card.practice_pressed.emit()
	check(s.mode == CombineShootHouseSlice.Mode.REP and s.rep.practice, "Practice runs an unscored rep")
	check(CombineShootHouseProps.room_at(s.pos2()) == 0, "back on the mark in room 1")
	check(s.props.door_open.all(func(o): return not o), "doors shut again")
	_play_rep(s, "none")
	check(s.day.tries_left(STATION) == 2 and s.day.station_score(STATION) == best, "practice keeps tries and best")
	s.card.again_pressed.emit()
	check(not s.rep.practice and s.day.tries_left(STATION) == 1, "Again spends try 2")
	s.free()


func test_spraying_costs_points() -> void:
	var a := _slice()
	_enter(a)
	_arm(a)
	a.start_rep(false)
	_play_rep(a, "clean")
	var clean := a.last_reps.duplicate(true)
	a.free()
	var b := _slice()
	_enter(b)
	_arm(b)
	b.start_rep(false)
	_play_rep(b, "spray")
	check(int(b.rep.results[2]["wrong"]) > 0 and int(b.rep.room_raw(4)["no_shoot_hits"]) > 0, "spraying hit wrong / unarmed")
	for i in clean.size():
		if clean[i]["task"] in [&"rooms", &"buddy"]:
			check(float(clean[i]["score"]) > float(b.last_reps[i]["score"]), "%s: clean beats spray" % clean[i]["task"])
	b.free()


func test_abort_after_room_1_costs_the_try() -> void:
	var s := _slice()
	_enter(s)
	s.set_paused(true)
	check(s.hud.pause_cost.text.begins_with("Free"), "abort is free before room 1")
	s.set_paused(false)
	_arm(s)
	s.start_rep(false)
	_tick(s, 1.5)
	s.set_paused(true)
	var at := s.rep.now
	_tick(s, 1.0)
	check(s.rep.now == at, "frozen while paused")
	check(s.hud.pause_cost.text.contains("costs try 1"), "the menu says it costs the try: %s" % s.hud.pause_cost.text)
	s.abort_rep()
	check(s.day.tries_left(STATION) == 2 and s.day.runs(STATION)[0]["state"] == "forfeit", "try 1 forfeited")
	check(s.in_concourse() and not s.body.armed and not s.facility.door_closed(STATION), "back out, unarmed, doors open")
	check(s.props.targets[0].all(func(t): return not t.up), "targets dropped")
	check(not s.house_hud.timer_card.visible, "the room HUD is gone")
	s.free()


func test_chevrons_point_at_targets_behind() -> void:
	var s := _slice()
	_enter(s)
	_arm(s)
	s.start_rep(false)
	var guard := 0
	while s.rep.live.filter(func(t): return t["up"] and t["behind"]).is_empty() and guard < 600:
		guard += 1
		s.tick(DT)
	s.tick(DT)
	check(s.house_hud.visible_chevrons() >= 1, "a chevron points at the target behind him")
	s.free()


## A real rifle round that drops a room-1 pop-up flashes the red kill marker on the Combine crosshair (#205).
func test_dropping_a_target_shows_the_kill_marker() -> void:
	var s := _slice()
	_enter(s)
	_arm(s)
	s.start_rep(false)
	var guard := 0
	var t: FpsDrillTarget = null
	while t == null and guard < 600:
		guard += 1
		if s.rep.next_room() >= 0:
			s.teleport(s.anchor2("room_%d" % (s.rep.next_room() + 1)))
		s.tick(DT)
		for x: FpsDrillTarget in s.props.targets[0]:
			if s.rep.is_live() and x.up:
				t = x
	check(t != null, "a room 1 target is up")
	if t == null:
		s.free()
		return
	check(not s.hud.crosshair.marker.active(), "no marker before he fires")
	var killed := false
	guard = 0
	while t.up and guard < 30:
		guard += 1
		s.body.look_at_point(t.global_position + FpsDrillTarget.BULLSEYE)
		s.body.drive_actor()
		await process_frame   # his round leaves the muzzle, whose bone attachment only poses on a process frame
		s.body.look_at_point(t.global_position + FpsDrillTarget.BULLSEYE)
		s.body.script_input = {"fire": guard % 2 == 1}
		s.tick(DT)
		if not t.up:
			killed = s.hud.crosshair.marker.active() and s.hud.crosshair.marker.kill
	s.body.script_input = {}
	check(not t.up, "his round dropped the target")
	check(killed and s.hud.crosshair.marker.color == FpsHitMarker.KILL, "the crosshair flashed the red kill marker")
	s.free()


## The shared Combine rifle (CombineKit.arm): full-auto from a fresh 30-round mag at the rack; holding the trigger
## empties it, it stays dry (no auto-reload, no infinite mag) until R, and R brings back a full mag.
func test_house_rifle_is_the_full_auto_combine_rifle() -> void:
	var s := _slice()
	_enter(s)
	_arm(s)
	s.start_rep(false)
	var w := s.body.weapon
	check(w.fire_mode == &"auto" and s.body.reload_enabled and not w.auto_reload, "full-auto, R reloads, no auto-reload")
	check(w.ammo == 30 and w.mag_size() == 30, "a fresh 30-round mag at the start of the rep")
	var guard := 0
	while not s.rep.is_live() and guard < 20000:
		guard += 1
		if s.rep.next_room() >= 0:
			s.teleport(s.anchor2("room_%d" % (s.rep.next_room() + 1)))
		s.tick(DT)
	check(s.rep.is_live(), "room 1 is live")
	s.body.script_input = {"fire": true}
	for i in 30:
		s.tick(DT)
	check(w.ammo <= 25, "holding the trigger keeps firing (%d left)" % w.ammo)
	guard = 0
	while w.ammo > 0 and guard < 300:
		guard += 1
		s.tick(DT)
	for i in 10:
		s.tick(DT)
	s.body.script_input = {}
	check(w.ammo == 0 and not w.reloading, "the mag runs dry and stays dry until he reloads")
	s.body.script_input = {"reload": true}
	s.tick(DT)
	s.body.script_input = {}
	guard = 0
	while w.reloading and guard < 300:
		guard += 1
		s.tick(DT)
	check(w.ammo == 30, "R brings back a full 30-round mag")
	s.free()
## gap (px) and display spread (deg) over the last second.
func _gap_in(s: CombineShootHouseSlice, room: int, secs: float) -> Vector2:
	var guard := 0
	while not (s.rep.room == room and s.rep.is_live()) and guard < 20000:
		guard += 1
		if s.rep.next_room() >= 0:
			s.teleport(s.anchor2("room_%d" % (s.rep.next_room() + 1)))
		s.tick(DT)
		if s.rep.is_live() and s.rep.room != room:
			for slot in s.props.targets[s.rep.room].size():
				var t := s.props.target(s.rep.room, slot)
				if t.up and _wanted(s.rep, slot):
					t.take_damage(10.0, {"position": t.global_position + FpsDrillTarget.BULLSEYE})
	_tick(s, secs - 1.0)
	var sum := Vector2.ZERO
	var n := int(1.0 / DT)
	for i in n:
		s.tick(DT)
		sum += Vector2(s.hud.crosshair.gap(), CombineCrosshair.display_spread(s.body.weapon))
	return sum / float(n)


func test_r4_pressure_opens_the_crosshair() -> void:
	var out := {}
	for composure in [20, 85]:
		var s := _slice()
		s.set_composure(composure)
		_enter(s)
		_arm(s)
		s.start_rep(false)
		var calm := _gap_in(s, 0, 1.2)
		var press := _gap_in(s, 3, 3.0)
		check(s.pressure > 0.9, "R4 pressure is on: %.2f" % s.pressure)
		check(s.body.weapon.suppression > 0.8, "his rifle is suppressed: %.2f" % s.body.weapon.suppression)
		check(press.x > calm.x * 2.0, "composure %d: R4 gap %.0f px vs calm %.0f px" % [composure, press.x, calm.x])
		out[composure] = [calm, press]
		while s.rep.is_live() and s.rep.room == 3:
			s.tick(DT)
		_tick(s, 2.0)
		check(s.pressure < 0.05 and s.body.weapon.sway_mult == 1.0, "pressure lifts after room 4")
		s.free()
	var low: Array = out[20]
	var high: Array = out[85]
	check(low[1].y > high[1].y * 1.8, "low composure opens far wider: %.2f vs %.2f deg" % [low[1].y, high[1].y])
	check(low[1].x > high[1].x, "and the crosshair shows it: %.0f vs %.0f px" % [low[1].x, high[1].x])
	check(absf(low[0].y - high[0].y) < 0.05, "calm, composure changes nothing: %.2f vs %.2f" % [low[0].y, high[0].y])


func test_r4_targets_expire_in_pairs() -> void:
	var r := CombineShootHouseRep.new(9)
	r.start()
	for i in 3:
		while r.is_live():
			r.advance(DT)
			for t in r.live.duplicate():
				if t["up"]:
					r.hit(int(t["slot"]))
		r.enter_room(r.next_room())
	var ev: Array[Dictionary] = []
	var max_up := 0
	while r.is_live():
		ev.append_array(r.advance(DT))
		max_up = maxi(max_up, r.live.filter(func(t): return t["up"]).size())
	check(r.room == 3 and int(r.results[3]["targets"]) == 12, "twelve R4 targets: %d" % int(r.results[3]["targets"]))
	check(max_up >= 2, "they come in pairs")
	check(int(r.results[3]["hits"]) == 0 and _types(ev, "drop").size() == 12, "unshot targets drop as misses")
	check(_types(ev, "burst").size() >= 2, "near-miss bursts: %d" % _types(ev, "burst").size())
	check(r.now < CombineShootHouseRep.R4_LIMIT, "the room clears once they have all dropped")
	var st := CombineScoring.strobe(r.raws()[&"strobe"])
	check(float(st["score"]) < 0.3, "freezing in R4 tanks composure: %.2f" % float(st["score"]))


## Each room's lanes: from just inside its door and from its centre mark to every target spot, carried LANE_PAST beyond.
const LANE_CLEAR := 1.0
const LANE_PAST := 4.0


static func _lane_distance(p: Vector2, from: Vector2, to: Vector2) -> float:
	var d := to - from
	var u := d.normalized()
	var v := p - from
	var along := v.dot(u)
	if along < 0.6 or along > d.length() + LANE_PAST:
		return INF
	return absf(v.cross(u))


func test_instructors_stand_clear_of_every_firing_lane() -> void:
	var st := CombineStations.find(STATION)
	var anchors: Dictionary = st["anchors"]
	var staff := 0
	for n in st["npc"]:
		var p: Vector2 = n["pos"]
		var room := CombineShootHouseProps.room_at(p, 0.0)
		if room < 0 or float(n["extra"].get("y", 0.0)) > 1.0:
			continue
		staff += 1
		var shooters: Array = [CombineShootHouseProps.FACE[room], anchors["room_%d" % (room + 1)]]
		for from: Vector2 in shooters:
			for k in CombineShootHouseProps.SPOT_NAMES[room]:
				var to: Vector2 = anchors[k]
				var dist := _lane_distance(p, from, to)
				check(dist >= LANE_CLEAR, "%s at %s stands in room %d's lane %s -> %s (%.2f m)" % [n["role"], p, room + 1,
					from, k, dist])
	check(staff >= 4, "the coach and three instructors are inside the house: %d" % staff)


## The lane test holds only while the staff's bodies stay on their anchors: no clip of their role may carry the hips
## more than STAFF_DRIFT from the spot (the RO's directing clips walk him ~3 m forward, into the lanes).
const STAFF_DRIFT := 0.3


func test_instructors_hold_their_spots() -> void:
	var st := CombineStations.find(STATION)
	var roles := {}
	for n in st["npc"]:
		if CombineShootHouseProps.room_at(n["pos"], 0.0) >= 0 and float(n["extra"].get("y", 0.0)) <= 1.0:
			roles[n["role"]] = true
	check(roles.keys() == [CombineStations.ROLE_HOUSE_INSTRUCTOR], "house staff are house instructors: %s" % roles.keys())
	var m := GltfSoldierModel.new()
	root.add_child(m)
	var ap := m.animation_player()
	var sk: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
	var hips := sk.find_bone("mixamorig_Hips")
	check(hips >= 0, "the rig has its hips")
	for c in CombineNpcSchedule.clips_of(CombineStations.ROLE_HOUSE_INSTRUCTOR):
		var a := ap.get_animation(c)
		var worst := 0.0
		var t := 0.0
		while t <= a.length:
			ap.play(c)
			ap.seek(t, true)
			var p := sk.get_bone_global_pose(hips).origin * SoldierActor.BODY_SCALE
			worst = maxf(worst, Vector2(p.x, p.z).length())
			t += 0.1
		check(worst <= STAFF_DRIFT, "%s keeps him on his spot (%.2f m)" % [c, worst])
	m.free()


func test_npcs_never_take_a_round() -> void:
	var s := CombineShootHouseSlice.new()
	s.manual = true
	root.add_child(s)
	var npcs := s.get_tree().get_nodes_in_group(CombineFacility.NPC_GROUP)
	check(npcs.size() > 0, "the facility has its NPCs")
	var solid := 0
	for n: Node in npcs:
		solid += n.find_children("*", "CollisionObject3D", true, false).size()
		check(not n.has_method("take_damage"), "%s cannot be damaged" % n.name)
	check(solid == 0, "no NPC has a collider a round could stop on: %d" % solid)
	s.free()


## Where he first sees room 3 from: in the doorway and one step in, at eye height.
const R3_EYES: Array[Vector2] = [Vector2(-5.5, 47), Vector2(-4.5, 47)]
const EYE_Y := 1.6


## Whether segment a -> b passes through the axis-aligned box (centre c, size s).
static func _seg_hits_box(a: Vector3, b: Vector3, c: Vector3, s: Vector3) -> bool:
	var lo := c - s * 0.5
	var hi := c + s * 0.5
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for k in 3:
		if absf(d[k]) < 1e-6:
			if a[k] < lo[k] or a[k] > hi[k]:
				return false
			continue
		var u := (lo[k] - a[k]) / d[k]
		var v := (hi[k] - a[k]) / d[k]
		t0 = maxf(t0, minf(u, v))
		t1 = minf(t1, maxf(u, v))
		if t0 > t1:
			return false
	return true


## The colour face's centre and corners for room 3 target `k`, turned to the room's FACE point as the props build it.
static func _placard_points(p: Vector2) -> Array[Vector3]:
	var d := CombineShootHouseProps.FACE[2] - p
	var basis := Basis(Vector3.UP, atan2(d.x, d.y))
	var o := Vector3(p.x, CombineShootHouseProps.TARGET_Y, p.y)
	var pts: Array[Vector3] = []
	for c in [Vector2.ZERO, Vector2(-0.22, -0.22), Vector2(0.22, -0.22), Vector2(-0.22, 0.22), Vector2(0.22, 0.22)]:
		pts.append(o + basis * Vector3(c.x, 0.62 + c.y, 0.08))
	return pts


func test_r3_colours_are_readable_from_the_door() -> void:
	var st := CombineStations.find(STATION)
	var anchors: Dictionary = st["anchors"]
	var rect: Rect2 = CombineShootHouseProps.ROOM_RECTS[2]
	var props: Array = (st["boxes"] as Array).filter(func(b): return rect.has_point(Vector2(b["pos"].x, b["pos"].z)))
	check(props.size() >= 5, "room 3 still has its cover: %d" % props.size())
	for k in CombineShootHouseProps.SPOT_NAMES[2]:
		var p: Vector2 = anchors[k]
		# Every other colour target can be up at once: their boards (and heads) count as blockers too.
		var blockers: Array = props.map(func(b): return [b["pos"], b["size"], "box %s" % b["pos"]])
		for n in st["npc"]:
			var np: Vector2 = n["pos"]
			if rect.has_point(np) and float(n["extra"].get("y", 0.0)) < 1.0:
				blockers.append([Vector3(np.x, 0.9, np.y), Vector3(0.6, 1.8, 0.6), "%s at %s" % [n["role"], np]])
		for o in CombineShootHouseProps.SPOT_NAMES[2]:
			if o != k:
				var q: Vector2 = anchors[o]
				blockers.append([Vector3(q.x, 1.05, q.y), Vector3(0.5, 1.3, 0.5), o])
		for e in R3_EYES:
			var eye := Vector3(e.x, EYE_Y, e.y)
			for pt in _placard_points(p):
				for b in blockers:
					if _seg_hits_box(eye, pt, b[0], b[1]):
						check(false, "%s's colour is hidden from %s by %s" % [k, e, b[2]])
	for sign in ["blue", "green", "red", "yellow"]:
		var sp: Vector3 = anchors["r3_sign_" + sign]
		for k in CombineShootHouseProps.SPOT_NAMES[2]:
			var q: Vector2 = anchors[k]
			for e in R3_EYES:
				check(not _seg_hits_box(Vector3(e.x, EYE_Y, e.y), sp, Vector3(q.x, 1.05, q.y), Vector3(0.5, 1.3, 0.5)),
					"%s stands in front of the %s sign" % [k, sign])
