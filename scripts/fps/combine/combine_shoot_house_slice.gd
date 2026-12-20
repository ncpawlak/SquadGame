class_name CombineShootHouseSlice
extends Node3D
## Combine 2.0 station 5, the Shoot House, played end to end in the 3D Combine Center as the player's own soldier, over
## the shoulder (PilotBody). Built on the Range slice's flow (approach card, sealed doors, the coach's briefing, arms
## rack, x/3 checklist, scout card, Esc pause / Abort rep, jumbotron).
## Run: godot --path . res://scenes/fps/combine/combine_shoot_house_slice.tscn
##   At the Shoot House entry the approach card offers E Enter (a scored try) or P Practice. The doors seal, the
##   coach briefs you; E at the arms rack picks up a rifle. On the glowing mark press E: the try is spent and room 1
##   goes live. Five plywood rooms in a ring around the scout catwalk, each door opening as its room clears:
##     R1-R2 AWARENESS   pop-ups in corners, behind furniture and one behind you: time, accuracy, time-to-spot.
##     R3    TEAMWORK    one of four wall signs lights; shoot only the targets carrying that colour (it switches late).
##     R4    COMPOSURE   strobes, an alarm and instructors firing sim rounds while you clear six more.
##     R5    shoot / no-shoot: edge-on targets turn showing a gun, a phone or empty hands. Only the armed ones.
##   The scout card follows (Again / Practice / Concourse). R5 opens next to the exit: E at the return rack and the
##   doors open. Esc pauses: Abort rep is free before room 1 goes live and costs the try after.
##   WASD move  Shift sprint  mouse look  RMB aim  LMB fire  Q shoulder  E interact  Tab track  Esc pause

signal rep_finished(reps: Array)

enum Mode { ROAM, RACK, REP, CARD, BEAT }

const STATION := &"shoot_house"
const RACK_REACH := 3.2
const MARK_REACH := 1.2
const APPROACH_REACH := 3.0
const BEAT_SECS := 0.8
const RACK_CLIP := CombineRangeSlice.RACK_CLIP
const RACK_CLIP_LEN := CombineRangeSlice.RACK_CLIP_LEN
const RACK_RATE := CombineRangeSlice.RACK_RATE
const RACK_SECS := CombineRangeSlice.RACK_SECS
const RACK_SWAP := CombineRangeSlice.RACK_SWAP
const RACK_SWAP_SLACK := CombineRangeSlice.RACK_SWAP_SLACK
const RACK_STAND := CombineRangeSlice.RACK_STAND
const RACK_STEP := CombineRangeSlice.RACK_STEP
const GOOD_REP := 60.0
const BOARD_PROGRESS := 5.0 / 6.0
const BRIEFING := "Rifle from the rack, then the glowing mark and press E. Five rooms: clear each one and the next " + \
	"door opens. Room 3, shoot only the lit colour. Room 4 gets loud. Room 5, only the armed ones. Rack the rifle at the exit."
const STEPS := [
	{"id": &"enter", "text": "Enter the shoot house"},
	{"id": &"rifle", "text": "Pick up a rifle from the rack"},
	{"id": &"room_1", "text": "Room 1 · Awareness"},
	{"id": &"room_2", "text": "Room 2 · Awareness"},
	{"id": &"room_3", "text": "Room 3 · Teamwork"},
	{"id": &"room_4", "text": "Room 4 · Composure"},
	{"id": &"room_5", "text": "Room 5 · Shoot / no-shoot"},
	{"id": &"return", "text": "Return rifle at the exit rack"},
]
const ROOM_TITLES: Array[String] = ["ROOM 1  ·  CLEAR THE ROOM", "ROOM 2  ·  CLEAR THE ROOM", "ROOM 3  ·  LIT COLOUR ONLY",
	"ROOM 4  ·  HOLD IT TOGETHER", "ROOM 5  ·  SHOOT / NO-SHOOT"]
## R4: each sim round knocks him about (PilotBody.apply_damage, health restored), shakes the camera and flashes red.
const SIM_DAMAGE := 6.0
const SHAKE_SECS := 0.3
const SHAKE_AMP := 0.06
const FLASH_SECS := 0.07
const STROBE_HZ := 5.0
const STROBE_ALPHA := 0.22
## R4 pressure (0..1, ramps in over PRESSURE_RAMP while the room is live): steady suppression on his rifle, a spread and
## sway multiplier, all scaled by FpsRatings.flinch_scale (1.5x at composure 0, 0.4x at 99), so the crosshair opens and
## wanders far more for a nervy recruit. Near-miss bursts add BURST_SUPPRESS per round on top.
const PRESSURE_RAMP := 1.2
const PRESSURE_SUPPRESS := 1.0
const PRESSURE_SPREAD := 1.2
const PRESSURE_SWAY := 2.5
const BURST_SUPPRESS := 0.35
const RADIO_SECS := 4.0

