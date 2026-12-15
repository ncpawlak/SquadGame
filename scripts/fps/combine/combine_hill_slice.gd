class_name CombineHillSlice
extends Node3D
## Combine 2.0 Station 6, the Hill, played end to end in the 3D Combine Center as the player's own soldier, over the
## shoulder (PilotBody). One continuous rifle sequence on the berm (CombineHillRep), three scored tasks:
##   ASSAULT (BREACH)    5 OPFOR defenders hold the top. Put them down and stand in ring A.
##   HOLD A (ANCHOR)     a fresh team counter-attacks up 3 lanes. Hold until the clock ends; downed ends it early.
##   RETAKE B (OBJ_IQ)   "B is falling, flank left!": pick a route (open lane, trench, long flank), retake B in time.
## Run: godot --path . res://scenes/fps/combine/combine_hill_slice.tscn
##   You start in the concourse, unarmed. The approach card at the Hill entry (6) offers E Enter (a scored try) or Hold E
##   Practice. The lanes seal behind you; E at the arms rack picks up a rifle. On the glowing mark at the foot of the hill
##   press E: the try is spent and the assault is on. OPFOR fire sim rounds (PilotBody.apply_damage); at 0 HP you are
##   downed for 3 s, then up for the next phase. The scout card follows: Again / Practice / Concourse. Walk the return
##   lane, E at the exit rack returns the rifle and the lanes open. Esc pauses: Abort rep is free before the assault and
##   costs the try after.
##   WASD move  Shift sprint  mouse look  RMB aim  LMB fire  Ctrl crouch  Q shoulder  E interact  Tab track  Esc pause

signal rep_finished(reps: Array)

enum Mode { ROAM, RACK, REP, CARD, BEAT }

const STATION := &"hill"
const STEPS: Array = [
	{"id": &"enter", "text": "Enter the hill"},
	{"id": &"rifle", "text": "Pick up a rifle from the rack"},
	{"id": &"breach", "text": "Assault: clear the hill"},
	{"id": &"ring_a", "text": "Take ring A"},
	{"id": &"anchor", "text": "Hold A"},
	{"id": &"retake", "text": "Rotate and retake B"},
	{"id": &"return", "text": "Return rifle at the exit rack"},
]
const RACK_REACH := 3.2
const MARK_REACH := 1.2
const APPROACH_REACH := 3.0
const HOLD_SECS := 0.6
const BEAT_SECS := 0.8
const BRIEFING := "Rifle from the rack, then the glowing mark at the foot of the hill and press E. Five OPFOR hold the " + \
	"top: clear them and take ring A, hold it against the counter-attack, then listen for my call. Rack the rifle at " + \
	"the exit when you're done."
const CALL_TEXT := "Counter-attack coming up three lanes! Get in the ring and hold A for 60 seconds."
const RADIO_TEXT := "\"B is falling, flank left! You've got 30 seconds. Pick your way in: the open lane is quick, the " + \
	"trench keeps your head down, the flank is long but they won't see you coming.\""
const GOOD_REP := 60.0
const BOARD_PROGRESS := 1.0 / 6.0
const MARK_COLOR := Color(1.0, 0.7, 0.1)
## The retake routes as the route card shows them: name, what it is, and how exposed it runs (0..1).
const ROUTES := [
	{"id": &"open", "name": "Open lane", "about": "straight down the slope", "exposure": 0.9},
	{"id": &"trench", "name": "Covered trench", "about": "below the skyline", "exposure": 0.35},
	{"id": &"flank", "name": "Long flank", "about": "round the left side", "exposure": 0.1, "call": true},
]
const LANE_NAMES := ["North lane", "East lane", "South lane"]
## Route card times: a jog over the painted lane.
const ROUTE_PACE := 3.6

@export var spawn_npcs := true
@export var seed_value := 2026
## Tests: nothing processes on its own; tick(dt) drives the slice and the body.
@export var manual := false

var soldier: Soldier
var facility: CombineFacility
var body: PilotBody
var day: CombineDay
var rep: CombineHillRep
var card: ScoutCard
var mode := Mode.ROAM
var last_reps: Array[Dictionary] = []
var reps_done := 0
var hud: CombineFacilityHud
var hill_hud: CombineHillHud
var objectives: CombineObjectives
var paused := false
var visit_try := 0
## OPFOR id -> its CombineOpforFigure. Dead ones lie where they fell until the rep ends.
var figures := {}
## [arms rack props, return rack props]
var rack_rifles: Array = [[], []]
## The last down's panel ({title, lines}); empty while up.
var downed_info := {}
var _beat_t := 0.0
var _e_down := false
var _e_hold := 0.0
var _hud_sig := ""
var _rack_t := 0.0
var _rack_arming := false
var _rack_swapped := false
var _rack_to := Vector3.ZERO
var _mark: MeshInstance3D


