class_name VehiclesTrucks
extends RefCounted
## Trucks for the vehicles group: 0 box truck (cab-over with a ribbed cargo box), 1 panel step van, 2 flatbed with
## stake sides and barrels. Footprint 7.5 x 2.6, tallest point 2.1 m (the sim's cover height) in both detail levels.

const HW := 1.3
const TOP := 2.1
const VARIANTS := 3
const CARGO := Color(0.5, 0.4, 0.27)


static func build(v: int, detail: bool) -> ArrayMesh:
	var k := VehiclesKit.new()
	match v:
		1: _panel(k, detail)
		2: _flatbed(k, detail)
		_: _box(k, detail)
	return k.build()


static func _lamp(k: VehiclesKit, x: float, y: float, z: float, h: float, w: float, col: Color, d := 0.07) -> void:
	k.box(Vector3(x, y, z), Vector3(d, h, w), col, 0.0, 1.0)


static func _chassis(k: VehiclesKit) -> void:
	k.box(Vector3(-0.1, 0.36, 0), Vector3(7.3, 0.24, 1.5), VehiclesKit.DARK, 0.0, 1.0)


static func _wheels(k: VehiclesKit, front_x: float, rear_x: Array, detail: bool, duals := true) -> void:
	var segs := 8 if detail else 6
	for sz in [-1.0, 1.0]:
		k.wheel(front_x, sz * (HW - 0.18), 0.45, 0.36, segs, detail)
		if detail:
			k.arch(front_x, sz * (HW - 0.04), 0.52)
		for rx in rear_x:
			k.wheel(rx, sz * (HW - 0.18), 0.45, 0.36, segs, detail)
			if detail:
				k.arch(rx, sz * (HW - 0.04), 0.52)
			if detail and duals:
				k.wheel(rx, sz * 0.74, 0.45, 0.34, 6, false)


static func _bumpers(k: VehiclesKit, detail: bool, front_x := 3.68, rear_x := -3.68) -> void:
	k.box(Vector3(front_x, 0.3, 0), Vector3(0.14, 0.28, 2.3), VehiclesKit.TRIM, 0.0, 0.8)
	k.box(Vector3(rear_x, 0.3, 0), Vector3(0.14, 0.28, 2.3), VehiclesKit.TRIM, 0.0, 0.8)
	if detail:
		for sz in [-1.0, 1.0]:
			_lamp(k, front_x + 0.03, 0.72, sz * 0.9, 0.2, 0.36, VehiclesKit.LAMP_FRONT)
			_lamp(k, rear_x - 0.03, 0.7, sz * 1.0, 0.34, 0.16, VehiclesKit.LAMP_REAR)
		k.end_quad(front_x + 0.045, 0, 0.9, 1.0, 0.34, 1.0, VehiclesKit.DARK)


static func _mirrors(k: VehiclesKit, x: float, detail: bool) -> void:
	if not detail:
		return
	for sz in [-1.0, 1.0]:
		k.box(Vector3(x, 1.08, sz * 1.25), Vector3(0.13, 0.55, 0.1), VehiclesKit.TRIM, 0.0, 1.0)


# --- 0 box truck -------------------------------------------------------------------

