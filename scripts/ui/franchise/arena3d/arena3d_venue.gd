class_name Arena3DVenue
extends RefCounted
## Everything around the field so a three-quarter camera sees a finished venue: ad hoardings on the
## edge, ring of stands (with an optional crowd), floodlight towers and a distant skyline / treeline.
## Static geometry in sim metres (see Arena3D for the coordinate convention).

const OFF := 3.0          ## apron between the field edge and the first stand tier
const TIERS := 7
const TIER_D := 1.1
const TIER_H := 0.75
const SEAT_SPACING := 0.9
const HOARD_H := 1.1

const AD_COLS: Array[Color] = [Color(0.15, 0.2, 0.35), Color(0.55, 0.12, 0.12), Color(0.1, 0.35, 0.3),
	Color(0.7, 0.55, 0.12), Color(0.25, 0.25, 0.28), Color(0.3, 0.15, 0.4)]
const SEAT_COLS: Array[Color] = [Color(0.2, 0.3, 0.55), Color(0.55, 0.18, 0.18), Color(0.8, 0.8, 0.82),
	Color(0.25, 0.25, 0.3)]
const SHIRT_COLS: Array[Color] = [Color(0.8, 0.2, 0.2), Color(0.2, 0.35, 0.8), Color(0.9, 0.9, 0.9), Color(0.95, 0.75, 0.2),
	Color(0.25, 0.25, 0.28), Color(0.2, 0.6, 0.35), Color(0.9, 0.5, 0.2), Color(0.55, 0.3, 0.7)]
const SKIN_COLS: Array[Color] = [Color(0.93, 0.76, 0.62), Color(0.78, 0.58, 0.42), Color(0.55, 0.38, 0.27), Color(0.35, 0.24, 0.17)]


## Edge of the sim field plus the venue's outer reach on each axis.
static func outer_half() -> Vector2:
	return Vector2(ArenaMap.HALF.x + OFF + TIERS * TIER_D, ArenaMap.HALF.y + OFF + TIERS * TIER_D)


## Adds hoardings, stands, towers and skyline. `crowd` receives {"xf": Array[Transform3D], "shirt": Array[Color], "skin": Array[Color]}.
static func build(solid: Arena3DBatch, lamps: Arena3DBatch, crowd: Dictionary, surface: String) -> void:
	_hoardings(solid)
	_stands(solid, lamps, crowd)
	_towers(solid, lamps)
	_skyline(solid, surface)


static func _hoardings(b: Arena3DBatch) -> void:
	var hx := ArenaMap.HALF.x
	var hy := ArenaMap.HALF.y
	var t := 0.35
	var id := Transform3D()
	# Long sides (z = +-30) then ends (x = +-48), cut into 4 m ad panels.
	for sz in [-1.0, 1.0]:
		var n := int(hx * 2.0 / 4.0)
		for k in n:
			var x := -hx + (k + 0.5) * 4.0
			b.box(id, Vector3(x, 0, sz * (hy + t * 0.5)), Vector3(4.0, HOARD_H, t), AD_COLS[(k * 7 + int(sz) + 3) % AD_COLS.size()])
			b.box(id, Vector3(x, HOARD_H * 0.55, sz * (hy + t + 0.01)), Vector3(3.2, 0.35, 0.03), Color(0.92, 0.92, 0.9))
	for sx in [-1.0, 1.0]:
		var n := int(hy * 2.0 / 4.0)
		for k in n:
			var z := -hy + (k + 0.5) * 4.0 if n > 0 else 0.0
			b.box(id, Vector3(sx * (hx + t * 0.5), 0, z), Vector3(t, HOARD_H, 4.0), AD_COLS[(k * 5 + int(sx) + 4) % AD_COLS.size()])
			b.box(id, Vector3(sx * (hx + t + 0.01), HOARD_H * 0.55, z), Vector3(0.03, 0.35, 3.2), Color(0.92, 0.92, 0.9))
	# Top rail, one per side.
	var rail := Color(0.8, 0.8, 0.82)
	b.box(id, Vector3(0, HOARD_H, -hy - t * 0.5), Vector3(hx * 2.0 + t * 2.0, 0.06, t + 0.06), rail)
	b.box(id, Vector3(0, HOARD_H, hy + t * 0.5), Vector3(hx * 2.0 + t * 2.0, 0.06, t + 0.06), rail)
	b.box(id, Vector3(-hx - t * 0.5, HOARD_H, 0), Vector3(t + 0.06, 0.06, hy * 2.0), rail)
	b.box(id, Vector3(hx + t * 0.5, HOARD_H, 0), Vector3(t + 0.06, 0.06, hy * 2.0), rail)


