class_name PilotMode
extends Node
## Player mode in the franchise 3D viewer: a person drives one soldier over the shoulder while everyone else is the
## ordinary match AI (MatchPilot hands his Combatant to this controller instead of the AI). Built on top of a normal
## MatchViewer3D, so the map, the Mixamo soldier and his whole animation set, the HUD, the rules and the respawns are the
## ones of a watched match.
##
## The soldier himself is a PilotBody (capsule, shoulder camera, rifle, stamina, kneel, aim pitch), the same one the career
## drills drive. Here it runs at the viewer's pace (frame()), moves at the sim's speed for him, and drives the viewer's actor
## of him; the engine owns his health and death. Also here: the map's colliders (FpsArena colliders_only), a hitbox following
## each other soldier's actor and a small HUD. When he dies, PilotSpectate holds the camera on his body and then follows his
## teammates until he is back in.

const SCALE := PilotBody.SCALE
const RADIUS := PilotBody.RADIUS
const HEIGHT := PilotBody.HEIGHT
const EYE := PilotBody.EYE
const HEAD_Y := PilotBody.HEAD_Y
const CAM_BACK := PilotBody.CAM_BACK
const CAM_RIGHT := PilotBody.CAM_RIGHT
const CAM_UP := PilotBody.CAM_UP
const FOV := PilotBody.FOV
const LAYER_WORLD := PilotBody.LAYER_WORLD
const LAYER_SOLDIERS := PilotBody.LAYER_SOLDIERS
## Body more than this far from his Combatant at a frame: the engine moved him (respawn, new round), follow it.
const TELEPORT_M := 6.0
## A game-break card's Continue is dead this long (s) after it opens, and until fire / accept are let go (gate_card).
const CARD_ARM_S := 0.6
## Sideways speed (m/s) that counts as a strafe for the AI's dice (his Agility dodge).
const STRAFE_SPEED := 1.2
## Pad aim assist reach (m) and half-width of the slowed zone around an enemy (m, at his range).
const AIM_ASSIST_M := 60.0
const AIM_ASSIST_HALF_W := 0.9

var viewer: MatchViewer3D
var pilot: MatchPilot
var body: PilotBody
var camera: Camera3D
var weapon: FpsWeapon
var colliders: FpsArena
var hud: PilotHud
var menu: PilotMenu
var spectate: PilotSpectate
var _root: Node3D
var hitboxes: PilotHitboxes
var fire: PilotFire
## Every round in the air (his and the AI's), stepped each frame while play is on.
var bullets: BulletPool
var _prev_hp := 100.0
var _clock := 0.0
## The enemy in his crosshair at his last shot, and how far (FpsWeapon asks spread_mult_hook before every shot).
var _probe: MatchEngine.Combatant = null
var _probe_dist := 30.0
var _freed_at_card := false


## Puts a person in control of soldier `soldier_id` in `v` (seat() calls it when he is on the floor).
static func attach(v: MatchViewer3D, soldier_id: int) -> PilotMode:
	var p := PilotMode.new()
	p.name = "PilotMode"
	p.viewer = v
	v.stop_live()   # the watch's live fire hands over to his (the queued rounds back in the magazines)
	p.pilot = MatchPilot.attach(v.engine, soldier_id)
	v.replay_enabled = false
	v.set_speed(1.0)
	v._bar.visible = false   # speed / camera / Sim to End are watch controls
	v.add_child(p)
	return p


