class_name FpsPlayer
extends CharacterBody3D
## First-person player: mouse look, WASD, sprint, crouch, jump, stamina, health and a weapon.
## Builds its collision, head, camera and weapon in code, so a bare FpsPlayer node in a scene works.
## Feel comes from a Soldier's ratings through the static derive_movement() (see setup()).
##
## Damage contract: in group "damageable"; take_damage(amount, hit) and is_headshot(world_pos).

signal shot_fired(hit: Dictionary)
signal damaged(amount: float, source)
signal died(source)

const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.1
const EYE_OFFSET := 0.15  ## eyes this far below the top of the capsule
const WALK_SPEED := 4.4   ## the walk at Speed 50 (m/s); Speed sets the walk and the sprint (FpsRatings)
const CROUCH_MULT := 0.55
const JUMP_VELOCITY := 4.6
## Out of a sprint his rifle comes up this long before it fires (s, at Agility 50; Agility scales it), as in PLAY.
const SPRINT_TO_FIRE := 0.25
## How far the crosshair line looks for a wall or a soldier (m).
const AIM_REACH := 120.0
## Cover this close to the crosshair point does not count as blocking his barrel (m).
const BARREL_SLACK := 0.3

@export var mouse_sensitivity: float = 0.0022
@export var max_health: float = 100.0
@export var weapon_id: StringName = &"rifle"
@export var capture_mouse: bool = true
@export var infinite_reserve: bool = false
## Which squad he plays for (teamwork looks for teammates in the same team, awareness for the others).
@export var team_id: int = 0

var soldier: Soldier = null
## His team's kit {main, trim, base?} for his posed body (the career match sets it before he enters the tree).
var kit := {}
var weapon: FpsWeapon
var health: float = 100.0
var stamina: float = 100.0
var move: Dictionary = {}  ## result of derive_movement()
var dead: bool = false
## Read-only mirror of `dead`, so bots and the match game treat him like a bot (`alive`).
var alive: bool:
	get:
		return not dead
var controls_enabled: bool = true
## Optional Callable(player) -> bool; when it returns false the player takes no damage (the match's spawn-zone safety).
var damage_gate: Callable = Callable()
## Active ability tiers {id: tier} (the career match sets them): Stand Fast cuts damage below half health.
var abil: Dictionary = {}
## Match fatigue as it acts in real time (FpsStamina): a slower pace, and no sprinting when spent.
var pace_mult := 1.0
var sprint_locked := false
## Standing drills pin him to the spot: he can still look and shoot, but not walk, sprint or jump.
var lock_movement: bool = false
## Drills that must not allow a reload switch it off (R then does nothing).
var reload_enabled: bool = true
var sprinting: bool = false
var crouching: bool = false
var recovering_stamina: bool = false  ## true after hitting 0 until stamina recovers a bit
var fatigue: float = 0.0  ## 0..1, builds while sprinting and lingers (endurance), opens the crosshair
var team_bonus: float = 0.0  ## teamwork: a fractional bonus while teammates are close
var _team_t: float = 0.0

var head: Node3D
var camera: Camera3D
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _look_pitch: float = 0.0
var _stamina_delay: float = 0.0
var _gravity: float = 9.8
var _stats: Dictionary = {}
## His bone hitboxes (the mannequin rig: he is first person, nothing to draw). The rounds hit those, not his capsule.
var body: FpsSoldierBody
## Where he has been hit: a leg slows him, an arm sways and kicks his rifle, a head hit shakes his aim (FpsWounds).
var wounds := FpsWounds.new()
## His own round pool when nobody handed him one (weapon.projectiles), so his rounds always fly.
var own_rounds: BulletPool
var _clock := 0.0
var _sprint_end := -INF
var _fire_held := false


func _init() -> void:
	add_to_group(&"damageable")
	add_to_group(&"fps_player")
	move = derive_movement({})
	stamina = move["stamina_max"]