func _ready() -> void:
	CombineObjectives.register_steps(STATION, STEPS)
	set_process(not manual)
	if soldier == null:
		soldier = CombineRangeSlice.default_soldier()
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(false, false, spawn_npcs)
	add_child(facility)
	day = CombineDay.make(Combine.make(&"marksman", soldier.age), seed_value, _player_name(), 12)
	objectives = CombineObjectives.new(day)
	objectives.track(STATION)
	_build_mark()
	_build_rack_rifles()
	_build_body()
	hud = CombineFacilityHud.new()
	add_child(hud)
	hill_hud = CombineHillHud.new()
	hud.add_child(hill_hud)
	hud.move_child(hill_hud, 0)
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
			_handle(rep.advance(delta, _feet(), body.health, body.kneeling))
			_sync_figures(delta)
		Mode.BEAT:
			_beat_t += delta
			if _beat_t >= BEAT_SECS:
				body.lock_movement = false
				mode = Mode.ROAM
				hud.show_briefing("Coach" + ("  ·  practice" if objectives.practice else ""), BRIEFING)
	var moving := Vector2(body.velocity.x, body.velocity.z).length() > 0.6
	if hud.briefing.visible and moving and (mode == Mode.ROAM or (rep != null and rep.phase in [CombineHillRep.Phase.ANCHOR,
			CombineHillRep.Phase.RETAKE, CombineHillRep.Phase.BREACH])):
		hud.briefing.visible = false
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
	body.set_weapon_overrides({"semi_only": true, "infinite_mag": true})
	body.fire_gate = func() -> bool: return fighting()
	body.set_armed(false)
	body.interact_pressed.connect(_on_interact)
	body.shot_fired.connect(_on_shot)
	body.downed.connect(_on_downed)
	body.damaged.connect(_on_damaged)
	if facility != null and facility.npc_crowd() != null:
		facility.npc_crowd().player = body


func pos2() -> Vector2:
	var p := body.global_position if body.is_inside_tree() else body.position
	return Vector2(p.x, p.z)


func _feet() -> Vector3:
	return body.global_position if body.is_inside_tree() else body.position


func anchor2(anchor_name: String, id := STATION) -> Vector2:
	var m := facility.anchor(id, anchor_name)
	return Vector2(m.global_position.x, m.global_position.z) if m != null else Vector2.ZERO


## True while the rep has rounds in the air (assault, hold, retake): the trigger is live.
func fighting() -> bool:
	return rep != null and mode == Mode.REP and rep.phase in [CombineHillRep.Phase.BREACH, CombineHillRep.Phase.ANCHOR,
		CombineHillRep.Phase.RETAKE]


## Back to the concourse spawn, unarmed, facing the Hill entry.
func go_concourse() -> void:
	var at := anchor2("player_spawn", &"concourse")
	var to := anchor2("entry_gate") - at
	body.unpin()
	body.set_armed(false)
	body.spawn(Vector3(at.x, 0, at.y), atan2(-to.x, -to.y))
	mode = Mode.ROAM


## Moves him to `p` on the ground there (tests and the screenshot tool walk him with this).
func teleport(p: Vector2, yaw := NAN) -> void:
	body.spawn(Vector3(p.x, CombineStations.ground_height(p.x, p.y), p.y), body.yaw if is_nan(yaw) else yaw)


func in_concourse() -> bool:
	var p := pos2()
	var h := CombineStations.CONCOURSE_HALF
	return absf(p.x) < h - 0.3 and absf(p.y) < h - 0.3


## Inside the station past gate `gate` (not in the concourse doorway).
func _inside(gate: String) -> bool:
	var g := anchor2(gate)
	return (pos2() - g).dot(CombineStations.inward(g)) < 0.0


func near_arms_rack() -> bool:
	return pos2().distance_to(anchor2("arms_rack")) < RACK_REACH and _inside("entry_gate")


func near_return_rack() -> bool:
	return pos2().distance_to(anchor2("return_rack")) < RACK_REACH and _inside("exit_gate")


