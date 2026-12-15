class_name PilotMode
extends Node
## Player mode in the franchise 3D viewer: a person drives one soldier over the shoulder while everyone else is the
## ordinary match AI (MatchPilot hands his Combatant to this controller instead of the AI). Built on top of a normal
## MatchViewer3D, so the map, the Mixamo soldier and his whole animation set, the HUD, the rules and the respawns are the
## ones of a watched match.
##
## Here: his CharacterBody3D (moved every frame against the map's colliders, FpsArena colliders_only), the shoulder camera,
## his rifle (FpsWeapon, aim from his ratings), a hitbox following each other soldier's actor, and a small HUD. His actor is
## driven every frame (SoldierActor.drive_speed), so the gaits, reloads, hits and deaths are the same animations. When he
## dies, PilotSpectate holds the camera on his body and then follows his teammates until he is back in.
##
## Spike: crouch, jump, cover, aim pitch on the rig and gamepad come in the Foundation phase.

const MOUSE_SENS := 0.0025
const SCALE := SoldierActor.BODY_SCALE
const RADIUS := 0.35 * SCALE
const HEIGHT := 1.8 * SCALE
const EYE := 1.62 * SCALE
## Hits above this height on a soldier are headshots.
const HEAD_Y := 1.55 * SCALE
## Shoulder camera: back, right and up from his eye, and its field of view; ADS pulls it in.
const CAM_BACK := 3.1
const CAM_RIGHT := 0.95
const CAM_UP := 0.3
const FOV := 70.0
const ADS_BACK := 1.9
const ADS_FOV := 50.0
const LAYER_WORLD := 1
const LAYER_SOLDIERS := 2
## Body more than this far from his Combatant at a frame: the engine moved him (respawn, new round), follow it.
const TELEPORT_M := 6.0

var viewer: MatchViewer3D
var pilot: MatchPilot
var body: CharacterBody3D
var camera: Camera3D
var weapon: FpsWeapon
var colliders: FpsArena
var hud: PilotHud
var spectate: PilotSpectate
var shoulder := 1.0
var _root: Node3D
var _yaw := 0.0
var _pitch := -0.08
var _ads := 0.0
var _move := {}
var _stamina := 100.0
var _stamina_locked := false
var _stamina_delay := 0.0
var _proxies := {}   # soldier id -> Proxy
var _shot_at := -1.0
var _shot_end := Vector2.INF
var _prev_hp := 100.0
var _clock := 0.0
## Scripted input (tools / tests): when set, these replace the keyboard and mouse.
var script_input := {}


## Puts a person in control of soldier `soldier_id` in `v` (called from the viewer's _ready).
static func attach(v: MatchViewer3D, soldier_id: int) -> PilotMode:
	var p := PilotMode.new()
	p.name = "PilotMode"
	p.viewer = v
	p.pilot = MatchPilot.attach(v.engine, soldier_id)
	v.intro_enabled = false
	v.replay_enabled = false
	v.set_speed(1.0)
	v._bar.visible = false   # speed / camera / Sim to End are watch controls
	v.add_child(p)
	return p


func _ready() -> void:
	FpsPlayer.ensure_input_actions()
	_root = Node3D.new()
	_root.name = "Pilot"
	viewer._world.add_child(_root)
	colliders = FpsArena.make(viewer.engine.arena, {"colliders_only": true})
	_root.add_child(colliders)
	body = CharacterBody3D.new()
	body.collision_layer = 0
	body.collision_mask = LAYER_WORLD
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	cs.shape = cap
	cs.position.y = HEIGHT * 0.5
	body.add_child(cs)
	_root.add_child(body)
	camera = Camera3D.new()
	camera.fov = FOV
	camera.near = 0.08
	_root.add_child(camera)
	camera.current = true
	spectate = PilotSpectate.new(self)
	var c := pilot.combatant()
	var soldier: Soldier = c.soldier if c != null else null
	var stats: Dictionary = soldier.effective_stats() if soldier != null else {}
	_move = FpsPlayer.derive_movement(stats)
	_stamina = _move["stamina_max"]
	weapon = FpsWeapon.new()
	weapon.setup(camera, stats, body)
	weapon.collision_mask = LAYER_WORLD | LAYER_SOLDIERS
	weapon.equip(&"rifle")
	weapon.mag_limit = MatchEngine.mag_size()
	weapon.ammo = weapon.mag_size()
	weapon.infinite_reserve = true
	weapon.aim_source = _aim_source
	weapon.fire_gate = _can_fire
	weapon.fired.connect(_on_fired)
	if c != null:
		body.position = Vector3(c.pos.x, 0.0, c.pos.y)
		_yaw = atan2(-c.facing.x, -c.facing.y)
		_prev_hp = c.hp
	hud = PilotHud.new()
	hud.mode = self
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer.add_child(hud)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	pilot.detach()
	if weapon != null:
		weapon.free()
		weapon = null
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look((event as InputEventMouseMotion).relative)


