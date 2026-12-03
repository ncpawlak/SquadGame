class_name CoverKit
extends PropMeshKit
## Extra builders for the cover and small-prop group (additive; PropMeshKit itself is untouched). Everything here
## bakes a simple ambient-occlusion gradient into the vertex colours (darker towards the bottom of each part),
## costs few triangles (plain boxes are 10 or 12, not 44) and keeps colour ALPHA = tint mask like the base kit.

const AO_DEFAULT := 0.3


## Per-vertex coloured triangle with the same winding fix as PropMeshKit._tri.
func _vtri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	var cr := (b - a).cross(c - a)
	if cr.dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
	_v.append_array([a, b, c])
	_n.append_array([n, n, n])
	_c.append_array([ca, cb, cc])


## Shaded colour for a point at height y inside a part spanning y0..y1 (bottom darkened by `ao`).
static func shade(col: Color, mask: float, y: float, y0: float, y1: float, ao: float) -> Color:
	var t := 1.0 if y1 - y0 < 0.0001 else clampf((y - y0) / (y1 - y0), 0.0, 1.0)
	return _lin(col, mask, 1.0 - ao * (1.0 - t) + 0.06 * t)


## Flat quad (4 points in order) with per-vertex AO by height.
func gquad(p: Array, ref: Vector3, col: Color, mask: float, y0: float, y1: float, ao: float, f := 1.0) -> void:
	var cen: Vector3 = (p[0] + p[1] + p[2] + p[3]) * 0.25
	var n := ((p[1] - p[0]) as Vector3).cross(p[2] - p[0]).normalized()
	if n.dot(cen - ref) < 0.0:
		n = -n
	var cs: Array = []
	for q in p:
		cs.append(shade(col, mask, (q as Vector3).y, y0, y1, ao) * Color(f, f, f, 1.0))
	for i in 4:
		(cs[i] as Color).a = mask
	_vtri(p[0], p[1], p[2], n, cs[0], cs[1], cs[2])
	_vtri(p[0], p[2], p[3], n, cs[0], cs[2], cs[3])


## Plain box (10 triangles, bottom face omitted unless `bottom`), bottom-centre at `pos`.
func gbox(pos: Vector3, size: Vector3, col: Color, mask := 0.0, ao := AO_DEFAULT, bottom := false) -> void:
	xbox(Transform3D(Basis(), pos + Vector3(0, size.y * 0.5, 0)), size, col, mask, ao, bottom)


## Plain box centred on the transform origin (any rotation), AO by world-up in local y.
func xbox(xf: Transform3D, size: Vector3, col: Color, mask := 0.0, ao := AO_DEFAULT, bottom := false) -> void:
	var h := size * 0.5
	var P: Array = []
	for ix in 2:
		for iy in 2:
			for iz in 2:
				P.append(xf * Vector3((ix * 2 - 1) * h.x, (iy * 2 - 1) * h.y, (iz * 2 - 1) * h.z))
	# index = ix*4 + iy*2 + iz
	var ctr := xf.origin
	var y0 := minf(P[0].y, P[1].y)
	var y1 := maxf(P[6].y, P[7].y)
	for p in P:
		y0 = minf(y0, p.y)
		y1 = maxf(y1, p.y)
	var faces := [[4, 5, 7, 6], [0, 2, 3, 1], [2, 6, 7, 3], [0, 1, 5, 4], [1, 3, 7, 5], [0, 4, 6, 2]]
	for i in faces.size():
		if i == 3 and not bottom:
			continue
		var f: Array = faces[i]
		gquad([P[f[0]], P[f[1]], P[f[2]], P[f[3]]], ctr, col, mask, y0, y1, ao)
	# Mark face 3 as the only bottom candidate if requested (kept above as index 3 when `bottom`).


## Extrude a convex (z, y) profile along X from x0 to x1. Side quads get AO by height, end caps are flat.
func prism_x(profile: Array, x0: float, x1: float, col: Color, mask := 0.0, ao := AO_DEFAULT, caps := true) -> void:
	var ys: Array = []
	for p in profile:
		ys.append(p.y)
	var y0: float = ys.min()
	var y1: float = ys.max()
	var ctr := Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0)
	var n := profile.size()
	for i in n:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % n]
		gquad([Vector3(x0, a.y, a.x), Vector3(x1, a.y, a.x), Vector3(x1, b.y, b.x), Vector3(x0, b.y, b.x)], ctr, col, mask, y0, y1, ao)
	if caps:
		for x in [x0, x1]:
			var pts: Array = []
			for p in profile:
				pts.append(Vector3(x, p.y, p.x))
			_poly(pts, ctr, _lin(col, mask, 0.92))


## Extrude a convex (x, y) profile along Z from z0 to z1.
func prism_z(profile: Array, z0: float, z1: float, col: Color, mask := 0.0, ao := AO_DEFAULT, caps := true) -> void:
	var ys: Array = []
	for p in profile:
		ys.append(p.y)
	var y0: float = ys.min()
	var y1: float = ys.max()
	var ctr := Vector3(0, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	var n := profile.size()
	for i in n:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % n]
		gquad([Vector3(a.x, a.y, z0), Vector3(a.x, a.y, z1), Vector3(b.x, b.y, z1), Vector3(b.x, b.y, z0)], ctr, col, mask, y0, y1, ao)
	if caps:
		for z in [z0, z1]:
			var pts: Array = []
			for p in profile:
				pts.append(Vector3(p.x, p.y, z))
			_poly(pts, ctr, _lin(col, mask, 0.92))