static func _box(k: VehiclesKit, detail: bool) -> void:
	_chassis(k)
	var glass := [VehiclesKit.GLASS, 0.0]
	var cab := [Vector2(1.95, 0.62), Vector2(3.7, 0.62), Vector2(3.74, 1.2), Vector2(3.3, 1.95), Vector2(1.95, 1.95)]
	k.prism(cab, 1.2, 1.12, VehiclesKit.PAINT, 1.0, 0.8, {2: glass}, [0, 4], 0.7)
	k.side_quad([Vector2(2.35, 1.18), Vector2(3.5, 1.18), Vector2(3.27, 1.78), Vector2(2.35, 1.78)], 1.2, 1.12, 0.62, 1.95, VehiclesKit.GLASS)
	# cargo box
	k.box(Vector3(-0.95, 0.62, 0), Vector3(5.6, 1.42, 2.5), VehiclesKit.PAINT, 1.0, 0.7)
	k.box(Vector3(-0.95, 2.04, 0), Vector3(5.66, TOP - 2.04, 2.56), VehiclesKit.PAINT * 0.86, 1.0, 1.0)
	var stripe := Color(0.16, 0.16, 0.18)
	k.side_quad([Vector2(-3.7, 0.98), Vector2(1.8, 0.98), Vector2(1.8, 1.16), Vector2(-3.7, 1.16)], 1.25, 1.25, 0.0, 1.0, stripe)
	k.side_quad([Vector2(-2.7, 1.38), Vector2(-0.8, 1.38), Vector2(-0.8, 1.88), Vector2(-2.7, 1.88)], 1.25, 1.25, 0.0, 1.0, VehiclesKit.WHITE)
	if detail:
		for i in 7:
			var x := -3.4 + i * 0.8
			k.side_quad([Vector2(x, 0.74), Vector2(x + 0.04, 0.74), Vector2(x + 0.04, 1.95), Vector2(x, 1.95)], 1.25, 1.25, 0.0, 1.0, VehiclesKit.PAINT * 0.55, 1.0, 0.008)
		k.side_quad([Vector2(-2.55, 1.46), Vector2(-1.0, 1.46), Vector2(-1.0, 1.52), Vector2(-2.55, 1.52)], 1.25, 1.25, 0.0, 1.0, stripe, 0.0, 0.016)
		k.side_quad([Vector2(-2.55, 1.66), Vector2(-1.4, 1.66), Vector2(-1.4, 1.72), Vector2(-2.55, 1.72)], 1.25, 1.25, 0.0, 1.0, stripe, 0.0, 0.016)
		# rear doors and latch bars, roof ribs, exhaust, cab door seams
		k.end_quad(-3.75, 0, 1.3, 0.03, 1.3, -1.0, VehiclesKit.PAINT * 0.5, 1.0, 0.004)
		for z in [-0.5, 0.5, -0.9, 0.9]:
			k.end_quad(-3.75, z, 1.3, 0.05, 1.25, -1.0, VehiclesKit.STEEL, 0.0, 0.016)
		for x in [-3.2, -2.0, -0.8, 0.4, 1.4]:
			k.box(Vector3(x, 2.04, 0), Vector3(0.08, TOP - 2.04, 2.1), VehiclesKit.PAINT * 0.7, 1.0, 1.0)
		k.cylinder(Vector3(1.78, 1.2, 1.08), 0.06, 1.6, 6, VehiclesKit.STEEL)
		k.side_quad([Vector2(2.38, 0.66), Vector2(2.42, 0.66), Vector2(2.42, 1.9), Vector2(2.38, 1.9)], 1.2, 1.12, 0.62, 1.95, VehiclesKit.DARK, 0.0, 0.01)
		k.side_quad([Vector2(3.5, 0.66), Vector2(3.54, 0.66), Vector2(3.54, 1.15), Vector2(3.5, 1.15)], 1.2, 1.12, 0.62, 1.95, VehiclesKit.DARK, 0.0, 0.01)
	_bumpers(k, detail)
	_wheels(k, 2.75, [-2.7], detail)
	_mirrors(k, 3.4, detail)


# --- 1 panel step van ---------------------------------------------------------------