## The career PLAY seat, called by the viewer at its start and after every lineup change (sync_squads): v.pilot_id on the
## floor is piloted, off it (a bench start, or the coach pulled him at a game break) the person watches, with the coach's
## card, and "Sim to my return" on the bar. Back on the floor, he is piloted again. Nothing once the match is over.
static func seat(v: MatchViewer3D, start := false) -> void:
	if v.pilot_id < 0 or v.engine.finished:
		return
	var on := false
	for squad in v.engine.squads:
		for c: MatchEngine.Combatant in squad:
			on = on or c.soldier.id == v.pilot_id
	if v.gm_play:   # franchise PLAY: the GM picks his man at the breaks (PilotPicker), no coach cards, no "Sim to my return"
		if on and v._pilot == null:
			v._pilot = attach(v, v.pilot_id)
		elif not on and v._pilot != null:
			(v._pilot as PilotMode).release(false)
		return
	if on and v._pilot == null:
		v._pilot = attach(v, v.pilot_id)
		if not start:
			coach_card(v, FpsCoachCard.RETURNS)
	elif not on and v._pilot != null:
		(v._pilot as PilotMode).release(false)
		coach_card(v, FpsCoachCard.PULLED)
	elif not on and start:
		coach_card(v, FpsCoachCard.BENCH_START)
	if v._return_btn != null:
		v._return_btn.visible = not on   # pad A presses it (MatchViewer3D._unhandled_input)


## Franchise PLAY at a break, after the GM's lineup is locked in (the viewer's _close_subs): the PilotPicker over the five now
## on the floor. KEEP OR SWITCH, or PICK WHO TO PLAY NEXT when the GM subbed his man out. The match stays held until he picks
## (or chooses to watch).
static func open_break_picker(v: MatchViewer3D) -> void:
	if v.picker != null:
		return
	v._hold = true
	var ti := v._user_index()
	var fl := {}
	for row: Dictionary in v.engine.sub_info(ti)["floor"]:
		fl[row["slot"]] = row["soldier"]
	var now: Soldier = null
	for so: Soldier in v.teams[ti].roster:
		if so.id == v.pilot_id:
			now = so
	var kind := PilotPicker.BREAK if fl.values().has(now) else PilotPicker.SUBBED_OUT
	var p := PilotPicker.make(v.teams[ti], v.match_ref, kind, fl, now, v.engine)
	p.use_3d = v.use_3d_picker
	p.picks = TeamKit.choice
	v.picker = p
	v.add_child(p)
	p.picked.connect(func(so: Soldier) -> void:
		_close_picker(v)
		if v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id != so.id:
			(v._pilot as PilotMode).release(false)   # a switch hands the old man back to the AI
		v.pilot_id = so.id
		seat(v))
	p.backed.connect(func() -> void:   # WATCH INSTEAD: the rest is watched (all five the AI's; the GM still subs)
		_close_picker(v)
		if v._pilot != null:
			(v._pilot as PilotMode).release(true)
		v.pilot_id = -1)
	v._hud_show(false)


static func _close_picker(v: MatchViewer3D) -> void:
	if v.picker != null:
		v.picker.queue_free()
		v.picker = null
	v._hud_show(true)
	v._hold = v.intro != null


## Franchise PLAY mid-game: while he is down, the GM takes over living teammate `id` (the one he was is the AI's again).
static func take_over(v: MatchViewer3D, id: int) -> void:
	if not v.gm_play or v.engine.finished:
		return
	var c: MatchEngine.Combatant = v._by_id.get(id)
	if c == null or not c.alive or v.teams[c.team] != v.user_team or not v.engine.squads[c.team].has(c):
		return
	if v._pilot != null:
		if (v._pilot as PilotMode).pilot.soldier_id == id:
			return
		(v._pilot as PilotMode).release(false)
	v.pilot_id = id
	seat(v)


## The coach's line at a pull, a bench start or a return (FpsCoachCard), over the match for a few seconds.
static func coach_card(v: MatchViewer3D, kind: StringName) -> FpsCoachCard:
	var old := v.get_node_or_null(^"CoachCard")
	if old != null:
		old.name = "CoachCardOld"
		old.queue_free()
	var so: Soldier = null
	var team: Team = v.teams[0]
	for t: Team in v.teams:
		for s: Soldier in t.roster:
			if s.id == v.pilot_id:
				so = s
				team = t
	var ctx := {"kind": kind, "name": so.tag() if so != null else "", "game": v.engine.result().games.size() + 1,
		"stamina": v.engine.stamina_of(so) if so != null else 1.0}
	var c := FpsCoachCard.make(ctx, UiKit.accent_of(team))
	c.set_anchors_preset(Control.PRESET_CENTER_TOP)
	c.offset_left = -260.0
	c.offset_right = 260.0
	c.offset_top = 90.0
	c.offset_bottom = 90.0
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(c)
	var tw := c.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(c, "modulate:a", 0.0, 0.6)
	tw.tween_callback(c.queue_free)
	return c


