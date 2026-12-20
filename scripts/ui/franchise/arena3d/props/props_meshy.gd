class_name PropsMeshy
extends RefCounted
## Textured Meshy models (see MESH_REQUESTS.md). Each GLB is made by tools/import_meshy_prop.gd and already follows
## the PropSpec contract. Layered over the procedural pack by the game (`PropsMeshy.over(ProceduralProps.library())`):
## a kind listed here replaces its procedural variants; every other kind is untouched.
## `material` and `collision` are the Phase 2 bullet material and collision compound for that model. Optional `fit`
## (PropSpec.Fit) overrides the kind's fit, e.g. STRETCH for a slender pillar so it fills the sim rect at the kind's
## height instead of scaling past the height cap. Optional `src` ("<kind>/<id>") reuses another entry's GLB, and
## `"add": true` mixes the model in with the kind's procedural variants instead of replacing them (drum walls).

const DIR := "res://assets/props/meshy"
const PACK := [
	{"kind": &"barrier", "id": "barrier_jersey_a", "material": "concrete", "collision": "convex"},
	{"kind": &"barrier", "id": "barrier_jersey_b", "material": "concrete", "collision": "convex"},
	{"kind": &"pillar", "id": "pillar_concrete_a", "material": "concrete", "collision": "box",
		"fit": PropSpec.Fit.STRETCH},
	{"kind": &"crate", "id": "crate_wood_a", "material": "wood", "collision": "box"},
	{"kind": &"barrels", "id": "barrels_drums_a", "material": "steel", "collision": "cylinders",
		"fit": PropSpec.Fit.GRID},
	{"kind": &"wall", "id": "wall_drums_a", "src": "barrels/barrels_drums_a", "add": true, "material": "steel",
		"collision": "cylinders", "fit": PropSpec.Fit.GRID},
]


static func over(lib: PropLibrary) -> PropLibrary:
	var replaced := {}
	for e: Dictionary in PACK:
		var src: String = e.get("src", "%s/%s" % [e["kind"], e["id"]])
		var scene: PackedScene = load("%s/%s.glb" % [DIR, src])
		if scene == null:
			push_warning("PropsMeshy: missing %s" % e["id"])
			continue
		if not e.get("add", false) and not replaced.has(e["kind"]):
			lib.clear(e["kind"])
			replaced[e["kind"]] = true
		var opts := {"keep_pivot": true}
		if e.has("fit"):
			opts["fit"] = e["fit"]
		lib.register(PropModel.from_scene(e["kind"], e["id"], scene, opts))
	return lib


static func info(id: String) -> Dictionary:
	for e: Dictionary in PACK:
		if e["id"] == id:
			return e
	return {}


## Only the Meshy pack's look for the kinds it has: the procedural set with its walls taken out, so every wall is a drum
## wall (ArenaMap.meshy_lab, the live-fire test field).
static func lab_library() -> PropLibrary:
	var lib := ProceduralProps.library()
	lib.clear(&"wall")
	return over(lib)
