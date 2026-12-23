class_name PilotBody
extends CharacterBody3D
## One soldier a person drives over the shoulder: his capsule, the shoulder camera (ADS pulls it in), his rifle (FpsWeapon,
## aim from his ratings), stamina, kneel, damage and his Mixamo actor (SoldierActor, gaits / reloads / hits). Needs no
## match: a drill scene adds one, calls setup() and dress(), and it runs itself (self_driven). PilotMode wraps one inside the
## franchise match, where the engine owns his health and death and the viewer owns his actor.
##
## Shaped like FpsPlayer (setup(Soldier), weapon, lock_movement, reload_enabled, controls_enabled, shot_fired, take_damage,
## stamina_fraction, suppress), so FpsDrill drives either. `yaw` is where he looks (forward -Z); armed, his body (rotation.y)
## faces it. Unarmed, standing still the camera orbits freely (round to his face) and his body stays put; once he moves
## he turns to the camera's yaw and moves camera-relative (W forward, S backpedal, A/D strafe, still facing the view).
## The camera and the actor are top_level, so only the capsule turns with him.

signal shot_fired(hit: Dictionary)
signal reload_started(duration: float)
signal reloaded
## A second R while reloading (active reload): the drill decides, then weapon.finish_reload_early() / extend_reload().
signal reload_tapped(progress: float)
signal damaged(amount: float, from_pos: Vector3)
## Health reached 0. He stays up (kneeling, controls off); whoever owns him decides what happens next (revive()).
signal downed
signal armed_changed(armed: bool)
## E (fps_interact) while he has control: the owner decides what is in reach (a rack, a door) and shows its prompt.
signal interact_pressed
## A move_to finished.
signal moved_to

const MOUSE_SENS := 0.0025
const SCALE := SoldierActor.BODY_SCALE
const RADIUS := 0.35 * SCALE
const HEIGHT := 1.8 * SCALE
const EYE := 1.62 * SCALE
const KNEEL_EYE := 1.05 * SCALE
## Hits above this height on a soldier are headshots (KNEEL_HEAD while he kneels).
const HEAD_Y := 1.55 * SCALE
const KNEEL_HEAD := 1.0 * SCALE
## Shoulder camera: back, right and up from his eye, and its field of view; ADS pulls it in.
const CAM_BACK := 3.1
const CAM_RIGHT := 0.95
const CAM_UP := 0.3
const FOV := 70.0
const ADS_BACK := 1.9
const ADS_RIGHT := 0.75
const ADS_FOV := 50.0
## The camera closer than this to his head (backed into a wall): his model is hidden so the view is not inside it.
const HIDE_NEAR := 0.55
const PITCH_MIN := deg_to_rad(-70.0)
const PITCH_MAX := deg_to_rad(60.0)
## How fast he turns to the camera's yaw once he moves while unarmed (1/s), and to his travel while sprinting armed.
const UNARMED_TURN := 10.0
const SPRINT_TURN := 12.0
## Out of a sprint the rifle comes up this long before it can fire (seconds), at Agility 50: 1.4x at 0, 0.6x at 99.
const SPRINT_TO_FIRE := 0.25
## Kneeling he crouch-walks (there is no crouch run): his pace times CROUCH_MULT, never over CROUCH_PACE_MAX m/s (the
## crouch_walk clips' stride).
const CROUCH_MULT := 0.55
const CROUCH_PACE_MAX := 2.4
const LAYER_WORLD := 1
const LAYER_SOLDIERS := 2
## How far the crosshair's world point is looked for (metres); past it, the point on the camera line this far out.
const AIM_REACH := 120.0
## Cover this close in front of the crosshair point is the thing he is aiming at, not something in the way (metres).
const BARREL_SLACK := 0.3

