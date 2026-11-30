class_name PropsStructures
extends RefCounted
## Walls, buildings, pillars, bleachers, dugout, cabana. Registers hand-built procedural models into the PropLibrary (see STYLE_GUIDE.md).
## Owned by one session: nobody else edits this file. Primitives live in structures_kit.gd.
##
## Kinds and variants (the mirrored copy of a prop takes the next variant, see PropLibrary.pick):
##   wall      slabs (thin walls, long facades; TILE_X, 2.4 m module): concrete panel, brick with windows, corrugated metal
##             buildings (min side > 1.6 m, not a long thin slab; STRETCH, three size classes, windows on all four sides):
##               town surfaces: brick walk-up, concrete office with a teal belt;  sand: pastel hip-roof shack, gable beach hut
##   pillar    round hazard column, chamfered pier, steel column with girder (UNIFORM)
##   bleachers stepped tiers, seat benches, aisles, back rail; two lengths x two looks (aluminium + teal, timber + rust)
##   dugout    block back wall with team stripe + flat roof; timber shed with gable roof
##   cabana    tiki hut with thatch hip roof and bar; striped canvas cabana with daybed
## Model contract: +Y up, +X long, origin bottom centre, back of fronted props at +Z (the open side faces -Z, toward the
## field), heights equal PropSpec.HEIGHT so the fitter keeps them at scale 1.

const Kit := preload("structures_kit.gd")

const NX := 2.4            ## wall slab module length
const WALL_H := 3.25
const PILLAR_H := 3.55
const BLEACHER_H := 3.0
const DUGOUT_H := 1.6
const CABANA_H := 3.3

const GLASS := Color(0.13, 0.19, 0.27)
const FRAME := Color(0.8, 0.78, 0.72)
const DARK := Color(0.16, 0.16, 0.17)
const HAZARD := Color(0.86, 0.68, 0.12)
const ROOF := Color(0.3, 0.31, 0.33)
const WOOD := Color(0.56, 0.41, 0.27)
const TEAL := Color(0.22, 0.43, 0.45)
const RUST := Color(0.62, 0.34, 0.2)

## Building styles: body, trim, accent, roof
const STYLES := [
	{"body": Color(0.6, 0.34, 0.27), "trim": Color(0.74, 0.7, 0.62), "accent": Color(0.78, 0.6, 0.2), "roof": Color(0.28, 0.28, 0.3)},
	{"body": Color(0.68, 0.66, 0.6), "trim": Color(0.8, 0.79, 0.74), "accent": Color(0.22, 0.43, 0.45), "roof": Color(0.3, 0.31, 0.33)},
	{"body": Color(0.62, 0.76, 0.68), "trim": Color(0.92, 0.9, 0.84), "accent": Color(0.76, 0.42, 0.28), "roof": Color(0.72, 0.6, 0.36)},
	{"body": Color(0.84, 0.62, 0.52), "trim": Color(0.93, 0.9, 0.82), "accent": Color(0.24, 0.5, 0.52), "roof": Color(0.26, 0.5, 0.52)},
]
## Native footprints of the building size classes (x, z).
const BUILDING_CLASSES := [Vector2(3.2, 2.8), Vector2(4.8, 4.2), Vector2(7.2, 6.4)]


static func register(lib: PropLibrary) -> void:
	for v in 3:
		lib.register(_model(&"wall", "st_slab_%d" % v, func(d: bool): return _slab(v, d), {
			"fit": PropSpec.Fit.TILE_X, "accept": func(r: Rect2, _s: String): return is_slab(r)}))
	for c in 3:
		for s in 4:
			var style := s
			var cls := c
			lib.register(_model(&"wall", "st_building_%d_%d" % [c, s], func(d: bool): return _building(style, cls, d), {
				"fit": PropSpec.Fit.STRETCH,
				"accept": func(r: Rect2, surf: String): return building_class(r) == cls and (style >= 2) == (surf == "sand")}))
	for v in 3:
		lib.register(_model(&"pillar", "st_pillar_%d" % v, func(d: bool): return _pillar(v, d), {
			"fit": PropSpec.Fit.UNIFORM, "height": PILLAR_H}))
	for c in 3:
		for v in 2:
			var cls := c
			lib.register(_model(&"bleachers", "st_bleachers_%d_%d" % [c, v], func(d: bool): return _bleachers(v, BLEACHER_LENGTHS[cls], d), {
				"accept": func(r: Rect2, _s: String): return bleacher_class(r) == cls}))
	for v in 2:
		lib.register(_model(&"dugout", "st_dugout_%d" % v, func(d: bool): return _dugout(v, d), {}))
		lib.register(_model(&"cabana", "st_cabana_%d" % v, func(d: bool): return _cabana(v, d), {}))


