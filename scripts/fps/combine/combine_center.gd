class_name CombineCenter
extends Node3D
## The career Combine Center: the whole Combine 2.0 facility, every station walkable, as the player's created soldier.
## One CombineDay (wrapping the career's Combine) is shared by the station scenes: the Range scene runs the Range, the
## Weapons Lab and the Ruck Track; the Gauntlet, Shoot House and Hill run in their own. Only one is live at a time; at a
## station's entry the Center swaps in the scene that runs it, at the same spot and facing, behind a short fade (the
## facility is the same in every scene, so he never leaves the building).
##
## Leaving: the check-out kiosk in the middle of the concourse (a square of four desks under a big amber icon). E at any
## of its desks opens the check-out card: every drill he never ran a scored rep of is simmed to an
## average-to-below-average mark (CombineDay.sim_untried), then `left` fires and the career locks the Combine in
## (Combine.finalize). Once every drill has a scored try in, a banner and the tracked CHECK OUT marker send him there.
##
## Stamina is unlimited everywhere but the Ruck Track and the Gauntlet (TIRING_STATIONS), so he can run between drills.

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
## How far out from the kiosk's counters (m) he can talk to the staff.
const DESK_REACH := 1.6
## Stations whose drills run on his stamina; everywhere else it stays full.
const TIRING_STATIONS: Array[StringName] = [&"gauntlet", &"ruck"]
## The check-out icon: height over the kiosk (m), its size (m) and bob (m, cycles/s).
const ICON_Y := 6.0
const ICON_SIZE := 2.4
const ICON_BOB := Vector2(0.25, 0.4)
const ALL_DONE_BANNER := "EVERY DRILL ON THE BOARD"
const ALL_DONE_TOAST := "Head to the CHECK OUT kiosk in the middle of the concourse"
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
var _icon: Sprite3D
var _clock := 0.0
## all_done() was already true (the banner shows once, when the last drill goes on the board).
var _was_all_done := false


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
	_was_all_done = slice.objectives.all_done()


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
	_place_icon()
	slice.body.interact_pressed.connect(_on_interact)
	if keep_spot:
		slice.teleport(Vector2(at.x, at.z), yaw)


## A station scene's router: the station at his approach card runs in another scene. Swapped on the next frame (not
## inside the old scene's own call), then entered as he asked (E: a scored try, P: practice).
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
	_clock += delta
	if manual and slice != null:
		slice.tick(delta)
	if slice == null:
		return
	_refill_stamina()
	_check_all_done()
	if _icon != null:
		_icon.position.y = ICON_Y + sin(_clock * TAU * ICON_BOB.y) * ICON_BOB.x
	if at_desk() and slice.hud.prompt_text() == "":
		slice.hud.set_prompt(DESK_PROMPT)


## Off the Ruck Track and the Gauntlet his stamina never runs down (he can run everywhere between and inside drills).
func _refill_stamina() -> void:
	if slice.objectives.active in TIRING_STATIONS:
		return
	var b = slice.body
	b.stamina = float(b.move["stamina_max"])
	b._stamina_locked = false


## The moment the last drill goes on the board: tell him where to go next.
func _check_all_done() -> void:
	var done: bool = slice.objectives.all_done()
	if done and not _was_all_done:
		slice.banner(ALL_DONE_BANNER, UiKit.GOOD)
		slice.toast(ALL_DONE_TOAST, 6.0)
	_was_all_done = done


## In the concourse at the check-out kiosk (at any of its four desks), between stations.
func at_desk() -> bool:
	if slice == null or checkout.visible or slice.paused or slice.objectives.active != &"" or not slice.in_concourse():
		return false
	var d: Vector2 = slice.pos2() - slice.anchor2("check_out", &"concourse")
	return maxf(absf(d.x), absf(d.y)) < CombineStations.KIOSK_HALF + DESK_REACH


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


## The big amber check-out icon floating over the kiosk (each station scene rebuilds the facility, so it's placed on
## every swap). Billboarded and unshaded so it reads from anywhere in the concourse.
func _place_icon() -> void:
	if _icon == null:
		_icon = Sprite3D.new()
		_icon.name = "CheckOutIcon"
		_icon.texture = icon_texture()
		_icon.pixel_size = ICON_SIZE / float(_icon.texture.get_width())
		_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_icon.shaded = false
		add_child(_icon)
	var k := slice.anchor2("check_out", &"concourse") as Vector2
	_icon.position = Vector3(k.x, ICON_Y, k.y)


## A procedural icon: an amber disc in a dark ring with a white check mark.
static func icon_texture(px := 128) -> ImageTexture:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var c := Vector2(px, px) * 0.5
	var r := px * 0.5 - 2.0
	var amber := Color("#f5a524")
	var a := Vector2(px * 0.27, px * 0.52)
	var b := Vector2(px * 0.43, px * 0.68)
	var e := Vector2(px * 0.74, px * 0.33)
	var w := px * 0.075
	for y in px:
		for x in px:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(c)
			if d > r:
				continue
			var col := amber if d < r - px * 0.06 else Color(0.1, 0.08, 0.05)
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < w \
					or Geometry2D.get_closest_point_to_segment(p, b, e).distance_to(p) < w:
				col = Color.WHITE
			col.a = clampf(r - d, 0.0, 1.0)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)