@export var spawn_npcs := true
@export var seed_value := 2026
@export var manual := false

var soldier: Soldier
var facility: CombineFacility
var body: PilotBody
var day: CombineDay
var router: Callable   # the career Combine Center: router.call(id, practice) runs a station this scene doesn't
var rep: CombineShootHouseRep
var card: ScoutCard
var props: CombineShootHouseProps
var mode := Mode.ROAM
var last_reps: Array[Dictionary] = []
var reps_done := 0
var hud: CombineFacilityHud
var house_hud: CombineShootHouseHud
var objectives: CombineObjectives
var paused := false
var visit_try := 0
## Sim rounds fired at him in the current rep (R4).
var rounds_taken := 0
## R4 pressure, 0..1 (see PRESSURE_RAMP).
var pressure := 0.0
var _beat_t := 0.0
var _hud_sig := ""
var _rack_t := 0.0
var _rack_arming := false
var _rack_swapped := false
var _rack_to := Vector3.ZERO
var _shake_t := 0.0
var _strobe_phase := 0.0
var _flash_t: Array[float] = [0.0, 0.0]
var _radio := ""
var _radio_t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_process(not manual)
	_rng.seed = seed_value
	CombineObjectives.register_steps(STATION, STEPS)
	if soldier == null:
		soldier = CombineRangeSlice.default_soldier()
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(false, false, spawn_npcs)
	add_child(facility)
	if day == null:
		day = CombineDay.make(Combine.make(&"marksman", soldier.age), seed_value, _player_name(), 12)
	objectives = CombineObjectives.new(day)
	objectives.track(STATION)
	props = CombineShootHouseProps.new()
	props.animate = not manual
	add_child(props)
	props.build(facility)
	for r in props.targets.size():
		for s in props.targets[r].size():
			(props.targets[r][s] as FpsDrillTarget).hit.connect(_on_target_hit.bind(r, s))
	_build_body()
	hud = CombineFacilityHud.new()
	hud.crosshair.body = body
	add_child(hud)
	house_hud = CombineShootHouseHud.new()
	hud.add_child(house_hud)
	hud.move_child(house_hud, 0)
	hud.resume_pressed.connect(set_paused.bind(false))
	hud.abort_pressed.connect(abort_rep)
	var j := facility.attach_jumbotron()
	if j != null:
		j.board.set_rows(day.leaderboard(BOARD_PROGRESS), false)
	go_concourse()


func _player_name() -> String:
	return "%s. %s" % [soldier.first_name.left(1), soldier.last_name] if soldier != null else "You"


func _process(delta: float) -> void:
	tick(delta)


## One frame of the slice (tests call it directly; the body steps itself when self_driven).
func tick(delta: float) -> void:
	if paused:
		_update_hud(0.0)
		return
	if body != null and not body.self_driven:
		body.step(delta)
		body.drive_actor()
		body.place_camera()
	match mode:
		Mode.ROAM:
			_roam()
		Mode.RACK:
			_rack(delta)
		Mode.REP:
			_watch_rooms()
			if rep != null:
				_handle(rep.advance(delta))
		Mode.BEAT:
			_beat_t += delta
			if _beat_t >= BEAT_SECS:
				body.lock_movement = false
				mode = Mode.ROAM
				hud.show_briefing("Coach" + ("  ·  practice" if objectives.practice else ""), BRIEFING)
	if hud.briefing.visible and mode == Mode.ROAM and Vector2(body.velocity.x, body.velocity.z).length() > 0.6:
		hud.briefing.visible = false
	_effects(delta)
	_update_hud(delta)


# --- Player ------------------------------------------------------------------------------------------------

func _build_body() -> void:
	body = PilotBody.new()
	body.name = "Player"
	body.self_driven = not manual
	body.capture_mouse = not manual and not DisplayServer.get_name().begins_with("headless")
	set_composure(int(soldier.effective_stats().get(Stats.COMPOSURE, 50)) if soldier != null else 50)
	add_child(body)
	CombineKit.dress(body, soldier)
	CombineKit.arm(body)
	body.use_live_rounds()   # his rounds fly to the targets (shot_fired reports each where it lands)
	body.fire_gate = func() -> bool: return rep != null and rep.is_live()
	body.set_armed(false)
	body.interact_pressed.connect(_on_interact)
	body.shot_fired.connect(func(_hit: Dictionary) -> void:
		if rep != null and rep.is_live():
			rep.shot())
	if facility != null and facility.npc_crowd() != null:
		facility.npc_crowd().player = body


