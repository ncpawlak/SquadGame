class_name CombineGauntletSlice
extends Node3D
## Combine 2.0 station 3: the Gauntlet played end to end in the 3D Combine Center as the player's own soldier, over the
## shoulder (PilotBody), unarmed. One loop, three scored tasks: the 40 m dash (SPEED), the cone course (AGILITY: the
## 3-cone L then the slalom) and the sled push (STRENGTH), finishing through the exit gate. The worn dirt path on the
## turf traces the true route through every part.
## Run: godot --path . res://scenes/fps/combine/combine_gauntlet_slice.tscn
##   You start in the concourse. At the Gauntlet entry the approach card offers E Enter (a scored try) or Hold E
##   Practice. The doors seal behind you and the coach briefs you. Prospects run the course until you step onto the
##   glowing start mark. E there drops you into a three-point stance; on the coach's random GO (jumping early is a free
##   false start) alternate A / D (LT / RT) to stride: cadence and rhythm drive his pace up to his SPEED cap, the same
##   foot twice stumbles, and a quick first stride earns a launch bonus. The try is spent at GO. Then take the cone
##   start, round the cones on the path (the amber ring is the next one; a clipped cone tips over and costs +0.5 s),
##   then E at the sled's grips and tap Space in rhythm to drive it 20 m. The exit doors open: through the exit gate
##   ends the try and the scout card follows (Again / Practice / Concourse). Esc pauses: Abort rep is free before GO.
##   WASD move  Shift sprint  mouse look  E interact  A/D or LT/RT dash strides  Space sled  Tab track  Esc pause

signal rep_finished(reps: Array)

enum Mode { ROAM, REP, CARD, BEAT }

const STATION := &"gauntlet"
## On the start mark within this.
const MARK_REACH := 1.0
## Grab the sled within this of its grips.
const SLED_REACH := 1.6
const APPROACH_REACH := 3.0
const HOLD_SECS := 0.6
const BEAT_SECS := 0.8
const BRIEFING := "Stay on the dirt. Start mark, E for your stance, and wait for GO - then alternate A and D (or the " + \
	"triggers) to drive your feet: 40 yards flat out, then round every cone " + \
	"on the path - amber ring is the next one, and a cone down costs you. Sled's last: grab the grips and drive it " + \
	"twenty metres with Space. Out the exit gate stops the clock on the day."
const STANCE_CLIP := &"ready_stance_a"
const LAUNCH_CLIP := &"sprint_launch"
## Out of the stance: the launch clip at this rate for LAUNCH_SECS while he drives off the line.
const LAUNCH_RATE := 1.6
const LAUNCH_SECS := 0.4
const LAUNCH_SPEED := 4.5
## Cone-course pace as a share of his sprint (cuts cost a little top speed).
const CONE_PACE := 0.9
const SLED_IN := &"sled_in"
const SLED_IN_RATE := 3.0
const SLED_IN_SECS := 1.0
const SLED_DRIVE := &"sled_drive"
const SLED_OUT := &"sled_out"
const SLED_OUT_RATE := 1.3
const SLED_OUT_SECS := 2.0
## sled_drive's rate at sled speed 1 m/s (and its floor while stalled, holding the push).
const DRIVE_RATE_PER_MS := 0.9
const DRIVE_RATE_MIN := 0.15
const WINDED_CLIP := &"winded"
const GOOD_REP := 60.0
const BOARD_PROGRESS := 3.0 / 6.0
const CALL_SECS := 1.6
const PARS := {&"dash": CombineScoring.DASH_PAR, &"cones": CombineScoring.CONE_PAR, &"sled": FpsSledDrill.PAR_TIME}
const HELP := "WASD move (A/D turn while walking)   Shift sprint   Mouse look   E interact   Space drive the sled   Esc pause"
const DASH_HELP := "A / D  or  LT / RT  alternate strides   Mouse look locked in the lane   Esc pause"
## A/D while moving forward turns his heading (rad/s at full stick), so he steers without the mouse.
const KEY_TURN := 2.4
## In the stance the coach calls "Set" and GO comes after a random delay in this range (s).
const GO_DELAY_MIN := 1.0
const GO_DELAY_MAX := 2.5
const LANE_YAW := -PI * 0.5

@export var spawn_npcs := true
@export var seed_value := 2026
## Tests: nothing processes on its own; tick(dt) drives the slice and the body.
@export var manual := false

