class_name ProceduralSpecsWorld
extends RefCounted
## ProceduralColliders specs of the structures (PropsStructures, ids `st_*`) and the nature props (PropsNature,
## `nature_*`), in the coordinates the builders draw them in (+X long, +Y up, origin bottom centre; PropModel.norm_xf
## carries them onto the normalised model).

const C := preload("res://scripts/combat/procedural_colliders.gd")
const WOOD := CombatMaterial.WOOD
const STEEL := CombatMaterial.STEEL
const CONCRETE := CombatMaterial.CONCRETE
const FOLIAGE := CombatMaterial.FOLIAGE
const HAY := CombatMaterial.HAY
const CLOTH := CombatMaterial.CLOTH
const NX := 2.4   # PropsStructures.NX: the wall slab module


static func parts(id: String) -> Array:
	if id.begins_with("st_slab_"):
		return _slab(int(id.substr(8)))
	if id.begins_with("st_building_"):
		return [{"m": CONCRETE, "convex": true}]
	if id.begins_with("st_pillar_"):
		return _pillar(int(id.substr(10)))
	if id.begins_with("st_bleachers_"):
		var cv := id.substr(13).split("_")
		return _bleachers(int(cv[1]), [5.0, 9.5, 14.0][clampi(int(cv[0]), 0, 2)])
	if id.begins_with("st_dugout_"):
		return _dugout(int(id.substr(10)))
	if id.begins_with("st_cabana_"):
		return _cabana(int(id.substr(10)))
	if id.begins_with("nature_hedge"):
		return [{"m": FOLIAGE, "aabb": true, "span": true}]
	match id:
		"nature_oak":
			return [C.limb(WOOD, Vector3.ZERO, Vector3(0, 1.6, 0), 0.42, 0.22),
				C.limb(WOOD, Vector3(0, 1.6, 0), Vector3(0.08, 2.7, 0), 0.22, 0.14),
				C.blob(FOLIAGE, Vector3(0, 3.45, 0), 1.3, 0.85)]
		"nature_poplar":
			return [C.limb(WOOD, Vector3.ZERO, Vector3(0, 1.9, 0), 0.3, 0.13), C.blob(FOLIAGE, Vector3(0, 2.9, 0), 0.95, 1.6)]
		"nature_pine":
			var cone := PackedVector3Array([Vector3(0, 4.3, 0)])
			for i in 6:
				var t := TAU * i / 6.0
				cone.append(Vector3(cos(t) * 1.55, 0.7, sin(t) * 1.55))
				cone.append(Vector3(cos(t) * 0.5, 3.45, sin(t) * 0.5))
			return [C.limb(WOOD, Vector3.ZERO, Vector3(0, 1.3, 0), 0.3, 0.14), C.hull(FOLIAGE, cone)]
		"nature_palm_a":
			return _palm(Vector3(1, 0, 0.12).normalized(), 3.35, 0.9)
		"nature_palm_b":
			return _palm(Vector3(-0.3, 0, 1).normalized(), 3.1, 0.75)
	return []


static func _slab(v: int) -> Array:
	var hx := NX * 0.5
	match v:
		0:
			return [C.span_box(CONCRETE, Vector3(-hx, 0, -0.6), Vector3(hx, 0.55, 0.6), true),
				C.span_box(CONCRETE, Vector3(-hx, 0.55, -0.5), Vector3(hx, 3.05, 0.5), true),
				C.span_box(CONCRETE, Vector3(-hx, 3.05, -0.65), Vector3(hx, 3.25, 0.65), true)]
		1:
			return [C.span_box(CONCRETE, Vector3(-hx, 0, -0.6), Vector3(hx, 0.45, 0.6), true),
				C.span_box(CONCRETE, Vector3(-hx, 0.45, -0.5), Vector3(hx, 3.05, 0.5), true),
				C.span_box(CONCRETE, Vector3(-hx, 3.05, -0.65), Vector3(hx, 3.25, 0.65), true)]
	return [C.span_box(CONCRETE, Vector3(-hx, 0, -0.55), Vector3(hx, 0.45, 0.55), true),
		C.span_box(STEEL, Vector3(-hx, 0.45, -0.5), Vector3(hx, 3.0, 0.5), true),
		C.span_box(STEEL, Vector3(-hx, 3.0, -0.525), Vector3(hx, 3.25, 0.525), true)]


static func _pillar(v: int) -> Array:
	match v:
		0:
			return [C.box(CONCRETE, Vector3.ZERO, Vector3(2.0, 0.26, 2.0)), C.box(CONCRETE, Vector3(0, 0.26, 0), Vector3(1.5, 0.3, 1.5)),
				C.cyl(CONCRETE, Vector3(0, 0.56, 0), 0.6, 2.66), C.box(CONCRETE, Vector3(0, 3.22, 0), Vector3(1.75, 0.33, 1.75))]
		1:
			return [C.box(CONCRETE, Vector3.ZERO, Vector3(2.0, 0.22, 2.0)), C.cyl(CONCRETE, Vector3(0, 0.22, 0), 0.82, 3.08),
				C.box(CONCRETE, Vector3(0, 3.3, 0), Vector3(2.0, 0.25, 2.0))]
	return [C.box(CONCRETE, Vector3.ZERO, Vector3(1.4, 0.28, 1.4)), C.box(STEEL, Vector3(0, 0.28, 0), Vector3(0.22, 3.0, 0.7)),
		C.box(STEEL, Vector3(0, 0.28, 0.4), Vector3(0.6, 3.0, 0.12)), C.box(STEEL, Vector3(0, 0.28, -0.4), Vector3(0.6, 3.0, 0.12)),
		C.box(STEEL, Vector3(0, 3.28, 0), Vector3(2.0, 0.27, 0.9))]


