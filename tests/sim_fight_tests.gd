extends SceneTree
## Phase 1 of the advanced soldier AI (see MatchEngine "Fight behaviour"): engagement states, fire rate by distance,
## strafe and fire, close quarters, and the rating curves behind them.
##  - the rating curves are smooth and monotone (a better Reload / Grouping / Composure / Sway / Agility / Strength soldier
##    acts earlier or better);
##  - close-range fire rate: a soldier with an enemy a few metres away fires clearly more often than one at 30 m, and the
##    legacy fight does not;
##  - close quarters: an adjacent enemy is the preferred target, the soldier does not walk on past him, a badly hurt one
##    breaks away (a tougher one fights on);
##  - strafe and fire: planted soldiers side-step within the leash, and more often with Sway and Agility;
##  - the switches work (legacy_fight == all four flags off), the fight is deterministic and a watched match equals the
##    simmed one, every engagement state shows up, and no game goes near the stalemate guard.
## Run: godot --headless --path . --script res://tests/sim_fight_tests.gd      MATCHES=<n> sweep size (default 24)

var _failures := 0
var _passes := 0
var _teams: Array = []


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	MatchEngine.stamina_v2 = false  # these measure the fight model, not stamina
	_teams = Season.new_franchise(777, 0).league.teams
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		printerr("FAIL: ", what)


func _run() -> void:
	_curves()
	_flags_and_determinism()
	_close_range_rate()
	_close_quarters()
	_strafe()
	_sprint()
	# (The earlier hill tests measure the older behaviours on their own.)
	MatchEngine.fight_hill = false
	_koth_commit()
	_teamwork()
	_decisions()
	MatchEngine.fight_hill = true
	_hill_tightening()
	_cover_and_zones()
	_sweep(int(OS.get_environment("MATCHES")) if OS.get_environment("MATCHES") != "" else 24)
	MatchEngine.legacy_fight = false
	print("Sim fight tests: %d passed, %d failed" % [_passes, _failures])
	quit(1 if _failures > 0 else 0)


func _soldier(id: int, over: Dictionary, base := 60) -> Soldier:
	var s := Soldier.new()
	s.id = id
	s.first_name = "Test"
	s.last_name = "S%d" % id
	s.age = 26
	s.stats = Stats.make_uniform(base)
	for k in over:
		s.stats[k] = over[k]
	for g in Stats.UPGRADABLE_GROUPS:
		s.group_caps[g] = 99
	return s


func _team(id: int, over := {}, base := 60) -> Team:
	var t := Team.new()
	t.id = id
	t.name = "Team %d" % id
	t.abbrev = "T%d" % id
	for i in Team.ROSTER_SIZE:
		t.roster.append(_soldier(id * 100 + i, over, base))
	t.auto_lineup()
	return t


## An engine one step into a game on the legacy field, with every soldier but the first of each side removed, the two
## placed `dist` apart on open ground in the middle of the map.
func _duel(a: Team, b: Team, seed_value: int, dist: float, legacy := false) -> MatchEngine:
	var e := MatchEngine.new()
	MatchEngine.legacy_fight = legacy  # read once, when the match starts
	# The duels measure phase 1 (fire rate by distance); the teamwork behaviours would add suppression to both duellists.
	MatchEngine.fight_focus = false
	MatchEngine.fight_suppress = false
	MatchEngine.fight_leap = false
	MatchEngine.fight_trade = false
	MatchEngine.fight_mood = false
	MatchEngine.fight_health = false
	MatchEngine.fight_react = false
	MatchEngine.fight_cover = false
	e.start(a, b, seed_value, ArenaMap.legacy(), Weather.clear(), 0.0)
	MatchEngine.legacy_fight = false
	MatchEngine.fight_focus = true
	MatchEngine.fight_suppress = true
	MatchEngine.fight_leap = true
	MatchEngine.fight_trade = true
	MatchEngine.fight_mood = true
	MatchEngine.fight_health = true
	MatchEngine.fight_react = true
	MatchEngine.fight_cover = true
	e.step()
	for sq in e.squads:
		for i in range(1, sq.size()):
			sq[i].alive = false
	var p := _open_pair(e.arena, dist)
	e.squads[0][0].pos = p[0]
	e.squads[0][0].prev_pos = p[0]
	e.squads[1][0].pos = p[1]
	e.squads[1][0].prev_pos = p[1]
	return e


## Two points `dist` apart with a clear line, outside both spawn zones, on a free spot of the field.
func _open_pair(field: ArenaMap, dist: float) -> Array:
	for y in range(-14, 15, 2):
		for x in range(-14, 15, 2):
			var p := Vector2(x, y)
			var q := p + Vector2(dist, 0.0)
			if not field.blocked(p) and not field.blocked(q) and field.line_of_sight(p, q) and field.walk_clear(p, q) \
					and not ArenaMap.in_spawn_zone(0, p) and not ArenaMap.in_spawn_zone(1, q) \
					and not ArenaMap.in_spawn_zone(0, q) and not ArenaMap.in_spawn_zone(1, p):
				return [p, q]
	return [Vector2(-dist / 2.0, 0.0), Vector2(dist / 2.0, 0.0)]


## Keeps the duellists alive for `ticks` ticks and returns the first one's [bursts, ticks he could fire in (not reloading)].
func _bursts_over(e: MatchEngine, ticks: int) -> Vector2:
	var shooter: MatchEngine.Combatant = e.squads[0][0]
	var id := shooter.soldier.id
	var before: int = e.result().box[id]["bursts"]
	var able := 0
	for _t in ticks:
		for sq in e.squads:
			sq[0].hp = 100.0
		if shooter.reload_ticks == 0:
			able += 1
		e.step()
	return Vector2(int(e.result().box[id]["bursts"]) - before, able)