var soldier: Soldier
var facility: CombineFacility
var body: PilotBody
var day: CombineDay
var rep: CombineGauntletRep
var card: ScoutCard
var runners: CombineGauntletRunners
var mode := Mode.ROAM
var last_reps: Array[Dictionary] = []
var reps_done := 0
## His best times this visit per task (s), for the clock's "best".
var best_secs := {}

var hud: CombineFacilityHud
var drill_hud: CombineGauntletHud
var objectives: CombineObjectives
var paused := false
var visit_try := 0
## The amber ring on the ground at the next spot to reach (the cones start, the next cone, the sled, the exit).
var ring: MeshInstance3D
var _beat_t := 0.0
var _e_down := false
var _e_hold := 0.0
var _hud_sig := ""
var _launch_t := -1.0
## The interactive dash's stride model (from GO to the 40 m laser).
var stride: CombineDashStride
## Seconds to GO while he is set (-1 when no call is coming).
var go_in := -1.0
var _rng := RandomNumberGenerator.new()
## His script_input before the dash drove him down the lane (put back after).
var _saved_input := {}
var _driving := false
var _trig: Array[bool] = [false, false]
var _sled_t := -1.0
var _sled_out_t := -1.0
var _tap_pulse := 0.0
var _call := {}
var _call_t := 0.0


func _ready() -> void:
	set_process(not manual)
	_rng.seed = seed_value
	CombineObjectives.register_steps(STATION, [
		{"id": &"enter", "text": "Enter the Gauntlet"},
		{"id": &"dash", "text": "40 m dash"},
		{"id": &"cones", "text": "Cone course"},
		{"id": &"sled", "text": "Sled push"},
		{"id": &"exit", "text": "Finish through the exit gate"},
	])
	if soldier == null:
		soldier = CombineRangeSlice.default_soldier()
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(false, false, spawn_npcs)
	add_child(facility)
	day = CombineDay.make(Combine.make(&"marksman", soldier.age), seed_value, _player_name(), 12)
	objectives = CombineObjectives.new(day)
	objectives.track(STATION)
	_build_ring()
	if spawn_npcs:
		runners = CombineGauntletRunners.new()
		runners.manual = manual
		add_child(runners)
	_build_body()
	hud = CombineFacilityHud.new()
	add_child(hud)
	drill_hud = CombineGauntletHud.new()
	hud.add_child(drill_hud)
	hud.move_child(drill_hud, 0)
	drill_hud.show_state({})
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
	if _e_down:
		_e_hold += delta
		if _e_hold >= HOLD_SECS:
			_e_down = false
			approach_enter(true)
	steer_turn(delta)
	if body != null and not body.self_driven:
		body.step(delta)
		body.drive_actor()
		body.place_camera()
	match mode:
		Mode.ROAM:
			_roam()
		Mode.REP:
			_rep(delta)
		Mode.BEAT:
			_beat_t += delta
			if _beat_t >= BEAT_SECS:
				body.lock_movement = false
				mode = Mode.ROAM
				hud.show_briefing("Coach Hale" + ("  ·  practice" if objectives.practice else ""), BRIEFING)
	if hud.briefing.visible and mode != Mode.BEAT and Vector2(body.velocity.x, body.velocity.z).length() > 0.6:
		hud.briefing.visible = false
	if runners != null:
		runners.hold = at_mark() or (rep != null and (rep.is_live() or rep.phase == CombineGauntletRep.Phase.SET))
		if manual:
			runners.step(delta)
	_tap_pulse = maxf(0.0, _tap_pulse - delta * 5.0)
	_call_t -= delta
	_update_hud(delta)


# --- Player ------------------------------------------------------------------------------------------------

func _build_body() -> void:
	body = PilotBody.new()
	body.name = "Player"
	body.self_driven = not manual
	body.capture_mouse = not manual and not DisplayServer.get_name().begins_with("headless")
	body.setup_stats(FpsDrill.standard_stats())
	add_child(body)
	CombineKit.dress(body, soldier)
	body.set_armed(false)
	body.interact_pressed.connect(_on_interact)
	if facility != null and facility.npc_crowd() != null:
		facility.npc_crowd().player = body


func pos2() -> Vector2:
	var p := body.global_position if body.is_inside_tree() else body.position
	return Vector2(p.x, p.z)


func anchor2(anchor_name: String, id := STATION) -> Vector2:
	var m := facility.anchor(id, anchor_name)
	return Vector2(m.global_position.x, m.global_position.z) if m != null else Vector2.ZERO


