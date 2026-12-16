class_name CombineRangeSlice
extends Node3D
## Combine 2.0 vertical slice: the Marksmanship Range played end to end in the 3D Combine Center as the player's own
## soldier, over the shoulder (PilotBody). The old first-person drills (scripts/fps/drills) stay as they are; this is a
## separate entry scene.
## Run: godot --path . res://scenes/fps/combine/combine_range_slice.tscn
##   You start in the concourse, unarmed. The COMBINE DAY checklist (left) and numbered markers show the stations; Tab
##   tracks the next one. At the Range entry the approach card offers E Enter (a scored try) or Hold E Practice. The
##   doors seal behind you, the RO briefs you; E at the arms rack picks up a rifle. On booth 3's glowing mark press E:
##   the RO calls the range hot (the try is spent now) and the 10 m row pops, then 25 m, then 50 m (SHORT / MEDIUM /
##   LONG accuracy). The scout card follows: Again / Practice / Concourse. E at the exit rack returns the rifle and the
##   doors open. Esc pauses: Abort rep is free before range hot and costs the try after. The jumbotron has the board.
##   The Weapons Lab (station 2, CombineLabStation) runs the same way: arms rack at its entry, the coach's briefing, then
##   E on the reload-bay mark starts the RELOAD / GROUPING / SWAY rep, and the return rack at its exit.
##   WASD move  Shift sprint  mouse look  RMB aim  LMB fire  Q shoulder  E interact  Tab track  Esc pause
##   R reload (lab)  Shift hold breath, fire in the green (lab sway)

signal rep_finished(reps: Array)
signal armed_changed(armed: bool)

enum Mode { ROAM, RACK, REP, CARD, BEAT }

## The stations built so far (objectives row ids).
const BUILT: Array[StringName] = [&"range", &"lab"]
const PLAYER_BOOTH := 2
const RACK_REACH := 3.2
## An entry gate's half-width and how far on the concourse side he is held at a gate he hasn't chosen to enter (m).
const GATE_HALF := 2.5
const GATE_HOLD := 0.5
const MARK_REACH := 1.2
## The approach card shows within this of a station entry; Hold E this long enters as practice.
const APPROACH_REACH := 3.0
const HOLD_SECS := 0.6
## The short beat while the doors seal behind him.
const BEAT_SECS := 0.8
const BRIEFING := "Rifle from the rack, then booth 3 on the glowing mark and press E. Three strings, 10 m, 25 m, then 50 m: " + \
	"speed and bullseyes count. Rack the rifle at the exit when you're done."
const LAB_BRIEFING := "Rifle from the rack, then the reload bay mark and press E. Reloads first - tap R on the seat - " + \
	"then groups at the bench and steel from the barricade. Rack the rifle at the exit when you're done."
## Per station: checklist title, who briefs, the briefing, the step -> spot map for the markers, the last step before
## the return rack, the first scored step, and what the place is called.
const CONFIG := {
	&"range": {"title": "MARKSMANSHIP RANGE", "speaker": "Range Officer", "briefing": BRIEFING,
		"spots": {&"rifle": "arms_rack", &"booth": "start_mark", &"return": "return_rack"},
		"gate": &"string_3", "first": &"string_1", "place": "range", "name": "Range",
		"unfinished": "RO: Shoot your strings before you rack that rifle.",
		"leave": "Walk the rear walkway to the exit rack and return your rifle."},
	&"lab": {"title": "WEAPONS LAB", "speaker": "Coach", "briefing": LAB_BRIEFING,
		"spots": {&"rifle": "arms_rack", &"reload": "reload_bay", &"grouping": "bench", &"sway": "kneel_spot",
			&"return": "return_rack"},
		"gate": &"sway", "first": &"reload", "place": "lab", "name": "Weapons Lab",
		"unfinished": "Coach: Finish the lab before you rack that rifle.",
		"leave": "Walk to the exit rack by the door and return your rifle."},
}
const RACK_CLIP := &"rack_pickup"
## rack_pickup (Mixamo "Picking Up") is 4.1 s: bent over by 1.0 s, hands lowest at the low rack ~1.8-2.2 s, upright
## holding at chest height by 4.0 s. Played at RACK_RATE; the return rack plays it backwards.
const RACK_CLIP_LEN := 4.1
const RACK_RATE := 1.5
const RACK_SECS := RACK_CLIP_LEN / RACK_RATE
## Cross-fade into the rack clip (the gait or the rifle hold easing into the bend, the arm IK with it).
const RACK_BLEND := 0.25
## Point of the rack clip (0..1) where the rifle changes hands: the hands-low moment, 2.0 s in (either direction).
const RACK_SWAP := 2.0 / RACK_CLIP_LEN
## The timed fallback swap waits this long past the mark, so the clip's own mark wins whenever the clip is playing.
const RACK_SWAP_SLACK := 0.15
## He steps up to stand this far from the rack's centre line (its face is 0.25 m out), over RACK_STEP seconds.
const RACK_STAND := 0.75
const RACK_STEP := 0.3
## Rifles lying on top of the low racks: the arms rack starts full, the return rack empty.
const RACK_RIFLES := 4
## Pop-up slots across the player's lane (x), each a little in front of the row line.
const SLOT_X: Array[float] = [-49.6, -48.0, -46.4]
const TARGET_Y := 0.8
const GOOD_REP := 60.0
## Leaderboard progress shown on the jumbotron: the Range is the first of the day's stations.
const BOARD_PROGRESS := 1.0 / 6.0
const LIGHT_OFF := Color(0.12, 0.12, 0.12)
const LIGHT_ON := Color(0.2, 1.0, 0.35)
const LIGHT_HOT := Color(1.0, 0.18, 0.12)