func at_mark() -> bool:
	return pos2().distance_to(anchor2("start_mark")) < MARK_REACH


func _roam() -> void:
	if objectives.active == &"" and walked_in():
		enter_station(day.tries_left(STATION) <= 0, false)
	elif body.armed and in_concourse():
		body.set_armed(false)
		toast("Rifle checked back in - hill rifles stay on the hill.")


func walked_in() -> bool:
	var e := anchor2("entry_gate")
	return pos2().distance_to(e) < 2.5 and (pos2() - e).dot(CombineStations.inward(e)) < -0.4


# --- Racks (as the Range) ----------------------------------------------------------------------------------

func start_rack(arming: bool) -> void:
	mode = Mode.RACK
	_rack_t = 0.0
	_rack_arming = arming
	_rack_swapped = false
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	var rack := anchor2("arms_rack" if arming else "return_rack")
	var stand := CombineRangeSlice.rack_stand_point(rack, pos2())
	_rack_to = Vector3(stand.x, body.global_position.y, stand.y)
	body.play_override(CombineRangeSlice.RACK_CLIP, false,
		CombineRangeSlice.RACK_RATE if arming else -CombineRangeSlice.RACK_RATE)
	body.at_override_time(CombineRangeSlice.RACK_SWAP * CombineRangeSlice.RACK_CLIP_LEN, _swap_rack_rifle)
	body.move_to(_rack_to, 0.0 if rack.y < stand.y else PI, CombineRangeSlice.RACK_STEP)
	toast("Rifle issued: standard 50 loadout, semi-auto." if arming else "Rifle returned. Back to the concourse.")


func _rack(delta: float) -> void:
	_rack_t += delta
	var secs := CombineRangeSlice.RACK_SECS
	if not _rack_swapped and _rack_t >= secs * CombineRangeSlice.RACK_SWAP + CombineRangeSlice.RACK_SWAP_SLACK:
		_swap_rack_rifle()
	if _rack_t >= secs:
		finish_rack()


func _swap_rack_rifle() -> void:
	if _rack_swapped:
		return
	_rack_swapped = true
	body.set_armed(_rack_arming)
	var props: Array = rack_rifles[0 if _rack_arming else 1]
	var shown := props.filter(func(r: Node3D) -> bool: return r.visible)
	if _rack_arming and shown.is_empty():
		for r: Node3D in props:
			r.visible = true
		shown = props.duplicate()
	if _rack_arming and not shown.is_empty():
		shown.reduce(func(a: Node3D, b: Node3D) -> Node3D:
			return a if a.global_position.distance_to(_rack_to) <= b.global_position.distance_to(_rack_to) else b).visible = false
	elif not _rack_arming:
		for r: Node3D in props:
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
	if used:
		get_viewport().set_input_as_handled()


func _on_interact() -> void:
	if paused:
		return
	if hud.briefing.visible and not fighting():
		hud.briefing.visible = false
	elif approach_station() != &"":
		if objectives.approach(approach_station())["practice_only"]:
			approach_enter(true)
		else:
			_e_down = true
			_e_hold = 0.0
	else:
		interact()


## E inside the Hill: the arms rack (unarmed), the return rack (armed, rep done), or the glowing mark (armed).
func interact() -> bool:
	if mode != Mode.ROAM:
		return false
	if not body.armed and near_arms_rack():
		start_rack(true)
	elif body.armed and near_return_rack():
		if objectives.active == STATION and not objectives.is_done(&"retake"):
			toast("Coach: Take the hill before you rack that rifle.")
			return true
		start_rack(false)
	elif at_mark() and body.armed:
		start_rep(day.tries_left(STATION) <= 0)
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


## The approach card's E (scored, or practice with no tries left) / Hold E (practice). Only the Hill is built here.
func approach_enter(practice: bool) -> bool:
	var id := approach_station()
	if id == &"":
		return false
	if id != STATION:
		toast("%s isn't in this build - the Hill is (6)." % CombineObjectives.row_def(id)["name"])
		return false
	enter_station(practice or day.tries_left(STATION) <= 0)
	return true


func enter_station(practice: bool, step_in := true) -> void:
	objectives.begin(STATION, practice)
	objectives.tick(&"enter")
	objectives.track(STATION)
	visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	if step_in:
		var e := anchor2("entry_gate")
		var into := -CombineStations.inward(e)
		teleport(e + into * 2.2, atan2(-into.x, -into.y))
	facility.set_door(STATION, true, not manual)
	body.lock_movement = true
	body.velocity = Vector3.ZERO
	_beat_t = 0.0
	mode = Mode.BEAT


