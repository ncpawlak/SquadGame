## Combine Center NPCs living out their roles (CombineNpcDirector): warm-up prospects on a mat, waiting prospects in
## pairs, standing and seated scouts, a range officer and OPFOR players limping out. Each NPC carries a label with his
## role and the clip playing now. The player's events fire part way through (a good rep, the player at the scouts'
## table and leaving it, a bad rep), so the frames show the reactions.
##   godot --path . --windowed --script res://tools/shot_combine_npcs.gd -- <out dir, default shots/combine_npcs>
## Writes overview_<t>.png (the whole floor at each capture time) and <role>.png (that group close up, one frame per
## capture time, side by side). Needs a real window (not --headless).
extends SceneTree

const W := 1280
const H := 720
const SHEET_W := 640
const SHEET_H := 360
const STEP := 1.0 / 30.0
## Capture times (s).
const TIMES := [2.0, 6.0, 10.6, 15.0, 22.6, 30.0]
## time (s): [event, active]
const EVENTS := {10.0: [&"player_good_rep", true], 14.0: [&"player_at_table", true], 22.0: [&"player_bad_rep", true],
		28.0: [&"player_at_table", false]}
## role: [group centre for the close-up, kit colour, [position, yaw in degrees] per NPC]
const GROUPS := {
	&"warmup_prospect": [Vector3(-7.5, 0, -1), Color(0.2, 0.45, 0.85),
			[[Vector3(-10, 0, -2), 180], [Vector3(-8, 0, -2.5), 180], [Vector3(-6, 0, -2), 180],
			[Vector3(-9, 0, 0.3), 180], [Vector3(-6.5, 0, 0.3), 180]]],
	&"waiting_prospect": [Vector3(-2, 0, -1.5), Color(0.25, 0.6, 0.35),
			[[Vector3(-3, 0, -2.6), 120], [Vector3(-2.1, 0, -2.2), 260], [Vector3(-2.6, 0, -0.5), 90],
			[Vector3(-1.7, 0, -0.5), 270]]],
	&"standing_scout": [Vector3(2.5, 0, -1.5), Color(0.55, 0.5, 0.4),
			[[Vector3(1.5, 0, -2), 160], [Vector3(2.6, 0, -2.3), 180], [Vector3(3.7, 0, -2), 200]]],
	&"seated_scout": [Vector3(7.5, 0, -1.5), Color(0.3, 0.3, 0.34),
			[[Vector3(6.8, 0, -2.2), 180], [Vector3(8.2, 0, -2.2), 180]]],
	&"range_officer": [Vector3(0.5, 0, 2.5), Color(0.9, 0.5, 0.1), [[Vector3(0.5, 0, 2.5), 200]]],
	&"opfor_out": [Vector3(11.5, 0, -1), Color(0.75, 0.15, 0.15), [[Vector3(9.5, 0, 2), -30], [Vector3(11, 0, 3), -25]]],
}
const ROLE_LABEL := {&"warmup_prospect": "warm-up", &"waiting_prospect": "waiting", &"standing_scout": "scout",
		&"seated_scout": "seated scout", &"range_officer": "range officer", &"opfor_out": "OPFOR out"}

