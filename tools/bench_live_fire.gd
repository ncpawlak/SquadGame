extends SceneTree
## Live-fire combat cost per frame (ms), on each performance tier (LiveFireBudget: High, Low, web).
##   godot --headless --fixed-fps 30 --path . --script res://tools/bench_live_fire.gd -- [tiers] [frames]
## tiers: high,low,web (default all three); frames: measured frames per scenario (default 600, after a warm-up).
## Two scenarios on the live-fire lab (ArenaMap.meshy_lab, its Meshy prop colliders):
##  - skirmish: 10v10 full auto. Twenty animated Mixamo soldiers (SoldierActor) with bone hitboxes (HitboxRig), strafing
##    behind the props; every one holds the trigger down (600 rpm) at an enemy, picking what he can see of him
##    (Shooter.pick_point over the bones) and flying real rounds (BulletPool, drawn by BulletVisual).
##    combat = pose sync + aim (sight rays) + rounds (sweep rays, the tracers' MultiMesh).
##  - watch: the franchise watch fully physical (MatchViewer3D + WatchLive, 5v5): the engine's volleys flown by PilotFire.
##    combat = WatchLive.frame (pose sync, aim, rounds, impacts) + fx (the sparks, ImpactFx's casings, dust and scuffs).
##  - procedural: the skirmish on the authored field with the most procedural prop kinds (ProceduralProps drawn and
##    collided as drawn, see ProceduralColliders). Ask for it by name (the third argument).
##  - casings: the watch with the floor already full of spent casings (the tier's LiveFireBudget.casings, as at the end
##    of a long match): what lying casings cost a frame. Ask for it by name (the third argument).
## Prints, per tier and scenario, the mean / p95 combat ms a frame and its parts, live rounds (mean / peak), rays a frame
## and the rounds that went instant (LiveFireBudget's fallback). The watch also prints a checksum of its round log:
## with --fixed-fps it is deterministic, so a speed-up can be checked to leave High's outcomes unchanged.
## Headless has no GPU: the numbers are the CPU side (what a no-threads web build pays on its one thread).

const DT := 1.0 / 30.0
const WARM := 60
const BUDGET_PATH := "res://scripts/combat/live_fire_budget.gd"
const MASK := CombatLayers.WORLD_SOLID | CombatLayers.WORLD_SOFT | CombatLayers.HITBOX
const SIGMA := 0.35   # m at the target: a mid-range cone
const PICK_S := 0.15
const GAP := 0.1      # 600 rpm

var _budget: GDScript = null


func _init() -> void:
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var tiers: Array = ["high", "low", "web"]
	if args.size() > 0 and args[0] != "all":
		tiers = Array(args[0].split(","))
	var frames := int(args[1]) if args.size() > 1 else 600
	var scen: Array = ["skirmish", "watch"]
	if args.size() > 2:
		scen = Array(args[2].split(","))
	if ResourceLoader.exists(BUDGET_PATH):
		_budget = load(BUDGET_PATH)
	print("physics: %s, budget: %s" % [ProjectSettings.get_setting("physics/3d/physics_engine"),
		"LiveFireBudget" if _budget != null else "none (baseline)"])
	var rows: Array = []
	for t: String in tiers:
		_set_tier(t)
		if scen.has("skirmish"):
			rows.append(await _skirmish(t, frames))
		if scen.has("watch"):
			rows.append(await _watch(t, frames))
		if scen.has("procedural"):
			rows.append(await _skirmish(t, frames, true))
		if scen.has("casings"):
			rows.append(await _watch(t, frames, true))
	_set_tier("")
	print("\n| tier | scenario | combat ms mean | p95 | sync | aim | rounds | fx | live mean/peak | rays/frame | instant | whole frame ms |")
	print("|---|---|---|---|---|---|---|---|---|---|---|---|")
	for r: Dictionary in rows:
		print("| %s | %s | %.2f | %.2f | %.2f | %.2f | %.2f | %.2f | %.0f / %d | %.0f | %d | %.2f |" % [r["tier"], r["scenario"],
			r["mean"], r["p95"], r["sync"], r["aim"], r["rounds"], r["fx"], r["live"], r["peak"], r["rays"], r["instant"],
			r["frame"]])
	quit(0)


