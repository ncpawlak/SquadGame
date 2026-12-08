extends SceneTree
## Code guardrails (fast): flags new functions over 150 lines, files over 1000 lines and unseeded randomness in scripts/sim/.
##   godot --headless --path . --script res://tests/code_lint_tests.gd                      # check
##   godot --headless --path . --script res://tests/code_lint_tests.gd -- --update-baseline # accept today's state (also tools/lint.ps1 -UpdateBaseline)
## Existing offenders live in tests/baselines/lint_baseline.json as a ratchet: a listed function or file may shrink but not grow,
## an unlisted one must stay under the limit. Fix the code rather than raising the baseline; remove entries you have fixed.
## Layer rule: scripts under core/, sim/, season/ and save/ must not use a class_name declared under ui/ or fps/ (see docs/ARCHITECTURE.md).
## Randomness rule: sim code draws only from a RandomNumberGenerator it was handed or seeded itself (rng.seed = ...). Global
## randf()/randi()/shuffle()/pick_random()/randomize() and an unseeded RandomNumberGenerator.new() make a match irreproducible.

const MAX_FUNC_LINES := 150
const MAX_FILE_LINES := 1000
const BASELINE := "res://tests/baselines/lint_baseline.json"
const ROOT := "res://scripts"
const SIM_DIR := "res://scripts/sim"

var _rng_global := RegEx.new()


func _init() -> void:
	_rng_global.compile(r"(^|[^._A-Za-z0-9])(randf|randi|randomize|randf_range|randi_range|randfn|rand_from_seed)\(|\.(shuffle|pick_random|randomize)\(")
	var found := {"funcs": {}, "files": {}, "rng": {}, "layers": {}}
	var paths := _gd_files(ROOT)
	for path in paths:
		_scan(path, found)
	_scan_layers(paths, found)
	if OS.get_cmdline_user_args().has("--update-baseline"):
		var f := FileAccess.open(BASELINE, FileAccess.WRITE)
		f.store_string(JSON.stringify(found, "  ", true) + "\n")
		f.close()
		print("baseline written: %d functions, %d files, %d rng lines" % [found.funcs.size(), found.files.size(), found.rng.size()])
		quit(0)
		return
	var base: Dictionary = {"funcs": {}, "files": {}, "rng": {}, "layers": {}}
	if FileAccess.file_exists(BASELINE):
		base = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	var problems: Array[String] = []
	for k in found.funcs:
		if int(found.funcs[k]) > int(base.funcs.get(k, MAX_FUNC_LINES)):
			problems.append("function too long: %s is %d lines (limit %d)" % [k, found.funcs[k], base.funcs.get(k, MAX_FUNC_LINES)])
	for k in found.files:
		if int(found.files[k]) > int(base.files.get(k, MAX_FILE_LINES)):
			problems.append("file too long: %s is %d lines (limit %d)" % [k, found.files[k], base.files.get(k, MAX_FILE_LINES)])
	for k in found.rng:
		if not base.rng.has(k):
			problems.append("unseeded randomness in sim code: " + k)
	for k in found.layers:
		if not base.get("layers", {}).has(k):
			problems.append("upward dependency (domain code using UI/FPS classes): " + k)
	for p in problems:
		printerr("  " + p)
	var stale := 0
	for section in ["funcs", "files", "rng", "layers"]:
		for k in base.get(section, {}):
			if not found[section].has(k):
				stale += 1
	if stale > 0:
		print("  note: %d baseline entries are fixed or gone; run with -- --update-baseline to drop them" % stale)
	print("%s: %d problems (%d functions, %d files, %d rng lines checked against the baseline)" % [
		"PASS" if problems.is_empty() else "FAIL", problems.size(), found.funcs.size(), found.files.size(), found.rng.size()])
	quit(0 if problems.is_empty() else 1)


func _gd_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_gd_files(dir + "/" + d))
	out.sort()
	return out


func _scan(path: String, found: Dictionary) -> void:
	var lines := FileAccess.get_file_as_string(path).split("\n")
	while lines.size() > 0 and lines[lines.size() - 1].strip_edges() == "":
		lines.remove_at(lines.size() - 1)
	var short := path.trim_prefix("res://")
	if lines.size() > MAX_FILE_LINES:
		found.files[short] = lines.size()
	var in_sim := path.begins_with(SIM_DIR)
	var fn_name := ""
	var fn_start := 0
	var fn_indent := 0
	var last_code := 0
	for i in lines.size() + 1:
		var line := lines[i] if i < lines.size() else ""
		var stripped := line.strip_edges()
		var indent := line.length() - line.lstrip("\t").length()
		if i < lines.size() and stripped != "" and not stripped.begins_with("#"):
			if fn_name != "" and indent <= fn_indent:
				_close_fn(short, fn_name, fn_start, last_code, found)
				fn_name = ""
			if stripped.begins_with("func ") or stripped.begins_with("static func "):
				fn_name = stripped.split("(")[0].replace("static ", "").replace("func ", "").strip_edges()
				fn_start = i
				fn_indent = indent
			last_code = i
			if in_sim and _rng_global.search(line) != null:
				found.rng["%s: %s" % [short, stripped]] = 1
			elif in_sim and stripped.contains("RandomNumberGenerator.new()") and not _seeded_nearby(lines, i):
				found.rng["%s: %s" % [short, stripped]] = 1
	if fn_name != "":
		_close_fn(short, fn_name, fn_start, last_code, found)


func _scan_layers(paths: Array[String], found: Dictionary) -> void:
	var upper := {}  # class_name -> declaring file, for classes under ui/ and fps/
	var decl := RegEx.new()
	decl.compile(r"(?m)^class_name\s+(\w+)")
	for p in paths:
		if p.begins_with(ROOT + "/ui/") or p.begins_with(ROOT + "/fps/"):
			var m := decl.search(FileAccess.get_file_as_string(p))
			if m != null:
				upper[m.get_string(1)] = p
	var words := RegEx.new()
	words.compile(r"\b[A-Z]\w+\b")
	for p in paths:
		var rel := p.trim_prefix(ROOT + "/").get_slice("/", 0)
		if not ["core", "sim", "season", "save"].has(rel):
			continue
		var seen := {}
		for line in FileAccess.get_file_as_string(p).split("\n"):
			var code: String = line.split("#")[0]
			if code.strip_edges() == "":
				continue
			for m in words.search_all(code):
				var w := m.get_string()
				if upper.has(w) and not seen.has(w):
					seen[w] = true
					found.layers["%s -> %s" % [p.trim_prefix("res://"), w]] = 1


func _close_fn(path: String, fn_name: String, start: int, last_code: int, found: Dictionary) -> void:
	var n := last_code - start + 1
	if n > MAX_FUNC_LINES:
		found.funcs["%s::%s" % [path, fn_name]] = n


func _seeded_nearby(lines: PackedStringArray, i: int) -> bool:
	for j in range(i, mini(i + 4, lines.size())):
		if lines[j].contains(".seed =") or lines[j].contains(".state ="):
			return true
	return false
