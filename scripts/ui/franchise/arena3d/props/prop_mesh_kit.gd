class_name PropMeshKit
extends RefCounted
## Tiny mesh builder for generated (placeholder) props: chamfered boxes, frustums, cylinders, faceted blobs,
## flat or smooth shaded, vertex-coloured. Colours are sRGB in, stored linear. The colour ALPHA is the tint mask:
## 1 = this part is recoloured by the field / palette tint (car body, container paint), 0 = fixed colour.
## Output is one ArrayMesh surface with no material (PropSet gives it the weather material).

const BEVEL_SHADE := 1.12

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()


static func _lin(col: Color, mask: float, f := 1.0) -> Color:
	var c := Color(clampf(col.r * f, 0, 1), clampf(col.g * f, 0, 1), clampf(col.b * f, 0, 1), 1.0).srgb_to_linear()
	c.a = mask
	return c


func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	# Godot's front faces are clockwise: the geometric normal of a visible triangle points against the shading normal.
	var cr := (b - a).cross(c - a)
	if cr.dot(na + nb + nc) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	_v.append_array([a, b, c])
	_n.append_array([na, nb, nc])
	_c.append_array([col, col, col])


## Flat convex polygon, normal pointing away from `ref`.
func _poly(pts: Array, ref: Vector3, col: Color) -> void:
	var cen := Vector3.ZERO
	for p in pts:
		cen += p
	cen /= pts.size()
	var n := ((pts[1] - pts[0]) as Vector3).cross(pts[2] - pts[0]).normalized()
	if n.dot(cen - ref) < 0.0:
		n = -n
	for i in range(1, pts.size() - 1):
		_tri(pts[0], pts[i], pts[i + 1], n, n, n, col)


static func _sidx(s: Vector3) -> int:
	return (4 if s.x > 0 else 0) + (2 if s.y > 0 else 0) + (1 if s.z > 0 else 0)


## Chamfered box, bottom-centre at `pos`.
func bevel_box(pos: Vector3, size: Vector3, bevel: float, color: Color, mask := 0.0) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	var ctr := pos + Vector3(0, h.y, 0)
	var col := _lin(color, mask)
	var ecol := _lin(color, mask, BEVEL_SHADE)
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
					vs.append(ctr + p)
				V[_sidx(s)] = vs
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
			_poly(quad, ctr, col)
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
				_poly([L[b1], H[b1], H[c1], L[c1]], ctr, ecol)
	for k in 8:
		var vs: Array = V[k]
		_poly([vs[0], vs[1], vs[2]], ctr, ecol)


## Tapered box (frustum): bottom-centre at `pos`, `bot` / `top` are (x, z) sizes, top shifted by `top_dx` along x.
func frustum(pos: Vector3, bot: Vector2, top: Vector2, height: float, top_dx: float, color: Color, mask := 0.0) -> void:
	var col := _lin(color, mask)
	var ctr := pos + Vector3(top_dx * 0.5, height * 0.5, 0)
	var B: Array = []
	var T: Array = []
	for s in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
		B.append(pos + Vector3(s[0] * bot.x * 0.5, 0, s[1] * bot.y * 0.5))
		T.append(pos + Vector3(top_dx + s[0] * top.x * 0.5, height, s[1] * top.y * 0.5))
	_poly(B, ctr, col)
	_poly(T, ctr, col)
	for i in 4:
		var j := (i + 1) % 4
		_poly([B[i], B[j], T[j], T[i]], ctr, col)


## Cylinder centred at `centre`, axis = `axis` (0 x, 1 y, 2 z), smooth sides, flat caps.
func cylinder(centre: Vector3, radius: float, length: float, segs: int, color: Color, mask := 0.0, axis := 1, top_scale := 1.0) -> void:
	var col := _lin(color, mask)
	var ccol := _lin(color, mask, 0.85)
	var u := Vector3.ZERO
	var v := Vector3.ZERO
	var w := Vector3.ZERO
	match axis:
		0:
			u = Vector3.UP
			v = Vector3.BACK
			w = Vector3.RIGHT
		2:
			u = Vector3.RIGHT
			v = Vector3.UP
			w = Vector3.BACK
		_:
			u = Vector3.RIGHT
			v = Vector3.BACK
			w = Vector3.UP
	var half := w * length * 0.5
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var b0 := centre - half + d0 * radius
		var b1 := centre - half + d1 * radius
		var t0 := centre + half + d0 * radius * top_scale
		var t1 := centre + half + d1 * radius * top_scale
		_tri(b0, b1, t1, d0, d1, d1, col)
		_tri(b0, t1, t0, d0, d1, d0, col)
		_tri(centre + half, t0, t1, w, w, w, ccol)
		_tri(centre - half, b1, b0, -w, -w, -w, ccol)


## Faceted ellipsoid (flat shaded, radial jitter) for foliage.
func blob(centre: Vector3, radii: Vector3, color: Color, seed_i: int, segs := 7, rings := 4, jitter := 0.12, mask := 0.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var grid: Array = []
	for r in range(rings + 1):
		var row: Array = []
		var phi := PI * r / rings
		for s in segs:
			var th := TAU * s / segs
			var j := 1.0 + rng.randf_range(-jitter, jitter)
			if r == 0 or r == rings:
				j = 1.0
			row.append(centre + Vector3(sin(phi) * cos(th) * radii.x, cos(phi) * radii.y, sin(phi) * sin(th) * radii.z) * j)
		grid.append(row)
	for r in rings:
		for s in segs:
			var s2 := (s + 1) % segs
			var shade := 0.82 + 0.3 * clampf(float(rings - r) / rings, 0.0, 1.0) + rng.randf_range(-0.04, 0.04)
			var col := _lin(color, mask, shade)
			var a: Vector3 = grid[r][s]
			var b: Vector3 = grid[r][s2]
			var c: Vector3 = grid[r + 1][s2]
			var d: Vector3 = grid[r + 1][s]
			if r == 0:
				_poly([a, c, d], centre, col)
			elif r == rings - 1:
				_poly([a, b, c], centre, col)
			else:
				_poly([a, b, c, d], centre, col)


func triangle_count() -> int:
	return _v.size() / 3


func build() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
