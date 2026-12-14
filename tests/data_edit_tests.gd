extends SceneTree
## Data Edit model tests (LeagueEditor on a scratch copy of league.json):
##   godot --headless --path . --script res://tests/data_edit_tests.gd

const SCRATCH := "user://data_edit_scratch.json"
var _failures := 0


func _init() -> void:
	var src := FileAccess.get_file_as_string(League.DATA_PATH)
	var f := FileAccess.open(SCRATCH, FileAccess.WRITE)
	f.store_string(src)
	f.close()
	var ed := LeagueEditor.open(SCRATCH)
	check(ed.count() > 200, "players parsed (%d)" % ed.count())
	check(ed.dirty_count() == 0, "fresh editor is clean")
	check(ed.save() == OK and FileAccess.get_file_as_string(SCRATCH) == src, "saving with no edits leaves the file byte-identical")

	var other := String(ed.rows[1]["callsign"])
	check(ed.callsign_taken(0, other.to_upper()), "duplicate callsign detected case-insensitively")
	check(not ed.callsign_taken(0, "ZzNobodyHasThis"), "free callsign allowed")

	var old_head := ed.soldier(0).get_face().head_id
	ed.set_name(0, "Zed", String(ed.rows[0]["last"]))
	check(ed.soldier(0).get_face().head_id == old_head, "renaming keeps the same head")
	ed.set_field(0, "callsign", "ZzEdit")
	ed.set_field(0, "age", 41)
	ed.set_stat(0, "SPD", 120)
	ed.set_cap(0, "accuracy", 77)
	var new_head := "16_01" if old_head != "16_01" else "16_02"
	ed.set_head(0, new_head, 7)
	check(ed.dirty_count() == 1, "one player edited")
	check(ed.save() == OK, "save ok")

	var again := LeagueEditor.open(SCRATCH)
	var s := again.soldier(0)
	check(s.first_name == "Zed" and s.callsign == "ZzEdit" and s.age == 41, "identity round trips")
	check(s.stats[Stats.SPEED] == 99, "stat clamped to 99 and saved")
	check(s.group_caps[Stats.ACCURACY] == 77, "cap saved")
	check(s.get_face().head_id == new_head, "picked head round trips")
	check(again.dirty_count() == 0, "reopened file is clean")
	check(String(again.rows[1]["callsign"]) == other, "other players untouched")
	var changed := 0
	var a := FileAccess.get_file_as_string(SCRATCH).split("\n")
	var b := src.split("\n")
	for i in b.size():
		if a[i] != b[i]:
			changed += 1
	check(changed == 1, "only one line of the file changed (%d)" % changed)

	again.reroll_morph(0, 3)
	check(again.is_dirty(0), "reroll morph marks the player edited")
	again.revert(0)
	check(not again.is_dirty(0), "revert restores the saved row")
	_look3d(again)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))
	print("%s" % ("FAIL" if _failures > 0 else "all passed"))
	quit(1 if _failures > 0 else 0)


