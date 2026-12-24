extends SceneTree
## Animation QA visual pass (tools/anim_qa): frame-by-frame sheets of the worst findings for a person or an agent to look
## at. It replays each finding's scenario on the real soldier and renders the 12 frames around the bad frame (6 before,
## the bad one framed red, 5 after) from the side, the front and three-quarters. It writes <out>/<n>_<scenario>.png and
## <out>/index.md, listing each sheet's finding.
##   godot --path . --windowed --fixed-fps 60 --script res://tools/anim_qa/shots.gd -- --findings=<run dir>/findings.json
##     [--out=<run dir>/shots] [--top=12] [--scenarios=ai/crouch!hit,player/sprint>reload]
## Clip mode: plays one whole scenario from three-quarters, for --write-movie (tools/anim-qa.ps1 makes the clips this way):
##   godot --path . --windowed --fixed-fps 60 --write-movie clip.avi --script res://tools/anim_qa/shots.gd -- --clip=<id>
## Needs a real window (not --headless): the GL Compatibility renderer draws nothing headless.

const Harness := preload("res://tools/anim_qa/harness.gd")
const Rig := preload("res://tools/anim_qa/rig.gd")
const AiDriver := preload("res://tools/anim_qa/ai_driver.gd")
const PlayerDriver := preload("res://tools/anim_qa/player_driver.gd")

const W := 260
const H := 340
const BEFORE := 6
const AFTER := 5
## Camera offsets from his hips, in his own frame (he faces -Z): side (his right), front, three-quarters front-left.
const VIEWS := {"side": Vector3(3.2, 0.3, 0), "front": Vector3(0, 0.3, -3.2), "three_quarter": Vector3(-2.3, 0.6, -2.3)}

var _cam: Camera3D
var _out := ""
var _fresh := {}   # keys of findings not in the baseline


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var findings_path := ""
	var top := 12
	var only := ""
	var clip := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--findings="):
			findings_path = a.trim_prefix("--findings=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--top="):
			top = int(a.trim_prefix("--top="))
		elif a.begins_with("--scenarios="):
			only = a.trim_prefix("--scenarios=")
		elif a.begins_with("--clip="):
			clip = a.trim_prefix("--clip=")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(W * 2, H * 2) if clip != "" else Vector2i(W, H))
	_world()
	for i in 3:
		await process_frame   # PilotBody.move_and_slide needs a physics delta
	if clip != "":
		await _clip(clip)
		quit(0)
		return
	if _out == "":
		_out = findings_path.get_base_dir().path_join("shots") if findings_path != "" else "res://results/anim_qa/shots"
	if not _out.begins_with("res://") and not _out.is_absolute_path():
		_out = "res://" + _out
	_out = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(_out)
	var picks := _pick(findings_path, top, only)
	var index := "# Animation QA frame sheets\n\nRows: side, front, three-quarters. Columns: the %d frames (1/60 s) around " % [BEFORE + AFTER + 1]
	index += "the finding's worst frame, which is framed in red.\n\n"
	var n := 0
	for f: Dictionary in picks:
		n += 1
		var file := "%02d_%s.png" % [n, String(f["scenario"]).replace("/", "_").replace(">", "-to-").replace("!", "-on-")]
		await _sheet(f, _out.path_join(file))
		index += "## %d. %s%s\n\n%s %s: %s (severity %.1f, %s @ %.2f s, clip %s)\n\n![](%s)\n\n" % [n, f["scenario"],
			" (NEW)" if _fresh.has(f.get("key", "")) else "", f["check"],
			f["bone"], f["detail"], f["severity"], f["phase"], f["t"], f["clip"], file]
		print("shots: %s" % file)
	var fa := FileAccess.open(_out.path_join("index.md"), FileAccess.WRITE)
	fa.store_string(index)
	print("shots: %d sheets -> %s" % [picks.size(), _out])
	quit(0)


