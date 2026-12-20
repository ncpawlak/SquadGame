class_name FpsBot
extends CharacterBody3D
## AI soldier. Same weapon/damage contract as FpsPlayer: signals shot_fired/damaged/died, `weapon`, `health`,
## and take_damage(amount, hit) in group "damageable". Decisions come from FpsBotBrain.
## It talks to its world (FpsHillMatch, or anything with the same methods) through `world`:
##   enemies_of(team_id), allies_of(team_id) -> Array, hill_center() -> Vector3, hill_radius() -> float,
##   zone_name_for(team_id) -> String, count_on_point(team_id) -> int, cover_points() -> Array

signal shot_fired(hit)
signal damaged(amount, source)
signal died(source)

const CORE_WEAPON := "res://scripts/fps/core/fps_weapon.gd"
const EYE_HEIGHT := 1.5
const MAX_HEALTH := 100.0
const BASE_AIM_ERROR_DEG := 0.8

## If the core weapon already applies damage to what it hits, set false (the stub weapon does not).
var apply_damage_itself := true

var soldier: Soldier
var team_id := 0
var role: int = Scheme.Role.FLEX
var slot: StringName = &""
var tun: Dictionary = {}
var _eff: Dictionary = {}  # his ratings as the sim reads them (effective_stats), cached at setup
## Active ability tiers {id: tier} (the career match sets them): Stand Fast cuts damage below half health.
var abil: Dictionary = {}
## Fatigue as it acts in real time (set by the match: FpsStamina.pace_mult), and no sprinting when spent.
var pace_mult := 1.0
var sprint_locked := false
## The sim's fight behaviours (FpsFight) for role-mode bots: engagement states, fire rate by distance, strafe, close quarters,
## health and ammo fall-backs, reaction and surprise, cover before the fight, score awareness. Off = the older bot exactly.
static var fight_behaviours := true
var _vis: Dictionary = {}  # instance ids of the enemies he sees right now
var _slow_seen := -1
var max_health := MAX_HEALTH   ## Strength's health pool (FpsRatings.max_health)
var health := MAX_HEALTH
var alive := true
var weapon  # FpsWeapon (core) or StubFpsWeapon
var world: Object = null
var state: StringName = FpsBotBrain.HOLD
var state_time := 0.0
var target: Node3D = null
var rng := RandomNumberGenerator.new()

var _nav: NavigationAgent3D
var _head: Node3D
var _since_damaged := 99.0
var _target_seen_t := 0.0
var _scan_t := 0.0
var _think_t := 0.0
var _trade_pos := Vector3.ZERO
var _trade_age := -1.0
var _goal := Vector3.ZERO
var _cover_goal := Vector3.INF
var _offset := Vector3.ZERO
var _last_visible := 0

## Role mode (the world offers arena_map()): FpsRoleBrain drives goals, cover bounding and peek/duck like the 2D sim.
## BURST: the older bot's string; with the fight behaviours on, his fire discipline (Shooter.policy) sets it.
const BURST := 3
## How long (s) he keeps the body part he picked to shoot at before looking again (Shooter.pick_point).
const PICK_S := 0.15
## His discipline on the pause after a string: full auto's is this share of the sim's; a rattled duck adds DUCK_S.
const AUTO_REST := 0.4
const DUCK_S := 0.4
var brain: FpsRoleBrain = null
var crouched := false
var mode_override: StringName = &""
var _arena: ArenaMap = null
var _goal2 := Vector2.INF
var _wp := Vector2.INF
var _wp_goal := Vector2.INF
var _repath_t := 0.0
var _stuck_t := 0.0
var _last_pos2 := Vector2.INF
var _burst_n := 0
var _burst_len := BURST
var _fire_mode: StringName = &""
var _settle_t := 0.0
var _pick_t := 0.0
var _pick_target: Node3D = null
var _pick_i := 0
var _pick_ally := false
var _col: CollisionShape3D
var _mesh: MeshInstance3D
## His kit {main, trim, base?} (the match sets it before setup): he is drawn as a SoldierActor wearing it. Empty: the plain
## capsule mesh (tests, the hill match).
var kit: Dictionary = {}
## His bone hitboxes (and actor): the rounds hit those, the capsule only moves him (FpsSoldierBody).
var body: FpsSoldierBody
## Where he has been hit: a leg slows him, an arm shakes his rifle, a head hit his aim (FpsWounds).
var wounds := FpsWounds.new()
var _firing_t := 0.0
var _look := Vector3.INF
## PLAY's sprint-to-fire delay (PilotBody.SPRINT_TO_FIRE): after a sprint the rifle comes up this long (Agility scales it:
## 1.4x at 0, 0.6x at 99) before he can fire.
const SPRINT_TO_FIRE := 0.25
var _sprint := false
var _since_sprint := 99.0