func _set_tier(t: String) -> void:
	if _budget == null:
		return
	match t:
		"high": _budget.set("override", _budget.get("HIGH"))
		"low": _budget.set("override", _budget.get("LOW"))
		"web": _budget.set("override", _budget.get("WEB"))
		_: _budget.set("override", -1)


static func _pct(a: Array, p: float) -> float:
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(float(s.size() - 1) * p), 0, s.size() - 1)] if not s.is_empty() else 0.0


static func _mean(a: Array) -> float:
	var t := 0.0
	for x in a:
		t += x
	return t / maxf(a.size(), 1)


# --- 10v10 skirmish ---------------------------------------------------------------------------------

class Man:
	var unit: CharacterBody3D
	var body: FpsSoldierBody
	var team := 0
	var base := Vector3.ZERO
	var phase := 0.0
	var next := 0.0
	var pick_at := -1.0
	var pick := 0
	var target: Man


func _skirmish(tier: String, frames: int, procedural := false) -> Dictionary:
	var prev := Arena3D.prop_library
	Arena3D.prop_library = PropsMeshy.over(ProceduralProps.library()) if procedural else PropsMeshy.lab_library()
	var world := Node3D.new()
	world.name = "Bench"
	root.add_child(world)
	var field := _procedural_field() if procedural else ArenaMap.meshy_lab()
	var arena := FpsArena.make(field, {"colliders_only": true})
	world.add_child(arena)
	if procedural:
		print("procedural field %s: %d props, %d prop shapes" % [field.id, field.props.size(),
			arena.find_children("*", "CollisionShape3D", true, false).size()])
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.global_position = Vector3(0.0, 26.0, 34.0)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	var pool := BulletPool.new()
	world.add_child(pool)
	pool.with_visual()
	var men: Array[Man] = []
	for team in 2:
		for i in 10:
			var m := Man.new()
			m.team = team
			m.unit = CharacterBody3D.new()
			world.add_child(m.unit)
			var x := -24.0 + float(i % 2) * 6.0
			m.base = Vector3(x if team == 0 else -x, 0.0, -19.0 + 4.2 * i)
			if team == 1:
				m.base.z = -m.base.z
			m.unit.global_position = m.base
			m.phase = i * 0.7 + team
			m.body = FpsSoldierBody.new(m.unit, team, true)
			men.append(m)
	for i in 20:
		men[i].target = men[(i + 10) % 20 if i < 10 else i - 10]
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var space := world.get_world_3d().direct_space_state
	var clock := 0.0
	var st := {"sync": [], "aim": [], "rounds": [], "total": [], "live": [], "rays": [], "frame": []}
	var peak := 0
	var instant0 := _instant(pool)
	var last := 0
	for f in WARM + frames:
		await process_frame
		var tf := Time.get_ticks_usec()
		if f > WARM:
			st["frame"].append((tf - last) / 1000.0)
		last = tf
		clock += DT
		var r0 := pool.rays
		# the men strafe and walk (not combat)
		for m in men:
			var p := m.base + Vector3(0.0, 0.0, sin(clock * 0.6 + m.phase) * 1.5)
			m.unit.velocity = (p - m.unit.global_position) / DT
			m.unit.global_position = p
			var a := m.body.actor
			a.position = p
			var tp := m.target.unit.global_position
			a.drive_speed = absf(m.unit.velocity.z)
			a.drive_move = m.unit.velocity
			a.push_snapshot({"pos": Vector2(p.x, p.z), "prev_pos": Vector2(p.x, p.z), "hp": 100.0, "alive": true,
				"posture": MatchEngine.POSTURE_ADVANCE, "firing": true, "aim_pos": Vector2(tp.x, tp.z),
				"aim_point": tp + Vector3(0, 1.3, 0), "target_pos": Vector2(tp.x, tp.z),
				"target_point": tp + Vector3(0, 1.3, 0)})
		var t0 := Time.get_ticks_usec()
		_sync_men(men, pool)
		var t1 := Time.get_ticks_usec()
		for m in men:
			while m.next <= clock:
				m.next += GAP
				_fire(m, men, pool, space, clock, rng)
		var t2 := Time.get_ticks_usec()
		pool.step(DT)
		var t3 := Time.get_ticks_usec()
		if f >= WARM:
			st["sync"].append((t1 - t0) / 1000.0)
			st["aim"].append((t2 - t1) / 1000.0)
			st["rounds"].append((t3 - t2) / 1000.0)
			st["total"].append((t3 - t0) / 1000.0)
			st["live"].append(float(pool.live()))
			st["rays"].append(float(pool.rays - r0))
			peak = maxi(peak, pool.live())
	var out := {"tier": tier, "scenario": "procedural 10v10" if procedural else "skirmish 10v10", "mean": _mean(st["total"]), "p95": _pct(st["total"], 0.95),
		"sync": _mean(st["sync"]), "aim": _mean(st["aim"]), "rounds": _mean(st["rounds"]), "fx": 0.0,
		"live": _mean(st["live"]), "peak": peak, "rays": _mean(st["rays"]), "instant": _instant(pool) - instant0,
		"frame": _mean(st["frame"])}
	print("%s skirmish: %.2f ms (p95 %.2f): sync %.2f, aim %.2f, rounds %.2f; live %.0f (peak %d), %.0f rays/frame" % [
		tier, out["mean"], out["p95"], out["sync"], out["aim"], out["rounds"], out["live"], peak, out["rays"]])
	world.queue_free()
	await process_frame
	await process_frame
	Arena3D.prop_library = prev
	return out