func _ready() -> void:
	ensure_input_actions()
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	health = max_health
	add_to_group(StringName("fps_team_%d" % team_id))
	_build()
	# A posed, never-drawn soldier: his bone hitboxes ride its bones, so an elbow past cover can be hit (as PLAY's).
	body = FpsSoldierBody.new(self, team_id, true, kit, soldier, true)
	weapon.setup(camera, _stats, self)
	weapon.infinite_reserve = infinite_reserve
	weapon.equip(weapon_id)
	weapon.team = team_id
	weapon.collision_mask = CombatLayers.ROUND_MASK
	weapon.exclude = body.exclude()
	weapon.muzzle_source = muzzle_origin
	# Every round flies (BulletPool) and reports when it lands.
	weapon.landed.connect(func(r: Dictionary) -> void: shot_fired.emit(r))
	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build() -> void:
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.35
	_capsule.height = STAND_HEIGHT
	_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _shape == null:
		_shape = CollisionShape3D.new()
		_shape.name = "CollisionShape3D"
		add_child(_shape)
	_shape.shape = _capsule
	_shape.position.y = STAND_HEIGHT * 0.5
	head = get_node_or_null("Head") as Node3D
	if head == null:
		head = Node3D.new()
		head.name = "Head"
		add_child(head)
	head.position.y = STAND_HEIGHT - EYE_OFFSET
	camera = head.get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		camera.fov = 80.0
		camera.current = true
		head.add_child(camera)
	weapon = get_node_or_null("Weapon") as FpsWeapon
	if weapon == null:
		weapon = FpsWeapon.new()
		weapon.name = "Weapon"
		add_child(weapon)


# ---------------------------------------------------------------- stat mapping

## Ratings -> feel. Pure function so tests (and the HUD) need no scene.
## SPEED -> walk and sprint speed, AGILITY -> acceleration (back to pace after a turn or a start),
## ENDURANCE -> stamina size and recovery. The other ratings live in FpsRatings.
static func derive_movement(stats: Dictionary) -> Dictionary:
	var agi := clampf(float(stats.get(Stats.AGILITY, 50)) / 99.0, 0.0, 1.0)
	var end := clampf(float(stats.get(Stats.ENDURANCE, 50)) / 99.0, 0.0, 1.0)
	return {
		"walk_speed": FpsRatings.walk_speed(stats),
		"sprint_speed": FpsRatings.sprint_speed(stats),
		"crouch_speed": FpsRatings.walk_speed(stats) * CROUCH_MULT,
		"accel": FpsRatings.accel(stats),
		"air_accel": lerpf(2.0, 3.5, agi),
		"stamina_max": lerpf(60.0, 140.0, end),
		"stamina_regen": lerpf(8.0, 24.0, end),
		"stamina_drain": 18.0,
		"stamina_delay": lerpf(1.6, 0.6, end),
	}


## One stamina step. Returns the new {stamina, sprinting_allowed, delay}.
static func step_stamina(cur: float, mv: Dictionary, wants_sprint: bool, locked: bool, delay: float,
		delta: float) -> Dictionary:
	var mx: float = mv["stamina_max"]
	var s := cur
	var d := delay
	var lock := locked
	if wants_sprint and not lock:
		s = maxf(0.0, s - float(mv["stamina_drain"]) * delta)
		d = float(mv["stamina_delay"])
		if s <= 0.0:
			lock = true
	else:
		d = maxf(0.0, d - delta)
		if d <= 0.0:
			s = minf(mx, s + float(mv["stamina_regen"]) * delta)
	if lock and s >= mx * 0.25:
		lock = false
	return {"stamina": s, "locked": lock, "delay": d}


func setup(p_soldier: Soldier) -> void:
	soldier = p_soldier
	_stats = soldier.effective_stats() if soldier else {}
	move = derive_movement(_stats)
	stamina = move["stamina_max"]
	max_health = FpsRatings.max_health(_stats)
	health = max_health
	if weapon:
		weapon.apply_stats(_stats)


func stamina_fraction() -> float:
	return stamina / maxf(float(move["stamina_max"]), 0.001)


# ---------------------------------------------------------------- input

static func ensure_input_actions() -> void:
	var keys := {
		&"fps_forward": KEY_W, &"fps_back": KEY_S, &"fps_left": KEY_A, &"fps_right": KEY_D,
		&"fps_sprint": KEY_SHIFT, &"fps_crouch": KEY_CTRL, &"fps_jump": KEY_SPACE,
		&"fps_reload": KEY_R, &"fps_fire_mode": KEY_V,
		&"fps_weapon_1": KEY_1, &"fps_weapon_2": KEY_2, &"fps_weapon_3": KEY_3, &"fps_weapon_4": KEY_4,
	}
	for action in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
	if not InputMap.has_action(&"fps_fire"):
		InputMap.add_action(&"fps_fire")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event(&"fps_fire", mb)


