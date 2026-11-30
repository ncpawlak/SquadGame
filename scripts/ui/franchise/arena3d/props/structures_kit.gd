extends PropMeshKit
## Extra primitives for the structures group (walls, buildings, pillars, bleachers, dugout, cabana). Additive on top
## of PropMeshKit (which stays untouched): cheap boxes (12 tris), top-chamfered boxes (20), gable and hip roofs,
## flat-shaded n-gon columns, corrugated faces, windows and doors, all with vertex-gradient ambient occlusion
## (darker at the foot, lighter on top). Everything emitted goes through `xf`, so one facade can be written once
## (facing +Z, origin on the wall plane) and put on any of the four sides with begin_face().
## Vertex colour alpha stays 0 here: structures take no field tint.

const SKIP_NZ := 1
const SKIP_PZ := 2
const SKIP_NX := 4
const SKIP_PX := 8
const SKIP_TOP := 16

var xf := Transform3D.IDENTITY
## LOW detail: windows are bare glass quads, doors a leaf and a plain canopy, chamfered boxes fall back to plain boxes.
var low := false
var _stack: Array = []


## Colour as stored in the mesh (sRGB in, linear out, alpha 0) with a brightness factor.
static func col(c: Color, f := 1.0) -> Color:
	return PropMeshKit._lin(c, 0.0, f)


func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t


func pop() -> void:
	xf = _stack.pop_back()


## Frame of one side of a box of half sizes (hx, hz): local +Z points out of the wall, origin on the wall plane at
## the middle. face 0 = +Z, 1 = -Z, 2 = +X, 3 = -X. Always pair with pop().
func begin_face(face: int, hx: float, hz: float) -> void:
	match face:
		0:
			push(Transform3D(Basis(), Vector3(0, 0, hz)))
		1:
			push(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -hz)))
		2:
			push(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(hx, 0, 0)))
		_:
			push(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-hx, 0, 0)))


func _emit(a: Vector3, b: Vector3, c: Vector3, n: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	a = xf * a
	b = xf * b
	c = xf * c
	n = (xf.basis * n).normalized()
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
	_v.append_array([a, b, c])
	_n.append_array([n, n, n])
	_c.append_array([ca, cb, cc])


func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, c0: Color, c1: Color, c2: Color, c3: Color) -> void:
	_emit(p0, p1, p2, n, c0, c1, c2)
	_emit(p0, p2, p3, n, c0, c2, c3)


## Quad whose normal is computed and pointed away from `centre`.
func quad_out(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, centre: Vector3, c0: Color, c1: Color, c2: Color, c3: Color) -> void:
	var n := (p1 - p0).cross(p3 - p0).normalized()
	if n.dot((p0 + p1 + p2 + p3) * 0.25 - centre) < 0.0:
		n = -n
	quad(p0, p1, p2, p3, n, c0, c1, c2, c3)


func tri_out(a: Vector3, b: Vector3, c: Vector3, centre: Vector3, cc: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot((a + b + c) / 3.0 - centre) < 0.0:
		n = -n
	_emit(a, b, c, n, cc, cc, cc)


## Plain box, `pos` = bottom centre. `ao` darkens the bottom edge (1 = none). No bottom face unless `under`.
func box(pos: Vector3, size: Vector3, color: Color, ao := 1.0, under := false, skip := 0) -> void:
	var h := size * 0.5
	var x0 := pos.x - h.x
	var x1 := pos.x + h.x
	var y0 := pos.y
	var y1 := pos.y + size.y
	var z0 := pos.z - h.z
	var z1 := pos.z + h.z
	var hi := col(color, 1.0)
	var lo := col(color, ao)
	var xh := col(color, 0.92)
	var xl := col(color, 0.92 * ao)
	if not skip & SKIP_PZ:
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 0, 1), lo, lo, hi, hi)
	if not skip & SKIP_NZ:
		quad(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(0, 0, -1), lo, lo, hi, hi)
	if not skip & SKIP_PX:
		quad(Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(1, 0, 0), xl, xl, xh, xh)
	if not skip & SKIP_NX:
		quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(-1, 0, 0), xl, xl, xh, xh)
	if not skip & SKIP_TOP:
		var t := col(color, 1.1)
		quad(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.UP, t, t, t, t)
	if under:
		var d := col(color, 0.55)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, d, d, d, d)