func _ready() -> void:
	_root = Node3D.new()
	_root.name = "Pilot"
	viewer._world.add_child(_root)
	colliders = FpsArena.make(viewer.engine.arena, {"colliders_only": true})
	_root.add_child(colliders)
	bullets = BulletPool.new()
	bullets.name = "Bullets"
	_root.add_child(bullets)
	bullets.with_visual()
	body = PilotBody.new()
	body.name = "PilotBody"
	body.self_driven = false
	body.capture_mouse = false
	body.look_events = false   # the viewer's SubViewport gets no mouse events; _input forwards them
	body.track_fatigue = false
	body.collision_layer = 0   # the AI's rounds hit his actor's bone hitboxes (PilotHitboxes.LAYER_SELF), never his rifle
	body.remove_from_group(&"damageable")
	var c := pilot.combatant()
	body.setup(c.soldier if c != null else null)
	body.pace_hook = _pace
	body.fire_gate = _fighting
	body.aim_on_target = on_target
	body.shot_fired.connect(_on_shot_fired)
	body.reload_started.connect(func(_d: float) -> void: pilot.reload_started())
	weapon = body.weapon
	weapon.mag_limit = MatchEngine.mag_size()
	weapon.ammo = weapon.mag_size()
	weapon.infinite_reserve = true
	weapon.spread_mult_hook = _shot_spread
	weapon.projectiles = bullets   # his rounds fly too: the hit (and its marker) lands when the round gets there
	weapon.collision_mask |= CombatLayers.WORLD_SOFT
	weapon.team = c.team if c != null else -1
	var tiers := pilot.ability_tiers()   # his ability knobs on the rifle (the old FpsMatchGame._wire_unit)
	weapon.reload_mult = FpsAbilityFx.reload_mult(tiers)
	weapon.headshot_bonus = FpsAbilityFx.headshot_bonus(tiers)
	weapon.move_cut = FpsAbilityFx.move_cut(tiers)
	weapon.fatigue_cut = FpsAbilityFx.fatigue_cut(tiers)
	camera = body.camera
	hitboxes = PilotHitboxes.new(self, _root)
	fire = PilotFire.new(self, hitboxes)
	fire.log = viewer.live_log   # the match's round log (WatchLive) goes on through his spell
	fire.log_rounds = true
	pilot.resolver = fire
	weapon.landed.connect(fire.on_pilot_round)   # his near misses rattle the AI as theirs rattle him
	pilot.difficulty = PilotInput.difficulty
	if c != null:
		body.spawn(Vector3(c.pos.x, 0.0, c.pos.y), atan2(-c.facing.x, -c.facing.y))
		_prev_hp = c.hp
	_root.add_child(body)
	camera.current = true
	body.actor = viewer.actors.get(pilot.soldier_id)
	spectate = PilotSpectate.new(self)
	hud = PilotHud.new()
	hud.mode = self
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewer.add_child(hud)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	pilot.detach()
	# Not when another pilot already took over (take_over / a switch at a break): the mouse is his.
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and (viewer._pilot == null or viewer._pilot == self):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Franchise PLAY, while he is down and the camera follows a living teammate: that teammate (E / pad Y takes him over).
func take_over_target() -> MatchEngine.Combatant:
	if not viewer.gm_play or spectate == null or not spectate.spectating() or viewer._hold:
		return null
	var t: MatchEngine.Combatant = viewer._by_id.get(spectate.subject)
	return t if t != null and t.alive and viewer.engine.squads[t.team].has(t) else null


## Mouse look: the body sits in the viewer's SubViewport, which mouse events never reach.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and menu == null and body.controls_enabled and not spectate.dead \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		body.look((event as InputEventMouseMotion).relative)