## Standard (50) ratings except his own COMPOSURE: the house measures his shooting, but how hard R4 rattles him is his.
func set_composure(value: int) -> void:
	body.setup_stats(FpsDrill.standard_stats({Stats.COMPOSURE: value}))


func pos2() -> Vector2:
	var p := body.global_position if body.is_inside_tree() else body.position
	return Vector2(p.x, p.z)


func anchor2(anchor_name: String, id := STATION) -> Vector2:
	var m := facility.anchor(id, anchor_name)
	return Vector2(m.global_position.x, m.global_position.z) if m != null else Vector2.ZERO


func go_concourse() -> void:
	var at := anchor2("player_spawn", &"concourse")
	var to := anchor2("entry_gate") - at
	body.unpin()
	body.set_armed(false)
	body.spawn(Vector3(at.x, 0, at.y), atan2(-to.x, -to.y))
	mode = Mode.ROAM


func teleport(p: Vector2, yaw := NAN) -> void:
	body.spawn(Vector3(p.x, 0, p.y), body.yaw if is_nan(yaw) else yaw)


func in_concourse() -> bool:
	var p := pos2()
	var h := CombineStations.CONCOURSE_HALF
	return absf(p.x) < h - 0.3 and absf(p.y) < h - 0.3


## Inside the house (past the entry / exit wall).
func in_house() -> bool:
	var e := anchor2("entry_gate")
	return (pos2() - e).dot(CombineStations.inward(e)) < 0.0


func near_arms_rack() -> bool:
	return in_house() and pos2().distance_to(anchor2("arms_rack")) < RACK_REACH


func near_return_rack() -> bool:
	return in_house() and pos2().distance_to(anchor2("return_rack")) < RACK_REACH


func at_mark() -> bool:
	return pos2().distance_to(anchor2("start_mark")) < MARK_REACH


## The room he is standing in (0..4, -1 in a doorway or outside).
func current_room() -> int:
	return CombineShootHouseProps.room_at(pos2())


func _roam() -> void:
	if objectives.active == &"":
		CombineRangeSlice.hold_at_gates(self)
	if body.armed and in_concourse():
		body.set_armed(false)
		toast("Rifle checked back in - shoot house rifles stay in the house.")


# --- Racks (they run along z against the side walls) ------------------------------------------------------

func start_rack(arming: bool) -> void:
	mode = Mode.RACK
	_rack_t = 0.0
	_rack_arming = arming
	_rack_swapped = false
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	var rack := anchor2("arms_rack" if arming else "return_rack")
	var stand := rack_stand_point(rack, pos2())
	_rack_to = Vector3(stand.x, body.global_position.y, stand.y)
	var d := rack - stand
	body.play_override(RACK_CLIP, false, RACK_RATE if arming else -RACK_RATE)
	body.at_override_time(RACK_SWAP * RACK_CLIP_LEN, _swap_rack_rifle)
	body.move_to(_rack_to, atan2(-d.x, 0.0), RACK_STEP)
	toast("Rifle issued: standard 50 loadout, full-auto, 30-round mag (R reloads)." if arming else "Rifle returned. Exit's opening.")


## Where he stands to reach a low rack running along z at `rack`: square on to its face on his side.
static func rack_stand_point(rack: Vector2, from: Vector2) -> Vector2:
	var side := 1.0 if from.x >= rack.x else -1.0
	return Vector2(rack.x + side * RACK_STAND, rack.y + clampf(from.y - rack.y, -0.6, 0.6))


func _rack(delta: float) -> void:
	_rack_t += delta
	if not _rack_swapped and _rack_t >= RACK_SECS * RACK_SWAP + RACK_SWAP_SLACK:
		_swap_rack_rifle()
	if _rack_t >= RACK_SECS:
		finish_rack()


