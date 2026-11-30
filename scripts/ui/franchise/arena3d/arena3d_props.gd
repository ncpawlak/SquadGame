class_name Arena3DProps
extends RefCounted
## Builds each ArenaMap prop kind out of primitives into Arena3DBatch meshes. A prop is modelled in its
## own frame: local +x runs along the long side of its rect, local +z across it, +y up (so a car's length
## is always along its long side). `solid` takes the opaque props, `glass` the translucent bits (water,
## chain-link). Heights: tall blockers 3-3.6 m, low cover up to ~1.5 m, fences 1.2 m (see FpsArena).

const COLORS := {
	&"wall": Color(0.62, 0.58, 0.52), &"pillar": Color(0.66, 0.66, 0.68), &"container": Color(0.7, 0.35, 0.2),
	&"bleachers": Color(0.55, 0.55, 0.6), &"tree": Color(0.2, 0.45, 0.2), &"hedge": Color(0.16, 0.4, 0.17),
	&"car": Color(0.3, 0.4, 0.6), &"truck": Color(0.55, 0.45, 0.3), &"bus": Color(0.9, 0.7, 0.15),
	&"dumpster": Color(0.2, 0.42, 0.32), &"barrels": Color(0.6, 0.25, 0.2), &"sandbags": Color(0.68, 0.6, 0.42),
	&"barrier": Color(0.72, 0.7, 0.68), &"stall": Color(0.7, 0.5, 0.3), &"crate": Color(0.6, 0.45, 0.25),
	&"planter": Color(0.55, 0.52, 0.48), &"dugout": Color(0.4, 0.42, 0.48), &"boat": Color(0.25, 0.5, 0.7),
	&"cabana": Color(0.85, 0.6, 0.4), &"hay": Color(0.82, 0.68, 0.3), &"table": Color(0.58, 0.42, 0.3),
	&"fence": Color(0.55, 0.57, 0.6), &"pad": Color(0.56, 0.56, 0.58), &"grass": Color(0.26, 0.52, 0.26),
	&"boards": Color(0.52, 0.38, 0.25), &"dirt": Color(0.62, 0.45, 0.3), &"water": Color(0.22, 0.52, 0.78),
}
const CONTAINER_COLS: Array[Color] = [Color(0.72, 0.3, 0.2), Color(0.2, 0.36, 0.62), Color(0.85, 0.5, 0.15),
	Color(0.2, 0.48, 0.34), Color(0.55, 0.57, 0.6), Color(0.62, 0.2, 0.22)]
const CAR_COLS: Array[Color] = [Color(0.7, 0.12, 0.12), Color(0.15, 0.3, 0.6), Color(0.85, 0.85, 0.87),
	Color(0.12, 0.12, 0.14), Color(0.8, 0.65, 0.15), Color(0.2, 0.5, 0.35), Color(0.5, 0.52, 0.55)]
const GLASS := Color(0.1, 0.14, 0.2)
const WOOD := Color(0.55, 0.4, 0.26)
const DARK := Color(0.12, 0.12, 0.13)


static func _hash(c: Vector2) -> int:
	return absi((int(roundf(c.x * 10.0)) * 73856093) ^ (int(roundf(c.y * 10.0)) * 19349663))


static func _shade(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1), c.a)


