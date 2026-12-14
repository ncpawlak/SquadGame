class_name SoldierPart
extends Resource
## One swappable piece of a modular soldier (a shirt, a sleeve, trousers, boots, a helmet...): a mesh fitted and skinned
## to the base body's skeleton by tools/fit_garment.gd, its textures, and the rules that let OutfitAssembler combine it
## with the rest of a SoldierLoadout. Saved as assets/characters/parts/<folder>/<id>.tres next to its mesh and textures,
## where PartCatalog finds it (adding a part needs no code).
##
## The mesh carries the fitter's metas: "hide_body" (body triangles it covers), and on an outer part "tuck" /
## "tuck_hide" ({other part id: replacement vertices / more body triangles to drop}) for parts it tucks in when both
## are drawn (trousers into boots).

## Every slot, by body area. Left and right are separate so a loadout can mix them.
const SLOTS := [
	&"headgear", &"ears", &"eyes", &"face", &"lower_face", &"hair",
	&"torso", &"sleeve_L", &"sleeve_R", &"vest",
	&"wrist_L", &"wrist_R", &"glove_L", &"glove_R",
	&"legs", &"knee", &"feet",
]
## Layers, inside out: a part hides another (hides_slots) only when that one is on the same or a lower layer, so an
## armour plate (ARMOUR) stays visible over a long sleeve (BASE) that hides a wristband (BASE).
enum Layer { SKIN, BASE, OUTER, ARMOUR, ACCESSORY }

@export var id: StringName
@export var display_name := ""
## The slots it fills. A whole shirt fills torso + both sleeves; equipping a sleeve on its own takes the shirt off.
@export var slots := PackedStringArray()
## Parts that together make this one (a whole shirt: its torso and long sleeves, from tools/split_top.gd). Equipping
## into one of its slots swaps it for these first, so changing one sleeve keeps the rest of the shirt.
@export var split_into := PackedStringArray()
@export var mesh: ArrayMesh
@export var albedo: Texture2D
@export var normal: Texture2D
@export var layer := Layer.BASE
## Slots whose parts are not drawn while this is (on its layer or below), e.g. a long sleeve hides wrist_L.
@export var hides_slots := PackedStringArray()
## Drawn only if these hold: {slot: tag} needs the part in that slot to carry the tag; {slot: ""} needs it empty.
@export var requires := {}
## Free-form tags other parts' requires look for ("mount", "over_boot", "fingerless").
@export var tags := PackedStringArray()
## Body regions (BodyRegions.REGIONS) it mostly covers, written by the fitter. Informational: hiding uses the mesh's
## exact hide_body triangles.
@export var covers := PackedStringArray()
@export var tri_count := 0
## How the team kit colours it (part_tint.gdshader, where its albedo's `_tint.png` mask allows): "main" (shirts and
## sleeves: the solid panels take the kit's main colour), "base" (trousers: the multicam's green takes the lower-half
## colour), "none" (kept as baked: vest, helmet, boots, gloves, guards, headsets), or "auto" to pick by its first slot.
@export_enum("auto", "main", "base", "none") var tint := "auto"


## The tint role, with "auto" resolved by slot.
func tint_role() -> String:
	if tint != "auto":
		return tint
	if slots.is_empty():
		return "none"
	match String(slots[0]).trim_suffix("_L").trim_suffix("_R"):
		"torso", "sleeve":
			return "main"
		"legs":
			return "base"
	return "none"


## Where parts filling `slot` are kept: one folder per body area, left and right together.
static func folder_for(slot: StringName) -> String:
	var s := String(slot)
	if s.ends_with("_L") or s.ends_with("_R"):
		s = s.left(-2)
	return "res://assets/characters/parts/%s/" % s


## The default slots for a part the fitter makes, by its kind.
static func default_slots(kind: String) -> PackedStringArray:
	match kind:
		"helmet":
			return PackedStringArray(["headgear"])
		"boots":
			return PackedStringArray(["feet"])
		"bottom":
			return PackedStringArray(["legs"])
	return PackedStringArray(["torso", "sleeve_L", "sleeve_R"])
