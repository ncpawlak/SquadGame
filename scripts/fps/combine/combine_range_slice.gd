class_name CombineRangeSlice
extends Node3D
## Combine 2.0 vertical slice: the Marksmanship Range played end to end in the 3D Combine Center as the player's own
## soldier, over the shoulder (PilotBody). The old first-person drills (scripts/fps/drills) stay as they are; this is a
## separate entry scene.
## Run: godot --path . res://scenes/fps/combine/combine_range_slice.tscn
##   You start in the concourse, unarmed. Walk through the IN 1 gate: the arms rack issues your rifle.
##   Walk behind the firing line to booth 3 (the glowing mark), press E: the RO calls the range hot and the 10 m row
##   pops, then 25 m, then 50 m (SHORT / MEDIUM / LONG accuracy). The scout card follows: Again / Practice / Concourse.
##   Walk the rear walkway to the OUT 1 gate: the return rack takes the rifle. The jumbotron has the live leaderboard.
##   WASD move  Shift sprint  mouse look  RMB aim  LMB fire  Q shoulder  E interact  Esc free the mouse

signal rep_finished(reps: Array)
signal armed_changed(armed: bool)

enum Mode { ROAM, RACK, REP, CARD }

const STATION := &"range"
const PLAYER_BOOTH := 2
const RACK_REACH := 3.2
const MARK_REACH := 1.2
const RACK_CLIP := &"rack_pickup"
## rack_pickup (Mixamo "Picking Up") is 4.1 s: bent over by 1.0 s, hands lowest at the low rack ~1.8-2.2 s, upright
## holding at chest height by 4.0 s. Played at RACK_RATE; the return rack plays it backwards.
const RACK_CLIP_LEN := 4.1
const RACK_RATE := 1.5
const RACK_SECS := RACK_CLIP_LEN / RACK_RATE
## Point of the rack clip (0..1) where the rifle changes hands: the hands-low moment, 2.0 s in (either direction).
const RACK_SWAP := 2.0 / RACK_CLIP_LEN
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
var rep: CombineRangeRep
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

var hud: CanvasLayer
var status_label: Label
var banner_label: Label
var string_label: Label
var prompt_label: Label
var toast_label: Label
var crosshair: Label
var _toast_t := 0.0
var _rack_t := 0.0
var _rack_arming := false
var _rack_swapped := false
var _rack_from := Vector3.ZERO
var _rack_to := Vector3.ZERO
## [arms rack props, return rack props]: rifle props lying on the racks, shown while racked.
var rack_rifles: Array = [[], []]
var _mark: MeshInstance3D
var _clock := 0.0


func _ready() -> void:
	set_process(not manual)
	if soldier == null:
		soldier = default_soldier()
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(false, false, spawn_npcs)
	add_child(facility)
	day = CombineDay.make(Combine.make(&"marksman", soldier.age), seed_value, _player_name(), 12)
	_hide_lane_props()
	_build_targets()
	_build_lights()
	_build_mark()
	_build_rack_rifles()
	_build_body()
	_build_hud()
	var j := facility.attach_jumbotron()
	if j != null:
		j.board.set_rows(day.leaderboard(BOARD_PROGRESS), false)
	_refresh_boards()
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
	_clock += delta
	if body != null and not body.self_driven:
		body.step(delta)
		# At a rack PilotBody sends no aim point, so his (top_level) model would keep its old heading: face the rack.
		body.drive_actor({"aim_pos": pos2() + Vector2(-sin(body.rotation.y), -cos(body.rotation.y)) * 20.0} if mode == Mode.RACK else {})
		body.place_camera()
	match mode:
		Mode.ROAM:
			_roam()
		Mode.RACK:
			_rack(delta)
		Mode.REP:
			_handle(rep.advance(delta))
	_update_hud(delta)


# --- Player ------------------------------------------------------------------------------------------------

func _build_body() -> void:
	body = PilotBody.new()
	body.name = "Player"
	body.self_driven = not manual
	body.capture_mouse = not manual and not DisplayServer.get_name().begins_with("headless")
	body.setup_stats(FpsDrill.standard_stats({Stats.SHORT_ACC: 99, Stats.MEDIUM_ACC: 99, Stats.LONG_ACC: 99}))
	add_child(body)
	CombineKit.dress(body, soldier)
	body.set_weapon_overrides({"semi_only": true, "infinite_mag": true})
	body.fire_gate = func() -> bool: return rep != null and rep.is_live()
	body.set_armed(false)
	body.armed_changed.connect(func(a: bool) -> void: armed_changed.emit(a))


func pos2() -> Vector2:
	var p := body.global_position if body.is_inside_tree() else body.position
	return Vector2(p.x, p.z)


