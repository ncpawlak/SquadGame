class_name VehiclesBuses
extends RefCounted
## Buses for the vehicles group: 0 city bus (flat front, window band, door, roof air-conditioning pods),
## 1 school bus (hood nose, rounded roof, black rub rails, stop sign). Footprint 7.5 x 2.6, tallest point 2.1 m.

const HW := 1.3
const TOP := 2.1
const VARIANTS := 2
const BAND := Color(0.14, 0.14, 0.16)


static func build(v: int, detail: bool) -> ArrayMesh:
	var k := VehiclesKit.new()
	if v == 1:
		_school(k, detail)
	else:
		_city(k, detail)
	return k.build()


static func _wheels(k: VehiclesKit, xs: Array, detail: bool) -> void:
	for x in xs:
		for sz in [-1.0, 1.0]:
			k.wheel(x, sz * (HW - 0.19), 0.5, 0.38, 8 if detail else 6, detail)
			if detail:
				k.arch(x, sz * (HW - 0.06), 0.58)


static func _lamp(k: VehiclesKit, x: float, y: float, z: float, h: float, w: float, col: Color, d := 0.07) -> void:
	k.box(Vector3(x, y, z), Vector3(d, h, w), col, 0.0, 1.0)


# --- 0 city bus -------------------------------------------------------------------------

static func _city(k: VehiclesKit, detail: bool) -> void:
	k.box(Vector3(0, 0.3, 0), Vector3(7.2, 0.3, 1.8), VehiclesKit.DARK, 0.0, 1.0)   # underbody
	var prof := [Vector2(-3.75, 0.5), Vector2(3.7, 0.5), Vector2(3.75, 0.62), Vector2(3.75, 1.9), Vector2(3.65, 2.0),
		Vector2(-3.65, 2.0), Vector2(-3.75, 1.9), Vector2(-3.75, 0.62)]
	k.prism(prof, HW, 1.2, VehiclesKit.PAINT, 1.0, 0.7, {}, [0], 0.9)
	var wy0 := 1.0
	var wy1 := 1.72
	# window band: one long glass strip at LOW, separate panes with pillars at HIGH
	if detail:
		for i in 7:
			var x0 := -3.5 + i * 1.0
			if i == 5:
				continue   # the door
			k.side_quad([Vector2(x0 + 0.04, wy0), Vector2(x0 + 0.92, wy0), Vector2(x0 + 0.92, wy1), Vector2(x0 + 0.04, wy1)], HW, 1.2, 0.5, 2.0, VehiclesKit.GLASS, 0.0, 0.012)
		# doors on the +z side only: a darker double leaf with a step
		k.side_quad([Vector2(1.55, 0.62), Vector2(2.45, 0.62), Vector2(2.45, 1.85), Vector2(1.55, 1.85)], HW, 1.2, 0.5, 2.0, VehiclesKit.GLASS * 1.15, 0.0, 0.014, false)
		k.side_quad([Vector2(2.0, 0.66), Vector2(2.03, 0.66), Vector2(2.03, 1.85), Vector2(2.0, 1.85)], HW, 1.2, 0.5, 2.0, VehiclesKit.PAINT * 0.7, 1.0, 0.02, false)
	else:
		k.side_quad([Vector2(-3.5, wy0), Vector2(1.5, wy0), Vector2(1.5, wy1), Vector2(-3.5, wy1)], HW, 1.2, 0.5, 2.0, VehiclesKit.GLASS, 0.0, 0.012)
		k.side_quad([Vector2(2.2, wy0), Vector2(3.5, wy0), Vector2(3.5, wy1), Vector2(2.2, wy1)], HW, 1.2, 0.5, 2.0, VehiclesKit.GLASS, 0.0, 0.012)
	k.side_quad([Vector2(-3.7, 0.72), Vector2(3.7, 0.72), Vector2(3.7, 0.9), Vector2(-3.7, 0.9)], HW, 1.2, 0.5, 2.0, VehiclesKit.WHITE, 0.0, 0.012)
	# windscreen, rear window, destination boards
	k.end_quad(3.75, 0, 1.38, 2.3, 0.78, 1.0, VehiclesKit.GLASS)
	k.end_quad(-3.75, 0, 1.4, 2.0, 0.6, -1.0, VehiclesKit.GLASS)
	k.end_quad(3.75, 0, 1.84, 1.5, 0.15, 1.0, VehiclesKit.AMBER if detail else BAND)
	# bumpers
	k.box(Vector3(3.66, 0.28, 0), Vector3(0.18, 0.3, 2.5), VehiclesKit.TRIM, 0.0, 0.8)
	k.box(Vector3(-3.66, 0.28, 0), Vector3(0.18, 0.3, 2.5), VehiclesKit.TRIM, 0.0, 0.8)
	# roof pods up to the height limit
	k.box(Vector3(-1.5, 2.0, 0), Vector3(2.0, TOP - 2.0, 1.5), Color(0.62, 0.64, 0.67), 0.0, 1.0)
	if detail:
		k.box(Vector3(1.1, 2.0, 0), Vector3(1.3, 0.07, 1.4), Color(0.56, 0.58, 0.62), 0.0, 1.0)
		for z in [-0.4, 0.4]:
			k.box(Vector3(-1.5, TOP - 0.03, z), Vector3(1.6, 0.03, 0.12), VehiclesKit.TRIM, 0.0, 1.0)
		for sz in [-1.0, 1.0]:
			_lamp(k, 3.74, 0.78, sz * 1.0, 0.22, 0.4, VehiclesKit.LAMP_FRONT, 0.06)
			_lamp(k, -3.74, 0.78, sz * 1.05, 0.5, 0.22, VehiclesKit.LAMP_REAR, 0.06)
			k.box(Vector3(3.55, 1.25, sz * 1.25), Vector3(0.1, 0.5, 0.1), VehiclesKit.TRIM, 0.0, 1.0)   # mirror arms
	_wheels(k, [2.55, -2.35], detail)


