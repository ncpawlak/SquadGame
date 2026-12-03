class_name PropsNature
extends RefCounted
## Trees, palms, hedges. Registers hand-built procedural models into the PropLibrary (see STYLE_GUIDE.md).
## Owned by one session: nobody else edits this file.
##   tree:  oak (round), poplar (tall column), pine (conifer) on every surface except sand; two palms on sand only.
##   hedge: clipped round-topped hedge with blossom, boxy stepped hedge with pale patches (tiled along the rect).
## Every build is deterministic (NatureKit.h hash). Foliage keeps lit, upward facets on top for snow, and the
## vertex colour carries the baked darker undersides.

const TREE_HEIGHT := 4.3
const BARK := Color(0.58, 0.42, 0.28)
const BARK_D := Color(0.42, 0.3, 0.2)
const LEAF := Color(0.3, 0.58, 0.22)
const LEAF_ALT := Color(0.55, 0.68, 0.24)


static func register(lib: PropLibrary) -> void:
	var no_sand := func(_r: Rect2, surface: String) -> bool: return surface != "sand"
	var only_sand := func(_r: Rect2, surface: String) -> bool: return surface == "sand"
	lib.register(_model(&"tree", "nature_oak", _oak, {"accept": no_sand, "height": TREE_HEIGHT}))
	lib.register(_model(&"tree", "nature_poplar", _poplar, {"accept": no_sand, "height": TREE_HEIGHT}))
	lib.register(_model(&"tree", "nature_pine", _pine, {"accept": no_sand, "height": TREE_HEIGHT}))
	lib.register(_model(&"tree", "nature_palm_a", func(d: bool): return _palm(0, d), {"accept": only_sand, "height": TREE_HEIGHT}))
	lib.register(_model(&"tree", "nature_palm_b", func(d: bool): return _palm(1, d), {"accept": only_sand, "height": TREE_HEIGHT}))
	lib.register(_model(&"hedge", "nature_hedge_round", func(d: bool): return _hedge(0, d), {}))
	lib.register(_model(&"hedge", "nature_hedge_box", func(d: bool): return _hedge(1, d), {}))


static func _model(kind: StringName, id: String, build: Callable, opts: Dictionary) -> PropModel:
	opts["mesh_low"] = build.call(false)
	return PropModel.from_mesh(kind, id, build.call(true), opts)


# --- trees -----------------------------------------------------------------------------

static func _trunk(k: NatureKit, pts: Array, radii: Array, segs: int) -> void:
	for i in pts.size() - 1:
		k.limb(pts[i], pts[i + 1], radii[i], radii[i + 1], segs, BARK_D if i == 0 else BARK.lerp(BARK_D, 0.15 * (i % 2)))


## Round oak: forked trunk, one big crown ringed by smaller clumps, pale highlight patches on top.
static func _oak(d: bool) -> ArrayMesh:
	var k := NatureKit.new()
	var sg := 7 if d else 5
	_trunk(k, [Vector3(0, 0, 0), Vector3(0.02, 0.45, 0), Vector3(0, 1.6, 0.04), Vector3(0.08, 2.7, 0)], [0.42, 0.3, 0.22, 0.14], sg)
	if d:
		k.limb(Vector3(0, 1.9, 0.02), Vector3(0.85, 2.85, 0.25), 0.11, 0.06, 5, BARK)
		k.limb(Vector3(0, 2.1, 0.02), Vector3(-0.8, 2.9, -0.3), 0.1, 0.06, 5, BARK)
		k.limb(Vector3(0, 1.6, 0.04), Vector3(0.1, 2.35, 0.8), 0.09, 0.05, 5, BARK)
	var segs := 8 if d else 6
	var rings := 4 if d else 3
	var parts := [
		[Vector3(0.0, 3.2, 0.0), Vector3(1.25, 0.98, 1.25), 1.0],
		[Vector3(0.95, 2.75, 0.3), Vector3(0.88, 0.7, 0.86), 0.92],
		[Vector3(-0.92, 2.9, -0.25), Vector3(0.9, 0.72, 0.84), 1.05],
		[Vector3(0.25, 2.65, -0.95), Vector3(0.8, 0.62, 0.8), 0.88],
		[Vector3(-0.3, 2.62, 0.95), Vector3(0.8, 0.62, 0.8), 0.96],
		[Vector3(0.12, 3.72, 0.08), Vector3(0.86, 0.6, 0.86), 1.1],
	]
	if not d:
		parts = [parts[0], parts[1], parts[2], parts[5]]
	for i in parts.size():
		var p: Array = parts[i]
		k.clump(p[0], p[1], LEAF * (p[2] as float), 11 + i * 5, segs, rings, 0.13, LEAF_ALT)
	if d:
		for i in 3:
			var a := 1.3 + i * 2.1
			k.clump(Vector3(cos(a) * 0.65, 3.95 - i * 0.05, sin(a) * 0.55), Vector3(0.38, 0.26, 0.38), Color(0.5, 0.65, 0.24), 70 + i, 6, 3, 0.1, Color(0.6, 0.62, 0.2))
	return k.build()


