extends RefCounted
## Animation QA: runs scenarios (tools/anim_qa/scenarios.gd) through the checks and compares the findings with the
## baseline of known issues (tests/baselines/anim_qa_baseline.json). Used by tools/anim_qa/run.gd (the full report),
## tests/anim_qa_tests.gd (the gate) and tools/anim_qa_shots.gd (the visual pass).

const Rig := preload("res://tools/anim_qa/rig.gd")
const AiDriver := preload("res://tools/anim_qa/ai_driver.gd")
const PlayerDriver := preload("res://tools/anim_qa/player_driver.gd")
const Checks := preload("res://tools/anim_qa/checks.gd")
const Scenarios := preload("res://tools/anim_qa/scenarios.gd")
const BASELINE := "res://tests/baselines/anim_qa_baseline.json"


## A fresh soldier for `sc` under `root`, driven through its phases. Returns [rig, frames]; free with rig.free_all().
static func play(sc: Dictionary, root: Node) -> Array:
	var rig = Rig.player(root) if sc["who"] == "player" else Rig.ai(root)
	var drv = PlayerDriver.new(rig) if sc["who"] == "player" else AiDriver.new(rig)
	var frames: Array = drv.run(sc["phases"])
	return [rig, frames]


## One scenario's findings, each tagged with its scenario id and baseline key.
static func check(sc: Dictionary, root: Node) -> Array:
	var r := play(sc, root)
	var out := Checks.run(r[1], r[0])
	r[0].free_all()
	for f: Dictionary in out:
		f["scenario"] = sc["id"]
		f["key"] = key(f)
	return out


static func key(f: Dictionary) -> String:
	return "%s|%s|%s" % [f["scenario"], f["check"], f["bone"]]


## {key: {note, severity}} of known issues.
static func load_baseline() -> Dictionary:
	if not FileAccess.file_exists(BASELINE):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	return d.get("known", {}) if d is Dictionary else {}


## Writes the baseline from `findings`, keeping the notes already written for keys that are still found.
static func save_baseline(findings: Array) -> void:
	var old := load_baseline()
	var known := {}
	for f: Dictionary in findings:
		var o: Dictionary = old.get(f["key"], {})
		known[f["key"]] = {"severity": snappedf(f["severity"], 0.01), "note": o.get("note", "TODO: triage - " + f["detail"])}
	var keys := known.keys()
	keys.sort()
	var sorted := {}
	for k in keys:
		sorted[k] = known[k]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASELINE.get_base_dir()))
	var fa := FileAccess.open(BASELINE, FileAccess.WRITE)
	fa.store_string(JSON.stringify({"about": "Known animation QA findings (tools/anim_qa). A finding listed here does not "
		+ "fail tests/anim_qa_tests.gd; anything new, or a known one more than 1.5x worse, does. Regenerate with "
		+ "tools/anim-qa.ps1 -UpdateBaseline and write a note for each new entry.", "known": sorted}, "  "))


## Findings not in the baseline, or more than 1.5x the severity it records.
static func new_findings(findings: Array, baseline: Dictionary) -> Array:
	var out: Array = []
	for f: Dictionary in findings:
		var b: Variant = baseline.get(f["key"])
		if b == null or f["severity"] > float(b["severity"]) * 1.5:
			out.append(f)
	return out
