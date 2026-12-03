## Geometry of the procedural soldier: one ArrayMesh per rigid part, built once per detail level and shared by every
## soldier (colours come from the soldier's own material, see soldier_kit.gdshader). Units are metres before the
## actor's BODY_SCALE; every part is in its joint's local space (limbs hang along -Y, the rifle points along -Z).
## Detail 0 (HIGH, about 1100 triangles per soldier) and 1 (LOW, about 270). Style: chunky, faceted, flat shaded,
## ambient occlusion baked into vertex colours, neutral dark gear, kit colours only on jersey / vest / sleeves / helmet /
## trousers / boots.
class_name SoldierParts
extends RefCounted

const K := preload("res://scripts/ui/franchise/chars/soldier_mesh_kit.gd")

# Skeleton (body space; the body node sits at the hips).
const HIP_X := 0.115
const HIP_Y := -0.02
const THIGH := 0.44
const SHIN := 0.40
const ANKLE_H := 0.10          # ankle height above the sole
const SHOULDER := Vector3(0.31, 0.72, 0.0)
const UPPER := 0.35
const FORE := 0.35
const HAND := 0.08             # hand centre beyond the wrist
const HEAD := Vector3(0.0, 1.0, 0.0)
const NECK := Vector3(0.0, 0.86, 0.0)       # the head turns about this point

const WHITE := Color(1, 1, 1)
# Neutral gear is a mid grey so it stays apart from the off-black base layer of home soldiers (and from the off-white away one).
const GEAR := Color(0.36, 0.37, 0.4)
const GEAR_LT := Color(0.5, 0.51, 0.53)
const PACK := Color(0.4, 0.41, 0.35)
const STRAP := Color(0.22, 0.22, 0.24)
const SOLE := Color(0.06, 0.06, 0.07)
const SKIN := Color(0.85, 0.7, 0.58)
const SKIN_SH := Color(0.74, 0.58, 0.47)
const GUN := Color(0.24, 0.25, 0.28)
const GUN_LT := Color(0.36, 0.37, 0.4)
const GLASS := Color(0.08, 0.1, 0.12)

static var _cache := {}


## Mesh of `part` ("body", "head", "arm_up", "forearm", "thigh", "shin", "boot", "rifle", "mag") at detail `lod` (0 or 1);
## `side` is -1 / +1 for the parts that differ left and right (thigh, shin, boot).
static func mesh(part: String, lod: int, side := 1) -> ArrayMesh:
	var key := "%s_%d_%d" % [part, lod, side]
	if not _cache.has(key):
		var k := K.new()
		match part:
			"body": _body(k, lod, float(side))
			"head": _head(k, lod, float(side))
			"arm_up": _arm_up(k, lod, float(side))
			"forearm": _forearm(k, lod, float(side))
			"thigh": _thigh(k, lod, float(side))
			"shin": _shin(k, lod, float(side))
			"boot": _boot(k, lod, float(side))
			"rifle": _rifle(k, lod, float(side))
			"mag": _mag(k, lod, float(side))
		_cache[key] = k.build()
		_cache[key].set_meta("tris", k.triangle_count())
	return _cache[key]


static func triangles(m: Mesh) -> int:
	return int(m.get_meta("tris", 0))


## Straight strap / strut between two points with a rectangular section.
static func _strut(k: K, p0: Vector3, p1: Vector3, w: float, d: float, color: Color, id := K.ID_FIXED) -> void:
	var y := (p1 - p0).normalized()
	var x := y.cross(Vector3(0, 0, -1)).normalized()
	var z := x.cross(y)
	k.loft(K.Axis.Y, [[0.0, w * 0.5, d * 0.5, 0, 0], [p0.distance_to(p1), w * 0.5, d * 0.5, 0, 0]], 4, color, id, Vector2(1, 1), 3, Transform3D(Basis(x, y, z), p0))


# ------------------------------------------------------------------------------------------------ body

static func _body_ao(p: Vector3) -> float:
	var a := 1.0
	if p.y < 0.0:
		a *= 0.78                                  # crotch
	if p.y > 0.76 and p.y < 0.9:
		a *= 0.8                                   # under the chin / collar
	if p.z > 0.15 and p.y < 0.3:
		a *= 0.82                                  # base of the pack
	if absf(p.x) > 0.12 and p.y > 0.93 and p.y < 1.02:
		a *= 0.8                                   # under the helmet rim
	return a


