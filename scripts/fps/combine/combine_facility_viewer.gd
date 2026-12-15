extends Node3D
## Walk the Combine 2.0 grey-box facility. Free-fly camera by default; G drops into walk mode (a 1.8 m capsule with
## gravity, so you feel the gates, walls and the Hill berm at player scale).
## Run: godot --path . res://scenes/fps/combine/combine_facility_viewer.tscn
##   RMB / click  capture mouse (Esc releases)      WASD move, Space/C up/down (fly), Shift sprint
##   G  walk / fly        1-6  jump to a station's gates        0  concourse        T  top-down
##   L  toggle loop paths  H  toggle this help
## NPCs (CombineNpcCrowd) live on every anchor; the player's events go to all of them:
##   B  good rep (player_good_rep)   V  bad rep (player_bad_rep)   J  at the scouts' table / left it (player_at_table)

const FLY_SPEED := 14.0
const WALK_SPEED := 5.0
const SPRINT := 3.0
const GRAVITY := 18.0
const EYE := 1.65
const SENS := 0.0025

var facility: CombineFacility
var camera: Camera3D
var body: CharacterBody3D
var walking := false
var _yaw := 0.0
var _pitch := -0.35
var _help: Label
var _status: Label
var _at_table := false
var _last_event := ""


func _ready() -> void:
	CombineFacility.add_environment(self)
	facility = CombineFacility.create(true, true, true)
	add_child(facility)
	body = CharacterBody3D.new()
	body.name = "Walker"
	body.collision_layer = 0
	body.collision_mask = 1
	body.floor_max_angle = deg_to_rad(40)
	body.floor_snap_length = 0.5
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	body.add_child(cs)
	add_child(body)
	camera = Camera3D.new()
	camera.fov = 75
	camera.far = 600
	add_child(camera)
	camera.make_current()
	_build_hud()
	_go_concourse()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_help = Label.new()
	_help.position = Vector2(14, 10)
	_help.add_theme_font_size_override("font_size", 16)
	_help.add_theme_color_override("font_outline_color", Color.BLACK)
	_help.add_theme_constant_override("outline_size", 4)
	var lines := ["COMBINE CENTER grey-box", "RMB capture mouse  Esc release  WASD move  Space/C up/down  Shift sprint",
		"G walk/fly  0 concourse  T top-down  L loops  H help",
		"NPC events:  B good rep  V bad rep  J at table on/off"]
	var i := 1
	for s in CombineStations.all():
		lines.append("%d  %s%s" % [i, s["title"], "  (rifle)" if s["rifle"] else ""])
		i += 1
	_help.text = "\n".join(lines)
	layer.add_child(_help)
	_status = Label.new()
	_status.anchor_top = 1.0
	_status.anchor_bottom = 1.0
	_status.position = Vector2(14, -34)
	_status.add_theme_font_size_override("font_size", 16)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 4)
	layer.add_child(_status)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * SENS
		_pitch = clampf(_pitch - event.relative.y * SENS, -1.55, 1.55)
	elif event is InputEventKey and event.pressed and not event.echo:
		_on_key(event.keycode)


func _on_key(key: Key) -> void:
	match key:
		KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		KEY_G:
			_set_walking(not walking)
		KEY_L:
			facility.set_loops_visible(not facility.show_loops)
		KEY_H:
			_help.visible = not _help.visible
		KEY_0:
			_go_concourse()
		KEY_B:
			_event(&"player_good_rep", true)
		KEY_V:
			_event(&"player_bad_rep", true)
		KEY_J:
			_at_table = not _at_table
			_event(&"player_at_table", _at_table)
		KEY_T:
			_set_walking(false)
			camera.position = Vector3(6, 210, 0)
			_yaw = 0.0
			_pitch = -1.55
		_:
			var n := int(key) - int(KEY_1)
			var ids := facility.station_ids()
			if n >= 0 and n < ids.size():
				_go_station(ids[n])


## Sends a player event to every NPC director and notes it in the status line.
func _event(event: StringName, active: bool) -> void:
	var n := facility.notify_npcs(event, active)
	_last_event = "%s%s -> %d reacted" % [event, "" if active else " (off)", n]


func _go_concourse() -> void:
	var p := facility.anchor(&"concourse", "player_spawn").global_position
	_place(p, Vector3(0, 0, -20))


## Stand in the concourse in front of a station's gates, looking at its board.
func _go_station(id: StringName) -> void:
	var s := CombineStations.find(id)
	var mid: Vector2 = (s["entry"] + s["exit"]) * 0.5
	var inn := CombineStations.inward(s["entry"])
	var stand := mid + inn * 7.0
	_place(Vector3(stand.x, 0, stand.y), Vector3(mid.x, 1.6, mid.y))


func _place(feet: Vector3, look_at_point: Vector3) -> void:
	body.global_position = feet
	body.velocity = Vector3.ZERO
	camera.position = feet + Vector3(0, EYE if walking else 3.0, 0)
	var d := look_at_point - camera.position
	_yaw = atan2(-d.x, -d.z)
	_pitch = atan2(d.y, Vector2(d.x, d.z).length())


func _set_walking(v: bool) -> void:
	walking = v
	if walking:
		var p := camera.position
		var floor_y := CombineStations.ground_height(p.x, p.z)
		body.global_position = Vector3(p.x, floor_y + 0.1, p.z)
		body.velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	camera.rotation = Vector3(_pitch, _yaw, 0)
	var input := Vector2(Input.get_axis(&"ui_left", &"ui_right"), Input.get_axis(&"ui_up", &"ui_down"))
	input += Vector2(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	input = input.limit_length(1.0)
	var sprint := SPRINT if Input.is_key_pressed(KEY_SHIFT) else 1.0
	var basis_y := Basis(Vector3.UP, _yaw)
	if walking:
		var move := basis_y * Vector3(input.x, 0, input.y) * WALK_SPEED * sprint
		body.velocity.x = move.x
		body.velocity.z = move.z
		body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - GRAVITY * delta
		body.move_and_slide()
		camera.position = body.global_position + Vector3(0, EYE, 0)
	else:
		var up := float(Input.is_key_pressed(KEY_SPACE)) - float(Input.is_key_pressed(KEY_C))
		var move := (camera.global_basis * Vector3(input.x, 0, input.y) + Vector3(0, up, 0)) * FLY_SPEED * sprint
		camera.position += move * delta
	var p := camera.position
	_status.text = "%s   x %.1f  z %.1f  y %.1f   %s" % ["WALK" if walking else "FLY", p.x, p.z, p.y, _where(p)]
	var crowd := facility.npc_crowd()
	if crowd != null:
		var t := crowd.tier_counts()
		_status.text += "   NPCs %d (near %d  5 Hz %d  frozen %d)   %s" % [crowd.count(), t[0], t[1], t[2], _last_event]


func _where(p: Vector3) -> String:
	var flat := Vector2(p.x, p.z)
	if Rect2(-20, -20, 40, 40).has_point(flat):
		return "CONCOURSE"
	for s in CombineStations.all():
		if (s["area"] as Rect2).has_point(flat):
			return s["title"]
	return ""