# --- 1 school bus ----------------------------------------------------------------------

static func _school(k: VehiclesKit, detail: bool) -> void:
	var hw := 1.26
	k.box(Vector3(-0.3, 0.3, 0), Vector3(6.6, 0.3, 1.8), VehiclesKit.DARK, 0.0, 1.0)
	var paint := [VehiclesKit.PAINT, 1.0]
	var rings: Array = []
	for x in [-3.75, 2.75]:
		rings.append([Vector3(x, 0.55, hw), Vector3(x, 1.75, hw), Vector3(x, 1.97, 1.1), Vector3(x, TOP, 0.6),
			Vector3(x, TOP, -0.6), Vector3(x, 1.97, -1.1), Vector3(x, 1.75, -hw), Vector3(x, 0.55, -hw)])
	k.loft(rings, [paint, paint, paint, paint, paint, paint, paint, null], 0.55, 0.9, 0.72, 3, paint)
	# hood
	var hood := [Vector2(2.75, 0.6), Vector2(3.75, 0.6), Vector2(3.75, 1.2), Vector2(3.5, 1.42), Vector2(2.75, 1.45)]
	k.prism(hood, 1.05, 1.0, VehiclesKit.PAINT, 1.0, 0.75, {}, [0, 4], 0.6)
	# windows, rub rails (black), door
	var nwin := 8 if detail else 1
	if detail:
		for i in nwin:
			var x0 := -3.4 + i * 0.72
			k.side_quad([Vector2(x0, 1.3), Vector2(x0 + 0.6, 1.3), Vector2(x0 + 0.6, 1.72), Vector2(x0, 1.72)], hw, hw, 0.0, 1.0, VehiclesKit.GLASS, 0.0, 0.012)
	else:
		k.side_quad([Vector2(-3.4, 1.3), Vector2(2.0, 1.3), Vector2(2.0, 1.72), Vector2(-3.4, 1.72)], hw, hw, 0.0, 1.0, VehiclesKit.GLASS, 0.0, 0.012)
	for y in [0.62, 0.98, 1.22, 1.78]:
		k.side_quad([Vector2(-3.74, y), Vector2(2.74, y), Vector2(2.74, y + 0.09), Vector2(-3.74, y + 0.09)], hw, hw, 0.0, 1.0, BAND, 0.0, 0.014 if y < 1.7 else 0.01)
	k.side_quad([Vector2(2.05, 0.66), Vector2(2.7, 0.66), Vector2(2.7, 1.74), Vector2(2.05, 1.74)], hw, hw, 0.0, 1.0, VehiclesKit.GLASS * 1.15, 0.0, 0.018, false)
	# windscreen above the hood, rear window and emergency door
	k.end_quad(2.75, 0, 1.72, 2.1, 0.5, 1.0, VehiclesKit.GLASS)
	k.end_quad(-3.75, 0, 1.35, 1.9, 0.5, -1.0, VehiclesKit.GLASS)
	k.end_quad(-3.75, 0, 0.95, 1.9, 0.09, -1.0, BAND, 0.0, 0.014)
	k.end_quad(3.75, 0, 0.88, 1.2, 0.34, 1.0, VehiclesKit.DARK)
	# bumpers
	k.box(Vector3(3.68, 0.3, 0), Vector3(0.14, 0.3, 2.4), BAND, 0.0, 0.8)
	k.box(Vector3(-3.68, 0.3, 0), Vector3(0.14, 0.3, 2.4), BAND, 0.0, 0.8)
	if detail:
		k.box(Vector3(2.55, 1.82, 0), Vector3(0.1, 0.18, 1.9), BAND, 0.0, 1.0)
		for sz in [-1.0, 1.0]:
			_lamp(k, 2.68, 1.98, sz * 0.9, 0.1, 0.3, VehiclesKit.AMBER, 0.1)
			_lamp(k, 2.68, 1.98, sz * 0.5, 0.1, 0.3, VehiclesKit.LAMP_REAR, 0.1)
			_lamp(k, -3.7, 1.98, sz * 0.9, 0.1, 0.3, VehiclesKit.AMBER, 0.1)
			_lamp(k, 3.74, 0.72, sz * 0.8, 0.2, 0.3, VehiclesKit.LAMP_FRONT, 0.06)
			_lamp(k, -3.74, 0.7, sz * 1.0, 0.3, 0.16, VehiclesKit.LAMP_REAR, 0.06)
			k.box(Vector3(3.2, 1.0, sz * 1.1), Vector3(0.1, 0.55, 0.1), VehiclesKit.TRIM, 0.0, 1.0)
		# stop arm on the driver side (-z), a red octagon at the width limit
		k.cylinder(Vector3(1.3, 1.0, -hw - 0.02), 0.27, 0.04, 8, VehiclesKit.LAMP_REAR, 0.0, 2)
	_wheels(k, [3.0, -2.3], detail)