## Every key is his while he plays (the watch keys - speed, views, pause - do not apply); Esc frees the mouse. While he is
## down, left / right click switch the teammate followed.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and spectate.spectating() \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				spectate.cycle(1)
			MOUSE_BUTTON_RIGHT:
				spectate.cycle(-1)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _fighting():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_Q:
				shoulder = -shoulder
		get_viewport().set_input_as_handled()


func look(relative: Vector2) -> void:
	var sens := MOUSE_SENS * lerpf(1.0, 0.6, _ads)
	_yaw -= relative.x * sens
	_pitch = clampf(_pitch - relative.y * sens, deg_to_rad(-70.0), deg_to_rad(60.0))


## Point the crosshair at world point `at` (tools / tests). The camera sits off his shoulder, so settle it twice.
func look_at_point(at: Vector3) -> void:
	if spectate != null and spectate.dead:
		return
	for i in 2:
		var d := at - camera.global_position if camera.is_inside_tree() else at - (body.position + Vector3(0, EYE, 0))
		_yaw = atan2(-d.x, -d.z)
		_pitch = atan2(d.y, Vector2(d.x, d.z).length())
		_place_camera()


## The match is live (not between rounds, at a card or over): he may shoot.
func _fighting() -> bool:
	return not viewer.engine.finished and not viewer._hold and viewer._clock >= viewer._hold_until


func _can_fire() -> bool:
	var c := pilot.combatant()
	return c != null and c.alive and _fighting()


func _input_state() -> Dictionary:
	if not script_input.is_empty():
		return script_input
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	return {"move": Input.get_vector("fps_left", "fps_right", "fps_forward", "fps_back"),
		"sprint": Input.is_action_pressed("fps_sprint"), "fire": captured and Input.is_action_pressed("fps_fire"),
		"ads": captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT), "reload": Input.is_action_just_pressed("fps_reload")}


## Called by the viewer every frame, after the engine has stepped and before the actors animate.
func frame(delta: float) -> void:
	_clock += delta
	var c := pilot.combatant()
	_sync_proxies()
	var input := _input_state()
	var alive := c != null and c.alive
	if c != null and Vector2(body.position.x, body.position.z).distance_to(c.pos) > TELEPORT_M:
		body.position = Vector3(c.pos.x, 0.0, c.pos.y)
		body.velocity = Vector3.ZERO
	_ads = move_toward(_ads, 1.0 if (alive and input.get("ads", false)) else 0.0, delta * 6.0)
	var speed := 0.0
	var sprinting := false
	if alive and _fighting():
		var r := _walk(c, delta, input)
		speed = r.x
		sprinting = r.y > 0.5
	else:
		body.velocity = Vector3.ZERO
	weapon.move_fraction = clampf(speed / maxf(float(_move["sprint_speed"]), 0.1), 0.0, 1.0)
	weapon.fatigue = c.fatigue if c != null else 0.0
	weapon.set_trigger(alive and bool(input.get("fire", false)) and not sprinting)
	if alive and input.get("reload", false):
		weapon.reload()
	weapon.tick(delta)
	pilot.pos = Vector2(body.position.x, body.position.z)
	pilot.facing = Vector2(-sin(_yaw), -cos(_yaw))
	pilot.sprinting = sprinting
	pilot.reloading = weapon.reloading
	pilot.mag = weapon.ammo
	_drive_actor(c, speed)
	if c != null and not c.alive and not spectate.dead:
		spectate.begin(_clock)
	elif alive and spectate.dead:
		spectate.end()
		_yaw = atan2(-c.facing.x, -c.facing.y)
		_pitch = -0.08
	if spectate.dead:
		spectate.update(_clock, delta)
	else:
		_place_camera()


