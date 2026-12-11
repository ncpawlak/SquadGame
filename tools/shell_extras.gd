extends RefCounted
## Procedural hardware tools/export_shell.gd adds to a cut, in the body's coordinates so Meshy can texture it with the
## rest: the helmet's ARC rails, NVG shroud and Head-Loc style harness (front and rear Y straps, adjusters, chin strap
## with a side-release buckle, nape strap with a dial), and the headset's ear cups, neckband and boom mic.
## Straps follow the skin (projected onto the head and neck, then smoothed); everything is later skinned rigidly to the
## Head bone by tools/fit_garment.gd (shell vertices that are not on the body).

## Helmet harness: webbing width, thickness and stand-off from the skin (metres).
const STRAP_W := 0.016
const STRAP_T := 0.0025
const STRAP_OFF := 0.004
## ARC rails: sunk into the helmet shell (its offset is 0.022) so no gap shows, standing proud by about 9 mm.
const RAIL_OFF := 0.017
const RAIL_W := 0.026
const RAIL_T := 0.014
## Headset ear cups: the cushion's face against the head (|x| from the Head joint) and the cup's oval.
const CUP_X := 0.072
const CUP_SCALE := Vector2(1.15, 0.95)

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var idx := PackedInt32Array()

var _head: Vector3
var _wind := 1.0
var _cp := PackedVector3Array()   # surface candidates (head and neck skin, ears left out)
var _cn := PackedVector3Array()
var _grid := {}
const CELL := 0.03
const SURF_SIGMA := 0.012
var ear_c := {1: Vector3(), -1: Vector3()}


## body: the base body's vertices, normals, triangle indices, per-vertex head + neck weight; head: the Head joint.
func _init(bv: PackedVector3Array, bn: PackedVector3Array, bidx: PackedInt32Array, head_neck: PackedFloat32Array,
		head: Vector3) -> void:
	_head = head
	# The body's own winding, so new triangles face the same way.
	var s := 0.0
	for t in mini(400, bidx.size() / 3):
		var a := bv[bidx[t * 3]]
		s += (bv[bidx[t * 3 + 1]] - a).cross(bv[bidx[t * 3 + 2]] - a).dot(bn[bidx[t * 3]])
	_wind = 1.0 if s >= 0.0 else -1.0
	var ear_box := {1: AABB(), -1: AABB()}
	var ear_any := {1: false, -1: false}
	for i in bv.size():
		var r := bv[i] - head
		if head_neck[i] < 0.5 or r.y < -0.14:
			continue
		var in_ear := absf(r.x) > 0.066 and r.y > 0.055 and r.y < 0.175 and r.z > -0.065 and r.z < 0.03
		if in_ear:
			# The ear proper: the skull above it (to about 0.175) is nearly as wide and would lift the box's centre.
			if absf(r.x) > 0.08 and r.y < 0.125:
				var sd := 1 if r.x > 0.0 else -1
				ear_box[sd] = AABB(r, Vector3.ZERO) if not ear_any[sd] else (ear_box[sd] as AABB).expand(r)
				ear_any[sd] = true
			continue
		var c := _cell(bv[i])
		if not _grid.has(c):
			_grid[c] = PackedInt32Array()
		_grid[c].append(_cp.size())
		_cp.append(bv[i])
		_cn.append(bn[i])
	for sd in [1, -1]:
		ear_c[sd] = (ear_box[sd] as AABB).get_center() if ear_any[sd] else Vector3(0.08 * sd, 0.11, -0.015)
	print("extras: %d surface points, ears at %s / %s (from the Head joint), winding %+d" % [
			_cp.size(), ear_c[1], ear_c[-1], int(_wind)])


func _cell(p: Vector3) -> Vector3i:
	return Vector3i((p / CELL).floor())


