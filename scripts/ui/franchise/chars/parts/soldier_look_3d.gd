class_name SoldierLook3D
extends RefCounted
## A soldier's 3D look on the base body (GltfSoldierModel.base_body): the automatic kit (KIT plus his rolled
## variations), the head, facial hair and facial-hair colour FaceMatch picks from his portrait, then his hand-picked
## changes on top. The changes are global per player ID: Data Edit writes them into his data/league.json row
## ("look3d": slot -> part id, or "none" to leave the slot empty, plus HAIR_KEY -> an html colour) and every game,
## including franchises saved before the edit, looks them up by Soldier.id (changes_for). {} = the automatic look.

## The lab's starting outfit (tools/outfit_lab.gd).
const DEFAULT_PARTS := ["shirt_combat", "pants_multicam", "boots_coyote", "helmet_mich", "glove_shell_L",
		"glove_shell_R", "forearm_guard_od_L", "forearm_guard_od_R", "vest_plate_carrier_split"]
## Every player's automatic kit: the fitted (shell) helmet and gloves, the plate carrier, the camo-sleeved combat
## shirt and coyote boots, plus a per-player roll (seeded by his id, so it never changes) of the choices below.
const KIT := ["shirt_combat_torso", "helmet_shell", "glove_shell_L", "glove_shell_R", "vest_plate_carrier_split",
		"boots_coyote"]
const HEADSETS := ["headset_shell", "headset_neck_shell"]
const PANTS := ["pants_multicam_straight", "pants_multicam_overboot"]    # bloused (rolled into the boot), over-boot
const SLEEVES := ["long", "rolled", "short"]
## Wrist gear per side ("" = bare). A long sleeve covers the wrist (it hides the wrist slot), so it gets none.
const WRISTS := ["", "wristband_black", "forearm_guard_shell"]
const HAIR_KEY := "hair_col"
const NONE := "none"


## Every part the automatic kit can roll (KIT plus each variation), for warming them up before a soldier is built.
static func common_part_ids() -> Array:
	var ids: Array = KIT + HEADSETS + PANTS
	for side in ["L", "R"]:
		for sleeve in SLEEVES:
			ids.append("shirt_combat_sleeve_%s_%s" % [sleeve, side])
		for wrist in WRISTS:
			if wrist != "":
				ids.append("%s_%s" % [wrist, side])
	return ids


## The automatic outfit: the kit and his rolled variations, plus FaceMatch's head and facial hair.
static func auto_loadout(s: Soldier) -> SoldierLoadout:
	var l := SoldierLoadout.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("look3d:%d" % s.id)
	var ids: Array = KIT.duplicate()
	ids.append(HEADSETS[rng.randi() % HEADSETS.size()])
	ids.append(PANTS[rng.randi() % PANTS.size()])
	for side in ["L", "R"]:
		var sleeve: String = SLEEVES[rng.randi() % SLEEVES.size()]
		ids.append("shirt_combat_sleeve_%s_%s" % [sleeve, side])
		var wrist: String = WRISTS[rng.randi() % WRISTS.size()]
		if sleeve != "long" and wrist != "":
			ids.append("%s_%s" % [wrist, side])
	for id in ids:
		if PartCatalog.get_part(StringName(id)) != null:
			l.equip(id)
	var fm := FaceMatch.for_face(s.get_face(), s.age)
	if PartCatalog.get_part(StringName(fm["head"])) != null:
		l.equip(fm["head"])
	if fm["beard"] != "" and PartCatalog.get_part(StringName(fm["beard"])) != null:
		l.equip(fm["beard"])
	return l


static func auto_hair(s: Soldier) -> Color:
	return FaceMatch.for_face(s.get_face(), s.age)["hair"]


## What he wears: the automatic outfit with his changes applied in SoldierPart.SLOTS order (so a whole shirt in the
## torso comes before a sleeve picked over it). Unknown part ids are skipped.
## changes defaults to his global ones (changes_for); Data Edit passes its unsaved edits.
static func loadout_for(s: Soldier, changes: Variant = null) -> SoldierLoadout:
	return apply(auto_loadout(s), changes if changes is Dictionary else changes_for(s.id))


static func apply(l: SoldierLoadout, changes: Dictionary) -> SoldierLoadout:
	for slot in SoldierPart.SLOTS:
		if not changes.has(String(slot)):
			continue
		var id := String(changes[String(slot)])
		if id == NONE:
			l.clear_slot(slot)
		elif PartCatalog.get_part(StringName(id)) != null:
			l.equip(id)
	return l


static func hair_for(s: Soldier, changes: Variant = null) -> Color:
	var d: Dictionary = changes if changes is Dictionary else changes_for(s.id)
	var html := String(d.get(HAIR_KEY, ""))
	return Color.html(html) if Color.html_is_valid(html) else auto_hair(s)


## `changes` with `slot` set to `id` ("" = back to automatic, NONE = empty). Picking a part that fills several slots
## (a whole shirt) drops the changes to its other slots, so a stale sleeve choice doesn't come back over it.
static func with_part(changes: Dictionary, slot: String, id: String) -> Dictionary:
	var out := changes.duplicate(true)
	var p := PartCatalog.get_part(StringName(id)) if id != "" and id != NONE else null
	if p != null:
		for s in p.slots:
			out.erase(String(s))
	out.erase(slot)
	if id != "":
		out[slot] = id
	return out


## Where the saved looks are read from; "" = data/league.json (tests point it at a scratch copy).
static var data_path := ""
static var _by_id: Variant = null


## Player ID -> his saved changes, read once from data/league.json (the rows that have "look3d").
static func changes_for(id: int) -> Dictionary:
	if _by_id == null:
		_by_id = {}
		for line in FileAccess.get_file_as_string(data_path if data_path != "" else League.DATA_PATH).split("\n"):
			var raw := line.strip_edges().trim_suffix(",")
			if not raw.begins_with("{\"age\"") or not raw.contains("\"look3d\""):
				continue
			var d: Variant = JSON.parse_string(raw)
			if d is Dictionary and d.get("look3d") is Dictionary:
				_by_id[int(d["id"])] = d["look3d"]
	return _by_id.get(id, {})


## Forgets the cached changes (after Data Edit saves league.json); a path reads another league file (tests).
static func refresh(path := "") -> void:
	data_path = path
	_by_id = null