## Six rising steps, a seat plank on each; open between the plank and the next riser.
static func _bleachers(v: int, X: float) -> Array:
	var m := STEEL if v == 0 else WOOD
	var front := -1.7
	var dr := 0.625
	var out: Array = []
	for i in 6:
		var yi := 0.3 + 0.36 * i
		out.append(C.box(m, Vector3(0, 0, front + (i + 0.5) * dr), Vector3(X, yi, dr)))
		out.append(C.box(m, Vector3(0, yi, front + (i + 1) * dr - 0.15), Vector3(X, 0.26, 0.28)))
	return out


static func _dugout(v: int) -> Array:
	var out: Array = []
	if v == 0:
		out.append(C.box(CONCRETE, Vector3(0, 0, 1.1), Vector3(6.8, 1.5, 0.2)))
		for sx in [-1.0, 1.0]:
			out.append(C.box(CONCRETE, Vector3(sx * 3.4, 0, 0.15), Vector3(0.2, 1.5, 2.1)))
		out.append(C.box(STEEL, Vector3(0, 1.46, 0), Vector3(7.0, 0.14, 2.4)))
		out.append(C.box(STEEL, Vector3(0, 1.26, -1.17), Vector3(7.0, 0.22, 0.06)))
		for x in [-2.3, 0.0, 2.3]:
			out.append(C.cyl(STEEL, Vector3(x, 0, -1.08), 0.07, 1.5))
	else:
		out.append(C.box(WOOD, Vector3(0, 0, 1.12), Vector3(6.8, 1.35, 0.16)))
		for sx in [-1.0, 1.0]:
			out.append(C.box(WOOD, Vector3(sx * 3.42, 0, 0.15), Vector3(0.16, 1.35, 2.1)))
		for x in [-3.3, -1.1, 1.1, 3.3]:
			out.append(C.box(WOOD, Vector3(x, 0, -1.08), Vector3(0.14, 1.3, 0.14)))
		out.append(C.prism_x(STEEL, [Vector2(-1.2, 1.3), Vector2(0.0, 1.6), Vector2(1.2, 1.3)], -3.5, 3.5))
	out.append(C.box(WOOD, Vector3(0, 0.42, 0.55), Vector3(6.4, 0.07, 0.42)))
	out.append(C.box(WOOD, Vector3(0, 0.62, 0.92), Vector3(6.4, 0.4, 0.05)))
	return out


static func _cabana(v: int) -> Array:
	var out: Array = [C.box(WOOD, Vector3.ZERO, Vector3(2.9, 0.12, 2.9))]
	for sx in [-1.2, 1.2]:
		for sz in [-1.2, 1.2]:
			if v == 0:
				out.append(C.cyl(WOOD, Vector3(sx, 0.12, sz), 0.09, 2.2))
			else:
				out.append(C.box(WOOD, Vector3(sx, 0.12, sz), Vector3(0.1, 2.28, 0.1)))
	if v == 0:
		out.append(C.box(WOOD, Vector3(0, 2.28, 0), Vector3(2.7, 0.1, 2.7)))
		out.append(_roof(HAY, 1.5, 2.38, 3.3, 0.24))
		out.append(C.box(WOOD, Vector3(0, 0.12, 0.85), Vector3(2.2, 0.9, 0.55)))
		out.append(C.box(WOOD, Vector3(0, 1.02, 0.85), Vector3(2.4, 0.07, 0.7)))
	else:
		out.append(_roof(CLOTH, 1.5, 2.4, 3.2, 0.0))
		out.append(C.box(WOOD, Vector3(0, 0.12, 0.7), Vector3(2.0, 0.46, 1.1)))
	return out


## A square pyramid roof: half side `hs` at `y0` up to a top of half side `top` at `y1`.
static func _roof(m: StringName, hs: float, y0: float, y1: float, top: float) -> Dictionary:
	var pts := PackedVector3Array()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			pts.append(Vector3(sx * hs, y0, sz * hs))
			pts.append(Vector3(sx * maxf(top, 0.01), y1, sz * maxf(top, 0.01)))
	return C.hull(m, pts)


## A palm trunk leaning along `lean`, bowed: three tapered limbs.
static func _palm(lean: Vector3, ht: float, bow: float) -> Array:
	var out: Array = []
	var prev := Vector3.ZERO
	for i in 3:
		var t := (i + 1) / 3.0
		var p := lean * bow * t * t + Vector3(0, ht * t, 0)
		out.append(C.limb(WOOD, prev, p, lerpf(0.27, 0.15, i / 3.0), lerpf(0.27, 0.15, t)))
		prev = p
	return out