## Adds one prop. `tint_hex` is the field's optional per-prop colour ("" or a #rrggbb; anything else is ignored).
static func add(solid: Arena3DBatch, glass: Arena3DBatch, kind: StringName, r: Rect2, surface: String, tint_hex: String) -> void:
	var c := r.get_center()
	var long_x := r.size.x >= r.size.y
	var L := maxf(r.size.x, r.size.y)
	var W := minf(r.size.x, r.size.y)
	var hh := _hash(c)
	var rnd := float(hh % 1000) / 1000.0
	var yaw := 0.0 if long_x else PI * 0.5
	if (hh / 1000) % 2 == 0:
		yaw += PI
	# Fronts (stands, dugouts, stalls) face the middle of the field: local +z points away from it.
	if kind in [&"bleachers", &"dugout", &"stall", &"cabana"]:
		if long_x:
			yaw = 0.0 if c.y >= 0.0 else PI
		else:
			yaw = PI * 0.5 if c.x >= 0.0 else -PI * 0.5
	var base := Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, 0.0, c.y))
	var col: Color = COLORS.get(kind, Color(0.5, 0.5, 0.5))
	var has_tint := tint_hex != "" and Color.html_is_valid(tint_hex)
	if has_tint:
		col = Color.html(tint_hex)
	col = _shade(col, 0.92 + 0.16 * rnd)
	match kind:
		&"wall": _wall(solid, base, L, W, col, rnd)
		&"pillar": _pillar(solid, base, L, W, col)
		&"container": _container(solid, base, L, W, col if has_tint else CONTAINER_COLS[hh % CONTAINER_COLS.size()])
		&"bleachers": _bleachers(solid, base, L, W, col, hh)
		&"tree": _tree(solid, base, L, W, rnd, surface)
		&"hedge": _hedge(solid, base, L, W, col)
		&"car": _car(solid, base, L, W, col if has_tint else CAR_COLS[hh % CAR_COLS.size()])
		&"truck": _truck(solid, base, L, W, col)
		&"bus": _bus(solid, base, L, W, col)
		&"dumpster": _dumpster(solid, base, L, W, col)
		&"barrels": _barrels(solid, base, L, W, hh)
		&"sandbags": _sandbags(solid, base, L, W, col, hh)
		&"barrier": _barrier(solid, base, L, W, col)
		&"stall": _stall(solid, base, L, W, col, hh)
		&"crate": _crate(solid, base, L, W, col)
		&"planter": _planter(solid, base, L, W, col, hh)
		&"dugout": _dugout(solid, base, L, W, col)
		&"boat": _boat(solid, base, L, W, col)
		&"cabana": _cabana(solid, base, L, W, col)
		&"hay": _hay(solid, base, L, W, col, hh)
		&"table": _table(solid, base, L, W, col)
		&"fence": _fence(solid, glass, base, L, col)
		&"pad": _pad(solid, base, L, W, col, tint_hex == "interior")
		&"grass": solid.box(base, Vector3.ZERO, Vector3(L, 0.03, W), col)
		&"boards": _boards(solid, base, L, W, col)
		&"dirt": solid.add("cyl", base * Transform3D(Basis.from_scale(Vector3(L, 0.04, W)), Vector3(0, 0.02, 0)), col)
		&"water": glass.box(base, Vector3.ZERO, Vector3(L, 0.05, W), Color(col.r, col.g, col.b, 0.78))
		_: solid.box(base, Vector3.ZERO, Vector3(L, 1.2, W), col)


# --- tall blockers ------------------------------------------------------------------

static func _wall(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, rnd: float) -> void:
	var H := 3.0 + rnd * 0.5
	b.box(base, Vector3.ZERO, Vector3(L, H, W), col)
	b.box(base, Vector3.ZERO, Vector3(L + 0.04, 0.55, W + 0.04), _shade(col, 0.78))
	b.box(base, Vector3(0, H, 0), Vector3(L + 0.14, 0.16, W + 0.14), _shade(col, 1.12))
	if L * W > 10.0 and W > 1.4:
		# A building: rows of dark windows on both long faces.
		var n := int(L / 1.6)
		var x0 := -float(n - 1) * 0.8
		for side in [-1.0, 1.0]:
			for k in n:
				b.box(base, Vector3(x0 + k * 1.6, 1.35, side * (W * 0.5 + 0.015)), Vector3(0.8, 1.0, 0.04), GLASS)
				if H > 3.2:
					b.box(base, Vector3(x0 + k * 1.6, 2.5, side * (W * 0.5 + 0.015)), Vector3(0.8, 0.5, 0.04), GLASS)