## The skin under q: the k nearest candidates' position and normal, weighted by closeness.
func surf(q: Vector3, min_y := -INF) -> Array:
	var c := _cell(q)
	var best := []
	for reach in [1, 2, 3]:
		for x in range(-reach, reach + 1):
			for y in range(-reach, reach + 1):
				for z in range(-reach, reach + 1):
					if maxi(absi(x), maxi(absi(y), absi(z))) != reach and reach > 1:
						continue
					var cell = _grid.get(c + Vector3i(x, y, z))
					if cell == null:
						continue
					for i in cell:
						if _cp[i].y - _head.y >= min_y:
							best.append([i, q.distance_to(_cp[i])])
		if best.size() >= 16:
			break
	best.sort_custom(func(a, b): return a[1] < b[1])
	var p := Vector3()
	var nn := Vector3()
	var tw := 0.0
	# A smooth (Gaussian) blend over a neighbourhood wider than the body's vertex spacing, or paths along it kink.
	for e in best.slice(0, 16):
		var w: float = exp(-pow(e[1] / SURF_SIGMA, 2.0))
		p += _cp[e[0]] * w
		nn += _cn[e[0]] * w
		tw += w
	if tw < 1e-6:
		return [_cp[best[0][0]], _cn[best[0][0]]]
	return [p / tw, nn.normalized()]


## A Catmull-Rom curve through the anchors, resampled every `step` metres.
static func curve(anchors: Array, step: float) -> PackedVector3Array:
	var dense := PackedVector3Array()
	var k := anchors.size()
	for s in k - 1:
		var p0: Vector3 = anchors[maxi(s - 1, 0)]
		var p1: Vector3 = anchors[s]
		var p2: Vector3 = anchors[s + 1]
		var p3: Vector3 = anchors[mini(s + 2, k - 1)]
		for j in 24:
			var t := j / 24.0
			dense.append(0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
					+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t))
	dense.append(anchors[k - 1])
	var out := PackedVector3Array([dense[0]])
	var acc := 0.0
	for i in range(1, dense.size()):
		acc += dense[i].distance_to(dense[i - 1])
		if acc >= step:
			out.append(dense[i])
			acc = 0.0
	if out[out.size() - 1].distance_to(dense[dense.size() - 1]) > step * 0.3:
		out.append(dense[dense.size() - 1])
	else:
		out[out.size() - 1] = dense[dense.size() - 1]
	return out


## A path along the skin through the anchors, `off` out along the surface normal: [positions, normals]. Skin lower than
## min_y (from the Head joint) is ignored, so a path can hold to an edge (the jaw) rather than slide off under it.
func follow(anchors: Array, off: float, step := 0.005, min_y := -INF) -> Array:
	var p := curve(anchors, step)
	var nn := PackedVector3Array()
	nn.resize(p.size())
	for it in 4:
		for i in p.size():
			var s := surf(p[i], min_y)
			p[i] = s[0] + s[1] * off
			nn[i] = s[1]
		if it == 3:
			break
		for pass_i in 3:
			var q := p.duplicate()
			for i in range(1, p.size() - 1):
				q[i] = p[i].lerp((p[i - 1] + p[i + 1]) * 0.5, 0.6)
			p = q
	# Last, smooth what is left of the skin's unevenness out of the path and its normals (each a few mm at most).
	for pass_i in 4:
		var q := p.duplicate()
		var m := nn.duplicate()
		for i in range(1, p.size() - 1):
			q[i] = p[i].lerp((p[i - 1] + p[i + 1]) * 0.5, 0.5)
			m[i] = (nn[i - 1] + nn[i] * 2.0 + nn[i + 1]).normalized()
		p = q
		nn = m
	# Smoothing cuts across convex skin (the jaw's angle): lift the path back out so it clears it by `off`.
	var lift := PackedFloat32Array()
	for i in p.size():
		var o := 0.0
		for c in _near(p[i], 0.012):
			var dv := _cp[c] - p[i]
			o = maxf(o, dv.dot(nn[i]) + off - (dv - nn[i] * dv.dot(nn[i])).length() * 0.5)
		lift.append(o)
	for pass_i in 3:
		var l := lift.duplicate()
		for i in range(1, p.size() - 1):
			l[i] = maxf(lift[i], (lift[i - 1] + lift[i + 1]) * 0.5)
		lift = l
	for i in p.size():
		p[i] += nn[i] * lift[i]
	return [p, nn]