func _swap_rack_rifle() -> void:
	if _rack_swapped:
		return
	_rack_swapped = true
	body.set_armed(_rack_arming)
	var list: Array = props.rack_rifles[0 if _rack_arming else 1]
	var shown := list.filter(func(r: Node3D) -> bool: return r.visible)
	if _rack_arming and shown.is_empty():
		for r: Node3D in list:
			r.visible = true
		shown = list.duplicate()
	if _rack_arming:
		shown.reduce(func(a: Node3D, b: Node3D) -> Node3D:
			return a if a.global_position.distance_to(_rack_to) <= b.global_position.distance_to(_rack_to) else b).visible = false
	else:
		for r: Node3D in list:
			if not r.visible:
				r.visible = true
				break


func finish_rack() -> void:
	if not _rack_swapped:
		_swap_rack_rifle()
	body.global_position = _rack_to
	body.end_override()
	body.lock_movement = false
	mode = Mode.ROAM
	if objectives.active == STATION:
		if _rack_arming:
			objectives.tick(&"rifle")
		else:
			objectives.tick(&"return")
			finish_station()


# --- Input -------------------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if InputMap.has_action(&"combine_practice") and event.is_action_pressed(&"combine_practice") \
			and not paused and approach_station() != &"":
		hud.briefing.visible = false
		approach_enter(true)   # P (pad Y): practice. E is always the scored try.
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or event.echo:
		return
	var key := (event as InputEventKey).physical_keycode
	if not event.pressed:
		return
	var used := false
	match key:
		KEY_ESCAPE:
			used = objectives.active != &""
			if used:
				set_paused(not paused)
		KEY_TAB:
			used = objectives.active == &"" and not paused
			if used:
				objectives.cycle()
	if used:
		get_viewport().set_input_as_handled()


func _on_interact() -> void:
	if paused:
		return
	if hud.briefing.visible:
		hud.briefing.visible = false
	elif approach_station() != &"":
		approach_enter(bool(objectives.approach(approach_station())["practice_only"]))
	else:
		interact()


## E inside the house: the arms rack (unarmed), the return rack (armed, rooms done) or the mark (armed).
func interact() -> bool:
	if mode != Mode.ROAM:
		return false
	if not body.armed and near_arms_rack():
		start_rack(true)
	elif body.armed and near_return_rack():
		if objectives.active == STATION and not objectives.is_done(&"room_5"):
			toast("Coach: Clear the house before you rack that rifle.")
			return true
		start_rack(false)
	elif at_mark() and body.armed:
		start_rep(day.tries_left(STATION) <= 0 or objectives.practice)
	else:
		return false
	return true


# --- Station entry / exit ----------------------------------------------------------------------------------

func approach_station() -> StringName:
	if mode != Mode.ROAM or objectives.active != &"" or not in_concourse():
		return &""
	for r in CombineObjectives.ROWS:
		if facility.anchor(r["id"], "entry_gate") != null and pos2().distance_to(anchor2("entry_gate", r["id"])) < APPROACH_REACH:
			return r["id"]
	return &""


func approach_enter(practice: bool) -> bool:
	var id := approach_station()
	if id == &"":
		return false
	if id != STATION:
		if router.is_valid():
			return router.call(id, practice)
		toast("%s opens in a later build." % CombineObjectives.row_def(id)["name"])
		return false
	enter_station(practice or day.tries_left(STATION) <= 0)
	return true


## Into the house: the doors seal behind him after a short beat and the coach briefs him. The try is spent at room 1.
func enter_station(practice: bool, step_in := true) -> void:
	objectives.begin(STATION, practice)
	objectives.tick(&"enter")
	objectives.track(STATION)
	visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	if step_in:
		var e := anchor2("entry_gate")
		var into := -CombineStations.inward(e)
		teleport(e + into * 2.2, atan2(-into.x, -into.y))
	props.reset()
	facility.set_door(STATION, true, not manual)
	body.velocity = Vector3.ZERO
	if objectives.completed(STATION):
		redo_at_mark()
		return
	body.lock_movement = true
	_beat_t = 0.0
	mode = Mode.BEAT


## Back in for another go after a scored try: rifle in hand on the room 1 mark, ready for E (not back to the rack).
func redo_at_mark() -> void:
	_rack_arming = true
	_rack_swapped = false
	var rack := anchor2("arms_rack")
	_rack_to = Vector3(rack.x, 0, rack.y)
	_swap_rack_rifle()
	objectives.tick(&"rifle")
	teleport(anchor2("start_mark"), PI)
	body.lock_movement = false
	mode = Mode.ROAM


func finish_station() -> void:
	facility.set_door(STATION, false, not manual)
	objectives.end()
	toast("Shoot house complete. Exit's open - back to the concourse.")