## One frame of movement: Vector2(speed m/s, sprinting 0/1). Pace is the sim's own (his Speed, fatigue and the weather,
## MatchEngine._step_rate) so he is no faster than the soldiers he plays with; Agility widens the strafe, Endurance the
## sprint (Combatant.sprint) and his stamina.
func _walk(c: MatchEngine.Combatant, delta: float, input: Dictionary) -> Vector2:
	var dir: Vector2 = input.get("move", Vector2.ZERO)
	var moving := dir.length() > 0.1
	var want_sprint := bool(input.get("sprint", false)) and moving and dir.y < -0.1 and _ads < 0.5 and not weapon.reloading
	var st := FpsPlayer.step_stamina(_stamina, _move, want_sprint and not _stamina_locked, _stamina_locked, _stamina_delay, delta)
	_stamina = st["stamina"]
	_stamina_locked = st["locked"]
	_stamina_delay = st["delay"]
	var sprinting := want_sprint and not _stamina_locked
	var pace := viewer.engine._step_rate(c) / MatchEngine.TICK_SECONDS
	if sprinting:
		pace *= c.sprint
	elif _ads > 0.5:
		pace *= 0.6
	var local := Vector3(dir.x * float(_move["strafe"]), 0.0, dir.y)
	var wish := Basis(Vector3.UP, _yaw) * local.limit_length(1.0) * pace if moving else Vector3.ZERO
	var accel: float = _move["accel"]
	body.velocity.x = move_toward(body.velocity.x, wish.x, accel * delta)
	body.velocity.z = move_toward(body.velocity.z, wish.z, accel * delta)
	body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - 9.8 * delta
	body.move_and_slide()
	return Vector2(Vector2(body.velocity.x, body.velocity.z).length(), 1.0 if sprinting else 0.0)


## His actor follows the body exactly, with the snapshot the viewer would give him (so hit flinches, reloads, the death and
## the respawn pop all play), aiming where the camera looks.
func _drive_actor(c: MatchEngine.Combatant, speed: float) -> void:
	var a: SoldierActor = viewer.actors.get(pilot.soldier_id)
	if a == null or c == null:
		return
	var p := Vector2(body.position.x, body.position.z) if c.alive else c.pos
	a.position = Vector3(p.x, 0.0, p.y)
	a.drive_speed = speed if c.alive else 0.0
	a.drive_move = Vector3(body.velocity.x, 0.0, body.velocity.z)
	var fwd := Vector2(-sin(_yaw), -cos(_yaw))
	var hit := c.hp < _prev_hp - 0.01
	_prev_hp = c.hp
	var firing := c.alive and _clock - _shot_at < 0.12
	a.push_snapshot({"id": c.soldier.id, "team": c.team, "pos": p, "prev_pos": p, "hp": c.hp, "alive": c.alive,
		"posture": MatchEngine.POSTURE_ADVANCE, "reload_ticks": 1 if weapon.reloading else 0, "ammo": weapon.ammo,
		"firing": firing, "aim_pos": p + fwd * 20.0 if c.alive else Vector2.INF,
		"target_pos": _shot_end if firing else Vector2.INF, "hit_recently": hit and c.alive,
		"ground": viewer._ground_kind(c), "ground_depth": viewer.engine.weather.depth_at(c.pos)})


## Over the right (or left, Q) shoulder, pulled in front of any wall behind him.
func _place_camera() -> void:
	var pivot := body.position + Vector3(0, EYE, 0)
	var basis := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	var back := lerpf(CAM_BACK, ADS_BACK, _ads)
	var want := pivot + basis * Vector3(CAM_RIGHT * shoulder, CAM_UP, back)
	camera.global_transform = Transform3D(basis, clear_view(pivot, want))
	camera.fov = lerpf(FOV, ADS_FOV, _ads)