var camera: Camera3D
var weapon: FpsWeapon
## His model. dress() makes one; PilotMode hands him the viewer's.
var actor: SoldierActor
var stats := {}
var move := {}   ## FpsPlayer.derive_movement(stats)
var max_health := 100.0
var health := 100.0
var stamina := 100.0
var fatigue := 0.0
var controls_enabled := true
## Pinned (standing drills): he can look, aim and shoot, not walk.
var lock_movement := false
var reload_enabled := true
var capture_mouse := true
## Mouse motion is read in _input. False when he lives inside a SubViewport that gets no mouse events (the match viewer's
## world); the owner forwards them to look() instead (PilotMode._input).
var look_events := true
var is_downed := false
var kneeling := false
## Kept on a knee whatever the controls say (a drill that kneels him behind a barricade); he still aims and shoots.
var hold_kneel := false
## The camera is the owner's this while (a reveal shot): place_camera leaves it where it is.
var camera_hold := false
var sprinting := false
var speed := 0.0
var shoulder := 1.0
## Where he looks (radians, forward -Z): the camera and his aim. Armed, his body faces it.
var yaw := 0.0
## Carrying the rifle (set_armed).
var armed := true
var pitch := -0.08
var ads := 0.0
## True: runs itself every frame (_process). PilotMode sets false and calls step(), drive_actor() and place_camera().
var self_driven := true
## False: fatigue is the owner's to set (the match uses his Combatant's); true: sprinting builds it from his ratings.
var track_fatigue := true
## Scripted input (tools / tests): when set, these replace the keyboard and mouse. Keys: move (Vector2), sprint, fire,
## ads, reload, kneel, breath (bools).
var script_input := {}
## Optional Callable(sprinting: bool) -> float, his pace in m/s (the match uses the sim's own); default from his ratings.
var pace_hook := Callable()
## Optional Callable() -> bool: false holds his fire (between rounds).
var fire_gate := Callable()
## The gamepad (PilotInput): its state folds into input_state, its right stick turns him in step().
var pad := PilotInput.new()
## Optional Callable() -> bool: the crosshair is on an enemy (pad aim assist slows the look there).
var aim_on_target := Callable()
## His own rounds in flight (use_live_rounds; null: the weapon is hitscan or its owner flies them).
var live_rounds: BulletPool
## The brass his live rounds leave on the floor (use_live_rounds).
var casings: CasingFloor
var _shot_at := -1.0
var _shot_end := Vector3.INF
var _stamina_locked := false
var _stamina_delay := 0.0
var _hit := false
var _clock := 0.0
var _override := &""
var _override_loop := false
var _override_rate := 1.0
var _override_marks: Array = []   # [clip time, Callable, fired]
var _slide := {}
var _steering := false   # unarmed and walking under his own control this frame: he turns to the view
var _sprint_end := -INF  # _clock when his last sprint ended (SPRINT_TO_FIRE)


func _init() -> void:
	add_to_group(&"damageable")
	add_to_group(&"fps_player")
	collision_layer = LAYER_SOLDIERS
	collision_mask = LAYER_WORLD | CombatLayers.MOVE_BLOCK
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	cs.shape = cap
	cs.position.y = HEIGHT * 0.5
	add_child(cs)
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = FOV
	camera.near = 0.08
	add_child(camera)
	weapon = FpsWeapon.new()   # not in the tree: step() ticks it
	weapon.setup(camera, {}, self)
	weapon.collision_mask = LAYER_WORLD | LAYER_SOLDIERS
	weapon.equip(&"rifle")
	weapon.aim_source = _aim_source
	weapon.muzzle_source = muzzle_origin
	weapon.fire_gate = _can_fire
	weapon.fired.connect(_on_fired)
	weapon.reload_started.connect(func(d: float) -> void: reload_started.emit(d))
	weapon.reloaded.connect(func() -> void: reloaded.emit())
	weapon.reload_tapped.connect(func(p: float) -> void: reload_tapped.emit(p))
	setup_stats({})


func _ready() -> void:
	PilotInput.ensure_actions()
	if self_driven:
		camera.current = true
		if capture_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	if self_driven and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and weapon != null:
		weapon.free()


## FpsPlayer's setup: his feel (accuracy, sway, reload, speed...) from a soldier's ratings. `overrides` ({Stats id: value})
## replaces single ratings, e.g. a drill that wants the score to be the player's aim sets the accuracies to 99.
func setup(soldier: Soldier, overrides := {}) -> void:
	setup_stats(soldier.effective_stats() if soldier != null else {}, overrides)