## The 3D look (SoldierLook3D): automatic outfit, per-slot picks, whole-shirt handling, hair colour and the round trip.
func _look3d(ed: LeagueEditor) -> void:
	var k := 2
	var s0 := ed.soldier(k)
	var auto := SoldierLook3D.loadout_for(s0, {})
	var fm := FaceMatch.for_face(s0.get_face(), s0.age)
	check(auto.part_in(&"face") == StringName(fm["head"]), "auto look wears the portrait-matched head")
	check(auto.part_in(&"lower_face") == StringName(fm["beard"]), "auto look wears the portrait-matched beard")
	check(auto.part_in(&"headgear") == &"helmet_shell" and auto.part_in(&"vest") == &"vest_plate_carrier_split"
			and auto.part_in(&"glove_L") == &"glove_shell_L" and auto.part_in(&"feet") == &"boots_coyote"
			and auto.part_in(&"torso") == &"shirt_combat_torso", "auto look wears the fitted kit")
	check(SoldierLook3D.auto_loadout(s0).to_dict() == auto.to_dict(), "auto look is stable for a player")
	var seen := {}
	var broken := 0
	for j in ed.count():
		var l := SoldierLook3D.auto_loadout(ed.soldier(j))
		for side in ["L", "R"]:
			var sleeve := String(l.part_in(StringName("sleeve_" + side)))
			var wrist := String(l.part_in(StringName("wrist_" + side)))
			seen[sleeve] = true
			seen[wrist] = true
			if not sleeve.begins_with("shirt_combat_sleeve_") or (sleeve.contains("_long_") and wrist != ""):
				broken += 1
		seen[String(l.part_in(&"ears"))] = true
		seen[String(l.part_in(&"legs"))] = true
	check(broken == 0, "every player: camo sleeves, no wrist gear under a long sleeve (%d broken)" % broken)
	check(seen.has("headset_shell") and seen.has("headset_neck_shell") and seen.has("pants_multicam_straight")
			and seen.has("pants_multicam_overboot") and seen.has("wristband_black_L") and seen.has("forearm_guard_shell_R")
			and seen.has("shirt_combat_sleeve_rolled_L") and seen.has("shirt_combat_sleeve_short_R") and seen.has(""),
			"the rolled variations all turn up across the league")

	ed.set_part(k, "face", "head_h7")
	ed.set_part(k, "lower_face", "beard_full")
	ed.set_part(k, "headgear", "none")
	ed.set_part(k, "sleeve_L", "shirt_combat_sleeve_rolled_L")
	ed.set_hair3d(k, Look.HAIR[4])
	check(ed.is_dirty(k), "3D look edits mark the player edited")
	var l := SoldierLook3D.loadout_for(ed.soldier(k), ed.rows[k]["look3d"])
	check(l.part_in(&"face") == &"head_h7" and l.part_in(&"lower_face") == &"beard_full", "picked head and beard worn")
	check(l.part_in(&"headgear") == &"", "None empties the slot")
	check(l.part_in(&"sleeve_L") == &"shirt_combat_sleeve_rolled_L" and l.part_in(&"sleeve_R") != &"", "a sleeve picked over the whole shirt")
	ed.set_part(k, "torso", "tshirt_od")
	check(not ed.rows[k]["look3d"].has("sleeve_L"), "a whole shirt drops the stale sleeve pick")
	check(SoldierLook3D.loadout_for(ed.soldier(k), ed.rows[k]["look3d"]).part_in(&"sleeve_L") == &"tshirt_od", "the whole shirt fills its sleeves")
	check(ed.save() == OK, "save 3D look")
	var re := LeagueEditor.open(SCRATCH)
	var look: Dictionary = re.rows[k]["look3d"]
	check(look.get("face") == "head_h7" and look.get("torso") == "tshirt_od", "3D look round trips through league.json")
	check(SoldierLook3D.hair_for(re.soldier(k), look).to_html(false) == Look.HAIR[4].to_html(false), "facial-hair colour round trips")
	SoldierLook3D.refresh(SCRATCH)
	var id := int(re.rows[k]["id"])
	var fresh := League.soldier_from_dict(re.rows[k])    # as a franchise copy of him would be
	check(SoldierLook3D.changes_for(id).get("face") == "head_h7", "the saved look is found by player ID")
	check(SoldierLook3D.loadout_for(fresh).part_in(&"face") == &"head_h7"
			and SoldierLook3D.hair_for(fresh).to_html(false) == Look.HAIR[4].to_html(false), "a game soldier with that ID wears it")
	check(SoldierLook3D.changes_for(int(re.rows[k + 1]["id"])).is_empty(), "other IDs keep the automatic look")
	SoldierLook3D.refresh()
	re.set_part(k, "face", "")
	re.set_hair3d(k, Color.BLACK, true)
	check(not re.rows[k]["look3d"].has("face") and not re.rows[k]["look3d"].has(SoldierLook3D.HAIR_KEY), "Auto clears a pick")
	re.reset_look3d(k)
	check(not re.rows[k].has("look3d"), "reset drops the whole 3D look")
	check(SoldierLook3D.loadout_for(re.soldier(k), re.rows[k].get("look3d", {})).to_dict() == SoldierLook3D.auto_loadout(re.soldier(k)).to_dict(), "reset is the automatic look")


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   " + msg)
	else:
		_failures += 1
		printerr("  FAIL " + msg)