## A camera spot `want` looking at `pivot`, pulled in front of any wall between them.
func clear_view(pivot: Vector3, want: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(pivot, want, LAYER_WORLD, [body.get_rid()])
	var h := body.get_world_3d().direct_space_state.intersect_ray(q)
	return want if h.is_empty() else pivot + (h["position"] - pivot) * 0.9


## The soldier the camera is on: him, or the teammate followed while he is down (the viewer hides that one's nameplate).
func camera_subject() -> int:
	return spectate.subject if spectate.spectating() else pilot.soldier_id


## A kill event from the engine (called by the viewer as it reads them): remembers who put him down.
func on_kill(e: Dictionary) -> void:
	if int(e["victim"]) == pilot.soldier_id:
		spectate.killer_id = int(e["killer"])
		spectate.headshot = bool(e.get("headshot", false))


## Shots leave from the camera line but start level with him, so nothing between the camera and his shoulder is hit.
func _aim_source() -> Transform3D:
	var xf := camera.global_transform
	var fwd := -xf.basis.z
	var ahead := maxf((body.position + Vector3(0, EYE, 0) - xf.origin).dot(fwd), 0.0)
	return Transform3D(xf.basis, xf.origin + fwd * ahead)


func _on_fired(result: Dictionary) -> void:
	pilot.fired(1)
	_shot_at = _clock
	var src := _aim_source()
	var end: Vector3 = result["position"] if result["hit"] else src.origin - src.basis.z * 80.0
	_shot_end = Vector2(end.x, end.z)


## A hitbox on every other soldier's actor (where he is drawn, which is where the person aims).
func _sync_proxies() -> void:
	for id in _proxies.keys():
		if not viewer.actors.has(id):
			_proxies[id].queue_free()
			_proxies.erase(id)
	for id in viewer.actors:
		if id == pilot.soldier_id:
			continue
		if not _proxies.has(id):
			var made := Proxy.new()
			made.mode = self
			made.soldier_id = id
			_root.add_child(made)
			_proxies[id] = made
		var px: Proxy = _proxies[id]
		var c: MatchEngine.Combatant = viewer._by_id.get(id)
		var on: bool = c != null and c.alive and viewer.engine.squads[c.team].has(c)
		px.collision_layer = LAYER_SOLDIERS if on else 0
		px.position = (viewer.actors[id] as SoldierActor).position


## A bullet of his hit soldier `id`. Lands in the engine now; a kill is shown at once, where the person saw him fall.
func _hit(id: int, amount: float, head: bool) -> void:
	var c: MatchEngine.Combatant = viewer._by_id.get(id)
	if c == null or not c.alive:
		return
	var a: SoldierActor = viewer.actors.get(id)
	if not pilot.land(c, amount * MatchEngine.BULLET_DAMAGE_SCALE, head):
		return
	hud.hit_marker(head, not c.alive)
	if c.alive or a == null:
		return
	c.pos = Vector2(a.position.x, a.position.z)
	c.prev_pos = c.pos
	viewer._consume_events()
	a.push_snapshot({"id": id, "team": c.team, "pos": c.pos, "prev_pos": c.pos, "hp": 0.0, "alive": false})


## Stands in for a soldier's body for his rifle (FpsWeapon hits group "damageable").
class Proxy extends StaticBody3D:
	var mode: PilotMode
	var soldier_id := -1

	func _init() -> void:
		collision_mask = 0
		add_to_group(&"damageable")
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = PilotMode.RADIUS
		cap.height = PilotMode.HEIGHT
		cs.shape = cap
		cs.position.y = PilotMode.HEIGHT * 0.5
		add_child(cs)

	func take_damage(amount: float, info: Dictionary = {}) -> float:
		mode._hit(soldier_id, amount, bool(info.get("headshot", false)))
		return amount

	func is_headshot(world_pos: Vector3) -> bool:
		return world_pos.y - global_position.y >= PilotMode.HEAD_Y
