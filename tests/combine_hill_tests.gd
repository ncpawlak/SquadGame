extends SceneTree
## Combine 2.0 Hill: the OPFOR bot (CombineOpfor) and the rep sequencer (CombineHillRep): breach -> hold -> rotate and
## retake, ring capture, downed, route lock, exposure and cover, seeded determinism and the scoring raws.
## Run: godot --headless --path . --script res://tests/combine_hill_tests.gd   (ONLY=test_a,test_b for a subset)

const DT := 1.0 / 30.0

var _failures := 0
var _passes := 0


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
		print("    FAIL: " + msg)


static func _at(p: Vector2) -> Vector3:
	return CombineStations.to_3d(p)


## Runs `rep` for `secs` with the recruit at `p`; returns the events.
func _run_for(rep: CombineHillRep, secs: float, p: Vector2, hp := 100.0) -> Array:
	var ev: Array = []
	for i in roundi(secs / DT):
		ev.append_array(rep.advance(DT, _at(p), hp))
	return ev


func _types(ev: Array) -> Array:
	return ev.map(func(e): return e["type"])


func _kill_all(rep: CombineHillRep) -> void:
	for o in rep.opfor:
		if o.alive:
			rep.player_shot(o.id)
			rep.damage_opfor(o.id, 200.0)


func test_sight_over_berm_and_cover() -> void:
	var a := CombineHillRep.ring_a()
	# Across the crest, foot to foot, the berm blocks; on top you see down the slope.
	check(not CombineHillRep.sight(_at(Vector2(38, 32)) + Vector3.UP * 1.5, _at(Vector2(74, 32)) + Vector3.UP * 1.5),
		"berm blocks foot to foot")
	check(CombineHillRep.sight(_at(a) + Vector3.UP * 1.5, _at(Vector2(48, 44)) + Vector3.UP * 1.5), "sees down the slope")
	# Crouched behind plywood at (74,24) (on the far side from A) is hidden from A; standing he's seen.
	var behind := Vector2(74.8, 23.6)
	check(not CombineHillRep.sight(_at(a) + Vector3.UP * 1.5, _at(behind) + Vector3.UP * 0.8), "crouched behind ply hidden")
	check(CombineHillRep.sight(_at(a) + Vector3.UP * 1.5, _at(behind) + Vector3.UP * 1.55), "standing behind ply seen")
	check(CombineHillRep.near_cover(behind), "near cover by the plywood")
	check(not CombineHillRep.near_cover(Vector2(64, 46)), "open lane is not cover")


func test_opfor_defender_peeks_and_fires() -> void:
	var spots: Array = [Vector2(62, 32), Vector2(56, 38)]
	var o := CombineOpfor.new(0, CombineOpfor.Kind.DEFEND, spots, 0, CombineHillRep.ring_a(), 3)
	check(o.pos.distance_to(CombineHillRep.ring_a()) < spots[0].distance_to(CombineHillRep.ring_a()), "defender stands inside his cover")
	var fires := 0
	var hidden := 0
	for i in 600:
		for e in o.tick(DT, Vector3(75, 1.5, 32), func(_a, _b): return true):
			fires += 1 if e["type"] == "fire" else 0
		hidden += 1 if o.crouched() else 0
	check(fires > 3, "defender fires on peeks (%d)" % fires)
	check(hidden > 100 and hidden < 550, "defender alternates hide and peek (%d / 600 hidden)" % hidden)
	var blind := CombineOpfor.new(1, CombineOpfor.Kind.DEFEND, spots, 0, CombineHillRep.ring_a(), 3)
	var f2 := 0
	for i in 600:
		f2 += blind.tick(DT, Vector3(75, 1.5, 32), func(_a, _b): return false).size()
	check(f2 == 0, "no fire without sight")


func test_opfor_repositions_when_flanked() -> void:
	var spots: Array = [Vector2(62, 32), Vector2(56, 38)]
	var o := CombineOpfor.new(0, CombineOpfor.Kind.DEFEND, spots, 0, CombineHillRep.ring_a(), 3)
	check(o.flanked(Vector2(56, 46)), "recruit to the south flanks the east spot")
	var moved := false
	for i in 300:
		for e in o.tick(DT, Vector3(56, 1.5, 46), func(_a, _b): return false):
			moved = moved or e["type"] == "reposition"
	check(moved and o.spot == 1, "repositions to the spot facing him")