## The authored field with the most distinct prop kinds (ties: the most props).
static func _procedural_field() -> ArenaMap:
	var best: ArenaMap = null
	var best_score := -1
	var ids := ArenaMap.authored()
	ids.sort()
	for a: String in ids:
		var f := ArenaMap.for_team(a)
		var kinds := {}
		for p in f.props:
			kinds[p["k"]] = true
		var score := kinds.size() * 1000 + f.props.size()
		if score > best_score:
			best_score = score
			best = f
	return best


static func _instant(pool: BulletPool) -> int:
	var v: Variant = pool.get("instant")
	return int(v) if v != null else 0


## The hitboxes onto the bones: through the pool's lazy sync when it has one, else every man's.
static func _sync_men(men: Array[Man], pool: BulletPool) -> void:
	for m in men:
		m.body.rig.sync(true)


func _fire(m: Man, men: Array[Man], pool: BulletPool, space: PhysicsDirectSpaceState3D, clock: float,
		rng: RandomNumberGenerator) -> void:
	var muzzle: Node3D = m.body.actor.model.get_muzzle() if m.body.actor.model != null else null
	var from := muzzle.global_position if muzzle != null else m.unit.global_position + Vector3(0, 1.4, 0)
	var tr := m.target.body.rig
	var pts := tr.points()
	if pts.is_empty():
		return
	var mine := m.body.rig.rids()
	if clock - m.pick_at >= PICK_S:
		m.pick_at = clock
		var tgt := m.target
		var got := Shooter.pick_point(space, from, pts, MASK, mine,
			func(c: Object) -> bool: return tgt.body.rig.owns(c),
			func(c: Object) -> bool: return c is HitboxRig.Box and (c as HitboxRig.Box).team == m.team)
		m.pick = maxi(int(got["index"]), 0)
	var aim: Vector3 = pts[mini(m.pick, pts.size() - 1)]
	var dir := (aim - from).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	aim += side * rng.randfn(0.0, SIGMA) + up * rng.randfn(0.0, SIGMA)
	pool.spawn(from, aim - from, BulletPool.DEFAULT_SPEED, from.distance_to(aim) + 40.0, MASK, mine, m.team,
		Callable())


