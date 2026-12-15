class_name CombineRuckStation
extends Node
## Station 4, the Ruck Track (ENDURANCE, unarmed): one 676 m lap of the perimeter track on PilotBody's real stamina,
## third-person over the shoulder like every Combine 2.0 station. CombineRangeSlice hands the ruck to this controller
## (its approach card, Esc pause / Abort rep, the steps widget, the prompt and markers) whenever the ruck is active.
##
## Flow: approach card E (Hold E practice) -> through the entry, the doors seal, Coach Okafor briefs him -> walk the out
## lane to the toe line, E -> pinned on the line for the 3-2-1 -> GO spends the try (CombineDay ruck sub-station, its own
## 3 tries; the score feeds the Gauntlet's ENDURANCE) -> four corner splits -> the lap ends crossing the line from the
## east -> scout card (Ruck again / Practice / Back to concourse) -> the doors open and he walks the back lane out.
## Three prospects (pacers) run the loop the whole time so he can pace off them.

const ID := &"ruck"
const TOE_REACH := 1.0
const BEAT_SECS := 0.8
const GOOD_REP := 60.0
const BOARD_PROGRESS := 1.0 / 6.0
const COACH := "Coach Okafor"
const SCOUT := "Scout Okafor"
const BRIEFING := "Out lane to the toe line, E. On GO ruck one lap of the perimeter: 676 m, four corners, finish back " + \
	"across this line. Sprinting drains stamina; run it dry and you're gassed until it's back to a quarter. Pace it."
## The prospects running the loop: name, steady pace (m/s), lane offset (m, + outside), start distance (m).
const PACERS := [
	{"name": "Reyes", "pace": 5.6, "offset": 1.6, "d0": 40.0},
	{"name": "Okafor", "pace": 4.9, "offset": -1.4, "d0": 300.0},
	{"name": "Lindqvist", "pace": 5.2, "offset": 0.2, "d0": 520.0},
]
## Pacers run PACER_RUN s then walk PACER_WALK s at PACER_WALK_SPEED (they gas too).
const PACER_RUN := 38.0
const PACER_WALK := 7.0
const PACER_WALK_SPEED := 1.9

enum Mode { OFF, BEAT, ROAM, RUN, CARD, OUT }

var s: CombineRangeSlice
var mode := Mode.OFF
var rep: CombineRuckRep
var card: ScoutCard
var hud: CombineRuckHud
var last_reps: Array[Dictionary] = []
var visit_try := 0
## Fastest finished split time per corner (index 0..3, 4 = finish) over his scored laps, for the steps widget.
var best_splits := {}
var pacers: Array[Dictionary] = []
var _beat_t := 0.0
var _t := 0.0


static func register() -> void:
	var steps: Array = [
		{"id": &"enter", "text": "Enter the ruck track"},
		{"id": &"toe", "text": "Toe the start line"},
	]
	for i in 4:
		steps.append({"id": StringName("corner_%d" % (i + 1)),
			"text": "Corner %d · %s · %d m" % [i + 1, CombineRuckRep.CORNER_NAMES[i], roundi(CombineRuckRep.corner_dist(i))]})
	steps.append({"id": &"finish", "text": "Finish · %d m" % roundi(CombineRuckRep.lap_length())})
	steps.append({"id": &"exit", "text": "Walk the back lane out"})
	CombineObjectives.register_steps(ID, steps)


func setup(slice: CombineRangeSlice) -> void:
	s = slice
	name = "RuckStation"
	register()
	hud = CombineRuckHud.new()
	hud.visible = false
	s.hud.add_child(hud)
	s.hud.move_child(hud, 0)
	for i in PACERS.size():
		var p: Dictionary = PACERS[i].duplicate()
		p["d"] = float(p["d0"])
		p["t"] = float(i) * 11.0
		p["model"] = _pacer_model(i) if s.spawn_npcs else null
		pacers.append(p)
	_place_pacers(0.0)


## The ruck is the station being run (the slice delegates to it).
func owns() -> bool:
	return mode != Mode.OFF


# --- Geometry --------------------------------------------------------------------------------------------------------

func toe2() -> Vector2:
	return s.anchor2("start_mark", ID)


func at_toe() -> bool:
	var p := s.pos2()
	var t := toe2()
	return absf(p.y - t.y) < TOE_REACH and absf(p.x - t.x) < 2.4