## Back to the concourse spawn facing the Gauntlet's entry.
func go_concourse() -> void:
	var at := anchor2("player_spawn", &"concourse")
	var to := anchor2("entry_gate") - at
	body.unpin()
	body.end_override()
	body.set_armed(false)
	body.spawn(Vector3(at.x, 0, at.y), atan2(-to.x, -to.y))
	mode = Mode.ROAM


func teleport(p: Vector2, yaw := NAN) -> void:
	body.spawn(Vector3(p.x, 0, p.y), body.yaw if is_nan(yaw) else yaw)


func in_concourse() -> bool:
	var p := pos2()
	var h := CombineStations.CONCOURSE_HALF
	return absf(p.x) < h - 0.3 and absf(p.y) < h - 0.3


func at_mark() -> bool:
	return objectives.active == STATION and pos2().distance_to(anchor2("start_mark")) < MARK_REACH


func sled_node() -> Node3D:
	return facility.sled(STATION)


func grip2() -> Vector2:
	var g := CombineGauntletProps.grip_point(sled_node())
	return Vector2(g.x, g.z)


func near_sled() -> bool:
	return rep != null and rep.phase == CombineGauntletRep.Phase.TO_SLED and pos2().distance_to(grip2()) < SLED_REACH


func _roam() -> void:
	if objectives.active == &"" and walked_in():
		enter_station(day.tries_left(STATION) <= 0, false)


## He walked through the open entry without the approach card's E (counts the same as E).
func walked_in() -> bool:
	var e := anchor2("entry_gate")
	return pos2().distance_to(e) < 2.5 and (pos2() - e).dot(CombineStations.inward(e)) < -0.4


## A/D (left stick x) while moving forward turns his heading, so he can steer without the mouse (an unarmed
## PilotBody only crabs sideways relative to the camera). Off on the dash and sled rails and in the stance.
func steer_turn(delta: float) -> void:
	if body == null or not body.controls_enabled or body.lock_movement or not can_turn():
		return
	var mv: Vector2 = body.script_input.get("move", Vector2.ZERO) if not body.script_input.is_empty() \
		else Input.get_vector("fps_left", "fps_right", "fps_forward", "fps_back")
	if mv.y < -0.1 and absf(mv.x) > 0.1:
		body.yaw -= mv.x * KEY_TURN * delta


## Free to turn: everywhere but the stance, the dash and the sled.
func can_turn() -> bool:
	if mode == Mode.BEAT or mode == Mode.CARD:
		return false
	if mode != Mode.REP or rep == null:
		return true
	return not rep.phase in [CombineGauntletRep.Phase.SET, CombineGauntletRep.Phase.DASH, CombineGauntletRep.Phase.SLED]


## Wants the mouse captured for look (not paused, no card up).
func wants_mouse() -> bool:
	return body != null and body.capture_mouse and not paused and mode != Mode.CARD


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and wants_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	# A click anywhere takes the mouse back for look (before any HUD panel can swallow it).
	if event is InputEventMouseButton and event.pressed and wants_mouse() \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or event.echo:
		return
	var key := (event as InputEventKey).physical_keycode
	if key == KEY_E and not event.pressed:
		if _e_down:
			_e_down = false
			approach_enter(false)
		return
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
		KEY_SPACE:
			used = tap()
		KEY_A, KEY_D:
			used = dash_input_live() and stride_press(0 if key == KEY_A else 1)
	if used:
		get_viewport().set_input_as_handled()


## E (PilotBody's interact_pressed; pad A): dismiss the briefing, enter at the approach card, or interact.
func _on_interact() -> void:
	if paused:
		return
	if hud.briefing.visible:
		hud.briefing.visible = false
	elif approach_station() != &"":
		if objectives.approach(approach_station())["practice_only"]:
			approach_enter(true)
		else:
			_e_down = true
			_e_hold = 0.0
	else:
		interact()


## E inside the Gauntlet: the stance on the mark (and up out of it), the sled's grips, or a tap on the sled (pad A).
func interact() -> bool:
	if mode == Mode.REP and rep != null:
		match rep.phase:
			CombineGauntletRep.Phase.SET:
				stand_up()
				return true
			CombineGauntletRep.Phase.SLED:
				return tap()
		if near_sled():
			grab_sled()
			return true
		return false
	if mode == Mode.ROAM and at_mark():
		take_stance(day.tries_left(STATION) <= 0 or objectives.practice)
		return true
	return false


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
		toast("%s runs in its own scene in this build." % CombineObjectives.row_def(id)["name"])
		return false
	enter_station(practice or day.tries_left(STATION) <= 0)
	return true


