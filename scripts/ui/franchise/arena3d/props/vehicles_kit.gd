class_name VehiclesKit
extends PropMeshKit
## Extra mesh helpers for the vehicle group (PropMeshKit stays untouched): plain boxes with a baked AO gradient, convex
## side-profile prisms with tumblehome, ring lofts (hulls, rounded roofs, car bodies), decal quads, wheels.
## Everything writes vertex colours with the ALPHA tint mask like PropMeshKit (1 = takes the field's colour).
## Axes: +X is the long axis (front of a vehicle), +Y up, +Z across, origin bottom centre.

const PAINT := Color(0.9, 0.9, 0.9)       ## tint-masked parts start near white and take the field colour
const DARK := Color(0.11, 0.11, 0.12)
const TRIM := Color(0.2, 0.2, 0.22)
const RUBBER := Color(0.065, 0.065, 0.075)
const STEEL := Color(0.58, 0.6, 0.64)
const GLASS := Color(0.16, 0.22, 0.31)
const LAMP_FRONT := Color(1.0, 0.93, 0.66)
const LAMP_REAR := Color(0.82, 0.1, 0.09)
const AMBER := Color(0.95, 0.6, 0.12)
const WHITE := Color(0.88, 0.88, 0.86)
const AO_FLOOR := 0.74


## Colour with a vertical AO gradient: darker at `y0`, full at `y0 + h`.
func _ao(col: Color, mask: float, y: float, y0: float, h: float, ao: float, f := 1.0) -> Color:
	var t := clampf((y - y0) / maxf(h, 0.001), 0.0, 1.0)
	return _lin(col, mask, f * lerpf(ao, 1.0, t))


