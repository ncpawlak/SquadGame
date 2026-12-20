class_name ProceduralSpecsVehicles
extends RefCounted
## ProceduralColliders specs of the vehicles (PropsVehicles, ids `veh_<kind>_<name>`), in the builders' coordinates
## (front +X, origin bottom centre). Steel body and wheels stop a round; the glass cabin above lets it through (GLASS),
## and the gap under the body between the wheels is open, so a man prone behind a car can be shot under it.

const C := preload("res://scripts/combat/procedural_colliders.gd")
const STEEL := CombatMaterial.STEEL
const GLASS := CombatMaterial.GLASS
const WOOD := CombatMaterial.WOOD


static func parts(id: String) -> Array:
	match id:
		"veh_car_sedan":
			return _car([Vector2(-1.3, 0.8), Vector2(1.15, 0.8), Vector2(0.5, 1.34), Vector2(-0.85, 1.34)], [-1.4, 1.4], false)
		"veh_car_hatch":
			return _car([Vector2(-2.05, 0.8), Vector2(1.1, 0.8), Vector2(0.45, 1.27), Vector2(-1.5, 1.27)], [-1.4, 1.4], false)
		"veh_car_pickup":
			return _car([Vector2(-0.62, 0.8), Vector2(1.2, 0.8), Vector2(0.62, 1.34), Vector2(-0.5, 1.34)], [-1.45, 1.4], true)
		"veh_truck_box":
			return _truck(0)
		"veh_truck_panel":
			return _truck(1)
		"veh_truck_flatbed":
			return _truck(2)
		"veh_bus_city":
			return _bus(false)
		"veh_bus_school":
			return _bus(true)
		"veh_boat_motor":
			return _boat(VehiclesBoats.MOTOR, false)
		"veh_boat_fishing":
			return _boat(VehiclesBoats.FISH, true)
	return []


## A wheel pair (left and right) on the axle at `x`: round limbs across Z.
static func _wheels(out: Array, x: float, y: float, r: float, w: float, z: float) -> void:
	for s in [-1.0, 1.0]:
		out.append(C.limb(STEEL, Vector3(x, y, s * (z - w * 0.5)), Vector3(x, y, s * (z + w * 0.5)), r, r))


static func _car(cabin: Array, axles: Array, pickup: bool) -> Array:
	var out: Array = []
	if pickup:
		out.append(C.span_box(STEEL, Vector3(-0.78, 0.2, -1.0), Vector3(2.24, 0.84, 1.0)))
		out.append(C.span_box(STEEL, Vector3(-2.24, 0.2, -1.0), Vector3(-0.78, 0.58, 1.0)))
		for s in [-1.0, 1.0]:
			out.append(C.span_box(STEEL, Vector3(-2.24, 0.58, s * 0.95 - 0.05), Vector3(-0.78, 1.0, s * 0.95 + 0.05)))
		out.append(C.span_box(STEEL, Vector3(-2.24, 0.58, -0.95), Vector3(-2.14, 1.0, 0.95)))
	else:
		out.append(C.span_box(STEEL, Vector3(-2.24, 0.2, -1.0), Vector3(2.24, 0.84, 1.0)))
	for x: float in axles:
		_wheels(out, x, 0.34, 0.34, 0.26, 0.87)
	out.append(C.prism_z(GLASS, cabin, 0.88, 0.74))
	return out


