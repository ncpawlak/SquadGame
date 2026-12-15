class_name CombineLabStation
extends Node3D
## Station 2, the Weapons Lab, run inside CombineRangeSlice (the slice owns the doors, racks, briefing, pause, card and
## board; this node owns the rep). One rep is three tasks back to back (CombineLabRep):
##   RELOAD    pinned on the reload-bay mark facing the pop-ups: three rounds a magazine, the mag runs dry and the reload
##             starts with three green marks on the bar at random spots after its first second; R on each mark in turn
##             (a miss never blocks the next), all three clean is an instant reload. Five reloads.
##   GROUPING  he walks round the U to the bench: three strings of five at the 15 m paper. After each string the trolley
##             runs up the rail, the camera holds on the paper and the group card shows; E sends it back.
##   SWAY      he walks to the barricade and kneels: three 25 m steel plates, one shot each (mockups sway 1-4). RMB
##             aims; holding Shift holds his breath: the ring settles (amber), goes STEADY (green, fire now) and then
##             SHAKES (red) until he is out of breath. A steady hit is full credit, any other hit half, a miss none;
##             the plate rings and swings on a hit.
## The lab prospects clear off to watch once he has a rifle, and go back to their drill when the station is over.

signal finished(raws: Dictionary, practice: bool)

const DAY_ID := &"weapons_lab"
const POPUP_Y := 0.8
const MARK_REACH := 1.2
## Facing (yaw) on each task's mark: the bay faces the pop-ups (-x), the bench and the barricade face downrange (+z).
const FACING := {"reload_bay": PI * 0.5, "bench": PI, "kneel_spot": PI}
## Where the camera holds while the paper is shown, relative to the trolley's near stop.
const REVEAL_EYE := Vector3(0.0, 0.1, -1.05)
const PLATE_SWING := 0.6
const HOLE_R := 0.008
const CALLS := {
	&"reload": "Coach: Reload bay. Three rounds a mag - on the reload, tap R on all three green marks. Five reloads.",
	&"grouping": "Coach: Bench. Five rounds a string at the paper, as tight as you can. Three strings.",
	&"sway": "Coach: Get down behind the barricade. Hold Shift to steady, fire while it's green. Three plates.",
}
const WALKS := {
	&"grouping": "Coach: Good. Round the end to the bench - the glowing mark.",
	&"sway": "Coach: Over to the barricade, on the mark.",
}

var slice: CombineRangeSlice
var rep: CombineLabRep
var popups: Array[FpsDrillTarget] = []
var props: Node3D
var prospects_out := false
## The reload results so far for the pips ("perfect" all three marks, "partial", "fumble" none).
var pips: Array = []
## The plate results so far for the breath card ("steady", "unsteady", "miss").
var plate_pips: Array = []

var _sway_banner := &""

var _trolley_to := 0.0
var _trolley_home := 0.0
var _trolley_speed := 1.0
var _swing := 0.0
var _swing_t := 0.0
var _holes: Array[MeshInstance3D] = []
var _plate_centre := Vector2.ZERO
var _plate_z := 0.0


func setup(p_slice: CombineRangeSlice) -> void:
	slice = p_slice
	name = "WeaponsLab"
	var node := slice.facility.station_node(&"lab")
	props = node.get_node_or_null(CombineLabProps.NAME) if node != null else null
	var home := slice.facility.anchor(&"lab", "trolley_home")
	_trolley_home = home.global_position.z if home != null and home.is_inside_tree() else 30.5
	_trolley_to = _trolley_home
	_trolley_speed = (_trolley_home - CombineLabProps.TROLLEY_NEAR_Z) / CombineLabRep.TROLLEY_SECS
	var plate := slice.facility.anchor(&"lab", "steel_plate")
	var pp := plate.global_position if plate != null and plate.is_inside_tree() else Vector3(-34, CombineStations.LAB_PLATE_Y, 40.5)
	_plate_centre = Vector2(pp.x, CombineStations.LAB_PLATE_Y)
	_plate_z = pp.z
	for i in CombineLabRep.SLOTS:
		var a := slice.anchor2("popup_%d" % i, &"lab")
		var t := FpsDrillTarget.new()
		t.name = "LabPopup%d" % i
		t.position = Vector3(a.x, POPUP_Y, a.y)
		t.rotation.y = PI * 0.5   # its face (+z) toward the bay (+x)
		add_child(t)
		t.hit.connect(_on_popup_hit.bind(i))
		popups.append(t)
	var b := slice.body
	b.shot_fired.connect(_on_shot)
	b.reload_started.connect(_on_reload_started)
	b.reload_tapped.connect(_on_reload_tapped)
	b.reloaded.connect(_on_reloaded)


