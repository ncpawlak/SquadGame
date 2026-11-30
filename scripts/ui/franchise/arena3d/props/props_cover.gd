class_name PropsCover
extends RefCounted
## Containers, crates, barrels, sandbags, barriers, planters, tables, stalls, hay, dumpsters, fences. Registers hand-built procedural models into the PropLibrary (see STYLE_GUIDE.md).
## Owned by one session: nobody else edits this file. Meshes live in cover_kit.gd, cover_shapes_a.gd, cover_shapes_b.gd.

## kind -> [variant count, typical footprint (long x short, metres)] used by the tests and the contact sheet
const KINDS := {
	&"container": [2, Vector2(6.1, 2.6)], &"crate": [3, Vector2(2.2, 2.2)], &"barrels": [2, Vector2(1.6, 1.6)],
	&"sandbags": [2, Vector2(2.0, 1.2)], &"barrier": [3, Vector2(2.0, 1.0)], &"planter": [2, Vector2(2.2, 2.2)],
	&"table": [2, Vector2(2.6, 1.2)], &"stall": [2, Vector2(3.2, 1.8)], &"hay": [2, Vector2(2.4, 2.4)],
	&"dumpster": [2, Vector2(2.4, 1.2)], &"fence": [3, Vector2(2.0, 0.3)],
}
## Kinds that take the field's per-prop colour (container palette for containers) through the vertex tint mask.
const TINTED: Array[StringName] = [&"container", &"crate", &"sandbags", &"planter", &"table", &"hay", &"dumpster"]


static func register(lib: PropLibrary) -> void:
	for kind: StringName in KINDS:
		for v in int(KINDS[kind][0]):
			lib.register(model(kind, v))


static func build(kind: StringName, v: int, detail: bool) -> ArrayMesh:
	match kind:
		&"container": return CoverShapesA.container(v, detail)
		&"crate": return CoverShapesA.crate(v, detail)
		&"barrels": return CoverShapesA.barrels(v, detail)
		&"sandbags": return CoverShapesA.sandbags(v, detail)
		&"barrier": return CoverShapesA.barrier(v, detail)
		&"planter": return CoverShapesB.planter(v, detail)
		&"table": return CoverShapesB.table(v, detail)
		&"stall": return CoverShapesB.stall(v, detail)
		&"hay": return CoverShapesB.hay(v, detail)
		&"dumpster": return CoverShapesB.dumpster(v, detail)
		_: return CoverShapesB.fence(v, detail)


static func model(kind: StringName, v: int) -> PropModel:
	var opts := {"tint": kind in TINTED, "mesh_low": build(kind, v, false), "keep_pivot": true}
	if kind == &"crate":
		opts["height"] = 1.25
	return PropModel.from_mesh(kind, "cover_%s_%d" % [kind, v], build(kind, v, true), opts)