static func _truck(v: int) -> Array:
	var out: Array = [C.span_box(STEEL, Vector3(-3.65, 0.36, -0.75), Vector3(3.65, 0.6, 0.75))]
	var axles: Array = [[2.75, -2.7], [2.65, -2.55], [3.0, -1.9, -2.9]][v]
	for x: float in axles:
		_wheels(out, x, 0.45, 0.45, 0.36, 1.12)
	match v:
		0:
			out.append(C.span_box(STEEL, Vector3(1.95, 0.62, -1.2), Vector3(3.74, 1.25, 1.2)))
			out.append(C.span_box(GLASS, Vector3(1.95, 1.25, -1.15), Vector3(3.6, 1.95, 1.15)))
			out.append(C.span_box(STEEL, Vector3(-3.75, 0.62, -1.25), Vector3(1.85, 2.1, 1.25)))
		1:
			out.append(C.span_box(STEEL, Vector3(-3.75, 0.6, -1.25), Vector3(2.9, 2.1, 1.25)))
			out.append(C.span_box(STEEL, Vector3(2.9, 0.6, -1.2), Vector3(3.75, 1.2, 1.2)))
			out.append(C.span_box(GLASS, Vector3(2.9, 1.2, -1.15), Vector3(3.5, 2.0, 1.15)))
		_:
			out.append(C.span_box(STEEL, Vector3(0.7, 0.62, -1.2), Vector3(2.3, 1.25, 1.2)))
			out.append(C.span_box(GLASS, Vector3(0.75, 1.25, -1.15), Vector3(2.25, 2.05, 1.15)))
			out.append(C.span_box(STEEL, Vector3(2.3, 0.62, -1.15), Vector3(3.75, 1.45, 1.15)))
			out.append(C.span_box(WOOD, Vector3(-3.78, 0.84, -1.26), Vector3(0.62, 1.0, 1.26)))
			out.append(C.box(STEEL, Vector3(0.52, 1.0, 0), Vector3(0.08, 0.7, 2.5)))
			out.append(C.box(WOOD, Vector3(-3.72, 1.0, 0), Vector3(0.06, 0.44, 2.5)))
			for x in [-3.2, -2.25, -1.3]:
				for z in [-0.55, 0.55]:
					out.append(C.cyl(STEEL, Vector3(x, 1.0, z), 0.38, 1.0))
			out.append(C.box(WOOD, Vector3(-0.1, 1.0, 0), Vector3(0.85, 0.7, 1.5)))
	return out


static func _bus(school: bool) -> Array:
	var out: Array = []
	if school:
		out.append(C.box(STEEL, Vector3(-0.3, 0.3, 0), Vector3(6.6, 0.3, 1.8)))
		out.append(C.span_box(STEEL, Vector3(-3.75, 0.55, -1.26), Vector3(2.75, 1.2, 1.26)))
		out.append(C.span_box(GLASS, Vector3(-3.75, 1.2, -1.24), Vector3(2.75, 1.75, 1.24)))
		out.append(C.prism_x(STEEL, [Vector2(-1.24, 1.75), Vector2(1.24, 1.75), Vector2(0.6, 2.1), Vector2(-0.6, 2.1)], -3.75, 2.75))
		out.append(C.span_box(STEEL, Vector3(2.75, 0.6, -1.05), Vector3(3.75, 1.45, 1.05)))
		for x in [3.0, -2.3]:
			_wheels(out, x, 0.5, 0.5, 0.38, 1.11)
	else:
		out.append(C.box(STEEL, Vector3(0, 0.3, 0), Vector3(7.2, 0.3, 1.8)))
		out.append(C.span_box(STEEL, Vector3(-3.75, 0.5, -1.3), Vector3(3.75, 1.3, 1.3)))
		out.append(C.span_box(GLASS, Vector3(-3.75, 1.3, -1.28), Vector3(3.75, 1.72, 1.28)))
		out.append(C.span_box(STEEL, Vector3(-3.75, 1.72, -1.3), Vector3(3.75, 2.0, 1.3)))
		for x in [2.55, -2.35]:
			_wheels(out, x, 0.5, 0.5, 0.38, 1.11)
	return out


## The hull lofted through the builder's stations, up to the gunwale (the open well is not worth its shapes), on a
## cradle; then the deck furniture.
static func _boat(st: Array, fishing: bool) -> Array:
	var pts := PackedVector3Array()
	for s: Array in st:
		var x: float = s[0]
		var hw: float = s[1]
		pts.append(Vector3(x, s[2], 0.0))
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(x, s[3], sz * hw))
			pts.append(Vector3(x, s[4], sz * hw))
	var out: Array = [C.hull(WOOD, pts), C.box(WOOD, Vector3.ZERO, Vector3(4.6, 0.42, 0.5))]
	if fishing:
		out.append(C.span_box(WOOD, Vector3(0.45, 1.1, -0.93), Vector3(2.2, 1.75, 0.93)))
	else:
		out.append(C.box(WOOD, Vector3(0.1, 0.6, 0), Vector3(0.75, 0.55, 0.9)))
		out.append(C.box(WOOD, Vector3(-2.6, 0.58, 0), Vector3(0.55, 0.42, 1.8)))
		out.append(C.prism_z(GLASS, [Vector2(0.49, 0.98), Vector2(0.93, 0.98), Vector2(0.6, 1.6), Vector2(0.49, 1.6)], 0.9))
		out.append(C.box(WOOD, Vector3(-0.35, 1.93, 0), Vector3(2.3, 0.07, 2.0)))
		out.append(C.box(STEEL, Vector3(-3.5, 0.62, 0), Vector3(0.4, 0.56, 0.42)))
	return out