## Box with only its top edges chamfered (catches light, keeps a flat top for snow). 20 tris, 24 with `under`.
func cbox(pos: Vector3, size: Vector3, bev: float, color: Color, ao := 1.0, under := false, skip := 0) -> void:
	if low:
		box(pos, size, color, ao, under, skip)
		return
	var h := size * 0.5
	var b := minf(bev, minf(h.x, minf(h.z, size.y * 0.5)) * 0.9)
	var x0 := pos.x - h.x
	var x1 := pos.x + h.x
	var y0 := pos.y
	var y1 := pos.y + size.y
	var ys := y1 - b
	var z0 := pos.z - h.z
	var z1 := pos.z + h.z
	var hi := col(color, 1.0)
	var lo := col(color, ao)
	var xh := col(color, 0.92)
	var xl := col(color, 0.92 * ao)
	var ch := col(color, 1.16)
	if not skip & SKIP_PZ:
		quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, ys, z1), Vector3(x0, ys, z1), Vector3(0, 0, 1), lo, lo, hi, hi)
	if not skip & SKIP_NZ:
		quad(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, ys, z0), Vector3(x1, ys, z0), Vector3(0, 0, -1), lo, lo, hi, hi)
	if not skip & SKIP_PX:
		quad(Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, ys, z0), Vector3(x1, ys, z1), Vector3(1, 0, 0), xl, xl, xh, xh)
	if not skip & SKIP_NX:
		quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, ys, z1), Vector3(x0, ys, z0), Vector3(-1, 0, 0), xl, xl, xh, xh)
	# chamfers + top
	var inv := 0.7071
	quad(Vector3(x0, ys, z1), Vector3(x1, ys, z1), Vector3(x1 - b, y1, z1 - b), Vector3(x0 + b, y1, z1 - b), Vector3(0, inv, inv), ch, ch, ch, ch)
	quad(Vector3(x1, ys, z0), Vector3(x0, ys, z0), Vector3(x0 + b, y1, z0 + b), Vector3(x1 - b, y1, z0 + b), Vector3(0, inv, -inv), ch, ch, ch, ch)
	quad(Vector3(x1, ys, z1), Vector3(x1, ys, z0), Vector3(x1 - b, y1, z0 + b), Vector3(x1 - b, y1, z1 - b), Vector3(inv, inv, 0), ch, ch, ch, ch)
	quad(Vector3(x0, ys, z0), Vector3(x0, ys, z1), Vector3(x0 + b, y1, z1 - b), Vector3(x0 + b, y1, z0 + b), Vector3(-inv, inv, 0), ch, ch, ch, ch)
	var t := col(color, 1.1)
	quad(Vector3(x0 + b, y1, z1 - b), Vector3(x1 - b, y1, z1 - b), Vector3(x1 - b, y1, z0 + b), Vector3(x0 + b, y1, z0 + b), Vector3.UP, t, t, t, t)
	if under:
		var d := col(color, 0.55)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, d, d, d, d)