func setup_stats(p_stats: Dictionary, overrides := {}) -> void:
	stats = p_stats
	if not overrides.is_empty():
		stats = p_stats.duplicate()
		stats.merge(overrides, true)
	move = FpsPlayer.derive_movement(stats)
	stamina = move["stamina_max"]
	max_health = FpsRatings.max_health(stats)
	health = max_health
	weapon.apply_stats(stats)
	if actor != null:
		actor.set_action_ratings(stats)


## Gives him his own base-body model wearing `loadout` in a `main` / `trim` kit (a drill; in the match the viewer's actor
## is used). With `look` he has that soldier's skin and hair colour (character creator), and his own 3D outfit when
## `loadout` is null; `hair` (alpha > 0) overrides the hair colour.
func dress(loadout: SoldierLoadout, main: Color, trim: Color, base := Color(0, 0, 0, 0), look: Soldier = null,
		hair := Color(0, 0, 0, 0)) -> void:
	if actor != null and actor.get_parent() == self:
		actor.queue_free()
	actor = SoldierActor.new()
	actor.top_level = true
	actor.show_ring = false
	actor.show_nameplate = false
	actor.set_outfit(main, trim, base)
	if look != null:
		if look.look != null:
			actor.set_skin(Look.SKIN[look.look.skin])
		if loadout == null:
			loadout = SoldierLook3D.loadout_for(look)
		if hair.a <= 0.0:
			hair = SoldierLook3D.hair_for(look)
	var g := actor.model as GltfSoldierModel
	if g != null and g.is_base_body() and loadout != null:
		g.set_loadout(loadout)
	if g != null and hair.a > 0.0:
		g.set_hair(hair)
	add_child(actor)
	actor.set_action_ratings(stats)
	actor.update_lod(Vector3.ZERO, 0)
	actor.snap_to(Vector2(global_position.x, global_position.z))


## Weapon overrides for drills: {semi_only: bool, infinite_mag: bool}.
func set_weapon_overrides(o: Dictionary) -> void:
	if o.get("semi_only", false):
		weapon.fire_mode = &"semi"
	if o.get("infinite_mag", false):
		reload_enabled = false
		weapon.mag_limit = 999
		weapon.auto_reload = false
		weapon.refill()


## SPRINT_TO_FIRE for a soldier of normalised Agility `agility` (0..1): the player's, and PLAY's AI soldiers' (SoldierActor).
static func fire_delay(agility: float) -> float:
	return SPRINT_TO_FIRE * lerpf(1.4, 0.6, agility)


## Puts him at `at` facing `p_yaw` (radians, forward -Z) and stopped.
func spawn(at: Vector3, p_yaw: float) -> void:
	position = at
	face(p_yaw)
	velocity = Vector3.ZERO
	if actor != null:
		actor.snap_to(Vector2(at.x, at.z))


## A new game or round: at `at` facing `p_yaw` (the field), standing, not sprinting, sliding or aiming down the sights,
## the view level and the rifle fresh (FpsWeapon.reset_state: no reload carried over).
func reset_round(at: Vector3, p_yaw: float) -> void:
	spawn(at, p_yaw)
	pitch = -0.08
	ads = 0.0
	speed = 0.0
	sprinting = false
	kneeling = false
	hold_kneel = false
	_slide = {}
	_sprint_end = -INF
	weapon.reset_state()


## Turns him and his view to `p_yaw`.
func face(p_yaw: float) -> void:
	yaw = p_yaw
	rotation.y = p_yaw


## With the rifle (default) or without (walking the career combine between drills): unarmed he cannot fire, aim or reload,
## his model drops the M4 for the unarmed gaits; standing he keeps his facing while the camera orbits, moving he turns to it.
func set_armed(p_armed: bool) -> void:
	if p_armed == armed:
		return
	armed = p_armed
	weapon.set_trigger(false)
	var g := actor.model as GltfSoldierModel if actor != null else null
	if armed:
		rotation.y = yaw
		if actor != null:
			actor.held_clip = _override
	if g != null:
		g.set_armed(armed)   # the M4 shows / goes at once (time it in a clip with at_override_time)
	armed_changed.emit(armed)