## Mouse look reads _input, not _unhandled_input: when the player runs inside the app's Control UI, a full-screen Control
## would swallow the motion event before it got here and the crosshair would not move.
func _input(event: InputEvent) -> void:
	if dead or not controls_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look((event as InputEventMouseMotion).relative)


func _unhandled_input(event: InputEvent) -> void:
	if dead or not controls_enabled:
		return
	if event is InputEventMouseButton and event.pressed and capture_mouse \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Rotate the view by a mouse delta (pixels).
func look(relative: Vector2) -> void:
	rotate_y(-relative.x * mouse_sensitivity)
	_look_pitch = clampf(_look_pitch - relative.y * mouse_sensitivity, deg_to_rad(-89.0), deg_to_rad(89.0))


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if dead:
		if body != null:
			body.sync(false, crouching, _capsule.height, Vector3.INF)
		return
	_ensure_rounds()
	var input_dir := Vector2.ZERO
	var want_sprint := false
	var want_crouch := false
	var want_jump := false
	if controls_enabled:
		input_dir = Input.get_vector("fps_left", "fps_right", "fps_forward", "fps_back")
		want_sprint = Input.is_action_pressed("fps_sprint")
		want_crouch = Input.is_action_pressed("fps_crouch")
		want_jump = Input.is_action_just_pressed("fps_jump")
		_fire_held = Input.is_action_pressed("fps_fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		want_sprint = want_sprint and not _fire_held   # the trigger ends a sprint, as in PLAY
		weapon.set_trigger(_fire_held and fire_ready())
		if Input.is_action_just_pressed("fps_reload") and reload_enabled:
			if weapon.reloading:
				weapon.reload_tap()  # a second press during a reload is the active-reload press
			else:
				weapon.reload()
		if Input.is_action_just_pressed("fps_fire_mode"):
			weapon.cycle_fire_mode()
		for i in 4:
			if Input.is_action_just_pressed("fps_weapon_%d" % (i + 1)):
				var ids := FpsWeaponDefs.ids()
				if i < ids.size():
					weapon.equip(ids[i])
	simulate(delta, input_dir, want_sprint, want_crouch, want_jump)
	if own_rounds != null and weapon.projectiles == own_rounds:
		own_rounds.step(delta)


## His rifle can fire now: not sprinting, and the sprint-to-fire delay (SPRINT_TO_FIRE, Agility scales it) is over.
func fire_ready() -> bool:
	return not sprinting and _clock - _sprint_end >= SPRINT_TO_FIRE * lerpf(1.4, 0.6, FpsRatings.norm(_stats, Stats.AGILITY))


# Nobody handed his rifle a round pool: he gets his own, so no surface fires hitscan.
func _ensure_rounds() -> void:
	if weapon == null or weapon.projectiles != null or not is_inside_tree():
		return
	if own_rounds == null:
		own_rounds = BulletPool.new()
		own_rounds.name = "Rounds"
		own_rounds.top_level = true
		own_rounds.tier = LiveFireBudget.tier()
		add_child(own_rounds)
		if DisplayServer.get_name() != "headless":
			own_rounds.with_visual()
	weapon.projectiles = own_rounds


## Movement step, separated from input so tests and scripted drills can drive the player.
func simulate(delta: float, input_dir: Vector2, want_sprint: bool, want_crouch: bool, want_jump: bool) -> void:
	if lock_movement:
		input_dir = Vector2.ZERO
		want_sprint = false
		want_jump = false
	_set_crouch(want_crouch, delta)
	var moving := input_dir.length() > 0.1
	_clock += delta
	# He can walk through a reload but not sprint until it is done.
	var can_sprint := want_sprint and moving and not crouching and is_on_floor() and input_dir.y <= 0.1 and not sprint_locked \
		and not (weapon != null and weapon.reloading)
	var was_sprinting := sprinting
	var st := step_stamina(stamina, move, can_sprint and not recovering_stamina, recovering_stamina,
			_stamina_delay, delta)
	stamina = st["stamina"]
	recovering_stamina = st["locked"]
	_stamina_delay = st["delay"]
	sprinting = can_sprint and not recovering_stamina
	if was_sprinting and not sprinting:
		_sprint_end = _clock
	var speed: float = move["walk_speed"]
	if crouching:
		speed = move["crouch_speed"]
	elif sprinting:
		speed = move["sprint_speed"]
	# Agility is the acceleration: how soon he is back to pace after a turn, a stop or a start.
	speed *= pace_mult * wounds.speed_mult()
	var local := Vector3(input_dir.x, 0.0, input_dir.y)
	var wish := global_transform.basis * local * speed if moving else Vector3.ZERO
	var accel: float = move["accel"] if is_on_floor() else move["air_accel"]
	velocity.x = move_toward(velocity.x, wish.x, accel * delta * speed * 0.5 + accel * delta)
	velocity.z = move_toward(velocity.z, wish.z, accel * delta * speed * 0.5 + accel * delta)
	if is_on_floor():
		if want_jump and not crouching:
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= _gravity * delta
	move_and_slide()
	# weapon context + view
	var horiz := Vector2(velocity.x, velocity.z).length()
	weapon.move_fraction = clampf(horiz / float(move["sprint_speed"]), 0.0, 1.0)
	weapon.crouched = crouching
	weapon.airborne = not is_on_floor()
	# Endurance: sprinting tires you, resting recovers; fatigue opens the crosshair.
	if sprinting:
		fatigue = minf(1.0, fatigue + FpsRatings.fatigue_gain(_stats) * delta)
	else:
		fatigue = maxf(0.0, fatigue - FpsRatings.fatigue_recover(_stats) * delta)
	weapon.fatigue = fatigue
	_team_t -= delta
	if _team_t <= 0.0:
		_team_t = 0.25
		team_bonus = FpsRatings.team_bonus(_stats, teammate_distances())
	weapon.team_bonus = team_bonus
	head.rotation.x = _look_pitch
	# The crosshair carries recoil climb, sway and flinch (FpsWeapon.aim_offset), so the camera itself stays put.
	camera.rotation = Vector3.ZERO
	wounds.tick(delta)
	wounds.apply(weapon)
	_sync_body()


# His posed body onto him: his gait, crouch, aim and the locomotion rules (sprinting faces travel).
func _sync_body() -> void:
	if body == null:
		return
	var look := Vector3.INF
	if head != null and head.is_inside_tree():
		look = head.global_position - head.global_basis.z * 20.0
	var rel := weapon != null and weapon.reloading
	body.sync(not dead, crouching, _capsule.height, look, _fire_held and not dead, health, max_health, rel, Vector3.INF,
		false, weapon.reload_total if rel else 0.0, {"sprinting": sprinting, "look_yaw": rotation.y})


## His rifle's muzzle on his posed body (his eye when there is none): where his rounds leave.
func muzzle_origin() -> Vector3:
	var m := body.muzzle() if body != null else Vector3.INF
	if m.x < INF:
		return m
	return head.global_position if head != null and head.is_inside_tree() else global_position + Vector3(0, STAND_HEIGHT - EYE_OFFSET, 0)


## The world point under the crosshair (the camera line, no recoil): the first wall or soldier on it, else AIM_REACH out.
func crosshair_point() -> Vector3:
	var h := _crosshair_hit()
	var src := camera.global_transform
	return src.origin - src.basis.z * AIM_REACH if h.is_empty() else h["position"]


## True when the first thing under the crosshair is a teammate's hitbox (his rounds would stop on him harmlessly).
func aiming_at_teammate() -> bool:
	var col: Object = _crosshair_hit().get("collider")
	return col is CombatHitbox and (col as CombatHitbox).friendly_to(team_id)


func _crosshair_hit() -> Dictionary:
	if not is_inside_tree() or camera == null or not camera.is_inside_tree():
		return {}
	var src := camera.global_transform
	var ex: Array[RID] = body.exclude() if body != null else [get_rid()]
	var q := PhysicsRayQueryParameters3D.create(src.origin, src.origin - src.basis.z * AIM_REACH,
		CombatLayers.ROUND_MASK, ex)
	return get_world_3d().direct_space_state.intersect_ray(q)


## True when hard cover sits between his barrel and the crosshair point (his rounds would stop on it); soft cover lets
## rounds through, so it does not count.
func barrel_blocked() -> bool:
	if not is_inside_tree() or dead:
		return false
	var from := muzzle_origin()
	var at := crosshair_point()
	var reach := from.distance_to(at) - BARREL_SLACK
	var skip: Array[RID] = body.exclude() if body != null else [get_rid()]
	var space := get_world_3d().direct_space_state
	for _i in 4:
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, CombatLayers.WORLD_SOLID | CombatLayers.WORLD_SOFT, skip))
		if h.is_empty() or from.distance_to(h["position"]) >= reach:
			return false
		if CombatMaterial.pass_share(h["collider"]) <= 0.0:
			return true
		skip.append(h["rid"])
	return false