func setup(p_soldier: Soldier, p_team_id: int, p_role = Scheme.Role.FLEX) -> void:
	soldier = p_soldier
	team_id = p_team_id
	role = int(p_role)
	_eff = soldier.effective_stats() if soldier != null else {}  # base + gear + warm-up (folded into stats) + morale and chemistry: what the sim reads
	max_health = FpsRatings.max_health(_eff)
	health = max_health
	tun = FpsBotBrain.tuning(soldier, role)
	add_to_group(StringName("fps_team_%d" % team_id))
	if _nav == null:
		_build_nodes()
	if body == null:
		body = FpsSoldierBody.new(self, team_id, not kit.is_empty(), kit, soldier)
		if body.actor != null:
			_mesh.visible = false
	else:
		body.set_team(team_id)
	if weapon is FpsWeapon:
		# The core weapon: it aims down the bot's head line and its rounds leave his rifle's muzzle (as PLAY's), uses his
		# ratings for spread, recoil and reload, and deals the damage itself (so the bot must not apply it a second time).
		var fw := weapon as FpsWeapon
		fw.setup(null, _eff, self)
		fw.aim_source = func() -> Transform3D: return _head.global_transform
		fw.muzzle_source = muzzle_origin
		fw.infinite_reserve = true
		fw.equip(&"rifle")
		fw.team = team_id
		fw.collision_mask = CombatLayers.ROUND_MASK
		fw.exclude = body.exclude()
		if not fw.landed.is_connected(_on_landed):
			fw.landed.connect(_on_landed)   # a live round (BulletPool) reports its hit when it gets there
			fw.fired.connect(_on_fired)
		apply_damage_itself = false
	elif weapon.has_method("setup"):
		weapon.setup(soldier)
	rng.seed = (soldier.id if soldier != null else 0) * 7919 + team_id


func _build_nodes() -> void:
	add_to_group(&"damageable")
	add_to_group(&"fps_bot")
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.height = 1.8
	cap.radius = 0.35
	col.shape = cap
	col.position.y = 0.9
	add_child(col)
	_col = col
	var mesh := MeshInstance3D.new()
	_mesh = mesh
	var cm := CapsuleMesh.new()
	cm.height = 1.8
	cm.radius = 0.35
	mesh.mesh = cm
	mesh.position.y = 0.9
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.3, 0.25) if team_id == 1 else Color(0.25, 0.5, 0.95)
	mesh.material_override = mat
	add_child(mesh)
	_head = Node3D.new()
	_head.position.y = EYE_HEIGHT
	add_child(_head)
	if ResourceLoader.exists(CORE_WEAPON):
		weapon = load(CORE_WEAPON).new()
	else:
		weapon = StubFpsWeapon.new()
		weapon.owner_body = self
	_head.add_child(weapon)
	_nav = NavigationAgent3D.new()
	_nav.path_desired_distance = 0.8
	_nav.target_desired_distance = 1.2
	_nav.radius = 0.4
	add_child(_nav)


## Shot at (a bullet went close): the same composure shake the player gets.
func suppress(amount: float) -> void:
	if alive and weapon != null and weapon.has_method("suppress"):
		weapon.suppress(amount)
	_since_damaged = minf(_since_damaged, 1.0)


func rating_stats() -> Dictionary:
	return _eff


func move_fraction_now() -> float:
	return clampf(Vector2(velocity.x, velocity.z).length() / 6.0, 0.0, 1.0)


func eye_pos() -> Vector3:
	return global_position + Vector3(0, _head.position.y if _head != null else EYE_HEIGHT, 0)


func hp_frac() -> float:
	return clampf(health / max_health, 0.0, 1.0)


func respawn(at: Vector3) -> void:
	global_position = at
	health = max_health
	alive = true
	target = null
	state = FpsBotBrain.HOLD
	state_time = 0.0
	_trade_age = -1.0
	_since_damaged = 99.0
	velocity = Vector3.ZERO
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	if brain != null:
		_role_refresh_mode()
		brain.reset_life()
	_goal2 = Vector2.INF
	_wp = Vector2.INF
	_burst_n = 0
	_burst_len = BURST
	_fire_mode = &""
	_pick_target = null
	_settle_t = 0.0
	_set_crouch(false)
	wounds.reset()
	_sprint = false
	_since_sprint = 99.0
	if weapon is FpsWeapon:
		wounds.apply(weapon)
	_sync_body(0.0)


## A round on one of his bone hitboxes (HitboxRig): the damage, the wound it leaves, and his model's reaction to where
## it hit (the flinch / hit clip, the head snap, or the fall away from the shooter: CombatReactions.react, as in PLAY).
func take_region_damage(amount: float, region: StringName, hit: Dictionary = {}) -> float:
	var before := health
	var was := alive
	take_damage(amount, hit)
	var applied := maxf(before - maxf(health, 0.0), 0.0)
	if applied > 0.0 and alive:
		wounds.hit(region, applied, max_health)
	if applied > 0.0 and body != null and was:
		body.notify_hit(region, hit, applied, not alive)
	return applied