## Moves him to `at` facing `p_yaw` over `duration` s, through any clip override and ignoring collisions (stepping
## square to a rack). Emits moved_to when there; his own movement is held meanwhile.
func move_to(at: Vector3, p_yaw: float, duration := 0.3) -> void:
	_slide = {"from": position, "to": at, "yaw0": rotation.y, "yaw1": p_yaw, "t": 0.0, "dur": maxf(duration, 0.001)}


func is_moving_to() -> bool:
	return not _slide.is_empty()


func _step_slide(delta: float) -> void:
	_slide["t"] += delta
	var k := clampf(_slide["t"] / _slide["dur"], 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	position = (_slide["from"] as Vector3).lerp(_slide["to"], e)
	face(lerp_angle(_slide["yaw0"], _slide["yaw1"], e))
	velocity = Vector3.ZERO
	speed = 0.0 if _override != &"" else (_slide["from"] as Vector3).distance_to(_slide["to"]) / _slide["dur"]
	if k >= 1.0:
		_slide = {}
		moved_to.emit()


## Pins him to a spot (standing drills): he still looks, aims and shoots.
func pin(at: Vector3, yaw: float) -> void:
	spawn(at, yaw)
	lock_movement = true


func unpin() -> void:
	lock_movement = false


## Back on his feet after being downed: full health and stamina, controls on.
func revive() -> void:
	is_downed = false
	controls_enabled = true
	health = max_health
	stamina = move["stamina_max"]
	_stamina_locked = false


func is_ads() -> bool:
	return ads > 0.5


func stamina_fraction() -> float:
	return stamina / maxf(float(move["stamina_max"]), 0.001)


func reload_progress() -> float:
	return weapon.reload_progress()


## Where his shots go now (the crosshair, with recoil, sway and flinch).
func aim_direction() -> Vector3:
	return -weapon.aim_transform().basis.z


## The rifle's muzzle (his eye line when he has no model).
func muzzle_origin() -> Vector3:
	var m: Node3D = actor.model.get_muzzle() if actor != null and actor.model != null and actor.model.has_method(&"get_muzzle") \
		else null
	return m.global_position if m != null and m.is_inside_tree() else global_position + Vector3(0, _eye(), 0)


## The world point under the crosshair (the camera line, no recoil): the first wall or soldier on it, else AIM_REACH out.
## His model faces it and lines its rifle up on it, so the barrel points where his tracers go.
func crosshair_point() -> Vector3:
	var src := _aim_source()
	var h := _crosshair_hit()
	return src.origin - src.basis.z * AIM_REACH if h.is_empty() else h["position"]


## True when the first thing under the crosshair is a teammate's hitbox (his rounds would stop on him harmlessly).
func aiming_at_teammate() -> bool:
	var col: Object = _crosshair_hit().get("collider")
	return col is CombatHitbox and (col as CombatHitbox).friendly_to(weapon.team)


func _crosshair_hit() -> Dictionary:
	if not is_inside_tree() or not camera.is_inside_tree():
		return {}
	var src := _aim_source()
	var q := PhysicsRayQueryParameters3D.create(src.origin, src.origin - src.basis.z * AIM_REACH,
		LAYER_WORLD | LAYER_SOLDIERS, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q)


## True when hard cover sits between his barrel and the crosshair point (his rounds would stop on it); soft cover lets
## rounds through, so it does not count.
func barrel_blocked() -> bool:
	if not is_inside_tree():
		return false
	var from := muzzle_origin()
	var at := crosshair_point()
	var reach := from.distance_to(at) - BARREL_SLACK
	var skip: Array[RID] = [get_rid()]
	var space := get_world_3d().direct_space_state
	for _i in 4:
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, LAYER_WORLD, skip))
		if h.is_empty() or from.distance_to(h["position"]) >= reach:
			return false
		if CombatMaterial.pass_share(h["collider"]) <= 0.0:
			return true
		skip.append(h["rid"])
	return false


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and look_events and controls_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look((event as InputEventMouseMotion).relative)


## Esc frees the mouse, a click takes it back, Q (pad RB) swaps the shoulder.
func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseButton and event.pressed and capture_mouse and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				get_viewport().set_input_as_handled()
			KEY_Q:
				shoulder = -shoulder
				get_viewport().set_input_as_handled()
	elif PilotInput.pressed(event, &"pad_shoulder"):
		shoulder = -shoulder
		get_viewport().set_input_as_handled()