## Into the Gauntlet: the doors seal behind him after a short beat and the coach briefs him. Entering costs nothing:
## the try is spent when the dash clock starts.
func enter_station(practice: bool, step_in := true) -> void:
	objectives.begin(STATION, practice)
	objectives.tick(&"enter")
	objectives.track(STATION)
	visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	if step_in:
		var e := anchor2("entry_gate")
		var into := -CombineStations.inward(e)
		teleport(e + into * 2.2, atan2(-into.x, -into.y))
	_reset_props()
	facility.set_door(STATION, true, not manual)
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	_beat_t = 0.0
	mode = Mode.BEAT


func set_paused(on: bool) -> void:
	paused = on
	var cost := "Practice: nothing is kept."
	if day.is_live(STATION):
		cost = "The clock is running: aborting costs try %d of %d." % [day.tries_used(STATION), Combine.TRIES]
	elif not objectives.practice:
		cost = "Free: no try is used until the dash clock starts."
	hud.show_pause(on, cost)
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on or mode == Mode.CARD else Input.MOUSE_MODE_CAPTURED


## Abort rep: free before the clock starts, the try is forfeited after. Back to the concourse.
func abort_rep() -> void:
	var forfeited := day.is_live(STATION)
	if forfeited:
		day.forfeit_rep(STATION)
	set_paused(false)
	_close_card()
	rep = null
	_reset_props()
	banner("", Color.WHITE)
	hud.briefing.visible = false
	facility.set_door(STATION, false, false)
	objectives.end()
	go_concourse()
	body.controls_enabled = true
	toast("Rep aborted - try %d forfeited." % day.tries_used(STATION) if forfeited else "Rep aborted - no try used.")


## Cones up, the sled back on its line, his clips and pace back to normal.
func _reset_props() -> void:
	for c in facility.cones(STATION):
		CombineGauntletProps.reset_cone(c)
	var s := sled_node()
	if s != null:
		s.position.x = (CombineStations.find(STATION)["anchors"]["sled"] as Vector3).x
	body.end_override()
	_end_drive()
	body.pace_hook = Callable()
	body.lock_movement = false
	_set_anim_rate(1.0)
	_launch_t = -1.0
	stride = null
	go_in = -1.0
	_sled_t = -1.0
	_sled_out_t = -1.0
	ring.visible = false


# --- The rep -----------------------------------------------------------------------------------------------

## On the mark: down into the three-point stance facing the lane. The try is not spent until he goes.
func take_stance(practice := false) -> void:
	if not practice and day.tries_left(STATION) <= 0:
		practice = true
	_close_card()
	objectives.practice = practice
	objectives.untick_from(&"dash")
	if not practice:
		visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	hud.briefing.visible = false
	_reset_props()
	rep = CombineGauntletRep.new(practice)
	rep.set_stance()
	var m := anchor2("start_mark")
	body.pin(Vector3(m.x - 0.2, 0, m.y), LANE_YAW)
	body.pitch = -0.05
	body.controls_enabled = true
	body.play_override(STANCE_CLIP, true)
	go_in = _rng.randf_range(GO_DELAY_MIN, GO_DELAY_MAX)
	mode = Mode.REP


## Up out of the stance without going.
func stand_up() -> void:
	if rep == null or rep.phase != CombineGauntletRep.Phase.SET:
		return
	rep = null
	go_in = -1.0
	body.end_override()
	_set_anim_rate(1.0)
	body.unpin()
	mode = Mode.ROAM


## GO: the clock starts (the try is spent now). He stays down in the stance until his first stride (the launch).
func go() -> void:
	if rep == null:
		return
	var ev := rep.go()
	if ev.is_empty():
		return
	if not rep.practice:
		day.begin_rep(STATION)
	go_in = -1.0
	stride = CombineDashStride.new(float(body.move["sprint_speed"]))
	stride.start_go()
	body.pace_hook = func(_sprint: bool) -> float: return stride.speed if stride != null else 0.0
	_handle(ev)


## A/D and LT/RT drive strides while he is set or on the dash.
func dash_input_live() -> bool:
	return not paused and mode == Mode.REP and rep != null \
		and rep.phase in [CombineGauntletRep.Phase.SET, CombineGauntletRep.Phase.DASH]