func anchor2(anchor_name: String, id := STATION) -> Vector2:
	var m := facility.anchor(id, anchor_name)
	return Vector2(m.global_position.x, m.global_position.z) if m != null else Vector2.ZERO


## Back to the concourse spawn, unarmed, facing the IN 1 gate.
func go_concourse() -> void:
	var at := anchor2("player_spawn", &"concourse")
	var to := anchor2("entry_gate") - at
	body.unpin()
	_set_armed(false)
	body.spawn(Vector3(at.x, 0, at.y), atan2(-to.x, -to.y))
	mode = Mode.ROAM


## Moves him to `p` (tests and the screenshot tool walk him with this).
func teleport(p: Vector2, yaw := NAN) -> void:
	body.spawn(Vector3(p.x, 0, p.y), body.yaw if is_nan(yaw) else yaw)


func _set_armed(v: bool) -> void:
	body.set_armed(v)
	var g := body.actor.model as GltfSoldierModel if body.actor != null else null
	if g != null and not v:
		g.set_armed(false)   # PilotBody only drops the M4 on the next unarmed gait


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
	if not body.armed and near_arms_rack():
		start_rack(true)
	elif body.armed and near_return_rack():
		start_rack(false)
	elif body.armed and in_concourse():
		_set_armed(false)   # range rifles never leave the range
		toast("Rifle checked back in - range rifles stay on the range.")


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
	_rack_from = body.global_position
	_rack_to = Vector3(stand.x, _rack_from.y, stand.y)
	# Square on to the rack face (yaw too: once armed his body follows yaw).
	body.face(0.0 if rack.y < stand.y else PI)
	body.play_override(RACK_CLIP)
	var g := body.actor.model as GltfSoldierModel if body.actor != null else null
	if g != null and g.animation_player().has_animation(RACK_CLIP):
		g.direct_clip(RACK_CLIP, 0.15, RACK_RATE if arming else -RACK_RATE)
	toast("Rifle issued: standard 50 loadout, semi-auto." if arming else "Rifle returned. Back to the concourse.")


## Where he stands to reach the low rack at `rack` (racks run along x): square on to its face on his side, within its
## length.
static func rack_stand_point(rack: Vector2, from: Vector2) -> Vector2:
	var side := 1.0 if from.y >= rack.y else -1.0
	return Vector2(rack.x + clampf(from.x - rack.x, -0.6, 0.6), rack.y + side * RACK_STAND)


func _rack(delta: float) -> void:
	_rack_t += delta
	body.global_position = _rack_from.lerp(_rack_to, clampf(_rack_t / RACK_STEP, 0.0, 1.0))
	if not _rack_swapped and _rack_t >= RACK_SECS * RACK_SWAP:
		_swap_rack_rifle()
	if _rack_t >= RACK_SECS:
		finish_rack()


func _swap_rack_rifle() -> void:
	_rack_swapped = true
	_set_armed(_rack_arming)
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


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_E:
		if interact():
			get_viewport().set_input_as_handled()


## E: at the glowing mark with a rifle, starts a rep (practice once the tries are used). True when it did something.
func interact() -> bool:
	if mode != Mode.ROAM or not at_mark() or not body.armed:
		return false
	start_rep(day.tries_left(STATION) <= 0)
	return true


# --- The rep -----------------------------------------------------------------------------------------------

## Starts a rep from the booth (practice: scored, but uses no try). He is pinned on the mark facing downrange.
func start_rep(practice := false) -> void:
	if not practice and day.tries_left(STATION) <= 0:
		practice = true
	_close_card()
	for row in targets:
		for t in row:
			(t as FpsDrillTarget).set_up(false)
	var m := anchor2("start_mark")
	if not body.armed:
		_set_armed(true)
	body.pin(Vector3(m.x, 0, m.y), 0.0)
	body.pitch = -0.02
	body.controls_enabled = true
	rep = CombineRangeRep.new(seed_value + reps_done * 101, practice)
	mode = Mode.REP
	_handle(rep.start())


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"call":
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
				toast("String %d: %d / %d hits." % [int(e["string"]) + 1, int(e["hits"]), CombineScoring.RANGE_TARGETS])
				banner("CEASE FIRE", Color(1, 0.8, 0.2))
			"done":
				_finish_rep()


func _on_target_hit(_headshot: bool, row: int, slot: int) -> void:
	if rep == null or not rep.is_live() or rep.string_index != row:
		return
	var t: FpsDrillTarget = targets[row][slot]
	rep.hit(slot, t.closeness(t.last_hit_pos))


