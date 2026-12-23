class_name CombineObjectives
extends RefCounted
## Combine 2.0 facility objectives (HUD mockups 6a-6c): the numbered "COMBINE DAY" checklist, which station is tracked
## (Tab cycles), each station's approach card data, and the live drill steps of the station being run.
##
## Every station is one row with a badge (its number, 1-6 in checklist order) and a scoring station (CombineDay /
## CombineScoring id). Attempts show as used/TRIES; a row is struck through once a scored try is spent and can still be
## improved. A station registers its drill steps with register_steps(id, steps); the Range's and the Lab's are built in.
##   var o := CombineObjectives.new(day)
##   o.rows()            -> [{id, badge, name, sub, used, tries, best, struck, tracked}]
##   o.begin(&"range"); o.tick(&"rifle"); o.step_rows() -> [{id, text, state: "done" / "current" / "todo"}]

const ROWS := [
	{"id": &"range", "badge": "1", "name": "Marksmanship Range", "station": &"range"},
	{"id": &"lab", "badge": "2", "name": "Weapons Lab", "station": &"weapons_lab"},
	{"id": &"gauntlet", "badge": "3", "name": "Gauntlet", "station": &"gauntlet", "tasks": [&"dash", &"cones", &"sled"]},
	{"id": &"ruck", "badge": "4", "name": "Ruck Track", "station": &"ruck", "sub": "Endurance", "tasks": [&"ruck"]},
	{"id": &"shoot_house", "badge": "5", "name": "Shoot House", "station": &"shoot_house"},
	{"id": &"hill", "badge": "6", "name": "Hill", "station": &"hill"},
]
## Minutes a station takes, for the approach card.
const MINUTES := {&"range": 3, &"lab": 4, &"gauntlet": 4, &"ruck": 6, &"shoot_house": 5, &"hill": 6}
## What the approach card says about the station beyond its tasks.
const NOTES := {&"range": "rifle issued inside", &"lab": "rifle issued inside", &"shoot_house": "rifle issued inside",
	&"hill": "rifle issued inside"}
## The check-out kiosk's marker id, and its height over the kiosk's centre.
const CHECK_OUT := &"check_out"
const CHECK_OUT_MARKER_Y := 3.0

## Station id -> its drill steps [{id, text}], in order.
static var _steps := {
	&"range": [
		{"id": &"enter", "text": "Enter the range"},
		{"id": &"rifle", "text": "Pick up a rifle from the rack"},
		{"id": &"booth", "text": "Take booth 3"},
		{"id": &"string_1", "text": "String 1 · 10 m"},
		{"id": &"string_2", "text": "String 2 · 25 m"},
		{"id": &"string_3", "text": "String 3 · 50 m"},
		{"id": &"return", "text": "Return rifle at the exit rack"},
	],
	&"lab": [
		{"id": &"enter", "text": "Enter the lab"},
		{"id": &"rifle", "text": "Pick up a rifle from the rack"},
		{"id": &"reload", "text": "Reload bay · 5 reloads"},
		{"id": &"grouping", "text": "Bench · 15 m groups"},
		{"id": &"sway", "text": "Kneel · 25 m steel"},
		{"id": &"return", "text": "Return rifle at the exit rack"},
	],
}

var day: CombineDay
## Index into ROWS of the tracked station.
var tracked := 0
## The station being run (&"" in the concourse), its practice flag and its steps done.
var active := &""
var practice := false
var _done := {}


func _init(d: CombineDay = null) -> void:
	day = d


static func register_steps(id: StringName, steps: Array) -> void:
	_steps[id] = steps


static func steps_for(id: StringName) -> Array:
	return _steps.get(id, [])


static func row_def(id: StringName) -> Dictionary:
	for r in ROWS:
		if r["id"] == id:
			return r
	return {}


## Task labels of facility station `id` (the ruck row: its ruck task only, a CombineDay sub-station of the Gauntlet).
static func task_defs(id: StringName) -> Array:
	var d := row_def(id)
	var tasks := CombineDay.station_tasks(d.get("station", &""))
	if d.has("tasks"):
		tasks = tasks.filter(func(t: Dictionary) -> bool: return t["task"] in d["tasks"])
	return tasks


## "Short / Med / Long accuracy"-style subtitle: the row's own, or its task labels.
static func subtitle(id: StringName) -> String:
	var d := row_def(id)
	if d.has("sub"):
		return d["sub"]
	return " / ".join(task_defs(id).map(func(t: Dictionary) -> String: return t["label"]))


func used(id: StringName) -> int:
	return day.tries_used(row_def(id).get("station", &"")) if day != null else 0


func best(id: StringName) -> float:
	return day.station_score(row_def(id).get("station", &"")) if day != null else -1.0


func completed(id: StringName) -> bool:
	return used(id) >= 1


func tracked_id() -> StringName:
	return ROWS[tracked]["id"]


func track(id: StringName) -> void:
	for i in ROWS.size():
		if ROWS[i]["id"] == id:
			tracked = i


## Tab: the next station, preferring ones not yet run.
func cycle() -> StringName:
	for k in range(1, ROWS.size() + 1):
		var i := (tracked + k) % ROWS.size()
		if not completed(ROWS[i]["id"]) or k == ROWS.size():
			tracked = i
			break
	return tracked_id()