## Where to aim at him, most wanted first (his bone hitboxes as drawn now; empty without them).
func hit_points() -> Array:
	return body.rig.points() if body != null and alive else []


func take_damage(amount: float, hit: Dictionary = {}) -> void:
	if not alive:
		return
	# Spawn protection (the sim's rule): untouchable in a spawn zone while it lasts; the game owns the clock and fades it.
	if _spawn_protected():
		return
	var src = hit.get("source", null)
	if brain != null and src is Node3D and is_instance_valid(src):
		brain.shot_at(Vector2(global_position.x, global_position.z), _arena, Vector2(src.global_position.x, src.global_position.z))
		if brain.f_react and not _vis.has(src.get_instance_id()) and brain.tick >= brain.surprise_until:
			# Hit from a shooter he could not see: caught out for a moment, and he turns toward it.
			var sp := Vector2(src.global_position.x, src.global_position.z)
			brain.surprised_by(_pos2(), sp)
			var d := sp - _pos2()
			if d.length() > 0.05:
				rotation.y = atan2(-d.x, -d.y)
	# On the hill, anchor absorbs damage (same rating map as the player; Strength is his health pool).
	var st: Dictionary = _eff
	amount *= FpsRatings.DAMAGE_MULT * FpsAbilityFx.damage_taken_mult(abil, health / max_health * 100.0)
	if FpsHill.on_hill(global_position):
		amount *= FpsRatings.anchor_damage_mult(st)
	if weapon != null and weapon.has_method("suppress"):
		weapon.suppress(Shooter.hit_amount(amount))
	health -= amount
	_since_damaged = 0.0
	damaged.emit(amount, src)
	if health <= 0.0:
		alive = false
		if body != null:
			_sync_body(0.0)   # his hitboxes go with him (he no longer runs physics frames); his model starts its fall
		visible = body != null and body.actor != null   # a drawn soldier lies where he fell until he respawns
		process_mode = Node.PROCESS_MODE_DISABLED
		died.emit(src)


## A teammate died; the world tells teammates where the killer was.
func notify_teammate_down(killer_pos: Vector3) -> void:
	_trade_pos = killer_pos
	_trade_age = 0.0


func build_ctx() -> Dictionary:
	var center: Vector3 = world.hill_center()
	var flat := Vector3(global_position.x - center.x, 0, global_position.z - center.z)
	var dist := flat.length()
	return {
		"state": state, "state_time": state_time, "hp_frac": hp_frac(), "since_damaged": _since_damaged,
		"visible_enemies": _last_visible, "on_point": dist <= world.hill_radius(),
		"zone": world.zone_name_for(team_id),
		"allies_on_point": world.count_on_point(team_id), "enemies_on_point": world.count_on_point(1 - team_id),
		"allies_near": _allies_near(), "dist_to_point": dist, "trade_age": _trade_age,
		"trade_roll": rng.randf(), "tun": tun,
	}


func _allies_near() -> int:
	var n := 0
	for a in world.allies_of(team_id):
		if a != self and a.alive and a.global_position.distance_to(global_position) <= tun["stack_dist"] * 2.0:
			n += 1
	return n


func has_los(to: Node3D) -> bool:
	var to_pos: Vector3 = to.global_position + Vector3(0, EYE_HEIGHT * 0.8, 0)
	var q := PhysicsRayQueryParameters3D.create(eye_pos(), to_pos)
	q.exclude = _own_rids()
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return r.is_empty() or HitboxRig.body_of(r["collider"]) == to


## His capsule and his own hitboxes: his sight lines and rounds skip them.
func _own_rids() -> Array[RID]:
	if body != null:
		return body.exclude()
	var out: Array[RID] = [get_rid()]
	return out


func _scan() -> void:
	var best: Node3D = null
	var best_d := INF
	var count := 0
	for e in world.enemies_of(team_id):
		if not e.alive:
			continue
		var d: float = e.global_position.distance_to(global_position)
		if d > tun["spot_range"] or not has_los(e):
			continue
		count += 1
		if d < best_d:
			best_d = d
			best = e
	_last_visible = count
	if best != target:
		target = best
		_target_seen_t = 0.0


func _physics_process(delta: float) -> void:
	if not alive or world == null:
		return
	_think_step(delta)
	wounds.tick(delta)
	if weapon is FpsWeapon:
		wounds.apply(weapon)
	var was := _sprint
	_sprint = sprinting_now()
	_since_sprint = 0.0 if was and not _sprint else _since_sprint + delta
	_sync_body(delta)


## The rifle is up: not sprinting, and past the sprint-to-fire delay since his last sprint (PLAY's rule).
func fire_ready() -> bool:
	return not _sprint and _since_sprint >= SPRINT_TO_FIRE * lerpf(1.4, 0.6, FpsRatings.norm(_eff, Stats.AGILITY))