func _curves() -> void:
	var weak := _team(1, {}, 30)
	var mid := _team(2, {}, 60)
	var top := _team(3, {}, 95)
	var fields := ["rate_mult", "close_gain", "react_floor", "commit_ticks", "strafe_duty", "strafe_speed", "cq_skill", "cq_target"]
	var cs: Array = []
	for t in [weak, mid, top]:
		var e := MatchEngine.new()
		e.start(t, _team(9, {}, 60), 5, ArenaMap.legacy(), Weather.clear(), 0.0)
		cs.append(e.squads[0][0])
	for f in fields:
		_check(cs[0].get(f) < cs[1].get(f) and cs[1].get(f) < cs[2].get(f), "%s rises with ratings (%.2f < %.2f < %.2f)" % [f, cs[0].get(f), cs[1].get(f), cs[2].get(f)])
	_check(cs[0].cq_break_hp > cs[1].cq_break_hp and cs[1].cq_break_hp > cs[2].cq_break_hp, "break-away HP falls with ratings (%.1f > %.1f > %.1f)" % [cs[0].cq_break_hp, cs[1].cq_break_hp, cs[2].cq_break_hp])
	# Each behaviour is driven by its own ratings: Reload alone moves the fire rate, Sway alone the strafing, Composure the commitment.
	var base := _combatant({})
	_check(_combatant({Stats.RELOAD: 95}).rate_mult > base.rate_mult, "Reload raises the fire rate")
	_check(_combatant({Stats.GROUPING: 95}).react_floor > base.react_floor, "Grouping sharpens the close-range reaction")
	_check(_combatant({Stats.COMPOSURE: 95}).commit_ticks > base.commit_ticks, "Composure lengthens the commitment")
	_check(_combatant({Stats.SWAY: 95}).strafe_duty > base.strafe_duty, "Sway raises the strafing")
	_check(_combatant({Stats.AGILITY: 95}).strafe_duty > base.strafe_duty, "Agility raises the strafing")
	_check(_combatant({Stats.STRENGTH: 95}).cq_break_hp < base.cq_break_hp, "Strength lets him fight on when hurt")
	# Smooth: a 1-point rating step never moves a constant by more than a few percent of its range.
	var prev := 0.0
	var worst := 0.0
	for r in range(30, 100):
		var v: float = _combatant({Stats.RELOAD: r, Stats.GROUPING: r, Stats.COMPOSURE: r}).rate_mult
		if r > 30:
			worst = maxf(worst, absf(v - prev))
			_check(v >= prev - 1e-6, "rate_mult never drops as ratings rise (at %d)" % r)
		prev = v
	_check(worst < 0.03, "rate_mult moves smoothly with ratings (largest 1-point step %.4f)" % worst)


func _combatant(over: Dictionary) -> MatchEngine.Combatant:
	var e := MatchEngine.new()
	e.start(_team(1, over, 60), _team(2, {}, 60), 5, ArenaMap.legacy(), Weather.clear(), 0.0)
	return e.squads[0][0]


func _hash(r: MatchResult) -> String:
	return "|".join([str(r.score), str(r.winner_index), str(r.games.size()), str(r.events), str(r.box)]).sha256_text()


func _flags_and_determinism() -> void:
	var a: Team = _teams[3]
	var b: Team = _teams[9]
	MatchEngine.legacy_fight = false
	var r1 := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	var r2 := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	_check(_hash(r1) == _hash(r2), "the fight is deterministic for a seed")
	var e := MatchEngine.new()
	e.record = true
	e.start(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev), 0.0)
	while e.step():
		pass
	_check(_hash(e.result()) == _hash(r1), "a watched match (record on) equals the simmed result")
	MatchEngine.legacy_fight = true
	var off1 := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	MatchEngine.legacy_fight = false
	MatchEngine.fight_states = false
	MatchEngine.fight_rate = false
	MatchEngine.fight_strafe = false
	MatchEngine.fight_cq = false
	MatchEngine.fight_sprint = false
	MatchEngine.fight_koth = false
	MatchEngine.fight_focus = false
	MatchEngine.fight_suppress = false
	MatchEngine.fight_leap = false
	MatchEngine.fight_trade = false
	MatchEngine.fight_mood = false
	MatchEngine.fight_health = false
	MatchEngine.fight_react = false
	MatchEngine.fight_cover = false
	MatchEngine.fight_zones = false
	MatchEngine.fight_hill = false
	var off2 := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	MatchEngine.fight_states = true
	MatchEngine.fight_rate = true
	MatchEngine.fight_strafe = true
	MatchEngine.fight_cq = true
	MatchEngine.fight_sprint = true
	MatchEngine.fight_koth = true
	MatchEngine.fight_focus = true
	MatchEngine.fight_suppress = true
	MatchEngine.fight_leap = true
	MatchEngine.fight_trade = true
	MatchEngine.fight_mood = true
	MatchEngine.fight_health = true
	MatchEngine.fight_react = true
	MatchEngine.fight_cover = true
	MatchEngine.fight_zones = true
	MatchEngine.fight_hill = true
	_check(_hash(off1) == _hash(off2), "legacy_fight equals all sixteen behaviour flags off")
	_check(_hash(off1) != _hash(r1), "switching the fight behaviours on changes the match")
	# legacy_combat implies the old fight too.
	MatchEngine.legacy_combat = true
	MatchEngine.legacy_movement = true
	var lc := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	MatchEngine.legacy_fight = true
	var lc2 := MatchEngine.simulate(a, b, 777, ArenaMap.for_team(a.abbrev), Weather.roll(777, a.abbrev))
	MatchEngine.legacy_fight = false
	MatchEngine.legacy_combat = false
	MatchEngine.legacy_movement = false
	_check(_hash(lc) == _hash(lc2), "the legacy combat model ignores the fight behaviours")


func _close_range_rate() -> void:
	var a := _team(1)
	var b := _team(2)
	var acc := {}
	for key in ["close_on", "far_on", "close_off", "far_off"]:
		acc[key] = Vector2.ZERO
	for s in range(12):
		acc["close_on"] += _bursts_over(_duel(a, b, 100 + s, 2.0), 60)
		acc["far_on"] += _bursts_over(_duel(a, b, 100 + s, 30.0), 60)
		acc["close_off"] += _bursts_over(_duel(a, b, 100 + s, 2.0, true), 60)
		acc["far_off"] += _bursts_over(_duel(a, b, 100 + s, 30.0, true), 60)
	var r := {}
	for key in acc:
		r[key] = acc[key].x / maxf(acc[key].y, 1.0)
	print("close-range fire rate (bursts per tick able to fire, 12 duels x 60 ticks): 2 m %.3f vs 30 m %.3f (fight on); %.3f vs %.3f (legacy fight)" % [r["close_on"], r["far_on"], r["close_off"], r["far_off"]])
	# The per-tick shot chance of a soldier on the move, by distance: falls steadily as the range grows (fight on), flat (legacy fight).
	for legacy in [false, true]:
		var e := _duel(a, b, 150, 20.0, legacy)
		var me: MatchEngine.Combatant = e.squads[0][0]
		me.prev_pos = me.pos + Vector2(1.0, 0.0)  # on the move: planted soldiers saturate the 0.9 cap close in
		var chances: Array[float] = []
		for d in [1.0, 2.5, 6.0, 12.0, 22.0, 35.0, 60.0]:
			chances.append(e.shot_chance(me, e.squads[1][0], d))
		print("shot chance by distance 1 / 2.5 / 6 / 12 / 22 / 35 / 60 m (%s): %s" % ["legacy fight" if legacy else "fight on", chances.map(func(v: float): return snappedf(v, 0.001))])
		if legacy:
			_check(chances[1] <= chances[4] * 1.01, "legacy fight: no boost at close range")
		else:
			_check(chances[1] > chances[3] and chances[3] > chances[4] and chances[4] > chances[6], "shot chance falls steadily with distance")
			_check(chances[1] >= chances[4] * 1.6, "an enemy at 2.5 m gets at least 1.6x the shot chance of one at 22 m (%.3f vs %.3f)" % [chances[1], chances[4]])
			_check(chances[2] > chances[3] * 1.1, "and 6 m more than 12 m")
	_check(r["close_on"] > r["far_on"], "in a duel the close enemy still draws more bursts than the far one (%.3f vs %.3f)" % [r["close_on"], r["far_on"]])
	# x1.4, not x2: the Phase 9 dice calibration (DiceCalibration.DICE_ENGAGE_MULT) raised every shot chance, legacy fight included,
	# and the fight-on one at 2 m now sits near the 0.9 cap, so the gap narrowed (was 0.32 vs 0.15, now ~0.41 vs 0.27).
	_check(r["close_on"] > r["close_off"] * 1.4, "at 2 m the new fight fires well above the legacy rate (%.3f vs %.3f)" % [r["close_on"], r["close_off"]])
	# Skill: sharp soldiers (Reload, Grouping, Composure) fire faster at 2 m than clumsy ones.
	var sharp := Vector2.ZERO
	var dull := Vector2.ZERO
	for s in range(12):
		sharp += _bursts_over(_duel(_team(3, {Stats.RELOAD: 95, Stats.GROUPING: 95, Stats.COMPOSURE: 95}), b, 200 + s, 2.0), 60)
		dull += _bursts_over(_duel(_team(4, {Stats.RELOAD: 20, Stats.GROUPING: 20, Stats.COMPOSURE: 20}), b, 200 + s, 2.0), 60)
	# x1.1: near the cap (see above) the skill gap compresses too.
	_check(sharp.x / maxf(sharp.y, 1.0) > dull.x / maxf(dull.y, 1.0) * 1.1, "a sharp soldier fires faster at 2 m than a clumsy one (%.3f vs %.3f)" % [sharp.x / sharp.y, dull.x / dull.y])