@export var spawn_npcs := true
@export var seed_value := 2026
## Tests: nothing processes on its own; tick(dt) drives the slice and the body.
@export var manual := false

var soldier: Soldier
var facility: CombineFacility
var body: PilotBody
var day: CombineDay
var router: Callable   # the career Combine Center: router.call(id, practice) runs a station this scene doesn't
## The station he is in (or last was in): its objectives row id.
var station := &"range"
var rep: CombineRangeRep
var lab: CombineLabStation
var card: ScoutCard
var mode := Mode.ROAM
## [row][slot] pop-up targets of the player's lane.
var targets: Array = []
## One lamp per row on the booth, one bar per row downrange, and the red "range hot" beacon.
var lane_lamps: Array[MeshInstance3D] = []
var row_bars: Array[MeshInstance3D] = []
var hot_beacon: MeshInstance3D
var last_reps: Array[Dictionary] = []
var reps_done := 0

var hud: CombineFacilityHud
var objectives: CombineObjectives
var paused := false
## The try shown in the steps widget ("Try 2 of 3").
var visit_try := 0
var _beat_t := 0.0
var _e_down := false
var _e_hold := 0.0
var _hud_sig := ""
var _rack_t := 0.0
var _rack_arming := false
var _rack_swapped := false
var _rack_to := Vector3.ZERO
## [arms rack props, return rack props]: rifle props lying on the current station's racks, shown while racked.
var rack_rifles: Array = [[], []]
## Station id -> its rack_rifles.
var _rack_props := {}
var _mark: MeshInstance3D
var _clock := 0.0
## Station 4 (the ruck): it runs itself while active; the hooks below hand it the slice's input, HUD and pause.
var ruck: CombineRuckStation


func _ready() -> void:
	set_process(not manual)
	if soldier == null:
		soldier = default_soldier()
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(false, false, spawn_npcs)
	add_child(facility)
	if day == null:
		day = CombineDay.make(Combine.make(&"marksman", soldier.age), seed_value, _player_name(), 12)
	objectives = CombineObjectives.new(day)
	_hide_lane_props()
	_build_targets()
	_build_lights()
	_build_mark()
	_build_rack_rifles()
	_build_body()
	hud = CombineFacilityHud.new()
	hud.crosshair.body = body
	add_child(hud)
	hud.resume_pressed.connect(set_paused.bind(false))
	hud.abort_pressed.connect(abort_rep)
	ruck = CombineRuckStation.new()
	add_child(ruck)
	ruck.setup(self)
	lab = CombineLabStation.new()
	add_child(lab)
	lab.setup(self)
	lab.finished.connect(_finish_rep)
	var j := facility.attach_jumbotron()
	if j != null:
		j.board.set_rows(day.leaderboard(board_progress()), false)
	set_row_light(-1)
	go_concourse()


## A created career soldier (the shipped default when the scene is run on its own).
static func default_soldier() -> Soldier:
	var heads: Array = FaceSpec.db()["heads"].keys()
	return PlayerCareer.create_soldier(1, "Jordan", "Carter", "Ace", heads[0], 3, &"marksman", 21)


func _player_name() -> String:
	return "%s. %s" % [soldier.first_name.left(1), soldier.last_name] if soldier != null else "You"


func _process(delta: float) -> void:
	tick(delta)