## Poplar: a narrow stack of offset clumps, fresher and lighter green.
static func _poplar(d: bool) -> ArrayMesh:
	var k := NatureKit.new()
	_trunk(k, [Vector3(0, 0, 0), Vector3(0, 0.5, 0), Vector3(0.02, 1.9, 0)], [0.3, 0.21, 0.13], 6 if d else 5)
	var col := Color(0.36, 0.64, 0.24)
	var alt := Color(0.62, 0.72, 0.26)
	var segs := 8 if d else 6
	var rings := 4 if d else 3
	var parts := [
		[Vector3(0.0, 2.1, 0.0), Vector3(0.95, 0.82, 0.95), 0.9],
		[Vector3(0.18, 2.8, -0.1), Vector3(0.98, 0.8, 0.94), 1.0],
		[Vector3(-0.14, 3.45, 0.1), Vector3(0.88, 0.78, 0.86), 1.05],
		[Vector3(0.05, 4.0, 0.0), Vector3(0.6, 0.48, 0.58), 1.12],
	]
	if d:
		parts.append([Vector3(0.7, 2.35, 0.3), Vector3(0.55, 0.5, 0.55), 0.85])
		parts.append([Vector3(-0.7, 2.6, -0.3), Vector3(0.55, 0.5, 0.55), 0.95])
		parts.append([Vector3(0.55, 3.2, -0.45), Vector3(0.5, 0.45, 0.5), 1.0])
	for i in parts.size():
		var p: Array = parts[i]
		k.clump(p[0], p[1], col * (p[2] as float), 31 + i * 7, segs, rings, 0.12, alt)
	return k.build()


## Pine: bare lower trunk, five ragged tiers getting narrower and lighter towards the tip.
static func _pine(d: bool) -> ArrayMesh:
	var k := NatureKit.new()
	_trunk(k, [Vector3(0, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 1.3, 0)], [0.3, 0.2, 0.14], 6 if d else 4)
	var tiers := [[0.7, 1.55, 1.35], [1.4, 1.3, 1.3], [2.1, 1.05, 1.3], [2.8, 0.8, 1.25], [3.45, 0.5, 0.85]]
	var segs := 10 if d else 6
	var n := tiers.size() if d else 4
	for i in n:
		var t: Array = tiers[i]
		if not d and i == 3:
			t = tiers[4]
		var col := Color(0.2, 0.48, 0.28).lerp(Color(0.36, 0.62, 0.32), float(i) / 4.0)
		k.tier(Vector3(0, t[0], 0), t[1], t[2], segs, col, 5 + i * 3, 0.18, 0.62, i * 0.55)
		if d:
			# inner bough layer, staggered, makes the tiers read as dense shaggy foliage
			k.tier(Vector3(0, t[0] + 0.32, 0), t[1] * 0.86, t[2] * 0.95, segs, col * 1.12, 40 + i * 3, 0.22, 0.64, i * 0.55 + 0.3)
	return k.build()


## Palm: leaning ringed trunk, dark crown boot, coconuts, drooping curved fronds.
static func _palm(v: int, d: bool) -> ArrayMesh:
	var k := NatureKit.new()
	var lean := Vector3(1, 0, 0.12) if v == 0 else Vector3(-0.3, 0, 1)
	lean = lean.normalized()
	var ht := 3.35 if v == 0 else 3.1
	var bow := 0.9 if v == 0 else 0.75
	var n := 5 if d else 3
	var pts: Array = []
	var radii: Array = []
	for i in n + 1:
		var t := float(i) / n
		pts.append(lean * (bow * t * t) + Vector3(0, ht * t, 0))
		radii.append(lerpf(0.27, 0.15, t))
	for i in n:
		var ring := Color(0.5, 0.38, 0.25) if i % 2 == 0 else Color(0.4, 0.3, 0.2)
		if i == 0:
			ring = BARK_D
		k.limb(pts[i], pts[i + 1], radii[i], radii[i + 1], 6 if d else 4, ring)
	var top: Vector3 = pts[n]
	k.clump(top + Vector3(0, 0.05, 0), Vector3(0.3, 0.2, 0.3), Color(0.32, 0.24, 0.14), 3 + v, 6, 2, 0.1)
	var count := (10 if v == 0 else 9) if d else 6
	var seg := 4 if d else 2
	var col_a := Color(0.2, 0.52, 0.2) if v == 0 else Color(0.26, 0.58, 0.24)
	var col_b := Color(0.46, 0.7, 0.26) if v == 0 else Color(0.6, 0.74, 0.28)
	for i in count:
		var a := TAU * i / count + v * 0.4 + NatureKit.h(i, v) * 0.3
		var dir := Vector3(cos(a), 0, sin(a))
		var young := (i % 4 == 3)
		var len := (1.75 if not young else 1.2) + NatureKit.h(i, 40 + v) * 0.35
		var droop := 1.9 if not young else 0.7
		var rise := 0.95 if not young else 1.0
		k.frond(top + Vector3(0, 0.12, 0), dir, len, 0.5 if d else 0.5, rise, droop, col_a, col_b, seg)
	if d:
		for i in 3:
			var a := 0.8 + i * 2.1
			k.bead(top + Vector3(cos(a) * 0.22, -0.08, sin(a) * 0.22), 0.13, Color(0.45, 0.34, 0.16), 90 + i + v)
	return k.build()