func _close_quarters() -> void:
	var a := _team(1)
	var b := _team(2)
	# Preferred target: B at 2 m and C at 12 m, both visible.
	var e := _duel(a, b, 301, 2.0)
	var me: MatchEngine.Combatant = e.squads[0][0]
	var near: MatchEngine.Combatant = e.squads[1][0]
	var far: MatchEngine.Combatant = e.squads[1][1]
	far.alive = true
	far.pos = me.pos + Vector2(12.0, 0.0) if not e.arena.blocked(me.pos + Vector2(12.0, 0.0)) else me.pos + Vector2(0.0, 12.0)
	far.prev_pos = far.pos
	me.visible = [near, far]
	var picked_near := 0
	for _i in 200:
		if e._pick_target(me, e.squads[0]) == near:
			picked_near += 1
	_check(picked_near > 140, "an adjacent enemy is the preferred target (%d of 200)" % picked_near)
	var e2 := _duel(a, b, 301, 2.0, true)
	var me2: MatchEngine.Combatant = e2.squads[0][0]
	var near2: MatchEngine.Combatant = e2.squads[1][0]
	var far2: MatchEngine.Combatant = e2.squads[1][1]
	far2.alive = true
	far2.pos = far.pos
	far2.prev_pos = far.pos
	me2.visible = [near2, far2]
	picked_near = 0
	for _i in 200:
		if e2._pick_target(me2, e2.squads[0]) == near2:
			picked_near += 1
	_check(picked_near < 130, "the legacy fight does not prefer him (%d of 200)" % picked_near)
	# Never walks past: his goal is where he stands while the enemy is on top of him, even though his role goal is far away.
	e = _duel(a, b, 302, 2.0)
	me = e.squads[0][0]
	me.visible = [e.squads[1][0]]
	me.last_contact_tick = e._tick
	me.hp = 100.0
	var goal := e._goal(me, e.squads[0], e.squads[1])
	_check(goal.is_equal_approx(me.pos), "he stands and fights an adjacent enemy instead of walking on (goal %s, pos %s)" % [goal, me.pos])
	# Breaking away: a hurt, jumpy soldier backs off; a tough one stays.
	var weak := _team(5, {Stats.COMPOSURE: 25, Stats.STRENGTH: 25, Stats.AGILITY: 25})
	var tough := _team(6, {Stats.COMPOSURE: 98, Stats.STRENGTH: 98, Stats.AGILITY: 98})
	for case in [[weak, true], [tough, false]]:
		e = _duel(case[0], b, 303, 2.0)
		me = e.squads[0][0]
		me.visible = [e.squads[1][0]]
		me.hp = 30.0
		e._goal(me, e.squads[0], e.squads[1])
		_check((e._tick < me.break_until) == case[1], "at 30 HP the %s soldier %s" % ["jumpy" if case[1] else "tough", "breaks away" if case[1] else "fights on"])
	# The break-away moves him away from the enemy.
	e = _duel(weak, b, 304, 2.0)
	me = e.squads[0][0]
	var foe: MatchEngine.Combatant = e.squads[1][0]
	var d0 := me.pos.distance_to(foe.pos)
	for _t in 3:
		me.hp = 12.0
		foe.hp = 100.0
		e.step()
	_check(me.pos.distance_to(foe.pos) > d0 + 0.5 or not me.alive, "a hurt soldier breaks away from the enemy on top of him (%.1f m -> %.1f m)" % [d0, me.pos.distance_to(foe.pos)])


func _strafe() -> void:
	var b := _team(2)
	var steps := {}
	for name in ["agile", "stiff"]:
		var t := _team(7, {Stats.SWAY: 95, Stats.AGILITY: 95} if name == "agile" else {Stats.SWAY: 15, Stats.AGILITY: 15})
		var n := 0
		var worst := 0.0
		for s in range(6):
			var e := _duel(t, b, 400 + s, 14.0)
			var me: MatchEngine.Combatant = e.squads[0][0]
			var start := me.pos
			var steps_here := 0
			for _tk in 80:
				for sq in e.squads:
					sq[0].hp = 100.0
				e.step()
				if me.strafe_tick == e._tick:
					steps_here += 1
				worst = maxf(worst, me.pos.distance_to(start))
			n += steps_here
		steps[name] = n
		_check(worst < 80.0, "strafing stays near where he stood")
	print("strafe steps over 6 duels x 80 ticks: agile %d, stiff %d" % [steps["agile"], steps["stiff"]])
	_check(steps["agile"] > 0, "soldiers strafe while fighting")
	_check(steps["agile"] > steps["stiff"], "Sway and Agility raise the strafing (%d vs %d)" % [steps["agile"], steps["stiff"]])
	# Leash: a planted soldier's strafing never carries him further than the leash plus a stride from the anchor.
	var e := _duel(_team(8, {Stats.SWAY: 95, Stats.AGILITY: 95}), b, 410, 14.0)
	var me: MatchEngine.Combatant = e.squads[0][0]
	var farthest := 0.0
	for _tk in 120:
		for sq in e.squads:
			sq[0].hp = 100.0
		e.step()
		if me.strafe_anchor != Vector2.INF:
			farthest = maxf(farthest, me.pos.distance_to(me.strafe_anchor))
	_check(farthest <= MatchEngine.STRAFE_LEASH_M + 2.0, "strafing stays within the leash of its anchor (%.1f m)" % farthest)


