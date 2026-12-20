class_name ProceduralSpecsCover
extends RefCounted
## ProceduralColliders specs of the cover props (CoverShapesA / B, ids `cover_<kind>_<v>`), in the builders' own
## coordinates (cover models keep their pivot). Crate, barrels, barrier and pillar are drawn by Meshy models in the game;
## their specs here only cover a missing GLB.

const C := preload("res://scripts/combat/procedural_colliders.gd")
const WOOD := CombatMaterial.WOOD
const STEEL := CombatMaterial.STEEL
const CONCRETE := CombatMaterial.CONCRETE
const SANDBAG := CombatMaterial.SANDBAG
const FOLIAGE := CombatMaterial.FOLIAGE
const HAY := CombatMaterial.HAY
const MESH := CombatMaterial.MESH


static func parts(id: String) -> Array:
	if not id.begins_with("cover_"):
		return []
	var cut := id.rfind("_")
	var kind := id.substr(6, cut - 6)
	var v := int(id.substr(cut + 1))
	match kind:
		"container":
			return [{"m": STEEL, "aabb": true}]
		"crate":
			return _crate(v)
		"barrels":
			return _barrels(v)
		"sandbags":
			var prof := [Vector2(-0.6, 0.0), Vector2(0.6, 0.0), Vector2(0.5, 0.75), Vector2(0.32, 1.1), Vector2(-0.32, 1.1),
				Vector2(-0.5, 0.75)]
			return [C.prism_x(SANDBAG, prof, -1.0, 1.0, true)]
		"barrier":
			return _barrier(v)
		"planter":
			return _planter(v)
		"table":
			return _table(v)
		"stall":
			return _stall(v)
		"hay":
			return _hay(v)
		"dumpster":
			return _dumpster(v)
		"fence":
			return _fence(v)
	return []


static func _crate(v: int) -> Array:
	match v:
		0:
			return [C.box(WOOD, Vector3.ZERO, Vector3(2.2, 1.25, 2.2))]
		1:
			return [C.box(STEEL, Vector3.ZERO, Vector3(2.2, 1.25, 2.2))]
	return [C.box(WOOD, Vector3.ZERO, Vector3(2.15, 0.8, 2.15)),
		C.obox(WOOD, Transform3D(Basis(Vector3.UP, 0.28), Vector3(0.05, 0.8 + 0.225, 0.0)), Vector3(1.3, 0.45, 1.3))]


static func _barrels(v: int) -> Array:
	var out: Array = []
	if v == 0:
		for sx in [-0.41, 0.41]:
			for sz in [-0.41, 0.41]:
				out.append(C.cyl(STEEL, Vector3(sx, 0, sz), 0.375, 1.0))
		return out
	out.append(C.cyl(STEEL, Vector3(-0.4, 0.1, -0.4), 0.375, 0.89))
	out.append(C.cyl(STEEL, Vector3(0.42, 0.1, -0.34), 0.375, 0.89))
	out.append(C.limb(STEEL, Vector3(0.3, 0.38, 0.42), Vector3(-0.5, 0.38, 0.42), 0.29, 0.29))
	return out


static func _barrier(v: int) -> Array:
	if v == 0:
		# three boards from 0.46 m up on two A-frame legs: open below the boards
		var out: Array = [C.span_box(WOOD, Vector3(-1.0, 0.46, -0.035), Vector3(1.0, 1.13, 0.035), true)]
		for sx in [-0.7, 0.7]:
			for sz in [-1.0, 1.0]:
				out.append(C.obox(STEEL, Transform3D(Basis(Vector3.RIGHT, sz * 0.32), Vector3(sx, 0.37, sz * 0.2)),
					Vector3(0.08, 0.72, 0.07)))
		return out
	if v == 1:
		var jersey := [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.44, 0.25), Vector2(0.2, 0.72), Vector2(0.15, 1.15),
			Vector2(-0.15, 1.15), Vector2(-0.2, 0.72), Vector2(-0.44, 0.25)]
		return [C.prism_x(CONCRETE, jersey, -1.0, 1.0, true)]
	var water := [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 0.3), Vector2(0.28, 0.45), Vector2(0.18, 1.15),
		Vector2(-0.18, 1.15), Vector2(-0.28, 0.45), Vector2(-0.5, 0.3)]
	return [C.prism_x(SANDBAG, water, -1.0, 1.0, true)]


static func _planter(v: int) -> Array:
	if v == 0:
		return [C.box(CONCRETE, Vector3.ZERO, Vector3(2.2, 0.78, 2.2)),
			C.box(FOLIAGE, Vector3(0, 0.78, 0), Vector3(1.7, 0.45, 1.7))]
	return [C.cyl(CONCRETE, Vector3.ZERO, 1.1, 0.7), C.cyl(FOLIAGE, Vector3(0, 0.7, 0), 0.85, 0.52)]


