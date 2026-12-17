extends SceneTree
## MatchPilot: a person's soldier inside a live MatchEngine keeps his ratings and abilities, and the AI's ratings count
## against him, with nothing counted twice.
##  - his state (spot, strafe, kneel at cover) reaches the engine's dice for the AI shooting at him;
##  - his cone takes the target's evasion (Agility, strafe, cover, reload) and the engine's ability multiplier;
##  - his shots, bursts and reloads book the box score and the rating usage an AI burst would, and suppress the target;
##  - his soldier's ability tiers feed the rifle knobs; his hits land once through MatchHits.
## Run: godot --headless --path . --script res://tests/match_pilot_tests.gd   (ONLY=test_a,test_b for a subset)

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
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		print("    [%s] %s" % [_current, msg])


## A started engine (one tick in), abilities cleared, the first soldier of team 0 piloted. Returns [engine, pilot].
func _match() -> Array:
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	a.auto_lineup()
	b.auto_lineup()
	var e := MatchEngine.new()
	e.start(a, b, 7)
	e.step()
	for squad in e.squads:
		for c: MatchEngine.Combatant in squad:
			c.abil = {}
			c.soldier.abilities = []
	var p := MatchPilot.attach(e, e.squads[0][0].soldier.id)
	return [e, p]


## Him and an enemy 20 m apart on the map's middle line, the enemy fresh (not reloading, not in cover, not strafing).
func _face_off(e: MatchEngine) -> Array:
	var me: MatchEngine.Combatant = e.squads[0][0]
	var foe: MatchEngine.Combatant = e.squads[1][0]
	me.spawn_tick = -1000
	foe.spawn_tick = -1000
	foe.reload_ticks = 0
	foe.cover_spot = Vector2.INF
	foe.strafe_tick = -100
	foe.fatigue = 0.0
	return [me, foe]