## A path around the face through the anchors (on the skin), `off` out from it horizontally, away from a vertical axis
## through the head at depth axis_z (from the Head joint): [positions, normals]. Unlike `follow`, nothing slides along
## the skin, so a chin strap keeps to the front of the chin rather than shrinking back onto its underside.
func wrap_face(anchors: Array, off: float, axis_z: float, step := 0.005) -> Array:
	var p := curve(anchors, step)
	var nn := PackedVector3Array()
	var lift := PackedFloat32Array()
	for q in p:
		var d := Vector3(q.x - _head.x, 0.0, q.z - _head.z - axis_z).normalized()
		nn.append(d)
		# How far the skin stands out past the curve along d (the curve cuts corners between sparse anchors).
		var out := 0.0
		for c in _near(q, 0.012):
			out = maxf(out, (_cp[c] - q).dot(d) - (_cp[c] - q - d * (_cp[c] - q).dot(d)).length() * 0.5)
		lift.append(out)
	for pass_i in 3:
		var l := lift.duplicate()
		for i in range(1, p.size() - 1):
			l[i] = maxf(lift[i], (lift[i - 1] + lift[i + 1]) * 0.5)
		lift = l
	for i in p.size():
		p[i] += nn[i] * (lift[i] + off)
	return [p, nn]