## One frame of the slice (tests call it directly; the body steps itself when self_driven).
func tick(delta: float) -> void:
	if paused:
		_update_hud(0.0)
		return
	_clock += delta
	if _e_down:
		_e_hold += delta
		if _e_hold >= HOLD_SECS:
			_e_down = false
			approach_enter(true)
	if body != null and not body.self_driven:
		body.step(delta)
		body.drive_actor()
		body.place_camera()
	if ruck.owns():
		ruck.tick(delta)
		_update_hud(delta)
		return
	ruck.idle_tick(delta)
	match mode:
		Mode.ROAM:
			_roam()
		Mode.RACK:
			_rack(delta)
		Mode.REP:
			if station == &"lab":
				lab.tick(delta)
			else:
				_handle(rep.advance(delta))
		Mode.BEAT:
			_beat_t += delta
			if _beat_t >= BEAT_SECS:
				body.lock_movement = false
				mode = Mode.ROAM
				hud.show_briefing(cfg()["speaker"] + ("  ·  practice" if objectives.practice else ""), cfg()["briefing"])
	if mode != Mode.REP and lab != null:
		lab.tick(delta)   # the trolley and the plate settle after a rep
	if hud.briefing.visible and mode == Mode.ROAM and Vector2(body.velocity.x, body.velocity.z).length() > 0.6:
		hud.briefing.visible = false
	_update_hud(delta)


# --- Player ------------------------------------------------------------------------------------------------

## The GROUPING a prospect carries into the Combine (the rest of his ratings sit at 50): the 50 m lane and the lab's
## paper are hard at the match's 50.
const COMBINE_GROUPING := 65


## The Combine's cone multiplier for a shooter with `stats` (Combine only; the match never sees it): rating-driven, so a
## better grouper still shoots tighter. About 0.49 at COMBINE_GROUPING, 0.30 at 99.
static func cone_mult(stats: Dictionary) -> float:
	return lerpf(0.85, 0.30, clampf(float(stats.get(Stats.GROUPING, 50)) / 99.0, 0.0, 1.0))


func _build_body() -> void:
	body = PilotBody.new()
	body.name = "Player"
	body.self_driven = not manual
	body.capture_mouse = not manual and not DisplayServer.get_name().begins_with("headless")
	body.setup_stats(FpsDrill.standard_stats({Stats.GROUPING: COMBINE_GROUPING}))
	body.weapon.spread_mult_hook = func(_d: float, _t: Node) -> float: return cone_mult(body.stats)
	add_child(body)
	CombineKit.dress(body, soldier)
	CombineKit.arm(body, true)
	body.fire_gate = func() -> bool: return (rep != null and rep.is_live()) or (lab != null and lab.can_fire())
	body.set_armed(false)
	body.armed_changed.connect(func(a: bool) -> void: armed_changed.emit(a))
	body.interact_pressed.connect(_on_interact)
	if facility != null and facility.npc_crowd() != null:
		facility.npc_crowd().player = body


func pos2() -> Vector2:
	var p := body.global_position if body.is_inside_tree() else body.position
	return Vector2(p.x, p.z)


func anchor2(anchor_name: String, id: StringName = &"") -> Vector2:
	var m := facility.anchor(station if id == &"" else id, anchor_name)
	return Vector2(m.global_position.x, m.global_position.z) if m != null else Vector2.ZERO


## The current station's CONFIG.
func cfg() -> Dictionary:
	return CONFIG[station]


## The current station's CombineDay / scoring id (&"range", &"weapons_lab").
func day_id() -> StringName:
	return CombineObjectives.row_def(station)["station"]


## Jumbotron board progress: the share of the day's stations the field has run (one per built station he has tried).
func board_progress() -> float:
	var n := 1
	for id in BUILT:
		if id != &"range" and not day.runs(CombineObjectives.row_def(id)["station"]).filter(
				func(r: Dictionary) -> bool: return r["state"] == "done").is_empty():
			n += 1
	return BOARD_PROGRESS * n


## Back to the concourse spawn, unarmed, facing the IN 1 gate.
func go_concourse() -> void:
	var at := anchor2("player_spawn", &"concourse")
	var to := anchor2("entry_gate") - at
	body.unpin()
	body.set_armed(false)
	body.spawn(Vector3(at.x, 0, at.y), atan2(-to.x, -to.y))
	mode = Mode.ROAM


## Moves him to `p` (tests and the screenshot tool walk him with this).
func teleport(p: Vector2, yaw := NAN) -> void:
	body.spawn(Vector3(p.x, 0, p.y), body.yaw if is_nan(yaw) else yaw)