func test_his_state_reaches_the_engine() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var me: MatchEngine.Combatant = p.combatant()
	var to := me.pos + Vector2(1.0, 0.0)
	p.pos = to
	p.strafing = true
	e.step()
	check(me.pos.distance_to(to) < 0.01, "the engine takes his spot (%s vs %s)" % [me.pos, to])
	check(e._tick - me.strafe_tick <= 1, "a strafe counts for the AI's dodge roll")
	var spot: Vector2 = e.arena.cover_spots[0]
	p.pos = spot
	me.pos = spot
	p.kneeling = true
	p.strafing = false
	e.step()
	check(me.in_cover() and not me.peeking, "kneeling at a cover spot: ducked behind it")
	p.fired(null, 20.0)
	e.step()
	check(me.in_cover() and me.peeking, "shooting from it: peeking")
	p.kneeling = false
	e.step()
	check(not me.in_cover(), "standing up leaves cover")
	var open := Vector2.INF
	for s: Vector2 in e.arena.cover_spots:
		for off in [Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
			var q: Vector2 = s + off
			var clear := not e.arena.blocked(q)
			for s2: Vector2 in e.arena.cover_spots:
				clear = clear and q.distance_to(s2) >= MatchPilot.COVER_REACH_M
			if clear and open == Vector2.INF:
				open = q
	check(open != Vector2.INF, "found open ground")
	p.kneeling = true
	p.pos = open
	me.pos = open
	e.step()
	check(not me.in_cover(), "kneeling in the open is no cover")
	p.detach()


func test_cone_takes_target_evasion_and_abilities() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	var mate: MatchEngine.Combatant = e.squads[0][1]
	check(_cone(p, null, 20.0) == 1.0, "nobody in the crosshair: his own cone")
	check(_cone(p, mate, 20.0) == 1.0, "a teammate: his own cone")
	foe._stats[Stats.AGILITY] = 20.0
	var slow := _cone(p, foe, 20.0)
	foe._stats[Stats.AGILITY] = 95.0
	var agile := _cone(p, foe, 20.0)
	check(agile > slow and slow >= 1.0, "an agile target is harder to hit (%.3f vs %.3f)" % [agile, slow])
	foe.strafe_tick = e._tick
	check(_cone(p, foe, 20.0) > agile, "... more so mid-strafe")
	foe.strafe_tick = -100
	foe.cover_spot = foe.pos
	foe.peeking = false
	var ducked := _cone(p, foe, 20.0)
	foe.peeking = true
	var peeking := _cone(p, foe, 20.0)
	check(ducked > peeking and peeking > agile, "hugging cover: ducked > peeking > open")
	foe.cover_spot = Vector2.INF
	foe.reload_ticks = 3
	check(_cone(p, foe, 20.0) < agile, "caught reloading: easier")
	foe.reload_ticks = 0
	me.abil = {&"frontline_warrior": Abilities.GOLD}
	var fw := _cone(p, foe, 10.0)
	me.abil = {}
	check(is_equal_approx(_cone(p, foe, 10.0) / fw, 1.0 + Abilities.POWER[Abilities.GOLD]),
		"Frontline Warrior tightens his cone by the engine's own multiplier")
	me.abil = {&"suppressor": Abilities.GOLD}
	check(_cone(p, foe, 20.0, false, true) < _cone(p, foe, 20.0), "Suppressor: follow-up bullets tighter")
	me.abil = {}
	foe.abil = {&"ghost": Abilities.GOLD}
	foe.prev_pos = foe.pos - Vector2(1, 0)
	check(_cone(p, foe, 20.0) > agile, "the target's Ghost widens it while he moves")
	p.detach()


func test_shots_book_box_usage_and_suppress() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	var box: Dictionary = e._result.box[me.soldier.id]
	var shots: int = box["shots"]
	var bursts: int = box["bursts"]
	var acc := float(me.soldier.usage[&"medium_acc"])
	var grouping := float(me.soldier.usage[Stats.GROUPING])
	me.engaged = false
	var firsts: int = box["first_shot_n"]
	foe.suppressed_until = -1
	foe.pos = me.pos + Vector2(20.0, 0.0)
	p.fired(foe, 20.0, false)
	p.fired(foe, 20.0, true)
	p.fired(foe, 20.0, true)
	check(box["shots"] == shots + 3 and box["bursts"] == bursts + 1, "3 rounds, 1 burst (%d, %d)" % [box["shots"] - shots, box["bursts"] - bursts])
	check(box["first_shot_n"] == firsts + 1 and me.engaged, "time to first shot booked once")
	check(is_equal_approx(float(me.soldier.usage[&"medium_acc"]) - acc, 1.5), "medium accuracy usage 0.5 a round")
	check(is_equal_approx(float(me.soldier.usage[Stats.GROUPING]) - grouping, 0.6), "grouping usage on the follow-ups")
	if e._f_suppress:
		check(foe.suppressed_until > e._tick, "the target is suppressed")
	check(foe.pinned_tick == e._tick, "the target is pinned")
	e.step()
	check(me.target == foe, "the engine sees who he is shooting at (crossfire, guardian angel)")
	var reload := float(me.soldier.usage[Stats.RELOAD])
	p.reload_started()
	check(is_equal_approx(float(me.soldier.usage[Stats.RELOAD]) - reload, 1.0), "a reload credits Reload usage")
	p.detach()


func test_his_ability_tiers_reach_the_rifle_knobs() -> void:
	var m := _match()
	var p: MatchPilot = m[1]
	var me: MatchEngine.Combatant = p.combatant()
	check(FpsAbilityFx.reload_mult(p.ability_tiers()) == 1.0, "no abilities: stock rifle")
	me.soldier.abilities = [{"id": &"quick_hands", "tier": Abilities.GOLD}, {"id": &"headhunter", "tier": Abilities.GOLD},
		{"id": &"run_and_gun", "tier": Abilities.GOLD}, {"id": &"marathoner", "tier": Abilities.GOLD}]
	var tiers := p.ability_tiers()
	check(FpsAbilityFx.reload_mult(tiers) < 1.0, "Quick Hands: faster reload")
	check(FpsAbilityFx.headshot_bonus(tiers) > 0.0, "Headhunter: headshot chance")
	check(FpsAbilityFx.move_cut(tiers) > 0.0 and FpsAbilityFx.fatigue_cut(tiers) > 0.0, "Run & Gun and Marathoner")
	p.detach()


## His spread-cone multiplier, as PilotMode applies it.
func _cone(p: MatchPilot, target: MatchEngine.Combatant, dist: float, fresh := false, follow_up := false) -> float:
	return FpsAbilityFx.spread_mult(p.hit_mult(target, dist, fresh, follow_up))


func test_hits_land_once_and_only_on_enemies() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	var mate: MatchEngine.Combatant = e.squads[0][1]
	var mid := Vector2.ZERO
	for s: Vector2 in e.arena.cover_spots:
		mid += s
	me.pos = mid / e.arena.cover_spots.size()
	foe.pos = me.pos + Vector2(20.0, 0.0)
	check(not me.in_zone() and not ArenaMap.in_spawn_zone(foe.team, foe.pos), "set-up: both out of the spawn zones")
	foe.spawn_tick = -1000
	foe.hp = 100.0
	var hits: int = e._result.box[me.soldier.id]["hits"]
	check(not p.land(mate, 20.0, false), "no friendly fire")
	check(p.land(foe, 20.0, false), "a hit on an enemy counts")
	var lost := 100.0 - foe.hp
	check(lost > 0.0 and lost <= 20.0, "his Strength soaks it, once (%.1f of 20)" % lost)
	check(e._result.box[me.soldier.id]["hits"] == hits + 1, "box hits")
	p.detach()

## Stands in for PilotFire: the bursts the engine hands over (`fire`: how many it fires, -1 all; `duck`: ducks()).
class FakeFire extends RefCounted:
	var calls: Array = []
	var fire := -1
	var duck := false

	func volley(c: MatchEngine.Combatant, target: MatchEngine.Combatant, shots: int, aim: float, follow: float, k: float) -> int:
		calls.append({"c": c, "target": target, "shots": shots, "aim": aim, "follow": follow, "k": k})
		return shots if fire < 0 else mini(fire, shots)

	func ducks(_c: MatchEngine.Combatant) -> bool:
		return duck


## A resolver that answers nothing (void volley, no ducks()): every round counts as fired.
class OldFire extends RefCounted:
	var n := 0

	func volley(_c: MatchEngine.Combatant, _t: MatchEngine.Combatant, _s: int, _a: float, _f: float, _k: float) -> void:
		n += 1


func test_live_fire_discipline_refunds_held_rounds() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	var ff := FakeFire.new()
	p.resolver = ff
	ff.fire = 2
	foe.mag = 15
	var box: Dictionary = e._result.box[foe.soldier.id]
	box["shots"] = 5
	p.queue_volley(foe, me, 5, 0.5, 0.4, false)
	check(foe.mag == 18 and int(box["shots"]) == 2, "a 2-round burst: 3 rounds back in the magazine (mag %d, shots %d)" % [foe.mag, box["shots"]])
	foe.mag = MatchEngine.mag_size() - 1
	p.queue_volley(foe, me, 5, 0.5, 0.4, false)
	check(foe.mag == MatchEngine.mag_size(), "never more than a full magazine")
	var old := OldFire.new()
	p.resolver = old
	foe.mag = 10
	p.queue_volley(foe, me, 5, 0.5, 0.4, false)
	check(old.n == 1 and foe.mag == 10, "a resolver that does not answer fires them all")
	p.resolver = ff
	ff.duck = true
	for i in p.react_ticks(foe, me) + 2:
		e._tick += 1
		check(not p.may_fire(foe, me, 20.0), "rattled and ducking: no fire")
	ff.duck = false
	e._tick += 1
	check(p.may_fire(foe, me, 20.0), "steady again: he fires")
	p.detach()


func test_live_fire_reacts_then_holds_the_trigger() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	check(not p.is_live(), "no resolver: the engine's dice")
	p.resolver = FakeFire.new()
	foe.suppressed_until = -1
	var rt := p.react_ticks(foe, me)
	check(rt >= 1, "a reaction of at least a tick (%d)" % rt)
	var fired := []
	for i in rt + 4:
		e._tick += 1
		fired.append(p.may_fire(foe, me, 20.0))
	check(not fired.slice(0, rt).has(true), "nothing before he reacts (%s)" % [fired])
	check(not fired.slice(rt).has(false), "then every tick: full auto (%s)" % [fired])
	e._tick += MatchPilot.LOSE_TICKS + 1
	check(not p.may_fire(foe, me, 20.0), "lost him for a while: reacts again")
	foe._stats[Stats.AWARENESS] = 20.0
	var slow := p.react_ticks(foe, me)
	foe._stats[Stats.AWARENESS] = 95.0
	check(p.react_ticks(foe, me) < slow, "Awareness reacts faster")
	p.difficulty = 0
	var recruit := p.react_ticks(foe, me)
	p.difficulty = 2
	check(recruit > p.react_ticks(foe, me), "Recruit slower than Veteran at him")
	p.detach()


func test_live_fire_hands_bursts_over_without_cover_dice() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var pair := _face_off(e)
	var me: MatchEngine.Combatant = pair[0]
	var foe: MatchEngine.Combatant = pair[1]
	var ff := FakeFire.new()
	check(not p.queue_volley(foe, me, 5, 0.5, 0.4, false), "no resolver: dice")
	p.resolver = ff
	p.difficulty = 1
	check(p.queue_volley(foe, me, 5, 0.5, 0.4, true), "a resolver takes the burst")
	var v: Dictionary = ff.calls[0]
	check(v["shots"] == 5 and is_equal_approx(v["aim"], 0.5 / MatchEngine.COVER_HIT_MULT), "cover's dice divided out (the crate stops rounds)")
	check(v["k"] == 1.0, "Regular: no aim change")
	p.difficulty = 2
	p.queue_volley(foe, me, 5, 0.5, 0.4, false)
	check(ff.calls[1]["k"] < 1.0, "Veteran aims tighter at him")
	p.queue_volley(me, foe, 5, 0.5, 0.4, false)
	check(ff.calls[2]["k"] == 1.0, "difficulty is only fire at him")
	var hp := me.hp
	var hits: int = e._result.box[foe.soldier.id]["hits"]
	var mid := Vector2.ZERO
	for s: Vector2 in e.arena.cover_spots:
		mid += s
	me.pos = mid / e.arena.cover_spots.size()
	foe.pos = me.pos + Vector2(20.0, 0.0)
	check(p.land_from(foe, me, 20.0, false) == 0 and me.hp < hp, "an AI round lands on him")
	check(e._result.box[foe.soldier.id]["hits"] == hits + 1, "on the shooter's box")
	check(p.land_from(foe, e.squads[1][1], 20.0, false) == -1, "no friendly fire")
	me.hp = 1.0
	check(p.land_from(foe, me, 20.0, false) == 1 and not me.alive, "a kill")
	p.detach()


func test_live_fire_engine_rolls_no_dice() -> void:
	var m := _match()
	var e: MatchEngine = m[0]
	var p: MatchPilot = m[1]
	var ff := FakeFire.new()
	p.resolver = ff
	var hits := 0
	for i in 120:
		e.step()
	for squad in e.squads:
		for c: MatchEngine.Combatant in squad:
			if c.soldier.id != p.soldier_id:
				hits += int(e._result.box[c.soldier.id]["hits"])
	check(ff.calls.size() > 0, "the AI fired live bursts (%d)" % ff.calls.size())
	check(hits == 0, "no dice hits while the resolver holds the rounds (%d)" % hits)
	p.detach()
