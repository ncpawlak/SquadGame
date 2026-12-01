extends SceneTree
## Auto quality: the governor drops to Low only after sustained slow frames, never on a hitch or during warm-up, and the
## settings keep the old saves' quality. Run: godot --headless --path . --script res://tests/quality_governor_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


## Feed `secs` of frames at `fps`; true if a drop was requested at any point.
func _feed(g: QualityGovernor, secs: float, fps: float, active := true) -> bool:
	var dt := 1.0 / fps
	var t := 0.0
	var dropped := false
	while t < secs:
		if g.feed(dt, active):
			dropped = true
		t += dt
	return dropped


func _run() -> void:
	var g := QualityGovernor.new()
	_check(not _feed(g, 30.0, 60.0), "a steady 60 fps never drops")
	g = QualityGovernor.new()
	_check(not _feed(g, 3.0, 20.0), "slow frames during warm-up are ignored")
	g = QualityGovernor.new()
	_check(_feed(g, 10.0, 30.0), "sustained 30 fps drops")
	g = QualityGovernor.new()
	_feed(g, 3.5, 60.0)
	_check(not _feed(g, 1.5, 20.0), "one slow window alone does not drop")
	_check(not _feed(g, 4.0, 60.0), "recovering resets the count")
	g = QualityGovernor.new()
	_feed(g, 3.5, 60.0)
	var hitch := false
	for i in 10:
		hitch = g.feed(0.6) or hitch   # window drags / pauses
	_check(not hitch, "huge frames (hitches) are not counted")
	g = QualityGovernor.new()
	_check(not _feed(g, 20.0, 15.0, false), "inactive frames (paused) are not counted")

	var s := FranchiseSettings.new()
	var back := FranchiseSettings.from_dict(s.to_dict())
	_check(back.viewer_auto_quality == s.viewer_auto_quality, "auto quality round-trips")
	var old := FranchiseSettings.from_dict({"viewer_low_quality": true})
	_check(old.viewer_low_quality and not old.viewer_auto_quality, "an old save with Low keeps Low (auto off)")
	var fresh := FranchiseSettings.from_dict({})
	_check(fresh.viewer_auto_quality == (not OS.has_feature("web")), "no saved quality: Auto on desktop")
	print("quality_governor_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