func _tri3(a: Vector3, b: Vector3, c: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	var cr := (b - a).cross(c - a)
	if cr.length_squared() < 1e-10:
		return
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


## Flat polygon with per-vertex colours; normal = Newell normal flipped to look away from `ref`.
func poly_c(pts: Array, cols: Array, ref: Vector3) -> void:
	var n := Vector3.ZERO
	var cen := Vector3.ZERO
	for i in pts.size():
		var p: Vector3 = pts[i]
		var q: Vector3 = pts[(i + 1) % pts.size()]
		n += Vector3((p.y - q.y) * (p.z + q.z), (p.z - q.z) * (p.x + q.x), (p.x - q.x) * (p.y + q.y))
		cen += p
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	cen /= pts.size()
	if n.dot(cen - ref) < 0.0:
		n = -n
	for i in range(1, pts.size() - 1):
		_tri3(pts[0], pts[i], pts[i + 1], n, cols[0], cols[i], cols[i + 1])


## Plain box (no bevel, no underside), bottom centre at `pos`. Top a little lighter, AO gradient up the sides.
func box(pos: Vector3, size: Vector3, col: Color, mask := 0.0, ao := AO_FLOOR, bottom := false) -> void:
	var h := size * 0.5
	var y0 := pos.y
	var gh := minf(size.y, 0.6)
	var P := func(sx: float, sy: float, sz: float) -> Vector3:
		return pos + Vector3(sx * h.x, sy * size.y, sz * h.z)
	var ctr := pos + Vector3(0, h.y, 0)
	var cb := _ao(col, mask, y0, y0, gh, ao)
	var ct := _ao(col, mask, y0 + size.y, y0, gh, ao)
	var top := _lin(col, mask, 1.1)
	poly_c([P.call(-1, 1, -1), P.call(1, 1, -1), P.call(1, 1, 1), P.call(-1, 1, 1)], [top, top, top, top], ctr)
	for s in [-1.0, 1.0]:
		poly_c([P.call(-1, 0, s), P.call(1, 0, s), P.call(1, 1, s), P.call(-1, 1, s)], [cb, cb, ct, ct], ctr)
		var cbx := _ao(col, mask, y0, y0, gh, ao, 0.92)
		var ctx := _ao(col, mask, y0 + size.y, y0, gh, ao, 0.92)
		poly_c([P.call(s, 0, -1), P.call(s, 0, 1), P.call(s, 1, 1), P.call(s, 1, -1)], [cbx, cbx, ctx, ctx], ctr)
	if bottom:
		var d := _lin(col, mask, 0.5)
		poly_c([P.call(-1, 0, -1), P.call(1, 0, -1), P.call(1, 0, 1), P.call(-1, 0, 1)], [d, d, d, d], ctr)


## One flat-coloured polygon facing away from `ref`.
func flat(pts: Array, col: Color, mask := 0.0, ref := Vector3.ZERO) -> void:
	var c := _lin(col, mask)
	var cols: Array = []
	for i in pts.size():
		cols.append(c)
	poly_c(pts, cols, ref)


## Convex side profile (x, y) extruded across z with a half width that goes from `hw0` (lowest y) to `hw1` (highest y).
## `edge`: {edge index: [Color, mask]} overrides the colour of the face along profile edge k (k -> k+1); key "cap" = the
## two side faces. `skip`: edge indices that are not drawn (the underside).
func prism(profile: Array, hw0: float, hw1: float, col: Color, mask := 0.0, ao := AO_FLOOR, edge := {}, skip := [0], ao_h := 0.5) -> void:
	var ymin := 1e9
	var ymax := -1e9
	var ctr := Vector3.ZERO
	for p: Vector2 in profile:
		ymin = minf(ymin, p.y)
		ymax = maxf(ymax, p.y)
		ctr += Vector3(p.x, p.y, 0)
	ctr /= profile.size()
	var hw := func(y: float) -> float:
		return lerpf(hw0, hw1, (y - ymin) / maxf(ymax - ymin, 0.001))
	var P := func(i: int, s: float) -> Vector3:
		var p: Vector2 = profile[i % profile.size()]
		return Vector3(p.x, p.y, s * hw.call(p.y))
	var cap: Array = edge.get("cap", [col, mask])
	for s in [-1.0, 1.0]:
		var pts: Array = []
		var cols: Array = []
		for i in profile.size():
			pts.append(P.call(i, s))
			cols.append(_ao(cap[0], cap[1], (profile[i] as Vector2).y, ymin, ao_h, ao, 0.95))
		poly_c(pts, cols, ctr)
	for k in profile.size():
		if k in skip:
			continue
		var ec: Array = edge.get(k, [col, mask])
		var a: Vector2 = profile[k]
		var b: Vector2 = profile[(k + 1) % profile.size()]
		var ca := _ao(ec[0], ec[1], a.y, ymin, ao_h, ao)
		var cb := _ao(ec[0], ec[1], b.y, ymin, ao_h, ao)
		poly_c([P.call(k, -1.0), P.call(k + 1, -1.0), P.call(k + 1, 1.0), P.call(k, 1.0)], [ca, cb, cb, ca], ctr)


## Lofts rings of 3D points along +x (`rings[i]` all have the same point count and run around the cross-section).
## `edges[e]` = [Color, mask] colours the strip between ring points e and e+1 (null = not drawn); edge 0 must be an
## outer, outward-facing edge (it fixes the winding). `caps`: 1 = cap the first ring, 2 = the last, 3 = both.
func loft(rings: Array, edges: Array, ao_y0: float, ao_h := 0.6, ao := AO_FLOOR, caps := 0, cap_col := [PAINT, 1.0]) -> void:
	var m: int = (rings[0] as Array).size()
	var flip := 1.0
	var r0: Array = rings[0]
	var r1: Array = rings[1]
	var cen := Vector3.ZERO
	for p: Vector3 in r0:
		cen += p
	cen /= m
	var n0 := ((r0[1] as Vector3) - (r0[0] as Vector3)).cross((r1[0] as Vector3) - (r0[0] as Vector3))
	if n0.dot(((r0[0] as Vector3) + (r0[1] as Vector3)) * 0.5 - cen) < 0.0:
		flip = -1.0
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		for e in m:
			if edges[e] == null:
				continue
			var ec: Array = edges[e]
			var e2 := (e + 1) % m
			var pts := [a[e], a[e2], b[e2], b[e]]
			var cols := []
			for p: Vector3 in pts:
				cols.append(_ao(ec[0], ec[1], p.y, ao_y0, ao_h, ao))
			var n := ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[3] as Vector3) - (pts[1] as Vector3)) * flip
			if n.length_squared() < 1e-12:
				continue
			n = n.normalized()
			_tri3(pts[0], pts[1], pts[2], n, cols[0], cols[1], cols[2])
			_tri3(pts[0], pts[2], pts[3], n, cols[0], cols[2], cols[3])
	for end in 2:
		if caps & (1 << end) == 0:
			continue
		var ring: Array = rings[0] if end == 0 else rings[rings.size() - 1]
		var flat := PackedVector2Array()
		for p: Vector3 in ring:
			flat.append(Vector2(p.z, p.y))
		var idx := Geometry2D.triangulate_polygon(flat)
		var nx := Vector3(-1, 0, 0) if end == 0 else Vector3(1, 0, 0)
		for t in range(0, idx.size(), 3):
			var q: Array = [ring[idx[t]], ring[idx[t + 1]], ring[idx[t + 2]]]
			var cc: Array = []
			for p: Vector3 in q:
				cc.append(_ao(cap_col[0], cap_col[1], p.y, ao_y0, ao_h, ao, 0.92))
			_tri3(q[0], q[1], q[2], nx, cc[0], cc[1], cc[2])


