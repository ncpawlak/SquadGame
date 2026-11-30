class_name VehiclesCars
extends RefCounted
## Cars for the vehicles group: 0 sedan, 1 hatchback with roof rack and stripe, 2 pickup with a bed and a crate.
## Fits the sim footprint 4.6 x 2.0 and the 1.34 m cover height exactly (the roof is the top).

const L := 4.6
const HW := 1.0
const TOP := 1.34
const VARIANTS := 3


## stations: [x, width scale, y bottom, y shoulder, y top]
static func _body(k: VehiclesKit, st: Array, detail: bool) -> void:
	var rings: Array = []
	for s in st:
		var x: float = s[0]
		var hw: float = HW * s[1]
		var yb: float = s[2]
		var ys: float = s[3]
		var yt: float = s[4]
		rings.append([Vector3(x, yb, hw * 0.9), Vector3(x, ys, hw), Vector3(x, yt, hw * 0.9),
			Vector3(x, yt, -hw * 0.9), Vector3(x, ys, -hw), Vector3(x, yb, -hw * 0.9)])
	var dark := [VehiclesKit.TRIM, 0.0]
	var paint := [VehiclesKit.PAINT, 1.0]
	k.loft(rings, [dark, paint, paint, paint, dark, null], 0.2, 0.5, 0.7, 3, paint)


static func _cabin(k: VehiclesKit, prof: Array, detail: bool, windows: Array) -> void:
	var hw0 := 0.88
	var hw1 := 0.74
	var glass := [VehiclesKit.GLASS, 0.0]
	k.prism(prof, hw0, hw1, VehiclesKit.PAINT, 1.0, 0.92, {1: glass, 3: glass}, [0], 0.4)
	for w in windows:
		k.side_quad(w, hw0, hw1, (prof[0] as Vector2).y, TOP if (prof[2] as Vector2).y >= TOP - 0.1 else (prof[2] as Vector2).y, VehiclesKit.GLASS, 0.0, 0.012)


static func _lamp(k: VehiclesKit, x: float, y: float, z: float, h: float, w: float, col: Color) -> void:
	k.box(Vector3(x, y, z), Vector3(0.07, h, w), col, 0.0, 1.0)


static func _ends(k: VehiclesKit, detail: bool, front_y := 0.46) -> void:
	# bumpers (dark, they define the exact length), lamps, grille
	k.box(Vector3(2.2, 0.2, 0), Vector3(0.2, 0.26, 1.86), VehiclesKit.TRIM, 0.0, 0.8)
	k.box(Vector3(-2.2, 0.2, 0), Vector3(0.2, 0.26, 1.86), VehiclesKit.TRIM, 0.0, 0.8)
	k.box(Vector3(0, 0.1, 0), Vector3(3.9, 0.14, 1.5), VehiclesKit.DARK, 0.0, 1.0)
	if detail:
		for sz in [-1.0, 1.0]:
			_lamp(k, 2.265, 0.47, sz * 0.68, 0.14, 0.32, VehiclesKit.LAMP_FRONT)
			_lamp(k, -2.265, 0.47, sz * 0.68, 0.14, 0.32, VehiclesKit.LAMP_REAR)
		k.end_quad(2.245, 0, 0.5, 0.74, 0.1, 1.0, VehiclesKit.DARK)
		k.end_quad(-2.245, 0, 0.62, 0.42, 0.12, -1.0, Color(0.85, 0.85, 0.8))   # number plate


static func _wheels(k: VehiclesKit, xs: Array, detail: bool, side_z := HW) -> void:
	var segs := 10 if detail else 6
	for x in xs:
		for sz in [-1.0, 1.0]:
			k.wheel(x, sz * (HW - 0.13), 0.34, 0.26, segs, detail, true)
			if detail:
				k.arch(x, sz * side_z, 0.4)


static func _mirrors(k: VehiclesKit, x: float, y: float, detail: bool) -> void:
	if not detail:
		return
	for sz in [-1.0, 1.0]:
		k.box(Vector3(x, y, sz * 0.915), Vector3(0.15, 0.11, 0.17), VehiclesKit.PAINT, 1.0, 1.0)