func finish_station() -> void:
	facility.set_door(STATION, false, not manual)
	objectives.end()
	toast("Hill complete. Exit's open - back to the concourse.")


func set_paused(on: bool) -> void:
	paused = on
	var cost := "Practice: nothing is kept."
	if day.is_live(STATION):
		cost = "The assault is on: aborting costs try %d of %d." % [day.tries_used(STATION), Combine.TRIES]
	elif not objectives.practice:
		cost = "Free: no try is used until the assault starts."
	hud.show_pause(on, cost)
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on or mode == Mode.CARD else Input.MOUSE_MODE_CAPTURED


## Abort rep: free before the assault, the try is forfeited after. Back to the concourse, the rifle racked.
func abort_rep() -> void:
	var forfeited := day.is_live(STATION)
	if forfeited:
		day.forfeit_rep(STATION)
	set_paused(false)
	_close_card()
	rep = null
	clear_figures()
	banner("", Color.WHITE)
	if mode == Mode.RACK:
		body.end_override()
	if body.is_downed:
		body.revive()
	downed_info = {}
	body.lock_movement = false
	if body.weapon != null:
		body.weapon.set_trigger(false)
	for i in 2:
		for r: Node3D in rack_rifles[i]:
			r.visible = i == 0
	hud.briefing.visible = false
	facility.set_door(STATION, false, false)
	objectives.end()
	go_concourse()
	body.controls_enabled = true
	toast("Rep aborted - try %d forfeited." % day.tries_used(STATION) if forfeited else "Rep aborted - no try used.")


# --- The rep -----------------------------------------------------------------------------------------------

## Starts a rep from the mark at the foot of the hill (practice: scored, uses no try). He is free to move.
func start_rep(practice := false) -> void:
	if not practice and day.tries_left(STATION) <= 0:
		practice = true
	_close_card()
	clear_figures()
	if objectives.active != STATION:
		objectives.begin(STATION, practice)
	objectives.practice = practice
	objectives.untick_from(&"breach")
	objectives.tick(&"rifle")
	if not practice:
		visit_try = mini(day.tries_used(STATION) + 1, Combine.TRIES)
	hud.briefing.visible = false
	var m := anchor2("start_mark")
	var a := CombineHillRep.ring_a() - m
	if not body.armed:
		body.set_armed(true)
	if body.is_downed:
		body.revive()
	body.health = body.max_health
	body.unpin()
	teleport(m, atan2(-a.x, -a.y))
	body.pitch = 0.02
	body.controls_enabled = true
	downed_info = {}
	rep = CombineHillRep.new(seed_value + reps_done * 101, practice)
	mode = Mode.REP
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_handle(rep.start())


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"phase":
				_on_phase(int(e["phase"]))
			"spawn":
				_spawn_figure(int(e["opfor"]))
			"fire":
				_on_opfor_fire(e)
			"captured":
				if e["ring"] == &"a":
					objectives.tick(&"ring_a")
					toast("Ring A is yours.")
				else:
					toast("B retaken!")
			"route":
				toast("Route: %s." % route_def(e["route"])["name"], 2.0)
			"arrived":
				toast("On B - contest it from cover.", 2.0)
			"revive":
				body.revive()
				downed_info = {}
				toast("On your feet.", 2.0)
			"done":
				_finish_rep()


func _on_phase(p: int) -> void:
	match p:
		CombineHillRep.Phase.BREACH:
			if not rep.practice:
				day.begin_rep(STATION)   # the try is spent when the assault starts, not at the door
			toast("Coach: Five OPFOR on the top. Clear them and take ring A.")
		CombineHillRep.Phase.CALL:
			objectives.tick(&"breach")
			if not rep.b_captured:
				toast("Out of time on the assault - the coach moves you on.")
			hud.show_briefing("Coach  ·  Radio", CALL_TEXT)
		CombineHillRep.Phase.ANCHOR:
			hud.briefing.visible = false
		CombineHillRep.Phase.RADIO:
			objectives.tick(&"anchor")
			hud.show_briefing("Coach  ·  Radio", RADIO_TEXT)
		CombineHillRep.Phase.RETAKE:
			pass
		CombineHillRep.Phase.DONE:
			objectives.tick(&"retake")