func _set_crouch(want: bool, delta: float) -> void:
	if want:
		crouching = true
	elif crouching and not _blocked_above():
		crouching = false
	var target := CROUCH_HEIGHT if crouching else STAND_HEIGHT
	_capsule.height = move_toward(_capsule.height, target, 6.0 * delta)
	_shape.position.y = _capsule.height * 0.5
	head.position.y = _capsule.height - EYE_OFFSET


func _blocked_above() -> bool:
	if not is_inside_tree():
		return false
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, CROUCH_HEIGHT - 0.1, 0),
			global_position + Vector3(0, STAND_HEIGHT + 0.05, 0), collision_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# ---------------------------------------------------------------- damage

func take_damage(amount: float, hit: Dictionary = {}) -> float:
	if dead or amount <= 0.0:
		return 0.0
	if damage_gate.is_valid() and not damage_gate.call(self):
		return 0.0
	# Standing on the hill, anchor absorbs damage; teamwork helps a little (Strength is his bigger health pool).
	amount *= FpsRatings.DAMAGE_MULT * (1.0 - team_bonus * 0.5) * FpsAbilityFx.damage_taken_mult(abil, health / max_health * 100.0)
	if FpsHill.on_hill(global_position):
		amount *= FpsRatings.anchor_damage_mult(_stats)
	if weapon:
		weapon.suppress(minf(1.0, amount / 25.0))
	var applied := minf(amount, health)
	health -= applied
	var source = hit.get("source", null)
	damaged.emit(applied, source)
	if health <= 0.0:
		dead = true
		weapon.set_trigger(false)
		died.emit(source)
	return applied