func set_paused(on: bool) -> void:
	paused = on
	var cost := "Practice: nothing is kept."
	if day.is_live(STATION):
		cost = "Room 1 went live: aborting costs try %d of %d." % [day.tries_used(STATION), Combine.TRIES]
	elif not objectives.practice:
		cost = "Free: no try is used until room 1 goes live."
	hud.show_pause(on, cost)
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on or mode == Mode.CARD else Input.MOUSE_MODE_CAPTURED


## Abort rep: free before room 1 goes live, the try is forfeited after. Back to the concourse, the rifle racked.
func abort_rep() -> void:
	var forfeited := day.is_live(STATION)
	if forfeited:
		day.forfeit_rep(STATION)
	set_paused(false)
	_close_card()
	rep = null
	props.reset()
	props.reset_racks()
	_reset_effects()
	banner("", Color.WHITE)
	if mode == Mode.RACK:
		body.end_override()
	body.lock_movement = false
	if body.weapon != null:
		body.weapon.set_trigger(false)
	hud.briefing.visible = false
	facility.set_door(STATION, false, false)
	objectives.end()
	go_concourse()
	body.controls_enabled = true
	toast("Rep aborted - try %d forfeited." % day.tries_used(STATION) if forfeited else "Rep aborted - no try used.")


# --- The rep -----------------------------------------------------------------------------------------------

## Starts a rep on the mark in room 1 (practice: scored, but uses no try). He keeps moving through the rooms.
func start_rep(practice := false) -> void:
	if not practice and day.tries_left(STATION) <= 0:
		practice = true
	_close_card()
	if objectives.active != STATION:
		objectives.begin(STATION, practice)
	objectives.practice = practice
	objectives.untick_from(&"room_1")
	objectives.tick(&"rifle")
	if not practice:
		visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	hud.briefing.visible = false
	props.reset()
	_reset_effects()
	if not body.armed:
		body.set_armed(true)
	body.weapon.refill()   # every rep starts on a full 30-round mag; R reloads him in the rooms
	body.unpin()
	var m := anchor2("start_mark")
	teleport(m, PI)
	body.pitch = -0.02
	body.controls_enabled = true
	body.lock_movement = false
	rounds_taken = 0
	rep = CombineShootHouseRep.new(seed_value + reps_done * 101, practice)
	mode = Mode.REP
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_handle(rep.start())


## He walked into the next room: it goes live.
func _watch_rooms() -> void:
	if rep != null and rep.next_room() >= 0 and current_room() == rep.next_room():
		_handle(rep.enter_room(rep.next_room()))


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"room_start":
				var i := int(e["room"])
				if i == 0 and not rep.practice:
					day.begin_rep(STATION)   # the try is spent when room 1 goes live, not at the door
				banner(ROOM_TITLES[i], CombineHudKit.AMBER)
			"radio":
				_radio = String(e["text"])
				_radio_t = 0.0
			"light":
				props.light_sign(e["colour"])
				if e["colour"] != &"" and e.get("switch", false):
					house_hud.pop_text("SWITCH  ·  %s" % String(e["colour"]).to_upper(), props.COLOURS[e["colour"]], 1.2)
			"pop":
				props.pop(int(e["room"]), int(e["slot"]), rep.now, e["colour"], e["kind"], e["edge"])
			"turn":
				props.turn(int(e["room"]), int(e["slot"]))
			"drop":
				props.drop(int(e["room"]), int(e["slot"]))
			"fire":
				instructor_fire(int(e["instructor"]))
			"burst":
				near_miss(int(e["rounds"]))
			"room_clear":
				_room_clear(int(e["room"]))
			"done":
				_finish_rep()


func _room_clear(i: int) -> void:
	objectives.tick(StringName("room_%d" % (i + 1)))
	props.light_sign(&"")
	_radio = ""
	if i < CombineShootHouseRep.ROOMS - 1:
		props.set_room_door(i, true, not manual)
		banner("ROOM %d CLEAR  ·  MOVE UP" % (i + 1), Color(0.35, 0.95, 0.45))
	var r := rep.room_raw(i)
	match i:
		2:
			toast("Room 3: %d right, %d wrong colour." % [int(r["hits"]), int(rep.results[2]["wrong"])])
		4:
			toast("Room 5: %d / %d armed down, %d no-shoot." % [int(r["hits"]), int(r["targets"]), int(r["no_shoot_hits"])])
		_:
			toast("Room %d: %d / %d in %.1f s." % [i + 1, int(r["hits"]), int(r["targets"]), float(r["secs"])])


