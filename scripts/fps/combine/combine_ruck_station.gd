class_name CombineRuckStation
extends Node
## Station 4, the Ruck Track (ENDURANCE, unarmed): one 676 m lap of the perimeter track on PilotBody's real stamina,
## third-person over the shoulder like every Combine 2.0 station. CombineRangeSlice hands the ruck to this controller
## (its approach card, Esc pause / Abort rep, the steps widget, the prompt and markers) whenever the ruck is active.
##
## Flow: approach card E (P practice) -> through the entry, the doors seal, Coach Okafor briefs him -> walk the out
## lane to the toe line, E -> pinned on the line for the 3-2-1 -> GO spends the try (CombineDay ruck sub-station, its own
## 3 tries; the score feeds the Gauntlet's ENDURANCE) -> four corner splits -> the lap ends crossing the line from the
## east -> scout card (Ruck again / Practice / Back to concourse) -> the doors open and he walks the back lane out.
## Three prospects (pacers) run the loop the whole time so he can pace off them.
##
## Second wind (like the reload drill's green zone): a green band at a random spot on the stamina meter, seeded per lap.
## Interact (E / pad A) while his stamina is inside it: WIND_SECS of sprinting that drains nothing. Out of it: a miss,
## WIND_COOLDOWN before the next press counts; after a second wind the band is dark for WIND_REARM. Either way it then
## comes back at a new random spot, where his tank is heading (and a band he has passed and turned away from moves).

const ID := &"ruck"
const TOE_REACH := 1.0
const BEAT_SECS := 0.8
const GOOD_REP := 60.0
const BOARD_PROGRESS := 1.0 / 6.0
const COACH := "Coach Okafor"
const SCOUT := "Scout Okafor"
const BRIEFING := "Out lane to the toe line, E. On GO ruck one lap of the perimeter: 676 m, four corners, finish back " + \
	"across this line. Sprinting drains stamina; run it dry and you're gassed until it's back to a quarter. " + \
	"Hit E (pad A) while your stamina is in the green: a 3 s second wind, sprinting free. Miss and it moves."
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
## The second wind: seconds of free sprint, the band's width and the span it is rolled in (stamina fraction), the
## cooldown after a miss and how long the HUD flashes the result.
const WIND_SECS := 3.0
const WIND_WIDTH := 0.14
const WIND_SPAN := Vector2(0.08, 0.66)
const WIND_COOLDOWN := 2.0
const WIND_FLASH := 0.8
## After a second wind runs out the band is dark this long (so hits can't chain into a whole lap of sprinting).
const WIND_REARM := 4.0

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
## The second wind band (stamina fraction lo, hi), the free-sprint and miss-cooldown clocks, this lap's tally.
var wind := Vector2(0.3, 0.42)
var wind_t := 0.0
var wind_cd := 0.0
var wind_hits := 0
var wind_misses := 0
var wind_rng := RandomNumberGenerator.new()
var wind_rearm := WIND_REARM
var _wind_hold := 0.0
var _wind_flash := 0.0
var _wind_last_hit := false
var _laps := 0
var _field_times: Array[float] = []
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
	s.body.velocity = Vector3.ZERO
	if s.objectives.completed(ID):
		s.teleport(toe2(), 0.0)   # another go: straight to the toe line, ready for E
		s.body.lock_movement = false
		mode = Mode.ROAM
		return
	s.body.lock_movement = true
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
	if mode == Mode.RUN and rep != null and rep.is_live():
		second_wind()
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
	_laps += 1
	reset_wind(("ruck_wind_%d_%d" % [_laps, s.day.tries_used(ID)]).hash())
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

## The slice's tick while it has no station running (the pacers keep lapping).
func idle_tick(delta: float) -> void:
	_t += delta
	_place_pacers(delta)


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
			_tick_wind(delta)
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


