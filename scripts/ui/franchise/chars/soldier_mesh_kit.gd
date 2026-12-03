## Tiny flat-shaded mesh builder for the procedural soldier (same look as the props: chunky, faceted, vertex-coloured).
## One primitive: a LOFT, a stack of convex rings joined into a tube (a box is a 4-sided loft, a limb a 6 to 8 sided
## one). Vertex colour RGB is the base colour times a baked ambient-occlusion term (ring gradient, face direction and an
## optional position function); vertex colour ALPHA is the material id the soldier shader recolours (see
## soldier_kit.gdshader): 0 fixed colour, 1 main kit, 2 trim, 3 trousers, 4 boots, 5 vest, 6 visor, 7 base layer.
class_name SoldierMeshKit
extends RefCounted

const ID_FIXED := 0
const ID_MAIN := 1
const ID_TRIM := 2
const ID_LEG := 3
const ID_BOOT := 4
const ID_VEST := 5
const ID_VISOR := 6
const ID_BASE := 7    # base layer: undersuit sleeves, gloves, belt (trousers use ID_LEG, which carries the weather tint)

enum Axis { Y, Z, X }

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
## Optional extra occlusion by position (part space): Callable(Vector3) -> float multiplier. Baked into vertex colours.
var ao_fn := Callable()


func triangle_count() -> int:
	return _v.size() / 3


static func _lin(c: Color) -> Color:
	return Color(c.r, c.g, c.b, 1.0).srgb_to_linear()


## Section point of a ring: `t` along the axis, (a, b) across it. Y axis: (a, t, b); Z axis: (a, b, t); X axis: (t, b, a).
static func _pt(axis: int, t: float, a: float, b: float) -> Vector3:
	match axis:
		Axis.Z:
			return Vector3(a, b, t)
		Axis.X:
			return Vector3(t, b, a)
		_:
			return Vector3(a, t, b)


func _tri(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3, c0: Color, c1: Color, c2: Color) -> void:
	# Godot front faces are clockwise: the geometric normal of a visible triangle points against the shading normal.
	if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
		var tp := p1
		p1 = p2
		p2 = tp
		var tc := c1
		c1 = c2
		c2 = tc
	_v.append_array([p0, p1, p2])
	_n.append_array([n, n, n])
	_c.append_array([c0, c1, c2])


func _shade(n: Vector3) -> float:
	return clampf(0.94 + 0.12 * n.y, 0.8, 1.06)


func _col(base: Color, id: int, ao: float, n: Vector3, p: Vector3) -> Color:
	var f := ao * _shade(n)
	if ao_fn.is_valid():
		f *= float(ao_fn.call(p))
	var c := base
	c = Color(c.r * f, c.g * f, c.b * f, 1.0)
	c.a = float(id) / 10.0
	return c


## `rings`: Array of [t, ra, rb, ca, cb] (position along the axis, half sizes across, centre offset across); the
## rings are joined in order. `ao`: [first ring, last ring] occlusion multipliers, interpolated in between.
## Base colour `color` is sRGB. `xf` places the finished part. `caps`: 1 start, 2 end, 3 both.
func loft(axis: int, rings: Array, sides: int, color: Color, id := ID_FIXED, ao := Vector2(1, 1), caps := 3, xf := Transform3D.IDENTITY) -> void:
	var base := _lin(color)
	var k := 1.0 / cos(PI / sides)
	var count := rings.size()
	var pts: Array = []
	var cen: Array = []
	for r in count:
		var rg: Array = rings[r]
		var row: Array = []
		for i in sides:
			var ang := TAU * (float(i) + 0.5) / sides
			row.append(xf * _pt(axis, rg[0], rg[3] + rg[1] * cos(ang) * k, rg[4] + rg[2] * sin(ang) * k))
		pts.append(row)
		cen.append(xf * _pt(axis, rg[0], rg[3], rg[4]))
	var aos: Array = []
	for r in count:
		aos.append(lerpf(ao.x, ao.y, float(r) / maxf(count - 1, 1)))
	for r in count - 1:
		for i in sides:
			var j := (i + 1) % sides
			var p00: Vector3 = pts[r][i]
			var p01: Vector3 = pts[r][j]
			var p10: Vector3 = pts[r + 1][i]
			var p11: Vector3 = pts[r + 1][j]
			var mid: Vector3 = (cen[r] + cen[r + 1]) * 0.5
			var n := ((p01 - p00).cross(p10 - p00))
			if n.length() < 1e-9:
				n = (p11 - p01).cross(p10 - p11) if (p11 - p01).cross(p10 - p11).length() > 1e-9 else Vector3.UP
			n = n.normalized()
			if n.dot((p00 + p01 + p10 + p11) * 0.25 - mid) < 0.0:
				n = -n
			var a0: float = aos[r]
			var a1: float = aos[r + 1]
			var ca := _col(base, id, a0, n, p00)
			var cb := _col(base, id, a0, n, p01)
			var cc := _col(base, id, a1, n, p11)
			var cd := _col(base, id, a1, n, p10)
			# skip slivers where a ring has collapsed to a point
			if p00.distance_squared_to(p01) > 1e-8 or p10.distance_squared_to(p11) > 1e-8:
				if p00.distance_squared_to(p01) > 1e-8:
					_tri(p00, p01, p11 if p10.distance_squared_to(p11) > 1e-8 else p10, n, ca, cb, cc)
				if p10.distance_squared_to(p11) > 1e-8:
					_tri(p00, p11, p10, n, ca, cc, cd)
	for e in 2:
		if (caps >> e) & 1 == 0:
			continue
		var ri := 0 if e == 0 else count - 1
		var row: Array = pts[ri]
		var rg: Array = rings[ri]
		if absf(rg[1]) < 1e-4 and absf(rg[2]) < 1e-4:
			continue
		var out_n: Vector3 = (cen[ri] - cen[1 if e == 0 else count - 2])
		out_n = out_n.normalized() if out_n.length() > 1e-9 else Vector3.UP
		var cc0 := _col(base, id, aos[ri] * 0.9, out_n, row[0])
		for i in range(1, sides - 1):
			_tri(row[0], row[i], row[i + 1], out_n, cc0, _col(base, id, aos[ri] * 0.9, out_n, row[i]), _col(base, id, aos[ri] * 0.9, out_n, row[i + 1]))


## Axis-aligned box (a 4-sided loft). `size` is the full size, `centre` its middle; `taper` scales the top (y/z axis end).
func box(centre: Vector3, size: Vector3, color: Color, id := ID_FIXED, ao := Vector2(1, 1), taper := 1.0) -> void:
	var h := size * 0.5
	loft(Axis.Y, [[-h.y, h.x, h.z, 0.0, 0.0], [h.y, h.x * taper, h.z * taper, 0.0, 0.0]], 4, color, id, ao, 3, Transform3D(Basis.IDENTITY, centre))


func build() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