## His pace before fatigue and wounds, from Speed as the player's (FpsRatings): his sprint while he sprints, else his
## walk, CROUCH_MULT of it crouched.
func _gait_speed() -> float:
	if _sprint:
		return FpsRatings.sprint_speed(_eff)
	return FpsRatings.walk_speed(_eff) * (FpsPlayer.CROUCH_MULT if crouched else 1.0)


## His rifle's muzzle on his posed body (his eye when there is none, or his rig is not posed onto him yet): where his
## rounds leave.
func muzzle_origin() -> Vector3:
	var m := body.muzzle() if body != null else Vector3.INF
	var e := eye_pos()
	return m if m.x < INF and m.distance_squared_to(e) < 2.25 else e


## Hard cover between his muzzle and `at` (PLAY's blocked barrel): his head may see over it, his rounds would not.
func barrel_blocked(at: Vector3) -> bool:
	if not is_inside_tree():
		return false
	return CombatMaterial.hard_between(get_world_3d().direct_space_state, muzzle_origin(), at,
		CombatLayers.WORLD_SOLID | CombatLayers.WORLD_SOFT, _own_rids(), FpsPlayer.BARREL_SLACK)


## His model and hitboxes onto him after he moved (looking down his head's line, firing just now). Sprinting, his body
## runs where he is going and only his head looks along his view (SoldierActor's sprinting / look_yaw).
func _sync_body(delta: float) -> void:
	if body == null:
		return
	_firing_t = maxf(_firing_t - delta, 0.0)
	var look := eye_pos() + (-_head.global_transform.basis.z * 20.0 if _head != null and _head.is_inside_tree() else Vector3.ZERO)
	var reloading: bool = weapon is FpsWeapon and (weapon as FpsWeapon).reloading
	var h := 1.0 if crouched else 1.8
	body.sync(alive, crouched, h, look, _firing_t > 0.0, health, max_health, reloading, Vector3.INF, false,
		(weapon as FpsWeapon).reload_total if reloading else 0.0, {"sprinting": _sprint, "look_yaw": rotation.y})


## His pace now: fatigue (pace_mult) and a leg wound.
func _pace() -> float:
	return pace_mult * wounds.speed_mult()


func _on_fired(_res: Dictionary) -> void:
	_firing_t = 0.25


## A live round of his got there: a hit reports like a hitscan one did (shot_fired).
func _on_landed(res: Dictionary) -> void:
	if res.get("hit", false):
		shot_fired.emit(res)


func _think_step(delta: float) -> void:
	if brain == null and _arena == null and world.has_method("arena_map"):
		_role_init()
	if brain != null:
		_role_process(delta)
		return
	state_time += delta
	_since_damaged += delta
	if _trade_age >= 0.0:
		_trade_age += delta
		if _trade_age > FpsBotBrain.TRADE_WINDOW_S + 1.0:
			_trade_age = -1.0
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.2
		_scan()
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 0.25
		var next := FpsBotBrain.decide(build_ctx())
		if next != state:
			state = next
			state_time = 0.0
			_cover_goal = Vector3.INF
			_offset = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * minf(world.hill_radius() * 0.7, tun["stack_dist"])
		_goal = _pick_goal()
	_move(delta)
	_aim_and_shoot(delta)


func _pick_goal() -> Vector3:
	var center: Vector3 = world.hill_center()
	match state:
		FpsBotBrain.PUSH, FpsBotBrain.ROTATE:
			return center + _offset
		FpsBotBrain.TRADE:
			return _trade_pos
		FpsBotBrain.COVER:
			if _cover_goal == Vector3.INF:
				_cover_goal = _find_cover()
			return _cover_goal
		_:
			# HOLD: near the point, drifting toward the nearest teammate when teamwork is high.
			var g := center + _offset * 1.6
			if tun["stack_dist"] < 8.0:
				var near: Node3D = null
				for a in world.allies_of(team_id):
					if a != self and a.alive and (near == null or a.global_position.distance_to(global_position) < near.global_position.distance_to(global_position)):
						near = a
				if near != null:
					g = g.lerp(near.global_position, 0.3)
			return g


func _find_cover() -> Vector3:
	var best := global_position
	var best_score := INF
	for p in world.cover_points():
		var score: float = global_position.distance_to(p)
		if target != null:
			# prefer spots farther from the threat than we are now
			score -= ((p - target.global_position).length() - (global_position - target.global_position).length()) * 0.5
		if score < best_score:
			best_score = score
			best = p
	return best


## His velocity toward (vx, vz) at his Agility's acceleration: a turn or a start costs him pace until he is back to it.
func _steer_to(vx: float, vz: float, delta: float) -> void:
	var a: float = float(tun.get("accel", 16.0)) * delta
	velocity.x = move_toward(velocity.x, vx, a)
	velocity.z = move_toward(velocity.z, vz, a)