## One stand side. `yaw` turns local +z to point away from the field; `edge` is the field half-size on
## that axis; `half_len` is the half length of the side along its tangent.
static func _stand_side(b: Arena3DBatch, lamps: Arena3DBatch, crowd: Dictionary, yaw: float, edge: float, half_len: float, seed_i: int) -> void:
	var base := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var len := half_len * 2.0
	var concrete := Color(0.5, 0.5, 0.53)
	for i in TIERS:
		var d := edge + OFF + (i + 0.5) * TIER_D
		var h := 0.9 + i * TIER_H
		b.box(base, Vector3(0, 0, d), Vector3(len, h, TIER_D), concrete)
		b.box(base, Vector3(0, h - 0.06, d - TIER_D * 0.5 + 0.03), Vector3(len, 0.06, 0.06), Color(0.3, 0.3, 0.34))
		# Seats in 4 m runs of one colour; crowd members sit on them.
		var runs := int(len / 4.0)
		var run_w := len / runs
		for k in runs:
			var sc := SEAT_COLS[(k * 3 + i * 5 + seed_i) % SEAT_COLS.size()]
			b.box(base, Vector3(-half_len + (k + 0.5) * run_w, h, d - 0.1), Vector3(run_w - 0.1, 0.08, 0.45), sc)
		if not crowd.is_empty():
			var seats := int(len / SEAT_SPACING)
			for s in seats:
				var hsh := absi((s * 73856093) ^ (i * 19349663) ^ (seed_i * 83492791))
				if hsh % 100 < 38:
					continue
				var x := -half_len + (s + 0.5) * len / seats
				var p := Vector3(x, h + 0.08, d - 0.1)
				var sc := 0.9 + 0.2 * float(hsh % 7) / 7.0
				crowd["xf"].append(base * Transform3D(Basis.from_scale(Vector3(1, sc, 1)), p))
				crowd["shirt"].append(SHIRT_COLS[(hsh / 100) % SHIRT_COLS.size()])
				crowd["skin"].append(SKIN_COLS[(hsh / 700) % SKIN_COLS.size()])
	# Back wall with a lit trim.
	var top := 0.9 + (TIERS - 1) * TIER_H
	var d_back := edge + OFF + TIERS * TIER_D + 0.3
	b.box(base, Vector3(0, 0, d_back), Vector3(len, top + 2.8, 0.6), Color(0.22, 0.23, 0.27))
	lamps.box(base, Vector3(0, top + 2.5, d_back - 0.32), Vector3(len, 0.12, 0.06), Color(1.0, 0.92, 0.75))


static func _stands(b: Arena3DBatch, lamps: Arena3DBatch, crowd: Dictionary) -> void:
	var ext := outer_half()
	# yaw maps local +z to the outward normal: +z -> 0, -z -> PI, +x -> PI/2, -x -> -PI/2.
	_stand_side(b, lamps, crowd, 0.0, ArenaMap.HALF.y, ext.x, 1)
	_stand_side(b, lamps, crowd, PI, ArenaMap.HALF.y, ext.x, 2)
	_stand_side(b, lamps, crowd, PI * 0.5, ArenaMap.HALF.x, ArenaMap.HALF.y + OFF, 3)
	_stand_side(b, lamps, crowd, -PI * 0.5, ArenaMap.HALF.x, ArenaMap.HALF.y + OFF, 4)