func in_concourse() -> bool:
	var p := pos2()
	var h := CombineStations.CONCOURSE_HALF
	return absf(p.x) < h - 0.3 and absf(p.y) < h - 0.3


func near_arms_rack() -> bool:
	return pos2().distance_to(anchor2("arms_rack")) < RACK_REACH and pos2().x < anchor2("entry_gate").x


func near_return_rack() -> bool:
	return pos2().distance_to(anchor2("return_rack")) < RACK_REACH and pos2().x < anchor2("exit_gate").x


func at_mark() -> bool:
	return pos2().distance_to(anchor2("start_mark")) < MARK_REACH


func _roam() -> void:
	if objectives.active == &"":
		hold_at_gates(self)
	elif objectives.active == station and station == &"range" and body.armed and at_mark() and not objectives.is_done(&"booth"):
		objectives.tick(&"booth")
	if body.armed and in_concourse():
		body.set_armed(false)   # range rifles never leave the range
		toast("Rifle checked back in - range rifles stay on the range.")


## Between stations every open entry is a threshold, not a trigger: walking into one holds him on the concourse side,
## that station's approach card up, until he chooses (E / Hold E). Nothing starts and no try is spent by walking in.
## `s` is any station scene (pos2, anchor2, teleport, facility). True when it held him.
static func hold_at_gates(s: Node3D) -> bool:
	var p: Vector2 = s.pos2()
	for r in CombineObjectives.ROWS:
		if s.facility.anchor(r["id"], "entry_gate") == null:
			continue
		var e: Vector2 = s.anchor2("entry_gate", r["id"])
		var inn := CombineStations.inward(e)
		var depth := (p - e).dot(inn)
		var side := (p - e) - inn * depth
		if side.length() < GATE_HALF and depth < GATE_HOLD and depth > -GATE_HOLD * 2.0:
			s.teleport(e + side + inn * GATE_HOLD)
			return true
	return false


## The rack sequence: the pickup clip (backwards when returning), the rifle changing hands part way.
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
	body.play_override(RACK_CLIP, false, RACK_RATE if arming else -RACK_RATE, RACK_BLEND)
	body.at_override_time(RACK_SWAP * RACK_CLIP_LEN, _swap_rack_rifle)
	body.move_to(_rack_to, 0.0 if rack.y < stand.y else PI, RACK_STEP)   # square on to the rack face
	toast("Rifle issued: standard 50 loadout, full-auto." if arming else "Rifle returned. Back to the concourse.")


## Where he stands to reach the low rack at `rack` (racks run along x): square on to its face on his side, within its
## length.
static func rack_stand_point(rack: Vector2, from: Vector2) -> Vector2:
	var side := 1.0 if from.y >= rack.y else -1.0
	return Vector2(rack.x + clampf(from.x - rack.x, -0.6, 0.6), rack.y + side * RACK_STAND)


func _rack(delta: float) -> void:
	_rack_t += delta
	# The clip's mark swaps the rifle; this is the fallback when no clip is playing (headless, a missing animation).
	if not _rack_swapped and _rack_t >= RACK_SECS * RACK_SWAP + RACK_SWAP_SLACK:
		_swap_rack_rifle()
	if _rack_t >= RACK_SECS:
		finish_rack()


func _swap_rack_rifle() -> void:
	if _rack_swapped:
		return
	_rack_swapped = true
	body.set_armed(_rack_arming)
	# The pickup takes the arms rack's nearest rifle; the return lays one on the return rack.
	var props: Array = rack_rifles[0 if _rack_arming else 1]
	var shown := props.filter(func(r: Node3D) -> bool: return r.visible)
	if _rack_arming and shown.is_empty():
		for r: Node3D in props:
			r.visible = true   # the range officer has restocked the arms rack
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
	if objectives.active == station:
		if _rack_arming:
			objectives.tick(&"rifle")
			if station == &"lab":
				lab.clear_prospects(true)   # the prospects clear the drill and watch him
		else:
			objectives.tick(&"return")
			finish_station()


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


## E (PilotBody's interact_pressed): dismiss the briefing, enter at the approach card (hold for practice), or interact.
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


## E inside a station: the arms rack (unarmed), the return rack (armed, rep done), or the glowing mark (armed); in
## the lab's rep, E sends the paper back. True when it did something.
func interact() -> bool:
	if ruck.owns():
		return ruck.interact()
	if mode == Mode.REP and station == &"lab":
		return lab.interact()
	if mode != Mode.ROAM:
		return false
	if not body.armed and near_arms_rack():
		start_rack(true)
	elif body.armed and near_return_rack():
		if objectives.active == station and not objectives.is_done(cfg()["gate"]):
			toast(cfg()["unfinished"])
			return true
		start_rack(false)
	elif at_mark() and body.armed:
		start_rep(day.tries_left(day_id()) <= 0)
	else:
		return false
	return true