## In the station's two lanes (between the concourse wall and the track).
func in_lanes() -> bool:
	return Rect2(-5, -77, 10, 57).grow(0.2).has_point(s.pos2())


## He walked through the open entry without the approach card's E (counts the same as E).
func walked_in() -> bool:
	var e := s.anchor2("entry_gate", ID)
	return s.pos2().distance_to(e) < 2.5 and (s.pos2() - e).dot(CombineStations.inward(e)) < -0.4


# --- Entry / exit ----------------------------------------------------------------------------------------------------

## Into the ruck lanes past the entry (`step_in`); the doors seal behind him after a beat and the coach briefs him.
## Entering costs nothing: the try is spent at GO.
func enter(practice: bool, step_in := true) -> void:
	practice = practice or s.day.tries_left(ID) <= 0
	s.objectives.begin(ID, practice)
	s.objectives.tick(&"enter")
	s.objectives.track(ID)
	visit_try = mini(s.day.tries_used(ID) + 1, Combine.TRIES)
	s.body.set_armed(false)
	if step_in:
		var e := s.anchor2("entry_gate", ID)
		var into := -CombineStations.inward(e)
		s.teleport(e + into * 2.2, atan2(-into.x, -into.y))
	s.facility.set_door(ID, true, not s.manual)
	s.body.lock_movement = true
	s.body.velocity = Vector3.ZERO
	_beat_t = 0.0
	mode = Mode.BEAT


## Back in the concourse after the back lane: the station is done.
func _walked_out() -> void:
	s.objectives.end()
	mode = Mode.OFF
	hud.hide_lap()
	s.toast("Ruck Track done. Your lap is on the board.")


func interact() -> bool:
	if mode == Mode.ROAM and at_toe():
		start_lap(s.objectives.practice or s.day.tries_left(ID) <= 0)
		return true
	return false


func prompt_text() -> String:
	if mode != Mode.ROAM or not at_toe():
		return ""
	var left := s.day.tries_left(ID)
	if left <= 0 or s.objectives.practice:
		return "E  Practice lap (unscored)"
	return "E  Start lap  -  try %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES]


func marker_list() -> Array:
	var spot := Vector2.INF
	match s.objectives.current_step():
		&"toe":
			spot = toe2()
		&"exit":
			spot = s.anchor2("exit_gate", ID)
	if mode == Mode.RUN and rep != null and rep.is_live():
		var c := rep.next_corner()
		spot = CombineRuckRep.PATH[c + 1]
	if spot == Vector2.INF or mode == Mode.CARD:
		return []
	return [{"id": s.objectives.current_step(), "pos": Vector3(spot.x, 1.7, spot.y), "badge": "", "state": "tracked"}]


func checklist_sub() -> String:
	if s.objectives.practice:
		return "Practice  ·  unscored"
	return "Try %d of %d  ·  door sealed until you finish" % [visit_try, Combine.TRIES]


## Right-hand text per step: this lap's split, else the best scored split.
func step_bests() -> Dictionary:
	var out := {}
	for i in 5:
		var id := StringName("corner_%d" % (i + 1)) if i < 4 else &"finish"
		if rep != null and i < rep.splits.size():
			out[id] = CombineRuckRep.clock(rep.splits[i])
		elif best_splits.has(i):
			out[id] = "best " + CombineRuckRep.clock(best_splits[i])
	return out


func pause_cost() -> String:
	if s.day.is_live(ID):
		return "The lap is live: aborting costs try %d of %d." % [s.day.tries_used(ID), Combine.TRIES]
	if s.objectives.practice:
		return "Practice: nothing is kept."
	return "Free: no try is used until GO."


## Abort rep: free before GO, the try is forfeited after. Back to the concourse.
func abort() -> void:
	var forfeited := s.day.is_live(ID)
	if forfeited:
		s.day.forfeit_rep(ID)
	_close_card()
	rep = null
	s.banner("", Color.WHITE)
	s.body.lock_movement = false
	s.body.controls_enabled = true
	s.hud.briefing.visible = false
	s.facility.set_door(ID, false, false)
	s.objectives.end()
	mode = Mode.OFF
	hud.hide_lap()
	s.go_concourse()
	s.toast("Lap aborted - try %d forfeited." % s.day.tries_used(ID) if forfeited else "Lap aborted - no try used.")


# --- The lap -----------------------------------------------------------------------------------------------------------