## Native lengths of the bleacher size classes.
const BLEACHER_LENGTHS := [5.0, 9.5, 14.0]


static func bleacher_class(r: Rect2) -> int:
	var l := maxf(r.size.x, r.size.y)
	return 0 if l < 7.5 else (1 if l < 12.0 else 2)


## Thin walls, long facades and stubs: tiled along the long side.
static func is_slab(r: Rect2) -> bool:
	var l := maxf(r.size.x, r.size.y)
	var w := minf(r.size.x, r.size.y)
	return w <= 1.6 or (l / w >= 3.0 and w <= 2.6)


## Building-like walls (thick, compact): size class 0..2 by the long side, -1 for slabs.
static func building_class(r: Rect2) -> int:
	if is_slab(r):
		return -1
	var l := maxf(r.size.x, r.size.y)
	return 0 if l <= 3.9 else (1 if l <= 6.3 else 2)


static func _model(kind: StringName, id: String, build: Callable, opts: Dictionary) -> PropModel:
	opts["mesh_low"] = build.call(false)
	return PropModel.from_mesh(kind, id, build.call(true), opts)


# --- wall slabs ---------------------------------------------------------------------------------

static func _slab(v: int, detail: bool) -> ArrayMesh:
	match v:
		0:
			return _slab_concrete(detail)
		1:
			return _slab_brick(detail)
	return _slab_metal(detail)