func test_opfor_attacker_advances_cover_to_cover() -> void:
	var lane: Array = CombineStations.HILL_LANES[0]
	var o := CombineOpfor.new(0, CombineOpfor.Kind.ATTACK, lane.duplicate(), 0, CombineHillRep.ring_a(), 1)
	check(o.pos == lane[0] and o.is_moving(), "attacker spawns and runs")
	for i in 30 * 30:
		o.tick(DT, Vector3(56, 4.5, 32), func(_a, _b): return false)
	check(o.spot == lane.size() - 1, "attacker reached his last cover (spot %d)" % o.spot)
	check(o.pos.distance_to(o.stand_spot(o.spot)) < 0.1, "standing behind it")


func test_hit_chance_falls_with_range() -> void:
	check(CombineOpfor.hit_chance(5.0) > CombineOpfor.hit_chance(30.0), "closer is likelier")
	check(CombineOpfor.hit_chance(100.0) >= CombineOpfor.HIT_FAR - 0.001, "floor at long range")


func test_full_rep_captures_all() -> void:
	var rep := CombineHillRep.new(5)
	var ev: Array = rep.start()
	check(rep.phase == CombineHillRep.Phase.BREACH and rep.opfor.size() == 5, "breach with 5 defenders")
	check(_types(ev).count("spawn") == 5, "spawn events")
	_run_for(rep, 2.0, Vector2(40, 10))
	for i in 3:
		rep.player_shot(-1)
	_kill_all(rep)
	ev = _run_for(rep, 1.0, CombineHillRep.ring_a())
	check(rep.phase == CombineHillRep.Phase.BREACH and rep.capture_frac() > 0.2, "capturing A")
	ev = _run_for(rep, 2.5, CombineHillRep.ring_a(), 76.0)
	check(_types(ev).has("captured") and rep.phase == CombineHillRep.Phase.CALL, "A captured -> call")
	var r: Dictionary = rep.raws()["breach"]
	check(r["captured"] and r["kills"] == 5 and r["shots"] == 8 and r["hits"] == 5, "breach raw %s" % r)
	check(absf(float(r["secs"]) - 5.0) < 0.1 and is_equal_approx(float(r["health"]), 76.0), "secs and health")
	_run_for(rep, CombineHillRep.CALL_SECS + 0.1, CombineHillRep.ring_a())
	check(rep.phase == CombineHillRep.Phase.ANCHOR, "hold")
	# Hold the full minute in the ring, shooting everyone who arrives.
	var steps := roundi((CombineScoring.ANCHOR_SECS + 0.2) / DT)
	for i in steps:
		rep.advance(DT, _at(CombineHillRep.ring_a()))
		if rep.phase != CombineHillRep.Phase.ANCHOR:
			break
		for o in rep.opfor:
			if o.alive and o.spot >= 1 and not o.is_moving():
				rep.damage_opfor(o.id, 200.0)
	check(rep.phase == CombineHillRep.Phase.RADIO, "radio after the hold")
	var an: Dictionary = rep.raws()["anchor"]
	check(an["kills"] == an["attackers"] and an["kills"] > CombineHillRep.ANCHOR_MAX_ALIVE and float(an["held"]) > 59.0 and not an["downed"], "continuous waves, all put down: anchor raw %s" % an)
	_run_for(rep, CombineHillRep.RADIO_SECS + 0.1, CombineHillRep.ring_a())
	check(rep.phase == CombineHillRep.Phase.RETAKE and rep.opfor.size() == CombineHillRep.B_DEFENDERS, "retake vs 2")
	# Walk the trench to B.
	var route: Array = CombineStations.HILL_ROUTES[&"trench"]
	var locked := false
	for i in range(1, route.size()):
		var a: Vector2 = route[i - 1]
		var b: Vector2 = route[i]
		var n := ceili(a.distance_to(b) / (4.0 * DT))
		for k in n:
			for e in rep.advance(DT, _at(a.lerp(b, float(k + 1) / n))):
				locked = locked or (e["type"] == "route" and e["route"] == &"trench")
	check(locked and rep.route == &"trench", "trench locked")
	check(rep.arrive_secs > 0.0 and rep.arrive_secs < CombineHillRep.B_CLOCK, "arrived (%.1f s)" % rep.arrive_secs)
	_run_for(rep, 1.0, route[-1])
	_kill_all(rep)
	ev = _run_for(rep, 3.5, CombineHillRep.ring_b())
	check(_types(ev).has("done") and rep.is_done() and rep.retaken, "B retaken, rep done")
	var scores := rep.task_scores()
	check(scores.size() == 3, "three scored tasks")
	for k in scores:
		check(scores[k] > 30.0 and scores[k] <= 100.0, "%s score %.2f" % [k, scores[k]])
	check(rep.raws()["retake"]["route"] == "trench", "route in raw")