func _sweep(n: int) -> void:
	var fields: Array = [""] + ArenaMap.authored()
	var seen := {}
	var near_guard := 0
	var games := 0
	var violations := 0
	var inside := 0
	var zone_fire := 0
	var zone_seen := 0
	var last_bursts := {}
	var last_hp := {}
	var last_deaths := {}
	var t0 := Time.get_ticks_msec()
	for i in n:
		var a: Team = _teams[(i * 7) % _teams.size()]
		var b: Team = _teams[(i * 7 + 3) % _teams.size()]
		if a == b:
			b = _teams[(i * 7 + 4) % _teams.size()]
		var f: String = fields[i % fields.size()]
		var field := ArenaMap.legacy() if f == "" else ArenaMap.for_team(f)
		var e := MatchEngine.new()
		last_bursts.clear()
		last_hp.clear()
		last_deaths.clear()
		e.start(a, b, 30000 + i * 11, field, Weather.roll(30000 + i * 11, a.abbrev), 0.0)
		var reset_step := true
		while e.step():
			var was_reset := reset_step
			reset_step = e._need_round or e._need_game
			for c: MatchEngine.Combatant in e._everyone:
				if c.alive:
					seen[c.eng] = true
					# Inside a zone this tick and the last (a step across the line between acting and moving does not count):
					# no burst fired, no hit taken.
					var key: int = c.soldier.id
					var bursts: int = e._result.box[key]["bursts"]
					var deaths: int = e._result.box[key]["deaths"]
					if not was_reset and not reset_step and deaths == int(last_deaths.get(key, deaths)) and (ArenaMap.in_spawn_zone(0, c.prev_pos) or ArenaMap.in_spawn_zone(1, c.prev_pos)):
						if c.in_zone() and bursts > int(last_bursts.get(key, bursts)):
							zone_fire += 1
						if c.spawn_safe() and c.hp < float(last_hp.get(key, c.hp)):
							zone_seen += 1
					last_bursts[key] = bursts
					last_deaths[key] = deaths
					last_hp[key] = c.hp
		violations += e.ammo_violations
		for g: Dictionary in e.result().games:
			games += 1
			if float(g["duration_s"]) >= 0.9 * MatchEngine.ARENA_SAFETY_LIMIT_S:
				near_guard += 1
		for sq in e.squads:
			for c: MatchEngine.Combatant in sq:
				if c.alive and field.blocked(c.pos):
					inside += 1
	print("fight sweep: %d matches, %d games, %.1f s wall; engagement states seen %s" % [n, games, (Time.get_ticks_msec() - t0) / 1000.0, seen.keys()])
	for st in [MatchEngine.ENG_ADVANCE, MatchEngine.ENG_ENGAGE, MatchEngine.ENG_HOLD, MatchEngine.ENG_REPOSITION]:
		_check(seen.has(st), "engagement state '%s' shows up" % MatchEngine.ENG_NAMES[st])
	_check(near_guard == 0, "no game goes near the stalemate guard (%d of %d)" % [near_guard, games])
	_check(violations == 0, "nobody fires empty or while reloading (%d)" % violations)
	_check(zone_fire == 0 and zone_seen == 0, "nobody in a spawn zone fires or is targeted (%d, %d)" % [zone_fire, zone_seen])
	_check(inside == 0, "nobody ends inside a prop (%d)" % inside)


## Distance covered by the squad's soldiers over `ticks` ticks from the spawn, with every fight behaviour as set.
func _spawn_walk(sprint_on: bool, seed_value: int) -> float:
	MatchEngine.fight_sprint = sprint_on
	var e := MatchEngine.new()
	e.start(_team(1), _team(2), seed_value, ArenaMap.legacy(), Weather.clear(), 0.0)
	MatchEngine.fight_sprint = true
	e.step()
	var total := 0.0
	var prev := {}
	for c in e.squads[0]:
		prev[c] = c.pos
	for _t in 14:
		e.step()
		for c in e.squads[0]:
			total += c.pos.distance_to(prev[c])
			prev[c] = c.pos
	return total


func _sprint() -> void:
	var on := 0.0
	var off := 0.0
	for s in range(4):
		on += _spawn_walk(true, 500 + s)
		off += _spawn_walk(false, 500 + s)
	print("distance covered in 14 ticks from the spawn, 4 matches: sprint %.0f m vs %.0f m" % [on, off])
	_check(on > off * 1.25, "with no enemy near soldiers advance clearly faster (%.0f vs %.0f m)" % [on, off])
	# The sprint is rated: Endurance and Speed.
	var weak := _combatant({Stats.ENDURANCE: 20, Stats.SPEED: 20})
	var fit := _combatant({Stats.ENDURANCE: 95, Stats.SPEED: 95})
	_check(fit.sprint > weak.sprint and weak.sprint >= MatchEngine.SPRINT_MULT_MIN - 0.001 and fit.sprint <= MatchEngine.SPRINT_MULT_MAX + 0.001, "sprint rises with Endurance and Speed (%.2f vs %.2f)" % [weak.sprint, fit.sprint])


## How many of 24 seeds a Frontman `dist` m from an unheld point (Objective IQ `iq`) goes to contest it in one decision round.
func _hill_joins(iq: int, dist: float, flag: bool) -> int:
	var joins := 0
	for seed_value in range(24):
		MatchEngine.fight_koth = flag
		var e := MatchEngine.new()
		e.start_from(_team(1, {Stats.OBJ_IQ: iq}), _team(2), 600 + seed_value, ArenaMap.legacy(), Weather.clear(), 0.0, 1, 0, 0)
		MatchEngine.fight_koth = true
		e.step()
		var me: MatchEngine.Combatant = null
		for c in e.squads[0]:
			c.goes_point = false
			if c.role == Scheme.Role.FRONTMAN and me == null:
				me = c
		for c in e.squads[1]:
			c.alive = false
		e.squads[1][0].alive = true
		e.squads[1][0].pos = ArenaMap.world(1, Vector2(-5.0, 0.0))
		me.pos = ArenaMap.HILL.get_center() + Vector2(dist, 0.0)
		me.falling_back = false
		e._point_decisions()
		joins += 1 if me.goes_point else 0
	return joins