static func _slab_concrete(detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var body := Color(0.64, 0.62, 0.58)
	var dark := Color(0.46, 0.45, 0.44)
	var hx := NX * 0.5
	k.box(Vector3.ZERO, Vector3(NX, 0.55, 1.2), dark, 0.7)
	k.box(Vector3(0, 0.55, 0), Vector3(NX, 2.5, 1.0), body, 0.8)
	k.cbox(Vector3(0, 3.05, 0), Vector3(NX, 0.2, 1.3), 0.06, body * 1.12, 1.0, true)
	if detail:
		for sx in [-1.0, 1.0]:
			k.box(Vector3(sx * (hx - 0.09), 0.55, 0), Vector3(0.18, 2.5, 1.1), body * 1.05, 0.8)
		for s in [-1.0, 1.0]:
			k.panel(-hx + 0.18, hx - 0.18, 0.62, 0.8, s * 0.512, s, HAZARD * 0.9)
			for y in [1.55, 2.35]:
				k.panel(-hx + 0.18, hx - 0.18, y, y + 0.045, s * 0.512, s, dark)
			for x in [-0.6, 0.6]:
				k.panel(x - 0.02, x + 0.02, 0.84, 3.0, s * 0.512, s, dark * 1.1)
	else:
		for sx in [-1.0, 1.0]:
			k.box(Vector3(sx * (hx - 0.09), 0.55, 0), Vector3(0.18, 2.5, 1.1), body * 1.05, 0.8)
	return k.build()


static func _slab_brick(detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var st: Dictionary = STYLES[0]
	var brick: Color = st["body"]
	var trim: Color = st["trim"]
	var hx := NX * 0.5
	k.box(Vector3.ZERO, Vector3(NX, 0.45, 1.2), trim * 0.8, 0.7)
	k.box(Vector3(0, 0.45, 0), Vector3(NX, 2.6, 1.0), brick, 0.78)
	k.cbox(Vector3(0, 3.05, 0), Vector3(NX, 0.2, 1.3), 0.05, trim * 1.05, 1.0, true)
	for sx in [-1.0, 1.0]:
		k.box(Vector3(sx * (hx - 0.1), 0.45, 0), Vector3(0.2, 2.6, 1.08), trim * 0.96, 0.8)
	for f in 2:
		k.begin_face(f, hx, 0.5)
		for sx in [-1.0, 1.0]:
			k.window(sx * 0.58, 1.45, 0.66, 1.05, 0.06, GLASS, FRAME, detail)
			if detail:
				k.window(sx * 0.58, 2.55, 0.66, 0.5, 0.06, GLASS, FRAME, false)
		if detail:
			for y in [0.7, 1.0, 1.3, 2.05, 2.35, 2.9]:
				k.panel(-hx + 0.2, hx - 0.2, y, y + 0.04, 0.012, 1.0, brick * 0.74)
		k.pop()
	return k.build()


static func _slab_metal(detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var steel := Color(0.58, 0.62, 0.61)
	var conc := Color(0.6, 0.59, 0.56)
	var hx := NX * 0.5
	k.box(Vector3.ZERO, Vector3(NX, 0.45, 1.1), conc * 0.85, 0.7)
	var cz := 0.88 if detail else 0.97
	k.box(Vector3(0, 0.45, 0), Vector3(NX, 2.55, cz), steel * 0.85, 0.8)
	for s in [-1.0, 1.0]:
		if detail:
			k.corrugated(-hx, hx, 0.45, 3.0, s * 0.44, s, 10, 0.04, steel, 0.8)
		k.panel(-hx + 0.12, hx - 0.12, 0.47, 0.62, s * 0.487, s, RUST * 1.1)
		var gy0 := 2.3
		k.panel(-hx + 0.12, hx - 0.12, gy0, gy0 + 0.48, s * 0.49, s, GLASS * 1.1, 0.85)
		k.panel(-hx + 0.12, hx - 0.12, gy0 - 0.04, gy0, s * 0.492, s, FRAME * 0.8)
		k.panel(-hx + 0.12, hx - 0.12, gy0 + 0.48, gy0 + 0.52, s * 0.492, s, FRAME * 0.8)
		if detail:
			for x in [-0.6, 0.0, 0.6]:
				k.panel(x - 0.025, x + 0.025, gy0, gy0 + 0.48, s * 0.492, s, FRAME * 0.8)
	for sx in [-1.0, 1.0]:
		k.box(Vector3(sx * (hx - 0.06), 0.45, 0), Vector3(0.12, 2.55, 1.0), steel * 0.65, 0.8)
	k.cbox(Vector3(0, 3.0, 0), Vector3(NX, 0.25, 1.05), 0.07, steel * 1.15, 1.0, true)
	return k.build()


# --- buildings ----------------------------------------------------------------------------------

static func _building(style: int, cls: int, detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var P: Dictionary = STYLES[style]
	var body: Color = P["body"]
	var trim: Color = P["trim"]
	var accent: Color = P["accent"]
	var roofc: Color = P["roof"]
	var sz: Vector2 = BUILDING_CLASSES[cls]
	var bx := sz.x
	var bz := sz.y
	var sand := style >= 2
	var m := 0.5 if sand else 0.12
	var wx := bx - m
	var wz := bz - m
	var top := 2.45 if sand else 2.8
	k.box(Vector3.ZERO, Vector3(wx + 0.12, 0.42, wz + 0.12), trim * 0.78, 0.7)
	k.box(Vector3(0, 0.42, 0), Vector3(wx, top - 0.42, wz), body, 0.8)
	# facades
	for f in 4:
		var w := (wx if f < 2 else wz)
		k.begin_face(f, wx * 0.5, wz * 0.5)
		var n := maxi(1, int((w - 0.4) / 1.5))
		var pitch := w / n
		var ww := minf(0.8, pitch * 0.55)
		var door_i := n / 2
		if not detail:
			# LOW: ribbon glazing instead of single windows
			k.panel(-w * 0.5 + 0.15, w * 0.5 - 0.15, 1.3 - 0.5 if not sand else 0.92, 1.3 + 0.5 if not sand else 1.88, 0.012, 1.0, GLASS * 1.1, 0.85)
			if not sand:
				k.panel(-w * 0.5 + 0.15, w * 0.5 - 0.15, 2.08, 2.62, 0.012, 1.0, GLASS * 1.1, 0.9)
			if f == 0:
				k.door(-w * 0.5 + (door_i + 0.5) * pitch, 0.85, 1.75, accent * 0.55, trim, accent, 0.5)
			k.pop()
			continue
		for i in n:
			var cx := -w * 0.5 + (i + 0.5) * pitch
			if f == 0 and i == door_i:
				k.door(cx, 0.85, 1.75, accent * 0.55, trim, accent, 0.5)
			elif sand:
				k.window(cx, 1.4, ww, 0.95, 0.06, GLASS, trim, detail)
				if style == 2 and detail:
					for s in [-1.0, 1.0]:
						k.panel(cx + s * (ww * 0.5 + 0.26), cx + s * (ww * 0.5 + 0.06), 0.9, 1.9, 0.02, 1.0, accent)
			else:
				k.window(cx, 1.3, ww, 1.0, 0.06, GLASS, FRAME, detail)
			if not sand:
				k.window(cx, 2.35, ww, 0.55, 0.06, GLASS, FRAME, false)
		if style == 1:
			k.panel(-w * 0.5, w * 0.5, 1.9, 1.99, 0.012, 1.0, accent)
		elif style == 0 and detail:
			for y in [1.0, 2.62]:
				k.panel(-w * 0.5, w * 0.5, y, y + 0.1, 0.012, 1.0, trim * 0.95)
		elif style == 3 and detail:
			for i in n + 1:
				k.panel(-w * 0.5 + i * pitch - 0.03, -w * 0.5 + i * pitch + 0.03, 0.42, top, 0.012, 1.0, trim * 0.9)
		k.pop()
	if not sand and not detail:
		k.box(Vector3(0, top, 0), Vector3(bx, WALL_H - top, bz), trim * 1.05, 1.0)
		k.box(Vector3(0, WALL_H, 0), Vector3(bx - 0.28, 0.001, bz - 0.28), roofc, 1.0, false, Kit.SKIP_NZ | Kit.SKIP_PZ | Kit.SKIP_NX | Kit.SKIP_PX)
	elif not sand:
		k.cbox(Vector3(0, top, 0), Vector3(bx, 0.16, bz), 0.04, trim * 1.05, 1.0, true)
		var py := top + 0.16
		var ph := WALL_H - py
		k.box(Vector3(0, py, bz * 0.5 - 0.07), Vector3(bx, ph, 0.14), trim, 1.0, false)
		k.box(Vector3(0, py, -bz * 0.5 + 0.07), Vector3(bx, ph, 0.14), trim, 1.0, false)
		k.box(Vector3(bx * 0.5 - 0.07, py, 0), Vector3(0.14, ph, bz - 0.28), trim, 1.0, false)
		k.box(Vector3(-bx * 0.5 + 0.07, py, 0), Vector3(0.14, ph, bz - 0.28), trim, 1.0, false)
		k.box(Vector3(0, py, 0), Vector3(bx - 0.3, 0.03, bz - 0.3), roofc, 1.0)
		if detail:
			k.box(Vector3(bx * 0.18, py + 0.03, -bz * 0.12), Vector3(0.9, WALL_H - py - 0.03, 0.62), Color(0.55, 0.57, 0.58), 0.8)
			if cls > 0:
				k.box(Vector3(-bx * 0.22, py + 0.03, bz * 0.1), Vector3(0.8, 0.2, 0.7), trim * 0.9, 0.8)
	elif style == 2:
		k.tapered(Vector3(0, top, 0), Vector2(bx, bz), Vector2(bx * 0.28, bz * 0.28), WALL_H - top, roofc, true)
		if detail:
			k.tapered(Vector3(0, top, 0), Vector2(bx + 0.001, bz + 0.001), Vector2(bx * 0.9, bz * 0.9), 0.1, roofc * 0.7)
	else:
		k.gable(Vector3(0, top, 0), Vector3(bx, WALL_H - top, bz), roofc, true)
		if detail:
			k.box(Vector3(0, top - 0.02, bz * 0.5 - 0.1), Vector3(bx, 0.06, 0.2), trim * 0.9, 1.0, false)
	return k.build()


# --- pillars ------------------------------------------------------------------------------------

static func _pillar(v: int, detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var conc := Color(0.64, 0.64, 0.62)
	var segs := 10 if detail else 7
	match v:
		0:
			# Round column: footing, plinth, hazard-striped lower shaft, flared head, top slab.
			k.cbox(Vector3.ZERO, Vector3(2.0, 0.26, 2.0), 0.06, conc * 0.7, 0.7)
			k.cbox(Vector3(0, 0.26, 0), Vector3(1.5, 0.3, 1.5), 0.06, conc * 0.85, 0.75)
			k.prism(Vector3(0, 0.56, 0), 0.6, 2.45, segs, conc, 0.55, 0.0, 0.85)
			if detail:
				k.prism(Vector3(0, 0.56, 0), 0.63, 0.7, segs, HAZARD * 0.92, 0.62, 0.0, 0.8, false, DARK * 1.1)
			k.prism(Vector3(0, 3.0, 0), 0.55, 0.22, segs, conc * 1.05, 0.9, 0.0)
			k.cbox(Vector3(0, 3.22, 0), Vector3(1.75, 0.33, 1.75), 0.07, conc * 1.12, 1.0, true)
		1:
			# Chamfered square pier (octagonal) with steel bands and a corbelled head.
			k.cbox(Vector3.ZERO, Vector3(2.0, 0.22, 2.0), 0.05, conc * 0.7, 0.7)
			k.prism(Vector3(0, 0.22, 0), 0.82, 2.78, 8, conc * 0.96, 0.78, PI / 8.0, 0.8)
			if detail:
				k.prism(Vector3(0, 0.22, 0), 0.86, 0.6, 8, HAZARD * 0.9, 0.84, PI / 8.0, 0.8, false, DARK * 1.1)
				k.prism(Vector3(0, 1.6, 0), 0.81, 0.07, 8, DARK, 0.81, PI / 8.0)
				k.prism(Vector3(0, 2.35, 0), 0.8, 0.07, 8, DARK, 0.8, PI / 8.0)
			k.tapered(Vector3(0, 3.0, 0), Vector2(1.4, 1.4), Vector2(2.0, 2.0), 0.3, conc * 1.0)
			k.cbox(Vector3(0, 3.3, 0), Vector3(2.0, 0.25, 2.0), 0.06, conc * 1.12, 1.0, true)
		_:
			# Steel column carrying a girder.
			var steel := Color(0.4, 0.47, 0.44)
			k.cbox(Vector3.ZERO, Vector3(1.4, 0.28, 1.4), 0.05, Color(0.5, 0.5, 0.5) * 0.8, 0.7)
			k.box(Vector3(0, 0.28, 0), Vector3(0.22, 3.0, 0.7), steel * 0.9, 0.7)   # web
			k.box(Vector3(0, 0.28, 0.4), Vector3(0.6, 3.0, 0.12), steel, 0.75)      # flanges
			k.box(Vector3(0, 0.28, -0.4), Vector3(0.6, 3.0, 0.12), steel, 0.75)
			if detail:
				k.box(Vector3(0, 0.28, 0), Vector3(0.7, 0.5, 0.9), RUST * 0.9, 0.7)
				for sx in [-1.0, 1.0]:
					for sz in [-1.0, 1.0]:
						k.prism(Vector3(sx * 0.5, 0.28, sz * 0.5), 0.05, 0.1, 5, DARK, -1.0, 0.0)
			k.box(Vector3(0, 3.28, 0), Vector3(2.0, 0.12, 0.9), steel * 0.8, 1.0, true)
			k.box(Vector3(0, 3.4, 0), Vector3(2.0, 0.15, 0.2), steel * 1.1, 1.0)
			k.box(Vector3(0, 3.4, 0.34), Vector3(2.0, 0.15, 0.12), steel * 1.1, 1.0)
			k.box(Vector3(0, 3.4, -0.34), Vector3(2.0, 0.15, 0.12), steel * 1.1, 1.0)
	return k.build()


# --- bleachers ----------------------------------------------------------------------------------

static func _intervals(x0: float, x1: float, aisles: Array, gap: float) -> Array:
	var out: Array = []
	var a := x0
	for c in aisles:
		out.append(Vector2(a, c - gap * 0.5))
		a = c + gap * 0.5
	out.append(Vector2(a, x1))
	return out


static func _bleachers(v: int, X: float, detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var D := 4.2
	var n := 6
	var frame := Color(0.5, 0.52, 0.55) if v == 0 else Color(0.5, 0.37, 0.26)
	var tread := Color(0.72, 0.72, 0.7) if v == 0 else Color(0.66, 0.5, 0.33)
	var seat := Color(0.2, 0.5, 0.52) if v == 0 else Color(0.7, 0.38, 0.22)
	var front := -D * 0.5 + 0.4
	var dr := (D - 0.4 - 0.05) / n
	var aisles: Array = [0.0] if X < 8.0 else [-X * 0.25, X * 0.25]
	k.box(Vector3(0, 0, -D * 0.5 + 0.2), Vector3(X, 0.12, 0.4), Color(0.55, 0.55, 0.54), 0.8)
	for i in n:
		var yi := 0.3 + 0.36 * i
		var zc := front + (i + 0.5) * dr
		var zb := front + (i + 1) * dr - 0.15
		if not detail:
			k.box(Vector3(0, 0, zc), Vector3(X, yi, dr), frame, 0.72, false, Kit.SKIP_PZ)
			k.panel_up(-X * 0.5 + 0.12, X * 0.5 - 0.12, zb - 0.14, zb + 0.14, yi + 0.012, seat)
			continue
		k.box(Vector3(0, 0, zc), Vector3(X, yi - 0.04, dr), frame, 0.72)
		k.box(Vector3(0, yi - 0.04, zc), Vector3(X, 0.04, dr), tread, 1.0)
		for iv in _intervals(-X * 0.5 + 0.12, X * 0.5 - 0.12, aisles, 1.0):
			var w: float = iv.y - iv.x
			if w > 0.1:
				k.box(Vector3((iv.x + iv.y) * 0.5, yi, zb), Vector3(w, 0.26, 0.28), seat, 1.0)
		for c in aisles:
			k.panel_up(c - 0.45, c + 0.45, front + i * dr, front + (i + 1) * dr, yi + 0.012, tread * 0.8)
	var ytop := 0.3 + 0.36 * (n - 1)
	var zr := D * 0.5 - 0.08
	var posts := int(round(X / 1.5)) + 1
	if detail:
		for i in posts:
			k.box(Vector3(-X * 0.5 + 0.06 + i * (X - 0.12) / (posts - 1), ytop, zr), Vector3(0.06, BLEACHER_H - ytop - 0.06, 0.06), frame * 0.8, 1.0)
		k.box(Vector3(0, ytop + 0.5, zr), Vector3(X, 0.04, 0.04), frame * 0.9, 1.0)
	k.box(Vector3(0, BLEACHER_H - 0.06, zr), Vector3(X, 0.06, 0.08), frame * 1.15, 1.0)
	# back skirt: vertical braces on the rear face
	var braces := int(X / 1.2)
	if detail:
		for i in braces + 1:
			k.panel(-X * 0.5 + 0.1 + i * (X - 0.2) / braces - 0.04, -X * 0.5 + 0.1 + i * (X - 0.2) / braces + 0.04, 0.0, ytop - 0.04, D * 0.5 - 0.05 + 0.01, 1.0, DARK * 1.5, 0.8)
	return k.build()


# --- dugout -------------------------------------------------------------------------------------

static func _dugout(v: int, detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var X := 7.0
	var D := 2.4
	var stripe := TEAL if v == 0 else Color(0.8, 0.62, 0.2)
	k.box(Vector3.ZERO, Vector3(X - 0.1, 0.1, D - 0.1), Color(0.5, 0.5, 0.48), 0.7)
	if v == 0:
		var block := Color(0.6, 0.6, 0.58)
		k.box(Vector3(0, 0, 1.1), Vector3(X - 0.2, 1.5, 0.2), block, 0.75)
		k.panel(-X * 0.5 + 0.2, X * 0.5 - 0.2, 0.85, 1.2, 0.99, -1.0, stripe)
		for sx in [-1.0, 1.0]:
			k.box(Vector3(sx * (X * 0.5 - 0.1), 0, 0.15), Vector3(0.2, 1.5, 2.1), block * 0.95, 0.75)
		for x in ([-2.3, 0.0, 2.3] if detail else []):
			k.prism(Vector3(x, 0, -1.08), 0.07, 1.5, 6, Color(0.35, 0.37, 0.4), -1.0, 0.0, 0.8)
		k.cbox(Vector3(0, 1.46, 0), Vector3(X, 0.14, D), 0.04, Color(0.4, 0.42, 0.46), 1.0, true)
		k.box(Vector3(0, 1.26, -D * 0.5 + 0.03), Vector3(X, 0.22, 0.06), stripe, 1.0)
	else:
		var plank := WOOD
		var roofc := Color(0.32, 0.4, 0.36)
		k.box(Vector3(0, 0, 1.12), Vector3(X - 0.2, 1.35, 0.16), plank, 0.75)
		for sx in [-1.0, 1.0]:
			k.box(Vector3(sx * (X * 0.5 - 0.1), 0, 0.15), Vector3(0.16, 1.35, 2.1), plank * 0.92, 0.75)
		for x in ([-3.3, -1.1, 1.1, 3.3] if detail else [-1.1, 1.1]):
			k.box(Vector3(x, 0, -1.08), Vector3(0.14, 1.3, 0.14), plank * 0.7, 0.75, false, 0 if detail else Kit.SKIP_NZ | Kit.SKIP_NX | Kit.SKIP_PX)
		if detail:
			for i in 11:
				k.panel(-X * 0.5 + 0.3 + i * 0.6, -X * 0.5 + 0.3 + i * 0.6 + 0.03, 0.1, 1.35, 1.03, -1.0, plank * 0.6)
		k.panel(-X * 0.5 + 0.2, X * 0.5 - 0.2, 0.8, 1.05, 1.03, -1.0, stripe)
		k.gable(Vector3(0, 1.3, 0), Vector3(X, DUGOUT_H - 1.3, D), roofc, true)
		k.box(Vector3(0, 1.15, -D * 0.5 + 0.06), Vector3(X, 0.18, 0.06), stripe, 1.0)
	# bench, backrest, gear
	var seat := WOOD * 1.1
	k.box(Vector3(0, 0.42, 0.55), Vector3(6.4, 0.07, 0.42), seat, 1.0)
	for x in ([-2.8, -1.4, 0.0, 1.4, 2.8] if detail else [-2.8, 2.8]):
		k.box(Vector3(x, 0.0, 0.55), Vector3(0.12, 0.42, 0.34), DARK * 1.4, 0.7)
	k.box(Vector3(0, 0.62, 0.92), Vector3(6.4, 0.4, 0.05), seat * 0.85, 1.0)
	if detail:
		k.box(Vector3(-2.2, 0, -0.35), Vector3(0.7, 0.38, 0.42), Color(0.74, 0.44, 0.2), 0.8)
		k.box(Vector3(-2.2, 0.38, -0.35), Vector3(0.76, 0.06, 0.46), Color(0.85, 0.82, 0.74), 1.0)
		k.prism(Vector3(2.4, 0, -0.4), 0.17, 0.34, 8, Color(0.4, 0.42, 0.45), 0.21, 0.0, 0.8)
		k.box(Vector3(1.2, 1.0, 0.9), Vector3(2.6, 0.05, 0.14), seat * 0.8, 1.0)
		var hc: Array[Color] = [Color(0.75, 0.62, 0.2), Color(0.3, 0.5, 0.5), Color(0.55, 0.55, 0.58), Color(0.7, 0.42, 0.25), Color(0.3, 0.32, 0.36)]
		for i in 5:
			k.prism(Vector3(0.1 + i * 0.5, 1.05, 0.9), 0.1, 0.15, 6, hc[i], 0.07, 0.0)
	return k.build()


# --- cabana -------------------------------------------------------------------------------------

static func _cabana(v: int, detail: bool) -> ArrayMesh:
	var k := Kit.new()
	k.low = not detail
	var deck := WOOD * 0.9
	k.box(Vector3.ZERO, Vector3(2.9, 0.12, 2.9), deck, 0.75)
	if v == 0:
		var straw := Color(0.72, 0.6, 0.36)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				k.prism(Vector3(sx * 1.2, 0.12, sz * 1.2), 0.09, 2.2, 6 if detail else 4, WOOD * 0.8, -1.0, 0.0, 0.8)
		k.cbox(Vector3(0, 2.28, 0), Vector3(2.7, 0.1, 2.7), 0.03, WOOD * 0.7, 1.0, true)
		k.tapered(Vector3(0, 2.38, 0), Vector2(3.0, 3.0), Vector2(1.5, 1.5), 0.5, straw * 0.9, true)
		k.tapered(Vector3(0, 2.88, 0), Vector2(1.6, 1.6), Vector2(0.24, 0.24), CABANA_H - 2.88, straw * 1.05)
		# bar counter at the back, stools in front
		k.box(Vector3(0, 0.12, 0.85), Vector3(2.2, 0.9, 0.55), WOOD * 0.85, 0.75)
		k.cbox(Vector3(0, 1.02, 0.85), Vector3(2.4, 0.07, 0.7), 0.025, WOOD * 1.2, 1.0, true)
		if detail:
			for sx in [-0.55, 0.55]:
				k.prism(Vector3(sx, 0.12, 0.2), 0.17, 0.55, 6, RUST, 0.2, 0.0, 0.8)
			for i in 6:
				k.panel(-1.0 + i * 0.4, -1.0 + i * 0.4 + 0.25, 0.3, 0.9, 1.13, -1.0, WOOD * 0.65)
	else:
		var cream := Color(0.9, 0.87, 0.78)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				k.box(Vector3(sx * 1.2, 0.12, sz * 1.2), Vector3(0.1, 2.2, 0.1), cream * 0.9, 0.85)
		var n := 6 if detail else 3
		var ap := Vector3(0, CABANA_H - 0.1, 0)
		var eave := 2.4
		for f in 4:
			for i in n:
				var t0 := float(i) / n
				var t1 := float(i + 1) / n
				var a: Vector3
				var b: Vector3
				match f:
					0:
						a = Vector3(lerpf(-1.5, 1.5, t0), eave, 1.5)
						b = Vector3(lerpf(-1.5, 1.5, t1), eave, 1.5)
					1:
						a = Vector3(lerpf(-1.5, 1.5, t0), eave, -1.5)
						b = Vector3(lerpf(-1.5, 1.5, t1), eave, -1.5)
					2:
						a = Vector3(1.5, eave, lerpf(-1.5, 1.5, t0))
						b = Vector3(1.5, eave, lerpf(-1.5, 1.5, t1))
					_:
						a = Vector3(-1.5, eave, lerpf(-1.5, 1.5, t0))
						b = Vector3(-1.5, eave, lerpf(-1.5, 1.5, t1))
				var cc := Kit.col(TEAL if i % 2 == 0 else cream, 1.0)
				k.tri_out(a, b, ap, Vector3(0, 1.0, 0), cc)
				if detail:
					var vc := Kit.col(TEAL if i % 2 == 0 else cream, 0.9)
					var dy := Vector3(0, -0.2, 0)
					var n2 := (b - a).cross(Vector3.UP).normalized()
					var out := (a + b) * 0.5
					out.y = 0.0
					if n2.dot(out) < 0.0:
						n2 = -n2
					k.quad(a, b, b + dy, a + dy, n2, vc, vc, vc, vc)
		k.cbox(Vector3(0, CABANA_H - 0.1, 0), Vector3(0.12, 0.1, 0.12), 0.02, WOOD, 1.0, false)
		# daybed with cushions at the back
		k.box(Vector3(0, 0.12, 0.7), Vector3(2.0, 0.32, 1.1), WOOD * 0.8, 0.75)
		k.cbox(Vector3(0, 0.44, 0.7), Vector3(1.9, 0.14, 1.0), 0.05, cream, 1.0, false)
		if detail:
			k.cbox(Vector3(-0.6, 0.58, 1.05), Vector3(0.6, 0.18, 0.3), 0.05, TEAL * 1.1, 1.0)
			k.cbox(Vector3(0.6, 0.58, 1.05), Vector3(0.6, 0.18, 0.3), 0.05, RUST * 1.1, 1.0)
			k.prism(Vector3(1.0, 0.12, -0.5), 0.2, 0.4, 6, WOOD * 0.9, 0.17, 0.0, 0.8)
	return k.build()