static func _pillar(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	var rad := minf(L, W) * 0.5
	b.cyl(base, Vector3.ZERO, rad + 0.1, 0.35, _shade(col, 0.8))
	b.cyl(base, Vector3(0, 0.35, 0), rad, 2.95, col)
	b.cyl(base, Vector3(0, 3.3, 0), rad + 0.12, 0.25, _shade(col, 1.1))


static func _container(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	var H := 2.6
	b.box(base, Vector3.ZERO, Vector3(L, H, W), col)
	b.box(base, Vector3(0, H, 0), Vector3(L - 0.1, 0.06, W - 0.1), _shade(col, 0.75))
	var ribs := int(L / 0.45)
	var x0 := -L * 0.5 + 0.3
	for side in [-1.0, 1.0]:
		for k in ribs:
			b.box(base, Vector3(x0 + k * 0.45, 0.12, side * (W * 0.5 + 0.02)), Vector3(0.1, H - 0.24, 0.05), _shade(col, 0.8))
	for end in [-1.0, 1.0]:
		b.box(base, Vector3(end * (L * 0.5 + 0.02), 0.15, -W * 0.18), Vector3(0.05, H - 0.3, 0.07), _shade(col, 1.25))
		b.box(base, Vector3(end * (L * 0.5 + 0.02), 0.15, W * 0.18), Vector3(0.05, H - 0.3, 0.07), _shade(col, 1.25))
	b.box(base, Vector3(0, 0, 0), Vector3(L + 0.04, 0.12, W + 0.04), _shade(col, 0.6))


static func _bleachers(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, hh: int) -> void:
	var n := 5
	var d := W / n
	var seat := Color(0.2, 0.35, 0.65) if hh % 2 == 0 else Color(0.7, 0.2, 0.2)
	for i in n:
		var h := 0.5 + i * 0.5
		var z := -W * 0.5 + (i + 0.5) * d
		b.box(base, Vector3(0, 0, z), Vector3(L, h, d), col)
		b.box(base, Vector3(0, h, z - d * 0.2), Vector3(L - 0.1, 0.07, d * 0.5), seat if i % 2 == 0 else _shade(seat, 0.8))
	b.box(base, Vector3(-L * 0.5 + 0.05, 0, 0), Vector3(0.1, 0.5 + n * 0.5, W), _shade(col, 0.7))
	b.box(base, Vector3(L * 0.5 - 0.05, 0, 0), Vector3(0.1, 0.5 + n * 0.5, W), _shade(col, 0.7))


static func _tree(b: Arena3DBatch, base: Transform3D, L: float, W: float, rnd: float, surface: String) -> void:
	var rad := minf(L, W) * 0.5
	if surface == "sand":
		# Palm: leaning trunk and a crown of drooping fronds.
		var lean := Transform3D(Basis(Vector3.BACK, 0.12 + rnd * 0.1), Vector3.ZERO)
		b.add("cyl", base * lean * Transform3D(Basis.from_scale(Vector3(0.36, 3.6, 0.36)), Vector3(0, 1.8, 0)), Color(0.45, 0.33, 0.22))
		var top := lean * Transform3D(Basis(), Vector3(0, 3.6, 0))
		for k in 7:
			var a := TAU * k / 7.0 + rnd * 3.0
			var fr := Basis(Vector3.UP, a) * Basis(Vector3.BACK, -0.5)
			b.add("box", base * top * Transform3D(fr, Vector3.ZERO) * Transform3D(Basis.from_scale(Vector3(2.2, 0.05, 0.55)), Vector3(1.1, 0, 0)), Color(0.18, 0.5, 0.2).lerp(Color(0.3, 0.6, 0.25), rnd))
		b.sphere(base * top, Vector3(0.0, 0.0, 0.0), Vector3(0.25, 0.25, 0.25), Color(0.4, 0.3, 0.15))
		return
	b.cyl(base, Vector3.ZERO, 0.2, 2.8, Color(0.4, 0.28, 0.18))
	var leaf := Color(0.17, 0.42, 0.18).lerp(Color(0.3, 0.52, 0.2), rnd)
	b.sphere(base, Vector3(0, 3.5, 0), Vector3(rad * 1.15, rad * 0.95, rad * 1.15), leaf)
	b.sphere(base, Vector3(rad * 0.45, 2.9, rad * 0.2), Vector3(rad * 0.8, rad * 0.65, rad * 0.8), _shade(leaf, 0.85))
	b.sphere(base, Vector3(-rad * 0.4, 3.1, -rad * 0.3), Vector3(rad * 0.75, rad * 0.65, rad * 0.75), _shade(leaf, 1.1))


static func _hedge(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3.ZERO, Vector3(L, 2.0, W), col)
	var n := maxi(1, int(L / 1.1))
	var x0 := -L * 0.5 + L / (2.0 * n)
	for k in n:
		b.sphere(base, Vector3(x0 + k * L / n, 2.0, 0), Vector3(L / n * 0.62, 0.35, W * 0.62), _shade(col, 1.0 + 0.12 * float(k % 2)))


# --- low cover ------------------------------------------------------------------------

static func _wheel(b: Arena3DBatch, base: Transform3D, x: float, z: float, r: float, w: float) -> void:
	b.add("cyl", base * Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(r * 2.0, w, r * 2.0)), Vector3(x, r, z)), DARK)