static func _doors(k: VehiclesKit, xs: Array, detail: bool) -> void:
	if not detail:
		return
	for x in xs:
		for sz in [-1.0, 1.0]:
			k.flat([Vector3(x, 0.47, sz * 1.0), Vector3(x + 0.025, 0.47, sz * 1.0), Vector3(x + 0.025, 0.8, sz * 0.93), Vector3(x, 0.8, sz * 0.93)],
				VehiclesKit.TRIM, 0.0, Vector3(x, 0.6, 0))


static func build(v: int, detail: bool) -> ArrayMesh:
	var k := VehiclesKit.new()
	match v:
		1: _hatch(k, detail)
		2: _pickup(k, detail)
		_: _sedan(k, detail)
	return k.build()


static func _sedan(k: VehiclesKit, detail: bool) -> void:
	_body(k, [[-2.24, 0.88, 0.26, 0.46, 0.68], [-2.0, 0.98, 0.22, 0.46, 0.84], [-1.1, 1.0, 0.2, 0.46, 0.84],
		[1.0, 1.0, 0.2, 0.46, 0.84], [1.85, 0.98, 0.22, 0.46, 0.78], [2.24, 0.9, 0.27, 0.46, 0.62]], detail)
	_cabin(k, [Vector2(-1.3, 0.8), Vector2(1.15, 0.8), Vector2(0.5, TOP), Vector2(-0.85, TOP)], detail,
		[[Vector2(0.08, 0.93), Vector2(0.93, 0.93), Vector2(0.6, 1.27), Vector2(0.08, 1.27)],
		[Vector2(-1.12, 0.93), Vector2(-0.08, 0.93), Vector2(-0.08, 1.27), Vector2(-0.86, 1.27)]] if detail else
		[[Vector2(-1.1, 0.93), Vector2(0.93, 0.93), Vector2(0.6, 1.27), Vector2(-0.86, 1.27)]])
	_ends(k, detail)
	_wheels(k, [-1.4, 1.4], detail)
	_mirrors(k, 0.62, 0.9, detail)
	_doors(k, [-0.1, 1.0], detail)
	if detail:
		k.box(Vector3(-1.62, 0.84, 0), Vector3(0.5, 0.045, 1.2), VehiclesKit.PAINT * 0.82, 1.0, 1.0)   # boot lip


static func _hatch(k: VehiclesKit, detail: bool) -> void:
	_body(k, [[-2.24, 0.92, 0.26, 0.46, 0.84], [-2.0, 0.98, 0.22, 0.46, 0.84], [-1.1, 1.0, 0.2, 0.46, 0.84],
		[1.0, 1.0, 0.2, 0.46, 0.84], [1.85, 0.98, 0.22, 0.46, 0.78], [2.24, 0.9, 0.27, 0.46, 0.62]], detail)
	var roof := 1.27
	var prof := [Vector2(-2.05, 0.8), Vector2(1.1, 0.8), Vector2(0.45, roof), Vector2(-1.5, roof)]
	var hw0 := 0.88
	var hw1 := 0.76
	var glass := [VehiclesKit.GLASS, 0.0]
	k.prism(prof, hw0, hw1, VehiclesKit.PAINT, 1.0, 0.92, {1: glass, 3: glass}, [0], 0.4)
	var wins: Array = [[Vector2(-1.5, 0.93), Vector2(0.9, 0.93), Vector2(0.56, 1.2), Vector2(-1.3, 1.2)]]
	if detail:
		wins = [[Vector2(0.1, 0.93), Vector2(0.9, 0.93), Vector2(0.56, 1.2), Vector2(0.1, 1.2)],
			[Vector2(-1.45, 0.93), Vector2(-0.08, 0.93), Vector2(-0.08, 1.2), Vector2(-1.2, 1.2)]]
	for w in wins:
		k.side_quad(w, hw0, hw1, 0.8, roof, VehiclesKit.GLASS, 0.0, 0.012)
	_ends(k, detail)
	_wheels(k, [-1.4, 1.4], detail)
	_mirrors(k, 0.55, 0.9, detail)
	var stripe := Color(0.12, 0.12, 0.14)
	k.top_quad(roof + 0.004, -0.5, 0, 1.9, 0.34, stripe)
	k.top_quad(0.845, -1.62, 0, 0.9, 0.34, stripe)
	# hood stripe follows the slope 0.84 -> 0.78
	k.flat([Vector3(1.1, 0.842, -0.17), Vector3(1.1, 0.842, 0.17), Vector3(1.85, 0.784, 0.17), Vector3(1.85, 0.784, -0.17)],
		stripe, 0.0, Vector3(1.4, 0.0, 0))
	_doors(k, [0.0, 1.0], detail)
	# roof rack: two rails and crossbars, ending exactly at the height limit
	for sz in [-1.0, 1.0]:
		k.box(Vector3(-0.5, roof, sz * 0.55), Vector3(1.7, TOP - roof, 0.06), VehiclesKit.TRIM, 0.0, 1.0)
	if detail:
		for x in [-1.15, 0.15]:
			k.box(Vector3(x, roof, 0), Vector3(0.07, TOP - roof, 1.16), VehiclesKit.TRIM, 0.0, 1.0)
		k.box(Vector3(-2.18, 0.82, 0), Vector3(0.1, 0.03, 1.1), VehiclesKit.TRIM, 0.0, 1.0)   # tailgate spoiler lip