## Surface of revolution round the local Y axis (profile of (radius, y) points, bottom to top), smooth sides,
## `fcols` optional per-profile-point brightness factors (ribs and bands), closed with a top and bottom disc.
func lathe(xf: Transform3D, profile: Array, segs: int, col: Color, mask := 0.0, ao := AO_DEFAULT, fcols: Array = [], cap_top := true, cap_bottom := false) -> void:
	var y0: float = profile[0].y
	var y1: float = profile[profile.size() - 1].y
	var ring := func(i: int, k: int) -> Vector3:
		var a := TAU * k / segs
		return xf * Vector3(cos(a) * (profile[i] as Vector2).x, (profile[i] as Vector2).y, sin(a) * (profile[i] as Vector2).x)
	var nrm := func(i: int, k: int) -> Vector3:
		var a := TAU * k / segs
		var p: Vector2 = profile[i]
		var q: Vector2 = profile[mini(i + 1, profile.size() - 1)] if i + 1 < profile.size() else profile[i]
		var o: Vector2 = profile[maxi(i - 1, 0)]
		var d := (q - o)
		var ny := -d.x
		var nr := d.y
		return (xf.basis * Vector3(cos(a) * nr, ny, sin(a) * nr)).normalized()
	for i in profile.size() - 1:
		var fa: float = fcols[i] if fcols.size() > i else 1.0
		var fb: float = fcols[i + 1] if fcols.size() > i + 1 else 1.0
		var ca := shade(col, mask, (profile[i] as Vector2).y, y0, y1, ao) * Color(fa, fa, fa, 1.0)
		var cb := shade(col, mask, (profile[i + 1] as Vector2).y, y0, y1, ao) * Color(fb, fb, fb, 1.0)
		ca.a = mask
		cb.a = mask
		for k in segs:
			var k2 := (k + 1) % segs
			var a0: Vector3 = ring.call(i, k)
			var a1: Vector3 = ring.call(i, k2)
			var b0: Vector3 = ring.call(i + 1, k)
			var b1: Vector3 = ring.call(i + 1, k2)
			var n0: Vector3 = nrm.call(i, k)
			var n1: Vector3 = nrm.call(i, k2)
			_tri(a0, a1, b1, n0, n1, n1, ca)
			_tri(a0, b1, b0, n0, n1, n0, cb)
	var top_c := xf * Vector3(0, y1, 0)
	if cap_top:
		var cc := _lin(col, mask, 1.05)
		for k in segs:
			var a0: Vector3 = ring.call(profile.size() - 1, k)
			var a1: Vector3 = ring.call(profile.size() - 1, (k + 1) % segs)
			_tri(top_c, a1, a0, xf.basis.y, xf.basis.y, xf.basis.y, cc)
	if cap_bottom:
		var cb2 := _lin(col, mask, 0.6)
		var bc := xf * Vector3(0, y0, 0)
		for k in segs:
			var a0: Vector3 = ring.call(0, k)
			var a1: Vector3 = ring.call(0, (k + 1) % segs)
			_tri(bc, a0, a1, -xf.basis.y, -xf.basis.y, -xf.basis.y, cb2)


## Two-sided flat ribbon between two points (wires, straps), `normal` is the face direction, width across it.
func ribbon(a: Vector3, b: Vector3, width: float, normal: Vector3, col: Color, mask := 0.0) -> void:
	var d := (b - a).normalized()
	var s := d.cross(normal).normalized() * width * 0.5
	var c := _lin(col, mask)
	_tri(a - s, a + s, b + s, normal, normal, normal, c)
	_tri(a - s, b + s, b - s, normal, normal, normal, c)
	_tri(a - s, b + s, a + s, -normal, -normal, -normal, c)
	_tri(a - s, b - s, b + s, -normal, -normal, -normal, c)


## Pillow-shaped sandbag / bale cushion: three rings of rectangles (bulging in the middle), bottom omitted.
func pillow(pos: Vector3, size: Vector3, col: Color, mask := 0.0, ao := 0.35, pinch := 0.8, bulge := 1.06, yaw := 0.0) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), pos)
	var rings := [[1.0, 0.0], [bulge, 0.45], [pinch, 1.0]]
	var P: Array = []
	for r in rings:
		var ring_pts: Array = []
		for s in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
			ring_pts.append(xf * Vector3(s[0] * size.x * 0.5 * r[0], size.y * r[1], s[1] * size.z * 0.5 * r[0]))
		P.append(ring_pts)
	var ctr := xf * Vector3(0, size.y * 0.4, 0)
	for ri in 2:
		for i in 4:
			var j := (i + 1) % 4
			gquad([P[ri][i], P[ri][j], P[ri + 1][j], P[ri + 1][i]], ctr, col, mask, pos.y, pos.y + size.y, ao)
	gquad([P[2][0], P[2][1], P[2][2], P[2][3]], ctr, col, mask, pos.y, pos.y + size.y, ao, 1.04)
