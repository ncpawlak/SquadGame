extends SceneTree
## Phase 4: the franchise watch fully physical, on the live-fire lab (ArenaMap.meshy_lab, only the Meshy props).
##  - every lab prop has a collision compound from the drawn model, tagged with its pack material, inside its rect;
##  - the lab is not in league rotation;
##  - watched with nobody piloted, WatchLive resolves every combatant: the damage is only rounds (the box score's kills are
##    the logged rounds that killed), every round is logged, rounds hit body regions and the props;
##  - Sim to End hands the match to the dice (no resolver, no more rounds);
##  - taking a soldier hands over to PilotMode, giving him back brings the watch's live fire back;
##  - the hitboxes sit on the drawn pose.
## Run: godot --headless --path . --script res://tests/phase4_watch_tests.gd   (ONLY=test_a,test_b for a subset)

const DT := 1.0 / 30.0

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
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
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		print("    [%s] %s" % [_current, msg])


const MATERIAL := {&"barrier": &"concrete", &"pillar": &"concrete", &"crate": &"wood", &"barrels": &"steel",
	&"wall": &"steel"}


func test_lab_props_have_colliders() -> void:
	var field := ArenaMap.meshy_lab()
	var lib := PropsMeshy.lab_library()
	check(field.props.size() == 20, "ten props a side, point-mirrored (%d)" % field.props.size())
	for p: Dictionary in field.props:
		var kind: StringName = p["k"]
		var r: Rect2 = p["rect"]
		check(MATERIAL.has(kind), "only Meshy kinds on the lab (%s)" % kind)
		var body := PropColliders.build(kind, r, field.surface, lib)
		check(body != null, "%s at %s has a compound" % [kind, r])
		if body == null:
			continue
		check(CombatMaterial.kind_of(body) == MATERIAL.get(kind), "%s is %s (%s)" % [kind, MATERIAL.get(kind),
			CombatMaterial.kind_of(body)])
		check(body.collision_layer == CombatLayers.WORLD_SOLID, "%s on the world layer" % kind)
		var box := AABB()
		var first := true
		for cs: Node in body.get_children():
			if cs is CollisionShape3D:
				var a: AABB = body.transform * (cs as CollisionShape3D).transform \
					* (cs as CollisionShape3D).shape.get_debug_mesh().get_aabb()
				box = a if first else box.merge(a)
				first = false
		check(not first, "%s has shapes" % kind)
		var grown := r.grow(1.0)   # GRID can overfill a rect by about one drum per end
		check(grown.has_point(Vector2(box.position.x, box.position.z)) and grown.has_point(Vector2(box.end.x, box.end.z)),
			"%s compound %s inside its rect %s" % [kind, box, r])
		check(box.position.y > -0.2 and box.size.y > 0.5, "%s stands on the floor (%s)" % [kind, box])
		body.free()
	check(CombatMaterial.pass_share(_tagged(&"wood")) > 0.0, "wood lets rounds through")
	for k: StringName in [&"concrete", &"steel", &"sandbag"]:
		check(CombatMaterial.pass_share(_tagged(k)) == 0.0, "%s stops rounds" % k)


func _tagged(kind: StringName) -> Object:
	var o := Node.new()
	CombatMaterial.tag(o, kind)
	o.queue_free()
	return o


func test_lab_not_in_rotation() -> void:
	var s := Season.new_franchise(81, 0)
	for t: Team in s.league.teams:
		check(ArenaMap.for_team(t.abbrev).id != ArenaMap.LAB_ID, "%s does not play on the lab" % t.abbrev)
	check(ArenaMap.for_team(ArenaMap.LAB_ID).id == ArenaMap.LAB_ID, "the lab fixture resolves to the lab")


## A lab match in a viewer in the tree, processed by hand. Returns [viewer, season].
func _lab(pilot := false, seed := 4242) -> Array:
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	a.auto_lineup()
	b.auto_lineup()
	MatchViewer3D.live_fire_default = true
	var v := LiveFireLab.open_viewer(LiveFireLab.make_match(a, b, seed), s, pilot)
	v.gm_play = pilot   # no sub screens at the breaks while watching
	root.add_child(v)
	await process_frame
	v.set_process(false)
	v.speed = 4.0
	var t0 := Time.get_ticks_msec()
	while v._hold and Time.get_ticks_msec() - t0 < 5000:   # the scrimmage title (a real-time tween)
		await process_frame
	return [v, s]