static func _panel(k: VehiclesKit, detail: bool) -> void:
	_chassis(k)
	var glass := [VehiclesKit.GLASS, 0.0]
	var prof := [Vector2(-3.75, 0.6), Vector2(3.5, 0.6), Vector2(3.75, 0.95), Vector2(3.45, 1.55), Vector2(2.85, TOP), Vector2(-3.75, TOP)]
	k.prism(prof, HW, 1.12, VehiclesKit.PAINT, 1.0, 0.72, {3: glass}, [0], 0.8)
	k.side_quad([Vector2(2.05, 1.35), Vector2(3.3, 1.35), Vector2(3.0, 1.88), Vector2(2.05, 1.88)], HW, 1.12, 0.6, TOP, VehiclesKit.GLASS)
	# long brand band and a logo block on the cargo side, cheap but readable from above
	var band := Color(0.16, 0.16, 0.18)
	var white := VehiclesKit.WHITE
	k.side_quad([Vector2(-3.7, 0.95), Vector2(1.7, 0.95), Vector2(1.7, 1.2), Vector2(-3.7, 1.2)], 1.28, 1.2, 0.6, TOP, white, 0.0, 0.012)
	k.side_quad([Vector2(-3.7, 1.2), Vector2(1.7, 1.2), Vector2(1.7, 1.26), Vector2(-3.7, 1.26)], 1.28, 1.2, 0.6, TOP, band, 0.0, 0.014)
	k.side_quad([Vector2(-2.4, 1.45), Vector2(-0.4, 1.45), Vector2(-0.4, 1.85), Vector2(-2.4, 1.85)], 1.2, 1.15, 0.6, TOP, band, 0.0, 0.012)
	k.side_quad([Vector2(-2.25, 1.52), Vector2(-1.5, 1.52), Vector2(-1.5, 1.78), Vector2(-2.25, 1.78)], 1.2, 1.15, 0.6, TOP, white, 0.0, 0.016)
	# roof vent slab: keeps the full height at LOW as well
	k.box(Vector3(-1.2, TOP - 0.05, 0), Vector3(1.6, 0.05, 1.3), VehiclesKit.PAINT * 0.8, 1.0, 1.0)
	if detail:
		k.side_quad([Vector2(0.2, 0.66), Vector2(0.25, 0.66), Vector2(0.25, 1.95), Vector2(0.2, 1.95)], 1.3, 1.12, 0.6, TOP, VehiclesKit.DARK, 0.0, 0.012)
		k.side_quad([Vector2(1.75, 0.66), Vector2(1.8, 0.66), Vector2(1.8, 1.95), Vector2(1.75, 1.95)], 1.3, 1.12, 0.6, TOP, VehiclesKit.DARK, 0.0, 0.012)
		k.end_quad(-3.75, 0, 1.25, 0.03, 1.2, -1.0, VehiclesKit.PAINT * 0.5, 1.0, 0.004)
		k.box(Vector3(-2.3, TOP - 0.08, 0.0), Vector3(0.08, 0.08, 1.9), VehiclesKit.TRIM, 0.0, 1.0)
		k.box(Vector3(-0.8, TOP - 0.08, 0.0), Vector3(0.08, 0.08, 1.9), VehiclesKit.TRIM, 0.0, 1.0)
		# lamp strip above the windshield
		for z in [-0.55, -0.18, 0.18, 0.55]:
			k.box(Vector3(3.0, 2.0, z), Vector3(0.1, 0.07, 0.22), VehiclesKit.AMBER, 0.0, 1.0)
	_bumpers(k, detail, 3.68, -3.68)
	_wheels(k, 2.65, [-2.55], detail, false)
	_mirrors(k, 3.35, detail)


# --- 2 flatbed --------------------------------------------------------------------------