static func _body(k: K, lod: int, _side: float) -> void:
	k.ao_fn = _body_ao
	if lod == 1:
		k.loft(K.Axis.Y, [[-0.12, 0.165, 0.12, 0, 0], [0.12, 0.18, 0.13, 0, 0]], 4, WHITE, K.ID_LEG, Vector2(0.75, 1), 2)
		k.loft(K.Axis.Y, [[0.1, 0.22, 0.15, 0, 0], [0.8, 0.28, 0.16, 0, 0]], 4, WHITE, K.ID_MAIN, Vector2(0.85, 1.0), 3)
		k.box(Vector3(0, 0.5, -0.19), Vector3(0.34, 0.3, 0.07), GEAR, K.ID_FIXED, Vector2(0.85, 1))
		k.box(Vector3(0, 0.45, 0.27), Vector3(0.34, 0.6, 0.2), PACK, K.ID_FIXED, Vector2(0.7, 1))
		return
	# pelvis and belt
	k.loft(K.Axis.Y, [[-0.13, 0.165, 0.12, 0, 0], [0.10, 0.18, 0.13, 0, 0]], 8, WHITE, K.ID_LEG, Vector2(0.7, 1), 2)
	k.loft(K.Axis.Y, [[0.07, 0.19, 0.14, 0, 0], [0.16, 0.19, 0.14, 0, 0]], 8, WHITE, K.ID_BASE, Vector2(0.9, 1), 0)
	# jersey and the plate-carrier vest over it
	k.loft(K.Axis.Y, [[0.10, 0.185, 0.135, 0, 0], [0.45, 0.215, 0.15, 0, 0], [0.80, 0.255, 0.155, 0, 0]], 8, WHITE, K.ID_MAIN, Vector2(0.85, 1.0), 2)
	k.loft(K.Axis.Y, [[0.16, 0.23, 0.17, 0, 0], [0.5, 0.262, 0.18, 0, 0], [0.78, 0.285, 0.175, 0, 0]], 8, WHITE, K.ID_VEST, Vector2(0.78, 1.0), 0)
	k.box(Vector3(0, 0.5, -0.19), Vector3(0.3, 0.3, 0.05), GEAR_LT, K.ID_FIXED, Vector2(0.8, 1))           # front plate
	for px in [-0.095, 0.0, 0.095]:
		k.box(Vector3(px, 0.29, -0.205), Vector3(0.075, 0.12, 0.05), GEAR, K.ID_FIXED, Vector2(0.75, 1))   # mag pouches
	# separate chest harness: rig box and the straps over the shoulders
	k.box(Vector3(0, 0.66, -0.2), Vector3(0.3, 0.1, 0.05), GEAR, K.ID_FIXED, Vector2(0.85, 1))
	for sx in [-1.0, 1.0]:
		_strut(k, Vector3(0.12 * sx, 0.78, -0.17), Vector3(0.06 * sx, 0.58, -0.225), 0.05, 0.025, STRAP)
		k.box(Vector3(0.22 * sx, 0.07, 0.0), Vector3(0.07, 0.12, 0.14), GEAR, K.ID_FIXED, Vector2(0.8, 1))   # hip pouch
	# backpack: main bag, bedroll, side pouches, radio whip
	k.loft(K.Axis.Y, [[0.12, 0.17, 0.1, 0, 0.29], [0.64, 0.18, 0.095, 0, 0.285]], 4, PACK, K.ID_FIXED, Vector2(0.65, 1))
	k.loft(K.Axis.X, [[-0.19, 0.06, 0.06, 0.35, 0.08], [0.19, 0.06, 0.06, 0.35, 0.08]], 6, GEAR_LT, K.ID_FIXED, Vector2(0.9, 0.9))
	for sx in [-1.0, 1.0]:
		k.box(Vector3(0.21 * sx, 0.4, 0.28), Vector3(0.07, 0.22, 0.14), GEAR, K.ID_FIXED, Vector2(0.7, 1))
	k.box(Vector3(0.14, 1.04, 0.32), Vector3(0.016, 0.45, 0.016), STRAP)
	# neck and head
	k.loft(K.Axis.Y, [[0.78, 0.075, 0.07, 0, 0], [0.9, 0.07, 0.065, 0, 0]], 6, SKIN_SH, K.ID_FIXED, Vector2(0.6, 1), 0)