func trolley() -> Node3D:
	return CombineLabProps.trolley(props) if props != null else null


func paper() -> StaticBody3D:
	return CombineLabProps.paper(props) if props != null else null


func steel() -> StaticBody3D:
	return CombineLabProps.steel(props) if props != null else null


func is_running() -> bool:
	return rep != null and not rep.is_done()


## The rifle may fire: live, and on his mark (not walking between tasks).
func can_fire() -> bool:
	return rep != null and rep.can_fire()


## The mark he should walk to now (between tasks), or "".
func walk_mark() -> String:
	return rep.mark() if rep != null and rep.phase == CombineLabRep.Phase.WALK else ""


## The lab prospects clear off to their watch spots (true) or go back to looping the drill.
func clear_prospects(out: bool) -> void:
	if out == prospects_out:
		return
	prospects_out = out
	var crowd := slice.facility.npc_crowd()
	if crowd != null:
		crowd.set_lab_drill(not out)


# --- Rep ------------------------------------------------------------------------------------------------------

## Starts a rep pinned on the reload-bay mark facing the pop-ups.
func start(practice: bool, seed_v: int) -> void:
	reset()
	clear_prospects(true)
	rep = CombineLabRep.new(seed_v, practice)
	_pin_at("reload_bay")
	_handle(rep.start())


## Puts everything back: pop-ups down, the trolley home, the plate still, the rifle's lab settings off, the HUD hidden.
func reset() -> void:
	rep = null
	pips = []
	plate_pips = []
	_sway_banner = &""
	for t in popups:
		t.set_up(false)
	_set_kit(&"")
	_clear_holes()
	_trolley_to = _trolley_home
	var tr := trolley()
	if tr != null:
		tr.position.z = _trolley_home
	_swing = 0.0
	_swing_t = 0.0
	var pl := CombineLabProps.plate(props) if props != null else null
	if pl != null:
		pl.rotation.x = 0.0
	var b := slice.body
	b.camera_hold = false
	b.hold_kneel = false
	slice.hud.lab.hide_all()


func tick(dt: float) -> void:
	_move_props(dt)
	if rep == null or rep.is_done():
		return
	var b := slice.body
	if rep.phase == CombineLabRep.Phase.WALK and slice.pos2().distance_to(slice.anchor2(rep.mark(), &"lab")) < MARK_REACH:
		_pin_at(rep.mark())
		_handle(rep.arrive())
	if rep.task() == &"sway" and rep.phase in [CombineLabRep.Phase.CALL, CombineLabRep.Phase.LIVE, CombineLabRep.Phase.REST]:
		b.weapon.steady = rep.breathe(dt, breath_held())
		rep.set_aim_error(aim_error())
		_show_sway()
	if rep.task() == &"reload" and b.weapon.reloading:
		slice.hud.lab.show_reload(true, b.weapon.reload_progress(), b.weapon.reload_total, reload_marks(), rep.taps)
	if rep.is_revealing() or rep.reveal_stage() == 0:
		_hold_reveal_camera()
	_handle(rep.advance(dt))


## E during the rep: sends the paper back at the reveal. True when it did something.
func interact() -> bool:
	if rep != null and rep.is_revealing():
		_handle(rep.send_back())
		return true
	return false


## Shift holds his breath. (PilotBody's "breath" input is RMB too, but RMB is the scope here; scripted input's
## "breath" still counts unless it aims as well.)
func breath_held() -> bool:
	var b := slice.body
	if not b.controls_enabled:
		return false
	var st := b.input_state()
	return bool(st.get("sprint", false)) or (bool(st.get("breath", false)) and not bool(st.get("ads", false)))


