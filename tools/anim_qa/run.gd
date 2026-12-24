extends SceneTree
## Animation QA runner: plays every scenario (or a filtered few), checks each frame's pose, and writes a report ranked
## worst first to results/anim_qa/<stamp>/ (report.md, findings.json).
##   godot --headless --path . --script res://tools/anim_qa/run.gd -- [--filter=ai/sprint,player/kneel]
##     [--out=results/anim_qa/x] [--update-baseline]
## Exits 1 if there are findings not in tests/baselines/anim_qa_baseline.json.

const Harness := preload("res://tools/anim_qa/harness.gd")

var _list: Array = []
var _i := 0
var _found: Array = []
var _out := ""
var _update := false
var _t0 := 0
var _warm := 0
var _aborted := false


func _initialize() -> void:
	var filter := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--filter="):
			filter = a.trim_prefix("--filter=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a == "--update-baseline":
			_update = true
	if _update and filter != "":
		push_error("anim_qa: --update-baseline needs the full scenario list (it rewrites the whole baseline); drop --filter")
		_update = false
		_aborted = true
		quit(2)
		return
	if _out == "":
		_out = "res://results/anim_qa/" + Time.get_datetime_string_from_system().replace(":", "").replace("T", "_")
	elif not _out.begins_with("res://") and not _out.is_absolute_path():
		_out = "res://" + _out
	_list = Harness.Scenarios.all(filter)
	_t0 = Time.get_ticks_msec()
	print("anim_qa: %d scenarios" % _list.size())


func _physics_process(_dt: float) -> bool:
	_warm += 1
	if _aborted:
		return true
	if _warm < 3:
		return false   # the first physics frames have no delta yet: PilotBody.move_and_slide would not move him
	if _i < _list.size():
		var sc: Dictionary = _list[_i]
		_found.append_array(Harness.check(sc, root))
		_i += 1
		if _i % 50 == 0:
			print("anim_qa: %d/%d" % [_i, _list.size()])
		return false
	_finish()
	return true


func _finish() -> void:
	_found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["severity"] > b["severity"])
	var base := Harness.load_baseline()
	var fresh := Harness.new_findings(_found, base)
	var fresh_keys := {}
	for f: Dictionary in fresh:
		fresh_keys[f["key"]] = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	var secs := (Time.get_ticks_msec() - _t0) / 1000.0
	var fa := FileAccess.open(_out.path_join("findings.json"), FileAccess.WRITE)
	fa.store_string(JSON.stringify({"scenarios": _list.size(), "seconds": secs, "findings": _found,
		"new": fresh_keys.keys()}, "  "))
	fa = FileAccess.open(_out.path_join("report.md"), FileAccess.WRITE)
	fa.store_string(_markdown(fresh_keys, base, secs))
	if _update:
		Harness.save_baseline(_found)
		print("anim_qa: baseline written (%d known)" % _found.size())
	print("anim_qa: %d scenarios, %d findings (%d new) in %.0f s -> %s" % [_list.size(), _found.size(), fresh.size(), secs,
		ProjectSettings.globalize_path(_out)])
	for f: Dictionary in fresh.slice(0, 25):
		print("  NEW %5.1f  %s  %s  %s" % [f["severity"], f["scenario"], f["check"], f["detail"]])
	quit(1 if not fresh.is_empty() and not _update else 0)


func _markdown(fresh_keys: Dictionary, base: Dictionary, secs: float) -> String:
	var by_check := {}
	for f: Dictionary in _found:
		by_check[f["check"]] = int(by_check.get(f["check"], 0)) + 1
	var s := "# Animation QA report\n\n%d scenarios, %d findings (%d new vs the baseline), %.0f s.\n\n" % [_list.size(),
		_found.size(), fresh_keys.size(), secs]
	s += "Severity is how far past its limit the worst frame went (1 = at the limit). `t` is seconds into the phase.\n\n"
	s += "## By check\n\n| Check | Scenarios |\n|---|---|\n"
	for k: String in by_check:
		s += "| %s | %d |\n" % [k, by_check[k]]
	s += "\n## Findings, worst first\n\n| # | Sev | New | Scenario | Check | Bone | Phase @ t | Clip | Frames | Detail |\n"
	s += "|---|---|---|---|---|---|---|---|---|---|\n"
	var n := 0
	for f: Dictionary in _found:
		n += 1
		var note := ""
		if base.has(f["key"]):
			note = " (known: %s)" % base[f["key"]]["note"]
		s += "| %d | %.1f | %s | %s | %s | %s | %s @ %.2f | %s | %d | %s%s |\n" % [n, f["severity"],
			"NEW" if fresh_keys.has(f["key"]) else "", f["scenario"], f["check"], f["bone"], f["phase"], f["t"], f["clip"],
			f["frames"], f["detail"], note]
	return s