## One stride press on `foot` (0 left: A / LT, 1 right: D / RT). Before GO it is a false start (reset, no try).
func stride_press(foot: int) -> bool:
	if not dash_input_live():
		return false
	if rep.phase == CombineGauntletRep.Phase.SET:
		go_in = _rng.randf_range(GO_DELAY_MIN, GO_DELAY_MAX)
		call_out("FALSE START", CombineGauntletHud.RED)
		toast("Coach: Hold it until GO. Reset - that one's free.")
		return true
	if stride == null:
		return false
	var e := stride.press(foot)
	match e.get("type", ""):
		"launch":
			rep.launch_bonus = float(e["bonus"])
			var good := rep.launch_bonus > 0.0
			call_out("%s LAUNCH  -%.2f s" % [String(e["grade"]).to_upper(), rep.launch_bonus] if good
				else "LATE OFF THE LINE", CombineGauntletHud.GREEN if good else CombineGauntletHud.MUTED)
			banner("", Color.WHITE)
			body.play_override(LAUNCH_CLIP, false, LAUNCH_RATE)
			_launch_t = 0.0
		"stumble":
			call_out("STUMBLE", CombineGauntletHud.RED)
	return not e.is_empty()


## Down the lane on his strides: W held for him (yaw locked on the lane), paced by the stride model.
func _begin_drive() -> void:
	if _driving:
		return
	_driving = true
	_saved_input = body.script_input
	body.script_input = {"move": Vector2(0, -1), "sprint": true}


func _end_drive() -> void:
	if _driving:
		body.script_input = _saved_input
	_driving = false
	_saved_input = {}


func grab_sled() -> void:
	var ev := rep.grab_sled()
	if ev.is_empty():
		return
	var g := CombineGauntletProps.grip_point(sled_node())
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	body.play_override(SLED_IN, false, SLED_IN_RATE)
	body.move_to(Vector3(g.x, body.position.y, g.z), PI * 0.5, 0.25)
	_sled_t = 0.0
	_handle(ev)


## One Space tap (pad A) on the sled. True when it counted.
func tap() -> bool:
	if paused or rep == null or rep.phase != CombineGauntletRep.Phase.SLED:
		return false
	rep.tap()
	_tap_pulse = 1.0
	return true


func _rep(delta: float) -> void:
	if rep == null:
		return
	if rep.phase == CombineGauntletRep.Phase.SET:
		if not at_mark():
			stand_up()
		elif go_in >= 0.0:
			go_in -= delta
			if go_in <= 0.0:
				go()
		return
	if rep.phase == CombineGauntletRep.Phase.DASH and stride != null:
		_poll_triggers()
		stride.step(delta)
		body.yaw = LANE_YAW
	_step_launch(delta)
	_step_sled(delta)
	_handle(rep.advance(delta, pos2()))
	_place_ring()


## LT / RT as stride feet: one stride per pull (edge, not hold).
func _poll_triggers() -> void:
	if manual or not InputMap.has_action(&"pad_ads"):
		return
	for i in 2:
		var down := Input.is_action_pressed(&"pad_ads" if i == 0 else &"pad_fire")
		if down and not _trig[i]:
			stride_press(i)
		_trig[i] = down


func _step_launch(delta: float) -> void:
	if _launch_t < 0.0:
		return
	_launch_t += delta
	body.position.x += stride.speed * delta if stride != null else 0.0
	if _launch_t >= LAUNCH_SECS:
		_launch_t = -1.0
		body.end_override()
		_set_anim_rate(1.0)
		body.unpin()
		body.velocity = Vector3(stride.speed if stride != null else LAUNCH_SPEED, 0, 0)
		_begin_drive()