func _on_target_hit(_headshot: bool, room: int, slot: int) -> void:
	if rep == null or not rep.is_live() or rep.room != room:
		return
	for e in rep.hit(slot):
		match e["type"]:
			"good":
				house_hud.pop_text("HIT", CombineShootHouseHud.GREEN, 0.5)
			"wrong":
				house_hud.pop_text("WRONG COLOUR", CombineShootHouseHud.RED)
			"no_shoot":
				house_hud.pop_text("NO-SHOOT  +%.0f s" % CombineShootHouseRep.NO_SHOOT_SECS, CombineShootHouseHud.RED)


## An R4 instructor fires a sim round at him: muzzle flash, a flinch (apply_damage; health is kept), shake, red flash.
func instructor_fire(i: int) -> void:
	rounds_taken += 1
	props.set_flash(i, true)
	_flash_t[i] = FLASH_SECS
	body.apply_damage(SIM_DAMAGE, props.instructor_pos(i))
	body.health = body.max_health
	house_hud.hit_flash()
	_shake_t = SHAKE_SECS


## R4 near-miss burst: `rounds` crack past him (no hit): suppression on the rifle and a shorter shake.
func near_miss(rounds: int) -> void:
	body.weapon.suppress(BURST_SUPPRESS * rounds)
	_shake_t = maxf(_shake_t, SHAKE_SECS * 0.6)
	house_hud.pop_text("INCOMING", CombineShootHouseHud.RED, 0.4)


## FpsWeapon.spread_mult_hook: R4 pressure opens his cone (and so the crosshair), less for high composure.
func _pressure_spread(_distance: float, _target: Node) -> float:
	return 1.0 + PRESSURE_SPREAD * pressure * FpsRatings.flinch_scale(body.weapon.stats)


func _apply_pressure(delta: float, live: bool) -> void:
	pressure = move_toward(pressure, 1.0 if live else 0.0, delta / PRESSURE_RAMP)
	var w := body.weapon
	if w == null:
		return
	if not w.spread_mult_hook.is_valid():
		w.spread_mult_hook = _pressure_spread
	if pressure > 0.0:
		w.suppress(PRESSURE_SUPPRESS * pressure * delta)
	w.sway_mult = 1.0 + PRESSURE_SWAY * pressure * FpsRatings.flinch_scale(w.stats)


func _effects(delta: float) -> void:
	for i in _flash_t.size():
		if _flash_t[i] > 0.0:
			_flash_t[i] -= delta
			if _flash_t[i] <= 0.0:
				props.set_flash(i, false)
	var strobing := mode == Mode.REP and rep != null and rep.is_live() and rep.room == 3
	if strobing:
		_strobe_phase = fmod(_strobe_phase + delta * STROBE_HZ, 1.0)
	props.set_strobe(strobing, _strobe_phase)
	_apply_pressure(delta, strobing)
	house_hud.set_strobe(STROBE_ALPHA if strobing and props.strobe_on() else 0.0)
	if body.camera != null:
		if _shake_t > 0.0:
			_shake_t = maxf(_shake_t - delta, 0.0)
			var amp := SHAKE_AMP * _shake_t / SHAKE_SECS
			body.camera.h_offset = _rng.randf_range(-amp, amp)
			body.camera.v_offset = _rng.randf_range(-amp, amp)
		else:
			body.camera.h_offset = 0.0
			body.camera.v_offset = 0.0
	_radio_t += delta


func _reset_effects() -> void:
	_shake_t = 0.0
	pressure = 0.0
	if body != null and body.weapon != null:
		body.weapon.sway_mult = 1.0
		body.weapon.suppression = 0.0
	_flash_t = [0.0, 0.0]
	_radio = ""
	props.set_strobe(false, 0.0)
	for i in 2:
		props.set_flash(i, false)
	if house_hud != null:
		house_hud.hide_room()


func _finish_rep() -> void:
	banner("", Color.WHITE)
	_reset_effects()
	reps_done += 1
	var practice := rep.practice
	last_reps = day.record_rep(STATION, rep.raws(), practice)
	var mean := 0.0
	for r in last_reps:
		mean += float(r["score"])
	mean /= float(maxi(last_reps.size(), 1))
	facility.notify_npcs(&"player_good_rep" if mean >= GOOD_REP else &"player_bad_rep")
	if facility.jumbotron() != null:
		facility.jumbotron().board.set_rows(day.leaderboard(BOARD_PROGRESS))
	body.weapon.set_trigger(false)
	body.controls_enabled = false
	show_card(last_reps)
	rep_finished.emit(last_reps)