func test_downed_in_hold_ends_early_and_continues() -> void:
	var rep := CombineHillRep.new(9)
	rep.start()
	_kill_all(rep)
	_run_for(rep, 3.2, CombineHillRep.ring_a())
	_run_for(rep, CombineHillRep.CALL_SECS + 0.1, CombineHillRep.ring_a())
	_run_for(rep, 10.0, CombineHillRep.ring_a())
	rep.player_downed()
	check(rep.phase == CombineHillRep.Phase.DOWNED and rep.opfor.size() > 0, "downed in the hold")
	var ev: Array = _run_for(rep, CombineHillRep.DOWNED_SECS + 0.1, CombineHillRep.ring_a())
	check(_types(ev).has("revive") and rep.phase == CombineHillRep.Phase.RADIO, "up after 3 s, on to the radio")
	var an: Dictionary = rep.raws()["anchor"]
	check(an["downed"] and float(an["held"]) < 11.0, "partial hold %s" % an)
	check(CombineScoring.anchor(an)["score"] < 0.5, "partial credit")


func test_breach_timeout_and_downed_uncaptured() -> void:
	var rep := CombineHillRep.new(2)
	rep.start()
	_run_for(rep, CombineScoring.BREACH_PAR * CombineScoring.BREACH_LIMIT_MULT + 0.2, Vector2(30, 6))
	check(rep.phase == CombineHillRep.Phase.CALL and not rep.raws()["breach"]["captured"], "timed out uncaptured")
	var rep2 := CombineHillRep.new(2)
	rep2.start()
	rep2.player_downed()
	_run_for(rep2, CombineHillRep.DOWNED_SECS + 0.1, Vector2(30, 6))
	check(rep2.phase == CombineHillRep.Phase.CALL and not rep2.raws()["breach"]["captured"], "downed -> call")


func test_retake_clock_runs_out() -> void:
	var rep := CombineHillRep.new(4)
	rep.start()
	_kill_all(rep)
	_run_for(rep, 3.2, CombineHillRep.ring_a())
	_run_for(rep, CombineHillRep.CALL_SECS + CombineScoring.ANCHOR_SECS + CombineHillRep.RADIO_SECS + 0.3, Vector2(40, 10))
	check(rep.phase == CombineHillRep.Phase.RETAKE, "retake")
	_run_for(rep, CombineHillRep.B_CLOCK + 0.1, Vector2(40, 10))
	var r: Dictionary = rep.raws()["retake"]
	check(rep.is_done() and not r["retaken"] and r["route"] == "direct", "B lost %s" % r)


func test_route_progress() -> void:
	check(CombineHillRep.route_progress(&"open", Vector2(66, 44)) > 10.0, "on the open lane")
	check(CombineHillRep.route_progress(&"open", Vector2(40, 10)) < 0.0, "off every lane")
	check(CombineHillRep.route_progress(&"flank", Vector2(80, 40)) > 20.0, "far along the flank")


