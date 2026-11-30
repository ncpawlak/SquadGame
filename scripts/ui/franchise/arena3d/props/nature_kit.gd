class_name NatureKit
extends PropMeshKit
## Extra mesh helpers for the nature props (kept out of PropMeshKit): shaded foliage clumps with baked dark
## undersides, conifer tiers, tapered limbs between two points and curved two-sided palm fronds.
## All variation comes from `h()`, an integer hash, so every build is identical on every run.


## Deterministic 0..1 value from two ints.
static func h(a: int, b := 0) -> float:
	var x: int = ((a + 101) * 73856093) ^ ((b + 57) * 19349663)
	x = (x ^ (x >> 13)) * 1274126177
	x = (x ^ (x >> 16)) & 0x7fffffff
	return float(x % 10000) / 10000.0


## Faceted leaf clump: flat underside, strong bottom-to-top shade, per-face hue mix towards `alt` (r < 0 = none).
func clump(centre: Vector3, radii: Vector3, col: Color, seed_i: int, segs := 8, rings := 4, jitter := 0.12,
		alt := Color(-1, 0, 0), under := 0.66, squash := 0.78) -> void:
	var grid: Array = []
	for r in range(rings + 1):
		var row: Array = []
		var phi := PI * r / rings
		var cy := cos(phi)
		var ry := radii.y * (squash if cy < 0.0 else 1.0)
		for s in segs:
			var th := TAU * s / segs
			var j := 1.0 + (h(seed_i, r * 31 + s) - 0.5) * 2.0 * jitter
			if r == 0 or r == rings:
				j = 1.0
			row.append(centre + Vector3(sin(phi) * cos(th) * radii.x, cy * ry, sin(phi) * sin(th) * radii.z) * j)
		grid.append(row)
	for r in rings:
		for s in segs:
			var s2 := (s + 1) % segs
			var a: Vector3 = grid[r][s]
			var b: Vector3 = grid[r][s2]
			var c: Vector3 = grid[r + 1][s2]
			var d: Vector3 = grid[r + 1][s]
			var ny := ((a.y + b.y + c.y + d.y) * 0.25 - centre.y) / maxf(radii.y, 0.001)
			var t := clampf(ny * 0.5 + 0.5, 0.0, 1.0)
			var shade := lerpf(under, 1.2, pow(t, 0.85)) * (0.93 + 0.14 * h(seed_i, 700 + r * 17 + s))
			var base := col
			if alt.r >= 0.0:
				base = col.lerp(alt, h(seed_i, 900 + r * 13 + s) * 0.65)
			var cc := _lin(base, 0.0, shade)
			if r == 0:
				_poly([a, c, d], centre, cc)
			elif r == rings - 1:
				_poly([a, b, c], centre, cc)
			else:
				_poly([a, b, c, d], centre, cc)


## Conifer tier: ragged cone with a dark concave underside.
func tier(base: Vector3, r: float, ht: float, segs: int, col: Color, seed_i: int, rag := 0.16, under := 0.5, rot := 0.0) -> void:
	var apex := base + Vector3(0, ht, 0)
	var ring: Array = []
	for i in segs:
		var a := rot + TAU * i / segs
		var rr := r * (1.0 - rag * h(seed_i, i))
		var dy := -0.14 * ht if i % 2 == 0 else 0.0
		ring.append(base + Vector3(cos(a) * rr, dy, sin(a) * rr))
	var axis_ref := base + Vector3(0, ht * 0.25, 0)
	var c0 := base + Vector3(0, ht * 0.2, 0)
	for i in segs:
		var j := (i + 1) % segs
		var shade := 0.92 + 0.2 * h(seed_i, 50 + i)
		_poly([ring[i], ring[j], apex], axis_ref, _lin(col, 0.0, shade))
		_poly([c0, ring[j], ring[i]], apex, _lin(col, 0.0, under))


## Tapered round limb from `a` (radius ra) to `b` (radius rb), smooth sides, open ends.
func limb(a: Vector3, b: Vector3, ra: float, rb: float, segs: int, col: Color) -> void:
	var axis := (b - a).normalized()
	var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var shade0 := 0.85 + 0.25 * (0.5 + 0.5 * d0.y)
		var shade1 := 0.85 + 0.25 * (0.5 + 0.5 * d1.y)
		var c0 := _lin(col, 0.0, (shade0 + shade1) * 0.5)
		_tri(a + d0 * ra, a + d1 * ra, b + d1 * rb, d0, d1, d1, c0)
		_tri(a + d0 * ra, b + d1 * rb, b + d0 * rb, d0, d1, d0, c0)


func _two(a: Vector3, b: Vector3, c: Vector3, top: Color, bot: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	_tri(a, b, c, n, n, n, top)
	_tri(a, c, b, -n, -n, -n, bot)


## Curved two-sided palm leaf: a folded blade arching up then drooping. `dir` is flattened onto the ground plane.
func frond(p: Vector3, dir: Vector3, length: float, width: float, rise: float, droop: float,
		col_a: Color, col_b: Color, segs := 4) -> void:
	var d := Vector3(dir.x, 0, dir.z).normalized()
	var side := Vector3.UP.cross(d)
	var pts: Array = []
	for i in segs + 1:
		var t := float(i) / segs
		var c := p + d * length * t + Vector3.UP * (rise * t - droop * t * t)
		var w := width * pow(sin(PI * clampf(t * 0.9 + 0.08, 0.0, 1.0)), 0.9)
		pts.append([c - side * w - Vector3.UP * w * 0.18, c + Vector3.UP * w * 0.3, c + side * w - Vector3.UP * w * 0.18, t])
	for i in segs:
		var P0: Array = pts[i]
		var P1: Array = pts[i + 1]
		var t := (float(i) + 0.5) / segs
		var top := _lin(col_a.lerp(col_b, t), 0.0, 1.05 + 0.1 * (i % 2))
		var bot := _lin(col_a.lerp(col_b, t), 0.0, 0.58)
		var topr := _lin(col_a.lerp(col_b, t), 0.0, 0.92 - 0.1 * (i % 2))
		_two(P0[0], P0[1], P1[1], top, bot)
		_two(P0[0], P1[1], P1[0], top, bot)
		_two(P0[1], P0[2], P1[2], topr, bot)
		_two(P0[1], P1[2], P1[1], topr, bot)


## Small faceted bead (flowers, coconuts): an octahedron-like blob, flat shaded.
func bead(centre: Vector3, r: float, col: Color, seed_i: int) -> void:
	clump(centre, Vector3(r, r, r), col, seed_i, 5, 2, 0.1, Color(-1, 0, 0), 0.8, 1.0)