func _step_sled(delta: float) -> void:
	var s := sled_node()
	if s == null:
		return
	if _sled_t >= 0.0:
		_sled_t += delta
		if _sled_t >= SLED_IN_SECS and body.is_moving_to() == false and _sled_out_t < 0.0 \
				and rep.phase == CombineGauntletRep.Phase.SLED:
			if body._override != SLED_DRIVE:
				body.play_override(SLED_DRIVE, true)
			_set_anim_rate(clampf(rep.sled_speed() * DRIVE_RATE_PER_MS, DRIVE_RATE_MIN, 1.8))
		s.position.x = (CombineStations.find(STATION)["anchors"]["sled"] as Vector3).x - rep.dist
		if not body.is_moving_to():
			var g := CombineGauntletProps.grip_point(s)
			body.position = Vector3(g.x, body.position.y, g.z)
	if _sled_out_t >= 0.0:
		_sled_out_t += delta
		if _sled_out_t >= SLED_OUT_SECS:
			_sled_out_t = -1.0
			body.end_override()
			_set_anim_rate(1.0)
			body.lock_movement = false


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"dash_start":
				banner("GO", Color(0.3, 1.0, 0.4))
			"split":
				call_out("10 m  %.2f" % float(e["secs"]), Color.WHITE)
			"dash_done":
				objectives.tick(&"dash")
				body.pace_hook = Callable()
				_end_drive()
				body.unpin()
				_launch_t = -1.0
				if body._override in [STANCE_CLIP, LAUNCH_CLIP]:   # timed out still down in the stance
					body.end_override()
					_set_anim_rate(1.0)
				var secs: float = e["secs"]
				banner("%.2f s" % secs if secs >= 0.0 else "DASH TIMED OUT", Color.WHITE)
				_note_best(&"dash", secs)
				toast("Scout: %s. Now the cones - start on the ring." % ("%.2f on the forty" % secs if secs >= 0.0 else "Too slow off the line"))
			"cones_start":
				banner("", Color.WHITE)
				call_out("CONES", CombineHudKit.AMBER)
				# A timed max-effort leg like the dash: the forty's spent stamina doesn't drop him to a walk.
				body.pace_hook = func(_sprint: bool) -> float: return float(body.move["sprint_speed"]) * CONE_PACE
			"cone_down":
				var cones := facility.cones(STATION)
				var i := int(e["index"])
				if i < cones.size():
					CombineGauntletProps.tip_cone(cones[i], body.global_position if body.is_inside_tree() else body.position)
				call_out("CONE DOWN  +%.1f s" % CombineScoring.CONE_PENALTY, CombineGauntletHud.RED)
			"wrong_way":
				call_out("MISSED A CONE - go back round the ring", CombineGauntletHud.RED)
			"cones_done":
				objectives.tick(&"cones")
				body.pace_hook = Callable()
				var secs: float = e["secs"]
				_note_best(&"cones", secs + rep.cone_penalty() if secs >= 0.0 else -1.0)
				banner("%.2f s" % (secs + rep.cone_penalty()) if secs >= 0.0 else "CONES TIMED OUT", Color.WHITE)
				toast("Coach: Sled's on the lane. Grips, then drive it.")
			"sled_grab":
				banner("", Color.WHITE)
			"sled_done":
				objectives.tick(&"sled")
				_sled_t = -1.0
				_sled_out_t = 0.0
				body.play_override(SLED_OUT, false, SLED_OUT_RATE)
				_set_anim_rate(SLED_OUT_RATE)
				if bool(e["finished"]):
					_note_best(&"sled", float(e["secs"]))
					banner("%.2f s" % float(e["secs"]), Color.WHITE)
				else:
					banner("STALLED  %.1f m" % float(e["dist"]), CombineGauntletHud.RED)
				facility.set_door(STATION, false, not manual)
				toast("Out the exit gate to stop the day's clock.")
			"done":
				objectives.tick(&"exit")
				_finish_rep()


func _note_best(task: StringName, secs: float) -> void:
	if secs >= 0.0 and (not best_secs.has(task) or secs < float(best_secs[task])):
		best_secs[task] = secs


func _finish_rep() -> void:
	banner("", Color.WHITE)
	ring.visible = false
	reps_done += 1
	var practice := rep.practice
	last_reps = day.record_rep(STATION, rep.raws(), practice)
	var mean := 0.0
	for r in last_reps:
		mean += float(r["score"])
	mean /= float(maxi(last_reps.size(), 1))
	var good := mean >= GOOD_REP
	facility.notify_npcs(&"player_good_rep" if good else &"player_bad_rep")
	if good and runners != null:
		runners.clap()
	if facility.jumbotron() != null:
		facility.jumbotron().board.set_rows(day.leaderboard(BOARD_PROGRESS))
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	body.play_override(WINDED_CLIP, true)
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
	card.again_pressed.connect(again.bind(false))
	card.practice_pressed.connect(again.bind(true))
	card.concourse_pressed.connect(leave_station)
	mode = Mode.CARD
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_card() -> void:
	if card != null:
		card.queue_free()
		card = null


## Again / Practice: back behind the start mark with the doors sealed and the course reset.
func again(practice: bool) -> void:
	_close_card()
	rep = null
	_reset_props()
	if objectives.active != STATION:
		objectives.begin(STATION, practice)
		objectives.tick(&"enter")
	objectives.practice = practice or day.tries_left(STATION) <= 0
	objectives.untick_from(&"dash")
	if not objectives.practice:
		visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	facility.set_door(STATION, true, not manual)
	var m := anchor2("start_mark")
	teleport(m - Vector2(2.0, 0), -PI * 0.5)
	body.controls_enabled = true
	mode = Mode.ROAM
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Back to concourse: he is at the open exit already; the station ends and he walks out.
func leave_station() -> void:
	_close_card()
	rep = null
	_reset_props()
	objectives.end()
	facility.set_door(STATION, false, not manual)
	body.controls_enabled = true
	mode = Mode.ROAM
	toast("Gauntlet done. Back through the exit to the concourse.")
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Props -------------------------------------------------------------------------------------------------