func _move(delta: float) -> void:
	var speed: float = _gait_speed() * _pace() * (1.15 if state == FpsBotBrain.COVER else 1.0)
	_nav.target_position = _goal
	var dest := _goal
	if not _nav.is_navigation_finished():
		dest = _nav.get_next_path_position()
	var dir := dest - global_position
	dir.y = 0
	var arrived := Vector2(_goal.x - global_position.x, _goal.z - global_position.z).length() < 1.2
	if dir.length() > 0.1 and not arrived:
		dir = dir.normalized()
		var s := speed * (0.55 if target != null and state == FpsBotBrain.HOLD else 1.0)
		_steer_to(dir.x * s, dir.z * s, delta)
	else:
		velocity.x = move_toward(velocity.x, 0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0, 20.0 * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	move_and_slide()


func _aim_and_shoot(delta: float) -> void:
	var look_at_pos: Vector3
	if target != null and is_instance_valid(target):
		_target_seen_t += delta
		look_at_pos = target.global_position + Vector3(0, EYE_HEIGHT * 0.8, 0)
	elif velocity.length() > 0.5:
		look_at_pos = global_position + Vector3(velocity.x, 0, velocity.z) + Vector3(0, EYE_HEIGHT, 0)
	else:
		return
	var flat := look_at_pos - global_position
	flat.y = 0
	if flat.length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-flat.x, -flat.z), minf(1.0, 10.0 * delta))
	var to_t := look_at_pos - _head.global_position
	var pitch := atan2(to_t.y, Vector2(to_t.x, to_t.z).length())
	_head.rotation.x = lerp_angle(_head.rotation.x, pitch, minf(1.0, 12.0 * delta))
	if target == null or _target_seen_t < tun["reaction_s"] or not fire_ready() or barrel_blocked(look_at_pos):
		return
	var err := deg_to_rad(BASE_AIM_ERROR_DEG * _err_mult())
	var saved := _head.rotation
	_head.rotation += Vector3(rng.randf_range(-err, err), 0, 0)
	var res: Dictionary = weapon.try_fire()
	_head.rotation = saved
	if res.get("hit", false):
		var c = res.get("collider")
		if apply_damage_itself and c != null and c.is_in_group(&"damageable") and c.has_method("take_damage"):
			res["source"] = self
			c.take_damage(res.get("damage", 0.0), res)
		shot_fired.emit(res)


# --- role mode: the sim's tactics in 3D (FpsRoleBrain) ------------------------------------------
# World interface used here: arena_map() -> ArenaMap, game_mode() -> StringName, scheme_of(team_id) -> Scheme,
# enemies_of(team_id), allies_of(team_id). Nothing else (no hill_* / zone_* / cover_points) is needed.

func cover_spot_2d() -> Vector2:
	return brain.cover_spot if brain != null else Vector2.INF


func goes_point_now() -> bool:
	return brain != null and brain.goes_point


## A new soldier takes over this unit between games: the brain is rebuilt from his ratings on the next physics frame.
func reset_ai() -> void:
	brain = null
	_arena = null
	_last_visible = 0
	target = null
	_goal2 = Vector2.INF
	_wp = Vector2.INF
	_wp_goal = Vector2.INF
	_set_crouch(false)


## Out of contact and on the move: what the sim calls sprinting (no enemy in sight, not shot at lately), never while he
## reloads or is spent (PLAY's rule: he can walk a reload, not sprint it).
func sprinting_now() -> bool:
	return alive and _last_visible == 0 and _since_damaged > 3.0 and move_fraction_now() > 0.3 and not sprint_locked \
		and not (weapon is FpsWeapon and (weapon as FpsWeapon).reloading)


## A Flex who has landed his flank (the Flanker ability's situation).
func flanked_now() -> bool:
	return brain != null and brain.flanked()


func in_cover_now() -> bool:
	return brain != null and brain.in_cover(_pos2())


func _pos2() -> Vector2:
	return Vector2(global_position.x, global_position.z)


func _role_init() -> void:
	_arena = world.arena_map()
	_arena.ensure_built()
	brain = FpsRoleBrain.new()
	var sch: Scheme = world.scheme_of(team_id) if world.has_method("scheme_of") else null
	brain.setup(soldier, team_id, role, slot, sch, rng)
	brain.zones_rule = world.has_method("spawn_protected")  # the match game owns the zone clock
	if fight_behaviours:
		brain.enable_fight(soldier)
	_role_refresh_mode()
	brain.reset_life()


func _role_refresh_mode() -> void:
	var mode: StringName = mode_override
	if mode == &"" and world != null and world.has_method("game_mode"):
		mode = world.game_mode()
	brain.set_koth(mode == MatchEngine.MODE_KOTH)


func _set_crouch(down: bool) -> void:
	if down == crouched or _col == null:
		return
	crouched = down
	var h := 1.0 if down else 1.8
	(_col.shape as CapsuleShape3D).height = h
	_col.position.y = h * 0.5
	(_mesh.mesh as CapsuleMesh).height = h
	_mesh.position.y = h * 0.5
	_head.position.y = 0.85 if down else EYE_HEIGHT