## A non-Center near an unheld point steps in to contest it, from further away with Objective IQ.
func _koth_commit() -> void:
	var near_on := _hill_joins(60, 6.0, true)
	var near_off := _hill_joins(60, 6.0, false)
	var smart := _hill_joins(95, 18.0, true)
	var dull := _hill_joins(20, 18.0, true)
	var far_on := _hill_joins(95, 40.0, true)
	var far_off := _hill_joins(95, 40.0, false)
	print("hill joins out of 24: 6 m on %d off %d; 18 m smart %d dull %d; 40 m on %d off %d" % [near_on, near_off, smart, dull, far_on, far_off])
	_check(near_on == 24 and near_on > near_off, "a soldier close to an unheld point always steps in (%d, off %d)" % [near_on, near_off])
	_check(smart > dull + 6, "from 18 m the high Objective IQ soldier steps in far more often (%d vs %d)" % [smart, dull])
	_check(far_on <= far_off + 3, "a soldier 40 m away is not pulled in (%d vs %d)" % [far_on, far_off])


## A 3-on-1 scene: soldier 0 of team A with three visible enemies (hp 100 each) 10 m away; returns [engine, me, enemies].
func _scene(tw: int, aw := 60, seed_value := 700) -> Array:
	var e := MatchEngine.new()
	e.start(_team(1, {Stats.TEAMWORK: tw, Stats.AWARENESS: aw}), _team(2), seed_value, ArenaMap.legacy(), Weather.clear(), 0.0)
	e.step()
	var me: MatchEngine.Combatant = e.squads[0][0]
	var foes: Array = []
	var p := _open_pair(e.arena, 10.0)
	me.pos = p[0]
	me.prev_pos = p[0]
	for i in 3:
		var f: MatchEngine.Combatant = e.squads[1][i]
		f.pos = p[1] + Vector2(0.0, 1.5 * i)
		f.prev_pos = f.pos
		f.hp = 100.0
		foes.append(f)
	for i in range(3, 5):
		e.squads[1][i].alive = false
	me.visible = foes.duplicate()
	return [e, me, foes]


func _picked(sc: Array, who: int, n := 300) -> int:
	var count := 0
	for _i in n:
		if sc[0]._pick_target(sc[1], sc[0].squads[0]) == sc[2][who]:
			count += 1
	return count


func _teamwork() -> void:
	# Focus fire: the called target draws more of the squad's fire, more so with Teamwork; wounded enemies first.
	var ratios := {}
	for tw in [95, 1]:
		var sc0 := _scene(tw)
		var uncalled := _picked(sc0, 2)
		sc0[0].call_target[0] = sc0[2][2]
		sc0[0]._call_tick[0] = sc0[0]._tick
		var called := _picked(sc0, 2)
		ratios[tw] = float(called) / maxf(uncalled, 1)
	print("called target picked vs not called (ratio): Teamwork 95 %.2f, Teamwork 1 %.2f" % [ratios[95], ratios[1]])
	_check(ratios[95] > 1.5 and ratios[95] > ratios[1] * 1.3, "the called target draws far more fire from a high-Teamwork soldier than a low one (%.2f vs %.2f)" % [ratios[95], ratios[1]])
	var wd := _scene(95)
	wd[2][1].hp = 25.0
	_check(_picked(wd, 1) > _picked(wd, 0) + 60, "a wounded enemy is finished first")
	var sc := _scene(60)
	var e: MatchEngine = sc[0]
	e.call_target[0] = null
	var other: MatchEngine.Combatant = e.squads[0][1]
	var center: MatchEngine.Combatant = null
	for c in e.squads[0]:
		if c.role == Scheme.Role.CENTER:
			center = c
	if other.role != Scheme.Role.CENTER:
		e._make_call(other, sc[2][0])
		_check(e.call_target[0] == sc[2][0], "the first shot makes the call")
		if center != null:
			e._make_call(center, sc[2][1])
			_check(e.call_target[0] == sc[2][1], "the Center's target overrides it")
	# Suppression: Grouping and Strength deal it, Composure resists it, cover adds to it.
	var a := _scene(60)
	var ae: MatchEngine = a[0]
	var shooter: MatchEngine.Combatant = ae.squads[0][0]
	var victim: MatchEngine.Combatant = ae.squads[1][0]
	victim.suppressed_until = -1
	ae._suppress(shooter, victim)
	var base_t := victim.suppressed_until - ae._tick
	_check(base_t >= 1, "a burst suppresses the target (%d ticks)" % base_t)
	var strong := _combatant({Stats.GROUPING: 95, Stats.STRENGTH: 95})
	var weak := _combatant({Stats.GROUPING: 20, Stats.STRENGTH: 20})
	_check(strong.sup_power > weak.sup_power * 1.4, "Grouping and Strength deal more suppression (%.2f vs %.2f)" % [strong.sup_power, weak.sup_power])
	var calm := _combatant({Stats.COMPOSURE: 95})
	var jumpy := _combatant({Stats.COMPOSURE: 20})
	_check(calm.sup_resist < jumpy.sup_resist - 0.2, "Composure resists suppression (%.2f vs %.2f)" % [calm.sup_resist, jumpy.sup_resist])
	victim.cover_spot = victim.pos
	victim.suppressed_until = -1
	ae._suppress(shooter, victim)
	_check(victim.suppressed_until - ae._tick >= base_t, "cover does not lessen it")
	victim.suppressed_until = ae._tick + 4
	var sup_chance: float = ae.shot_chance(victim, shooter, 15.0)
	victim.suppressed_until = -1
	var free_chance: float = ae.shot_chance(victim, shooter, 15.0)
	_check(sup_chance < free_chance * 0.85, "a suppressed soldier fires less (%.3f vs %.3f)" % [sup_chance, free_chance])
	victim.peeking = true
	victim.suppressed_until = ae._tick + 4
	victim.phase_end = ae._tick + 10
	ae._rhythm(victim, 0.5)
	_check(not victim.peeking, "a suppressed soldier in cover stays down")
	# Leapfrog: held up while a teammate bounds, for as long as his Teamwork allows.
	for case in [[95, true], [1, false]]:
		var l := _scene(case[0])
		var le: MatchEngine = l[0]
		var me: MatchEngine.Combatant = l[1]
		var mate: MatchEngine.Combatant = le.squads[0][1]
		mate.pos = me.pos + Vector2(4.0, 0.0)
		mate.posture = MatchEngine.POSTURE_BOUND
		var holds := 0
		for _i in 10:
			if not le._leap_hold(me, le.squads[0]):
				break
			holds += 1
		_check((holds > 0) == case[1], "Teamwork %d: waits while a teammate bounds: %s (%d ticks)" % [case[0], str(case[1]), holds])
		if case[1]:
			_check(holds <= MatchEngine.LEAP_WAIT_MAX + 1, "and the wait ends (%d ticks)" % holds)
	var far := _scene(95)
	var fm: MatchEngine.Combatant = far[0].squads[0][1]
	fm.pos = far[1].pos + Vector2(30.0, 0.0)
	fm.posture = MatchEngine.POSTURE_BOUND
	_check(not far[0]._leap_hold(far[1], far[0].squads[0]), "a bounding teammate far away does not hold him")
	_check(_combatant({Stats.SPEED: 95, Stats.AGILITY: 95}).leap_dash > _combatant({Stats.SPEED: 20, Stats.AGILITY: 20}).leap_dash, "Speed and Agility make the dash faster")
	# Trade: teammates near the fallen turn on the killer, sooner with Awareness; the far ones do not.
	var starts := {}
	for aw in [95, 20]:
		var t := _scene(60, aw)
		var te: MatchEngine = t[0]
		var fallen: MatchEngine.Combatant = te.squads[0][1]
		var near: MatchEngine.Combatant = te.squads[0][2]
		var distant: MatchEngine.Combatant = te.squads[0][3]
		fallen.pos = t[1].pos + Vector2(3.0, 0.0)
		near.pos = fallen.pos + Vector2(4.0, 0.0)
		distant.pos = fallen.pos + Vector2(60.0, 0.0)
		var killer: MatchEngine.Combatant = t[2][0]
		te._trade(killer, fallen, te.squads[0])
		_check(near.retal_target == killer and near.retal_until > te._tick, "a teammate near the fallen turns on the killer")
		_check(distant.retal_target == null, "one far away does not")
		starts[aw] = near.retal_start - te._tick
	_check(starts[20] > starts[95], "a low-Awareness soldier reacts later (%d vs %d ticks)" % [starts[20], starts[95]])
	# With no sight of the killer he turns toward where he was.
	var h := _scene(60)
	var he: MatchEngine = h[0]
	var me2: MatchEngine.Combatant = h[1]
	me2.visible = []
	me2.retal_pos = me2.pos + Vector2(20.0, 0.0)
	me2.retal_start = he._tick
	me2.retal_until = he._tick + 8
	he._goal(me2, he.squads[0], he.squads[1])
	_check(me2.threat_pos.is_equal_approx(me2.retal_pos), "with no sight of him he turns toward where the killer was")