static func _car(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(0, 0.22, 0), Vector3(L, 0.55, W * 0.96), col)
	b.box(base, Vector3(-L * 0.04, 0.77, 0), Vector3(L * 0.52, 0.5, W * 0.86), GLASS)
	b.box(base, Vector3(-L * 0.04, 1.27, 0), Vector3(L * 0.5, 0.07, W * 0.84), col)
	b.box(base, Vector3(0, 0.15, 0), Vector3(L * 1.01, 0.1, W * 0.98), _shade(col, 0.5))
	for x in [-L * 0.31, L * 0.31]:
		for z in [-W * 0.5, W * 0.5]:
			_wheel(b, base, x, z, 0.33, 0.22)
	b.box(base, Vector3(L * 0.5, 0.45, -W * 0.3), Vector3(0.05, 0.12, 0.28), Color(1.0, 0.95, 0.7))
	b.box(base, Vector3(L * 0.5, 0.45, W * 0.3), Vector3(0.05, 0.12, 0.28), Color(1.0, 0.95, 0.7))


static func _truck(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(-L * 0.17, 0.3, 0), Vector3(L * 0.64, 1.45, W * 0.94), col)
	b.box(base, Vector3(L * 0.33, 0.3, 0), Vector3(L * 0.3, 1.05, W * 0.92), _shade(col, 0.8))
	b.box(base, Vector3(L * 0.39, 0.85, 0), Vector3(L * 0.17, 0.5, W * 0.88), GLASS)
	for x in [-L * 0.36, -L * 0.14, L * 0.36]:
		for z in [-W * 0.5, W * 0.5]:
			_wheel(b, base, x, z, 0.38, 0.28)


static func _bus(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(0, 0.3, 0), Vector3(L, 1.55, W * 0.96), col)
	b.box(base, Vector3(0, 0.95, 0), Vector3(L * 0.97, 0.5, W * 0.98), GLASS)
	b.box(base, Vector3(0, 1.85, 0), Vector3(L * 0.96, 0.06, W * 0.9), _shade(col, 0.8))
	for x in [-L * 0.3, L * 0.3]:
		for z in [-W * 0.5, W * 0.5]:
			_wheel(b, base, x, z, 0.42, 0.3)


static func _dumpster(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(0, 0.2, 0), Vector3(L, 0.95, W), col)
	b.box(base, Vector3(-L * 0.1, 1.15, 0), Vector3(L * 0.84, 0.07, W * 1.04), _shade(col, 0.55))
	b.box(base, Vector3(0, 0.15, 0), Vector3(L + 0.06, 0.08, W + 0.06), _shade(col, 0.5))
	b.box(base, Vector3(0, 1.0, 0), Vector3(L + 0.04, 0.1, W + 0.04), _shade(col, 0.7))
	for x in [-L * 0.4, L * 0.4]:
		for z in [-W * 0.4, W * 0.4]:
			b.box(base, Vector3(x, 0, z), Vector3(0.14, 0.2, 0.14), DARK)


static func _barrels(b: Arena3DBatch, base: Transform3D, L: float, W: float, hh: int) -> void:
	var nx := maxi(1, roundi(L / 0.85))
	var nz := maxi(1, roundi(W / 0.85))
	var cols: Array[Color] = [Color(0.65, 0.22, 0.18), Color(0.22, 0.38, 0.6), Color(0.3, 0.32, 0.34), Color(0.8, 0.55, 0.15)]
	for ix in nx:
		for iz in nz:
			var x := (ix + 0.5) / nx * L - L * 0.5
			var z := (iz + 0.5) / nz * W - W * 0.5
			var col := cols[(hh + ix * 3 + iz * 5) % cols.size()]
			b.cyl(base, Vector3(x, 0, z), 0.38, 1.0, col)
			b.cyl(base, Vector3(x, 0.45, z), 0.4, 0.07, _shade(col, 0.7))
			b.cyl(base, Vector3(x, 0.95, z), 0.4, 0.07, _shade(col, 0.7))


static func _sandbags(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, hh: int) -> void:
	var rows := 3
	for layer in rows:
		var n := maxi(1, int(L / 0.62) - layer)
		var step := (L - layer * 0.3) / n
		var x0 := -L * 0.5 + layer * 0.15 + step * 0.5
		for k in n:
			var j := float((hh + k * 7 + layer * 3) % 10) / 10.0
			b.sphere(base, Vector3(x0 + k * step + (0.15 if layer % 2 == 1 else 0.0), 0.2 + layer * 0.34, 0),
				Vector3(step * 0.56, 0.2, W * 0.5), _shade(col, 0.88 + 0.22 * j))