## On the toe line: pinned facing the track for the 3-2-1 (practice: scored for the card, no try used).
func start_lap(practice := false) -> void:
	if not practice and s.day.tries_left(ID) <= 0:
		practice = true
	_close_card()
	if s.objectives.active != ID:
		s.objectives.begin(ID, practice)
		s.objectives.tick(&"enter")
	s.objectives.practice = practice
	s.objectives.untick_from(&"corner_1")
	s.objectives.tick(&"toe")
	if not practice:
		visit_try = mini(s.day.tries_used(ID) + 1, Combine.TRIES)
	s.hud.briefing.visible = false
	var t := toe2()
	s.body.set_armed(false)
	s.body.pin(Vector3(t.x, 0, t.y), 0.0)
	s.body.controls_enabled = true
	s.body.revive()   # every lap starts on a full tank
	rep = CombineRuckRep.new(practice)
	mode = Mode.RUN
	_handle(rep.start())


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"count":
				s.banner(str(e["n"]), CombineHudKit.AMBER)
			"go":
				if not rep.practice:
					s.day.begin_rep(ID)   # the try is spent at GO, not at the door
				s.body.unpin()
				s.banner("GO", Color(0.2, 1.0, 0.35))
				s.toast("%s: Go! Pace it - you've got 676 to cover." % COACH, 2.5)
			"split":
				var c := int(e["corner"])
				s.objectives.tick(StringName("corner_%d" % (c + 1)))
				s.banner("", Color.WHITE)
				s.toast("Corner %d · %s   %s" % [c + 1, CombineRuckRep.CORNER_NAMES[c], CombineRuckRep.clock(e["secs"])], 3.0)
			"done":
				_finish()


func _finish() -> void:
	s.banner("", Color.WHITE)
	var practice := rep.practice
	if rep.finished:
		s.objectives.tick(&"finish")
		if not practice:
			for i in rep.splits.size():
				if not best_splits.has(i) or rep.splits[i] < float(best_splits[i]):
					best_splits[i] = rep.splits[i]
	last_reps = s.day.record_rep(ID, rep.raws(), practice)
	var mean := 0.0
	for r in last_reps:
		mean += float(r["score"])
	mean /= float(maxi(last_reps.size(), 1))
	s.facility.notify_npcs(&"player_good_rep" if mean >= GOOD_REP else &"player_bad_rep")
	if s.facility.jumbotron() != null:
		s.facility.jumbotron().board.set_rows(s.day.leaderboard(BOARD_PROGRESS))
	s.body.lock_movement = true
	s.body.velocity = Vector3.ZERO
	s.body.controls_enabled = false
	show_card(last_reps)
	s.rep_finished.emit(last_reps)


func show_card(reps: Array) -> void:
	_close_card()
	card = ScoutCard.new()
	card.name = "ScoutCard"
	card.scout_name = SCOUT
	card.show_practice = true
	s.hud.add_child(card)
	card.show_reps(reps)
	if card.again_button != null:
		card.again_button.text = "Ruck again (%d left)" % card.tries_left
	card.again_pressed.connect(func() -> void: again(false))
	card.practice_pressed.connect(func() -> void: again(true))
	card.concourse_pressed.connect(leave_track)
	mode = Mode.CARD
	if s.body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_card() -> void:
	if card != null:
		card.queue_free()
		card = null


## Ruck again / Practice: back to the toe line for another lap.
func again(practice: bool) -> void:
	s.body.lock_movement = false
	start_lap(practice)
	if s.body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Back to concourse: the doors open and he walks the back lane out.
func leave_track() -> void:
	_close_card()
	rep = null
	s.body.lock_movement = false
	s.body.controls_enabled = true
	s.objectives.tick(&"finish")
	s.facility.set_door(ID, false, not s.manual)
	mode = Mode.OUT
	s.toast("Back lane's open - walk it out to the concourse.")
	if s.body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Per frame -----------------------------------------------------------------------------------------------------

## The slice's tick while it has no station running: walking in through the open entry enters the ruck.
func idle_tick(delta: float) -> void:
	_t += delta
	_place_pacers(delta)
	if s.objectives.active == &"" and walked_in():
		enter(s.day.tries_left(ID) <= 0, false)