## A round on one of his bone hitboxes (HitboxRig): the damage, and the wound it leaves.
func take_region_damage(amount: float, region: StringName, hit: Dictionary = {}) -> float:
	var applied := take_damage(amount, hit)
	if applied > 0.0 and not dead:
		wounds.hit(region, applied, max_health)
	if applied > 0.0 and body != null:
		body.notify_hit(region, hit, applied, dead)
	return applied


## Distances (metres) to living teammates (same team_id), for the teamwork bonus.
func teammate_distances() -> Array:
	var out: Array = []
	if not is_inside_tree():
		return out
	for n in get_tree().get_nodes_in_group(StringName("fps_team_%d" % team_id)):
		if n == self or not (n is Node3D):
			continue
		if n.get("alive") == false or n.get("dead") == true:
			continue
		out.append(global_position.distance_to((n as Node3D).global_position))
	return out


## Shot at (a bullet went close): builds suppression and shakes the crosshair (composure decides how much).
func suppress(amount: float) -> void:
	if not dead and weapon:
		weapon.suppress(amount)


## The ratings other nodes read about him (a fast mover grazes a little).
func rating_stats() -> Dictionary:
	return _stats


func move_fraction_now() -> float:
	return weapon.move_fraction if weapon else 0.0


func is_headshot(world_pos: Vector3) -> bool:
	return world_pos.y >= global_position.y + _capsule.height - 0.3


func heal(amount: float) -> void:
	if not dead:
		health = minf(max_health, health + amount)


func respawn(at: Vector3 = Vector3.INF) -> void:
	dead = false
	health = max_health
	stamina = move["stamina_max"]
	recovering_stamina = false
	velocity = Vector3.ZERO
	if at != Vector3.INF:
		global_position = at
	weapon.refill()
	wounds.reset()
	wounds.apply(weapon)
	sprinting = false
	_sprint_end = -INF
	_sync_body()