## Head and helmet, authored in body space; the rig hangs it on a neck pivot at NECK, so the mesh is offset by -NECK.
static func _head(k: K, lod: int, _side: float) -> void:
	k.ao_fn = _body_ao
	if lod == 1:
		k.box(Vector3(0, 0.99, 0), Vector3(0.23, 0.24, 0.24), SKIN, K.ID_FIXED, Vector2(0.8, 1))
		k.loft(K.Axis.Y, [[1.02, 0.14, 0.15, 0, 0], [1.14, 0.13, 0.14, 0, 0], [1.22, 0.05, 0.06, 0, 0]], 6, WHITE, K.ID_TRIM, Vector2(0.9, 1), 3)
		k.box(Vector3(0, 1.04, -0.15), Vector3(0.25, 0.07, 0.04), GLASS, K.ID_VISOR)
		return
	k.loft(K.Axis.Y, [[0.87, 0.085, 0.09, 0, -0.01], [0.95, 0.115, 0.115, 0, 0], [1.07, 0.12, 0.12, 0, 0]], 8, SKIN, K.ID_FIXED, Vector2(0.7, 1), 1)
	k.loft(K.Axis.Y, [[0.9, 0.108, 0.113, 0, -0.005], [0.935, 0.116, 0.121, 0, 0]], 8, STRAP, K.ID_FIXED, Vector2(0.9, 1), 0)   # chin strap
	# helmet (trim) with brow, ear guards, neck guard and NVG mount
	k.loft(K.Axis.Y, [[1.0, 0.14, 0.15, 0, 0.005], [1.06, 0.145, 0.155, 0, 0], [1.14, 0.13, 0.14, 0, 0], [1.2, 0.08, 0.09, 0, 0], [1.225, 0.03, 0.04, 0, 0]], 8, WHITE, K.ID_TRIM, Vector2(0.82, 1.04), 2)
	k.box(Vector3(0, 1.03, -0.15), Vector3(0.26, 0.04, 0.05), WHITE, K.ID_TRIM, Vector2(0.7, 1))
	for sx in [-1.0, 1.0]:
		k.box(Vector3(0.14 * sx, 0.97, 0.01), Vector3(0.04, 0.1, 0.14), WHITE, K.ID_TRIM, Vector2(0.7, 0.9))
	k.box(Vector3(0, 0.97, 0.16), Vector3(0.22, 0.07, 0.04), WHITE, K.ID_TRIM, Vector2(0.7, 1))
	# goggles
	k.box(Vector3(0, 1.0, -0.14), Vector3(0.25, 0.07, 0.03), GLASS, K.ID_VISOR)
	k.box(Vector3(0, 1.0, -0.132), Vector3(0.27, 0.09, 0.02), STRAP)


# ------------------------------------------------------------------------------------------------ arms