## Every key is his while he plays (the watch keys - speed, views, pause - do not apply); Esc (pad Start) opens the menu
## (PilotMenu), Q swaps the shoulder. While he is down, left / right click (pad RB / LB) switch the teammate followed.
func _unhandled_input(event: InputEvent) -> void:
	if menu != null or viewer.intro != null:   # the intro has the keys (skip) until it ends
		return
	if event is InputEventJoypadButton:
		if PilotInput.pressed(event, &"pad_menu"):
			open_menu()
		elif take_over_target() != null and PilotInput.pressed(event, &"pad_take_over"):
			take_over(viewer, take_over_target().soldier.id)
		elif spectate.spectating() and PilotInput.pressed(event, &"pad_shoulder"):
			spectate.cycle(1)
		elif spectate.spectating() and PilotInput.pressed(event, &"pad_prev"):
			spectate.cycle(-1)
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and spectate.spectating() \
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
				open_menu()
			KEY_Q:
				body.shoulder = -body.shoulder
			KEY_E:
				if take_over_target() != null:
					take_over(viewer, take_over_target().soldier.id)
		get_viewport().set_input_as_handled()


## Point the crosshair at world point `at` (tools / tests).
func look_at_point(at: Vector3) -> void:
	if spectate == null or not spectate.dead:
		body.look_at_point(at)


## The match is live (not between rounds, at a card, paused or over): he may move and shoot.
func _fighting() -> bool:
	return not viewer.engine.finished and not viewer._hold and not viewer.paused and viewer._clock >= viewer._hold_until


## Pauses the match under the Esc menu.
func open_menu() -> void:
	if menu == null and not viewer.engine.finished:
		menu = PilotMenu.open(self)


## Hands him back to the match AI and the viewer back to watching (the menu's Hand over / Sim to End, the match end, or the
## coach benching him). The engine's AI picks him up at its next tick and the viewer animates his actor from snapshots
## again. `for_good`: the person is done playing this match (he is not piloted again if he comes back on).
func release(for_good := true) -> void:
	if viewer._pilot != self:
		return
	viewer._pilot = null
	viewer._bar.visible = true
	if for_good:
		viewer.pilot_id = -1
		if viewer._return_btn != null:
			viewer._return_btn.visible = false
	pilot.detach()
	viewer.hud.card.arm_s = 0.0
	for id: int in viewer.actors:
		(viewer.actors[id] as SoldierActor).external_fire = false
	var a: SoldierActor = viewer.actors.get(pilot.soldier_id)
	if a != null:
		a.drive_speed = -1.0
		a.drive_move = Vector3.ZERO
		a.held_clip = &""
		if a.model != null:
			a.model.visible = true
	if menu != null:
		menu.queue_free()
		menu = null
	hud.queue_free()
	_root.queue_free()
	viewer.cam.camera.current = true
	viewer.cam.snap()
	queue_free()   # _exit_tree detaches MatchPilot and frees the mouse


## His pace is the sim's own (MatchEngine._step_rate: one walk pace, fatigue and the weather) so he is no faster than
## the soldiers he plays with; his Speed sets his sprint (MatchEngine._sprint_mult), his Agility his acceleration.
func _pace(sprinting: bool) -> float:
	var c := pilot.combatant()
	if c == null:
		return 0.0
	var pace := viewer.engine._step_rate(c) / MatchEngine.TICK_SECONDS
	return pace * viewer.engine._sprint_mult(c) if sprinting else pace