## The other prospects' lap times at this Combine (CombineField.ruck_times, fastest first): what his projected time is
## judged against.
func field_times() -> Array[float]:
	if _field_times.is_empty() and s.day != null and s.day.field != null:
		_field_times = s.day.field.ruck_times()
	return _field_times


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
		"avg": rep.avg_pace() if rep != null else 0.0, "proj": rep.projected_secs() if rep != null else 0.0,
		"field": field_times(), "top": float(mv.get("sprint", 7.0)) * 1.1, "dist": dist,
		"lap": CombineRuckRep.lap_length(), "corners": corners, "stamina": b.stamina_fraction(), "unlock": 0.25,
		"gassed": b._stamina_locked, "sprinting": b.sprinting, "count": rep.counting() if rep != null else 0,
		"practice": s.objectives.practice, "you": s.pos2(), "pacers": tags,
		"wind": wind, "wind_t": wind_t, "wind_secs": WIND_SECS, "wind_cd": wind_cd,
		"wind_flash": _wind_flash / WIND_FLASH, "wind_hit": _wind_last_hit, "wind_key": "E / A",
	}


# --- Second wind ---------------------------------------------------------------------------------------------------

## A fresh lap: the band's rng is seeded for this lap and the first band rolled.
func reset_wind(seed_value: int) -> void:
	wind_rng.seed = seed_value
	wind_t = 0.0
	wind_cd = 0.0
	wind_hits = 0
	wind_misses = 0
	_wind_flash = 0.0
	wind = roll_wind(wind_rng, -1.0)


## A random band (lo, hi) inside WIND_SPAN that his tank is heading for from `at` (his stamina; < 0 anywhere): `trend`
## -1 draining (below him, if there is room), +1 refilling (above him, if there is room), 0 gassed or out of room (low,
## under the 25% unlock a gassed tank refills to).
static func roll_wind(rng: RandomNumberGenerator, at: float, trend := -1) -> Vector2:
	var lo_min := WIND_SPAN.x
	var lo_max := WIND_SPAN.y - WIND_WIDTH
	if at >= 0.0 and trend < 0:
		lo_max = minf(lo_max, at - WIND_WIDTH * 1.25)
	elif at >= 0.0 and trend > 0:
		lo_min = maxf(lo_min, at + WIND_WIDTH * 0.25)
	if at >= 0.0 and (trend == 0 or lo_max < lo_min + 0.02):
		lo_min = WIND_SPAN.x
		lo_max = WIND_SPAN.x + 0.04
	var lo := rng.randf_range(lo_min, lo_max)
	return Vector2(lo, lo + WIND_WIDTH)


## Interact on a live lap: a hit inside the band is WIND_SECS of free sprint; a press outside it is a miss and a
## WIND_COOLDOWN. Presses during the second wind, the re-arm or the cooldown do nothing. Returns whether it was a hit.
func second_wind() -> bool:
	if wind_t > 0.0 or wind_cd > 0.0:
		return false
	var f := s.body.stamina_fraction()
	var hit := f >= wind.x and f <= wind.y
	if hit:
		wind_t = WIND_SECS
		_wind_hold = s.body.stamina
		_hold_stamina()
		wind_hits += 1
	else:
		wind_cd = WIND_COOLDOWN
		wind_misses += 1
	_wind_last_hit = hit
	_wind_flash = WIND_FLASH
	return hit


## During the second wind his tank stays where he hit it and the gassed lock is off (PilotBody drains a step at a time;
## this runs after each step).
func _hold_stamina() -> void:
	s.body.stamina = maxf(s.body.stamina, _wind_hold)
	s.body._stamina_locked = false


## Where his tank is going: -1 sprinting it down, +1 refilling, 0 gassed.
func _trend() -> int:
	if s.body._stamina_locked:
		return 0
	return -1 if s.body.sprinting else 1


func _tick_wind(delta: float) -> void:
	if wind_cd > 0.0:
		wind_cd = maxf(0.0, wind_cd - delta)
		if wind_cd <= 0.0:
			wind = roll_wind(wind_rng, s.body.stamina_fraction(), _trend())
	elif wind_t <= 0.0:
		# A band he has gone past and is heading away from moves to where he is going.
		var f := s.body.stamina_fraction()
		var tr := _trend()
		if (tr < 0 and f < wind.x) or (tr > 0 and f > wind.y):
			wind = roll_wind(wind_rng, f, tr)
	_wind_flash = maxf(0.0, _wind_flash - delta)
	if wind_t > 0.0:
		_hold_stamina()
		wind_t = maxf(0.0, wind_t - delta)
		if wind_t <= 0.0:
			wind_cd = wind_rearm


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