static func _barrier(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3.ZERO, Vector3(L, 0.35, W), col)
	b.box(base, Vector3(0, 0.35, 0), Vector3(L, 0.4, W * 0.68), col)
	var segs := maxi(2, int(L / 0.8))
	var seg := L / segs
	for k in segs:
		var c := Color(0.85, 0.2, 0.15) if k % 2 == 0 else Color(0.92, 0.92, 0.9)
		b.box(base, Vector3(-L * 0.5 + (k + 0.5) * seg, 0.75, 0), Vector3(seg, 0.4, W * 0.36), c)


static func _stall(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, hh: int) -> void:
	b.box(base, Vector3(0, 0, W * 0.15), Vector3(L, 0.95, W * 0.5), WOOD)
	for x in [-L * 0.5 + 0.06, L * 0.5 - 0.06]:
		for z in [-W * 0.5 + 0.06, W * 0.5 - 0.06]:
			b.cyl(base, Vector3(x, 0, z), 0.05, 2.35, _shade(WOOD, 0.8))
	var strips := maxi(2, int(L / 0.55))
	var sw := L * 1.06 / strips
	for k in strips:
		b.box(base, Vector3(-L * 0.53 + (k + 0.5) * sw, 2.3, 0), Vector3(sw, 0.07, W * 1.1), col if k % 2 == 0 else Color(0.93, 0.9, 0.82))
	var goods: Array[Color] = [Color(0.8, 0.2, 0.2), Color(0.9, 0.7, 0.2), Color(0.3, 0.6, 0.3), Color(0.3, 0.4, 0.7)]
	for k in maxi(2, int(L / 0.6)):
		b.box(base, Vector3(-L * 0.5 + 0.3 + k * 0.6, 0.95, W * 0.15), Vector3(0.35, 0.22, 0.3), goods[(hh + k) % goods.size()])


static func _crate(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	var H := minf(1.25, maxf(L, W) * 0.85)
	b.box(base, Vector3.ZERO, Vector3(L, H, W), col)
	for y in [0.0, H * 0.42, H - 0.08]:
		b.box(base, Vector3(0, y, 0), Vector3(L + 0.04, 0.09, W + 0.04), _shade(col, 0.72))
	for x in [-L * 0.5, L * 0.5]:
		for z in [-W * 0.5, W * 0.5]:
			b.box(base, Vector3(x, 0, z), Vector3(0.1, H, 0.1), _shade(col, 0.85))


static func _planter(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, hh: int) -> void:
	b.box(base, Vector3.ZERO, Vector3(L, 0.75, W), col)
	b.box(base, Vector3(0, 0.75, 0), Vector3(L - 0.2, 0.06, W - 0.2), Color(0.25, 0.17, 0.1))
	var n := maxi(1, roundi(L / 1.1))
	for k in n:
		var x := (k + 0.5) / n * L - L * 0.5
		b.sphere(base, Vector3(x, 1.0, 0), Vector3(minf(0.6, L / n * 0.5), 0.4, minf(0.6, W * 0.4)), Color(0.2, 0.5, 0.2).lerp(Color(0.35, 0.55, 0.25), float((hh + k) % 5) / 5.0))


static func _dugout(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(0, 0, W * 0.5 - 0.12), Vector3(L, 1.3, 0.24), col)
	b.box(base, Vector3(0, 0, W * 0.05), Vector3(L * 0.9, 0.45, 0.4), WOOD)
	for x in [-L * 0.5 + 0.08, L * 0.5 - 0.08]:
		b.cyl(base, Vector3(x, 0, -W * 0.5 + 0.1), 0.06, 1.5, _shade(col, 0.7))
		b.cyl(base, Vector3(x, 0, W * 0.5 - 0.1), 0.06, 1.5, _shade(col, 0.7))
	b.box(base, Vector3(0, 1.5, 0.0), Vector3(L + 0.2, 0.1, W + 0.2), _shade(col, 0.6))


static func _boat(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	var hl := L * 0.74
	var hw := W * 0.88
	b.box(base, Vector3(-L * 0.08, 0.2, 0), Vector3(hl, 0.7, hw), col)
	b.box(base, Vector3(-L * 0.08, 0.72, 0), Vector3(hl + 0.02, 0.12, hw + 0.02), Color(0.93, 0.93, 0.9))
	var s := hw * 0.7072
	b.add("box", base * Transform3D(Basis(Vector3.UP, PI * 0.25) * Basis.from_scale(Vector3(s, 0.7, s)), Vector3(-L * 0.08 + hl * 0.5, 0.55, 0)), col)
	b.box(base, Vector3(-L * 0.2, 0.9, 0), Vector3(L * 0.22, 0.5, W * 0.5), Color(0.92, 0.92, 0.9))
	b.box(base, Vector3(-L * 0.1, 1.05, 0), Vector3(0.05, 0.25, W * 0.46), GLASS)
	b.cyl(base, Vector3(-L * 0.2, 1.4, 0), 0.035, 1.5, Color(0.75, 0.75, 0.78))
	b.box(base, Vector3(0, 0, 0), Vector3(L * 0.55, 0.22, W * 0.5), Color(0.3, 0.25, 0.2))


static func _cabana(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	for x in [-L * 0.5 + 0.1, L * 0.5 - 0.1]:
		for z in [-W * 0.5 + 0.1, W * 0.5 - 0.1]:
			b.cyl(base, Vector3(x, 0, z), 0.07, 2.4, WOOD)
	b.box(base, Vector3(0, 0, W * 0.3), Vector3(L * 0.85, 1.05, W * 0.3), WOOD)
	b.box(base, Vector3(0, 1.05, W * 0.3), Vector3(L * 0.9, 0.06, W * 0.36), Color(0.9, 0.85, 0.75))
	b.add("pyr", base * Transform3D(Basis(Vector3.UP, PI * 0.25) * Basis.from_scale(Vector3(maxf(L, W) * 1.5, 0.9, maxf(L, W) * 1.5)), Vector3(0, 2.4 + 0.45, 0)), col)


static func _hay(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, hh: int) -> void:
	var n := maxi(1, roundi(L / 1.15))
	var rad := minf(0.62, W * 0.5)
	for k in n:
		var x := (k + 0.5) / n * L - L * 0.5
		var c := _shade(col, 0.88 + 0.2 * float((hh + k * 3) % 7) / 7.0)
		b.add("cyl", base * Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(rad * 2.0, W * 0.92, rad * 2.0)), Vector3(x, rad, 0)), c)
	if n >= 3:
		for k in n - 1:
			var x := (k + 1.0) / n * L - L * 0.5
			b.add("cyl", base * Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(rad * 2.0, W * 0.92, rad * 2.0)), Vector3(x, rad * 2.6, 0)), _shade(col, 1.05))