# --- Scout card --------------------------------------------------------------------------------------------

func show_card(reps: Array) -> void:
	_close_card()
	card = ScoutCard.new()
	card.name = "ScoutCard"
	card.scout_name = "Scout Okafor"
	card.show_practice = true
	hud.add_child(card)
	card.show_reps(reps)
	card.again_pressed.connect(func() -> void: start_rep(false))
	card.practice_pressed.connect(func() -> void: start_rep(true))
	card.concourse_pressed.connect(leave_house)
	mode = Mode.CARD
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_card() -> void:
	if card != null:
		card.queue_free()
		card = null


## "Back to concourse": the card closes in room 5, next to the return rack by the exit.
func leave_house() -> void:
	_close_card()
	rep = null
	body.unpin()
	body.controls_enabled = true
	mode = Mode.ROAM
	toast("Return your rifle at the exit rack.")
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- HUD ---------------------------------------------------------------------------------------------------

func banner(text: String, color: Color) -> void:
	if hud != null:
		hud.banner(text, color)


func toast(text: String, secs := 3.5) -> void:
	if hud != null:
		hud.toast(text, secs)


func prompt_text() -> String:
	if mode != Mode.ROAM or objectives.active == &"" and in_concourse():
		return ""
	if not body.armed and near_arms_rack():
		return "E  Pick up rifle"
	if body.armed and near_return_rack() and (objectives.active != STATION or objectives.is_done(&"room_5")):
		return "E  Return rifle"
	if at_mark():
		if not body.armed:
			return "Pick up a rifle at the arms rack first"
		var left := day.tries_left(STATION)
		if left <= 0 or objectives.practice:
			return "E  Practice rep (unscored)"
		return "E  Start rep %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES]
	return ""


## Objective markers: station numbers in the concourse; inside, the next step's spot (or the next room's door).
func marker_list() -> Array:
	var out: Array = []
	if objectives.active == &"":
		for r in CombineObjectives.ROWS:
			var m := facility.anchor(r["id"], "marker")
			if m != null:
				out.append({"id": r["id"], "pos": m.global_position, "badge": r["badge"],
					"state": objectives.marker_state(r["id"])})
		return out
	var spot: String = {&"rifle": "arms_rack", &"room_1": "start_mark", &"return": "return_rack"}.get(objectives.current_step(), "")
	if mode == Mode.REP and rep != null and rep.next_room() >= 0:
		spot = "room_%d" % (rep.next_room() + 1)
	elif mode != Mode.ROAM:
		spot = ""
	if spot != "":
		var a := anchor2(spot)
		out.append({"id": objectives.current_step(), "pos": Vector3(a.x, 1.7, a.y), "badge": "", "state": "tracked"})
	return out


## Best per room task from his scored tries ("best 81"), for the steps widget: R1-R2 and R5 share the rooms task.
func room_bests() -> Dictionary:
	var out := {}
	var step_of := {&"rooms": &"room_5", &"buddy": &"room_3", &"strobe": &"room_4"}
	for r in day.runs(STATION):
		if r["state"] != "done":
			continue
		for task in step_of:
			var s := float(r["scores"].get(task, -1.0))
			if s >= 0.0 and s > float(out.get(step_of[task], -1.0)):
				out[step_of[task]] = s
	for k in out:
		out[k] = "best %d" % roundi(out[k])
	return out