func _build_ring() -> void:
	ring = MeshInstance3D.new()
	ring.name = "NextRing"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CombineHudKit.AMBER
	mat.emission_enabled = true
	mat.emission = CombineHudKit.AMBER
	mat.emission_energy_multiplier = 1.8
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.material = mat
	ring.mesh = tm
	ring.visible = false
	add_child(ring)


## The spot to reach next (Vector2.INF when none): the cones start, the next cone gate, the sled grips, the exit.
func next_spot() -> Vector2:
	if rep == null:
		return Vector2.INF
	match rep.phase:
		CombineGauntletRep.Phase.TO_CONES:
			return rep.cones_start
		CombineGauntletRep.Phase.CONES:
			return rep.gates[rep.gate] if rep.gate < rep.gates.size() else rep.cones_finish
		CombineGauntletRep.Phase.TO_SLED:
			return grip2()
		CombineGauntletRep.Phase.TO_EXIT:
			return rep.finish_line + Vector2(0.8, 0)
	return Vector2.INF


func _place_ring() -> void:
	var p := next_spot()
	ring.visible = p != Vector2.INF
	if ring.visible:
		ring.position = Vector3(p.x, CombineStations.ground_height(p.x, p.y) + 0.04, p.y)


func _set_anim_rate(r: float) -> void:
	var ap := _anim()
	if ap != null:
		ap.speed_scale = r


func _anim() -> AnimationPlayer:
	var g := body.actor.model as GltfSoldierModel if body != null and body.actor != null else null
	return g.animation_player() if g != null else null


# --- HUD ---------------------------------------------------------------------------------------------------

func banner(text: String, color: Color) -> void:
	if hud != null:
		hud.banner(text, color)


func toast(text: String, secs := 3.5) -> void:
	if hud != null:
		hud.toast(text, secs)


## A call-out under the clock (CONE DOWN, the split) for a moment.
func call_out(text: String, color: Color) -> void:
	_call = {"text": text, "color": color}
	_call_t = CALL_SECS


func prompt_text() -> String:
	if objectives.active == &"" and in_concourse():
		return ""
	if mode == Mode.ROAM and at_mark():
		var left := day.tries_left(STATION)
		if left <= 0 or objectives.practice:
			return "E  Get set  -  practice rep (unscored)"
		return "E  Get set  -  try %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES]
	if mode != Mode.REP or rep == null:
		return ""
	match rep.phase:
		CombineGauntletRep.Phase.SET:
			return "Set... strides on GO   ·   E  Stand up"
		CombineGauntletRep.Phase.TO_SLED:
			return "E  Grab the sled" if near_sled() else ""
	return ""


## The drill HUD's state for this frame ({} when he is not on the clock or between tasks of a rep).
func drill_state() -> Dictionary:
	if rep == null or mode != Mode.REP:
		return {}
	var t := rep.task()
	if t == &"":
		return {}
	var s := {"task": t, "live": rep.timing(), "clock": rep.clock, "par": PARS[t], "best": best_secs.get(t, -1.0),
		"call": _call if _call_t > 0.0 else {}, "stamina": body.stamina_fraction()}
	match t:
		&"dash":
			var span := maxf(rep.finish_x - rep.line_x, 0.01)
			s["dash"] = {"frac": clampf((pos2().x - rep.line_x) / span, 0.0, 1.0), "split": rep.split_secs,
				"finish": rep.dash_secs, "stride": (stride if stride != null else CombineDashStride.new(float(body.move["sprint_speed"]))).hud_state()}
			if rep.phase == CombineGauntletRep.Phase.SET and s["call"].is_empty():
				s["call"] = {"text": "SET...", "color": CombineHudKit.AMBER}
		&"cones":
			if rep.phase == CombineGauntletRep.Phase.CONES:
				s["clock"] = rep.clock + rep.cone_penalty()
			s["cones"] = {"gate": rep.gate, "total": rep.gates.size(), "down": rep.cones_hit,
				"penalty": rep.cone_penalty(), "cones": rep.cones, "tipped": rep.tipped,
				"weave": CombineStations.find(STATION)["weave"], "me": pos2()}
		&"sled":
			s["sled"] = {"force": rep.force, "resist": rep.resistance(), "dist": rep.dist, "tap": _tap_pulse}
			if rep.phase == CombineGauntletRep.Phase.SLED:
				s["call"] = {"text": "DRIVING", "color": CombineGauntletHud.GREEN} if rep.sled_speed() > 0.0 \
					else {"text": "STALLED", "color": CombineGauntletHud.RED}
	if not rep.timing():
		s["clock"] = 0.0
	return s


