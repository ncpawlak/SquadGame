class_name CoverShapesA
extends RefCounted
## Cover group, part A: container, crate, barrels, sandbags, barrier. Every builder returns a mesh built for the model
## contract (+Y up, +X long, origin bottom-centre) at the kind's typical footprint, and a cheaper LOW one when
## `detail` is false. Deterministic: only fixed numbers and small integer hashes, no engine RNG.

const PAINT := Color(0.9, 0.9, 0.9)
const DARK := Color(0.13, 0.13, 0.14)
const STEEL := Color(0.42, 0.44, 0.47)
const WOOD := Color(0.6, 0.45, 0.27)
const WOOD_D := Color(0.42, 0.3, 0.18)
const WHITE := Color(0.88, 0.87, 0.82)


static func _h(i: int) -> float:
	return float(absi((i * 73856093) ^ (i * 19349663 + 7)) % 1000) / 1000.0


# --- container 6.1 x 2.6 x 2.6 -------------------------------------------------------------

static func container(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var L := 6.1
	var W := 2.6
	var H := 2.6
	var hl := L * 0.5
	var hw := W * 0.5
	var paint := PAINT if v == 0 else Color(0.84, 0.82, 0.8)
	# frame and floor
	k.gbox(Vector3(0, 0, 0), Vector3(L, 0.18, W), DARK, 0.0, 0.2)
	k.gbox(Vector3(0, 0.18, 0), Vector3(L - 0.2, H - 0.18 - 0.14, W - 0.24), paint, 1.0, 0.25)
	k.gbox(Vector3(0, H - 0.14, 0), Vector3(L, 0.1, W), paint * 0.85, 1.0, 0.1)
	if not detail:
		for sz in [-1.0, 1.0]:
			for i in 3:
				k.gbox(Vector3(-1.8 + i * 1.8, 0.22, sz * (hw - 0.02)), Vector3(0.7, H - 0.5, 0.07), paint * 0.82, 1.0, 0.25)
		for dz in [-0.3, 0.3]:
			k.gbox(Vector3(hl - 0.06, 0.25, dz), Vector3(0.1, 2.0, 0.07), STEEL)
		return k.build()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			k.gbox(Vector3(sx * (hl - 0.12), 0.18, sz * (hw - 0.12)), Vector3(0.24, H - 0.18, 0.24), STEEL * 0.75, 0.0, 0.3)
	for sz in [-1.0, 1.0]:
		k.gbox(Vector3(0, H - 0.2, sz * (hw - 0.06)), Vector3(L - 0.4, 0.12, 0.12), STEEL * 0.8, 0.0, 0.1)
	# corrugated long sides
	var period := 0.55 if v == 0 else 0.62
	var amp := 0.065 if v == 0 else 0.09
	var span := L - 0.5
	var n := int(span / period)
	var x0 := -float(n) * period * 0.5
	var ctr := Vector3(0, H * 0.5, 0)
	var yb := 0.18
	var yt := H - 0.14
	var ao := 0.34 if v == 0 else 0.48
	for sz in [-1.0, 1.0]:
		var zo: float = sz * (hw - 0.025)
		var zi: float = sz * (hw - 0.025 - amp)
		for i in n:
			var xa := x0 + i * period
			var q := period * 0.25
			var pts := [[xa, zo], [xa + q, zo], [xa + 2.0 * q, zi], [xa + 3.0 * q, zi], [xa + 4.0 * q, zo]]
			for j in 4:
				var f := 1.0 if (j == 0 or j == 2) else (1.08 if sz * (pts[j + 1][1] - pts[j][1]) < 0 else 0.9)
				k.gquad([Vector3(pts[j][0], yb, pts[j][1]), Vector3(pts[j + 1][0], yb, pts[j + 1][1]),
					Vector3(pts[j + 1][0], yt, pts[j + 1][1]), Vector3(pts[j][0], yt, pts[j][1])], ctr, paint, 1.0, yb, yt, ao, f)
	# roof ribs
	for dz in [-0.75, 0.0, 0.75]:
		k.gbox(Vector3(0, H - 0.04, dz), Vector3(L - 0.7, 0.04, 0.26), paint * 0.78, 1.0, 0.0)
	# door end (+X)
	k.gbox(Vector3(hl - 0.1, 0.2, 0), Vector3(0.05, H - 0.38, W - 0.5), paint * 0.92, 1.0, 0.25)
	for dz in [-0.52, -0.2, 0.2, 0.52]:
		k.gbox(Vector3(hl - 0.07, 0.26, dz), Vector3(0.06, 2.05, 0.06), STEEL, 0.0, 0.1)
		k.gbox(Vector3(hl - 0.04, 0.9, dz + 0.0), Vector3(0.05, 0.22, 0.1), STEEL * 0.85, 0.0, 0.0)
		k.gbox(Vector3(hl - 0.05, 0.22, dz), Vector3(0.07, 0.07, 0.12), STEEL * 0.7, 0.0, 0.0)
		k.gbox(Vector3(hl - 0.05, 2.28, dz), Vector3(0.07, 0.07, 0.12), STEEL * 0.7, 0.0, 0.0)
	k.gbox(Vector3(hl - 0.07, 0.26, 0), Vector3(0.05, 2.05, 0.03), DARK, 0.0, 0.0)
	for sz in [-1.0, 1.0]:
		k.gbox(Vector3(hl - 0.07, 0.4, sz * (hw - 0.34)), Vector3(0.05, 0.12, 0.1), DARK, 0.0, 0.0)
		k.gbox(Vector3(hl - 0.07, 2.0, sz * (hw - 0.34)), Vector3(0.05, 0.12, 0.1), DARK, 0.0, 0.0)
	# closed end (-X): two embossed panels and a data plate
	for sz in [-1.0, 1.0]:
		k.gbox(Vector3(-hl + 0.06, 0.5, sz * 0.52), Vector3(0.05, 1.7, 0.7), paint * 0.8, 1.0, 0.2)
	k.gbox(Vector3(-hl + 0.05, 1.5, 0), Vector3(0.04, 0.26, 0.34), WHITE, 0.0, 0.0)
	# stencil code on both long sides (white plate + dark characters), a hazard band on variant 1
	for sz in [-1.0, 1.0]:
		var zs: float = sz * hw
		k.gbox(Vector3(hl - 1.45, 1.75, zs - 0.02), Vector3(1.0, 0.3, 0.04), WHITE * 0.95, 0.0, 0.0)
		for i in 4:
			k.gbox(Vector3(hl - 1.8 + i * 0.22, 1.82, zs + sz * 0.0), Vector3(0.12, 0.16, 0.05), DARK * (1.0 + _h(i + v) * 0.5), 0.0, 0.0)
		if v == 1:
			k.gbox(Vector3(-0.4, 0.28, zs - 0.02), Vector3(3.0, 0.26, 0.04), Color(0.78, 0.62, 0.1), 0.0, 0.0)
	return k.build()


# --- crate 2.2 x 2.2 x 1.25 --------------------------------------------------------------------

static func _wood_crate(k: CoverKit, pos: Vector3, s: Vector3, yaw: float, tint: float, brace: bool) -> void:
	var xf_basis := Basis(Vector3.UP, yaw)
	var post := 0.14 * minf(s.x, 2.0) / 2.0 + 0.04
	# body, posts, lid, skid, as plain boxes in yaw by transforms
	k.xbox(Transform3D(xf_basis, pos + Vector3(0, s.y * 0.5, 0)), Vector3(s.x - 0.08, s.y - 0.14, s.z - 0.08), WOOD, tint, 0.32)
	k.xbox(Transform3D(xf_basis, pos + Vector3(0, s.y - 0.05, 0)), Vector3(s.x, 0.1, s.z), WOOD * 0.85, tint, 0.1)
	k.xbox(Transform3D(xf_basis, pos + Vector3(0, 0.05, 0)), Vector3(s.x, 0.1, s.z), WOOD_D, 0.0, 0.2)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			k.xbox(Transform3D(xf_basis, pos + xf_basis * Vector3(sx * (s.x * 0.5 - post * 0.5), s.y * 0.5, sz * (s.z * 0.5 - post * 0.5))),
				Vector3(post, s.y - 0.02, post), WOOD_D, 0.0, 0.3)
	if brace:
		for side in 4:
			var yb := xf_basis * Basis(Vector3.UP, side * PI * 0.5)
			var w := (s.x if side % 2 == 0 else s.z) - post * 2.0 - 0.06
			var hh := s.y - 0.3
			var ang := atan2(hh, w)
			var ln := sqrt(w * w + hh * hh)
			var off := yb * Vector3(0, s.y * 0.5, (s.z if side % 2 == 0 else s.x) * 0.5 + 0.0)
			for sg in [-1.0, 1.0]:
				k.xbox(Transform3D(yb * Basis(Vector3.BACK, sg * ang), pos + off), Vector3(ln, 0.09, 0.05), WOOD * 0.78, 0.0, 0.1)


static func crate(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var S := 2.2
	var H := 1.25
	if v == 0:
		_wood_crate(k, Vector3.ZERO, Vector3(S, H, S), 0.0, 0.5, detail)
		if detail:
			for side in [-1.0, 1.0]:
				k.gbox(Vector3(-0.35, 0.3, side * (S * 0.5 + 0.0)), Vector3(0.7, 0.34, 0.03), WHITE * 0.9, 0.0, 0.0)
				k.gbox(Vector3(-0.35, 0.37, side * (S * 0.5 + 0.0)), Vector3(0.5, 0.06, 0.04), DARK, 0.0, 0.0)
				k.gbox(Vector3(-0.35, 0.47, side * (S * 0.5 + 0.0)), Vector3(0.3, 0.05, 0.04), DARK, 0.0, 0.0)
			for sx in [-1.0, 1.0]:
				k.gbox(Vector3(sx * (S * 0.5), 0.3, 0.2), Vector3(0.03, 0.4, 0.6), WHITE * 0.9, 0.0, 0.0)
	elif v == 1:
		# steel military box: tinted body, lid lip, ribs, latches, stencil
		var c := Color(0.74, 0.78, 0.7)
		k.gbox(Vector3(0, 0, 0), Vector3(S, 0.12, S), DARK, 0.0, 0.1)
		k.gbox(Vector3(0, 0.12, 0), Vector3(S - 0.06, H - 0.12 - 0.3, S - 0.06), c, 1.0, 0.35)
		k.gbox(Vector3(0, H - 0.3, 0), Vector3(S, 0.3, S), c * 0.93, 1.0, 0.1)
		if detail:
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					k.gbox(Vector3(sx * (S * 0.5 - 0.1), 0, sz * (S * 0.5 - 0.1)), Vector3(0.22, H, 0.22), STEEL * 0.8, 0.0, 0.3)
			for side in 4:
				var b := Basis(Vector3.UP, side * PI * 0.5)
				for dz in [-0.55, 0.55]:
					k.xbox(Transform3D(b, b * Vector3(dz, 0.55, S * 0.5 - 0.0)), Vector3(0.12, 0.65, 0.04), c * 0.75, 1.0, 0.2)
				k.xbox(Transform3D(b, b * Vector3(0, H - 0.34, S * 0.5)), Vector3(0.28, 0.1, 0.07), STEEL, 0.0, 0.0)
				k.xbox(Transform3D(b, b * Vector3(0, 0.65, S * 0.5)), Vector3(0.7, 0.12, 0.03), Color(0.85, 0.7, 0.15), 0.0, 0.0)
	else:
		# a small stack: big wooden crate under a smaller one turned a little
		_wood_crate(k, Vector3.ZERO, Vector3(2.15, 0.8, 2.15), 0.0, 0.5, detail)
		_wood_crate(k, Vector3(0.05, 0.8, 0.0), Vector3(1.3, 0.45, 1.3), 0.28, 0.5, false)
	return k.build()


# --- barrels 1.6 x 1.6 x 1.0 -------------------------------------------------------------------

const BARREL_COLS: Array[Color] = [Color(0.66, 0.24, 0.2), Color(0.22, 0.4, 0.62), Color(0.34, 0.36, 0.38), Color(0.84, 0.56, 0.16)]


static func _barrel(k: CoverKit, xf: Transform3D, col: Color, segs: int, detail: bool) -> void:
	if detail:
		var prof := [Vector2(0.3, 0.0), Vector2(0.345, 0.06), Vector2(0.375, 0.32), Vector2(0.355, 0.5), Vector2(0.375, 0.7), Vector2(0.345, 0.94), Vector2(0.32, 1.0)]
		k.lathe(xf, prof, segs, col, 0.0, 0.32, [0.8, 1.0, 0.72, 1.0, 0.72, 1.0, 0.8], true, false)
		k.gbox((xf.origin + xf.basis * Vector3(0.14, 0.95, 0.0)), Vector3(0.1, 0.05, 0.1), STEEL, 0.0, 0.0)
	else:
		var prof := [Vector2(0.31, 0.0), Vector2(0.37, 0.33), Vector2(0.37, 0.7), Vector2(0.32, 1.0)]
		k.lathe(xf, prof, segs, col, 0.0, 0.3, [0.85, 1.0, 1.0, 0.85], true, false)


static func barrels(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var segs := 8 if detail else 5
	if v == 0:
		var i := 0
		for sx in [-0.41, 0.41]:
			for sz in [-0.41, 0.41]:
				_barrel(k, Transform3D(Basis(), Vector3(sx, 0.0, sz)), BARREL_COLS[i % 4], segs, detail)
				i += 1
		if detail:
			k.gbox(Vector3(0, 0.0, 0), Vector3(0.5, 0.03, 0.5), DARK, 0.0, 0.0)
	else:
		# on a pallet: two standing, one lying across the front
		k.gbox(Vector3(0, 0, 0), Vector3(1.55, 0.1, 1.55), WOOD_D, 0.0, 0.35)
		if detail:
			for z in [-0.6, 0.0, 0.6]:
				k.gbox(Vector3(0, 0.1, z), Vector3(1.55, 0.03, 0.18), WOOD, 0.0, 0.1)
		var sc := Basis.from_scale(Vector3(1.0, 0.89, 1.0))
		_barrel(k, Transform3D(sc, Vector3(-0.4, 0.1, -0.4)), BARREL_COLS[2 + (v % 2)], segs, detail)
		_barrel(k, Transform3D(sc, Vector3(0.42, 0.1, -0.34)), BARREL_COLS[0], segs, detail)
		var lie := Basis(Vector3.BACK, PI * 0.5) * Basis.from_scale(Vector3(0.78, 0.8, 0.78))
		_barrel(k, Transform3D(lie, Vector3(0.3, 0.1 + 0.36 * 0.78, 0.42)), BARREL_COLS[3], segs, detail)
		if detail:
			_barrel(k, Transform3D(Basis.from_scale(Vector3(0.7, 0.62, 0.7)), Vector3(0.52, 0.1, 0.5)), BARREL_COLS[1], segs, detail)
	return k.build()


# --- sandbags 2.0 x 1.2 x 1.1 tile --------------------------------------------------------------

static func sandbags(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var sand := Color(0.84, 0.76, 0.58)
	var rows := 4 if v == 0 else 3
	var rh := 1.1 / rows
	var W := 1.2
	if not detail:
		var prof := [Vector2(-0.6, 0.0), Vector2(0.6, 0.0), Vector2(0.5, 0.75), Vector2(0.32, 1.1), Vector2(-0.32, 1.1), Vector2(-0.5, 0.75)]
		if v == 1:
			prof = [Vector2(-0.6, 0.0), Vector2(0.6, 0.0), Vector2(0.42, 1.1), Vector2(-0.42, 1.1)]
		k.prism_x(prof, -1.0, 1.0, sand, 1.0, 0.35, true)
		for r in rows - 1:
			k.gbox(Vector3(0, (r + 1) * rh - 0.02, 0), Vector3(2.0, 0.03, 1.2 - 0.3 * float(r + 1) / rows), sand * 0.72, 1.0, 0.0)
		return k.build()
	# hidden core so the wall reads solid from every side
	k.gbox(Vector3(0, 0.0, 0), Vector3(1.96, 1.04, 0.5), sand * 0.7, 1.0, 0.4)
	for r in rows:
		var zoff := W * 0.5 - 0.3 - (0.0 if v == 0 else 0.07 * r)
		var bw := 0.6 - (0.0 if v == 0 else 0.07 * r)
		var odd := r % 2 == 1
		var xs: Array = [[-1.0, -0.667], [-0.667, 0.0], [0.0, 0.667], [0.667, 1.0]] if odd else [[-1.0, -0.333], [-0.333, 0.333], [0.333, 1.0]]
		for side in [-1.0, 1.0]:
			for i in xs.size():
				var a: float = xs[i][0]
				var b: float = xs[i][1]
				var jit := _h(r * 31 + i * 7 + (1 if side > 0 else 0) + v * 11)
				var yaw := (jit - 0.5) * 0.07
				var ln := (b - a) - 0.03
				k.pillow(Vector3((a + b) * 0.5, r * rh, side * zoff), Vector3(ln, rh + 0.0, bw), sand * (0.9 + 0.2 * jit), 1.0, 0.4, 0.78, 1.07, yaw)
	return k.build()


# --- barrier 2.0 x 1.0 x 1.15 tile ----------------------------------------------------------------

static func barrier(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var red := Color(0.8, 0.2, 0.16)
	var white := Color(0.9, 0.9, 0.88)
	if v == 0:
		# red-white road barrier: three striped boards on two A-frame legs
		for b in 3:
			var y := 0.46 + b * 0.22
			var n := 5 if detail else 2
			var sw := 2.0 / n
			for i in n:
				k.gbox(Vector3(-1.0 + (i + 0.5) * sw, y, 0), Vector3(sw, 0.21, 0.07), red if (i + b) % 2 == 0 else white, 0.0, 0.18)
		for sx in [-0.7, 0.7]:
			for sz in [-1.0, 1.0]:
				k.xbox(Transform3D(Basis(Vector3.RIGHT, sz * 0.32), Vector3(sx, 0.37, sz * 0.2)), Vector3(0.08, 0.72, 0.07), STEEL * 0.8, 0.0, 0.2)
			k.gbox(Vector3(sx, 0.0, 0), Vector3(0.1, 0.07, 1.0), DARK, 0.0, 0.0)
		k.gbox(Vector3(0, 1.1, 0), Vector3(2.0, 0.05, 0.1), STEEL, 0.0, 0.0)
		if detail:
			for sx in [-0.7, 0.7]:
				k.gbox(Vector3(sx, 1.1, 0), Vector3(0.12, 0.05, 0.12), Color(0.9, 0.65, 0.1), 0.0, 0.0)
	elif v == 1:
		# concrete jersey barrier with a hazard band and steel loops
		var c := Color(0.8, 0.79, 0.76)
		var prof := [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.44, 0.25), Vector2(0.2, 0.72), Vector2(0.15, 1.15), Vector2(-0.15, 1.15), Vector2(-0.2, 0.72), Vector2(-0.44, 0.25)]
		k.prism_x(prof, -0.99, 0.99, c, 1.0, 0.45, true)
		if detail:
			k.prism_x([Vector2(-0.194, 0.86), Vector2(0.194, 0.86), Vector2(0.16, 1.14), Vector2(-0.16, 1.14)], -0.992, 0.992, Color(0.85, 0.7, 0.12), 0.0, 0.0, false)
			for i in 4:
				k.xbox(Transform3D(Basis(Vector3.RIGHT, 0.0), Vector3(-0.78 + i * 0.52, 1.0, 0.16)), Vector3(0.3, 0.16, 0.012), DARK, 0.0, 0.0)
			for sx in [-0.99, 0.99]:
				k.gbox(Vector3(sx, 0.62, 0), Vector3(0.04, 0.12, 0.3), STEEL, 0.0, 0.0)
	else:
		# plastic water-filled barrier: stepped silhouette, vertical orange-white bands, filler cap
		var segs := 4
		for i in segs:
			var x0 := -1.0 + i * 0.5
			var col := Color(0.9, 0.42, 0.1) if i % 2 == 0 else white
			var prof := [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 0.3), Vector2(0.28, 0.45), Vector2(0.28, 0.85), Vector2(0.18, 1.0), Vector2(0.18, 1.15), Vector2(-0.18, 1.15), Vector2(-0.18, 1.0), Vector2(-0.28, 0.85), Vector2(-0.28, 0.45), Vector2(-0.5, 0.3)]
			if not detail:
				prof = [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.28, 0.6), Vector2(0.18, 1.15), Vector2(-0.18, 1.15), Vector2(-0.28, 0.6)]
			k.prism_x(prof, x0 + 0.005, x0 + 0.495, col, 0.0, 0.3, true)
	return k.build()