func _on_shot(result: Dictionary) -> void:
	if not fighting() or not bool(result.get("fired", true)):
		return
	var t: Variant = result.get("target", null)
	var id := -1
	if t is Node and (t as Node).get(&"figure") is CombineOpforFigure:
		id = ((t as Node).get(&"figure") as CombineOpforFigure).id
	rep.player_shot(id)


## The recruit's round reached OPFOR `id`'s hit capsule.
func _on_opfor_hit(id: int, amount: float, _headshot: bool) -> void:
	if not fighting():
		return
	if rep.damage_opfor(id, amount):
		if rep.phase == CombineHillRep.Phase.BREACH:
			toast("OPFOR down  ·  %d / %d" % [rep.b_kills, CombineScoring.BREACH_OPFOR], 1.5)
	elif figures.has(id):
		(figures[id] as CombineOpforFigure).flinch()


func _on_opfor_fire(e: Dictionary) -> void:
	var f: CombineOpforFigure = figures.get(int(e["opfor"]))
	if f != null:
		f.fired()
	if e["hit"]:
		body.apply_damage(float(e["damage"]), e["from"])


func _on_damaged(_amount: float, from_pos: Vector3) -> void:
	if from_pos.x < INF and body.camera != null:
		hill_hud.hit_from(screen_angle(from_pos))


func _on_downed() -> void:
	if rep == null or mode != Mode.REP:
		return
	var was := rep.phase
	var lines: Array = []
	match was:
		CombineHillRep.Phase.BREACH:
			lines = ["Assault ended at %s  ·  partial credit" % clock(rep.t),
				"%d / %d down  -  ACC %d%%" % [rep.b_kills, CombineScoring.BREACH_OPFOR, roundi(_acc() * 100.0)],
				"Coach: \"On your feet, the counter-attack is next.\""]
		CombineHillRep.Phase.ANCHOR:
			lines = ["Hold ended at %s  ·  partial credit" % clock(rep.time_left()),
				"held %d / %d s  -  %d kills  -  1 down" % [roundi(rep.a_held), roundi(CombineScoring.ANCHOR_SECS), rep.a_kills],
				"Coach: \"On your feet, B is next.\""]
		_:
			lines = ["Retake ended  ·  B not retaken", "Coach: \"That's the rep.\""]
	downed_info = {"title": "DOWNED", "lines": lines}
	_handle(rep.player_downed())


func _acc() -> float:
	return float(rep.b_hits) / float(rep.b_shots) if rep.b_shots > 0 else 0.0


func _finish_rep() -> void:
	banner("", Color.WHITE)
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
	if body.is_downed:
		body.revive()
	downed_info = {}
	body.weapon.set_trigger(false)
	body.controls_enabled = false
	hud.briefing.visible = false
	show_card(last_reps)
	rep_finished.emit(last_reps)


# --- OPFOR figures -----------------------------------------------------------------------------------------

func _spawn_figure(id: int) -> void:
	var o := rep.find_opfor(id)
	if o == null:
		return
	var f := CombineOpforFigure.new(id, o.pos)
	add_child(f)
	f.hit.connect(_on_opfor_hit)
	figures[id] = f


## Each OPFOR figure follows its bot; a bot the rep dropped (the phase moved on) walks off unless it lies dead.
func _sync_figures(dt: float) -> void:
	var live := {}
	for o in rep.opfor:
		live[o.id] = o
		var f: CombineOpforFigure = figures.get(o.id)
		if f != null:
			f.sync(o, _feet(), dt)
	for id in figures.keys():
		if live.has(id):
			continue
		var f: CombineOpforFigure = figures[id]
		if f.alive_shown():
			f.queue_free()
			figures.erase(id)


func clear_figures() -> void:
	for f in figures.values():
		(f as Node).queue_free()
	figures.clear()


## OPFOR still up, as figures.
func live_figures() -> Array:
	return figures.values().filter(func(f: CombineOpforFigure) -> bool: return f.alive_shown())


# --- Scout card --------------------------------------------------------------------------------------------

func show_card(reps: Array) -> void:
	_close_card()
	card = ScoutCard.new()
	card.name = "ScoutCard"
	card.scout_name = "Scout Reyes"
	card.show_practice = true
	hud.add_child(card)
	card.show_reps(reps)
	card.again_pressed.connect(func() -> void: start_rep(false))
	card.practice_pressed.connect(func() -> void: start_rep(true))
	card.concourse_pressed.connect(leave_booth)
	mode = Mode.CARD
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_card() -> void:
	if card != null:
		card.queue_free()
		card = null