static func _table(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3(0, 0.78, 0), Vector3(L, 0.08, W), col)
	for x in [-L * 0.5 + 0.1, L * 0.5 - 0.1]:
		for z in [-W * 0.5 + 0.1, W * 0.5 - 0.1]:
			b.box(base, Vector3(x, 0, z), Vector3(0.08, 0.78, 0.08), _shade(col, 0.7))
	for side in [-1.0, 1.0]:
		b.box(base, Vector3(0, 0.42, side * (W * 0.5 + 0.28)), Vector3(L * 0.95, 0.06, 0.3), _shade(col, 0.85))


static func _fence(b: Arena3DBatch, glass: Arena3DBatch, base: Transform3D, L: float, col: Color) -> void:
	# Fences are thin (0.3 m rects): local x runs along the fence.
	var posts := maxi(2, int(L / 1.6) + 1)
	for k in posts:
		b.cyl(base, Vector3(-L * 0.5 + k * L / (posts - 1), 0, 0), 0.045, 1.25, col)
	b.box(base, Vector3(0, 1.2, 0), Vector3(L, 0.06, 0.06), col)
	b.box(base, Vector3(0, 0.05, 0), Vector3(L, 0.05, 0.05), col)
	glass.box(base, Vector3(0, 0.1, 0), Vector3(L, 1.1, 0.02), Color(0.7, 0.72, 0.75, 0.28))


# --- floor decals -----------------------------------------------------------------------

static func _pad(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color, interior: bool) -> void:
	if interior:
		col = Color(0.62, 0.52, 0.4)
	b.box(base, Vector3.ZERO, Vector3(L, 0.05, W), col)
	b.box(base, Vector3(0, 0.05, 0), Vector3(L - 0.2, 0.01, W - 0.2), _shade(col, 1.08))


static func _boards(b: Arena3DBatch, base: Transform3D, L: float, W: float, col: Color) -> void:
	b.box(base, Vector3.ZERO, Vector3(L, 0.08, W), col)
	var n := mini(120, int(L / 0.45))
	for k in n:
		b.box(base, Vector3(-L * 0.5 + (k + 1.0) * L / (n + 1.0), 0.08, 0), Vector3(0.03, 0.005, W), _shade(col, 0.6))