func _unit(n) -> Dictionary:
	var r = n.get("role")
	return {
		"pos": Vector2(n.global_position.x, n.global_position.z), "alive": n.alive,
		"role": int(r) if r != null else -1,
		"cover": n.cover_spot_2d() if n.has_method("cover_spot_2d") else Vector2.INF,
		"goes": n.goes_point_now() if n.has_method("goes_point_now") else false,
		"hp": n.hp_frac() * 100.0 if n.has_method("hp_frac") else 100.0,
	}


func _aim_height(n: Node3D) -> float:
	var down = n.get("crouched")
	if down == null:
		down = n.get("crouching")
	return 0.55 if down else EYE_HEIGHT * 0.8


## In a spawn zone within the protection window. Worlds that keep the clock (FpsMatchGame) answer; others get the plain rule
## (own zone, forever).
func _spawn_protected() -> bool:
	if world != null and world.has_method("spawn_protected"):
		return world.spawn_protected(self)
	if _arena == null:
		return false
	return ArenaMap.in_spawn_zone(team_id, _pos2())


func _role_scan() -> void:
	var best: Node3D = null
	var best_d := INF
	var count := 0
	_vis.clear()
	var from := global_position + Vector3(0, EYE_HEIGHT, 0)  # a ducked soldier still reads the field when he peeks
	var other := 1 - team_id
	for e in world.enemies_of(team_id):
		if not e.alive:
			continue
		var ep := Vector2(e.global_position.x, e.global_position.z)
		if world.has_method("spawn_protected"):
			if world.spawn_protected(e):
				continue  # untouchable while his protection lasts
		elif ArenaMap.in_spawn_zone(other, ep):
			continue  # untouchable in his spawn zone
		var d: float = e.global_position.distance_to(global_position)
		if d > tun["spot_range"]:
			continue
		var q := PhysicsRayQueryParameters3D.create(from, e.global_position + Vector3(0, _aim_height(e), 0))
		q.exclude = _own_rids()
		var r := get_world_3d().direct_space_state.intersect_ray(q)
		if not (r.is_empty() or HitboxRig.body_of(r["collider"]) == e):
			continue
		count += 1
		_vis[e.get_instance_id()] = true
		if d < best_d:
			best_d = d
			best = e
	_last_visible = count
	if best != target:
		target = best
		_target_seen_t = 0.0
	if best != null:
		brain.note_visible(Vector2(best.global_position.x, best.global_position.z))


func _role_tick() -> void:
	var pos2 := _pos2()
	var allies: Array = []
	var enemies: Array = []
	for a in world.allies_of(team_id):
		if a != self:
			allies.append(_unit(a))
	var other := 1 - team_id
	for e in world.enemies_of(team_id):
		var u := _unit(e)
		if world.has_method("spawn_protected"):
			if not world.spawn_protected(e):
				enemies.append(u)
		elif not ArenaMap.in_spawn_zone(other, u["pos"]):
			enemies.append(u)
	_role_refresh_mode()
	if brain.fight_any():
		brain.facing = facing2()
		if world.has_method("mood_of"):
			brain.mood = world.mood_of(team_id)
		var near := Vector2.INF
		if target != null and is_instance_valid(target) and target.alive:
			near = Vector2(target.global_position.x, target.global_position.z)
		brain.update_fight(pos2, _arena, near, health, ammo_fraction(), weapon.reloading if "reloading" in weapon else false,
			FpsHill.on_hill(global_position))
	if brain.koth:
		var squad := allies.duplicate()
		var me := _unit(self)
		me["self"] = true
		squad.append(me)
		brain.point_decisions(pos2, health, squad, enemies)
	_goal2 = brain.goal(pos2, _arena, allies, enemies, weapon.reloading if "reloading" in weapon else false)
	if brain.zones_rule:
		_goal2 = FpsSpawnRules.clamp_goal(pos2, _goal2)  # out of the zone promptly, and nobody chases into one
	state = brain.posture
	_set_crouch(brain.ducked(pos2))


## Ammo as a share of the magazine (1 for a weapon with no count).
func ammo_fraction() -> float:
	if weapon is FpsWeapon:
		return float((weapon as FpsWeapon).ammo) / maxf(1.0, float((weapon as FpsWeapon).mag_size()))
	return 1.0


## Where he faces, in the 2D frame (forward is -Z).
func facing2() -> Vector2:
	return Vector2(-sin(rotation.y), -cos(rotation.y))