# --- Station entry / exit ----------------------------------------------------------------------------------

## The station whose entry he is standing at in the concourse (&"" when none): its approach card shows.
func approach_station() -> StringName:
	if mode != Mode.ROAM or objectives.active != &"" or not in_concourse():
		return &""
	for r in CombineObjectives.ROWS:
		if facility.anchor(r["id"], "entry_gate") != null and pos2().distance_to(anchor2("entry_gate", r["id"])) < APPROACH_REACH:
			return r["id"]
	return &""


## The approach card's E (scored, or practice with no tries left) / Hold E (practice). The Range and the Lab are built.
func approach_enter(practice: bool) -> bool:
	var id := approach_station()
	if id == &"":
		return false
	if id == CombineRuckStation.ID:
		ruck.enter(practice)
		return true
	if id not in BUILT:
		if router.is_valid():
			return router.call(id, practice)
		toast("%s opens in a later build." % CombineObjectives.row_def(id)["name"])
		return false
	station = id
	enter_station(practice or day.tries_left(day_id()) <= 0)
	return true


## Into the station: past the entry (`step_in`), the doors seal behind him after a short beat and the RO / coach
## briefs him. Entering costs nothing: the try is spent when the rep goes live. Back in a station he has already run, he
## goes straight to its start mark with a rifle (redo_at_mark).
func enter_station(practice: bool, step_in := true) -> void:
	rack_rifles = _rack_props.get(station, [[], []])
	objectives.begin(station, practice)
	objectives.tick(&"enter")
	objectives.track(station)
	visit_try = mini(day.tries_used(day_id()) + 1, Combine.TRIES)
	if step_in:
		var e := anchor2("entry_gate")
		var into := -CombineStations.inward(e)
		teleport(e + into * 2.2, atan2(-into.x, -into.y))
	facility.set_door(station, true, not manual)
	body.velocity = Vector3.ZERO
	if objectives.completed(station):
		redo_at_mark()
		return
	body.lock_movement = true
	_beat_t = 0.0
	mode = Mode.BEAT


## Back in for another go at a station he has already run: rifle in hand on the start mark, ready for E (he isn't
## sent back to the rack and the briefing).
func redo_at_mark() -> void:
	_rack_arming = true
	_rack_swapped = false
	var rack := anchor2("arms_rack")
	_rack_to = Vector3(rack.x, 0, rack.y)
	_swap_rack_rifle()
	objectives.tick(&"rifle")
	if station == &"lab":
		lab.clear_prospects(true)
	teleport(anchor2("start_mark"), 0.0 if station == &"range" else CombineLabStation.FACING["reload_bay"])
	body.lock_movement = false
	mode = Mode.ROAM


## The rifle is back on the rack: the doors open and he walks out the exit.
func finish_station() -> void:
	facility.set_door(station, false, not manual)
	objectives.end()
	if station == &"lab":
		lab.clear_prospects(false)
	toast("%s complete. Exit's open - back to the concourse." % cfg()["name"])


## Esc inside a station: the pause menu (Resume / Abort rep).
func set_paused(on: bool) -> void:
	paused = on
	var cost := "Practice: nothing is kept."
	if day.is_live(day_id()):
		cost = "The %s is hot: aborting costs try %d of %d." % [cfg()["place"], day.tries_used(day_id()), Combine.TRIES]
	elif not objectives.practice:
		cost = "Free: no try is used until the %s goes hot." % cfg()["place"]
	if ruck.owns():
		cost = ruck.pause_cost()
	hud.show_pause(on, cost)
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on or mode == Mode.CARD else Input.MOUSE_MODE_CAPTURED


## Abort rep: free before the rep goes live, the try is forfeited after. Back to the concourse, the rifle racked.
func abort_rep() -> void:
	if ruck.owns():
		set_paused(false)
		ruck.abort()
		return
	var forfeited := day.is_live(day_id())
	if forfeited:
		day.forfeit_rep(day_id())
	set_paused(false)
	_close_card()
	rep = null
	lab.reset()
	if station == &"lab":
		lab.clear_prospects(false)
	for row in targets:
		for t in row:
			(t as FpsDrillTarget).set_up(false)
	set_row_light(-1)
	banner("", Color.WHITE)
	if mode == Mode.RACK:
		body.end_override()
	body.lock_movement = false
	if body.weapon != null:
		body.weapon.set_trigger(false)
	for i in 2:
		for r: Node3D in rack_rifles[i]:
			r.visible = i == 0
	hud.briefing.visible = false
	facility.set_door(station, false, false)
	objectives.end()
	go_concourse()
	body.controls_enabled = true
	toast("Rep aborted - try %d forfeited." % day.tries_used(day_id()) if forfeited else "Rep aborted - no try used.")