# --- the franchise watch (5v5) ----------------------------------------------------------------------

func _watch(tier: String, frames: int, full_floor := false) -> Dictionary:
	var s := Season.new_franchise(81, 0)
	var a: Team = s.league.teams[0]
	var b: Team = s.league.teams[1]
	a.auto_lineup()
	b.auto_lineup()
	MatchViewer3D.live_fire_default = true
	var v := LiveFireLab.open_viewer(LiveFireLab.make_match(a, b, 4242), s, false, MatchEngine.GAME_ORDER[0])
	v.gm_play = false
	root.add_child(v)
	await process_frame
	v.set_process(false)
	v.auto_quality = false
	v.low_quality = tier != "high"
	v._apply_quality()
	v.speed = 1.0
	var name := "watch 5v5"
	if full_floor and v._fx.has_method("lay_casing"):
		var cap: int = v._fx.get("rest_cap")
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var c0 := Time.get_ticks_usec()
		for i in cap:
			v._fx.lay_casing(Vector2(rng.randf_range(-35, 35), rng.randf_range(-25, 25)), rng.randf() * TAU)
		name = "watch + %d casings (laid in %.1f ms)" % [cap, (Time.get_ticks_usec() - c0) / 1000.0]
	var st := {"total": [], "fx": [], "live": [], "rays": [], "sync": [], "aim": [], "rounds": [], "frame": []}
	var last := 0
	var peak := 0
	var n := 0
	var instant0 := 0
	var rays0 := 0
	while n < WARM + frames and not v.engine.finished:
		await process_frame
		var tf := Time.get_ticks_usec()
		if n > WARM:
			st["frame"].append((tf - last) / 1000.0)
		last = tf
		v.advance(DT)
		var live: Node = v._live
		var r0 := 0
		if live != null:
			r0 = (live.bullets as BulletPool).rays
		var t0 := Time.get_ticks_usec()
		v._live_tick(DT)
		var t1 := Time.get_ticks_usec()
		ImpactFx.tick_sparks(v._sparks, DT)
		v._fx.update(DT)
		var t2 := Time.get_ticks_usec()
		v._update_hill()
		v.cam.update(DT, v._cam_soldiers())
		v._update_lod()
		v.hud.update(DT)
		live = v._live
		if live == null:
			break
		var pool: BulletPool = live.bullets
		if n == WARM:
			instant0 = _instant(pool)
		if n >= WARM:
			st["total"].append((t2 - t0) / 1000.0)
			st["fx"].append((t2 - t1) / 1000.0)
			st["live"].append(float(pool.live()))
			st["rays"].append(float(pool.rays - r0))
			peak = maxi(peak, pool.live())
		n += 1
	var log: Array[Dictionary] = v.live_log
	var sum := 0
	for e: Dictionary in log:
		sum = hash([sum, e["from_id"], e["hit_id"], e["region"], e["result"], e["tick"], e["penetrated"]])
	var live2: Node = v._live
	var out := {"tier": tier, "scenario": name, "mean": _mean(st["total"]), "p95": _pct(st["total"], 0.95),
		"sync": -1.0, "aim": -1.0, "rounds": -1.0, "fx": _mean(st["fx"]), "live": _mean(st["live"]), "peak": peak,
		"rays": _mean(st["rays"]), "instant": (_instant(live2.bullets) - instant0) if live2 != null else 0,
		"frame": _mean(st["frame"])}
	print("%s watch: %.2f ms (p95 %.2f) incl. fx %.2f; live %.0f (peak %d), %.0f rays/frame; %d frames, %d rounds logged, checksum %d" % [
		tier, out["mean"], out["p95"], out["fx"], out["live"], peak, out["rays"], st["total"].size(), log.size(), sum])
	v.queue_free()
	await process_frame
	await process_frame
	return out