## Flat decal quad on a side plane: `pts` are (x, y) in the vehicle's side profile, drawn on both sides at half width
## `hw(y)` = lerp(hw0, hw1, (y - ya) / (yb - ya)) plus `off`.
func side_quad(pts: Array, hw0: float, hw1: float, ya: float, yb: float, col: Color, mask := 0.0, off := 0.012, both := true) -> void:
	for s in ([-1.0, 1.0] if both else [1.0]):
		var q: Array = []
		for p: Vector2 in pts:
			q.append(Vector3(p.x, p.y, s * (lerpf(hw0, hw1, (p.y - ya) / maxf(yb - ya, 0.001)) + off)))
		var c := _lin(col, mask)
		poly_c(q, [c, c, c, c], Vector3(p_x(pts), p_y(pts), 0.0))


func p_x(pts: Array) -> float:
	var s := 0.0
	for p: Vector2 in pts:
		s += p.x
	return s / pts.size()


func p_y(pts: Array) -> float:
	var s := 0.0
	for p: Vector2 in pts:
		s += p.y
	return s / pts.size()


## Flat rectangle on a vertical plane facing +x (`dir` = 1) or -x (-1) at x, centred (z, y) with size (w along z, h).
func end_quad(x: float, zc: float, yc: float, w: float, h: float, dir: float, col: Color, mask := 0.0, off := 0.012) -> void:
	var xx := x + dir * off
	var c := _lin(col, mask)
	poly_c([Vector3(xx, yc - h * 0.5, zc - w * 0.5), Vector3(xx, yc - h * 0.5, zc + w * 0.5),
		Vector3(xx, yc + h * 0.5, zc + w * 0.5), Vector3(xx, yc + h * 0.5, zc - w * 0.5)], [c, c, c, c],
		Vector3(x - dir, yc, zc))


## Flat rectangle on a horizontal plane facing up at y, centred (x, z), size (l along x, w along z).
func top_quad(y: float, xc: float, zc: float, l: float, w: float, col: Color, mask := 0.0) -> void:
	var c := _lin(col, mask)
	poly_c([Vector3(xc - l * 0.5, y, zc - w * 0.5), Vector3(xc + l * 0.5, y, zc - w * 0.5),
		Vector3(xc + l * 0.5, y, zc + w * 0.5), Vector3(xc - l * 0.5, y, zc + w * 0.5)], [c, c, c, c], Vector3(xc, y - 1.0, zc))


## Wheel standing on the ground: tyre of radius r and width w at (x, z), axis along z, with a hub cap.
func wheel(x: float, z: float, r: float, w: float, segs: int, detail: bool, centre := false, hub := STEEL) -> void:
	# a polygon with no vertex at the bottom (segs % 4 == 2) rests on a flat edge: lower the centre so it touches y = 0
	var cy := r * cos(PI / segs) if segs % 4 == 2 else r
	cylinder(Vector3(x, cy, z), r, w, segs, RUBBER, 0.0, 2)
	var out := 1.0 if z >= 0.0 else -1.0
	if detail:
		cylinder(Vector3(x, cy, z + out * w * 0.06), r * 0.56, w * 0.92, segs, hub, 0.0, 2)
		if centre:
			cylinder(Vector3(x, cy, z + out * w * 0.06), r * 0.22, w * 1.0, maxi(segs - 2, 5), DARK, 0.0, 2)


## Dark disc behind a wheel on the body side (wheel arch shadow).
func arch(x: float, side_z: float, r: float, segs := 8) -> void:
	var out := 1.0 if side_z >= 0.0 else -1.0
	cylinder(Vector3(x, r, side_z - out * 0.015), r, 0.05, segs, DARK, 0.0, 2)