static func _arm_up(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.loft(K.Axis.Y, [[0.06, 0.09, 0.09, 0, 0], [-0.35, 0.06, 0.06, 0, 0]], 4, WHITE, K.ID_BASE, Vector2(1, 0.8), 1)
		return
	k.loft(K.Axis.Y, [[0.04, 0.07, 0.07, 0, 0], [-0.35, 0.06, 0.06, 0, 0]], 6, WHITE, K.ID_BASE, Vector2(1, 0.78), 1)      # undersuit sleeve
	k.loft(K.Axis.Y, [[0.075, 0.05, 0.055, 0, 0], [0.04, 0.1, 0.1, 0, 0], [-0.05, 0.105, 0.105, 0, 0]], 6, WHITE, K.ID_MAIN, Vector2(1.0, 0.7), 1)   # shoulder pad
	k.loft(K.Axis.Y, [[-0.13, 0.081, 0.081, 0, 0], [-0.2, 0.078, 0.078, 0, 0]], 6, WHITE, K.ID_TRIM, Vector2(0.95, 0.9), 0)   # sleeve band


static func _forearm(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.loft(K.Axis.Y, [[0.0, 0.055, 0.055, 0, 0], [-0.3, 0.045, 0.045, 0, 0]], 4, WHITE, K.ID_BASE, Vector2(0.85, 1), 1)
		k.box(Vector3(0, -0.4, 0), Vector3(0.09, 0.17, 0.11), WHITE, K.ID_BASE)
		return
	k.loft(K.Axis.Y, [[0.0, 0.058, 0.058, 0, 0], [-0.3, 0.045, 0.045, 0, 0]], 6, WHITE, K.ID_BASE, Vector2(0.85, 1), 1)
	k.loft(K.Axis.Y, [[-0.2, 0.054, 0.054, 0, 0], [-0.29, 0.05, 0.05, 0, 0]], 6, WHITE, K.ID_TRIM, Vector2(1, 0.9), 0)       # cuff band
	k.box(Vector3(0, 0.0, 0.06), Vector3(0.09, 0.1, 0.05), GEAR_LT, K.ID_FIXED, Vector2(0.85, 1))          # elbow pad
	k.loft(K.Axis.Y, [[-0.29, 0.05, 0.05, 0, 0], [-0.36, 0.054, 0.058, 0, 0], [-0.46, 0.05, 0.062, 0, -0.012]], 4, WHITE, K.ID_BASE, Vector2(0.9, 1), 2)   # glove


# ------------------------------------------------------------------------------------------------ legs

static func _thigh(k: K, lod: int, side: float) -> void:
	if lod == 1:
		k.loft(K.Axis.Y, [[0.04, 0.115, 0.12, 0, 0], [-0.44, 0.085, 0.09, 0, 0]], 4, WHITE, K.ID_LEG, Vector2(0.85, 1), 1)
		return
	k.loft(K.Axis.Y, [[0.03, 0.115, 0.115, 0, 0], [-0.2, 0.122, 0.125, 0, 0], [-0.44, 0.085, 0.09, 0, 0]], 6, WHITE, K.ID_LEG, Vector2(0.8, 1.0), 1)
	k.box(Vector3(0.125 * side, -0.22, 0.0), Vector3(0.05, 0.14, 0.12), GEAR, K.ID_FIXED, Vector2(0.8, 1))   # cargo pocket
	if side > 0.0:
		k.box(Vector3(0.12, -0.3, -0.02), Vector3(0.045, 0.2, 0.09), GUN)                                  # sidearm holster


static func _shin(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.loft(K.Axis.Y, [[0.0, 0.075, 0.08, 0, 0], [-0.4, 0.052, 0.055, 0, 0]], 4, WHITE, K.ID_LEG, Vector2(0.95, 0.8), 0)
		return
	k.loft(K.Axis.Y, [[0.0, 0.075, 0.08, 0, 0], [-0.12, 0.07, 0.075, 0, 0], [-0.4, 0.052, 0.055, 0, 0]], 6, WHITE, K.ID_LEG, Vector2(1.0, 0.75), 0)
	k.box(Vector3(0, -0.01, -0.082), Vector3(0.125, 0.13, 0.05), GEAR_LT, K.ID_FIXED, Vector2(0.85, 1))     # knee pad


static func _boot(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.box(Vector3(0, -0.04, -0.07), Vector3(0.14, 0.14, 0.32), WHITE, K.ID_BOOT, Vector2(0.75, 1))
		return
	k.loft(K.Axis.Y, [[0.14, 0.062, 0.062, 0, 0], [-0.02, 0.07, 0.07, 0, 0]], 6, WHITE, K.ID_BOOT, Vector2(1.0, 0.8), 1)        # shaft
	k.loft(K.Axis.Z, [[0.08, 0.065, 0.05, 0, -0.045], [-0.1, 0.07, 0.045, 0, -0.05], [-0.24, 0.05, 0.035, 0, -0.06]], 4, WHITE, K.ID_BOOT, Vector2(0.85, 1.0), 3)
	k.loft(K.Axis.Z, [[0.09, 0.07, 0.02, 0, -0.09], [-0.25, 0.058, 0.02, 0, -0.09]], 4, SOLE, K.ID_FIXED, Vector2(0.8, 0.9), 3)   # sole


# ------------------------------------------------------------------------------------------------ rifle

## Origin: the middle of the receiver. Stock butt at +Z (0.32), muzzle at -Z (0.7: the model puts its muzzle marker there).
## Pistol grip at z +0.04, foregrip at z -0.26.
static func _rifle(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.box(Vector3(0, 0.0, -0.1), Vector3(0.07, 0.1, 0.62), GUN, K.ID_FIXED, Vector2(0.8, 1))
		k.box(Vector3(0, -0.02, 0.2), Vector3(0.05, 0.1, 0.24), GUN_LT)
		k.box(Vector3(0, 0.085, -0.1), Vector3(0.06, 0.06, 0.3), GLASS, K.ID_VISOR)
		k.box(Vector3(0, 0.0, -0.57), Vector3(0.03, 0.03, 0.26), GUN)
		return
	k.loft(K.Axis.Z, [[0.1, 0.03, 0.04, 0, 0.01], [-0.22, 0.03, 0.04, 0, 0.01]], 4, GUN, K.ID_FIXED, Vector2(0.9, 1), 3)    # upper receiver
	k.loft(K.Axis.Z, [[0.06, 0.026, 0.03, 0, -0.055], [-0.12, 0.026, 0.03, 0, -0.055]], 4, GUN, K.ID_FIXED, Vector2(0.75, 0.85), 3)   # lower receiver
	k.loft(K.Axis.Z, [[-0.2, 0.034, 0.034, 0, 0], [-0.5, 0.031, 0.031, 0, 0]], 6, GUN_LT, K.ID_FIXED, Vector2(1, 0.9), 3)  # handguard
	k.loft(K.Axis.Z, [[-0.5, 0.011, 0.011, 0, 0.002], [-0.66, 0.011, 0.011, 0, 0.002]], 4, GUN, K.ID_FIXED, Vector2(1, 1), 3)  # barrel
	k.loft(K.Axis.Z, [[-0.65, 0.02, 0.02, 0, 0.002], [-0.7, 0.02, 0.02, 0, 0.002]], 4, GUN_LT, K.ID_FIXED, Vector2(1, 1), 3)   # muzzle brake
	k.loft(K.Axis.Z, [[0.1, 0.022, 0.03, 0, -0.01], [0.3, 0.024, 0.05, 0, -0.035]], 4, GUN_LT, K.ID_FIXED, Vector2(0.9, 0.8), 1)  # stock
	k.box(Vector3(0, -0.04, 0.31), Vector3(0.036, 0.11, 0.025), STRAP)                                                         # butt pad
	k.loft(K.Axis.Y, [[-0.055, 0.022, 0.03, 0, 0.04], [-0.15, 0.02, 0.028, 0, 0.065]], 4, GUN, K.ID_FIXED, Vector2(1, 0.8), 2)   # pistol grip
	k.box(Vector3(0, -0.075, -0.02), Vector3(0.012, 0.03, 0.06), GUN_LT)                                                      # trigger guard
	k.loft(K.Axis.Z, [[0.06, 0.024, 0.024, 0, 0.085], [-0.06, 0.03, 0.03, 0, 0.085], [-0.22, 0.034, 0.034, 0, 0.085]], 6, GUN_LT, K.ID_FIXED, Vector2(1, 0.9), 3)   # scope
	k.box(Vector3(0, 0.06, -0.06), Vector3(0.03, 0.03, 0.12), GUN)                                                              # scope mount
	k.loft(K.Axis.Y, [[-0.04, 0.016, 0.02, 0, -0.26], [-0.12, 0.016, 0.02, 0, -0.26]], 4, GUN, K.ID_FIXED, Vector2(1, 0.8), 2)   # foregrip


## Origin: the top of the magazine (where it seats in the well).
static func _mag(k: K, lod: int, _side: float) -> void:
	if lod == 1:
		k.box(Vector3(0, -0.09, 0.0), Vector3(0.04, 0.18, 0.06), STRAP)
		return
	k.loft(K.Axis.Y, [[0.0, 0.02, 0.028, 0, 0], [-0.1, 0.02, 0.028, 0, 0.005], [-0.2, 0.02, 0.03, 0, 0.03]], 4, GEAR, K.ID_FIXED, Vector2(1, 0.8), 3)