## A spot with usable cover within the fall-back radius of an enemy at `threat`, found on the field itself.
func _cover_scene(over := {}, seed_value := 800) -> Array:
	var e := MatchEngine.new()
	e.start(_team(1, over), _team(2), seed_value, ArenaMap.legacy(), Weather.clear(), 0.0)
	e.step()
	var me: MatchEngine.Combatant = e.squads[0][0]
	var foe: MatchEngine.Combatant = e.squads[1][0]
	for sq in e.squads:
		for i in range(1, sq.size()):
			sq[i].alive = false
	for y in range(-12, 13, 3):
		for x in range(-12, 13, 3):
			var p := Vector2(x, y)
			var q := p + Vector2(14.0, 0.0)
			if e.arena.blocked(p) or e.arena.blocked(q) or not e.arena.line_of_sight(p, q):
				continue
			if e.arena.find_cover(p, q, MatchEngine.FALLBACK_RADIUS) != Vector2.INF and not ArenaMap.in_spawn_zone(0, p) \
					and not ArenaMap.in_spawn_zone(1, q) and not ArenaMap.in_spawn_zone(0, q) and not ArenaMap.in_spawn_zone(1, p):
				me.pos = p
				me.prev_pos = p
				foe.pos = q
				foe.prev_pos = q
				me.visible = [foe]
				me.cover_spot = Vector2.INF
				return [e, me, foe]
	return [e, me, foe]