## Surface candidates within r of q.
func _near(q: Vector3, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var c := _cell(q)
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				var cell: Variant = _grid.get(c + Vector3i(x, y, z))
				if cell == null:
					continue
				for i: int in cell:
					if q.distance_to(_cp[i]) < r:
						out.append(i)
	return out


## Rows of vertices joined into quads (each turned to face along its vertices' normals).
func grid(P: Array, N: Array, UV: Array) -> void:
	var base := v.size()
	var rows := P.size()
	var cols: int = (P[0] as PackedVector3Array).size()
	for r in rows:
		for c in cols:
			v.append(P[r][c])
			n.append(N[r][c])
			uv.append(UV[r][c])
	for r in rows - 1:
		for c in cols - 1:
			var i0 := base + r * cols + c
			var q := [i0, i0 + 1, i0 + cols + 1, i0 + cols]
			var fn: Vector3 = n[q[0]] + n[q[1]] + n[q[2]] + n[q[3]]
			for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var cr := (v[tri[1]] - v[tri[0]]).cross(v[tri[2]] - v[tri[0]])
				if cr.dot(fn) * _wind < 0.0:
					tri = [tri[0], tri[2], tri[1]]
				idx.append_array(tri)


## A flat strap (a slab `th` thick standing on the path, `w` wide, or w(t) for t 0..1 along it), all four sides and
## both ends, every face sharing the UV rect (across = x, along = y).
func ribbon(path: Array, w, th: float, rect: Rect2) -> void:
	var P: PackedVector3Array = path[0]
	var N: PackedVector3Array = path[1]
	var k := P.size()
	var rows := {"a": [], "b": [], "at": [], "bt": [], "s": [], "n": [], "u": []}
	var total := 0.0
	var arc := PackedFloat32Array([0.0])
	for i in range(1, k):
		total += P[i].distance_to(P[i - 1])
		arc.append(total)
	for i in k:
		var t := (P[mini(i + 1, k - 1)] - P[maxi(i - 1, 0)]).normalized()
		var nn := (N[i] - t * N[i].dot(t)).normalized()
		var s := t.cross(nn).normalized()
		var wi: float = w.call(arc[i] / total) if w is Callable else w
		rows["a"].append(P[i] - s * wi * 0.5)
		rows["b"].append(P[i] + s * wi * 0.5)
		rows["at"].append(P[i] - s * wi * 0.5 + nn * th)
		rows["bt"].append(P[i] + s * wi * 0.5 + nn * th)
		rows["s"].append(s)
		rows["n"].append(nn)
		rows["u"].append(rect.position.y + rect.size.y * arc[i] / total)
	var faces := [["at", "bt", "n", 1.0], ["b", "a", "n", -1.0], ["b", "bt", "s", 1.0], ["at", "a", "s", -1.0]]
	for f in faces:
		var PP := []
		var NN := []
		var UU := []
		for i in k:
			var nv: Vector3 = rows[f[2]][i] * f[3]
			PP.append(PackedVector3Array([rows[f[0]][i], rows[f[1]][i]]))
			NN.append(PackedVector3Array([nv, nv]))
			UU.append(PackedVector2Array([Vector2(rect.position.x, rows["u"][i]), Vector2(rect.end.x, rows["u"][i])]))
		grid(PP, NN, UU)
	for e in [[0, -1.0], [k - 1, 1.0]]:
		var i: int = e[0]
		var t: Vector3 = (P[mini(i + 1, k - 1)] - P[maxi(i - 1, 0)]).normalized() * e[1]
		var u: float = rows["u"][i]
		grid([PackedVector3Array([rows["a"][i], rows["b"][i]]), PackedVector3Array([rows["at"][i], rows["bt"][i]])],
				[PackedVector3Array([t, t]), PackedVector3Array([t, t])],
				[PackedVector2Array([Vector2(rect.position.x, u), Vector2(rect.end.x, u)]),
				PackedVector2Array([Vector2(rect.position.x, u), Vector2(rect.end.x, u)])])


## The part of a path within `len` metres of the point `at` (0..1) of its length.
static func sub(path: Array, at: float, len: float) -> Array:
	var P: PackedVector3Array = path[0]
	var arc := PackedFloat32Array([0.0])
	for i in range(1, P.size()):
		arc.append(arc[i - 1] + P[i].distance_to(P[i - 1]))
	var mid := arc[arc.size() - 1] * at
	var a := mid - len * 0.5
	var b := mid + len * 0.5
	var outp := PackedVector3Array()
	var outn := PackedVector3Array()
	for i in P.size():
		if arc[i] >= a and arc[i] <= b:
			outp.append(P[i])
			outn.append(path[1][i])
	if outp.size() < 2:
		var i := clampi(arc.bsearch(mid), 1, P.size() - 1)
		outp = PackedVector3Array([P[i - 1], P[i]])
		outn = PackedVector3Array([path[1][i - 1], path[1][i]])
	return [outp, outn]


static func length(path: Array) -> float:
	var P: PackedVector3Array = path[0]
	var l := 0.0
	for i in range(1, P.size()):
		l += P[i].distance_to(P[i - 1])
	return l


## A surface of revolution round `axis` from `c`: profile points (radius, distance along the axis), the circle squashed
## to an oval by `oval` (up, side). UV: round = x, along the profile = y.
func lathe(c: Vector3, axis: Vector3, up: Vector3, profile: Array, oval: Vector2, segs: int, rect: Rect2) -> void:
	axis = axis.normalized()
	var side := axis.cross(up).normalized()
	up = side.cross(axis).normalized()
	var plen := PackedFloat32Array([0.0])
	for j in range(1, profile.size()):
		plen.append(plen[j - 1] + (profile[j] as Vector2).distance_to(profile[j - 1]))
	var P := []
	var N := []
	var U := []
	for j in profile.size():
		var pr: Vector2 = profile[j]
		var tng: Vector2 = (profile[mini(j + 1, profile.size() - 1)] as Vector2) - (profile[maxi(j - 1, 0)] as Vector2)
		var pn := Vector2(-tng.y, tng.x).normalized()   # (radial, axial), facing out of the solid
		var rowp := PackedVector3Array()
		var rown := PackedVector3Array()
		var rowu := PackedVector2Array()
		for k in segs + 1:
			var a := TAU * k / segs
			var dir := up * cos(a) * oval.x + side * sin(a) * oval.y
			var ndir := (up * cos(a) / oval.x + side * sin(a) / oval.y).normalized()
			rowp.append(c + axis * pr.y + dir * pr.x)
			rown.append((ndir * pn.x + axis * pn.y).normalized())
			rowu.append(Vector2(rect.position.x + rect.size.x * k / segs,
					rect.position.y + rect.size.y * plen[j] / plen[plen.size() - 1]))
		P.append(rowp)
		N.append(rown)
		U.append(rowu)
	grid(P, N, U)


## A round tube of radius r along the points, capped. UV: along = x, round = y.
func tube(P: PackedVector3Array, r: float, segs: int, rect: Rect2) -> void:
	var k := P.size()
	var ref := Vector3.UP
	var total := 0.0
	var arc := PackedFloat32Array([0.0])
	for i in range(1, k):
		total += P[i].distance_to(P[i - 1])
		arc.append(total)
	var rows := []
	var nrows := []
	var urows := []
	var nrm := Vector3()
	for i in k:
		var t := (P[mini(i + 1, k - 1)] - P[maxi(i - 1, 0)]).normalized()
		if i == 0:
			nrm = (ref - t * ref.dot(t)).normalized()
			if nrm.length_squared() < 0.5:
				nrm = (Vector3.FORWARD - t * Vector3.FORWARD.dot(t)).normalized()
		else:
			nrm = (nrm - t * nrm.dot(t)).normalized()
		var b := t.cross(nrm)
		var rp := PackedVector3Array()
		var rn := PackedVector3Array()
		var ru := PackedVector2Array()
		for s in segs + 1:
			var a := TAU * s / segs
			var d := nrm * cos(a) + b * sin(a)
			rp.append(P[i] + d * r)
			rn.append(d)
			ru.append(Vector2(rect.position.x + rect.size.x * arc[i] / total, rect.position.y + rect.size.y * s / segs))
		rows.append(rp)
		nrows.append(rn)
		urows.append(ru)
	grid(rows, nrows, urows)
	for e in [[0, -1.0], [k - 1, 1.0]]:
		var i: int = e[0]
		var t: Vector3 = (P[mini(i + 1, k - 1)] - P[maxi(i - 1, 0)]).normalized() * e[1]
		var centre := PackedVector3Array()
		var tn := PackedVector3Array()
		var cu := PackedVector2Array()
		for s in segs + 1:
			centre.append(P[i])
			tn.append(t)
			cu.append(urows[i][s])
		var ringn := PackedVector3Array()
		for s in segs + 1:
			ringn.append(t)
		grid([centre, rows[i]], [tn, ringn], [cu, urows[i]])


# --- the pieces ------------------------------------------------------------------------------------------------------

## The helmet: rails along the high-cut rim (rim: z -> rim height, both absolute), the shroud and the harness. Each
## piece's UV rect comes from `place` (size in metres across x along -> Rect2), so they can be packed by the caller.
## The point of the chin, where a chin strap's cup sits: the front of the face a little above where it ends (about
## y -0.008 from the Head joint; below that the profile steps back to the underside of the jaw and the throat). The
## strap is 16 mm wide, so its middle has to sit this high for all of it to stay on the chin.
func chin_tip() -> Vector3:
	var tip := front_at(0.0, 0.006)
	print("chin tip at %s (from the Head joint)" % (tip - _head))
	return tip


## The skin furthest out to one side (sd = +1 / -1) at (y, z) from the Head joint: a point on the cheek or behind the
## ear that a strap is anchored to.
func side_at(sd: int, y: float, z: float) -> Vector3:
	var best := Vector3(_head.x + 0.06 * sd, _head.y + y, _head.z + z)
	# Only skin on that side; the window widens where the mesh is sparse.
	for tol in [0.006, 0.01, 0.016]:
		var x := 0.02
		for p in _cp:
			var r := p - _head
			if absf(r.y - y) < tol and absf(r.z - z) < tol and r.x * sd > x:
				x = r.x * sd
				best = p
		if x > 0.02:
			break
	return best


## The skin furthest forward at (x, y) from the Head joint: guides along the face that a path is pulled onto, where
## a point picked inside the head would snap to the underside of the jaw.
func front_at(x: float, y: float) -> Vector3:
	var best := Vector3(_head.x + x, _head.y + y, _head.z)
	var z := -INF
	for p in _cp:
		var r := p - _head
		if absf(r.x - x) < 0.006 and absf(r.y - y) < 0.006 and p.z > z:
			z = p.z
			best = p
	return best


func helmet(rim: Callable) -> Array:
	var H := _head
	var pieces := []   # [kind, path or args, width, thickness, size across, length]
	var joint := {}
	for sd in [1, -1]:
		var x: float = 0.075 * sd
		# ARC rail: from the temple back along the rim (over the ear cutaway) to behind the ear.
		var rail := []
		for z in [0.07, 0.045, 0.02, -0.01, -0.04, -0.065]:
			rail.append(Vector3(H.x + x, rim.call(H.z + z) + RAIL_W * 0.5 + 0.002, H.z + z))
		pieces.append(["ribbon", follow(rail, RAIL_OFF), RAIL_W, RAIL_T])
		# Harness: a front strap straight down the cheek from the temple and a rear strap from the back of the rim under
		# the ear meet at a triglide on the jaw, in front of and below the ear; the chin strap runs on from there.
		var j := side_at(sd, 0.048, 0.072)
		var front := follow([side_at(sd, 0.125, 0.062), side_at(sd, 0.085, 0.068), j], STRAP_OFF)
		var rear := follow([side_at(sd, 0.085, -0.06), side_at(sd, 0.066, -0.033), side_at(sd, 0.056, 0.012),
				side_at(sd, 0.05, 0.048), j], STRAP_OFF)
		joint[sd] = j
		pieces.append(["ribbon", front, STRAP_W, STRAP_T])
		pieces.append(["ribbon", rear, STRAP_W, STRAP_T])
		# Adjuster on the front strap, and the triglide where the straps meet.
		pieces.append(["ribbon", sub(front, 0.55, 0.014), STRAP_W + 0.003, STRAP_T + 0.002])
		pieces.append(["ribbon", sub(rear, 0.96, 0.016), STRAP_W + 0.004, STRAP_T + 0.0025])
	# Chin strap: triglide to triglide along the jaw and over the point of the chin (not under it, on the throat), with
	# the side-release buckle on the left of the chin.
	var tip := chin_tip()
	var ty := tip.y - H.y
	var chin: Array = wrap_face([joint[1], front_at(0.035, ty + 0.004), front_at(0.018, ty), tip,
			front_at(-0.018, ty), front_at(-0.035, ty + 0.004), joint[-1]], STRAP_OFF, 0.0)
	pieces.append(["ribbon", chin, STRAP_W, STRAP_T])
	pieces.append(["ribbon", sub(chin, 0.3, 0.03), STRAP_W + 0.004, STRAP_T + 0.004])
	pieces.append(["ribbon", sub(chin, 0.72, 0.012), STRAP_W + 0.003, STRAP_T + 0.002])
	# Nape strap round the back of the skull under the rim, with the retention dial in the middle.
	var nape := follow([Vector3(H.x + 0.066, H.y + 0.095, H.z - 0.082), Vector3(H.x + 0.045, H.y + 0.06, H.z - 0.105),
			Vector3(H.x, H.y + 0.05, H.z - 0.115), Vector3(H.x - 0.045, H.y + 0.06, H.z - 0.105),
			Vector3(H.x - 0.066, H.y + 0.095, H.z - 0.082)], STRAP_OFF)
	pieces.append(["ribbon", nape, 0.022, 0.004])
	pieces.append(["ribbon", sub(nape, 0.5, 0.03), 0.03, 0.013])
	# NVG shroud: a flat plate on the front of the shell just above the brow rim, square to the shell there (the skin
	# below has too much curvature for a strap-like path to stay flat).
	var front_z := H.z + 0.14
	var top: float = rim.call(front_z)
	var c0: Array = surf(Vector3(H.x, top + 0.032, front_z))
	var nrm: Vector3 = c0[1]
	var upd := (Vector3.UP - nrm * nrm.dot(Vector3.UP)).normalized()
	var base: Vector3 = c0[0] + nrm * 0.019
	var plate_p := PackedVector3Array()
	var plate_n := PackedVector3Array()
	for k in 5:
		plate_p.append(base + upd * lerpf(-0.02, 0.02, k / 4.0))
		plate_n.append(nrm)
	pieces.append(["ribbon", [plate_p, plate_n], 0.052, 0.01])
	return pieces


## Builds the pieces from helmet() with their UV rects (`rects`, one per piece).
func build(pieces: Array, rects: Array) -> void:
	for i in pieces.size():
		var pc: Array = pieces[i]
		ribbon(pc[1], pc[2], pc[3], rects[i])


## The headset (ComTac style): oval ear cups over the ears with the boom mic on the left. `rim` given: hung from the
## helmet's ARC rails (a rail adapter puck and an arm down to each cup), else (`rim` null) on a neckband round the nape.
## Lays out its own UVs.
func headset(rim) -> void:
	var H := _head
	# Flat-faced oval shell with rounded edges over the cushion (ComTac III): about 55 mm proud of the head, so the
	# cups stand just out past the helmet's sides and rails.
	var cup := [Vector2(0.0, 0.055), Vector2(0.024, 0.054), Vector2(0.035, 0.052), Vector2(0.041, 0.048),
			Vector2(0.044, 0.041), Vector2(0.041, 0.035), Vector2(0.044, 0.029), Vector2(0.045, 0.016),
			Vector2(0.041, 0.001), Vector2(0.035, -0.001), Vector2(0.028, 0.003), Vector2(0.027, 0.016),
			Vector2(0.0, 0.018)]
	var ends := {}
	for sd in [1, -1]:
		var e: Vector3 = ear_c[sd]
		# A touch low and forward of the ear's middle, like a cup hung from the rail.
		var c := Vector3(H.x + CUP_X * sd, H.y + e.y - 0.008, H.z + e.z + 0.004)
		lathe(c, Vector3(sd, 0, 0), Vector3.UP, cup, CUP_SCALE, 40, Rect2(0.0 if sd > 0 else 0.5, 0.0, 0.5, 0.5))
		ends[sd] = c
	if rim != null:
		for sd in [1, -1]:
			var c: Vector3 = ends[sd]
			# The rail's middle above the cup (as helmet() lays the rails), and the adapter puck on its face.
			var rz := c.z
			var on_rail := follow([Vector3(c.x, rim.call(rz) + RAIL_W * 0.5 + 0.002, rz - 0.01),
					Vector3(c.x, rim.call(rz) + RAIL_W * 0.5 + 0.002, rz + 0.01)], RAIL_OFF + RAIL_T, 0.004)
			var p: Vector3 = on_rail[0][0].lerp(on_rail[0][on_rail[0].size() - 1], 0.5)
			var out: Vector3 = (on_rail[1][0] + on_rail[1][on_rail[1].size() - 1]).normalized()
			var puck := [Vector2(0.0, 0.0), Vector2(0.015, 0.0), Vector2(0.016, 0.004), Vector2(0.015, 0.009),
					Vector2(0.0, 0.01)]
			lathe(p - out * 0.002, out, Vector3.UP, puck, Vector2.ONE, 20,
					Rect2(0.5 if sd > 0 else 0.75, 0.52, 0.25, 0.2))
			# Arm: off the puck, out past the rail and down onto the top of the cup's shell.
			var top := c + Vector3(0.043 * sd, CUP_SCALE.x * 0.03, 0.0)
			var arm := curve([p + out * 0.006, p + out * 0.016 + Vector3(0, -0.012, 0),
					top + Vector3(0, 0.014, 0), top], 0.004)
			tube(arm, 0.006, 10, Rect2(0.0, 0.52 + (0.0 if sd > 0 else 0.06), 0.5, 0.05))
	else:
		# Neckband: from the back of each cup down round the nape, clear of the skin.
		var pts := []
		for sd in [1, -1]:
			var c: Vector3 = ends[sd]
			var a := [c + Vector3(0.036 * sd, -0.03, -0.02), Vector3(H.x + 0.07 * sd, c.y - 0.075, H.z - 0.06)]
			if sd < 0:
				a.reverse()
			pts.append_array(a)
			if sd > 0:
				var back := surf(Vector3(H.x, c.y - 0.095, H.z - 0.1))
				pts.append(back[0] + back[1] * 0.016)
		for i in [1, 3]:
			var s := surf(pts[i])
			pts[i] = s[0] + s[1] * 0.016
		tube(curve(pts, 0.006), 0.0055, 10, Rect2(0.0, 0.52, 0.5, 0.1))
	# Boom mic from the front of the left cup, along the cheek to just off the corner of the mouth (lips ≈ 0.048
	# above the Head joint).
	var c: Vector3 = ends[1]
	var mouth := surf(H + Vector3(0.028, 0.048, 0.14))
	var boom := curve([c + Vector3(0.036, -0.02, 0.034), Vector3(H.x + 0.09, H.y + 0.052, H.z + 0.08),
			Vector3(H.x + 0.064, H.y + 0.049, H.z + 0.118), mouth[0] + mouth[1] * 0.016], 0.005)
	tube(boom, 0.0032, 8, Rect2(0.0, 0.64, 1.0, 0.06))
	var tip := boom[boom.size() - 1]
	var dir := (tip - boom[boom.size() - 3]).normalized()
	var ball := []
	for k in 9:
		var a := PI * k / 8.0
		ball.append(Vector2(sin(a) * 0.0085, -cos(a) * 0.012))
	lathe(tip + dir * 0.008, dir, Vector3.UP, ball, Vector2.ONE, 16, Rect2(0.0, 0.72, 0.25, 0.25))
