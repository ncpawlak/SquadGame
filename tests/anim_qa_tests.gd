extends SceneTree
## Animation / movement QA (tools/anim_qa): plays every scenario on the real glTF soldier (player and AI, each base, every
## switch between bases, hits / deaths / round resets from each, live fire, 8-way gait sweeps), checks every frame's pose
## after the IK (limbs in the torso or stretched, one-frame pops, hips vs stance, rifle / body off the shot, the support
## hand off the foregrip, feet under the floor or sliding, state carried into a new round) and fails on any finding not in
## tests/baselines/anim_qa_baseline.json (or one gone more than 1.5x worse than its baseline).
## Tagged anim3d: tools/run-tests.ps1 runs it only when the change touches tools/anim_qa_paths.json's paths.
## Run: godot --headless --path . --script res://tests/anim_qa_tests.gd

const Harness := preload("res://tools/anim_qa/harness.gd")

var _list: Array = []
var _i := 0
var _found: Array = []
var _warm := 0


func _initialize() -> void:
	_list = Harness.Scenarios.all("")
	print("anim_qa_tests: %d scenarios" % _list.size())


func _physics_process(_dt: float) -> bool:
	_warm += 1
	if _warm < 3:
		return false   # the first physics frames have no delta: PilotBody.move_and_slide would not move him
	if _i < _list.size():
		_found.append_array(Harness.check(_list[_i], root))
		_i += 1
		return false
	_finish()
	return true


func _finish() -> void:
	var fresh := Harness.new_findings(_found, Harness.load_baseline())
	var bad := {}
	for f: Dictionary in fresh:
		bad[f["scenario"]] = true
		printerr("  FAIL %s  %s  %s  %s (sev %.1f, %s @ %.2f s)" % [f["scenario"], f["check"], f["bone"], f["detail"],
			f["severity"], f["phase"], f["t"]])
	var fail := 0
	if _list.size() < 400:
		fail += 1
		printerr("  FAIL only %d scenarios (expected 400+)" % _list.size())
	fail += bad.size()
	var passed := _list.size() - bad.size()
	print("anim_qa_tests: %d findings, %d known in the baseline" % [_found.size(), _found.size() - fresh.size()])
	if fail > 0:
		printerr("anim_qa_tests: %d FAILED, %d passed. Report: godot --headless --path . --script res://tools/anim_qa/run.gd"
			% [fail, passed])
		quit(1)
	else:
		print("anim_qa_tests: %d passed" % passed)
		quit(0)