## The sim's tactical reload: low on ammo (the sim's LOW_MAG, or his own ammo call) he tops up when he can do it safely,
## ducked in cover or out of contact, instead of waiting to run dry in the open.
func _tactical_reload() -> void:
	if not (weapon is FpsWeapon) or not brain.f_health or (weapon as FpsWeapon).reloading:
		return
	var low := float(maxi(MatchEngine.LOW_MAG, int(brain.fight.get("ammo_call", 0)))) / float(MatchEngine.MAG_SIZE)
	if ammo_fraction() > low or ammo_fraction() >= 1.0:
		return
	if (brain.in_cover(_pos2()) and not brain.peeking) or _last_visible == 0:
		(weapon as FpsWeapon).reload()


## Planted and aiming (the sim's PLANT_ACC_BONUS): a multiplier on his hit chance for the match game's spread hook.
func plant_mult() -> float:
	if brain == null:
		return 1.0
	return brain.plant_mult(Vector2(velocity.x, velocity.z).length() > 0.5)


## He side-stepped a moment ago: harder to hit (STRAFE_DODGE x his Agility).
func strafing_now() -> bool:
	return brain != null and brain.strafing_now()


func agility_rating() -> float:
	return float(_eff.get(Stats.AGILITY, 50)) if soldier != null else 50.0


func _role_process(delta: float) -> void:
	state_time += delta
	_since_damaged += delta
	if brain != null:
		_tactical_reload()
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.2
		_role_scan()
	var ticks := brain.advance(delta)
	if ticks > 0 or _goal2 == Vector2.INF:
		_role_tick()
	_role_move(delta)
	_role_aim(delta)


func _role_move(delta: float) -> void:
	var pos2 := _pos2()
	var stop := brain.ducked(pos2) or pos2.distance_to(_goal2) < 0.45
	var dir := Vector2.ZERO
	if not stop:
		_repath_t -= delta
		if _wp == Vector2.INF or _wp_goal == Vector2.INF or _goal2.distance_squared_to(_wp_goal) > 4.0 \
				or _repath_t <= 0.0 or pos2.distance_squared_to(_wp) < 0.25:
			_wp = _arena.next_waypoint(pos2, _goal2)
			_wp_goal = _goal2
			_repath_t = 2.0
		var to := _wp - pos2
		if to.length() < 0.001:
			stop = true
		else:
			dir = to.normalized()
	if stop:
		var side := Vector2.ZERO
		if brain.strafe_ok and target != null and is_instance_valid(target) and not brain.ducked(pos2):
			side = brain.strafe_vec(pos2)
		if side != Vector2.ZERO:
			# Planted in the open and committed: side-steps across the line to the threat (the sim's strafe-and-fire).
			var sp: float = _gait_speed() * _pace() * float(brain.fight.get("strafe_speed", 0.55))
			_steer_to(side.x * sp, side.y * sp, delta)
		else:
			velocity.x = move_toward(velocity.x, 0, 25.0 * delta)
			velocity.z = move_toward(velocity.z, 0, 25.0 * delta)
		_stuck_t = 0.0
	else:
		var speed: float = _gait_speed() * _pace()
		if brain.posture == FpsRoleBrain.POSTURE_BOUND or brain.posture == FpsRoleBrain.POSTURE_FALLBACK:
			speed *= 1.15
		elif target != null and brain.posture != FpsRoleBrain.POSTURE_POINT:
			speed *= 0.75  # fighting while closing
		_steer_to(dir.x * speed, dir.y * speed, delta)
		if Vector2(velocity.x, velocity.z).length() > 0.5 and _last_pos2 != Vector2.INF and pos2.distance_to(_last_pos2) < speed * delta * 0.15:
			_stuck_t += delta
			if _stuck_t > 0.6:
				_stuck_t = 0.0
				_repath_t = 0.0
		else:
			_stuck_t = 0.0
	_last_pos2 = pos2
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	move_and_slide()
	if brain.strafe_on and is_on_wall():
		brain.strafe_dir = -brain.strafe_dir  # bumped into something: back the other way
	if weapon is FpsWeapon:
		weapon.move_fraction = move_fraction_now()
		weapon.crouched = crouched