func _frames(v: MatchViewer3D, n: int) -> void:
	for i in n:
		if v.engine.finished:
			return
		v._process(DT)
		if i % 8 == 0:
			await process_frame


func _kills(v: MatchViewer3D) -> int:
	var n := 0
	for id in v.engine._result.box:
		n += int(v.engine._result.box[id]["kills"])
	return n


func _close(v: MatchViewer3D) -> void:
	v.queue_free()
	await process_frame
	await process_frame


func test_lab_modes_drop_straight_in() -> void:
	MatchViewer3D.live_fire_default = true
	for mi in MatchEngine.GAME_ORDER.size():
		var mode: StringName = MatchEngine.GAME_ORDER[mi]
		var lab := LiveFireLab.new()
		lab.mode_index = mi
		root.add_child(lab)
		lab._start(false)
		var v := lab.viewer
		v.set_process(false)
		v.speed = 5.0
		await process_frame
		check(v.bare and not v._hold and v.intro == null, "%s: no title or intro, play starts at once" % mode)
		var guard := 0
		while not v.engine.finished and guard < 40000:
			guard += 1
			check(v.subs == null and v.picker == null and not v.hud.card.visible, "%s: no sub screen, picker or card" % mode)
			if v.subs != null or v.picker != null:
				break
			v._process(DT)
			if guard % 16 == 0:
				await process_frame
		var r := v.engine._result
		check(v.engine.finished, "%s: the game ends (%d frames)" % [mode, guard])
		check(r.games.size() == 1 and r.games[0]["mode"] == mode, "%s: exactly one game of the chosen mode" % mode)
		check(v.live_log.size() > 0, "%s: played with live rounds (%d)" % [mode, v.live_log.size()])
		lab._process(0.0)
		check(lab.done_slide != null and lab.viewer == v and not v.hud.card.visible,
			"%s: the FINISHED slide, no final card or victory screen" % mode)
		var seed0 := lab._seed
		lab.replay()
		check(lab.done_slide == null and lab.viewer != null and lab.viewer != v and lab.viewer.bare
			and lab._seed != seed0 and not lab._menu.visible, "%s: REPLAY drops into a new game on a new seed" % mode)
		await process_frame
		lab._end_match()
		check(lab.viewer == null and lab.done_slide == null and lab._menu.visible, "%s: EXIT goes back to the lab menu" % mode)
		lab.queue_free()
		await process_frame
		await process_frame


func test_watch_is_live_fire() -> void:
	var lv: Array = await _lab()
	var v: MatchViewer3D = lv[0]
	check(v.engine.arena.id == ArenaMap.LAB_ID, "on the lab field")
	check(v._live != null and v._pilot == null, "watching: WatchLive resolves")
	check(v.engine.pilot != null and v.engine.pilot.resolver != null, "the engine hands every burst to the resolver")
	await _frames(v, 2400)
	var log: Array[Dictionary] = v.live_log
	check(log.size() > 100, "rounds flew and were logged (%d)" % log.size())
	var killed := 0
	var body_hits := 0
	var world_hits := 0
	var regions := {}
	var last_tick := -1
	var ordered := true
	for e: Dictionary in log:
		if int(e["result"]) == 1:
			killed += 1
		if int(e["hit_id"]) >= 0 and not bool(e["friendly"]):
			body_hits += 1
			regions[e["region"]] = true
			check(float(e["dmg"]) >= 0.0, "a hit carries its damage")
		elif bool(e["hit"]) and int(e["hit_id"]) < 0:
			world_hits += 1
		ordered = ordered and int(e["tick"]) >= last_tick
		last_tick = int(e["tick"])
	check(ordered, "the log is in match order")
	check(body_hits > 10, "rounds hit bodies (%d)" % body_hits)
	check(regions.size() >= 2, "by region (%s)" % [regions.keys()])
	check(world_hits > 0, "rounds stopped on the props and the floor (%d)" % world_hits)
	var kills := _kills(v)
	check(kills > 0, "soldiers died (%d)" % kills)
	check(kills == killed, "every kill was a logged round (box %d, rounds %d)" % [kills, killed])
	print("    watch: %d rounds, %d body hits, %d world, %d kills, regions %s, score %s, tick %d" % [log.size(), body_hits,
		world_hits, kills, regions.keys(), v.engine._game.get("score"), v.engine._tick])
	await _close(v)