func test_seeded_same() -> void:
	var outs: Array = []
	for n in 2:
		var rep := CombineHillRep.new(13)
		rep.start()
		var log := []
		for i in 400:
			for e in rep.advance(DT, _at(Vector2(44, 20))):
				if e["type"] == "fire":
					log.append([i, e["opfor"], e["hit"]])
		outs.append(log)
	check(outs[0] == outs[1] and not outs[0].is_empty(), "same seed, same fire (%d)" % outs[0].size())


# --- The slice (CombineHillSlice): the station played in the facility, manual ticks ---------------------------

func _slice() -> CombineHillSlice:
	var s := CombineHillSlice.new()
	s.manual = true
	s.spawn_npcs = false
	root.add_child(s)
	return s


func _tick(s: CombineHillSlice, secs: float) -> void:
	for i in int(ceil(secs / DT)):
		s.tick(DT)


## Into the station, rifle from the rack, onto the mark and E: the assault is on.
func _to_assault(s: CombineHillSlice) -> void:
	s.enter_station(false)
	_tick(s, CombineHillSlice.BEAT_SECS + DT)
	s.teleport(s.anchor2("arms_rack") + Vector2(0, 1.2))
	s.interact()
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	s.teleport(s.anchor2("start_mark"))
	s.tick(DT)
	s.interact()


## Rounds into every live OPFOR's hit capsule (as the rifle would), keeping him topped up so he isn't downed.
func _shoot_all(s: CombineHillSlice) -> void:
	for f in s.live_figures():
		var fig := f as CombineOpforFigure
		fig.target.call(&"take_damage", 1000.0, {"position": fig.target.global_position})


func test_slice_full_flow() -> void:
	var s := _slice()
	_to_assault(s)
	check(s.mode == CombineHillSlice.Mode.REP and s.rep.phase == CombineHillRep.Phase.BREACH, "assault on")
	check(s.day.tries_used(&"hill") == 1, "try spent at the start")
	check(s.figures.size() == CombineScoring.BREACH_OPFOR, "5 defenders shown (%d)" % s.figures.size())
	check(s.phase_lines()[0].begins_with("ASSAULT"), "assault banner")
	check(s.hill_state()["ring"]["letter"] == "A", "ring A dial")
	var fig := s.live_figures()[0] as CombineOpforFigure
	s._on_shot({"target": fig.target})
	check(s.rep.b_shots == 1, "the shot counts")
	_shoot_all(s)
	s.tick(DT)
	check(s.rep.alive_opfor() == 0 and s.rep.b_kills == CombineScoring.BREACH_OPFOR, "all down")
	s.teleport(CombineHillRep.ring_a())
	var guard := 0
	while s.mode == CombineHillSlice.Mode.REP and guard < 20000:
		guard += 1
		s.body.health = s.body.max_health
		_shoot_all(s)
		if s.rep.phase in [CombineHillRep.Phase.RADIO, CombineHillRep.Phase.RETAKE]:
			if s.rep.phase == CombineHillRep.Phase.RETAKE and s.pos2().distance_to(CombineHillRep.ring_b()) > 1.0:
				check(s.hill_state()["routes"].size() == 3, "route card")
				s.teleport(CombineHillRep.ring_b())
		elif s.rep.phase == CombineHillRep.Phase.ANCHOR:
			check(s.hill_state().has("lanes"), "lane card in the hold")
		s.tick(DT)
	check(s.mode == CombineHillSlice.Mode.CARD and s.card != null, "scout card")
	check(s.last_reps.size() == 3, "three tasks scored (%d)" % s.last_reps.size())
	for r in s.last_reps:
		check(float(r["score"]) > 0.0, "%s scored" % r)
	check(s.rep.retaken and s.rep.a_held > 50.0, "held A, retook B")
	s.leave_booth()
	s.teleport(s.anchor2("return_rack") + Vector2(1.0, 1.0))
	s.tick(DT)
	check(s.interact(), "return rack")
	_tick(s, CombineRangeSlice.RACK_SECS + 0.2)
	check(not s.body.armed and s.objectives.active == &"", "rifle returned, station done")
	s.queue_free()