static func _flatbed(k: VehiclesKit, detail: bool) -> void:
	_chassis(k)
	var glass := [VehiclesKit.GLASS, 0.0]
	var cab := [Vector2(0.7, 0.62), Vector2(2.3, 0.62), Vector2(2.3, 1.25), Vector2(1.95, TOP), Vector2(0.7, TOP)]
	k.prism(cab, 1.2, 1.12, VehiclesKit.PAINT, 1.0, 0.85, {2: glass}, [0, 4], 0.7)
	k.side_quad([Vector2(1.0, 1.28), Vector2(2.1, 1.28), Vector2(1.98, 1.95), Vector2(1.0, 1.95)], 1.2, 1.12, 0.62, TOP, VehiclesKit.GLASS)
	# bonnet
	var hood := [Vector2(2.3, 0.62), Vector2(3.75, 0.62), Vector2(3.75, 1.1), Vector2(3.5, 1.4), Vector2(2.3, 1.45)]
	k.prism(hood, 0.95, 0.9, VehiclesKit.PAINT, 1.0, 0.75, {}, [0, 4], 0.6)
	k.end_quad(3.75, 0, 0.9, 1.0, 0.36, 1.0, VehiclesKit.DARK)
	if detail:
		for sz in [-1.0, 1.0]:
			k.box(Vector3(3.0, 0.92, sz * 1.1), Vector3(1.05, 0.12, 0.42), VehiclesKit.PAINT, 1.0, 1.0)    # front mudguards
	# deck, stakes, cargo
	k.box(Vector3(-1.58, 0.86, 0), Vector3(4.34, 0.14, 2.52), CARGO, 0.0, 0.8)
	k.box(Vector3(-1.58, 0.84, 0), Vector3(4.4, 0.06, 2.4), VehiclesKit.DARK, 0.0, 1.0)
	for sz in [-1.0, 1.0]:
		k.box(Vector3(-1.58, 1.0 if detail else 1.1, sz * 1.24), Vector3(4.34, 0.1 if detail else 0.3, 0.06), VehiclesKit.PAINT * 0.9, 1.0, 1.0)
		if detail:
			k.box(Vector3(-1.58, 1.34, sz * 1.24), Vector3(4.34, 0.1, 0.06), VehiclesKit.PAINT * 0.9, 1.0, 1.0)
	k.box(Vector3(0.52, 1.0, 0), Vector3(0.08, 0.7, 2.5), VehiclesKit.PAINT * 0.9, 1.0, 1.0)             # headboard behind the cab
	k.box(Vector3(-3.72, 1.0, 0), Vector3(0.06, 0.44, 2.5), VehiclesKit.PAINT * 0.9, 1.0, 1.0)           # tailboard
	if detail:
		for x in [-3.6, -2.6, -1.6, -0.6, 0.3]:
			for sz in [-1.0, 1.0]:
				k.box(Vector3(x, 0.98, sz * 1.24), Vector3(0.09, 0.62, 0.09), VehiclesKit.DARK, 0.0, 1.0)
		var cols: Array[Color] = [Color(0.72, 0.3, 0.2), Color(0.25, 0.4, 0.6), Color(0.8, 0.55, 0.15), Color(0.3, 0.32, 0.34)]
		var i := 0
		for x in [-3.2, -2.25, -1.3]:
			for sz in [-0.55, 0.55]:
				k.cylinder(Vector3(x, 1.5, sz), 0.38, 1.0, 8, cols[i % 4], 0.0, 1, 0.94)
				i += 1
		k.box(Vector3(-0.1, 1.0, 0), Vector3(0.85, 0.7, 1.5), CARGO, 0.0, 0.8)                           # crate near the cab
		k.box(Vector3(-0.1, 1.7, 0), Vector3(0.9, 0.05, 1.54), CARGO * 0.8, 0.0, 1.0)
		k.cylinder(Vector3(0.62, 1.4, 1.0), 0.06, 1.4, 6, VehiclesKit.STEEL)                              # exhaust stack
		for sz in [-1.0, 1.0]:
			_lamp(k, 3.72, 0.7, sz * 0.62, 0.18, 0.3, VehiclesKit.LAMP_FRONT)
			_lamp(k, -3.72, 0.95, sz * 1.1, 0.22, 0.16, VehiclesKit.LAMP_REAR, 0.06)
	else:
		k.box(Vector3(-1.6, 1.0, 0), Vector3(2.4, 0.7, 1.7), CARGO, 0.0, 0.8)
	k.box(Vector3(3.68, 0.3, 0), Vector3(0.14, 0.28, 2.0), VehiclesKit.TRIM, 0.0, 0.8)
	k.box(Vector3(-3.68, 0.3, 0), Vector3(0.14, 0.28, 2.3), VehiclesKit.TRIM, 0.0, 0.8)
	_wheels(k, 3.0, [-1.9, -2.9] if detail else [-2.4], detail, false)
	_mirrors(k, 2.15, detail)