func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in ROWS.size():
		var d: Dictionary = ROWS[i]
		out.append({"id": d["id"], "badge": d["badge"], "name": d["name"], "sub": subtitle(d["id"]),
			"used": used(d["id"]), "tries": Combine.TRIES, "best": best(d["id"]), "struck": completed(d["id"]),
			"tracked": i == tracked})
	return out


func done_count() -> int:
	var n := 0
	for d in ROWS:
		n += 1 if completed(d["id"]) else 0
	return n


## Every station has a scored try in: what's left is checking out at the kiosk.
func all_done() -> bool:
	return done_count() == ROWS.size()


## The concourse markers: every station's number above its entry and, once all_done(), the tracked CHECK OUT marker
## over the kiosk (so something always points where to go next).
func concourse_markers(facility: CombineFacility) -> Array:
	var out: Array = []
	for r in ROWS:
		var m := facility.anchor(r["id"], "marker")
		if m != null:
			out.append({"id": r["id"], "pos": m.global_position, "badge": r["badge"], "state": marker_state(r["id"])})
	var k := facility.anchor(&"concourse", "check_out")
	if all_done() and k != null:
		out.append({"id": CHECK_OUT, "pos": k.global_position + Vector3(0, CHECK_OUT_MARKER_Y, 0), 		"badge": "",
					"label": "CHECK OUT", "state": "tracked"})
	return out


## Where the concourse checklist measures to: the tracked station's entry gate, or the kiosk once all_done().
func concourse_target(facility: CombineFacility) -> Node3D:
	if all_done():
		return facility.anchor(&"concourse", "check_out")
	return facility.anchor(tracked_id(), "entry_gate")


## "Proj Rd 2-3 · 14th of 32": the projected round range and his place on the overall board.
func footer() -> String:
	if day == null:
		return ""
	var r := day.projected_range()
	var rd := ("Rd %d" % r.x) if r.x == r.y else ("Rd %d-%d" % [r.x, r.y])
	var board := day.leaderboard(maxf(float(done_count()), 1.0) / float(ROWS.size()))
	var place := 0
	for row in board:
		if row["is_player"]:
			place = int(row.get("rank", 0))
	return "Proj %s  ·  %s of %d" % [rd, ordinal(place), board.size()]


static func ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]


## Marker look for station `id`: "done" (green check) once a scored try is in, else "tracked" (amber, with distance) or
## "idle" (small white). A finished station shows its check even while it is still the tracked one.
func marker_state(id: StringName) -> String:
	if completed(id):
		return "done"
	return "tracked" if id == tracked_id() else "idle"


## Tracks the next station not yet run, in checklist order after the tracked one (stays put when all are done).
func track_next() -> StringName:
	if completed(tracked_id()):
		for k in range(1, ROWS.size()):
			var i := (tracked + k) % ROWS.size()
			if not completed(ROWS[i]["id"]):
				tracked = i
				break
	return tracked_id()


## The approach card: {id, badge, name, sub, tasks [labels], runs [{rep, state, scores [0..100 or -1 per task],
## mean, best}], completed, tries_left, practice_only, enter_text, practice_text}.
func approach(id: StringName) -> Dictionary:
	var d := row_def(id)
	var station: StringName = d.get("station", &"")
	var tasks := task_defs(id)
	var runs: Array[Dictionary] = day.runs(station) if day != null else []
	var rows_out: Array = []
	for r in runs:
		var scores: Array = tasks.map(func(t: Dictionary) -> float: return float(r["scores"].get(t["task"], -1.0)))
		rows_out.append({"rep": r["rep"], "state": r["state"], "scores": scores, "mean": r["mean"], "best": r["best"]})
	var left := Combine.TRIES - used(id)
	var sub := subtitle(id)
	if NOTES.has(id):
		sub += "  ·  " + NOTES[id]
	sub += "  ·  ~%d min" % MINUTES.get(id, 3)
	return {
		"id": id, "badge": d.get("badge", ""), "name": d.get("name", ""), "sub": sub,
		"tasks": tasks.map(func(t: Dictionary) -> String: return t["label"]), "runs": rows_out,
		"completed": completed(id), "tries_left": left, "practice_only": left <= 0,
		"enter_text": "" if left <= 0 else "E  Enter  -  uses try %d of %d" % [used(id) + 1, Combine.TRIES],
		"practice_text": ("E  Practice (unscored)" if left <= 0 else "P  Practice (unscored)"),
	}


# --- The station being run -----------------------------------------------------------------------------------

func begin(id: StringName, is_practice := false) -> void:
	active = id
	practice = is_practice
	_done = {}


func end() -> void:
	active = &""
	_done = {}
	track_next()


func is_done(step: StringName) -> bool:
	return _done.has(step)


## Marks `step` (and every step before it) done.
func tick(step: StringName) -> void:
	for s in steps_for(active):
		_done[s["id"]] = true
		if s["id"] == step:
			break


## Un-ticks `step` and every step after it (Again: back to the strings).
func untick_from(step: StringName) -> void:
	var on := false
	for s in steps_for(active):
		on = on or s["id"] == step
		if on:
			_done.erase(s["id"])


func current_step() -> StringName:
	for s in steps_for(active):
		if not _done.has(s["id"]):
			return s["id"]
	return &""


func step_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cur := current_step()
	for s in steps_for(active):
		out.append({"id": s["id"], "text": s["text"],
			"state": "done" if _done.has(s["id"]) else ("current" if s["id"] == cur else "todo")})
	return out
