class_name PropsVehicles
extends RefCounted
## Car, truck, bus, boat. Registers hand-built procedural models into the PropLibrary (see STYLE_GUIDE.md).
## Owned by one session: nobody else edits this file. Geometry lives in the vehicles_* helper files.
##   car: sedan, hatchback, pickup   truck: box truck, panel van, flatbed   bus: city bus, school bus
##   boat: motorboat, fishing boat

## Variants per kind. Footprints and heights follow the sim (data/fields.json, PropSpec.HEIGHT).
const VARIANTS := {&"car": 3, &"truck": 3, &"bus": 2, &"boat": 2}
const NAMES := {
	&"car": ["sedan", "hatch", "pickup"], &"truck": ["box", "panel", "flatbed"],
	&"bus": ["city", "school"], &"boat": ["motor", "fishing"],
}
## Native footprint (long x short) the models are authored at; the fitter stretches them onto the sim rect.
const FOOT := {&"car": Vector2(4.6, 2.0), &"truck": Vector2(7.5, 2.6), &"bus": Vector2(7.5, 2.6), &"boat": Vector2(7.5, 2.6)}


static func register(lib: PropLibrary) -> void:
	for kind: StringName in VARIANTS:
		for v in VARIANTS[kind]:
			var low := mesh(kind, v, false)
			lib.register(PropModel.from_mesh(kind, "veh_%s_%s" % [kind, NAMES[kind][v]], mesh(kind, v, true), {"tint": true, "mesh_low": low}))


## The generated mesh of one variant (detail = HIGH, else LOW).
static func mesh(kind: StringName, v: int, detail: bool) -> ArrayMesh:
	match kind:
		&"car": return VehiclesCars.build(v, detail)
		&"truck": return VehiclesTrucks.build(v, detail)
		&"bus": return VehiclesBuses.build(v, detail)
		_: return VehiclesBoats.build(v, detail)
