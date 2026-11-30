class_name VehiclesBoats
extends RefCounted
## Boats for the vehicles group (dry-docked on a cradle so they read as props): 0 motorboat with T-top, windscreen,
## outboard and seats, 1 fishing boat with wheelhouse, radar, A-frame, rails and gear. Footprint 7.5 x 2.6, tallest
## point 2.0 m (the sim's cover height) in both detail levels. The hull is a ring loft: antifoul bottom, tinted side,
## white sheer stripe, gunwale, inner wall and a floor, so the cockpit well is open and snow lies on deck and roofs.

const HW := 1.3
const TOP := 2.0
const VARIANTS := 2
const ANTIFOUL := Color(0.16, 0.17, 0.2)
const DECK := Color(0.66, 0.62, 0.55)
const WOOD := Color(0.42, 0.3, 0.2)
const HULL_W := Color(0.88, 0.88, 0.86)

## stations: [x, half beam, y keel, y chine, y gunwale, y floor]
const MOTOR := [
	[-3.3, 0.98, 0.42, 0.55, 0.96, 0.62], [-2.4, 1.2, 0.36, 0.5, 0.96, 0.6], [-0.8, 1.3, 0.34, 0.5, 0.98, 0.6],
	[0.8, 1.27, 0.36, 0.55, 1.02, 0.8], [1.5, 1.1, 0.4, 0.65, 1.08, 1.0], [2.5, 0.78, 0.5, 0.8, 1.2, 1.14],
	[3.3, 0.4, 0.68, 0.98, 1.36, 1.32], [3.75, 0.04, 0.95, 1.12, 1.46, 1.43]]
const FISH := [
	[-3.7, 1.0, 0.4, 0.55, 1.12, 0.74], [-2.8, 1.25, 0.36, 0.5, 1.1, 0.72], [-1.0, 1.3, 0.34, 0.5, 1.1, 0.72],
	[0.8, 1.3, 0.34, 0.5, 1.14, 1.04], [2.3, 1.15, 0.4, 0.65, 1.26, 1.18], [3.3, 0.75, 0.55, 0.9, 1.48, 1.42],
	[3.75, 0.06, 0.8, 1.12, 1.64, 1.6]]


static func build(v: int, detail: bool) -> ArrayMesh:
	var k := VehiclesKit.new()
	if v == 1:
		_fishing(k, detail)
	else:
		_motor(k, detail)
	return k.build()


## Half beam of the hull at x (linear between stations).
static func _hw_at(st: Array, x: float) -> float:
	for i in st.size() - 1:
		var a: Array = st[i]
		var b: Array = st[i + 1]
		if x >= a[0] and x <= b[0]:
			return lerpf(a[1], b[1], (x - a[0]) / (b[0] - a[0]))
	return 0.0


static func _hull(k: VehiclesKit, st: Array, detail: bool, stripe: Color, stripe_mask: float) -> void:
	var use: Array = st
	if not detail:
		use = []
		for i in st.size():
			if i % 2 == 0 or i == st.size() - 1:
				use.append(st[i])
	var rings: Array = []
	for s in use:
		var x: float = s[0]
		var hw: float = s[1]
		var yk: float = s[2]
		var yc: float = s[3]
		var yg: float = s[4]
		var yf: float = s[5]
		var wall := clampf(hw * 0.12, 0.0, 0.13)
		var ym := lerpf(yc, yg, 0.7)
		var hm := hw * lerpf(0.78, 1.0, 0.7)
		rings.append([Vector3(x, yk, 0), Vector3(x, yc, hw * 0.78), Vector3(x, ym, hm), Vector3(x, yg, hw),
			Vector3(x, yg, hw - wall), Vector3(x, yf, hw - wall), Vector3(x, yf, -hw + wall), Vector3(x, yg, -hw + wall),
			Vector3(x, yg, -hw), Vector3(x, ym, -hm), Vector3(x, yc, -hw * 0.78)])
	var bottom := [ANTIFOUL, 0.0]
	var side := [VehiclesKit.PAINT, 1.0]
	var band := [stripe, stripe_mask]
	var gun := [VehiclesKit.WHITE, 0.0]
	var inner := [Color(0.74, 0.76, 0.78), 0.0]
	var floor := [DECK, 0.0]
	k.loft(rings, [bottom, side, band, gun, inner, floor, inner, gun, band, side, bottom], 0.34, 0.7, 0.66, 1, [VehiclesKit.PAINT, 1.0])