# --- The rep -----------------------------------------------------------------------------------------------

## Starts a rep from the mark (practice: scored, but uses no try). He is pinned on the mark facing downrange (the
## lab: the reload bay facing the pop-ups).
func start_rep(practice := false) -> void:
	if not practice and day.tries_left(day_id()) <= 0:
		practice = true
	_close_card()
	if objectives.active != station:
		objectives.begin(station, practice)
	objectives.practice = practice
	objectives.untick_from(cfg()["first"])
	if station == &"range":
		objectives.tick(&"booth")
	if not practice:
		visit_try = mini(day.tries_used(day_id()) + 1, Combine.TRIES)
	hud.briefing.visible = false
	if not body.armed:
		body.set_armed(true)
	body.controls_enabled = true
	mode = Mode.REP
	if station == &"lab":
		rep = null
		lab.start(practice, seed_value + reps_done * 101)
		return
	for row in targets:
		for t in row:
			(t as FpsDrillTarget).set_up(false)
	var m := anchor2("start_mark")
	body.pin(Vector3(m.x, 0, m.y), 0.0)
	body.pitch = -0.02
	rep = CombineRangeRep.new(seed_value + reps_done * 101, practice)
	_handle(rep.start())


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"call":
				if int(e["string"]) == 0 and not rep.practice:
					day.begin_rep(day_id())   # the try is spent when the range goes hot, not at the door
				set_row_light(int(e["string"]))
				banner("RANGE IS HOT  -  %d m" % int(e["row_m"]), LIGHT_HOT)
				toast("RO: Range is hot. %d meter targets, ten rounds. Stand by." % int(e["row_m"]))
			"string_start":
				banner("FIRE  -  %d m" % rep.row_m(), LIGHT_ON)
			"pop":
				(targets[int(e["string"])][int(e["slot"])] as FpsDrillTarget).pop(rep.now, rep.life())
			"drop":
				(targets[int(e["string"])][int(e["slot"])] as FpsDrillTarget).set_up(false)
			"string_end":
				objectives.tick(StringName("string_%d" % (int(e["string"]) + 1)))
				toast("String %d: %d / %d hits." % [int(e["string"]) + 1, int(e["hits"]), CombineScoring.RANGE_TARGETS])
				banner("CEASE FIRE", Color(1, 0.8, 0.2))
			"done":
				_finish_rep(rep.raws(), rep.practice)


func _on_target_hit(_headshot: bool, row: int, slot: int) -> void:
	if rep == null or not rep.is_live() or rep.string_index != row:
		return
	var t: FpsDrillTarget = targets[row][slot]
	rep.hit(slot, t.closeness(t.last_hit_pos))


func _finish_rep(raws: Dictionary, practice: bool) -> void:
	set_row_light(-1)
	banner("", Color.WHITE)
	reps_done += 1
	last_reps = day.record_rep(day_id(), raws, practice)
	var mean := 0.0
	for r in last_reps:
		mean += float(r["score"])
	mean /= float(maxi(last_reps.size(), 1))
	facility.notify_npcs(&"player_good_rep" if mean >= GOOD_REP else &"player_bad_rep")
	if facility.jumbotron() != null:
		facility.jumbotron().board.set_rows(day.leaderboard(board_progress()))
	body.weapon.set_trigger(false)
	body.controls_enabled = false
	show_card(last_reps)
	rep_finished.emit(last_reps)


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


## "Back to concourse": off the mark with the rifle, to walk the rear walkway to the OUT gate and its return rack.
func leave_booth() -> void:
	_close_card()
	rep = null
	lab.reset()
	body.unpin()
	body.controls_enabled = true
	mode = Mode.ROAM
	toast(cfg()["leave"])
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Range props -------------------------------------------------------------------------------------------

## The facility's static target plates in the player's lane give way to his pop-ups.
func _hide_lane_props() -> void:
	var node := facility.station_node(&"range")
	var lane_x: float = anchor2("booth_%d" % PLAYER_BOOTH).x
	for n in node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var p := mi.global_position if mi.is_inside_tree() else mi.position
		if absf(p.x - lane_x) < 0.05 and p.y > 0.3 and p.y < 1.6 and p.z < -20.0:
			mi.visible = false