## Called by the viewer every frame, after the engine has stepped and before the actors animate.
func frame(delta: float) -> void:
	_clock += delta
	_card_mouse()
	if viewer.intro != null:   # the broadcast intro has the camera and the screen; he takes over at its end
		hud.visible = false
		if body.actor != null and body.actor.model != null:
			body.actor.model.visible = true
		return
	var c := pilot.combatant()
	hitboxes.sync()
	bullets.tier = LiveFireBudget.tier(viewer.low_quality)
	for id: int in viewer.actors:
		(viewer.actors[id] as SoldierActor).external_fire = true   # every round is drawn by the bullet pool
	fire.update(delta, _fighting())
	if _fighting():
		bullets.step(delta)
	else:
		bullets.clear()
	if c != null:
		weapon.team = c.team
	var alive := c != null and c.alive
	if c != null and Vector2(body.position.x, body.position.z).distance_to(c.pos) > TELEPORT_M:
		body.spawn(Vector3(c.pos.x, 0.0, c.pos.y), body.yaw)
	body.controls_enabled = alive and menu == null
	body.fatigue = c.fatigue if c != null else 0.0
	body.actor = viewer.actors.get(pilot.soldier_id)
	body.step(delta, _fighting())
	pilot.pos = Vector2(body.position.x, body.position.z)
	pilot.facing = Vector2(-sin(body.rotation.y), -cos(body.rotation.y))
	pilot.sprinting = body.sprinting
	pilot.reloading = weapon.reloading
	pilot.mag = weapon.ammo
	pilot.kneeling = body.kneeling
	var right := Vector3(cos(body.rotation.y), 0.0, -sin(body.rotation.y))
	pilot.strafing = absf(body.velocity.dot(right)) > STRAFE_SPEED
	_drive_actor(c)
	if c != null and not c.alive and not spectate.dead:
		spectate.begin(_clock)
		if body.actor != null and body.actor.model != null:
			body.actor.model.visible = true
	elif alive and spectate.dead:
		spectate.end()
		body.face(atan2(-c.facing.x, -c.facing.y))
		body.pitch = -0.08
	if spectate.dead:
		spectate.update(_clock, delta)
	else:
		body.place_camera()


## An intermission or final card needs the cursor (its Continue button): freed at the card, taken back when play resumes.
func _card_mouse() -> void:
	if menu != null:
		return
	if viewer._hold and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_freed_at_card = true
	elif not viewer._hold and _freed_at_card:
		_freed_at_card = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The viewer's card gate at a game break (MatchViewer3D._gate): his side's celebration plays out first (CELEBRATE_S),
## then the card opens, its Continue armed only once the fire / accept he may still be holding is let go
## (BroadcastCard.arm_s). Play waits for him to press it.
func gate_card(open_cb: Callable) -> bool:
	if viewer.engine.finished:
		return false
	viewer.hud.card.arm_s = CARD_ARM_S
	get_tree().create_timer(MatchViewer3D.CELEBRATE_S).timeout.connect(open_cb)   # the HUD's: opens even if he hands over
	return true


## A new game or round (the viewer, at game_start / round_start, after snapping everyone to the spawns): he is at his
## spawn facing the field, standing, his rifle fresh: a reload from the last game is not carried into this one.
func new_round() -> void:
	var c := pilot.combatant()
	if c == null:
		return
	body.reset_round(Vector3(c.pos.x, 0.0, c.pos.y), atan2(signf(c.pos.x), 0.0))   # down the field, at the other end
	_prev_hp = c.hp


## Pad aim assist (PilotInput slows the stick here): a living enemy within about a body's width of the crosshair.
func on_target() -> bool:
	var c := pilot.combatant()
	if c == null or not camera.is_inside_tree():
		return false
	var eye := camera.global_position
	var fwd := -camera.global_transform.basis.z
	for id: int in hitboxes.ids():
		var o: MatchEngine.Combatant = viewer._by_id.get(id)
		if o == null or not o.alive or o.team == c.team:
			continue
		var to: Vector3 = hitboxes.aim_point(id) - eye
		var d := to.length()
		if d > 0.5 and d < AIM_ASSIST_M and fwd.angle_to(to) < atan2(AIM_ASSIST_HALF_W, d):
			return true
	return false