## The timer card and sub-line for the live room: [title, big, rows, retention (-1 none), sub-line].
func room_card() -> Array:
	var i := rep.room
	var r := rep.room_raw(i)
	var res: Dictionary = rep.results[i]
	var t := "%.1f s" % rep.now
	match i:
		2:
			var rd: Array = rep.r3_rounds
			var react := "-"
			if not rd.is_empty() and float(rd[-1]["reaction"]) >= 0.0:
				react = "%.2f s" % float(rd[-1]["reaction"])
			return ["ROOM 3  ·  COLOUR CALL", t, ["ROUND %d / %d" % [maxi(rep.round_index + 1, 1), CombineShootHouseRep.R3_ROUNDS],
				"RIGHT %d  ·  WRONG %d" % [int(res["hits"]), int(res["wrong"])], "LAST REACTION %s" % react], -1.0,
				"Shoot only the lit colour"]
		3:
			var base := rep.spot_and_accuracy([0, 1])
			var now := rep.spot_and_accuracy([3])
			var ret := float(CombineScoring.strobe(rep.raws()[&"strobe"])["score"])
			return ["⚠  ALARM  ·  STROBES", t, ["BASELINE  %.2f s  ·  %d%%" % [base.x, roundi(base.y * 100.0)],
				"LIVE  %.2f s  ·  %d%%" % [now.x, roundi(now.y * 100.0)], "RETENTION  %d%%" % roundi(ret * 100.0)], ret,
				"Targets %d / %d  ·  rounds taken %d" % [int(r["hits"]), int(r["targets"]), rounds_taken]]
		4:
			return ["ROOM 5  ·  SHOOT / NO-SHOOT", "%.1f s" % (rep.now + CombineShootHouseRep.NO_SHOOT_SECS * int(r["no_shoot_hits"])),
				["WAVE %d / %d" % [maxi(rep.round_index + 1, 1), CombineShootHouseRep.R5_WAVES],
				"ARMED DOWN %d" % int(r["hits"]), "NO-SHOOTS %d  (+%.0f s each)" % [int(r["no_shoot_hits"]),
				CombineShootHouseRep.NO_SHOOT_SECS]], -1.0, "Armed only"]
	var spots: Array = r["spot"]
	var mean := 0.0
	for s in spots:
		mean += float(s)
	return ["ROOM %d  ·  AWARENESS" % (i + 1), t, ["TARGETS %d / %d" % [int(r["hits"]), int(r["targets"])],
		"HITS %d  ·  SHOTS %d" % [int(r["hits"]), int(r["shots"])],
		"SPOT %s" % ("%.2f s avg" % (mean / spots.size()) if not spots.is_empty() else "-")], -1.0,
		"Targets %d / %d  ·  check behind you" % [int(r["hits"]), int(r["targets"])]]


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	hud.tick(delta)
	house_hud.tick(delta)
	hud.set_prompt(prompt_text())
	hud.crosshair.visible = body.armed and mode != Mode.CARD and not paused
	hud.string_label.text = ""
	if mode == Mode.REP and rep != null and rep.is_live():
		var c := room_card()
		house_hud.show_room(c[0], c[1], c[2], c[3])
		hud.string_label.text = ("PRACTICE  ·  " if rep.practice else "") + String(c[4])
		if rep.room == 2:
			var lit := props.lit
			house_hud.show_radio(CombineShootHouseRep.RADIO_R3, String(lit).to_upper() if lit != &"" else "STAND BY",
				props.COLOURS.get(lit, Color(0.3, 0.3, 0.32)))
		else:
			house_hud.show_radio(_radio if _radio_t < RADIO_SECS else "")
		house_hud.update_chevrons(body.camera, standing_points())
	elif mode == Mode.REP and rep != null:
		house_hud.timer_card.visible = false
		house_hud.show_radio("")
		house_hud.update_chevrons(null, [])
	var at := approach_station()
	hud.show_approach(objectives.approach(at) if at != &"" else {}, 0.0)
	hud.markers.set_markers(marker_list())
	var me := body.global_position if body.is_inside_tree() else body.position
	if body.camera != null and body.camera.is_inside_tree():
		hud.markers.update_view(body.camera, me)
	_update_checklist(me)


## Chest points of the live room's standing targets (for the edge chevrons).
func standing_points() -> Array:
	var out: Array = []
	if rep == null or rep.room < 0:
		return out
	for t in props.targets[rep.room]:
		var tg := t as FpsDrillTarget
		if tg.up:
			out.append((tg.global_position if tg.is_inside_tree() else tg.position) + Vector3(0, 0.9, 0))
	return out


func _update_checklist(me: Vector3) -> void:
	var sig := ""
	if objectives.active == &"":
		var m := facility.anchor(objectives.tracked_id(), "entry_gate")
		var dist := -1.0 if m == null else Vector2(me.x, me.z).distance_to(Vector2(m.global_position.x, m.global_position.z))
		sig = "day %s %s %d" % [objectives.rows(), objectives.footer(), roundi(dist)]
		if sig != _hud_sig:
			hud.checklist.show_day(objectives.rows(), objectives.footer(), dist)
	else:
		var sub := "Practice  ·  unscored" if objectives.practice else "Try %d of %d  ·  doors seal behind you" % [visit_try, Combine.TRIES]
		var bests := room_bests()
		sig = "steps %s %s %s" % [sub, objectives.step_rows(), bests]
		if sig != _hud_sig:
			hud.checklist.show_steps("SHOOT HOUSE", sub, objectives.step_rows(), bests)
	_hud_sig = sig