func _role_aim(delta: float) -> void:
	var look_at_pos: Vector3
	var has_target := target != null and is_instance_valid(target)
	var disciplined := has_target and brain.fight_any()
	if has_target:
		_target_seen_t += delta
		look_at_pos = _aim_point(delta) if disciplined else target.global_position + Vector3(0, _aim_height(target), 0)
	elif Vector2(velocity.x, velocity.z).length() > 0.5:
		look_at_pos = global_position + Vector3(velocity.x, 0, velocity.z) + Vector3(0, EYE_HEIGHT, 0)
	else:
		return
	var flat := look_at_pos - global_position
	flat.y = 0
	if flat.length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-flat.x, -flat.z), minf(1.0, 12.0 * delta))
	var to_t := look_at_pos - _head.global_position
	var pitch := atan2(to_t.y, Vector2(to_t.x, to_t.z).length())
	_head.rotation.x = lerp_angle(_head.rotation.x, pitch, minf(1.0, 12.0 * delta))
	if not has_target or _target_seen_t < tun["reaction_s"] or not fire_ready():
		return
	var pos2 := _pos2()
	if brain.in_cover(pos2) and not brain.peeking:
		return  # head down behind cover until the next peek
	if brain.slowed():
		# First sighting outside his cone, or hit from a side he could not see: a short hesitation before he answers.
		var until := maxi(brain.react_until, brain.surprise_until)
		if until > _slow_seen:
			_slow_seen = until
			_settle_t = maxf(_settle_t, 0.25 * float(until - brain.tick) * FpsRoleBrain.TICK_S)
	if _settle_t > 0.0:
		_settle_t -= delta
		return
	if disciplined and _pick_ally:
		return  # a teammate in the line and nothing else of him in sight: no round through a friend
	var dist := global_position.distance_to(target.global_position)
	if disciplined and _burst_n == 0:
		var pol := Shooter.policy(_eff, dist, _pressure(), rng)
		_burst_len = int(pol["rounds"])
		_fire_mode = pol["mode"]
	elif not disciplined:
		_burst_len = BURST
		_fire_mode = &""
	if barrel_blocked(look_at_pos):
		return  # his head clears the cover, his barrel does not
	var err := deg_to_rad(BASE_AIM_ERROR_DEG * _err_mult())
	var saved := _head.rotation
	_head.rotation += Vector3(rng.randf_range(-err, err), 0, 0)
	var res: Dictionary = weapon.try_fire()
	_head.rotation = saved
	if res.get("fired", res.get("hit", false)):
		_burst_n += 1
		if _burst_n >= _burst_len:
			_burst_n = 0
			# Fire rate by distance: the sim's shot chance (close = quick, far = slow, planted = faster) sets the pause.
			var moving := Vector2(velocity.x, velocity.z).length() > 0.5
			_settle_t = (0.45 + rng.randf() * 0.5) * brain.settle_scale(dist, moving, pos2)
			if disciplined:
				# His discipline: full auto barely lets go of the trigger, a tap waits for the sights to settle; rattled,
				# he may keep his head down a moment longer.
				_settle_t *= AUTO_REST if _fire_mode == Shooter.AUTO else 1.0
				var duck := Shooter.duck_chance(_pressure(), _eff)
				if duck > 0.0 and rng.randf() < duck:
					_settle_t += DUCK_S
	if res.get("hit", false):
		var c = res.get("collider")
		if apply_damage_itself and c != null and c.is_in_group(&"damageable") and c.has_method("take_damage"):
			res["source"] = self
			c.take_damage(res.get("damage", 0.0), res)
		shot_fired.emit(res)


## His composure pressure (Shooter): his rifle's suppression, built by near misses and hits.
func _pressure() -> float:
	if weapon == null:
		return 0.0
	var s = weapon.get("suppression")
	return float(s) if s != null else 0.0


## Aim error under fire: the composure pressure takes it from 1x (calm) to his tuning's fire_error_mult (fully rattled).
func _err_mult() -> float:
	return lerpf(1.0, float(tun.get("fire_error_mult", 1.0)), clampf(_pressure(), 0.0, 1.0))


## The part of his target he shoots at: the first of the chest, the head, the hips, the legs he can see (Shooter.pick_point,
## kept PICK_S). A teammate in the line and nothing else in sight sets _pick_ally (hold fire).
func _aim_point(delta: float) -> Vector3:
	var h := _aim_height(target)
	var base := target.global_position
	var pts: Array = [base + Vector3(0, h, 0), base + Vector3(0, h + 0.3, 0), base + Vector3(0, h * 0.7, 0),
		base + Vector3(0, h * 0.3, 0)]
	if target.has_method(&"hit_points"):
		var hp: Array = target.hit_points()   # his bones as drawn: an elbow past the wall is a point too
		if not hp.is_empty():
			pts = hp
	_pick_t -= delta
	if _pick_target != target or _pick_t <= 0.0:
		_pick_t = PICK_S
		_pick_target = target
		var mask: int = weapon.get("collision_mask") if weapon != null and weapon.get("collision_mask") != null else 0xFFFFFFFF
		var ally_group := StringName("fps_team_%d" % team_id)
		var me := self
		var tgt := target
		var space := get_world_3d().direct_space_state if is_inside_tree() else null
		var ex := _own_rids()
		var got := Shooter.pick_point(space, _head.global_position, pts, mask, ex,
			func(col: Object) -> bool:
				var b := HitboxRig.body_of(col)
				return b == tgt or (b is Node and (b as Node).is_ancestor_of(tgt)) \
					or (b is Node and tgt.is_ancestor_of(b as Node)),
			func(col: Object) -> bool:
				var b := HitboxRig.body_of(col)
				return b is Node and b != me and (b as Node).is_in_group(ally_group))
		_pick_i = maxi(int(got["index"]), 0)
		_pick_ally = bool(got["ally"])
	return pts[mini(_pick_i, pts.size() - 1)]