func test_sim_to_end_hands_to_dice() -> void:
	var lv: Array = await _lab()
	var v: MatchViewer3D = lv[0]
	await _frames(v, 600)
	var n := v.live_log.size()
	check(n > 0 and v._live != null, "live before (%d rounds)" % n)
	v.sim_to_end()
	check(v._live == null, "WatchLive gone")
	check(v.engine.finished, "the dice finished the match")
	check(v.engine.pilot == null or v.engine.pilot.resolver == null, "no resolver left on the engine")
	for i in 30:
		v._process(DT)
	await process_frame
	check(v.live_log.size() == n, "no more rounds after the handoff")
	check(v._live == null, "and live fire stays off")
	await _close(v)


func test_pause_freezes_the_soldiers() -> void:
	var lv: Array = await _lab()
	var v: MatchViewer3D = lv[0]
	await _frames(v, 120)
	v.toggle_pause()
	var a: Node = v.actors.values()[0]
	var e0: float = a._elapsed
	for i in 6:
		await process_frame
	check(not a.can_process(), "a paused soldier's clips stop")
	check(a._elapsed == e0, "and his clock with them (%.3f -> %.3f)" % [e0, a._elapsed])
	v.toggle_pause()
	check(a.can_process(), "resumed, he plays on")
	await _close(v)

func test_take_and_give_back() -> void:
	var lv: Array = await _lab()
	var v: MatchViewer3D = lv[0]
	await _frames(v, 120)
	var me: MatchEngine.Combatant = null
	for c: MatchEngine.Combatant in v.engine.squads[0]:
		if c.alive and me == null:
			me = c
	v.pilot_id = me.soldier.id
	PilotMode.seat(v)
	check(v._pilot != null and v._live == null, "taking a soldier hands over to PilotMode")
	check(v.engine.pilot != null and v.engine.pilot.soldier_id == me.soldier.id, "the engine pilots him")
	var n := v.live_log.size()
	await _frames(v, 300)
	check(v.live_log.size() > n, "the AI's rounds still fly and log while he plays")
	var mine: SoldierActor = v.actors[me.soldier.id]
	var other: SoldierActor = v.actors[v.engine.squads[1][0].soldier.id]
	check(other.show_health and not other.show_ring and not mine.show_health and not mine.show_ring,
		"PLAY: health bars overhead (not his own), no rings")
	if v._pilot != null:
		v._pilot.release(true)
	v._process(DT)
	check(v._pilot == null and v._live != null, "giving him back: the watch is live again")
	check(other.show_ring and not other.show_health and mine.show_ring, "watching: the rings, no overhead bars")
	check(v.engine.pilot != null and v.engine.pilot.soldier_id == -1 and v.engine.pilot.resolver != null,
		"nobody piloted, rounds resolve")
	await _close(v)


func test_play_from_start() -> void:
	var lv: Array = await _lab(true)
	var v: MatchViewer3D = lv[0]
	check(v._pilot != null and v._live == null, "PLAY: piloted from the first frame, no WatchLive")
	await _frames(v, 200)
	check(v._live == null and v._pilot != null, "still piloted")
	await _close(v)


func test_hitboxes_on_drawn_pose() -> void:
	var lv: Array = await _lab()
	var v: MatchViewer3D = lv[0]
	await _frames(v, 200)
	var live: Node = v._live
	check(live != null, "live")
	if live == null:
		await _close(v)
		return
	var hb: PilotHitboxes = live.hitboxes
	hb.sync()
	for id: int in v.actors:
		hb.ensure(id)   # lazy: a soldier's boxes go onto his pose when a ray may meet them (PilotHitboxes.touch)
	hb.release()
	var near := 0
	var total := 0
	for id: int in v.actors:
		var a: SoldierActor = v.actors[id]
		if not a.visible:
			continue
		var c: MatchEngine.Combatant = v._by_id.get(id)
		if c == null or not c.alive:
			continue
		var best := INF
		for h: Object in _boxes(live._root):
			if int(h.get("soldier_id")) == id:
				best = minf(best, (h as Node3D).global_position.distance_to(a.global_position))
		total += 1
		if best < 2.2:
			near += 1
	check(total > 0, "soldiers on the floor (%d)" % total)
	check(near == total, "every living soldier's hitboxes are on his drawn body (%d of %d)" % [near, total])
	await _close(v)


func _boxes(n: Node) -> Array:
	var out: Array = []
	for c: Node in n.find_children("*", "", true, false):
		if c is PilotHitboxes.Hitbox:
			out.append(c)
	return out