func test_slice_downed_then_up() -> void:
	var s := _slice()
	_to_assault(s)
	s.body.apply_damage(500.0, Vector3(60, 5, 30))
	s.tick(DT)
	check(s.rep.phase == CombineHillRep.Phase.DOWNED, "downed")
	check(s.hill_state().has("downed"), "downed panel")
	check(not s.fighting(), "trigger dead while down")
	_tick(s, CombineHillRep.DOWNED_SECS + 0.2)
	check(not s.body.is_downed and s.downed_info.is_empty(), "on his feet")
	check(s.rep.phase in [CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR], "on to the hold (%d)" % s.rep.phase)
	s.queue_free()


func test_slice_abort() -> void:
	var s := _slice()
	_to_assault(s)
	s.tick(DT)
	s.abort_rep()
	check(s.mode == CombineHillSlice.Mode.ROAM and s.rep == null and s.figures.is_empty(), "back out")
	check(s.objectives.active == &"" and not s.body.armed, "rifle racked, station closed")
	check(s.in_concourse(), "in the concourse")
	s.queue_free()

## The real rifle (PilotBody trigger, FpsWeapon ray, full-auto) on an assault defender: rounds land and put him down,
## including while he's ducked (his capsule stays solid; only the plywood stops rounds).
func test_slice_rifle_kills_defender() -> void:
	var s := _slice()
	_to_assault(s)
	await physics_frame
	check(s.body.weapon.fire_mode == &"auto" and s.body.reload_enabled, "Combine rifle is full-auto with reloads")
	var fig := s.live_figures()[0] as CombineOpforFigure
	var o := s.rep.find_opfor(fig.id)
	var hits := [0, 0]   # shots, hits on him
	s.body.shot_fired.connect(func(r: Dictionary) -> void:
		hits[0] += 1
		if r.get("collider") == fig.target:
			hits[1] += 1)
	var hidden_solid := true
	var guard := 0
	while o.alive and guard < 180:
		guard += 1
		s.body.health = s.body.max_health
		var c := fig.target.global_position
		var c2 := Vector2(c.x, c.z)
		if s.pos2().distance_to(c2) > 7.0:
			s.teleport(c2 + (s.pos2() - c2).normalized() * 6.0)
		if o.state == CombineOpfor.State.HIDE and fig._cs.disabled:
			hidden_solid = false
		s.body.look_at_point(c + Vector3(0, 0.2, 0))
		s.body.script_input = {"fire": true}
		s.tick(DT)
		await physics_frame
	s.body.script_input = {}
	check(hidden_solid, "a ducked defender keeps his hit capsule")
	check(hits[1] >= 1, "rounds hit the defender (%d/%d)" % [hits[1], hits[0]])
	check(not o.alive and s.rep.b_kills >= 1, "defender down within 3 s of full-auto (hp %s)" % o.hp)
	s.queue_free()


## #205: the rifle round that drops a defender reports `killed` (the figure's is_down) and flashes the red kill marker.
func test_slice_kill_shows_kill_marker() -> void:
	var s := _slice()
	_to_assault(s)
	await physics_frame
	var fig := s.live_figures()[0] as CombineOpforFigure
	var o := s.rep.find_opfor(fig.id)
	var kills := [0, 0]   # results flagged killed, body hits that weren't
	s.body.shot_fired.connect(func(r: Dictionary) -> void:
		if r.get("collider") == fig.target:
			if r.get("killed", false):
				kills[0] += 1
			else:
				kills[1] += 1)
	var guard := 0
	while o.alive and guard < 180:
		guard += 1
		s.body.health = s.body.max_health
		var c := fig.target.global_position
		var c2 := Vector2(c.x, c.z)
		if s.pos2().distance_to(c2) > 7.0:
			s.teleport(c2 + (s.pos2() - c2).normalized() * 6.0)
		s.body.look_at_point(c + Vector3(0, 0.2, 0))
		s.body.script_input = {"fire": true}
		s.tick(DT)
		await physics_frame
	s.body.script_input = {}
	var mk := s.hud.crosshair.marker
	check(not o.alive and kills[0] == 1, "exactly the killing round is flagged killed (%d kill, %d hits)" % kills)
	check(mk.active() and mk.kill and mk.color == FpsHitMarker.KILL, "the crosshair shows the red kill marker")
	check(bool(fig.target.call("is_down")), "the dead defender's capsule reports down")
	s.queue_free()