func _decisions() -> void:
	# Score and mode awareness: the mood is the lead, stronger late; it is felt as far as Objective IQ.
	var m := _scene(60)
	var me: MatchEngine = m[0]
	me._mode = MatchEngine.MODE_TDM
	me._arena_score = [10.0, 4.0]
	me._update_mood()
	var early: float = me.mood[0]
	me._arena_score = [40.0, 20.0]
	me._update_mood()
	_check(me.mood[0] > 0.0 and me.mood[1] < 0.0 and absf(me.mood[0] + me.mood[1]) < 0.001, "the leader's mood is positive, the trailer's negative (%.2f / %.2f)" % [me.mood[0], me.mood[1]])
	_check(me.mood[0] > early * 1.5, "the same lead matters more late in the game (%.2f vs %.2f)" % [me.mood[0], early])
	me._arena_score = [25.0, 25.0]
	me._update_mood()
	_check(me.mood[0] == 0.0 and me.mood[1] == 0.0, "level scores are neutral")
	_check(_combatant({Stats.OBJ_IQ: 95}).mood_iq > _combatant({Stats.OBJ_IQ: 20}).mood_iq + 0.5, "Objective IQ sets how much of it he feels")
	# King of the Hill: a trailing soldier steps in from further away, a leading one from nearer; more with Breach.
	var joins := {}
	for case in [["trail", -1.0, 95, 28.0], ["lead", 1.0, 95, 28.0], ["trail_dull", -1.0, 5, 28.0], ["lead_near", 1.0, 95, 10.0], ["even", 0.0, 95, 28.0]]:
		var n := 0
		for seed_value in range(16):
			var e := MatchEngine.new()
			e.start_from(_team(1, {Stats.OBJ_IQ: case[2], Stats.BREACH: case[2]}), _team(2), 900 + seed_value, ArenaMap.legacy(), Weather.clear(), 0.0, 1, 0, 0)
			e.step()
			var f: MatchEngine.Combatant = null
			for c in e.squads[0]:
				c.goes_point = false
				if c.role == Scheme.Role.FRONTMAN and f == null:
					f = c
			for c in e.squads[1]:
				c.alive = false
			e.squads[1][0].alive = true
			e.squads[1][0].pos = ArenaMap.world(1, Vector2(-5.0, 0.0))
			f.pos = ArenaMap.HILL.get_center() + Vector2(case[3], 0.0)
			f.falling_back = false
			e.mood = [case[1], -case[1]]
			e._point_decisions()
			n += 1 if f.goes_point else 0
		joins[case[0]] = n
	print("hill joins out of 16: trailing %d, leading %d, trailing with low IQ %d, leading but close %d, level %d" % [joins["trail"], joins["lead"], joins["trail_dull"], joins["lead_near"], joins["even"]])
	_check(joins["trail"] > joins["even"] and joins["even"] >= joins["lead"], "a trailing team contests from further out than a leading one")
	_check(joins["trail"] > joins["trail_dull"], "Objective IQ and Breach drive how far (%d vs %d)" % [joins["trail"], joins["trail_dull"]])
	_check(joins["lead_near"] >= 12, "but a leading soldier next to the point still steps in (%d)" % joins["lead_near"])
	# Health: hurt soldiers fall back to cover, calm ones fight on longer; Awareness notices the empty magazine.
	var results := {}
	for case in [["hurt_jumpy", {Stats.COMPOSURE: 1}, 30.0, 20], ["hurt_calm", {Stats.COMPOSURE: 99}, 30.0, 20], ["healthy", {Stats.COMPOSURE: 1}, 100.0, 20],
			["empty_aware", {Stats.AWARENESS: 99, Stats.RELOAD: 1}, 100.0, 4], ["empty_unaware", {Stats.AWARENESS: 1}, 100.0, 4]]:
		var sc := _cover_scene(case[1])
		var e: MatchEngine = sc[0]
		var c: MatchEngine.Combatant = sc[1]
		c.hp = case[2]
		c.mag = case[3]
		e._health_check(c, sc[2])
		results[case[0]] = c.cover_spot != Vector2.INF
	_check(results["hurt_jumpy"] and not results["hurt_calm"] and not results["healthy"], "a hurt jumpy soldier falls back to cover, a calm one and a healthy one do not (%s)" % str(results))
	_check(results["empty_aware"] and not results["empty_unaware"], "an aware soldier breaks off to reload with a nearly empty magazine, an unaware one does not")
	var held := _cover_scene({Stats.COMPOSURE: 1})
	held[1].hp = 20.0
	held[0]._health_check(held[1], held[2])
	_check(held[0]._tick < held[1].hold_until or held[1].cover_spot == Vector2.INF, "he then holds there instead of bounding on")
	# Reaction: an enemy appearing out of his facing cone costs a low-Awareness soldier a moment, a sharp one none.
	var reacts := {}
	for aw in [1, 99]:
		var r := _scene(60, aw)
		var re: MatchEngine = r[0]
		var rm: MatchEngine.Combatant = r[1]
		rm.facing = (r[2][0].pos - rm.pos).normalized() * -1.0
		rm.seen_tick = -100
		re._react_check(rm, r[2][0])
		reacts[aw] = rm.react_until - re._tick
	_check(reacts[1] > 0 and reacts[99] <= 0, "a surprised-by-flank low-Awareness soldier is slow to answer, a sharp one is not (%d vs %d ticks)" % [reacts[1], reacts[99]])
	var facing_ok := _scene(60, 1)
	facing_ok[1].facing = (facing_ok[2][0].pos - facing_ok[1].pos).normalized()
	facing_ok[1].seen_tick = -100
	facing_ok[0]._react_check(facing_ok[1], facing_ok[2][0])
	_check(facing_ok[1].react_until <= facing_ok[0]._tick, "an enemy in front of him costs nothing")
	# Surprise: hit by a shooter he cannot see turns him toward it for a moment, longer with low Awareness; it costs him shots.
	var surprise := {}
	for aw in [1, 99]:
		var sc := _scene(60, aw)
		var e: MatchEngine = sc[0]
		var shooter: MatchEngine.Combatant = sc[2][0]
		var target: MatchEngine.Combatant = sc[1]
		target.visible = []
		target.facing = Vector2.UP
		target.hp = 100.0
		shooter.visible = [target]
		e._fire(shooter, e.squads[1], e.squads[0], target, &"medium", 10.0)
		surprise[aw] = [target.surprise_until - e._tick, target.facing.dot((shooter.pos - target.pos).normalized())]
	_check(surprise[1][0] > surprise[99][0] and surprise[99][0] >= 0, "a hit from an unseen shooter unsettles a low-Awareness soldier longer (%d vs %d ticks)" % [surprise[1][0], surprise[99][0]])
	_check(surprise[1][1] > 0.99 or surprise[1][0] <= 0, "and turns him toward it")
	var calm_sc := _scene(60, 1)
	var cm: MatchEngine.Combatant = calm_sc[1]
	var calm_chance: float = calm_sc[0].shot_chance(cm, calm_sc[2][0], 12.0)
	cm.surprise_until = calm_sc[0]._tick + 3
	_check(calm_sc[0].shot_chance(cm, calm_sc[2][0], 12.0) < calm_chance * 0.7, "a surprised soldier fires less")


