## Mesh builder for the redesigned soldier (v2): everything SoldierMeshKit does (lofts, plain boxes, vertex colour = base x baked
## ambient occlusion, alpha = material id) plus chamfered boxes with a lighter bevel (the chunky faceted look), side-profile
## extrusions (boots, wedges, stocks) and struts (straps, tubes). `lod` is the detail level the part is being built for:
## 0 HERO, 1 GAME, 2 LOW; `put()` draws an item only down to the level it is flagged for.
class_name SoldierV2Mesh
extends "res://scripts/ui/franchise/chars/soldier_mesh_kit.gd"

const BEVEL_LIGHT := 1.13

var lod := 0


## Is an item flagged `tier` (the lowest-detail level it appears at) drawn at this level?
func shows(tier: int) -> bool:
	return lod <= tier


## Box, or a chamfered box at HERO (and at GAME when `big`). Item appears down to level `tier` (2 = everywhere, 1 = HERO and
## GAME, 0 = HERO only).
func put(centre: Vector3, size: Vector3, color: Color, id := ID_FIXED, ao := Vector2(1, 1), tier := 1, big := false, bevel := 0.014, xf := Transform3D.IDENTITY) -> void:
	if lod > tier:
		return
	# HERO chamfers every item that is big enough to show it; GAME only the ones flagged `big`; small details stay plain boxes
	if (lod == 0 and maxf(size.x, maxf(size.y, size.z)) >= 0.12) or (lod == 1 and big):
		bbox(centre, size, color, id, ao, bevel, xf)
	else:
		loft(Axis.Y, [[-size.y * 0.5, size.x * 0.5, size.z * 0.5, 0.0, 0.0], [size.y * 0.5, size.x * 0.5, size.z * 0.5, 0.0, 0.0]], 4, color, id, ao, 3,
			xf * Transform3D(Basis.IDENTITY, centre))


## Chamfered box: 6 faces, 12 bevel strips (lighter) and 8 corner triangles = 44 triangles.
func bbox(centre: Vector3, size: Vector3, color: Color, id := ID_FIXED, ao := Vector2(1, 1), bevel := 0.014, xf := Transform3D.IDENTITY) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	var base := _lin(color)
	var edge := Color(base.r * BEVEL_LIGHT, base.g * BEVEL_LIGHT, base.b * BEVEL_LIGHT, 1.0)
	var V: Array = []
	V.resize(8)
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var s := Vector3(ix * 2 - 1, iy * 2 - 1, iz * 2 - 1)
				var vs: Array = []
				for a in 3:
					var p := Vector3(s.x * (h.x - b), s.y * (h.y - b), s.z * (h.z - b))
					p[a] = s[a] * h[a]
					vs.append(p)
				V[_sidx(s)] = vs
	var place := Transform3D(Basis.IDENTITY, centre)
	var full := xf * place
	for a in 3:
		var b1 := (a + 1) % 3
		var c1 := (a + 2) % 3
		for sa in [-1.0, 1.0]:
			var quad: Array = []
			for sc in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
				var s := Vector3.ZERO
				s[a] = sa
				s[b1] = sc[0]
				s[c1] = sc[1]
				quad.append((V[_sidx(s)] as Array)[a])
			_face(quad, base, id, ao, h.y, full)
		for sb in [-1.0, 1.0]:
			for sc in [-1.0, 1.0]:
				var lo := Vector3.ZERO
				lo[a] = -1.0
				lo[b1] = sb
				lo[c1] = sc
				var hi := lo
				hi[a] = 1.0
				var L: Array = V[_sidx(lo)]
				var H: Array = V[_sidx(hi)]
				_face([L[b1], H[b1], H[c1], L[c1]], edge, id, ao, h.y, full)
	for k in 8:
		var vs: Array = V[k]
		_face([vs[0], vs[1], vs[2]], edge, id, ao, h.y, full)


static func _sidx(s: Vector3) -> int:
	return (4 if s.x > 0 else 0) + (2 if s.y > 0 else 0) + (1 if s.z > 0 else 0)


## One flat convex polygon given in the part's local frame `xf` (its origin is the box centre); the outward side is away from
## that origin. Occlusion runs along local Y from `ao.x` (bottom) to `ao.y` (top).
func _face(pts: Array, base: Color, id: int, ao: Vector2, hy: float, xf: Transform3D) -> void:
	var cen := Vector3.ZERO
	for p in pts:
		cen += p
	cen /= pts.size()
	var n := ((pts[1] - pts[0]) as Vector3).cross(pts[2] - pts[0]).normalized()
	if n.dot(cen) < 0.0:
		n = -n
	var wn := (xf.basis * n).normalized()
	var cols: Array = []
	var wp: Array = []
	for p in pts:
		var t := clampf((p.y + hy) / maxf(2.0 * hy, 1e-5), 0.0, 1.0)
		var w: Vector3 = xf * p
		wp.append(w)
		cols.append(_col(base, id, lerpf(ao.x, ao.y, t), wn, w))
	for i in range(1, pts.size() - 1):
		_tri(wp[0], wp[i], wp[i + 1], wn, cols[0], cols[i], cols[i + 1])


## A convex polygon given in the (z, y) plane, extruded along X from x0 to x1: boots, wedges, stocks, a pistol grip.
## Points run around the outline in any order (convex).
func profile(pts_zy: Array, x0: float, x1: float, color: Color, id := ID_FIXED, ao := Vector2(1, 1), tier := 1) -> void:
	if lod > tier:
		return
	var base := _lin(color)
	var n := pts_zy.size()
	var lo := 1e9
	var hi := -1e9
	var cen := Vector3.ZERO
	var P0: Array = []
	var P1: Array = []
	for q in pts_zy:
		P0.append(Vector3(x0, q.y, q.x))
		P1.append(Vector3(x1, q.y, q.x))
		lo = minf(lo, q.y)
		hi = maxf(hi, q.y)
		cen += Vector3((x0 + x1) * 0.5, q.y, q.x)
	cen /= n
	var xf := Transform3D(Basis.IDENTITY, cen)
	var hy := (hi - lo) * 0.5
	var local0: Array = []
	var local1: Array = []
	for i in n:
		local0.append((P0[i] as Vector3) - cen + Vector3(0, 0, 0))
		local1.append((P1[i] as Vector3) - cen)
	# ao is evaluated on local y relative to the profile's own range: shift so the centre sits at 0
	_face(local0, base, id, ao, hy, xf)
	_face(local1, base, id, ao, hy, xf)
	for i in n:
		var j := (i + 1) % n
		_face([local0[i], local0[j], local1[j], local1[i]], base, id, ao, hy, xf)


## Straight strap or tube between two points (rectangular section w x d).
func strut(p0: Vector3, p1: Vector3, w: float, d: float, color: Color, id := ID_FIXED, tier := 1, ao := Vector2(1, 1)) -> void:
	if lod > tier:
		return
	var y := (p1 - p0).normalized()
	var x := y.cross(Vector3(0, 0, -1)).normalized()
	if x.length() < 0.1:
		x = y.cross(Vector3.RIGHT).normalized()
	var z := x.cross(y)
	var sides := 4 if lod > 0 else 4
	loft(Axis.Y, [[0.0, w * 0.5, d * 0.5, 0, 0], [p0.distance_to(p1), w * 0.5, d * 0.5, 0, 0]], sides, color, id, ao, 3, Transform3D(Basis(x, y, z), p0))
