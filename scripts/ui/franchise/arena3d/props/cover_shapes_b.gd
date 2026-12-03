class_name CoverShapesB
extends RefCounted
## Cover group, part B: planter, table, stall, hay, dumpster, fence (see CoverShapesA for the conventions).

const DARK := Color(0.13, 0.13, 0.14)
const STEEL := Color(0.45, 0.47, 0.5)
const WOOD := Color(0.6, 0.45, 0.27)
const WOOD_D := Color(0.42, 0.3, 0.18)
const CREAM := Color(0.93, 0.9, 0.82)


static func _h(i: int) -> float:
	return float(absi((i * 73856093) ^ (i * 19349663 + 7)) % 1000) / 1000.0


# --- planter 2.2 x 2.2 x 1.25 ---------------------------------------------------------------------

static func planter(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var soil := Color(0.28, 0.19, 0.12)
	var leaf := Color(0.2, 0.46, 0.2)
	if v == 0:
		var c := Color(0.8, 0.78, 0.74)
		k.gbox(Vector3(0, 0, 0), Vector3(2.2, 0.1, 2.2), c * 0.6, 1.0, 0.2)
		k.gbox(Vector3(0, 0.1, 0), Vector3(2.12, 0.58, 2.12), c, 1.0, 0.4)
		# rim as four slabs round an open soil bed
		for s in [-1.0, 1.0]:
			k.gbox(Vector3(0, 0.68, s * 1.0), Vector3(2.2, 0.1, 0.2), c * 1.05, 1.0, 0.0)
			k.gbox(Vector3(s * 1.0, 0.68, 0), Vector3(0.2, 0.1, 1.8), c * 1.05, 1.0, 0.0)
		k.gbox(Vector3(0, 0.62, 0), Vector3(1.8, 0.1, 1.8), soil, 0.0, 0.0)
		var n := 3 if detail else 2
		for i in n:
			var a := TAU * i / n + 0.5
			var p := Vector3(cos(a) * 0.42, 0.7, sin(a) * 0.42) if n > 2 else Vector3((i - 0.5) * 0.9, 0.7, 0)
			var r := 0.55 if i == 0 else 0.46
			var col := leaf.lerp(Color(0.34, 0.55, 0.24), _h(i + 3))
			k.blob(Vector3(p.x, 0.86, p.z), Vector3(r * 1.1, 0.35 if i == 0 else 0.3, r * 1.1), col, 5 + i, 7 if detail else 5, 4 if detail else 3, 0.1)
	else:
		# round stone tub with a fat shrub and flowers
		var c := Color(0.78, 0.74, 0.68)
		var segs := 10 if detail else 7
		var prof := [Vector2(0.86, 0.0), Vector2(1.0, 0.1), Vector2(1.04, 0.6), Vector2(1.1, 0.7), Vector2(0.98, 0.7)]
		k.lathe(Transform3D(), prof, segs, c, 1.0, 0.4, [0.7, 1.0, 1.0, 1.1, 0.9], false, true)
		k.lathe(Transform3D(), [Vector2(0.98, 0.64), Vector2(0.92, 0.64), Vector2(0.0, 0.66)], segs, soil, 0.0, 0.0, [], false, false)
		k.blob(Vector3(0, 0.84, 0), Vector3(0.85, 0.38, 0.85), leaf, 21, 7 if detail else 5, 4 if detail else 3, 0.1)
		if detail:
			k.blob(Vector3(0.5, 0.82, 0.4), Vector3(0.4, 0.3, 0.4), leaf * 1.15, 9, 6, 3, 0.1)
			var fl: Array[Color] = [Color(0.9, 0.3, 0.35), Color(0.95, 0.8, 0.3), Color(0.9, 0.5, 0.75), Color(0.95, 0.95, 0.9)]
			for i in 6:
				var a := TAU * i / 6.0 + 0.3
				k.blob(Vector3(cos(a) * 0.62, 0.98 + _h(i) * 0.08, sin(a) * 0.62 * 0.9), Vector3(0.12, 0.1, 0.12), fl[i % 4], 40 + i, 5, 2, 0.05)
	return k.build()


# --- table 2.6 x 1.2 x 0.86 -----------------------------------------------------------------------

static func table(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var wood := WOOD
	if v == 0:
		# picnic table: three top boards, two benches, A-frame legs
		if detail:
			for i in 3:
				k.gbox(Vector3(0, 0.78, -0.32 + i * 0.32), Vector3(2.6, 0.08, 0.3), wood * (0.95 + 0.06 * _h(i)), 0.35, 0.25)
		else:
			k.gbox(Vector3(0, 0.78, 0), Vector3(2.6, 0.08, 0.94), wood, 0.35, 0.25)
		for sz in [-1.0, 1.0]:
			k.gbox(Vector3(0, 0.4, sz * 0.49), Vector3(2.5, 0.06, 0.22), wood * 0.9, 0.35, 0.25)
		for sx in [-0.85, 0.85]:
			for sz in [-1.0, 1.0]:
				k.xbox(Transform3D(Basis(Vector3.RIGHT, sz * 0.44), Vector3(sx, 0.43, sz * 0.33)), Vector3(0.09, 0.88, 0.07), WOOD_D, 0.0, 0.3)
			k.gbox(Vector3(sx, 0.7, 0.0), Vector3(0.07, 0.06, 0.9), WOOD_D, 0.0, 0.0)
	else:
		# trestle table with a runner cloth and four stools
		k.gbox(Vector3(0, 0.74, 0), Vector3(2.6, 0.07, 0.78), wood, 0.35, 0.25)
		k.gbox(Vector3(0, 0.81, 0), Vector3(1.7, 0.05, 0.8), Color(0.88, 0.86, 0.8), 1.0, 0.0)
		for sx in [-0.95, 0.95]:
			for sg in [-1.0, 1.0]:
				k.xbox(Transform3D(Basis(Vector3.RIGHT, sg * 0.28), Vector3(sx, 0.4, 0)), Vector3(0.07, 0.78, 0.07), STEEL * 0.8, 0.0, 0.3)
			k.gbox(Vector3(sx, 0.0, 0), Vector3(0.06, 0.05, 0.8), DARK, 0.0, 0.0)
		if detail:
			for sx in [-0.6, 0.6]:
				for sz in [-1.0, 1.0]:
					k.lathe(Transform3D(Basis(), Vector3(sx, 0, sz * 0.42)), [Vector2(0.14, 0.0), Vector2(0.13, 0.4), Vector2(0.18, 0.43)], 8, wood, 0.0, 0.3)
		else:
			for sx in [-0.6, 0.6]:
				for sz in [-1.0, 1.0]:
					k.gbox(Vector3(sx - 0.15, 0, sz * 0.42 - 0.15), Vector3(0.3, 0.43, 0.3), wood, 0.0, 0.3)
	return k.build()


# --- stall 3.2 x 1.8 x 2.4, front towards +Z ---------------------------------------------------------

static func stall(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var L := 3.2
	var hw := 0.9
	var goods: Array[Color] = [Color(0.82, 0.22, 0.2), Color(0.92, 0.72, 0.2), Color(0.34, 0.62, 0.3), Color(0.9, 0.5, 0.15)]
	var awn := Color(0.82, 0.3, 0.26) if v == 0 else Color(0.3, 0.5, 0.62)
	# back wall of boards, posts, counter
	k.gbox(Vector3(0, 0, -hw + 0.05), Vector3(L - 0.2, 2.0, 0.08), WOOD * 0.85, 0.0, 0.3)
	for sx in [-1.0, 1.0]:
		if detail:
			k.gbox(Vector3(sx * (L * 0.5 - 0.07), 0, -hw + 0.07), Vector3(0.13, 2.35, 0.13), WOOD_D, 0.0, 0.3)
		k.gbox(Vector3(sx * (L * 0.5 - 0.07), 0, hw - 0.1), Vector3(0.12, 2.12, 0.12), WOOD_D, 0.0, 0.3)
	k.gbox(Vector3(0, 0, 0.42), Vector3(L - 0.1, 0.88, 0.46), WOOD, 0.0, 0.4)
	k.gbox(Vector3(0, 0.88, 0.42), Vector3(L, 0.06, 0.58), WOOD * 1.12, 0.0, 0.0)
	# striped roof
	var n := 8 if detail else 4
	var sw := L / n
	for i in n:
		var col := awn if i % 2 == 0 else CREAM
		var m := 1.0 if i % 2 == 0 else 0.0
		var x0 := -L * 0.5 + i * sw
		if v == 0:
			k.prism_x([Vector2(-hw, 2.4), Vector2(hw, 2.1), Vector2(hw, 2.04), Vector2(-hw, 2.34)], x0, x0 + sw, col, m, 0.0, i == 0 or i == n - 1)
			if detail:
				k.gbox(Vector3(x0 + sw * 0.5, 1.84, hw - 0.04), Vector3(sw, 0.2, 0.03), col, m, 0.0)
		else:
			k.prism_x([Vector2(-hw, 2.1), Vector2(0.0, 2.4), Vector2(hw, 2.1), Vector2(hw, 2.04), Vector2(-hw, 2.04)], x0, x0 + sw, col, m, 0.0, true)
			if detail:
				k.gbox(Vector3(x0 + sw * 0.5, 1.86, hw - 0.03), Vector3(sw, 0.18, 0.03), col, m, 0.0)
	# goods on the counter and shelves behind
	var ng := 5 if detail else 2
	for i in ng:
		var gx := -L * 0.5 + 0.4 + i * (L - 0.8) / maxf(1.0, ng - 1.0)
		if detail:
			k.gbox(Vector3(gx, 0.94, 0.38), Vector3(0.38, 0.2, 0.34), WOOD_D, 0.0, 0.2)
		k.gbox(Vector3(gx, 1.14, 0.38), Vector3(0.3, 0.14, 0.26), goods[(i + v) % 4], 0.0, 0.1)
	if detail:
		for y in [1.25, 1.75]:
			k.gbox(Vector3(0, y, -hw + 0.2), Vector3(L - 0.4, 0.05, 0.22), WOOD, 0.0, 0.1)
			for i in 6:
				k.gbox(Vector3(-1.2 + i * 0.48, y + 0.05, -hw + 0.2), Vector3(0.28, 0.28 - 0.04 * (i % 3), 0.18), goods[(i + int(y * 4.0)) % 4], 0.0, 0.2)
		k.gbox(Vector3(-L * 0.5 + 0.3, 0, hw - 0.4), Vector3(0.5, 0.5, 0.5), WOOD * 0.9, 0.0, 0.3)
	return k.build()


# --- hay 2.4 x 2.4 x 1.8 ---------------------------------------------------------------------------

static func hay(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var straw := Color(0.86, 0.72, 0.34)
	var strap := Color(0.2, 0.22, 0.24)
	if v == 0:
		# rectangular bales: 2 x 2 on the ground, 2 across above, 1 on top
		var bw := Vector3(1.1, 0.6, 1.1)
		var layers := [
			[Vector3(-0.58, 0, -0.58), Vector3(0.58, 0, -0.58), Vector3(-0.58, 0, 0.58), Vector3(0.58, 0, 0.58)],
			[Vector3(0, 0.6, -0.5), Vector3(0, 0.6, 0.5)],
			[Vector3(0.1, 1.2, 0.0)],
		]
		var idx := 0
		for li in layers.size():
			for p in layers[li]:
				var j := _h(idx + 5)
				var size := bw if li != 1 else Vector3(1.9, 0.6, 0.95)
				if li == 2:
					size = Vector3(1.5, 0.6, 1.0)
				var col := straw * (0.88 + 0.2 * j)
				k.pillow(p, size, col, 0.5, 0.4, 0.93, 1.03, (j - 0.5) * 0.1)
				if detail:
					for dx in [-0.28, 0.28]:
						k.gbox(p + Vector3(dx * size.x * 0.9, 0.0, 0.0), Vector3(0.045, size.y + 0.01, size.z + 0.02), strap, 0.0, 0.0)
				idx += 1
	else:
		# upright round bales: four on the ground, one on top of the middle
		var r := 0.58
		var segs := 8 if detail else 5
		var spots := [Vector3(-0.58, 0, -0.58), Vector3(0.58, 0, -0.58), Vector3(-0.58, 0, 0.58), Vector3(0.58, 0, 0.58), Vector3(0.0, 0.85, 0.0)]
		for i in spots.size():
			var j := _h(i * 3 + 1)
			var prof := [Vector2(r, 0.0), Vector2(r, 0.8), Vector2(r * 0.86, 0.85)]
			var fc := [1.0, 1.0, 0.95]
			if detail:
				prof = [Vector2(r * 0.93, 0.0), Vector2(r, 0.06), Vector2(r, 0.36), Vector2(r + 0.015, 0.38), Vector2(r + 0.015, 0.44), Vector2(r, 0.46), Vector2(r, 0.79), Vector2(r * 0.9, 0.85)]
				fc = [0.9, 1.0, 1.0, 0.3, 0.3, 1.0, 1.0, 0.95]
			k.lathe(Transform3D(Basis(Vector3.UP, j * 3.0), spots[i]), prof, segs, straw * (0.88 + 0.2 * j), 0.5, 0.35, fc, true, false)
	return k.build()


# --- dumpster 2.4 x 1.2 x 1.25 ------------------------------------------------------------------------

static func dumpster(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var L := 2.4
	if v == 0:
		var c := Color(0.3, 0.55, 0.42)
		k.prism_x([Vector2(-0.5, 0.2), Vector2(0.5, 0.2), Vector2(0.58, 1.0), Vector2(-0.58, 1.0)], -L * 0.5, L * 0.5, c, 1.0, 0.4, true)
		k.gbox(Vector3(0, 0.0, 0), Vector3(L - 0.2, 0.2, 0.9), DARK, 0.0, 0.0)
		k.gbox(Vector3(0, 0.98, 0), Vector3(L + 0.04, 0.08, 1.2), c * 0.78, 1.0, 0.0)
		for sz in [-1.0, 1.0]:
			k.xbox(Transform3D(Basis(Vector3.RIGHT, sz * -0.2), Vector3(0, 1.13, sz * 0.3)), Vector3(L - 0.06, 0.07, 0.62), Color(0.18, 0.2, 0.22), 0.0, 0.0)
		if detail:
			for i in 4:
				for sz in [-1.0, 1.0]:
					k.gbox(Vector3(-0.9 + i * 0.6, 0.2, sz * 0.54), Vector3(0.08, 0.78, 0.09), c * 0.8, 1.0, 0.2)
			for sx in [-1.0, 1.0]:
				k.gbox(Vector3(sx * 1.1, 0.0, -0.45), Vector3(0.18, 0.18, 0.1), DARK, 0.0, 0.0)
				k.cylinder(Vector3(sx * 1.0, 0.13, 0.5), 0.13, 0.1, 8, DARK, 0.0, 2)
				k.cylinder(Vector3(sx * 1.0, 0.13, -0.5), 0.13, 0.1, 8, DARK, 0.0, 2)
				k.gbox(Vector3(sx * (L * 0.5 + 0.0), 0.35, 0.0), Vector3(0.06, 0.12, 0.7), STEEL * 0.7, 0.0, 0.0)
			k.gbox(Vector3(0.3, 0.55, 0.585), Vector3(0.5, 0.3, 0.02), Color(0.9, 0.9, 0.85), 0.0, 0.0)
	else:
		# open steel skip, tapering outwards, rubbish heaped in the top
		var c := Color(0.62, 0.36, 0.2)
		k.prism_x([Vector2(-0.45, 0.1), Vector2(0.45, 0.1), Vector2(0.6, 1.0), Vector2(-0.6, 1.0)], -L * 0.5 + 0.05, L * 0.5 - 0.05, c, 0.6, 0.45, true)
		k.gbox(Vector3(0, 0.0, 0), Vector3(L - 0.1, 0.12, 0.8), DARK, 0.0, 0.0)
		k.gbox(Vector3(0, 0.96, 0), Vector3(L, 0.1, 1.2), c * 0.8, 0.6, 0.0)
		k.gbox(Vector3(0, 0.96, 0), Vector3(L - 0.2, 0.1, 1.0), Color(0.16, 0.14, 0.12), 0.0, 0.0)
		var junk: Array[Color] = [Color(0.45, 0.4, 0.3), Color(0.3, 0.32, 0.36), Color(0.55, 0.5, 0.45), Color(0.4, 0.28, 0.2)]
		for i in (4 if detail else 2):
			k.blob(Vector3(-0.8 + i * 0.5, 1.02, ((i % 2) - 0.5) * 0.3), Vector3(0.36, 0.2, 0.32), junk[i], 60 + i, 6, 3, 0.2)
		if detail:
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					k.gbox(Vector3(sx * 0.9, 0.2, sz * 0.52), Vector3(0.1, 0.75, 0.08), c * 0.7, 0.6, 0.2)
			for sx in [-1.0, 1.0]:
				k.gbox(Vector3(sx * (L * 0.5 + 0.0) - 0.05, 0.75, -0.1), Vector3(0.06, 0.14, 0.2), STEEL, 0.0, 0.0)
	return k.build()


# --- fence tile 2.0 x 0.3 x 1.25 (local x along the fence) ------------------------------------------------

static func fence(v: int, detail: bool) -> ArrayMesh:
	var k := CoverKit.new()
	var H := 1.25
	if v == 0:
		# chain-link panel on concrete feet
		var zinc := Color(0.62, 0.64, 0.67)
		for sx in [-1.0, 1.0]:
			k.gbox(Vector3(sx * 0.72, 0.0, 0.0), Vector3(0.56, 0.08, 0.3), Color(0.62, 0.6, 0.57), 0.0, 0.3)
			k.gbox(Vector3(sx * 0.95, 0.08, 0.0), Vector3(0.07, H - 0.08, 0.07), zinc, 0.0, 0.3)
		k.gbox(Vector3(0, H - 0.06, 0.0), Vector3(1.9, 0.06, 0.06), zinc * 0.9, 0.0, 0.0)
		k.gbox(Vector3(0, 0.1, 0.0), Vector3(1.9, 0.05, 0.05), zinc * 0.9, 0.0, 0.0)
		var wire := Color(0.7, 0.72, 0.76)
		var dx := 0.5
		var step := 0.42 if detail else 0.9
		var xs := -0.95 - dx
		while xs < 0.95:
			for sg in [1.0, -1.0]:
				var t0 := 0.0
				var t1 := 1.0
				if sg > 0:
					t0 = maxf(0.0, (-0.95 - xs) / dx)
					t1 = minf(1.0, (0.95 - xs) / dx)
				else:
					t0 = maxf(0.0, (xs + dx - 0.95) / dx)
					t1 = minf(1.0, (xs + dx + 0.95) / dx)
				if t0 < t1:
					var xa := xs if sg > 0 else xs + dx
					var pa := Vector3(xa + sg * dx * t0, lerpf(0.14, H - 0.08, t0), 0.0)
					var pb := Vector3(xa + sg * dx * t1, lerpf(0.14, H - 0.08, t1), 0.0)
					k.ribbon(pa, pb, 0.03, Vector3.BACK, wire, 0.0)
			xs += step
	elif v == 1:
		# white picket fence on a low kerb
		var white := Color(0.92, 0.91, 0.87)
		k.gbox(Vector3(0, 0, 0), Vector3(2.0, 0.07, 0.3), Color(0.55, 0.53, 0.5), 0.0, 0.3)
		for sx in [-1.0, 1.0]:
			k.gbox(Vector3(sx * 0.95, 0.07, 0.0), Vector3(0.1, H - 0.2, 0.1), white * 0.92, 0.6, 0.25)
			k.gbox(Vector3(sx * 0.95, H - 0.13, 0.0), Vector3(0.14, 0.05, 0.14), white, 0.6, 0.0)
			k.gbox(Vector3(sx * 0.95, H - 0.08, 0.0), Vector3(0.09, 0.08, 0.09), white * 0.95, 0.6, 0.0)
		for y in [0.35, 0.75]:
			k.gbox(Vector3(0, y, -0.05), Vector3(1.9, 0.07, 0.05), white * 0.85, 0.6, 0.15)
		var n := 8 if detail else 5
		for i in n:
			var x := -0.82 + i * 1.64 / (n - 1.0)
			var top := 1.1 - 0.05 * float(i % 2) * 0.0
			if detail:
				k.prism_z([Vector2(x - 0.045, 0.1), Vector2(x + 0.045, 0.1), Vector2(x + 0.045, top - 0.07), Vector2(x, top), Vector2(x - 0.045, top - 0.07)], 0.0, 0.03, white, 0.6, 0.25, true)
			else:
				k.gbox(Vector3(x - 0.045, 0.1, 0.0), Vector3(0.09, top - 0.1, 0.03), white, 0.6, 0.25)
	else:
		# post-and-rail ranch fence
		var wood := Color(0.5, 0.36, 0.22)
		k.gbox(Vector3(0, 0, 0), Vector3(2.0, 0.06, 0.3), Color(0.5, 0.42, 0.3), 0.0, 0.3)
		for sx in [-1.0, 1.0]:
			k.gbox(Vector3(sx * 0.93, 0.06, 0.0), Vector3(0.14, H - 0.06, 0.14), wood * 0.8, 0.0, 0.3)
		if detail:
			k.gbox(Vector3(0, 0.06, 0.0), Vector3(0.1, H - 0.2, 0.1), wood * 0.85, 0.0, 0.3)
		for i in 3:
			var y := 0.28 + i * 0.38
			var j := _h(i + 11)
			k.gbox(Vector3(0, y, 0.09), Vector3(2.0, 0.12, 0.07), wood * (0.9 + 0.2 * j), 0.0, 0.2)
	return k.build()