func marker_list() -> Array:
	var out: Array = []
	if objectives.active == &"":
		for r in CombineObjectives.ROWS:
			var m := facility.anchor(r["id"], "marker")
			if m != null:
				out.append({"id": r["id"], "pos": m.global_position, "badge": r["badge"],
					"state": objectives.marker_state(r["id"])})
		return out
	if mode == Mode.ROAM and rep == null:
		var a := anchor2("start_mark")
		out.append({"id": &"dash", "pos": Vector3(a.x, 1.7, a.y), "badge": "", "state": "tracked"})
	elif mode == Mode.REP:
		var p := next_spot()
		if p != Vector2.INF and rep.phase != CombineGauntletRep.Phase.CONES:
			out.append({"id": objectives.current_step(), "pos": Vector3(p.x, 1.7, p.y), "badge": "", "state": "tracked"})
	return out


## Each step's line on the steps widget: this rep's time once done, else his best score there.
func step_notes() -> Dictionary:
	var out := {}
	for r in day.runs(STATION):
		if r["state"] != "done":
			continue
		for t in [&"dash", &"cones", &"sled"]:
			var s := float(r["scores"].get(t, -1.0))
			if s >= 0.0 and s > float(out.get(t, -1.0)):
				out[t] = s
	for k in out:
		out[k] = "best %d" % roundi(out[k])
	if rep != null:
		if rep.task_done(&"dash"):
			out[&"dash"] = "%.2f s" % rep.dash_secs if rep.dash_secs >= 0.0 else "timed out"
		if rep.task_done(&"cones"):
			out[&"cones"] = "%.2f s" % (rep.cones_secs + rep.cone_penalty()) if rep.cones_secs >= 0.0 else "timed out"
		if rep.task_done(&"sled"):
			out[&"sled"] = "%.2f s" % rep.sled_secs if rep.sled_finished else "%.1f m" % rep.dist
	return out


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	hud.tick(delta)
	hud.set_prompt(prompt_text())
	hud.crosshair.visible = false
	hud.string_label.text = ""
	var dashing := mode == Mode.REP and rep != null and rep.phase in [CombineGauntletRep.Phase.SET, CombineGauntletRep.Phase.DASH]
	hud.help_label.text = DASH_HELP if dashing else HELP
	drill_hud.show_state(drill_state() if mode == Mode.REP and not paused else {})
	if hud.prompt.visible and drill_hud.visible:
		# Above the drill panel (and the dash's stride pads).
		hud.prompt.position.y = hud.get_viewport().get_visible_rect().size.y - (460.0 if dashing else 300.0)
	var at := approach_station()
	hud.show_approach(objectives.approach(at) if at != &"" else {}, _e_hold / HOLD_SECS if _e_down else 0.0)
	hud.markers.set_markers(marker_list())
	var me := body.global_position if body.is_inside_tree() else body.position
	if body.camera != null and body.camera.is_inside_tree():
		hud.markers.update_view(body.camera, me)
	_update_checklist(me)


func _update_checklist(me: Vector3) -> void:
	var sig := ""
	if objectives.active == &"":
		var m := facility.anchor(objectives.tracked_id(), "entry_gate")
		var dist := -1.0 if m == null else Vector2(me.x, me.z).distance_to(Vector2(m.global_position.x, m.global_position.z))
		sig = "day %s %s %d" % [objectives.rows(), objectives.footer(), roundi(dist)]
		if sig != _hud_sig:
			hud.checklist.show_day(objectives.rows(), objectives.footer(), dist)
	else:
		var sub := "Practice  ·  unscored" if objectives.practice else "Try %d of %d  ·  door sealed until you finish" % [visit_try, Combine.TRIES]
		var notes := step_notes()
		sig = "steps %s %s %s" % [sub, objectives.step_rows(), notes]
		if sig != _hud_sig:
			hud.checklist.show_steps("GAUNTLET", sub, objectives.step_rows(), notes)
	_hud_sig = sig