func _build_targets() -> void:
	targets = []
	for i in CombineRangeRep.ROWS_M.size():
		var z := anchor2("target_row_%d" % CombineRangeRep.ROWS_M[i]).y + 0.3
		var row: Array[FpsDrillTarget] = []
		for s in SLOT_X.size():
			var t := FpsDrillTarget.new()
			t.name = "Target%d_%d" % [CombineRangeRep.ROWS_M[i], s]
			t.position = Vector3(SLOT_X[s], TARGET_Y, z)
			add_child(t)
			t.hit.connect(_on_target_hit.bind(i, s))
			row.append(t)
		targets.append(row)


func _lamp(pos: Vector3, size: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.emission_enabled = true
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
	_lamp_color(mi, LIGHT_OFF, false)
	return mi


static func _lamp_color(mi: MeshInstance3D, c: Color, glow: bool) -> void:
	var mat := (mi.mesh as BoxMesh).material as StandardMaterial3D
	mat.albedo_color = c
	mat.emission = c
	mat.emission_energy_multiplier = 2.5 if glow else 0.0


func _build_lights() -> void:
	var lane: Vector2 = anchor2("booth_%d" % PLAYER_BOOTH)
	var line_z: float = anchor2("firing_line").y
	for i in CombineRangeRep.ROWS_M.size():
		var d: int = CombineRangeRep.ROWS_M[i]
		var lamp := _lamp(Vector3(lane.x - 0.5 + i * 0.5, 1.15, line_z + 0.05), Vector3(0.35, 0.22, 0.1))
		lamp.name = "LaneLamp%d" % d
		lane_lamps.append(lamp)
		var l := Label3D.new()
		l.text = "%d" % d
		l.font_size = 28
		l.pixel_size = 0.004
		l.position = lamp.position + Vector3(0, 0.22, 0.06)
		add_child(l)
		var z := anchor2("target_row_%d" % d).y
		var bar := _lamp(Vector3(lane.x, 0.05, z + 0.9), Vector3(4.4, 0.06, 0.25))
		bar.name = "RowBar%d" % d
		row_bars.append(bar)
	hot_beacon = _lamp(Vector3(lane.x, 2.5, line_z + 0.1), Vector3(0.3, 0.3, 0.3))
	hot_beacon.name = "HotBeacon"


## Lights row `i` (0..2) on the booth and downrange; -1 puts them all out (and the range-hot beacon).
func set_row_light(i: int) -> void:
	for k in lane_lamps.size():
		_lamp_color(lane_lamps[k], LIGHT_ON if k == i else LIGHT_OFF, k == i)
		_lamp_color(row_bars[k], LIGHT_ON if k == i else LIGHT_OFF, k == i)
	_lamp_color(hot_beacon, LIGHT_HOT if i >= 0 else LIGHT_OFF, i >= 0)


func active_row() -> int:
	for k in lane_lamps.size():
		if ((lane_lamps[k].mesh as BoxMesh).material as StandardMaterial3D).emission_energy_multiplier > 0.0:
			return k
	return -1


## Rifle props lying across the tops of each built station's two low racks (dark receivers with a magazine).
func _build_rack_rifles() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.09, 0.1)
	mat.roughness = 0.5
	for id in BUILT:
		_rack_props[id] = [[], []]
		_build_station_rack_rifles(id, mat)
	rack_rifles = _rack_props[station]


func _build_station_rack_rifles(id: StringName, mat: StandardMaterial3D) -> void:
	var props: Array = _rack_props[id]
	for i in 2:
		var rack := anchor2("arms_rack" if i == 0 else "return_rack", id)
		for k in RACK_RIFLES:
			var r := Node3D.new()
			r.name = "%sRackRifle%d_%d" % ["" if id == &"range" else String(id).capitalize(), i, k]
			r.position = Vector3(rack.x - 0.75 + k * 0.5, CombineStations.RACK_H + 0.035, rack.y)
			r.rotation = Vector3(0, PI * 0.5, PI * 0.5)   # lying on its side across the rack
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
			props[i].append(r)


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
	mat.emission = Color(1.0, 0.7, 0.1)
	mat.emission_energy_multiplier = 1.6
	cm.material = mat
	_mark.mesh = cm
	_mark.position = Vector3(m.x, 0.03, m.y)
	add_child(_mark)


# --- HUD ---------------------------------------------------------------------------------------------------