## The hold never lets up: ANCHOR_FIRST at the bell (one per lane), more keep coming up to ANCHOR_MAX_ALIVE, and
## they fire at the recruit on the move as well as from cover.
func test_hold_waves_keep_coming_and_fire() -> void:
	var rep := CombineHillRep.new(5)
	rep.start()
	_kill_all(rep)
	_run_for(rep, 3.2, CombineHillRep.ring_a())
	var a := CombineHillRep.ring_a()
	var feet := Vector3(a.x, CombineStations.ground_height(a.x, a.y), a.y)
	var fired_moving := 0
	var max_alive := 0
	var spawned_late := 0
	var hp := 100.0
	while rep.phase in [CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR]:
		var moving := {}
		for o in rep.opfor:
			moving[o.id] = o.is_moving()
		for e in rep.advance(DT, feet, hp):
			if e["type"] == "fire" and moving.get(e["opfor"], false):
				fired_moving += 1
			if e["type"] == "spawn" and rep.phase == CombineHillRep.Phase.ANCHOR and rep.t > 20.0:
				spawned_late += 1
		if rep.phase == CombineHillRep.Phase.ANCHOR and rep.t < 0.1 and rep.a_spawned > 0:
			check(rep.alive_opfor() == CombineHillRep.ANCHOR_FIRST, "three attackers at the bell")
		max_alive = maxi(max_alive, rep.alive_opfor())
	check(max_alive == CombineHillRep.ANCHOR_MAX_ALIVE, "they build to %d up at once (%d)" % [CombineHillRep.ANCHOR_MAX_ALIVE, max_alive])
	check(fired_moving > 0, "attackers fire on the move (%d rounds)" % fired_moving)
	check(rep.a_spawned >= CombineHillRep.ANCHOR_MAX_ALIVE, "waves spawned %d" % rep.a_spawned)
	# Put them down as they come and fresh ones keep arriving deep into the hold.
	var rep2 := CombineHillRep.new(5)
	rep2.start()
	_kill_all(rep2)
	_run_for(rep2, 3.2, CombineHillRep.ring_a())
	while rep2.phase in [CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR]:
		for e in rep2.advance(DT, feet, hp):
			if e["type"] == "spawn" and rep2.phase == CombineHillRep.Phase.ANCHOR and rep2.t > 20.0:
				spawned_late += 1
		for o in rep2.opfor:
			if o.alive and rep2.t > 0.0 and fmod(rep2.t, 2.0) < DT:
				rep2.damage_opfor(o.id, 200.0)
	check(spawned_late >= 5, "fresh attackers keep coming after 20 s (%d)" % spawned_late)


## A finite mag: holding the trigger empties it, it doesn't reload itself, and R reloads it (the crosshair ring and the
## rifle card show it).
func test_slice_rifle_mag_and_reload() -> void:
	var s := _slice()
	_to_assault(s)
	await physics_frame
	var w := s.body.weapon
	check(w.ammo == 30, "a full 30-round mag")
	s.teleport(s.pos2(), PI * 0.5)
	s.body.pitch = 0.6
	var guard := 0
	while w.ammo > 0 and guard < 300:
		guard += 1
		s.body.health = s.body.max_health
		s.body.script_input = {"fire": true}
		s.tick(DT)
		await physics_frame
	check(w.ammo == 0, "full-auto empties the mag (%d left)" % w.ammo)
	_tick(s, 1.0)
	check(w.ammo == 0 and not w.reloading, "no auto-reload: he has to reload")
	check(CombineHillHudState.hill_state(s)["ammo"]["mag"] == 0, "the rifle card shows it empty")
	s.body.script_input = {"reload": true}
	s.tick(DT)
	s.body.script_input = {}
	check(w.reloading and CombineHillHudState.hill_state(s)["ammo"]["reloading"], "R starts the reload")
	_tick(s, float(w.def["reload_time"]) + 0.3)
	check(w.ammo == 30 and not w.reloading, "reloaded (%d)" % w.ammo)
	s.queue_free()