## The worst finding of each of the `top` worst scenarios (or of the named ones).
func _pick(path: String, top: int, only: String) -> Array:
	var all: Array = []
	var fresh := _fresh
	if path != "" and FileAccess.file_exists(path):
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		all = d["findings"]
		for k: String in d.get("new", []):
			fresh[k] = true
	# New findings (not in the baseline) first, each part still worst first.
	all = all.filter(func(f: Dictionary) -> bool: return fresh.has(f["key"])) \
		+ all.filter(func(f: Dictionary) -> bool: return not fresh.has(f["key"]))
	var want := only.split(",", false)
	var seen := {}
	var out := []
	for f: Dictionary in all:
		var sc := String(f["scenario"])
		if seen.has(sc) or (not want.is_empty() and not want.has(sc)):
			continue
		seen[sc] = true
		out.append(f)
		if want.is_empty() and out.size() >= top:
			break
	for sc in want:   # asked for but no finding: sheet its first switch
		if not seen.has(sc):
			out.append({"scenario": sc, "check": "-", "bone": "-", "detail": "no finding", "severity": 0.0, "phase": "-",
				"t": 0.0, "clip": "-", "frame": int(1.2 / Rig.DT)})
	return out


func _scenario(id: String) -> Dictionary:
	for sc: Dictionary in Harness.Scenarios.all(id):
		if sc["id"] == id:
			return sc
	return {}


func _driver(sc: Dictionary):
	var rig = Rig.player(root) if sc["who"] == "player" else Rig.ai(root)
	var drv = PlayerDriver.new(rig) if sc["who"] == "player" else AiDriver.new(rig)
	drv.start(sc["phases"])
	return drv


func _sheet(f: Dictionary, file: String) -> void:
	var sc := _scenario(f["scenario"])
	if sc.is_empty():
		printerr("shots: no scenario ", f["scenario"])
		return
	var drv = _driver(sc)
	var bad := int(f["frame"])
	var first := maxi(bad - BEFORE, 0)
	var cols := BEFORE + AFTER + 1
	var sheet := Image.create(W * cols, H * VIEWS.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.05, 0.05, 0.07))
	while drv.rig.frames.size() < first and drv.tick():
		pass
	for c in cols:
		if not drv.tick():
			break
		var r := 0
		for v: String in VIEWS:
			_aim(drv.rig, VIEWS[v])
			var img := await _grab()
			sheet.blit_rect(img, Rect2i(0, 0, mini(img.get_width(), W), mini(img.get_height(), H)), Vector2i(c * W, r * H))
			if first + c == bad:
				_frame_rect(sheet, Rect2i(c * W, r * H, W, H), Color(1, 0.15, 0.1))
			r += 1
	sheet.save_png(file)
	drv.rig.free_all()
	await process_frame


func _clip(id: String) -> void:
	var sc := _scenario(id)
	if sc.is_empty():
		printerr("shots: no scenario ", id)
		return
	var drv = _driver(sc)
	while drv.tick():
		_aim(drv.rig, VIEWS["three_quarter"])
		await process_frame
	drv.rig.free_all()


## Puts the camera at `off` (his frame) from his hips, looking at them.
func _aim(rig, off: Vector3) -> void:
	var hips: Vector3 = rig.skel.global_transform * rig.skel.get_bone_global_pose(rig.skel.find_bone("mixamorig_Hips")).origin
	var at := Vector3(hips.x, 0.95, hips.z)
	var basis := Basis(Vector3.UP, rig.actor.global_rotation.y)
	_cam.look_at_from_position(at + basis * off, at, Vector3.UP)


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _frame_rect(img: Image, r: Rect2i, col: Color) -> void:
	for k in 3:
		for x in range(r.position.x, r.end.x):
			img.set_pixel(x, r.position.y + k, col)
			img.set_pixel(x, r.end.y - 1 - k, col)
		for y in range(r.position.y, r.end.y):
			img.set_pixel(r.position.x + k, y, col)
			img.set_pixel(r.end.x - 1 - k, y, col)


## A grey floor with a 0.5 m grid (feet sliding or sinking show against it), a sun and a dark sky.
func _world() -> void:
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	img.fill(Color(0.34, 0.36, 0.38))
	for i in 256:
		for k in 4:
			img.set_pixel(k, i, Color(0.9, 0.9, 0.9))
			img.set_pixel(i, k, Color(0.9, 0.9, 0.9))
	img.generate_mipmaps()
	var floor_mesh := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(80, 80)
	floor_mesh.mesh = pl
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = ImageTexture.create_from_image(img)
	fm.uv1_scale = Vector3(160, 160, 1)
	floor_mesh.material_override = fm
	root.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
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
	_cam.fov = 40.0
	root.add_child(_cam)
	_cam.make_current()
