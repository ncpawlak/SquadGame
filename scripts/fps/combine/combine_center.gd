class_name CombineCenter
extends Node3D
## The career Combine Center: the whole Combine 2.0 facility, every station walkable, as the player's created soldier.
## One CombineDay (wrapping the career's Combine) is shared by the station scenes: the Range scene runs the Range, the
## Weapons Lab and the Ruck Track; the Gauntlet, Shoot House and Hill run in their own. Only one is live at a time; at a
## station's entry the Center swaps in the scene that runs it, at the same spot and facing, behind a short fade (the
## facility is the same in every scene, so he never leaves the building).
##
## Leaving: the check-out desk in the concourse (by the spawn). E there opens the check-out card: every drill he never
## ran a scored rep of is simmed to an average-to-below-average mark (CombineDay.sim_untried), then `left` fires and
## the career locks the Combine in (Combine.finalize).

signal left(simmed: Array)

## Station -> the scene that runs it (anything else opens in the Range scene, which also hosts the Lab and Ruck).
static func scene_for(station: StringName) -> GDScript:
	match station:
		&"gauntlet":
			return CombineGauntletSlice
		&"shoot_house":
			return CombineShootHouseSlice
		&"hill":
			return CombineHillSlice
	return CombineRangeSlice


const SCENE_STATIONS: Array[StringName] = [&"range", &"lab", &"ruck", &"gauntlet", &"shoot_house", &"hill"]
const DESK_REACH := 2.0
const FADE_SECS := 0.35
const DESK_PROMPT := "E  Check out  -  leave the Combine"

@export var spawn_npcs := true
@export var seed_value := 2026
## Tests: nothing processes on its own; tick(dt) drives the Center and the live scene.
@export var manual := false

var soldier: Soldier
var combine: Combine
var day: CombineDay
## The live station scene (CombineRangeSlice / CombineGauntletSlice / CombineShootHouseSlice / CombineHillSlice).
var slice: Node3D
var checkout: PanelContainer
var _ui: CanvasLayer
var _fade: ColorRect
var _dim: ColorRect
var _desk: Label3D


func _ready() -> void:
	process_priority = 1   # after the live scene, so the desk prompt isn't overwritten
	set_process(not manual)
	if soldier == null:
		soldier = CombineRangeSlice.default_soldier()
	if combine == null:
		combine = Combine.make(&"marksman", soldier.age)
	day = CombineDay.make(combine, seed_value, "%s. %s" % [soldier.first_name.left(1), soldier.last_name], 12)
	_build_ui()
	open(&"range")


## Swaps in the scene that runs `station` (he keeps his spot and facing when `keep_spot`).
func open(station: StringName, keep_spot := false) -> void:
	var at := Vector3.ZERO
	var yaw := 0.0
	var tracked := -1
	if slice != null:
		at = slice.body.global_position
		yaw = slice.body.yaw
		tracked = slice.objectives.tracked
		remove_child(slice)
		slice.queue_free()
	var s: Node3D = scene_for(station).new()
	s.name = "Station"
	s.set("soldier", soldier)
	s.set("day", day)
	s.set("seed_value", seed_value)
	s.set("spawn_npcs", spawn_npcs)
	s.set("manual", manual)
	s.set("router", route)
	add_child(s)
	slice = s
	if tracked >= 0:
		slice.objectives.tracked = tracked   # the checklist's tracked row is the player's, not the scene's
	slice.objectives.track_next()
	_place_desk_sign()
	slice.body.interact_pressed.connect(_on_interact)
	if keep_spot:
		slice.teleport(Vector2(at.x, at.z), yaw)


## A station scene's router: the station at his approach card runs in another scene. Swapped on the next frame (not
## inside the old scene's own call), then entered as he asked (E: a scored try, Hold E: practice).
func route(station: StringName, practice: bool) -> bool:
	if station not in SCENE_STATIONS:
		return false
	_fade.color.a = 1.0
	_swap.call_deferred(station, practice)
	return true