# --- hedges ----------------------------------------------------------------------------

## Native tile 2.0 x 1.2, 2.2 high. Blossoms and pale clipped patches are small fixed-colour details.
static func _hedge(v: int, d: bool) -> ArrayMesh:
	var k := NatureKit.new()
	var L := 2.0
	var W := 1.2
	var col := Color(0.24, 0.5, 0.22) if v == 0 else Color(0.27, 0.53, 0.24)
	var dark := Color(0.14, 0.32, 0.16)
	k.bevel_box(Vector3(0, 0, 0), Vector3(L, 0.55, W), 0.1, dark)
	if v == 0:
		k.bevel_box(Vector3(0, 0.35, 0), Vector3(L, 1.5, W * 0.96), 0.2, col)
		if d:
			for i in 3:
				var x := -0.62 + i * 0.62
				k.clump(Vector3(x, 1.72, 0), Vector3(0.52, 0.5, 0.56), col * 1.12, 17 + i * 5, 8, 3, 0.07, Color(0.34, 0.54, 0.22), 0.7)
			for i in 12:
				var side := 1.0 if i % 2 == 0 else -1.0
				var px := -0.85 + NatureKit.h(i, 3) * 1.7
				var py := 0.75 + NatureKit.h(i, 5) * 1.25
				var pc := Color(0.86, 0.45, 0.6) if i % 3 != 0 else Color(0.95, 0.9, 0.6)
				k.bead(Vector3(px, py, side * W * 0.5 * 0.97), 0.075, pc, 60 + i)
		else:
			k.clump(Vector3(-0.5, 1.7, 0), Vector3(0.55, 0.5, 0.56), col * 1.12, 17, 6, 2, 0.07, Color(-1, 0, 0), 0.7)
			k.clump(Vector3(0.5, 1.7, 0), Vector3(0.55, 0.5, 0.56), col * 1.12, 22, 6, 2, 0.07, Color(-1, 0, 0), 0.7)
	else:
		if d:
			k.bevel_box(Vector3(0, 0.4, 0), Vector3(L, 1.2, W * 0.98), 0.1, col)
			k.bevel_box(Vector3(0, 1.45, 0), Vector3(L, 0.6, W * 0.84), 0.14, col * 1.12)
			k.bevel_box(Vector3(0, 1.95, 0), Vector3(L * 0.82, 0.25, W * 0.66), 0.1, col * 1.22)
		else:
			k.frustum(Vector3(0, 0.4, 0), Vector2(L, W * 0.98), Vector2(L * 0.84, W * 0.7), 1.8, 0.0, col * 1.08)
		if d:
			for i in 5:
				var side := 1.0 if i % 2 == 0 else -1.0
				var px := -0.8 + i * 0.4
				k.clump(Vector3(px, 0.9 + NatureKit.h(i, 9) * 0.5, side * W * 0.49), Vector3(0.27, 0.2, 0.08), Color(0.46, 0.6, 0.24), 40 + i, 6, 2, 0.08, Color(-1, 0, 0), 0.85)
			for i in 8:
				var side := 1.0 if i % 2 == 0 else -1.0
				k.bead(Vector3(-0.85 + NatureKit.h(i, 7) * 1.7, 0.7 + NatureKit.h(i, 11) * 1.0, side * W * 0.5 * 0.98), 0.07, Color(0.95, 0.85, 0.3) if i % 2 == 0 else Color(0.95, 0.95, 0.9), 80 + i)
	return k.build()