## "Back to concourse": walk the return lane down to the exit rack with the rifle.
func leave_booth() -> void:
	_close_card()
	rep = null
	body.unpin()
	body.controls_enabled = true
	mode = Mode.ROAM
	toast("Walk the return lane down to the exit rack and return your rifle.")
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Props -------------------------------------------------------------------------------------------------

func _build_rack_rifles() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.09, 0.1)
	mat.roughness = 0.5
	for i in 2:
		var rack := anchor2("arms_rack" if i == 0 else "return_rack")
		for k in CombineRangeSlice.RACK_RIFLES:
			var r := Node3D.new()
			r.name = "RackRifle%d_%d" % [i, k]
			r.position = Vector3(rack.x - 0.75 + k * 0.5, CombineStations.RACK_H + 0.035, rack.y)
			r.rotation = Vector3(0, PI * 0.5, PI * 0.5)
			for part in [[Vector3(0.06, 0.07, 0.9), Vector3.ZERO], [Vector3(0.05, 0.05, 0.18), Vector3(0, 0, -0.55)],
					[Vector3(0.04, 0.16, 0.06), Vector3(0, -0.02, 0.08)]]:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = part[0]
				mi.mesh = bm
				mi.position = part[1]
				mi.material_override = mat
				r.add_child(mi)
			r.visible = i == 0
			add_child(r)
			rack_rifles[i].append(r)


func _build_mark() -> void:
	var m := anchor2("start_mark")
	_mark = MeshInstance3D.new()
	_mark.name = "StartMark"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.45
	cm.height = 0.02
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.75, 0.15)
	mat.emission_enabled = true
	mat.emission = MARK_COLOR
	mat.emission_energy_multiplier = 1.6
	cm.material = mat
	_mark.mesh = cm
	_mark.position = Vector3(m.x, CombineStations.ground_height(m.x, m.y) + 0.03, m.y)
	add_child(_mark)


# --- HUD ---------------------------------------------------------------------------------------------------

func banner(text: String, color: Color) -> void:
	if hud != null:
		hud.banner(text, color)


func toast(text: String, secs := 3.5) -> void:
	if hud != null:
		hud.toast(text, secs)


static func clock(secs: float) -> String:
	var s := maxi(ceili(secs), 0)
	return "%d:%02d" % [s / 60, s % 60]


static func route_def(id: StringName) -> Dictionary:
	for r in ROUTES:
		if r["id"] == id:
			return r
	return {"id": id, "name": String(id).capitalize(), "about": "", "exposure": 0.5}


## Length of route `id`'s painted lane (m).
static func route_length(id: StringName) -> float:
	var pts: Array = CombineStations.HILL_ROUTES[id]
	var n := 0.0
	for i in range(1, pts.size()):
		n += (pts[i - 1] as Vector2).distance_to(pts[i])
	return n


## Screen angle (radians, 0 = right, clockwise; -PI/2 straight ahead) of world point `p` around his view.
func screen_angle(p: Vector3) -> float:
	var cam := body.camera
	var l := cam.global_transform.affine_inverse() * p if cam.is_inside_tree() else p - _feet()
	return atan2(l.z, l.x)


func prompt_text() -> String:
	if mode != Mode.ROAM or objectives.active == &"" and in_concourse():
		return ""
	if not body.armed and near_arms_rack():
		return "E  Pick up rifle"
	if body.armed and near_return_rack() and (objectives.active != STATION or objectives.is_done(&"retake")):
		return "E  Return rifle"
	if at_mark():
		if not body.armed:
			return "Pick up a rifle at the arms rack first"
		var left := day.tries_left(STATION)
		if left <= 0 or objectives.practice:
			return "E  Practice rep (unscored)"
		return "E  Start the assault  ·  rep %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES]
	return ""


func marker_list() -> Array:
	var out: Array = []
	if objectives.active == &"":
		for r in CombineObjectives.ROWS:
			var m := facility.anchor(r["id"], "marker")
			if m != null:
				out.append({"id": r["id"], "pos": m.global_position, "badge": r["badge"],
					"state": objectives.marker_state(r["id"])})
		return out
	var step := objectives.current_step()
	var spot := ""
	if mode == Mode.ROAM:
		spot = {&"rifle": "arms_rack", &"breach": "start_mark", &"return": "return_rack"}.get(step, "")
	elif mode == Mode.REP:
		spot = "hill_ring_b" if rep.phase == CombineHillRep.Phase.RETAKE else ("hill_ring_a" if rep.phase in [
			CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR] or (rep.phase == CombineHillRep.Phase.BREACH
			and rep.alive_opfor() == 0) else "")
	if spot != "":
		var a := anchor2(spot)
		out.append({"id": step, "pos": Vector3(a.x, CombineStations.ground_height(a.x, a.y) + 1.7, a.y), "badge": "",
			"state": "tracked"})
	return out


