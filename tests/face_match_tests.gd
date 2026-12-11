extends SceneTree
## FaceMatch (scripts/core/face_match.gd): every portrait resolves to a real head part of its skin group and a real
## beard part (or none), light-skinned soldiers move to the older head as they gray, gray hair goes gray, and lit
## photo colours become natural facial-hair shades.
## Run: godot --headless --path . --script res://tests/face_match_tests.gd

const GROUP_HEADS := {"light": ["head_h1", "head_h2"], "dark": ["head_h4", "head_h5"], "brown": ["head_h6", "head_h7"], "asian": ["head_h8"]}

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _face(id: String) -> FaceSpec:
	var f := FaceSpec.new()
	f.head_id = id
	f.group = FaceSpec.db()["heads"][id]["group"]
	return f


func _run() -> void:
	var heads: Dictionary = FaceSpec.db()["heads"]
	var bad := []
	var styles := {}
	for id in heads:
		var f := _face(id)
		var m := FaceMatch.for_face(f, 22)
		styles[m["beard"]] = true
		if not m["head"] in GROUP_HEADS[f.group] or PartCatalog.get_part(m["head"]) == null \
				or (m["beard"] != "" and PartCatalog.get_part(m["beard"]) == null):
			bad.append(id)
	_check(FaceMatch.db().size() == heads.size(), "every portrait has a match row")
	_check(bad.is_empty(), "every portrait maps to a real head of its group and a real beard part %s" % [bad])
	_check(styles.size() >= 6, "the matcher uses clean and every beard style family (%s)" % [styles.keys()])

	var light := _face("19_01")
	light.gray_onset = 34
	_check(FaceMatch.for_face(light, 25)["head"] != FaceMatch.OLD_HEAD, "young light soldier keeps his own head")
	var old := FaceMatch.for_face(light, 45)
	_check(old["head"] == FaceMatch.OLD_HEAD, "graying light soldier gets the older head")
	_check((old["hair"] as Color).s < 0.1, "graying soldier's facial hair is gray")
	var dark := _face("02_08")
	dark.gray_onset = 34
	_check(FaceMatch.for_face(dark, 45)["head"] in GROUP_HEADS["dark"], "graying dark soldier keeps a dark-group head")

	_check(FaceMatch._albedo(Color("413530")) == Look.HAIR[0], "a lit black beard becomes black hair")
	_check(FaceMatch._albedo(Color("ccb2ad")) == FaceMatch.GRAY, "a pale unsaturated sample stays gray")
	_check(FaceMatch._albedo(Color("e8cc96")) == Look.HAIR[4], "a lit blond sample becomes blond")

	print("FAILURES: %d" % _fail)
	quit(1 if _fail > 0 else 0)