func banner(text: String, color: Color) -> void:
	if hud != null:
		hud.banner(text, color)


func toast(text: String, secs := 3.5) -> void:
	if hud != null:
		hud.toast(text, secs)


## The key prompt for where he stands (empty when there is nothing to do; the approach card has its own).
func prompt_text() -> String:
	if ruck.owns():
		return ruck.prompt_text()
	if mode != Mode.ROAM or objectives.active == &"" and in_concourse():
		return ""
	if not body.armed and near_arms_rack():
		return "E  Pick up rifle"
	if body.armed and near_return_rack() and (objectives.active != station or objectives.is_done(cfg()["gate"])):
		return "E  Return rifle"
	if at_mark():
		if not body.armed:
			return "Pick up a rifle at the arms rack first"
		var left := day.tries_left(day_id())
		if left <= 0 or objectives.practice:
			return "E  Practice rep (unscored)"
		return "E  Start rep %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES]
	return ""


## Objective markers: every station's number above its entry in the concourse; inside, the next step's spot.
func marker_list() -> Array:
	var out: Array = []
	if objectives.active == &"":
		for r in CombineObjectives.ROWS:
			var m := facility.anchor(r["id"], "marker")
			if m != null:
				out.append({"id": r["id"], "pos": m.global_position, "badge": r["badge"],
					"state": objectives.marker_state(r["id"])})
		return out
	if ruck.owns():
		return ruck.marker_list()
	var spot: String = cfg()["spots"].get(objectives.current_step(), "")
	if mode == Mode.REP:
		spot = lab.walk_mark() if station == &"lab" else ""   # between the lab's tasks: the next task's mark
	if spot != "" and (mode == Mode.ROAM or mode == Mode.REP):
		var a := anchor2(spot)
		out.append({"id": objectives.current_step(), "pos": Vector3(a.x, 1.7, a.y), "badge": "", "state": "tracked"})
	return out


## Best per scored step ("best 91") from his scored tries, for the steps widget (the Range's strings are string_1..3,
## the Lab's steps are its task ids).
func string_bests() -> Dictionary:
	var out := {}
	var tasks := CombineObjectives.task_defs(station)
	for r in day.runs(day_id()):
		if r["state"] != "done":
			continue
		for i in tasks.size():
			var s := float(r["scores"].get(tasks[i]["task"], -1.0))
			var id := StringName("string_%d" % (i + 1)) if station == &"range" else StringName(tasks[i]["task"])
			if s >= 0.0 and s > float(out.get(id, -1.0)):
				out[id] = s
	for k in out:
		out[k] = "best %d" % roundi(out[k])
	return out


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	hud.tick(delta)
	hud.set_prompt(prompt_text())
	hud.crosshair.visible = body.armed and mode != Mode.CARD and not paused and not body.camera_hold
	_place_mark()
	if mode == Mode.REP and station == &"lab":
		hud.string_label.text = lab.hud_line()
	elif mode == Mode.REP and rep != null:
		hud.string_label.text = "%sSTRING %d/3  -  %d m  -  HITS %d  -  TARGETS %d/%d" % ["PRACTICE  " if rep.practice else "",
			rep.string_index + 1, rep.row_m(), rep.hits(rep.string_index).size(), rep.popped(), CombineScoring.RANGE_TARGETS]
	else:
		hud.string_label.text = ""
	var at := approach_station()
	hud.show_approach(objectives.approach(at) if at != &"" else {}, _e_hold / HOLD_SECS if _e_down else 0.0)
	var markers := marker_list()
	hud.markers.set_markers(markers)
	var me := body.global_position if body.is_inside_tree() else body.position
	if body.camera != null and body.camera.is_inside_tree():
		hud.markers.update_view(body.camera, me)
	_update_checklist(me)


## The glowing mark: the station's start mark, or between the lab's tasks the next task's mark.
func _place_mark() -> void:
	if _mark == null:
		return
	var spot: String = lab.walk_mark() if mode == Mode.REP and station == &"lab" else ""
	var m := anchor2(spot if spot != "" else "start_mark")
	_mark.position = Vector3(m.x, 0.03, m.y)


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
		var bests := string_bests() if not ruck.owns() else ruck.step_bests()
		var title: String = "RUCK TRACK" if ruck.owns() else cfg()["title"]
		if ruck.owns():
			sub = ruck.checklist_sub()
		sig = "steps %s %s %s" % [sub, objectives.step_rows(), bests]
		if sig != _hud_sig:
			hud.checklist.show_steps(title, sub, objectives.step_rows(), bests)
	_hud_sig = sig