## Live text on the steps widget's right ("2 / 5", "0:41 left").
func step_bests() -> Dictionary:
	var out := {}
	if rep == null:
		return out
	out[&"breach"] = "%d / %d" % [rep.b_kills, CombineScoring.BREACH_OPFOR]
	match rep.phase:
		CombineHillRep.Phase.BREACH:
			out[&"ring_a"] = "%d%%" % roundi(rep.capture_frac() * 100.0) if rep.capture > 0.0 else ""
		CombineHillRep.Phase.ANCHOR:
			out[&"anchor"] = "%s left" % clock(rep.time_left())
		CombineHillRep.Phase.RETAKE:
			out[&"retake"] = clock(rep.time_left())
	if rep.phase > CombineHillRep.Phase.ANCHOR:
		out[&"anchor"] = "%d / %d s" % [roundi(rep.a_held), roundi(CombineScoring.ANCHOR_SECS)]
	return out


## The phase title (banner), its colour and the subline under it.
func phase_lines() -> Array:
	if rep == null or mode != Mode.REP:
		return ["", Color.WHITE, ""]
	var pre := "PRACTICE  " if rep.practice else ""
	match rep.phase:
		CombineHillRep.Phase.BREACH:
			return ["ASSAULT  -  TAKE A", CombineHillHud.GREEN, "%sOPFOR %d/%d  -  %s / PAR %d s  -  ACC %d%%  -  HP %d" % [pre,
				rep.alive_opfor(), CombineScoring.BREACH_OPFOR, _secs(rep.t), roundi(CombineScoring.BREACH_PAR),
				roundi(_acc() * 100.0), roundi(body.health)]]
		CombineHillRep.Phase.CALL:
			return ["COUNTER-ATTACK", CombineHillHud.AMBER, "%sGet in ring A" % pre]
		CombineHillRep.Phase.ANCHOR:
			return ["HOLD A  -  %s" % clock(rep.time_left()), CombineHillHud.AMBER,
				"%sIN RING %d s  -  KILLS %d  -  DOWNS %d  -  HP %d" % [pre, roundi(rep.a_held), rep.a_kills,
				1 if rep.a_downed else 0, roundi(body.health)]]
		CombineHillRep.Phase.RADIO:
			return ["B IS FALLING", CombineHillHud.RED, "%sRotate to B" % pre]
		CombineHillRep.Phase.RETAKE:
			var r := "PICK A LANE" if rep.route == &"" else String(route_def(rep.route)["name"]).to_upper()
			return ["RETAKE B  -  %s" % clock(rep.time_left()), CombineHillHud.RED,
				"%sROUTE: %s  -  EXPOSED %.1f s  -  B %d m" % [pre, r, rep.exposure,
				roundi(pos2().distance_to(CombineHillRep.ring_b()))]]
		CombineHillRep.Phase.DOWNED:
			return ["DOWNED", CombineHillHud.RED, ""]
	return ["", Color.WHITE, ""]


static func _secs(s: float) -> String:
	return "%d:%04.1f" % [floori(s / 60.0), fmod(s, 60.0)]