func look(relative: Vector2) -> void:
	var sens := MOUSE_SENS * PilotInput.mouse_sens * lerpf(1.0, 0.6, ads)
	yaw -= relative.x * sens
	pitch = clampf(pitch - relative.y * sens * (-1.0 if PilotInput.invert_y else 1.0), PITCH_MIN, PITCH_MAX)


## Points the crosshair at world point `at` (tools / tests). The camera sits off his shoulder, so it settles twice.
func look_at_point(at: Vector3) -> void:
	for i in 2:
		var d := at - camera.global_position if camera.is_inside_tree() else at - (position + Vector3(0, _eye(), 0))
		yaw = atan2(-d.x, -d.z)
		if armed:
			rotation.y = yaw
		pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), PITCH_MIN, PITCH_MAX)
		place_camera()


## This frame's controls: {move, sprint, fire, ads, reload, kneel, breath}.
func input_state() -> Dictionary:
	if not script_input.is_empty():
		return script_input
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	return pad.merge({"move": Input.get_vector("fps_left", "fps_right", "fps_forward", "fps_back"),
		"sprint": Input.is_action_pressed("fps_sprint"), "fire": captured and Input.is_action_pressed("fps_fire"),
		"ads": captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT), "reload": Input.is_action_just_pressed("fps_reload"),
		"kneel": Input.is_action_pressed("fps_crouch"), "breath": Input.is_action_pressed("fps_sprint") or (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)),
		"interact": InputMap.has_action(&"fps_interact") and Input.is_action_just_pressed(&"fps_interact")})


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	if not self_driven:
		return
	step(delta)
	drive_actor()
	place_camera()


## One frame of play: aim, movement, stamina and the rifle. `can_move` false holds him still (between rounds).
func step(delta: float, can_move := true) -> void:
	_clock += delta
	var input := input_state() if controls_enabled else {}
	var live := controls_enabled and not is_downed
	if live and script_input.is_empty():
		var turn := pad.look_delta(delta, ads, aim_on_target)
		yaw += turn.x
		pitch = clampf(pitch + turn.y, PITCH_MIN, PITCH_MAX)
	var hands := live and armed and _override == &""   # free to aim, shoot and reload
	ads = move_toward(ads, 1.0 if (hands and input.get("ads", false)) else 0.0, delta * 6.0)
	kneeling = is_downed or (live and armed and (hold_kneel or bool(input.get("kneel", false))) and _override == &"")
	var r := Vector2.ZERO
	_steering = false
	if live and input.get("interact", false):
		interact_pressed.emit()
	if not _slide.is_empty():
		_step_slide(delta)
		r = Vector2(speed, 0.0)
		_rest_stamina(delta)
	elif live and can_move and not lock_movement and not hold_kneel and _override == &"":
		r = _walk(delta, input)
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y = 0.0 if is_on_floor() or not is_inside_tree() else velocity.y - 9.8 * delta
		if is_inside_tree():
			move_and_slide()
		_rest_stamina(delta)
	speed = r.x
	var was_sprinting := sprinting
	sprinting = r.y > 0.5
	if was_sprinting and not sprinting:
		_sprint_end = _clock
	if not track_fatigue:
		pass   # the owner sets fatigue (the match: his Combatant's)
	elif sprinting:
		fatigue = minf(1.0, fatigue + FpsRatings.fatigue_gain(stats) * delta)
	else:
		fatigue = maxf(0.0, fatigue - FpsRatings.fatigue_recover(stats) * delta)
	weapon.move_fraction = clampf(speed / maxf(float(move["sprint_speed"]), 0.1), 0.0, 1.0)
	weapon.crouched = kneeling
	weapon.airborne = false
	weapon.fatigue = fatigue
	weapon.set_trigger(hands and bool(input.get("fire", false)) and not sprinting and _clock - _sprint_end >= fire_delay(FpsRatings.norm(stats, Stats.AGILITY)))
	if hands and reload_enabled and input.get("reload", false):
		if weapon.reloading:
			weapon.reload_tap()
		else:
			weapon.reload()
	weapon.tick(delta)
	if live_rounds != null:
		live_rounds.step(delta)
	if armed and sprinting and Vector2(velocity.x, velocity.z).length() > 0.5:
		# Sprinting he runs where he is going (backward: turned right round); only his head looks back at the view.
		rotation.y = lerp_angle(rotation.y, atan2(-velocity.x, -velocity.z), 1.0 - exp(-SPRINT_TURN * delta))
	elif armed:
		rotation.y = yaw
	elif _steering:
		rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-UNARMED_TURN * delta))
	_hold_override()