## The slice's tick while the ruck is active (after the body stepped).
func tick(delta: float) -> void:
	_t += delta
	_place_pacers(delta)
	match mode:
		Mode.BEAT:
			_beat_t += delta
			if _beat_t >= BEAT_SECS:
				s.body.lock_movement = false
				mode = Mode.ROAM
				s.hud.show_briefing(COACH + ("  ·  practice" if s.objectives.practice else ""), BRIEFING)
		Mode.ROAM:
			if s.hud.briefing.visible and Vector2(s.body.velocity.x, s.body.velocity.z).length() > 0.6:
				s.hud.briefing.visible = false
		Mode.RUN:
			_handle(rep.advance(delta, s.pos2()))
		Mode.OUT:
			if s.in_concourse():
				s.objectives.tick(&"exit")
				_walked_out()
	_update_hud()


func _update_hud() -> void:
	if mode == Mode.OFF or mode == Mode.CARD or (mode != Mode.RUN and rep == null and mode != Mode.ROAM):
		hud.hide_lap()
		return
	if mode == Mode.ROAM and not (at_toe() or s.pos2().y < -60.0):
		hud.hide_lap()
		return
	hud.camera = s.body.camera
	hud.show_lap(lap_state())


## The HUD's state for this frame (see CombineRuckHud).
func lap_state() -> Dictionary:
	var b := s.body
	var flat := Vector2(b.velocity.x, b.velocity.z).length()
	var mv: Dictionary = b.move
	var dist := rep.distance() if rep != null else 0.0
	var corners: Array = []
	for i in 4:
		corners.append(CombineRuckRep.corner_dist(i))
	var tags: Array = []
	for p in pacers:
		var ahead := wrapf(float(p["d"]) - dist, -CombineRuckRep.lap_length() * 0.5, CombineRuckRep.lap_length() * 0.5)
		tags.append({"name": p["name"], "pos": p["pos"], "ahead": ahead})
	return {
		"clock": rep.secs if rep != null else 0.0, "live": rep != null and rep.is_live(), "pace": flat,
		"avg": rep.avg_pace() if rep != null else 0.0, "par": CombineRuckRep.par_pace(),
		"elite": CombineRuckRep.elite_pace(), "top": float(mv.get("sprint", 7.0)) * 1.1, "dist": dist,
		"lap": CombineRuckRep.lap_length(), "corners": corners, "stamina": b.stamina_fraction(), "unlock": 0.25,
		"gassed": b._stamina_locked, "sprinting": b.sprinting, "count": rep.counting() if rep != null else 0,
		"practice": s.objectives.practice, "you": s.pos2(), "pacers": tags,
	}


# --- Pacers ------------------------------------------------------------------------------------------------------------

func _pacer_model(i: int) -> GltfSoldierModel:
	var was_base := GltfSoldierModel.base_body
	var was_loadout := GltfSoldierModel.default_loadout
	GltfSoldierModel.base_body = true
	GltfSoldierModel.default_loadout = null
	var m := GltfSoldierModel.new()
	GltfSoldierModel.base_body = was_base
	GltfSoldierModel.default_loadout = was_loadout
	m.name = "RuckPacer%d" % i
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	s.facility.add_child(m)
	CombineRecruitLook.dress(m, ("ruck_pacer_%d" % i).hash())
	m.set_driven(true)
	return m


## A pacer's speed at his own clock `t`: steady pace with a slow surge, then a walk while he gets his wind back.
static func pacer_speed(pace: float, t: float) -> float:
	var cyc := fposmod(t, PACER_RUN + PACER_WALK)
	if cyc >= PACER_RUN:
		return PACER_WALK_SPEED
	return pace + 0.35 * sin(t * 0.21)


func _place_pacers(delta: float) -> void:
	var lap := CombineRuckRep.lap_length()
	for p in pacers:
		p["t"] = float(p["t"]) + delta
		var v := pacer_speed(float(p["pace"]), float(p["t"]))
		p["d"] = fposmod(float(p["d"]) + v * delta, lap)
		var d := float(p["d"])
		var pos: Vector2 = CombineRuckRep.lap_point(d) + CombineRuckRep.lap_side(d) * float(p["offset"])
		p["pos"] = pos
		var m: GltfSoldierModel = p["model"]
		if m == null:
			continue
		var h := CombineRuckRep.lap_heading(d)
		m.position = Vector3(pos.x, 0, pos.y)
		var want := atan2(-h.x, -h.y)
		m.rotation.y = want if delta <= 0.0 else lerp_angle(m.rotation.y, want, 1.0 - exp(-8.0 * delta))
		m.move_unarmed(v)
		m.advance(delta)