## Triangular prism (gable roof) with the ridge along X; `pos` = bottom centre of the base rectangle.
func gable(pos: Vector3, size: Vector3, color: Color, under := false, ridge_col := 1.12) -> void:
	var x0 := pos.x - size.x * 0.5
	var x1 := pos.x + size.x * 0.5
	var y0 := pos.y
	var yr := pos.y + size.y
	var z0 := pos.z - size.z * 0.5
	var z1 := pos.z + size.z * 0.5
	var lo := col(color, 0.9)
	var hi := col(color, ridge_col)
	var nn := Vector3(0, size.z * 0.5, -size.y).normalized()
	var np := Vector3(0, size.z * 0.5, size.y).normalized()
	quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, yr, pos.z), Vector3(x0, yr, pos.z), nn, lo, lo, hi, hi)
	quad(Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, yr, pos.z), Vector3(x1, yr, pos.z), np, lo, lo, hi, hi)
	var e := col(color, 0.85)
	_emit(Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, yr, pos.z), Vector3.LEFT, e, e, e)
	_emit(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, yr, pos.z), Vector3.RIGHT, e, e, e)
	if under:
		var d := col(color, 0.5)
		quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN, d, d, d, d)


## Frustum (hip roof, tapered footing): bottom and top are (x, z) sizes, top shifted by `dz` across.
func tapered(pos: Vector3, bot: Vector2, top: Vector2, height: float, color: Color, under := false, dz := 0.0) -> void:
	var B: Array[Vector3] = []
	var T: Array[Vector3] = []
	for s in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
		B.append(pos + Vector3(s[0] * bot.x * 0.5, 0, s[1] * bot.y * 0.5))
		T.append(pos + Vector3(s[0] * top.x * 0.5, height, dz + s[1] * top.y * 0.5))
	var ctr := pos + Vector3(0, height * 0.5, 0)
	var lo := col(color, 0.86)
	var hi := col(color, 1.1)
	for i in 4:
		var j := (i + 1) % 4
		quad_out(B[i], B[j], T[j], T[i], ctr, lo, lo, hi, hi)
	var t := col(color, 1.1)
	if top.x > 0.001 and top.y > 0.001:
		quad_out(T[0], T[1], T[2], T[3], ctr, t, t, t, t)
	if under:
		var d := col(color, 0.5)
		quad_out(B[0], B[1], B[2], B[3], ctr, d, d, d, d)


## Flat-shaded n-gon column along Y, `pos` = bottom centre. r_top < 0 = same radius.
func prism(pos: Vector3, r: float, h: float, segs: int, color: Color, r_top := -1.0, rot := 0.0, ao := 1.0, under := false, alt: Variant = null) -> void:
	var rt := r if r_top < 0.0 else r_top
	var lo := col(color, ao)
	var hi := col(color, 1.0)
	var ctr := pos + Vector3(0, h * 0.5, 0)
	var top_c := pos + Vector3(0, h, 0)
	var t := col(color, 1.1)
	for i in segs:
		var a0 := rot + TAU * i / segs
		var a1 := rot + TAU * (i + 1) / segs
		var b0 := pos + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var b1 := pos + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var t0 := top_c + Vector3(cos(a0) * rt, 0, sin(a0) * rt)
		var t1 := top_c + Vector3(cos(a1) * rt, 0, sin(a1) * rt)
		if alt != null and i % 2 == 1:
			var al := col(alt, ao)
			var ah := col(alt, 1.0)
			quad_out(b0, b1, t1, t0, ctr, al, al, ah, ah)
		else:
			quad_out(b0, b1, t1, t0, ctr, lo, lo, hi, hi)
		if rt > 0.001:
			_emit(top_c, t1, t0, Vector3.UP, t, t, t)
		if under:
			var d := col(color, 0.5)
			_emit(pos, b0, b1, Vector3.DOWN, d, d, d)


## One corrugated face (ribs along Y) on the plane z, facing `sign` (+1 / -1): `n` ribs, amplitude `amp`.
func corrugated(x0: float, x1: float, y0: float, y1: float, z: float, sign: float, n: int, amp: float, color: Color, ao := 0.85) -> void:
	var steps := n * 2
	for k in steps:
		var xa := lerpf(x0, x1, float(k) / steps)
		var xb := lerpf(x0, x1, float(k + 1) / steps)
		var za := z + sign * amp * float(k % 2)
		var zb := z + sign * amp * float((k + 1) % 2)
		var f := 1.0 if k % 2 == 0 else 0.88
		var lo := col(color, ao * f)
		var hi := col(color, f)
		var nrm := Vector3((zb - za) * -sign, 0, sign * (xb - xa)).normalized()
		quad(Vector3(xa, y0, za), Vector3(xb, y0, zb), Vector3(xb, y1, zb), Vector3(xa, y1, za), nrm, lo, lo, hi, hi)