var _cam: Camera3D
var _caption: Label
var _npcs := []    # [model, director, label, role]
var _out := ""


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	_out = ProjectSettings.globalize_path(args[0] if args.size() > 0 else "res://shots/combine_npcs")
	DirAccess.make_dir_recursive_absolute(_out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(W, H))
	_world()
	_props()
	var seed_value := 11
	for role in GROUPS:
		for spot in GROUPS[role][2]:
			_spawn(role, spot[0], spot[1], GROUPS[role][1], seed_value)
			seed_value += 7
	var sheets := {}
	for role in GROUPS:
		sheets[role] = Image.create(SHEET_W * TIMES.size(), SHEET_H, false, Image.FORMAT_RGBA8)
	var t := 0.0
	var fired := []
	for k in TIMES.size():
		while t < float(TIMES[k]) - STEP * 0.5:
			for at in EVENTS:
				if at > t - STEP * 0.5 and at <= t + STEP * 0.5:
					fired.append("%.0fs %s%s" % [at, EVENTS[at][0], "" if EVENTS[at][1] else " (left)"])
					for n in _npcs:
						n[1].notify(EVENTS[at][0], EVENTS[at][1])
			_tick(0.0 if t == 0.0 else STEP)
			t += STEP
		_refresh_labels()
		var cap := "t = %.1f s" % t + ("    events so far: " + ", ".join(fired) if not fired.is_empty() else "")
		_cam.look_at_from_position(Vector3(1.0, 10.0, 10.0), Vector3(1.0, 0.0, -1.0), Vector3.UP)
		_cam.fov = 62.0
		var img := await _grab(cap)
		img.save_png("%s/overview_%02d.png" % [_out, int(t)])
		for role in GROUPS:
			var c: Vector3 = GROUPS[role][0]
			var back := 8.0 if role == &"opfor_out" else 5.0
			_cam.look_at_from_position(c + Vector3(0, 2.6, back), c + Vector3(0, 0.8, 0), Vector3.UP)
			_cam.fov = 50.0
			var shot := await _grab("%s    t = %.1f s" % [ROLE_LABEL[role], t])
			shot.resize(SHEET_W, SHEET_H, Image.INTERPOLATE_BILINEAR)
			sheets[role].blit_rect(shot, Rect2i(0, 0, SHEET_W, SHEET_H), Vector2i(k * SHEET_W, 0))
		print("t = %.1f s: %s" % [t, ", ".join(_npcs.map(func(n): return "%s %s" % [n[3], n[1].current_clip()]))])
	for role in GROUPS:
		sheets[role].save_png("%s/%s.png" % [_out, role])
	print("combine npcs -> %s" % _out)
	quit(0)


func _tick(dt: float) -> void:
	for n in _npcs:
		n[1].step(dt)
		n[0].advance(dt)


func _spawn(role: StringName, pos: Vector3, yaw_deg: float, kit: Color, seed_value: int) -> void:
	var m := GltfSoldierModel.new()
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	m.position = pos
	m.rotation_degrees.y = yaw_deg
	root.add_child(m)
	m.set_outfit(kit, kit.darkened(0.4))
	m.set_driven(true)
	var d := CombineNpcDirector.attach(m, role, seed_value)
	d.manual = true
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.0045
	l.font_size = 40
	l.outline_size = 10
	l.modulate = kit.lightened(0.45)
	l.position = pos + Vector3(0, 2.25, 0)
	root.add_child(l)
	_npcs.append([m, d, l, role])


func _refresh_labels() -> void:
	for n in _npcs:
		var cue: Dictionary = n[1].schedule.current()
		var clip := String(cue.get("clip", ""))
		if cue.get("rate", 1.0) < 0.0:
			clip += " (rev)"
		n[2].text = "%s\n%s" % [ROLE_LABEL[n[3]], clip]
		if n[3] == &"opfor_out":
			n[2].position = n[0].position + Vector3(0, 2.25, 0)


func _grab(caption: String) -> Image:
	_caption.text = caption
	await process_frame
	await process_frame
	await process_frame
	var img := root.get_viewport().get_texture().get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


func _world() -> void:
	_box(Vector3(40, 0.1, 30), Vector3(0, -0.05, 0), Color(0.34, 0.35, 0.37))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.12, 0.16)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	root.add_child(env)
	_cam = Camera3D.new()
	root.add_child(_cam)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	_caption = Label.new()
	_caption.position = Vector2(16, 10)
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_constant_override("outline_size", 8)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_caption)


## Grey-box props: the warm-up mat, a wall to lean on, the scouts' table and chairs, the dead-zone line.
func _props() -> void:
	_box(Vector3(6.5, 0.02, 4.5), Vector3(-8, 0.01, -1), Color(0.2, 0.42, 0.3))
	_box(Vector3(12, 3, 0.3), Vector3(-3, 1.5, -4.2), Color(0.45, 0.46, 0.5))
	_box(Vector3(2.8, 0.06, 0.9), Vector3(7.5, 0.74, -1.4), Color(0.45, 0.33, 0.22))
	for x in [6.4, 8.6]:
		_box(Vector3(0.08, 0.72, 0.8), Vector3(x, 0.36, -1.4), Color(0.3, 0.3, 0.3))
	for x in [6.8, 8.2]:
		_box(Vector3(0.45, 0.45, 0.45), Vector3(x, 0.225, -2.35), Color(0.25, 0.25, 0.28))
	_box(Vector3(4, 0.02, 0.15), Vector3(11.2, 0.01, -1), Color(0.8, 0.2, 0.2))


func _box(size: Vector3, pos: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	mi.position = pos
	root.add_child(mi)