## What the banner and the breath card's prompt say for the breath phase now: [banner, prompt].
func sway_prompt() -> Array:
	if rep.refilling():
		return ["BREATHE" if rep.breath_phase() != &"out" else "OUT OF BREATH  -  RECOVER",
			"Breathing back in. Hold Shift again when it's back."]
	match rep.breath_phase():
		&"settle":
			return ["SETTLE", "Keep holding Shift. Fire when the ring goes green."]
		&"steady":
			return ["STEADY  -  FIRE", "Fire now. You have about %.1f s of steady left." % rep.steady_left()]
		&"shaking":
			return ["SHAKING", "Let go of Shift and breathe."]
	return ["HOLD SHIFT TO STEADY", "Aim at the plate, then hold Shift."]


func _show_sway() -> void:
	var ph := rep.breath_phase()
	var lines := sway_prompt()
	var how := rep.plate_index == 0 and rep.plates.is_empty()
	slice.hud.lab.show_sway(true, {"phase": ph, "cursor": rep.breath_cursor(), "prompt": lines[1],
		"pips": plate_pips, "how": how})
	if rep.phase != CombineLabRep.Phase.LIVE:
		return
	var key := StringName(lines[0])
	if key != _sway_banner:
		_sway_banner = key
		slice.banner(lines[0], CombineLabHud.phase_color(ph) if ph != &"breathing" else CombineRangeSlice.LIGHT_ON)


## The aim's miss of the 25 m steel's centre on its plane (m), as FpsSwayDrill measures it (the plate faces -z, so the
## plane test runs mirrored).
func aim_error() -> float:
	var b := slice.body
	var o := b.camera.global_position if b.camera.is_inside_tree() else b.position
	var d := b.aim_direction()
	var flip := Vector3(1, 1, -1)
	return FpsSwayDrill.plane_error(o * flip, d * flip, -_plate_z, _plate_centre)


## The HUD's top line for the task running.
func hud_line() -> String:
	if rep == null:
		return ""
	var pre := "PRACTICE  " if rep.practice else ""
	match rep.task():
		&"reload":
			return "%sRELOAD %d/%d  -  MAG %d/%d  -  HITS %d  -  PERFECT %d" % [pre, rep.reloads_done(), FpsReloadDrill.RELOADS,
				slice.body.weapon.ammo, FpsReloadDrill.MAG, rep.reload_hits, rep.perfect]
		&"grouping":
			return "%sGROUP %d/%d  -  %d m  -  SHOTS %d/%d" % [pre, mini(rep.group_index + 1, CombineLabRep.GROUPS),
				CombineLabRep.GROUPS, CombineLabRep.BENCH_M, rep.group_fired, CombineLabRep.GROUP_SHOTS]
		&"sway":
			return "%sPLATE %d/%d  -  %d m  -  RINGS %d" % [pre, mini(rep.plate_index + 1, CombineLabRep.PLATES),
				CombineLabRep.PLATES, CombineLabRep.PLATE_M, rep.plate_rings]
	return ""


func _handle(events: Array[Dictionary]) -> void:
	for e in events:
		match e["type"]:
			"call":
				if int(e["index"]) == 0 and not rep.practice:
					slice.day.begin_rep(DAY_ID)   # the try is spent at the coach's first call, not at the door
				_set_kit(e["task"])
				slice.toast(CALLS.get(e["task"], ""), 4.0)
				slice.banner("STAND BY  -  %s" % String(e["task"]).to_upper(), Color(1, 0.8, 0.2))
			"live":
				slice.banner({&"reload": "RELOAD BAY - GO", &"grouping": "FIRE  -  15 m", &"sway": "HOLD SHIFT TO STEADY"}.get(e["task"], "GO"),
					CombineRangeSlice.LIGHT_ON)
			"pop":
				popups[int(e["slot"])].pop(rep.now, CombineLabRep.RELOAD_LIFE)
			"drop":
				popups[int(e["slot"])].set_up(false)
			"task_end":
				slice.objectives.tick(e["task"])
				_set_kit(&"")
				slice.banner("", Color.WHITE)
				slice.hud.lab.hide_all()
			"walk":
				slice.body.unpin()
				slice.toast(WALKS.get(e["task"], ""), 4.0)
			"group_start":
				_dim_holes()
				slice.banner("FIRE  -  15 m  -  STRING %d" % (int(e["group"]) + 1), CombineRangeSlice.LIGHT_ON)
			"trolley_in":
				slice.banner("CEASE FIRE", Color(1, 0.8, 0.2))
				_trolley_to = CombineLabProps.TROLLEY_NEAR_Z
			"reveal":
				var g := int(e["group"])
				slice.hud.lab.show_group(true, rep.groups[g], rep.groups.slice(0, g), g, rep.group_fired)
				slice.toast("E  Send it back", 3.0)
			"trolley_out":
				slice.hud.lab.show_group(false)
				slice.body.camera_hold = false
				_trolley_to = _trolley_home
			"plate_start":
				_sway_banner = &""
			"plate_end":
				_plate_feedback(e)
			"done":
				var raws := rep.raws()
				var practice := rep.practice
				_set_kit(&"")
				slice.body.hold_kneel = false
				slice.hud.lab.hide_all()
				finished.emit(raws, practice)