func _swap(station: StringName, practice: bool) -> void:
	open(station, true)
	slice.approach_enter(practice)
	if manual or not is_inside_tree():
		_fade.color.a = 0.0
	else:
		create_tween().tween_property(_fade, "color:a", 0.0, FADE_SECS)


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if manual and slice != null:
		slice.tick(delta)
	if slice != null and at_desk() and slice.hud.prompt_text() == "":
		slice.hud.set_prompt(DESK_PROMPT)


## In the concourse at the check-out desk, between stations.
func at_desk() -> bool:
	if slice == null or checkout.visible or slice.paused or slice.objectives.active != &"" or not slice.in_concourse():
		return false
	return slice.pos2().distance_to(slice.anchor2("check_in", &"concourse")) < DESK_REACH


func _on_interact() -> void:
	if at_desk():
		show_checkout(true)


# --- Check-out ---------------------------------------------------------------------------------------------

## The check-out card: what leaving now sims, Leave / Keep going.
func show_checkout(on: bool) -> void:
	checkout.visible = on
	_dim.visible = on
	slice.body.controls_enabled = not on
	if on:
		(checkout.get_node("V/Body") as Label).text = checkout_text()
		checkout.reset_size()
		var vp := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1600, 900)
		checkout.position = (vp - checkout.size) * 0.5
	if slice.body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED


func checkout_text() -> String:
	var untried := day.untried_tasks()
	if untried.is_empty():
		return "Every drill is on the board. Check out to lock in your Combine and head to the draft."
	var by := {}
	for t in untried:
		var st: StringName = t["station"]
		if not by.has(st):
			by[st] = []
		by[st].append(t["label"])
	var lines: PackedStringArray = []
	for st in by:
		var all_out: bool = (by[st] as Array).size() == CombineScoring.station_tasks(st).size()
		lines.append("-  %s%s" % [CombineScoring.STATIONS[st]["label"], "" if all_out else "  (%s)" % ", ".join(by[st])])
	return "You haven't run every drill. Leave now and the scouts mark these from the rest of your workout - " + \
		"average to below average for you:\n%s" % "\n".join(lines)


## Check out: the untried drills are simmed and the Combine is handed back to the career.
func leave() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("combine-sim:%d" % seed_value)
	var simmed := day.sim_untried(rng)
	checkout.visible = false
	_dim.visible = false
	if slice != null and slice.body.capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	left.emit(simmed)
	return simmed


# --- UI ----------------------------------------------------------------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "CenterUi"
	_ui.layer = 5
	add_child(_ui)
	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_fade)
	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(0, 0, 0, 0.6)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.visible = false
	_ui.add_child(_dim)
	checkout = PanelContainer.new()
	checkout.name = "Checkout"
	checkout.theme = UiKit.theme()
	checkout.add_theme_stylebox_override("panel", CombineHudKit.card_style(Color(1, 1, 1, 0.14), 22))
	checkout.custom_minimum_size = Vector2(460, 0)
	var v := VBoxContainer.new()
	v.name = "V"
	v.add_theme_constant_override("separation", 10)
	checkout.add_child(v)
	v.add_child(UiKit.display("CHECK OUT", 24, Color.WHITE, true))
	var body_label := UiKit.label("", 15, Color(1, 1, 1, 0.85))
	body_label.name = "Body"
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.custom_minimum_size = Vector2(416, 0)
	v.add_child(body_label)
	var go := UiKit.button("Leave the Combine", func() -> void: leave(), 18)
	go.name = "Leave"
	v.add_child(go)
	var stay := UiKit.button("Keep going", func() -> void: show_checkout(false), 18)
	stay.name = "Stay"
	v.add_child(stay)
	checkout.visible = false
	_ui.add_child(checkout)


## A sign over the check-out desk (each station scene rebuilds the facility, so it's placed on every swap).
func _place_desk_sign() -> void:
	if _desk == null:
		_desk = Label3D.new()
		_desk.name = "CheckOutSign"
		_desk.text = "CHECK OUT\nleave the Combine"
		_desk.font_size = 48
		_desk.pixel_size = 0.0035
		_desk.outline_size = 10
		_desk.modulate = Color(1, 0.8, 0.2)
		_desk.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		add_child(_desk)
	var d := slice.anchor2("check_in", &"concourse") as Vector2
	_desk.position = Vector3(d.x, 2.7, d.y + 1.5)