static func _cradle(k: VehiclesKit, _detail := true) -> void:
	# a keel block under the hull: it reads as the waterline shadow on water fields and as a stand on dry ones
	k.box(Vector3(0.0, 0.0, 0), Vector3(4.6, 0.42, 0.5), WOOD, 0.0, 0.7)


# --- 0 motorboat -------------------------------------------------------------------------

static func _motor(k: VehiclesKit, detail: bool) -> void:
	_cradle(k, detail)
	_hull(k, MOTOR, detail, VehiclesKit.WHITE, 0.0)
	# console, seats, windscreen
	k.box(Vector3(0.1, 0.6, 0.0), Vector3(0.75, 0.55, 0.9), VehiclesKit.PAINT, 1.0, 0.8)
	k.box(Vector3(-2.6, 0.58, 0.0), Vector3(0.55, 0.42, 1.8), Color(0.86, 0.82, 0.72), 0.0, 0.75)
	if detail:
		k.box(Vector3(-2.85, 0.98, 0.0), Vector3(0.1, 0.32, 1.8), Color(0.86, 0.82, 0.72), 0.0, 1.0)
	var glass := [VehiclesKit.GLASS, 0.0]
	var ws := [Vector2(0.8, 0.98), Vector2(0.93, 0.98), Vector2(0.62, 1.6), Vector2(0.49, 1.6)]
	k.prism(ws, 0.9, 0.84, VehiclesKit.WHITE, 0.0, 1.0, {1: glass, 3: glass}, [0])
	# T-top: roof on four poles, ends exactly at the height limit
	k.box(Vector3(-0.35, TOP - 0.07, 0), Vector3(2.3, 0.07, 2.0), VehiclesKit.WHITE, 0.0, 1.0)
	for x in ([-1.3, 0.6] if detail else [0.6]):
		for sz in [-1.0, 1.0]:
			if detail:
				k.cylinder(Vector3(x, 1.5, sz * 0.92), 0.045, 1.0, 5, VehiclesKit.STEEL)
			else:
				k.box(Vector3(x, 1.0, sz * 0.92), Vector3(0.09, 0.95, 0.09), VehiclesKit.STEEL, 0.0, 1.0)
	# outboard on the transom
	k.box(Vector3(-3.5, 0.62, 0.0), Vector3(0.4, 0.56, 0.42), VehiclesKit.TRIM, 0.0, 0.9)
	k.box(Vector3(-3.55, 1.18, 0.0), Vector3(0.3, 0.05, 0.38), VehiclesKit.LAMP_REAR, 0.0, 1.0)
	k.box(Vector3(-3.52, 0.3, 0.0), Vector3(0.2, 0.34, 0.2), VehiclesKit.TRIM, 0.0, 0.9)
	if detail:
		for sz in [-1.0, 1.0]:
			k.box(Vector3(-3.0, 0.62, sz * 1.14), Vector3(0.22, 0.12, 0.12), VehiclesKit.STEEL, 0.0, 1.0)   # cleats
			k.box(Vector3(2.6, 1.2, sz * 0.4), Vector3(0.1, 0.1, 0.1), VehiclesKit.STEEL, 0.0, 1.0)
		k.cylinder(Vector3(0.1, 1.3, 0.0), 0.13, 0.06, 8, VehiclesKit.TRIM, 0.0, 0)    # helm
		for x in [-2.2, -1.7]:
			k.box(Vector3(x, 0.6, 0.0), Vector3(0.4, 0.36, 0.8), Color(0.86, 0.82, 0.72), 0.0, 0.75)
		k.box(Vector3(-1.3, 0.6, 0.0), Vector3(0.3, 0.1, 1.6), DECK * 0.8, 0.0, 1.0)
		# bow rail stub and navigation lamps
		k.box(Vector3(3.0, 1.3, 0.0), Vector3(0.05, 0.3, 0.05), VehiclesKit.STEEL, 0.0, 1.0)
		k.box(Vector3(2.15, 1.18, 0.62), Vector3(0.14, 0.08, 0.1), Color(0.1, 0.7, 0.2), 0.0, 1.0)
		k.box(Vector3(2.15, 1.18, -0.62), Vector3(0.14, 0.08, 0.1), Color(0.85, 0.1, 0.1), 0.0, 1.0)