## His actor follows the body exactly, with the snapshot the viewer would give him (so hit flinches, reloads, the death and
## the respawn pop all play), aiming where the camera looks. Health and life are the engine's.
func _drive_actor(c: MatchEngine.Combatant) -> void:
	if body.actor == null or c == null:
		return
	var hit := c.hp < _prev_hp - 0.01
	_prev_hp = c.hp
	var extra := {"id": c.soldier.id, "team": c.team, "hp": c.hp, "max_hp": 100.0, "alive": c.alive,
		"hit_recently": hit and c.alive, "ground": viewer._ground_kind(c), "ground_depth": viewer.engine.weather.depth_at(c.pos),
		"limp": c.limp < 1.0}
	if not c.alive:
		extra["pos"] = c.pos
		extra["prev_pos"] = c.pos
		extra["aim_pos"] = Vector2.INF
	body.drive_actor(extra)


## The soldier the camera is on: him, or the teammate followed while he is down (the viewer hides that one's nameplate).
func camera_subject() -> int:
	return spectate.subject if spectate.spectating() else pilot.soldier_id


## A kill event from the engine (called by the viewer as it reads them): remembers who put him down.
func on_kill(e: Dictionary) -> void:
	if int(e["victim"]) == pilot.soldier_id:
		spectate.killer_id = int(e["killer"])
		spectate.headshot = bool(e.get("headshot", false))


## A shot event from the engine: a burst at him shows where it came from.
func on_shot(e: Dictionary) -> void:
	if not pilot.is_live() and int(e.get("target", -1)) == pilot.soldier_id and hud != null:
		hud.incoming(e["from"], int(e.get("hits", 0)) > 0)


## A camera spot `want` looking at `pivot`, pulled in front of any wall between them (PilotSpectate).
func clear_view(pivot: Vector3, want: Vector3) -> Vector3:
	return body.clear_view(pivot, want)


## He pulled the trigger: the engine's bookkeeping for the shot now, his muzzle flash (the round is its own tracer).
func _on_shot_fired(_hit: Dictionary) -> void:
	pilot.fired(_probe, _probe_dist, weapon.follow_up)
	var a := body.actor
	if a != null and a.model != null:
		var m: Node3D = a.model.get_muzzle() if a.model.has_method(&"get_muzzle") else null
		if a.fx != null and m != null:
			a.fx.fire(m)
		a.model.kick()


## FpsWeapon's spread_mult_hook before each of his shots: remembers who is in his crosshair, and the engine's dice for
## that shot become his cone (1 / MatchPilot.hit_mult).
func _shot_spread(dist: float, target: Node) -> float:
	_probe = viewer._by_id.get((target as PilotHitboxes.Hitbox).soldier_id) if target is PilotHitboxes.Hitbox else null
	_probe_dist = dist
	return FpsAbilityFx.spread_mult(pilot.hit_mult(_probe, dist, weapon.is_fresh(), weapon.follow_up))


## A bullet of his (from `from`) hit soldier `id`'s `region` (on `bone`). Lands in the engine now (a leg wound slows him);
## the hit bone flinches, a big hit plays the hit clip, and a kill is shown at once, where the person saw him fall.
func _hit(id: int, amount: float, head: bool, region := &"", from := Vector3.INF, bone := "") -> void:
	var c: MatchEngine.Combatant = viewer._by_id.get(id)
	if c == null or not c.alive:
		return
	var a: SoldierActor = viewer.actors.get(id)
	var dmg := amount * MatchEngine.BULLET_DAMAGE_SCALE
	if not pilot.land(c, dmg, head):
		return
	var dir := Vector3.ZERO
	if a != null and from != Vector3.INF:
		dir = a.position + Vector3(0, 1.2, 0) - from
	if c.alive:
		fire.press(id, Shooter.hit_amount(dmg))
		CombatReactions.wound(c, region)
		if a != null:
			if head:
				a.notify_headshot(dir)
			else:
				a.notify_hit(region, dir, CombatReactions.big_hit(region, dmg), bone)
	hud.hit_marker(head, not c.alive)
	if c.alive or a == null:
		return
	c.pos = Vector2(a.position.x, a.position.z)
	c.prev_pos = c.pos
	viewer._consume_events()
	if from != Vector3.INF:
		a.notify_kill(Vector2(from.x, from.z), head, region)
	a.push_snapshot({"id": id, "team": c.team, "pos": c.pos, "prev_pos": c.pos, "hp": 0.0, "alive": false})

