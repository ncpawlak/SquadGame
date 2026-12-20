## Screenshot regression test for the 3D viewer: renders a few fixed scenes through the real viewer (clear weather, match paused
## at the start so nothing moves) and compares them with the stored baselines in tests/baselines/viewer/. The comparison is
## coarse on purpose: both images are shrunk to 160x90 and compared per pixel, so crowd animation and particles never fail it,
## while a missing floor, a black screen, a broken HUD or a moved camera does.
##   compare:  godot --path . --windowed --script res://tests/viewer_regression.gd
##   accept new looks:  godot --path . --windowed --script res://tests/viewer_regression.gd -- update
## Needs a real window (not --headless). A failing scene writes <name>_new.png and <name>_diff.png under user://regression/.
extends SceneTree

const BASE_DIR := "res://tests/baselines/viewer/"
const OUT_DIR := "user://regression/"
const SIZE := Vector2i(1280, 720)
const SAVE_SIZE := Vector2i(640, 360)
const CMP_SIZE := Vector2i(160, 90)
const MEAN_LIMIT := 0.02       # mean absolute difference over all pixels and channels (0..1)
const BAD_PIXEL := 0.2         # a pixel counts as changed above this
const BAD_SHARE_LIMIT := 0.03  # share of changed pixels allowed

var _update := false
var _fail := 0
var _app
var _hub
var _viewer: MatchViewer3D


func _init() -> void:
	MatchViewer3D.live_fire_default = false   # dice (comparable with MatchEngine.simulate); live fire: phase4_watch_tests
	_run.call_deferred()


func _run() -> void:
	_update = OS.get_cmdline_user_args().has("update")
	if DisplayServer.get_name() == "headless":
		print("viewer_regression: needs a real window (not --headless), skipped")
		quit(0)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(SIZE)
	_app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(_app)
	for i in 5:
		await process_frame
	_app.start_franchise(4242, 2)
	while not (_app.screen is Control and _app.screen.has_method("advance")):
		await process_frame
	_hub = _app.screen
	for i in 20:
		await process_frame
	var m := _turf_match()
	await _scene(m, false, "broadcast_high", MatchViewer3D.View.BROADCAST, false)
	await _scene(m, false, "tactical_high", MatchViewer3D.View.TACTICAL, false)
	await _scene(m, false, "follow_high", MatchViewer3D.View.BROADCAST, true)
	await _scene(m, true, "broadcast_low", MatchViewer3D.View.BROADCAST, false)
	print("viewer_regression: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail) + (" (baselines updated)" if _update else ""))
	quit(1 if _fail > 0 else 0)


func _turf_match() -> ScheduledMatch:
	for w in range(1, 40):
		var ms: Array = _hub.season.matches_for_week(w)
		if ms.is_empty() and w > 3:
			break
		for m: ScheduledMatch in ms:
			if m.field().surface == "turf":
				return m
	return _hub.season.matches_for_week(1)[0]


func _clear_seed(m: ScheduledMatch) -> void:
	for s in range(1, 30000):
		m.match_seed = s
		if m.weather().is_clear():
			return


func _scene(m: ScheduledMatch, low: bool, name: String, view: int, follow: bool) -> void:
	_clear_seed(m)
	_hub.season.settings.viewer_auto_quality = false
	_hub.season.settings.viewer_low_quality = low
	_hub.season.settings.viewer_intro = false
	_hub.watch_match(m)
	_viewer = _hub.viewer
	_viewer.paused = true          # before the first frame: no soldier takes a step, so every run shows the same picture
	await process_frame
	for i in 10:
		await process_frame
	if _viewer.intro != null:
		_viewer._end_intro()
	_viewer.set_view(view)
	if follow:
		_viewer.select_soldier(_viewer._best_soldier())
	await _camera_settled()
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	var small := img.duplicate()
	small.resize(SAVE_SIZE.x, SAVE_SIZE.y, Image.INTERPOLATE_LANCZOS)
	_compare(name, small)
	_viewer.queue_free()
	_hub.viewer = null
	_hub._root.visible = true
	await process_frame


## Wait until the camera has stopped moving (it eases toward its shot, in real time) for 90 frames in a row.
func _camera_settled() -> void:
	var cam := _viewer._vp.get_camera_3d()
	var last := Transform3D()
	var still := 0
	for i in 900:
		await process_frame
		if cam.global_transform.is_equal_approx(last):
			still += 1
			if still >= 90:
				return
		else:
			still = 0
			last = cam.global_transform
	for i in 30:
		await process_frame


func _compare(name: String, img: Image) -> void:
	var path := BASE_DIR + name + ".png"
	if _update or not FileAccess.file_exists(path):
		img.save_png(ProjectSettings.globalize_path(path))
		print("  wrote baseline ", name)
		return
	var base := Image.load_from_file(path)
	var a := base.duplicate()
	var b := img.duplicate()
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	a.resize(CMP_SIZE.x, CMP_SIZE.y, Image.INTERPOLATE_BILINEAR)
	b.resize(CMP_SIZE.x, CMP_SIZE.y, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	var bad := 0
	var diff := Image.create(CMP_SIZE.x, CMP_SIZE.y, false, Image.FORMAT_RGB8)
	for y in CMP_SIZE.y:
		for x in CMP_SIZE.x:
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d := (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
			sum += d
			if d > BAD_PIXEL:
				bad += 1
			diff.set_pixel(x, y, Color(d * 4.0, d * 4.0, d * 4.0))
	var mean := sum / float(CMP_SIZE.x * CMP_SIZE.y)
	var share := float(bad) / float(CMP_SIZE.x * CMP_SIZE.y)
	var ok := mean <= MEAN_LIMIT and share <= BAD_SHARE_LIMIT
	print("  %s  %s: mean diff %.4f, changed pixels %.2f%%" % ["ok  " if ok else "FAIL", name, mean, share * 100.0])
	if not ok:
		_fail += 1
		DirAccess.make_dir_recursive_absolute(OUT_DIR)
		img.save_png(OUT_DIR + name + "_new.png")
		diff.save_png(OUT_DIR + name + "_diff.png")
		print("       wrote ", ProjectSettings.globalize_path(OUT_DIR))