func _finish_rep() -> void:
	set_row_light(-1)
	banner("", Color.WHITE)
	reps_done += 1
	var practice := rep.practice
	last_reps = day.record_rep(STATION, rep.raws(), practice)
	var mean := 0.0
	for r in last_reps:
		mean += float(r["score"])
	mean /= float(maxi(last_reps.size(), 1))
	facility.notify_npcs(&"player_good_rep" if mean >= GOOD_REP else &"player_bad_rep")
	_refresh_boards()
	if facility.jumbotron() != null:
		facility.jumbotron().board.set_rows(day.leaderboard(BOARD_PROGRESS))
	body.weapon.set_trigger(false)
	body.controls_enabled = false
	show_card(last_reps)
	rep_finished.emit(last_reps)


func _refresh_boards() -> void:
	facility.set_board(STATION, day.tries_left(STATION), day.station_score(STATION))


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
	body.unpin()
	body.controls_enabled = true
	mode = Mode.ROAM
	toast("Walk the rear walkway to OUT 1 and rack your rifle.")
	if body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- Range props -------------------------------------------------------------------------------------------

## The facility's static target plates in the player's lane give way to his pop-ups.
func _hide_lane_props() -> void:
	var node := facility.station_node(STATION)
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


## Rifle props lying across the tops of the Range's two low racks (dark receivers with a magazine).
func _build_rack_rifles() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.09, 0.1)
	mat.roughness = 0.5
	for i in 2:
		var rack := anchor2("arms_rack" if i == 0 else "return_rack")
		for k in RACK_RIFLES:
			var r := Node3D.new()
			r.name = "RackRifle%d_%d" % [i, k]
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
	mat.emission = Color(1.0, 0.7, 0.1)
	mat.emission_energy_multiplier = 1.6
	cm.material = mat
	_mark.mesh = cm
	_mark.position = Vector3(m.x, 0.03, m.y)
	add_child(_mark)


# --- HUD ---------------------------------------------------------------------------------------------------

func _hud_label(size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(l)
	return l


func _centered(l: Label, top: float, height: float) -> void:
	l.set_anchors_preset(Control.PRESET_TOP_WIDE)
	l.offset_top = top
	l.offset_bottom = top + height
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "Hud"
	add_child(hud)
	status_label = _hud_label(18)
	status_label.position = Vector2(16, 12)
	banner_label = _hud_label(44, LIGHT_HOT)
	_centered(banner_label, 60, 60)
	string_label = _hud_label(20, Color(0.85, 0.9, 1.0))
	_centered(string_label, 120, 30)
	toast_label = _hud_label(20, Color(1, 0.9, 0.6))
	_centered(toast_label, 160, 30)
	prompt_label = _hud_label(24, Color(1, 0.85, 0.2))
	prompt_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	prompt_label.offset_top = -120
	prompt_label.offset_bottom = -84
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var help := _hud_label(14, Color(1, 1, 1, 0.7))
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.offset_left = 16
	help.offset_top = -30
	help.text = "WASD move   Shift sprint   Mouse look   RMB aim   LMB fire   Q shoulder   E interact   Esc mouse"
	crosshair = _hud_label(30)
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.text = "+"
	crosshair.offset_left = -10
	crosshair.offset_top = -22


func banner(text: String, color: Color) -> void:
	if banner_label != null:
		banner_label.text = text
		banner_label.add_theme_color_override("font_color", color)


func toast(text: String, secs := 3.5) -> void:
	if toast_label != null:
		toast_label.text = text
	_toast_t = secs


## The prompt for where he stands (empty when there is nothing to do).
func prompt_text() -> String:
	if mode != Mode.ROAM:
		return ""
	if at_mark():
		if not body.armed:
			return "Pick up a rifle at the IN 1 arms rack first"
		var left := day.tries_left(STATION)
		return "E  Start rep %d of %d" % [Combine.TRIES - left + 1, Combine.TRIES] if left > 0 else "E  Practice rep (no tries left)"
	if in_concourse():
		return "IN 1  Marksmanship Range  -  rifle issued at the gate"
	return ""


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	var best := day.station_score(STATION)
	status_label.text = "1  MARKSMANSHIP RANGE    TRIES %d/%d    BEST %s    %s" % [day.tries_left(STATION), Combine.TRIES,
		"--" if best < 0.0 else "%d" % roundi(best), "ARMED" if body.armed else "UNARMED"]
	prompt_label.text = prompt_text()
	crosshair.visible = body.armed and mode != Mode.CARD
	if mode == Mode.REP and rep != null:
		string_label.text = "%sSTRING %d/3  -  %d m  -  HITS %d  -  TARGETS %d/%d" % ["PRACTICE  " if rep.practice else "",
			rep.string_index + 1, rep.row_m(), rep.hits(rep.string_index).size(), rep.popped(), CombineScoring.RANGE_TARGETS]
	else:
		string_label.text = ""
	_toast_t -= delta
	if _toast_t <= 0.0:
		toast_label.text = ""