static func _pickup(k: VehiclesKit, detail: bool) -> void:
	_body(k, [[-2.28, 0.98, 0.24, 0.44, 0.6], [-0.72, 1.0, 0.2, 0.44, 0.6], [-0.6, 1.0, 0.2, 0.46, 0.84],
		[1.0, 1.0, 0.2, 0.46, 0.84], [1.85, 0.98, 0.22, 0.46, 0.78], [2.24, 0.9, 0.27, 0.46, 0.62]], detail)
	var prof := [Vector2(-0.62, 0.8), Vector2(1.2, 0.8), Vector2(0.62, TOP), Vector2(-0.5, TOP)]
	_cabin(k, prof, detail, [[Vector2(-0.35, 0.93), Vector2(0.97, 0.93), Vector2(0.58, 1.27), Vector2(-0.3, 1.27)]])
	_ends(k, detail)
	_wheels(k, [-1.45, 1.4], detail)
	_mirrors(k, 0.66, 0.9, detail)
	_doors(k, [0.5, 1.05], detail)
	# bed: side walls, front wall, tailgate, dark floor
	for sz in [-1.0, 1.0]:
		k.box(Vector3(-1.5, 0.58, sz * 0.93), Vector3(1.55, 0.42, 0.13), VehiclesKit.PAINT, 1.0)
	k.box(Vector3(-0.78, 0.58, 0), Vector3(0.12, 0.42, 1.99), VehiclesKit.PAINT, 1.0)
	k.box(Vector3(-2.2, 0.58, 0), Vector3(0.12, 0.42, 1.99), VehiclesKit.PAINT * 0.9, 1.0)
	k.top_quad(0.606, -1.5, 0, 1.4, 1.72, Color(0.14, 0.14, 0.15))
	if detail:
		for sz in [-1.0, 1.0]:
			k.box(Vector3(-1.45, 0.6, sz * 0.73), Vector3(0.8, 0.18, 0.28), VehiclesKit.PAINT * 0.85, 1.0)   # wheel humps
		k.box(Vector3(-1.5, 0.606, 0.0), Vector3(0.62, 0.42, 0.7), Color(0.5, 0.38, 0.22), 0.0, 0.8)           # crate
		k.box(Vector3(-1.5, 1.026, 0.0), Vector3(0.66, 0.05, 0.74), Color(0.42, 0.32, 0.18), 0.0, 1.0)
		k.box(Vector3(-0.68, 1.0, 0), Vector3(0.07, 0.34, 1.1), VehiclesKit.TRIM, 0.0, 1.0)                    # headache rack