static func _towers(b: Arena3DBatch, lamps: Arena3DBatch) -> void:
	var ext := outer_half()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var pos := Vector3(sx * (ext.x + 4.0), 0, sz * (ext.y + 4.0))
			var yaw := atan2(-pos.x, -pos.z) + PI
			var base := Transform3D(Basis(Vector3.UP, yaw), pos)
			b.cyl(base, Vector3.ZERO, 0.45, 26.0, Color(0.4, 0.42, 0.45))
			b.box(base, Vector3(0, 25.5, 0), Vector3(5.2, 3.0, 0.5), Color(0.18, 0.18, 0.2))
			for r in 2:
				for c in 4:
					lamps.box(base, Vector3(-1.9 + c * 1.27, 25.8 + r * 1.2, -0.3), Vector3(0.9, 0.8, 0.12), Color(1.0, 0.97, 0.85))


static func _skyline(b: Arena3DBatch, surface: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var n := 56
	for k in n:
		var a := TAU * k / n + rng.randf_range(-0.03, 0.03)
		var rad := rng.randf_range(1.0, 1.25)
		var pos := Vector3(cos(a) * 165.0 * rad, 0, sin(a) * 130.0 * rad)
		var base := Transform3D(Basis(Vector3.UP, a + rng.randf_range(-0.3, 0.3)), pos)
		if surface == "turf":
			# Treeline: clumps of dark conifers and round trees.
			var tint := rng.randf()
			for j in 3:
				var o := Vector3(rng.randf_range(-10, 10), 0, rng.randf_range(-10, 10))
				var hgt := rng.randf_range(14.0, 24.0)
				var gcol := Color(0.1, 0.24, 0.13).lerp(Color(0.16, 0.32, 0.17), tint)
				b.cyl(base, o, 0.9, 4.0, Color(0.25, 0.18, 0.12))
				b.add("cone", base * Transform3D(Basis.from_scale(Vector3(9.0, hgt, 9.0)), o + Vector3(0, hgt * 0.5 + 3.0, 0)), gcol)
		elif surface == "sand":
			var w := rng.randf_range(10.0, 18.0)
			var h := rng.randf_range(8.0, 22.0)
			var pastel := [Color(0.85, 0.72, 0.6), Color(0.9, 0.82, 0.7), Color(0.65, 0.78, 0.8), Color(0.88, 0.62, 0.55)]
			b.box(base, Vector3.ZERO, Vector3(w, h, rng.randf_range(8.0, 14.0)), pastel[k % pastel.size()])
			b.box(base, Vector3(0, h, 0), Vector3(w + 0.8, 0.5, 9.0), Color(0.9, 0.9, 0.88))
			if k % 3 == 0:
				b.cyl(base, Vector3(14, 0, 4), 0.5, 16.0, Color(0.4, 0.3, 0.2))
				b.sphere(base, Vector3(14, 16.4, 4), Vector3(5, 1.6, 5), Color(0.2, 0.42, 0.22))
		else:
			var w := rng.randf_range(10.0, 22.0)
			var h := rng.randf_range(14.0, 48.0)
			var g := rng.randf_range(0.28, 0.42)
			var tone := Color(g * 0.9, g * 1.0, g * 1.15)
			b.box(base, Vector3.ZERO, Vector3(w, h, rng.randf_range(10.0, 18.0)), tone)
			b.box(base, Vector3(0, h, 0), Vector3(w * 0.6, rng.randf_range(1.0, 4.0), 6.0), _dim(tone))
			# Window banding.
			var rows := int(h / 4.0)
			for r in rows:
				b.box(base, Vector3(0, 2.0 + r * 4.0, 0), Vector3(w + 0.1, 1.2, 8.0 + 0.1), Color(g * 0.55, g * 0.65, g * 0.8))


static func _dim(c: Color) -> Color:
	return Color(c.r * 0.8, c.g * 0.8, c.b * 0.82)