## Everything CombineHillHud draws this frame.
func hill_state() -> Dictionary:
	var s := {"hp": -1.0}
	if rep == null or mode != Mode.REP:
		return s
	s["hp"] = body.health / maxf(body.max_health, 1.0)
	if not downed_info.is_empty():
		s["downed"] = downed_info
	var ph := rep.phase
	match ph:
		CombineHillRep.Phase.BREACH:
			var alive := rep.alive_opfor()
			s["ring"] = {"letter": "A", "status": "locked" if alive > 0 else "clear - stand in it",
				"sub": "%d OPFOR on A" % alive if alive > 0 else "capturing %d%%" % roundi(rep.capture_frac() * 100.0),
				"frac": rep.capture_frac(), "color": CombineHillHud.RED if alive > 0 else CombineHillHud.GREEN}
		CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR:
			var held := rep.in_ring_a()
			s["ring"] = {"letter": "A", "status": "held" if held else "step in",
				"sub": "in the ring · %d s of %d" % [roundi(rep.a_held), roundi(CombineScoring.ANCHOR_SECS)],
				"frac": rep.a_held / CombineScoring.ANCHOR_SECS, "color": CombineHillHud.GREEN if held else CombineHillHud.AMBER}
			if ph == CombineHillRep.Phase.ANCHOR:
				s["lanes"] = lane_counts()
		CombineHillRep.Phase.RADIO, CombineHillRep.Phase.RETAKE:
			var alive := rep.alive_opfor()
			var clear := ph == CombineHillRep.Phase.RETAKE and alive == 0
			s["ring"] = {"letter": "B", "status": "capturing" if clear else "falling",
				"sub": "%d OPFOR on B · %d s on the clock" % [alive, ceili(rep.time_left())] if not clear
					else "capturing %d%%" % roundi(rep.capture_frac() * 100.0),
				"frac": rep.capture_frac() if clear else rep.time_left() / CombineHillRep.B_CLOCK if ph == CombineHillRep.Phase.RETAKE else 1.0,
				"color": CombineHillHud.GREEN if clear else CombineHillHud.RED}
			s["routes"] = route_rows()
			if ph == CombineHillRep.Phase.RETAKE:
				var p := pos2()
				if CombineHillRep.near_cover(p):
					s["cover"] = "IN COVER"
				elif rep.seen_by_opfor():
					s["cover"] = "EXPOSED"
	if ph in [CombineHillRep.Phase.ANCHOR, CombineHillRep.Phase.RETAKE]:
		s["arrows"] = offscreen_arrows()
	return s


## The hold's lanes and how many attackers are still on each.
func lane_counts() -> Array:
	var out: Array = []
	for i in CombineStations.HILL_LANES.size():
		out.append({"name": LANE_NAMES[i], "left": 0})
	for o in rep.opfor:
		if not o.alive or o.kind != CombineOpfor.Kind.ATTACK or o.spots.is_empty():
			continue
		for i in CombineStations.HILL_LANES.size():
			if (CombineStations.HILL_LANES[i][0] as Vector2).distance_to(o.spots[0]) < 0.1:
				out[i]["left"] += 1
	return out


func route_rows() -> Array:
	var longest := 0.0
	for r in ROUTES:
		longest = maxf(longest, route_length(r["id"]))
	var out: Array = []
	for r in ROUTES:
		var secs := route_length(r["id"]) / ROUTE_PACE
		out.append({"name": r["name"], "sub": "~%d s · %s" % [roundi(secs), r["about"]],
			"time": route_length(r["id"]) / longest, "exposure": r["exposure"],
			"chosen": rep.route == r["id"], "call": r.get("call", false)})
	return out


## Screen angles toward live OPFOR off screen (behind him or past the edges).
func offscreen_arrows() -> Array:
	var out: Array = []
	var cam := body.camera
	if cam == null or not cam.is_inside_tree():
		return out
	var vs := cam.get_viewport().get_visible_rect().size
	for o in rep.opfor:
		if not o.alive:
			continue
		var p := o.eye()
		var on := not cam.is_position_behind(p) and Rect2(Vector2.ZERO, vs).has_point(cam.unproject_position(p))
		if not on:
			out.append(screen_angle(p))
	return out


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	hud.tick(delta)
	hill_hud.tick(delta)
	hud.set_prompt(prompt_text())
	hud.crosshair.visible = body.armed and mode != Mode.CARD and not paused and downed_info.is_empty()
	var lines := phase_lines()
	if mode == Mode.REP:
		banner(lines[0], lines[1])
	hud.string_label.text = lines[2]
	hill_hud.set_state(hill_state())
	var at := approach_station()
	hud.show_approach(objectives.approach(at) if at != &"" else {}, _e_hold / HOLD_SECS if _e_down else 0.0)
	hud.markers.set_markers(marker_list())
	var me := _feet()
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
		var sub := "Practice  ·  unscored" if objectives.practice else "Try %d of %d  ·  lanes sealed until you finish" % [visit_try, Combine.TRIES]
		var bests := step_bests()
		sig = "steps %s %s %s" % [sub, objectives.step_rows(), bests]
		if sig != _hud_sig:
			hud.checklist.show_steps("HILL", sub, objectives.step_rows(), bests)
	_hud_sig = sig