## Vector2(speed m/s, sprinting 0/1). Speed sets his sprint, Agility his acceleration, Endurance the stamina
## (FpsPlayer.derive_movement).
## Armed he sprints any way he moves (his body turns to it in step()), never while aiming, firing, reloading or
## kneeling; unarmed only forward. Kneeling he crouch-walks at a capped pace.
func _walk(delta: float, input: Dictionary) -> Vector2:
	var dir: Vector2 = input.get("move", Vector2.ZERO)
	var moving := dir.length() > 0.1
	_steering = moving and not armed
	var want_sprint: bool = bool(input.get("sprint", false)) and moving and ads < 0.5 and not weapon.reloading \
		and not kneeling and (dir.y < -0.1 if not armed else not (input.get("ads", false) or input.get("fire", false)))
	var st := FpsPlayer.step_stamina(stamina, move, want_sprint and not _stamina_locked, _stamina_locked, _stamina_delay, delta)
	stamina = st["stamina"]
	_stamina_locked = st["locked"]
	_stamina_delay = st["delay"]
	var sprint: bool = want_sprint and not _stamina_locked
	var pace: float = pace_hook.call(sprint) if pace_hook.is_valid() else float(move["sprint_speed" if sprint else "walk_speed"])
	if kneeling:
		pace = minf(pace * CROUCH_MULT, CROUCH_PACE_MAX)
	elif not sprint and ads > 0.5:
		pace *= 0.6
	var local := Vector3(dir.x, 0.0, dir.y)
	var wish := Basis(Vector3.UP, yaw) * local.limit_length(1.0) * pace if moving else Vector3.ZERO
	var accel: float = move["accel"]
	velocity.x = move_toward(velocity.x, wish.x, accel * delta)
	velocity.z = move_toward(velocity.z, wish.z, accel * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	if is_inside_tree():
		move_and_slide()
	return Vector2(Vector2(velocity.x, velocity.z).length(), 1.0 if sprint else 0.0)


func _rest_stamina(delta: float) -> void:
	var st := FpsPlayer.step_stamina(stamina, move, false, _stamina_locked, _stamina_delay, delta)
	stamina = st["stamina"]
	_stamina_locked = st["locked"]
	_stamina_delay = st["delay"]


func _can_fire() -> bool:
	return controls_enabled and armed and not is_downed and (not fire_gate.is_valid() or bool(fire_gate.call()))


func _eye() -> float:
	return lerpf(EYE, KNEEL_EYE, 1.0 if kneeling else 0.0)


# ---------------------------------------------------------------- damage

## A hit from `from_pos`: health, a flinch on his model and the rifle knocked about. Returns the damage taken.
func apply_damage(amount: float, from_pos := Vector3.INF, head := false) -> float:
	if is_downed or amount <= 0.0:
		return 0.0
	amount *= FpsRatings.DAMAGE_MULT
	var applied := minf(amount, health)
	health -= applied
	weapon.suppress(minf(1.0, amount / 25.0))
	_hit = true
	if head and actor != null:
		actor.notify_headshot()
	damaged.emit(applied, from_pos)
	if health <= 0.0:
		is_downed = true
		controls_enabled = false
		weapon.set_trigger(false)
		downed.emit()
	return applied


## The "damageable" contract (FpsWeapon, FpsBot): hit = {headshot, source, position, ...}.
func take_damage(amount: float, hit: Dictionary = {}) -> float:
	var src = hit.get("source", null)
	var from: Vector3 = (src as Node3D).global_position if src is Node3D and (src as Node3D).is_inside_tree() \
		else hit.get("position", Vector3.INF)
	return apply_damage(amount, from, bool(hit.get("headshot", false)))


func is_headshot(world_pos: Vector3) -> bool:
	return world_pos.y - global_position.y >= (KNEEL_HEAD if kneeling else HEAD_Y)


func suppress(amount: float) -> void:
	if not is_downed:
		weapon.suppress(amount)


# ---------------------------------------------------------------- his model

## Plays `clip` on his model in place of the locomotion (a sled push, a stance, a rack pickup), looping it when `loop`, at
## `rate` (negative: backwards from its end, e.g. putting a rifle back with the pickup clip), cross-faded in over `blend` s.
func play_override(clip: StringName, loop := false, rate := 1.0, blend := 0.0) -> void:
	_override = clip
	_override_loop = loop
	_override_rate = rate if rate != 0.0 else 1.0
	_override_marks.clear()
	var g := actor.model as GltfSoldierModel if actor != null else null
	if actor != null:
		actor.held_clip = clip
	if g != null and g.animation_player().has_animation(clip):
		g.play_clip(clip, _override_rate, blend)


## Calls `cb` once when the playing override reaches `clip_time` s into the clip (going backwards: once it is back to
## it), e.g. set_armed(true) the moment his hand closes on the rifle. Call after play_override.
func at_override_time(clip_time: float, cb: Callable) -> void:
	_override_marks.append([clip_time, cb, false])


func end_override() -> void:
	_override = &""
	_override_marks.clear()
	if actor != null:
		actor.held_clip = &""


func _hold_override() -> void:
	var g := actor.model as GltfSoldierModel if actor != null and _override != &"" else null
	if g == null or not g.animation_player().has_animation(_override):
		return
	var ap := g.animation_player()
	var pos := ap.current_animation_position if ap.current_animation == String(_override) else -1.0
	var back := _override_rate < 0.0
	for m in _override_marks:
		if not m[2] and pos >= 0.0 and ((pos >= m[0]) if not back else (pos <= m[0])):
			m[2] = true
			(m[1] as Callable).call()
	if not _override_loop:
		return
	var done := pos <= 0.02 if back else pos >= ap.current_animation_length - 0.02
	if not ap.is_playing() or pos < 0.0 or done:
		g.play_clip(_override, _override_rate)


## Hands his model this frame's snapshot (the gaits, reload, flinch, kneel and the aim pitch follow). `extra` overrides
## keys (the match passes his id, team, health, life and the ground).
func drive_actor(extra := {}) -> void:
	if actor == null:
		return
	var p := Vector2(global_position.x, global_position.z) if is_inside_tree() else Vector2(position.x, position.z)
	var alive := bool(extra.get("alive", true))
	if extra.has("pos"):
		p = extra["pos"]
	actor.position = Vector3(p.x, global_position.y if is_inside_tree() else 0.0, p.y)
	actor.drive_speed = speed if alive else 0.0
	actor.drive_move = Vector3(velocity.x, 0.0, velocity.z)
	var fwd := Vector2(-sin(rotation.y), -cos(rotation.y))
	var firing := alive and _clock - _shot_at < 0.12
	var aim := alive and armed and not sprinting and _override == &""
	var heading := aim or (alive and (_override != &"" or not armed))   # an override / unarmed: his model on his heading
	var at := crosshair_point() if aim else Vector3.INF
	var aim_pos := Vector2(at.x, at.z) if aim and Vector2(at.x, at.z).distance_to(p) > 2.0 \
		else (p + fwd * 20.0 if heading else Vector2.INF)
	var s := {"pos": p, "prev_pos": p, "hp": health, "max_hp": max_health, "alive": alive,
		"posture": &"ducked" if kneeling else MatchEngine.POSTURE_ADVANCE, "reload_ticks": 1 if weapon.reloading else 0,
		"reload_secs": weapon.reload_total if weapon.reloading else 0.0,
		"ammo": weapon.ammo, "firing": firing, "aim_pos": aim_pos, "aim_point": at,
		"target_pos": Vector2(_shot_end.x, _shot_end.z) if firing else Vector2.INF,
		"target_point": _shot_end if firing else Vector3.INF, "hit_recently": _hit and alive,
		"aim_pitch": pitch if aim else 0.0, "sprinting": sprinting and alive, "look_yaw": yaw}
	s.merge(extra, true)
	actor.push_snapshot(s)
	_hit = false
	var g := actor.model as GltfSoldierModel
	if not armed and alive and _override == &"" and g != null:
		actor.held_clip = &"unarmed"   # his gaits come from move_unarmed, not the rifle state machine
		var local := Basis(Vector3.UP, rotation.y).inverse() * Vector3(velocity.x, 0.0, velocity.z)
		g.move_unarmed(speed, Vector2(local.x, local.z))   # backpedal / strafe clips while he faces the view


# ---------------------------------------------------------------- camera

## Over the right (or left, Q) shoulder, pulled in front of any wall behind him; ADS pulls in and narrows. His model is
## hidden if the camera ends up in his head.
func place_camera() -> void:
	if camera_hold:
		return
	var pivot := global_position + Vector3(0, _eye(), 0) if is_inside_tree() else position + Vector3(0, _eye(), 0)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var want := pivot + basis * Vector3(lerpf(CAM_RIGHT, ADS_RIGHT, ads) * shoulder, CAM_UP, lerpf(CAM_BACK, ADS_BACK, ads))
	var at := clear_view(pivot, want)
	camera.global_transform = Transform3D(basis, at)
	camera.fov = lerpf(FOV, ADS_FOV, ads)
	if actor != null and actor.model != null:
		actor.model.visible = at.distance_to(pivot) > HIDE_NEAR


## A camera spot `want` looking at `pivot`, pulled in front of any wall between them (and a little off it).
func clear_view(pivot: Vector3, want: Vector3) -> Vector3:
	if not is_inside_tree():
		return want
	var q := PhysicsRayQueryParameters3D.create(pivot, want, LAYER_WORLD, [get_rid()])
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty():
		return want
	var hit: Vector3 = h["position"]
	return hit - (hit - pivot).normalized() * minf(0.25, hit.distance_to(pivot) * 0.5)


## Shots leave from the camera line but start level with him, so nothing between the camera and his shoulder is hit.
func _aim_source() -> Transform3D:
	var xf := camera.global_transform
	var fwd := -xf.basis.z
	var eye := (global_position if is_inside_tree() else position) + Vector3(0, _eye(), 0)
	var ahead := maxf((eye - xf.origin).dot(fwd), 0.0)
	return Transform3D(xf.basis, xf.origin + fwd * ahead)


func _on_fired(result: Dictionary) -> void:
	_shot_at = _clock
	var src := _aim_source()
	_shot_end = result["position"] if result["hit"] or result.get("pending", false) else src.origin - src.basis.z * 80.0
	if live_rounds == null:
		shot_fired.emit(result)


## The Combine's live fire: his rifle's rounds fly in a pool of his own (stepped in step()), and shot_fired reports each
## when it lands, hit or miss, with the target and region it hit. PLAY gives the weapon its own pool instead. The pool's
## LiveFireBudget tier is the build's, and every round fired throws a casing that lies on the floor for the session
## (casings: a CasingFloor).
func use_live_rounds(team := 0) -> BulletPool:
	if live_rounds == null:
		live_rounds = BulletPool.new()
		live_rounds.name = "Rounds"
		live_rounds.top_level = true
		live_rounds.tier = LiveFireBudget.tier()
		add_child(live_rounds)
		if DisplayServer.get_name() != "headless":
			live_rounds.with_visual()
		weapon.landed.connect(_on_round_landed)
		casings = CasingFloor.new(live_rounds.tier)
		casings.top_level = true
		add_child(casings)
		weapon.fired.connect(_on_live_fired)
	weapon.projectiles = live_rounds
	weapon.team = team
	weapon.collision_mask |= CombatLayers.WORLD_SOFT
	return live_rounds


func _on_live_fired(result: Dictionary) -> void:
	if casings != null and result.get("fired", true):
		casings.shell(muzzle_origin(), aim_direction(), global_position.y)


func _on_round_landed(result: Dictionary) -> void:
	if live_rounds != null:
		shot_fired.emit(result)