## A scene with an open spot 20 m from a foe and usable cover within reach.
func _cover_and_zones() -> void:
	# Spawn zones of either team: nobody inside sees or is seen as a target and nobody fires out.
	var e := MatchEngine.new()
	e.start(_team(1), _team(2), 910, ArenaMap.legacy(), Weather.clear(), 0.0)
	e.step()
	var me: MatchEngine.Combatant = e.squads[0][0]
	var foe: MatchEngine.Combatant = e.squads[1][0]
	for sq in e.squads:
		for i in range(1, sq.size()):
			sq[i].alive = false
	var open := _open_pair(e.arena, 14.0)
	for case in [["own zone", Vector2(-ArenaMap.START_X - 2.0, 0.0)], ["enemy zone", Vector2(ArenaMap.START_X + 2.0, 0.0)]]:
		var inner := Vector2(case[1])
		me.pos = inner
		me.prev_pos = inner
		foe.pos = Vector2(inner.x + (10.0 if inner.x < 0.0 else -10.0), inner.y)
		foe.prev_pos = foe.pos
		if not e.arena.line_of_sight(me.pos, foe.pos):
			me.pos = Vector2(inner.x, 20.0)
			foe.pos = Vector2(foe.pos.x, 20.0)
		e._tick = 1
		e._update_vision()
		_check(not foe.visible.has(me) and not me.visible.has(foe), "a soldier in the %s is neither seen nor able to see" % case[0])
		me.visible = [foe]
		var shots_before: int = e._result.box[me.soldier.id]["bursts"]
		for _i in 20:
			e._act(me, e.squads[0], e.squads[1])
		_check(int(e._result.box[me.soldier.id]["bursts"]) == shots_before, "and fires nothing from the %s" % case[0])
	# Out of the zone the same two see each other and shoot.
	me.pos = open[0]
	me.prev_pos = open[0]
	foe.pos = open[1]
	foe.prev_pos = open[1]
	e._tick = 1
	e._update_vision()
	_check(foe.visible.has(me) and me.visible.has(foe), "outside the zones they do see each other")
	# Nobody is sent into a zone to chase.
	foe.pos = Vector2(ArenaMap.START_X - 8.0, 0.0)
	var g: Vector2 = e._goal(me, e.squads[0], e.squads[1])
	me.pos = Vector2(-10.0, 0.0)
	me.threat_pos = Vector2(ArenaMap.START_X + 6.0, 0.0)
	me.threat_tick = e._tick
	g = e._goal(me, e.squads[0], e.squads[1])
	_check(absf(g.x) <= ArenaMap.START_X, "goals are pulled back out of the spawn zones (%.1f)" % g.x)
	# Protection fades: after the grace period a soldier still in a zone is a target again, yet still cannot fire.
	var fe := MatchEngine.new()
	fe.start(_team(1), _team(2), 913, ArenaMap.legacy(), Weather.clear(), 0.0)
	fe.step()
	var fm: MatchEngine.Combatant = fe.squads[0][0]
	var ff: MatchEngine.Combatant = fe.squads[1][0]
	fm.pos = Vector2(-ArenaMap.START_X - 3.0, 0.0)
	_check(fm.spawn_safe(), "just spawned in a zone he is protected")
	fm.now = fm.spawn_tick + MatchEngine.SPAWN_PROTECT_TICKS + 1
	_check(not fm.spawn_safe() and fm.in_zone(), "after the grace period the protection is gone")
	ff.pos = Vector2(-ArenaMap.START_X + 6.0, 0.0)
	ff.now = ff.spawn_tick + 100
	fe._tick = 1
	fm.visible.clear()
	ff.visible.clear()
	if fe.arena.line_of_sight(fm.pos, ff.pos):
		fe._update_vision()
		_check(ff.visible.has(fm) and not fm.visible.has(ff), "he can then be shot at but cannot see or fire out")
	# Leaving: a soldier in a zone never takes cover inside it and heads for the open.
	fm.cover_spot = fm.pos
	var lg: Vector2 = fe._goal(fm, fe.squads[0], fe.squads[1])
	_check(fm.cover_spot == Vector2.INF and absf(lg.x) <= ArenaMap.START_X - MatchEngine.ZONE_EXIT_M + 0.01, "a soldier in a zone drops cover there and heads out (%.1f)" % lg.x)
	# With the rule off the old (own-zone-only) behaviour is back.
	MatchEngine.fight_zones = false
	MatchEngine.fight_hill = false
	var e2 := MatchEngine.new()
	e2.start(_team(1), _team(2), 910, ArenaMap.legacy(), Weather.clear(), 0.0)
	MatchEngine.fight_zones = true
	MatchEngine.fight_hill = true
	_check(not e2.squads[0][0].zones_rule and e.squads[0][0].zones_rule, "the zone rule is a switch")
	# Leaving the zone: every soldier is out of both zones soon after the start of a real match.
	var e3 := MatchEngine.new()
	e3.start(_team(1), _team(2), 911, ArenaMap.legacy(), Weather.clear(), 0.0)
	for _i in 160:
		e3.step()
	var stuck := 0
	for c: MatchEngine.Combatant in e3._everyone:
		if c.alive and c.spawn_safe():
			stuck += 1
	_check(stuck == 0, "everyone has left the spawn zones after 80 s (%d still inside)" % stuck)
	var sm := MatchEngine.new()
	sm.start(_team(1), _team(2), 915, ArenaMap.legacy(), Weather.clear(), 0.0)
	var exit_ticks := 0
	for t in 80:
		sm.step()
		var inside_n := 0
		for c: MatchEngine.Combatant in sm._everyone:
			if c.alive and c.in_zone():
				inside_n += 1
		if inside_n == 0:
			exit_ticks = t
			break
	_check(exit_ticks > 0 and exit_ticks <= 40, "a whole squad is out of the zones within 20 s (%d ticks)" % exit_ticks)
	# Cover before the fight: a soldier who stopped in the open looks for cover, more so with Awareness, Objective IQ and Composure.
	var went := {}
	for case in [["sharp", 95], ["dull", 5]]:
		var n := 0
		for seed_value in range(24):
			var sc := _cover_scene({Stats.AWARENESS: case[1], Stats.OBJ_IQ: case[1], Stats.COMPOSURE: case[1]}, 800 + seed_value)
			var ce: MatchEngine = sc[0]
			var cs: MatchEngine.Combatant = sc[1]
			cs.threat_pos = sc[2].pos
			cs.threat_tick = ce._tick
			cs.cover_spot = Vector2.INF
			cs.seek_tick = -100
			cs.open_until = -1
			if ce._open_cover(cs, ce.squads[0]):
				n += 1
		went[case[0]] = n
	print("cover sought out of 24: sharp %d, dull %d" % [went["sharp"], went["dull"]])
	_check(went["sharp"] > went["dull"] and went["sharp"] >= 15, "a sharp soldier almost always looks for cover first, a dull one less (%d vs %d)" % [went["sharp"], went["dull"]])
	_check(_combatant({Stats.AWARENESS: 95, Stats.OBJ_IQ: 95, Stats.COMPOSURE: 95}).cover_sense > _combatant({Stats.AWARENESS: 5, Stats.OBJ_IQ: 5, Stats.COMPOSURE: 5}).cover_sense + 0.6, "cover sense rises with all three stats")
	# With nothing to hide behind he stands (out of options) and does not retry for a while.
	var bare := MatchEngine.new()
	bare.start(_team(1), _team(2), 912, ArenaMap.legacy(), Weather.clear(), 0.0)
	bare.step()
	var bm: MatchEngine.Combatant = bare.squads[0][0]
	bm.pos = Vector2(0.0, 0.0)
	bm.threat_pos = Vector2(14.0, 0.0)
	bm.cover_sense = 1.0
	bm.seek_tick = -100
	bm.open_until = -1
	var saved_spots := bare.arena.cover_spots.duplicate()
	bare.arena.cover_spots.clear()
	var stood: bool = not bare._open_cover(bm, bare.squads[0]) and bm.open_until > bare._tick
	bare.arena.cover_spots.assign(saved_spots)  # the field is shared
	_check(stood, "with no cover to be had he stands and fights")


## The point is taken sooner when empty, and help is sent sooner to contest a held one.
func _hill_tightening() -> void:
	var res := {}
	for flag in [false, true]:
		for case in [["empty", 0, 0, 28.0], ["held", 0, 2, 22.0]]:
			var n := 0
			for seed_value in range(16):
				MatchEngine.fight_hill = flag
				var e := MatchEngine.new()
				e.start_from(_team(1, {Stats.OBJ_IQ: 50}), _team(2), 950 + seed_value, ArenaMap.legacy(), Weather.clear(), 0.0, 1, 0, 0)
				MatchEngine.fight_hill = true
				e.step()
				var f: MatchEngine.Combatant = null
				for c in e.squads[0]:
					c.goes_point = false
					if c.role == Scheme.Role.FRONTMAN and f == null:
						f = c
				for c in e.squads[1]:
					c.alive = false
				var foe: MatchEngine.Combatant = e.squads[1][0]
				foe.alive = true
				foe.pos = ArenaMap.HILL.get_center() if case[2] > 0 else ArenaMap.world(1, Vector2(-5.0, 0.0))
				f.pos = ArenaMap.HILL.get_center() + Vector2(case[3], 0.0)
				f.falling_back = false
				e._point_decisions()
				n += 1 if f.goes_point else 0
			res["%s_%s" % [case[0], str(flag)]] = n
	print("hill joins out of 16 (old/new): empty %d/%d, held by one %d/%d" % [res["empty_false"], res["empty_true"], res["held_false"], res["held_true"]])
	_check(res["empty_true"] > res["empty_false"], "an empty point draws a soldier in from further out")
	_check(res["held_true"] >= res["held_false"], "a held point is contested at least as readily")