## The chip, banner and pip for a plate's shot (mockup sway 4).
func _plate_feedback(e: Dictionary) -> void:
	var kind := "steady" if bool(e["steady"]) else "unsteady" if bool(e["hit"]) else "miss"
	plate_pips.append(kind)
	var shaky: bool = e["phase"] in [&"shaking", &"out"]
	var sub := "Fired in the green. Full credit."
	if kind == "unsteady":
		sub = "Fired while %s. Half credit." % ("shaking" if shaky else "settling")
	elif kind == "miss":
		sub = "Too slow. Fire in the green." if e["phase"] == &"timeout" else "Fire in the green."
	slice.hud.lab.show_shot(kind, sub)
	var col := CombineLabHud.GREEN if kind == "steady" else CombineLabHud.AMBER if kind == "unsteady" else CombineLabHud.RED
	slice.banner({"steady": "STEADY HIT", "unsteady": "UNSTEADY SHOT", "miss": "MISS"}[kind], col)
	_sway_banner = &"shot"


func _pin_at(mark: String) -> void:
	var m := slice.anchor2(mark, &"lab")
	slice.body.pin(Vector3(m.x, 0, m.y), FACING.get(mark, 0.0))
	slice.body.pitch = -0.02


## The rifle and his stance for `task` (&"" back to the slice's range settings: full-auto, no reloads, endless mag, no sway).
## Lab tasks are deliberately semi-auto: each trigger pull is one scored, timed shot.
func _set_kit(task: StringName) -> void:
	var b := slice.body
	var w := b.weapon
	var model := b.actor.model as GltfSoldierModel if b.actor != null else null
	if model != null:
		model.set_meta(&"reload_rate", 1.0)
	b.reload_enabled = task == &"reload"
	w.infinite_reserve = task == &"reload"
	w.mag_limit = FpsReloadDrill.MAG if task == &"reload" else 999
	if w.reloading and task != &"reload":
		w.finish_reload_early()
	w.refill()
	w.fire_mode = &"auto" if task == &"" else &"semi"
	w.sway_mult = FpsSwayDrill.SWAY_MULT if task == &"sway" else 1.0
	w.steady = 1.0
	b.hold_kneel = task == &"sway"


# --- Shots ------------------------------------------------------------------------------------------------------

func _on_shot(result: Dictionary) -> void:
	if rep == null or not rep.is_live():
		return
	var b := slice.body
	match rep.task():
		&"reload":
			rep.reload_shot()
			if b.weapon.ammo <= 0 and not b.weapon.reloading:
				b.weapon.reload()   # the mag runs dry: straight into the reload
		&"grouping":
			var p := paper()
			if p != null and result.get("collider") == p:
				var local := p.to_local(result["position"])
				var off := Vector2(local.x, local.y)
				rep.group_shot(off)
				_add_hole(p, off)
			else:
				rep.group_shot(null)
		&"sway":
			var hit_steel: bool = steel() != null and result.get("collider") == steel()
			var dist := aim_error()
			if hit_steel:
				var at: Vector3 = result["position"]
				dist = Vector2(at.x, at.y).distance_to(_plate_centre)
			_handle(rep.plate_shot(dist, hit_steel))
			if hit_steel:
				_swing = PLATE_SWING
				_swing_t = 0.0
				slice.toast("DING", 1.2)


func _on_popup_hit(_headshot: bool, slot: int) -> void:
	if rep != null and rep.reload_hit(slot):
		popups[slot].set_up(false)


# --- Active reload ------------------------------------------------------------------------------------------------