## Flat panel on a Z plane (stripes, bands, painted panels), facing `sign`.
func panel(x0: float, x1: float, y0: float, y1: float, z: float, sign: float, color: Color, ao := 1.0) -> void:
	var lo := col(color, ao)
	var hi := col(color, 1.0)
	quad(Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z), Vector3(0, 0, sign), lo, lo, hi, hi)


## Horizontal panel facing up at height y (tread tops, aisles, deck stripes).
func panel_up(x0: float, x1: float, z0: float, z1: float, y: float, color: Color) -> void:
	var t := col(color, 1.05)
	quad(Vector3(x0, y, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3(x0, y, z0), Vector3.UP, t, t, t, t)


## Window on the current face frame (wall plane z = 0, outward +z): frame box, glass, optional cross bars.
func window(cx: float, cy: float, w: float, h: float, d: float, glass: Color, frame: Color, cross := true) -> void:
	if low:
		d = 0.0
	else:
		box(Vector3(cx, cy - h * 0.5 - 0.07, d * 0.5), Vector3(w + 0.14, h + 0.14, d), frame, 1.0, false, SKIP_NZ)
	var gz := d + 0.012
	cross = cross and not low
	var g0 := col(glass, 0.9)
	var g1 := col(glass, 1.45)
	quad(Vector3(cx - w * 0.5, cy - h * 0.5, gz), Vector3(cx + w * 0.5, cy - h * 0.5, gz), Vector3(cx + w * 0.5, cy + h * 0.5, gz),
		Vector3(cx - w * 0.5, cy + h * 0.5, gz), Vector3(0, 0, 1), g0, g0, g1, g1)
	if cross:
		var f := col(frame, 0.95)
		var mz := d + 0.024
		quad(Vector3(cx - 0.02, cy - h * 0.5, mz), Vector3(cx + 0.02, cy - h * 0.5, mz), Vector3(cx + 0.02, cy + h * 0.5, mz),
			Vector3(cx - 0.02, cy + h * 0.5, mz), Vector3(0, 0, 1), f, f, f, f)
		quad(Vector3(cx - w * 0.5, cy - 0.02, mz), Vector3(cx + w * 0.5, cy - 0.02, mz), Vector3(cx + w * 0.5, cy + 0.02, mz),
			Vector3(cx - w * 0.5, cy + 0.02, mz), Vector3(0, 0, 1), f, f, f, f)


## Door on the current face frame: frame box, dark leaf, small canopy.
func door(cx: float, w: float, h: float, leaf: Color, frame: Color, canopy: Color, canopy_depth := 0.45) -> void:
	if not low:
		box(Vector3(cx, 0, 0.05), Vector3(w + 0.2, h + 0.12, 0.1), frame, 0.8, false, SKIP_NZ)
	var l0 := col(leaf, 0.8)
	var l1 := col(leaf, 1.0)
	var lz := 0.025 if low else 0.112
	quad(Vector3(cx - w * 0.5, 0, lz), Vector3(cx + w * 0.5, 0, lz), Vector3(cx + w * 0.5, h, lz), Vector3(cx - w * 0.5, h, lz),
		Vector3(0, 0, 1), l0, l0, l1, l1)
	cbox(Vector3(cx, h + 0.1, canopy_depth * 0.5), Vector3(w + 0.5, 0.12, canopy_depth), 0.04, canopy, 1.0, true, SKIP_NZ)


func triangle_total() -> int:
	return _v.size() / 3