static func _table(v: int) -> Array:
	var out: Array = []
	if v == 0:
		# picnic table: top, two benches, A-frame legs; open underneath
		out.append(C.box(WOOD, Vector3(0, 0.78, 0), Vector3(2.6, 0.08, 0.94)))
		for sz in [-1.0, 1.0]:
			out.append(C.box(WOOD, Vector3(0, 0.4, sz * 0.49), Vector3(2.5, 0.06, 0.22)))
		for sx in [-0.85, 0.85]:
			for sz in [-1.0, 1.0]:
				out.append(C.obox(WOOD, Transform3D(Basis(Vector3.RIGHT, sz * 0.44), Vector3(sx, 0.43, sz * 0.33)),
					Vector3(0.09, 0.88, 0.07)))
		return out
	# trestle table with four stools
	out.append(C.box(WOOD, Vector3(0, 0.74, 0), Vector3(2.6, 0.12, 0.8)))
	for sx in [-0.95, 0.95]:
		for sg in [-1.0, 1.0]:
			out.append(C.obox(STEEL, Transform3D(Basis(Vector3.RIGHT, sg * 0.28), Vector3(sx, 0.4, 0)), Vector3(0.07, 0.78, 0.07)))
	for sx in [-0.6, 0.6]:
		for sz in [-1.0, 1.0]:
			out.append(C.cyl(WOOD, Vector3(sx, 0, sz * 0.42), 0.15, 0.43))
	return out


static func _stall(v: int) -> Array:
	var L := 3.2
	var hw := 0.9
	# back wall, four posts, counter; the front between the counter and the awning stays open (the window)
	var out: Array = [C.box(WOOD, Vector3(0, 0, -hw + 0.05), Vector3(L - 0.2, 2.0, 0.08)),
		C.box(WOOD, Vector3(0, 0, 0.42), Vector3(L - 0.1, 0.88, 0.46)),
		C.box(WOOD, Vector3(0, 0.88, 0.42), Vector3(L, 0.06, 0.58))]
	for sx in [-1.0, 1.0]:
		out.append(C.box(WOOD, Vector3(sx * (L * 0.5 - 0.07), 0, -hw + 0.07), Vector3(0.13, 2.35, 0.13)))
		out.append(C.box(WOOD, Vector3(sx * (L * 0.5 - 0.07), 0, hw - 0.1), Vector3(0.12, 2.12, 0.12)))
	var awning := [Vector2(-hw, 2.4), Vector2(hw, 2.1), Vector2(hw, 2.04), Vector2(-hw, 2.34)]
	if v == 1:
		awning = [Vector2(-hw, 2.1), Vector2(0.0, 2.4), Vector2(hw, 2.1), Vector2(hw, 2.04), Vector2(-hw, 2.04)]
	out.append(C.prism_x(CombatMaterial.CLOTH, awning, -L * 0.5, L * 0.5))
	return out


static func _hay(v: int) -> Array:
	if v == 0:
		# stepped stack: 2 x 2 bales, 2 across, 1 on top
		return [C.box(HAY, Vector3.ZERO, Vector3(2.26, 0.6, 2.26)), C.box(HAY, Vector3(0, 0.6, 0), Vector3(1.9, 0.6, 1.9)),
			C.box(HAY, Vector3(0, 1.2, 0), Vector3(1.5, 0.6, 1.0))]
	var out: Array = []
	for p in [Vector3(-0.58, 0, -0.58), Vector3(0.58, 0, -0.58), Vector3(-0.58, 0, 0.58), Vector3(0.58, 0, 0.58)]:
		out.append(C.cyl(HAY, p, 0.58, 0.85))
	out.append(C.cyl(HAY, Vector3(0, 0.85, 0), 0.58, 0.85))
	return out


static func _dumpster(v: int) -> Array:
	var L := 2.4
	if v == 0:
		var prof := [Vector2(-0.45, 0.0), Vector2(0.45, 0.0), Vector2(0.5, 0.2), Vector2(0.6, 1.0), Vector2(0.6, 1.06),
			Vector2(0.3, 1.2), Vector2(-0.3, 1.2), Vector2(-0.6, 1.06), Vector2(-0.6, 1.0), Vector2(-0.5, 0.2)]
		return [C.prism_x(STEEL, prof, -L * 0.5, L * 0.5)]
	var skip := [Vector2(-0.4, 0.0), Vector2(0.4, 0.0), Vector2(0.45, 0.1), Vector2(0.6, 1.06), Vector2(-0.6, 1.06),
		Vector2(-0.45, 0.1)]
	return [C.prism_x(STEEL, skip, -L * 0.5, L * 0.5)]


static func _fence(v: int) -> Array:
	var H := 1.25
	match v:
		0:
			# chain-link: the mesh panel (rounds pass) on posts
			return [C.span_box(MESH, Vector3(-1.0, 0.08, -0.03), Vector3(1.0, H, 0.03), true)]
		1:
			# picket: kerb plus pickets as one board panel (wood: rounds pass at half punch)
			return [C.span_box(WOOD, Vector3(-1.0, 0.0, -0.08), Vector3(1.0, 1.1, 0.03), true)]
	# ranch: posts and three rails, open between the rails
	var out: Array = []
	for sx in [-1.0, 1.0]:
		out.append(C.box(WOOD, Vector3(sx * 0.93, 0, 0), Vector3(0.14, H, 0.14)))
	for y in [0.28, 0.66, 1.04]:
		out.append(C.span_box(WOOD, Vector3(-1.0, y, 0.055), Vector3(1.0, y + 0.12, 0.125), true))
	return out