func _on_reload_started(_dur: float) -> void:
	if rep == null or rep.task() != &"reload" or not rep.is_live():
		return
	var w := slice.body.weapon
	if w.reload_total < CombineLabRep.MIN_RELOAD:
		w.extend_reload(CombineLabRep.MIN_RELOAD - w.reload_total)   # room for the three marks
	rep.reload_start(w.reload_total)
	_sync_clip()


## R during the reload: scored on the next open mark. All three clean is an instant reload.
func _on_reload_tapped(progress: float) -> void:
	if rep == null or not rep.reloading:
		return
	var w := slice.body.weapon
	var hit := rep.reload_tap(progress * w.reload_total)
	if hit.is_empty():
		return
	if rep.taps_done() and rep.clean_taps() == CombineLabRep.TAPS:
		slice.hud.lab.pop_perfect()
		w.finish_reload_early()


func _on_reloaded() -> void:
	if rep == null or not rep.reloading:
		return
	rep.reload_done()
	var last: Array = rep.reload_taps[-1]
	var clean := last.filter(func(q): return float(q) >= 1.0).size()
	pips.append("perfect" if clean == CombineLabRep.TAPS else "partial" if clean > 0 else "fumble")
	slice.hud.lab.set_pips(pips)
	slice.hud.lab.show_reload(false)
	var model := slice.body.actor.model as GltfSoldierModel if slice.body.actor != null else null
	if model != null:
		model.set_meta(&"reload_rate", 1.0)


## The reload's marks as fractions of it, for the bar.
func reload_marks() -> Array:
	var secs := maxf(rep.reload_secs, 0.001) if rep != null else 1.0
	return rep.marks.map(func(m: Vector2): return m / secs) if rep != null else []


## The reload clip plays over the whole reload, so the mag seats as the bar fills.
func _sync_clip() -> void:
	var b := slice.body
	var model := b.actor.model as GltfSoldierModel if b.actor != null else null
	if model == null:
		return
	var clip_secs := reload_clip_length(model)
	if clip_secs > 0.0 and b.weapon.reload_total > 0.0:
		model.set_meta(&"reload_rate", clip_secs / b.weapon.reload_total)   # GltfSoldierModel._rate reads it


static func reload_clip_length(model: GltfSoldierModel) -> float:
	var ap: AnimationPlayer = model.animation_player() if model.has_method(&"animation_player") else null
	if ap == null or not ap.has_animation(&"reload"):
		return 0.0
	return ap.get_animation(&"reload").length


# --- Props ---------------------------------------------------------------------------------------------------------

func _move_props(dt: float) -> void:
	var tr := trolley()
	if tr != null:
		tr.position.z = move_toward(tr.position.z, _trolley_to, _trolley_speed * dt)
	var pl := CombineLabProps.plate(props) if props != null else null
	if pl != null and _swing > 0.0:
		_swing_t += dt
		var amp := _swing * exp(-_swing_t * 2.2)
		pl.rotation.x = amp * sin(_swing_t * 9.0)
		if amp < 0.005:
			_swing = 0.0
			pl.rotation.x = 0.0


## The camera holds square on the paper while the trolley brings it in and while it is shown.
func _hold_reveal_camera() -> void:
	var p := paper()
	var b := slice.body
	if p == null or not b.camera.is_inside_tree() or not p.is_inside_tree():
		return
	var near := Vector3(p.global_position.x, p.global_position.y, CombineLabProps.TROLLEY_NEAR_Z)
	b.camera_hold = true
	b.camera.global_position = near + REVEAL_EYE
	b.camera.look_at(near, Vector3.UP)


func _add_hole(p: StaticBody3D, off: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = HOLE_R
	cm.bottom_radius = HOLE_R
	cm.height = 0.002
	cm.radial_segments = 10
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	mi.position = Vector3(off.x, off.y, 0.012)
	mi.material_override = CombineLabProps.material(Color(0.04, 0.04, 0.04))
	p.add_child(mi)
	_holes.append(mi)


## Earlier strings' holes stay on the paper, greyed, under the new string.
func _dim_holes() -> void:
	for h in _holes:
		h.material_override = CombineLabProps.material(Color(0.45, 0.45, 0.45))


func _clear_holes() -> void:
	for h in _holes:
		if is_instance_valid(h):
			h.queue_free()
	_holes.clear()
