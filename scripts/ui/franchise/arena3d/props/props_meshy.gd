class_name PropsMeshy
extends RefCounted
## Textured Meshy models (see MESH_REQUESTS.md). Each GLB is made by tools/import_meshy_prop.gd and already follows
## the PropSpec contract. Layered over the procedural pack by the game (`PropsMeshy.over(ProceduralProps.library())`):
## a kind listed here replaces its procedural variants; every other kind is untouched.
## `material` and `collision` are the Phase 2 bullet material and collision compound for that model.

const DIR := "res://assets/props/meshy"
const PACK := [
	{"kind": &"barrier", "id": "barrier_jersey_a", "material": "concrete", "collision": "convex"},
	{"kind": &"barrier", "id": "barrier_jersey_b", "material": "concrete", "collision": "convex"},
]


static func over(lib: PropLibrary) -> PropLibrary:
	var replaced := {}
	for e: Dictionary in PACK:
		var scene: PackedScene = load("%s/%s/%s.glb" % [DIR, e["kind"], e["id"]])
		if scene == null:
			push_warning("PropsMeshy: missing %s" % e["id"])
			continue
		if not replaced.has(e["kind"]):
			lib.clear(e["kind"])
			replaced[e["kind"]] = true
		lib.register(PropModel.from_scene(e["kind"], e["id"], scene, {"keep_pivot": true}))
	return lib


static func info(id: String) -> Dictionary:
	for e: Dictionary in PACK:
		if e["id"] == id:
			return e
	return {}