# --- 1 fishing boat -------------------------------------------------------------------------

static func _fishing(k: VehiclesKit, detail: bool) -> void:
	_cradle(k, detail)
	_hull(k, FISH, detail, Color(0.16, 0.17, 0.2), 0.0)
	# wheelhouse
	var wall := Color(0.9, 0.9, 0.87)
	var cab := [Vector2(0.45, 1.1), Vector2(2.2, 1.1), Vector2(2.2, 1.75), Vector2(0.45, 1.75)]
	k.prism(cab, 0.93, 0.93, wall, 0.0, 0.8, {}, [0])
	k.end_quad(2.2, 0, 1.5, 1.6, 0.42, 1.0, VehiclesKit.GLASS)
	k.side_quad([Vector2(0.7, 1.3), Vector2(1.5, 1.3), Vector2(1.5, 1.68), Vector2(0.7, 1.68)], 0.93, 0.93, 1.1, 1.75, VehiclesKit.GLASS)
	k.side_quad([Vector2(1.65, 1.3), Vector2(2.1, 1.3), Vector2(2.1, 1.68), Vector2(1.65, 1.68)], 0.93, 0.93, 1.1, 1.75, VehiclesKit.GLASS)
	k.box(Vector3(1.32, 1.75, 0), Vector3(2.0, 0.07, 2.0), VehiclesKit.PAINT, 1.0, 1.0)                # tinted roof
	k.cylinder(Vector3(1.0, 1.82 + 0.09, 0), 0.22, 0.18, 5 if not detail else 8, VehiclesKit.WHITE, 0.0)  # radar dome, top 2.0
	# A-frame over the stern: two legs and a cross beam (top at the height limit)
	for sz in [-1.0, 1.0]:
		k.cylinder(Vector3(-2.95, 1.55, sz * 0.9), 0.06, 0.9, 5, VehiclesKit.TRIM)
	k.box(Vector3(-2.95, TOP - 0.1, 0), Vector3(0.12, 0.1, 1.9), VehiclesKit.TRIM, 0.0, 1.0)
	if detail:
		# rails: posts and a top bar on the straight part of the sheer
		for x in [-2.5, -1.8, -1.1, -0.4]:
			for sz in [-1.0, 1.0]:
				k.box(Vector3(x, 1.1, sz * 1.2), Vector3(0.05, 0.5, 0.05), VehiclesKit.STEEL, 0.0, 1.0)
		for sz in [-1.0, 1.0]:
			k.box(Vector3(-1.45, 1.55, sz * 1.2), Vector3(2.4, 0.05, 0.05), VehiclesKit.STEEL, 0.0, 1.0)
			k.box(Vector3(-1.45, 1.33, sz * 1.2), Vector3(2.4, 0.04, 0.04), VehiclesKit.STEEL, 0.0, 1.0)
		# gear on deck: crates, a coiled rope, buoys
		k.box(Vector3(-0.1, 0.74, 0.6), Vector3(0.7, 0.4, 0.6), Color(0.52, 0.4, 0.26), 0.0, 0.8)
		k.box(Vector3(-0.1, 0.74, -0.6), Vector3(0.7, 0.4, 0.6), Color(0.42, 0.32, 0.2), 0.0, 0.8)
		k.cylinder(Vector3(-2.1, 0.84, 0.5), 0.3, 0.2, 8, Color(0.75, 0.68, 0.5))
		for z in [-0.9, -0.5, 0.9]:
			k.cylinder(Vector3(-3.1, 0.92, z), 0.18, 0.36, 7, Color(0.95, 0.5, 0.1), 0.0)
		k.box(Vector3(-3.45, 1.2, 0), Vector3(0.1, 0.12, 0.8), VehiclesKit.TRIM, 0.0, 1.0)
		k.box(Vector3(2.7, 1.4, 0.0), Vector3(0.45, 0.07, 0.5), DECK * 0.8, 0.0, 1.0)
		k.box(Vector3(2.15, 1.76, 0.0), Vector3(0.1, 0.08, 0.5), VehiclesKit.LAMP_FRONT, 0.0, 1.0)
	else:
		k.box(Vector3(-0.1, 0.74, 0.0), Vector3(0.7, 0.4, 1.6), Color(0.52, 0.4, 0.26), 0.0, 0.8)
