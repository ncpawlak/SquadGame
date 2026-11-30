## Geometry of the redesigned soldier (v2): stocky, heroic, chunky and faceted. Built once per detail level and shared.
## Levels: HERO (0, about 4000 triangles: Follow, intro spotlight, podium, replays), GAME (1, about 1500: the field),
## LOW (2, about 400). The skeleton is the one SoldierParts defines (same joint pivots, same part names), so the existing
## animation, aim, ragdoll and kit code can adopt this model unchanged:
##
##   part      pivot / origin                 old part      what it holds
##   body      hips (y up, -Z forward)        body          pelvis and belt, jacket, plate carrier with mag pouches and
##                                                          shoulder straps, backpack with radio, hydration tube, rolled mat
##   head      neck pivot (mesh authored in   head          balaclava, goggles, helmet with chin strap, rails and NVG mount
##             body space, hung at -NECK)
##   arm_up    shoulder, hangs along -Y       arm_up        sleeve, shoulder pad, sleeve patch, trim band
##   forearm   elbow, hangs along -Y          forearm       sleeve, elbow pad, cuff, fingerless glove with fingers
##   thigh     hip, hangs along -Y            thigh         trousers, cargo pocket, leg holster with straps
##   shin      knee, hangs along -Y           shin          trousers, knee pad with straps
##   boot      ankle                          boot          laced boot: shaft, collar, upper, toe cap, sole
##   rifle     middle of the receiver, -Z     rifle         rifle with optic, rail, foregrip, stock, muzzle at z -0.7
##   mag       top of the magazine            mag           curved magazine
##
## Materials ids (soldier_v2_kit.gdshader, also fine with the old one): 0 fixed neutral, 1 main (jacket, sleeves), 2 trim (helmet,
## pads, cuffs, boots), 3 trousers (base colour, weather tinted), 4 boots, 5 vest (unused: the plate carrier is neutral), 6 lens,
## 7 base layer (belt, under-layer). Ambient occlusion is baked into the vertex colours.
class_name SoldierV2Parts
extends RefCounted

const M := preload("res://scripts/ui/franchise/chars/soldier_v2_mesh.gd")
const HERO := 0
const GAME := 1
const LOW := 2

const W := Color(1, 1, 1)
# neutral gear: mid greys so it stays apart from the off-black base layer and the off-white one
const PLATE := Color(0.21, 0.22, 0.24)
const POUCH := Color(0.42, 0.43, 0.39)
const FLAP := Color(0.34, 0.35, 0.32)
const WEB := Color(0.19, 0.19, 0.21)
const PACK := Color(0.38, 0.39, 0.33)
const PACK_DK := Color(0.30, 0.31, 0.27)
const MASK := Color(0.13, 0.13, 0.15)
const LENS := Color(0.78, 0.42, 0.08)
const GLOVE := Color(0.16, 0.16, 0.18)
const SKIN := Color(0.85, 0.7, 0.58)
const SOLE := Color(0.10, 0.10, 0.11)
const LACE := Color(0.62, 0.6, 0.52)
const GUN := Color(0.22, 0.23, 0.26)
const GUN_LT := Color(0.36, 0.37, 0.40)
const MAT := Color(0.45, 0.47, 0.36)

static var _cache := {}


## Mesh of `part` at detail `lod`; `side` -1 / +1 for the left / right variants (thigh, shin, boot).
static func mesh(part: String, lod: int, side := 1) -> ArrayMesh:
	var key := "%s_%d_%d" % [part, lod, side]
	if not _cache.has(key):
		var k := M.new()
		k.lod = lod
		match part:
			"body": _body(k, lod)
			"head": _head(k, lod)
			"arm_up": _arm_up(k, lod)
			"forearm": _forearm(k, lod)
			"thigh": _thigh(k, lod, float(side))
			"shin": _shin(k, lod)
			"boot": _boot(k, lod, float(side))
			"rifle": _rifle(k, lod)
			"mag": _mag(k, lod)
		var m := k.build()
		m.set_meta("tris", k.triangle_count())
		_cache[key] = m
	return _cache[key]


static func triangles(m: Mesh) -> int:
	return int(m.get_meta("tris", 0))


static func _sides(lod: int, hero := 8) -> int:
	return hero if lod == 0 else (6 if lod == 1 else 4)


static func _ao(p: Vector3) -> float:
	var a := 1.0
	if p.y < 0.0:
		a *= 0.78
	if p.z > 0.15 and p.y < 0.3:
		a *= 0.84
	if p.y > 0.76 and p.y < 0.9:
		a *= 0.82
	if absf(p.x) > 0.12 and p.y > 0.93 and p.y < 1.03:
		a *= 0.82
	return a


# ------------------------------------------------------------------------------------------------------ body

static func _body(k: M, lod: int) -> void:
	k.ao_fn = _ao
	var S := _sides(lod)
	if lod == LOW:
		k.loft(M.Axis.Y, [[-0.13, 0.18, 0.13, 0, 0], [0.12, 0.19, 0.14, 0, 0]], 4, W, M.ID_LEG, Vector2(0.75, 1), 2)
		k.loft(M.Axis.Y, [[0.1, 0.22, 0.15, 0, 0], [0.8, 0.28, 0.16, 0, 0]], 4, W, M.ID_MAIN, Vector2(0.85, 1), 3)
		k.put(Vector3(0, 0.5, -0.2), Vector3(0.36, 0.4, 0.08), PLATE, 0, Vector2(0.85, 1), 2)
		k.put(Vector3(0, 0.3, -0.25), Vector3(0.32, 0.12, 0.06), POUCH, 0, Vector2(0.85, 1), 2)
		k.put(Vector3(0, 0.46, 0.29), Vector3(0.36, 0.56, 0.2), PACK, 0, Vector2(0.7, 1), 2)
		k.put(Vector3(0, 0.1, 0.4), Vector3(0.4, 0.12, 0.12), MAT, 0, Vector2(0.9, 1), 2)
		return
	# --- pelvis, belt, hip kit
	k.loft(M.Axis.Y, [[-0.13, 0.18, 0.13, 0, 0], [0.1, 0.19, 0.14, 0, 0]], S, W, M.ID_LEG, Vector2(0.7, 1), 2)
	k.loft(M.Axis.Y, [[0.07, 0.2, 0.15, 0, 0], [0.17, 0.2, 0.15, 0, 0]], S, WEB, M.ID_FIXED, Vector2(0.9, 1), 0)
	k.put(Vector3(0, 0.12, -0.155), Vector3(0.07, 0.07, 0.025), GUN_LT, 0, Vector2(1, 1), 0)                          # buckle
	for sx in [-1.0, 1.0]:
		k.put(Vector3(0.23 * sx, 0.06, 0.02), Vector3(0.075, 0.13, 0.15), POUCH, 0, Vector2(0.8, 1), 1)                 # hip pouch
		k.put(Vector3(0.23 * sx, 0.115, 0.02), Vector3(0.08, 0.035, 0.16), FLAP, 0, Vector2(0.9, 1), 0)                 # its flap
	# --- jacket
	k.loft(M.Axis.Y, [[0.10, 0.19, 0.14, 0, 0], [0.4, 0.225, 0.155, 0, 0], [0.72, 0.28, 0.165, 0, 0], [0.84, 0.21, 0.12, 0, 0]], S, W, M.ID_MAIN, Vector2(0.85, 1.0), 2)
	# --- plate carrier: front and back plates, cummerbund, straps, mag pouches, chest pouches
	k.put(Vector3(0, 0.55, -0.205), Vector3(0.37, 0.4, 0.075), PLATE, 0, Vector2(0.8, 1), 1, true, 0.025)
	k.put(Vector3(0, 0.84, -0.17), Vector3(0.36, 0.06, 0.05), PLATE, 0, Vector2(0.9, 1), 0, false, 0.015)             # yoke
	k.loft(M.Axis.Y, [[0.27, 0.272, 0.19, 0, 0], [0.46, 0.28, 0.2, 0, 0]], S, PLATE, M.ID_FIXED, Vector2(0.75, 1), 0)  # cummerbund
	k.put(Vector3(0, 0.55, 0.2), Vector3(0.34, 0.38, 0.06), PLATE, 0, Vector2(0.8, 1), 1)                             # back plate
	for sx in [-1.0, 1.0]:
		k.strut(Vector3(0.13 * sx, 0.86, -0.15), Vector3(0.11 * sx, 0.5, -0.24), 0.06, 0.035, WEB, 0, 1)             # front strap
		k.strut(Vector3(0.14 * sx, 0.86, 0.12), Vector3(0.12 * sx, 0.5, 0.22), 0.06, 0.035, WEB, 0, 1)               # back strap
		k.put(Vector3(0.14 * sx, 0.86, 0.0), Vector3(0.08, 0.04, 0.28), WEB, 0, Vector2(1, 1), 0)                     # over the shoulder
	for i in 4:
		var px := -0.135 + 0.09 * i
		k.put(Vector3(px, 0.31, -0.25), Vector3(0.075, 0.14, 0.06), POUCH, 0, Vector2(0.78, 1), 1)                    # mag pouch
		k.put(Vector3(px, 0.385, -0.255), Vector3(0.08, 0.04, 0.07), FLAP, 0, Vector2(0.9, 1), 0)                      # flap
	for sx in [-1.0, 1.0]:
		k.put(Vector3(0.1 * sx, 0.7, -0.255), Vector3(0.1, 0.1, 0.05), POUCH, 0, Vector2(0.8, 1), 1)                  # chest pouch
		k.put(Vector3(0.1 * sx, 0.7, -0.282), Vector3(0.06, 0.05, 0.02), FLAP, 0, Vector2(1, 1), 0)
	k.put(Vector3(-0.19, 0.8, -0.2), Vector3(0.05, 0.08, 0.04), GUN_LT, 0, Vector2(1, 1), 0)                          # radio mic
	k.put(Vector3(0, 0.45, -0.285), Vector3(0.14, 0.14, 0.02), PLATE, 0, Vector2(1, 1), 0)                            # patch panel
	# --- backpack: small assault / radio pack with straps, rolled mat and a hydration tube
	k.put(Vector3(0, 0.46, 0.31), Vector3(0.36, 0.52, 0.21), PACK, 0, Vector2(0.7, 1), 1, true, 0.035)
	k.put(Vector3(0, 0.74, 0.32), Vector3(0.34, 0.09, 0.22), PACK_DK, 0, Vector2(0.85, 1), 1, false, 0.02)             # lid
	k.put(Vector3(0, 0.21, 0.33), Vector3(0.3, 0.15, 0.17), PACK_DK, 0, Vector2(0.75, 1), 1, false, 0.02)            # lower pouch
	for sx in [-1.0, 1.0]:
		k.put(Vector3(0.22 * sx, 0.4, 0.3), Vector3(0.07, 0.24, 0.14), PACK_DK, 0, Vector2(0.75, 1), 1, false, 0.02)  # side pouch
		k.strut(Vector3(0.09 * sx, 0.67, 0.42), Vector3(0.09 * sx, 0.28, 0.42), 0.04, 0.02, WEB, 0, 0)                # front straps
		k.put(Vector3(0.09 * sx, 0.5, 0.425), Vector3(0.05, 0.035, 0.02), GUN_LT, 0, Vector2(1, 1), 0)                 # buckles
	k.loft(M.Axis.X, [[-0.2, 0.065, 0.065, 0.31, 0.13], [0.2, 0.065, 0.065, 0.31, 0.13]], 8 if lod == 0 else 6, MAT, M.ID_FIXED, Vector2(0.85, 0.95), 3)  # rolled mat
	for sx in [-0.1, 0.1]:
		k.strut(Vector3(sx, 0.07, 0.31), Vector3(sx, 0.2, 0.31), 0.035, 0.145, WEB, 0, 0)                             # mat straps
	k.strut(Vector3(-0.12, 0.8, 0.26), Vector3(-0.2, 0.9, 0.06), 0.022, 0.022, WEB, 0, 0)                            # hydration tube over the shoulder
	k.strut(Vector3(-0.2, 0.9, 0.06), Vector3(-0.17, 0.72, -0.24), 0.022, 0.022, WEB, 0, 0)
	k.strut(Vector3(0.14, 0.82, 0.3), Vector3(0.17, 1.12, 0.33), 0.014, 0.014, WEB, 0, 1)                            # radio whip
	# --- neck gaiter
	k.loft(M.Axis.Y, [[0.78, 0.085, 0.08, 0, 0], [0.9, 0.08, 0.075, 0, 0]], S, MASK, M.ID_FIXED, Vector2(0.6, 1), 0)


# ------------------------------------------------------------------------------------------------------ head

static func _head(k: M, lod: int) -> void:
	k.ao_fn = _ao
	var S := _sides(lod, 10)
	if lod == LOW:
		k.put(Vector3(0, 0.98, 0), Vector3(0.27, 0.26, 0.27), MASK, 0, Vector2(0.8, 1), 2)
		k.loft(M.Axis.Y, [[1.02, 0.165, 0.175, 0, 0], [1.14, 0.155, 0.165, 0, 0], [1.24, 0.05, 0.06, 0, 0]], 6, W, M.ID_TRIM, Vector2(0.9, 1), 3)
		k.put(Vector3(0, 1.05, -0.15), Vector3(0.28, 0.08, 0.04), LENS, M.ID_VISOR, Vector2(1, 1), 2)
		return
	# balaclava over the whole head: no face, the HUD shows the portraits
	k.loft(M.Axis.Y, [[0.88, 0.09, 0.1, 0, -0.01], [0.95, 0.13, 0.135, 0, 0], [1.08, 0.14, 0.14, 0, 0]], S, MASK, M.ID_FIXED, Vector2(0.7, 1), 1)
	k.put(Vector3(0, 0.935, -0.135), Vector3(0.12, 0.07, 0.03), PLATE, 0, Vector2(1, 1), 0, false, 0.01)             # mouth panel
	k.put(Vector3(0, 0.985, -0.14), Vector3(0.04, 0.07, 0.03), MASK, 0, Vector2(1.1, 1.1), 0, false, 0.008)          # nose ridge
	# goggles: frame, two lenses, strap around the helmet
	k.put(Vector3(0, 1.03, -0.145), Vector3(0.29, 0.1, 0.045), WEB, 0, Vector2(1, 1), 1, false, 0.012)
	for sx in [-1.0, 1.0]:
		k.put(Vector3(0.068 * sx, 1.03, -0.172), Vector3(0.115, 0.07, 0.03), LENS, M.ID_VISOR, Vector2(1, 1), 2, false, 0.01)
	k.loft(M.Axis.Y, [[1.0, 0.151, 0.158, 0, 0.0], [1.06, 0.151, 0.158, 0, 0.0]], S, WEB, M.ID_FIXED, Vector2(1, 1), 0)  # strap
	# helmet (trim) with brow, rails, ears, NVG mount, rear pouch
	k.loft(M.Axis.Y, [[1.0, 0.155, 0.165, 0, 0.005], [1.07, 0.168, 0.178, 0, 0], [1.15, 0.15, 0.16, 0, 0], [1.21, 0.105, 0.115, 0, 0], [1.245, 0.04, 0.05, 0, 0]], S, W, M.ID_TRIM, Vector2(0.82, 1.05), 2)
	k.put(Vector3(0, 1.075, -0.16), Vector3(0.32, 0.035, 0.07), W, M.ID_TRIM, Vector2(0.7, 1), 1, false, 0.012)      # brim
	k.put(Vector3(0, 1.17, -0.15), Vector3(0.09, 0.08, 0.07), PLATE, 0, Vector2(0.9, 1), 1, false, 0.012)            # NVG mount
	k.put(Vector3(0, 1.17, -0.19), Vector3(0.05, 0.05, 0.02), GUN_LT, 0, Vector2(1, 1), 0)
	for sx in [-1.0, 1.0]:
		k.put(Vector3(0.168 * sx, 1.07, 0.0), Vector3(0.03, 0.045, 0.2), PLATE, 0, Vector2(1, 1), 0)                  # side rail
		k.put(Vector3(0.158 * sx, 0.98, 0.02), Vector3(0.05, 0.11, 0.15), W, M.ID_TRIM, Vector2(0.7, 0.95), 1, false, 0.012)   # ear guard
		k.strut(Vector3(0.15 * sx, 0.93, -0.01), Vector3(0.1 * sx, 0.86, -0.11), 0.026, 0.02, WEB, 0, 0)              # chin strap
		k.strut(Vector3(0.15 * sx, 0.93, 0.05), Vector3(0.1 * sx, 0.86, 0.1), 0.026, 0.02, WEB, 0, 0)
	k.put(Vector3(0, 0.855, -0.1), Vector3(0.1, 0.04, 0.05), WEB, 0, Vector2(1, 1), 0)                               # chin cup
	k.put(Vector3(0, 1.0, 0.185), Vector3(0.24, 0.1, 0.07), W, M.ID_TRIM, Vector2(0.7, 1), 1, false, 0.014)          # rear guard
	k.put(Vector3(0, 1.16, 0.15), Vector3(0.1, 0.07, 0.04), PLATE, 0, Vector2(1, 1), 0)                              # counterweight


# ------------------------------------------------------------------------------------------------------ arms

static func _arm_up(k: M, lod: int) -> void:
	var S := _sides(lod)
	if lod == LOW:
		k.loft(M.Axis.Y, [[0.06, 0.09, 0.09, 0, 0], [-0.35, 0.065, 0.065, 0, 0]], 4, W, M.ID_MAIN, Vector2(1, 0.8), 1)
		k.put(Vector3(0, 0.03, 0), Vector3(0.2, 0.1, 0.2), W, M.ID_TRIM, Vector2(1, 0.8), 2)
		return
	k.loft(M.Axis.Y, [[0.04, 0.085, 0.085, 0, 0], [-0.12, 0.09, 0.09, 0, 0], [-0.35, 0.07, 0.07, 0, 0]], S, W, M.ID_MAIN, Vector2(1, 0.78), 1)
	# shoulder pad: a cap and a ridge plate
	k.put(Vector3(0.015, 0.05, 0), Vector3(0.21, 0.1, 0.2), W, M.ID_TRIM, Vector2(1, 0.8), 1, true, 0.03)
	k.put(Vector3(0.04, 0.095, 0), Vector3(0.12, 0.03, 0.15), W, M.ID_TRIM, Vector2(1, 1.1), 0, false, 0.01)
	k.put(Vector3(0.0, -0.17, -0.083), Vector3(0.1, 0.1, 0.02), PLATE, 0, Vector2(1, 1), 0)                          # patch
	k.loft(M.Axis.Y, [[-0.27, 0.0755, 0.0755, 0, 0], [-0.3, 0.0755, 0.0755, 0, 0]], S, W, M.ID_TRIM, Vector2(0.9, 0.9), 0)  # sleeve band


static func _forearm(k: M, lod: int) -> void:
	var S := _sides(lod)
	if lod == LOW:
		k.loft(M.Axis.Y, [[0.0, 0.06, 0.06, 0, 0], [-0.3, 0.05, 0.05, 0, 0]], 4, W, M.ID_MAIN, Vector2(0.85, 1), 1)
		k.put(Vector3(0, -0.4, 0), Vector3(0.1, 0.17, 0.12), GLOVE, 0, Vector2(0.85, 1), 2)
		return
	k.loft(M.Axis.Y, [[0.0, 0.065, 0.065, 0, 0], [-0.17, 0.06, 0.06, 0, 0], [-0.3, 0.052, 0.052, 0, 0]], S, W, M.ID_MAIN, Vector2(0.85, 1), 1)
	k.put(Vector3(0, -0.01, 0.075), Vector3(0.11, 0.13, 0.05), W, M.ID_TRIM, Vector2(0.85, 1), 1, false, 0.02)        # elbow pad
	k.loft(M.Axis.Y, [[-0.24, 0.058, 0.058, 0, 0], [-0.31, 0.056, 0.056, 0, 0]], S, W, M.ID_TRIM, Vector2(0.9, 0.9), 1)  # cuff
	# fingerless glove: wrist, palm, knuckle guard, four fingers (skin tips) and a thumb
	k.put(Vector3(0, -0.34, 0), Vector3(0.1, 0.06, 0.1), GLOVE, 0, Vector2(0.85, 1), 1, false, 0.012)
	k.put(Vector3(0, -0.41, 0), Vector3(0.13, 0.095, 0.14), GLOVE, 0, Vector2(0.85, 1), 1, false, 0.015)
	k.put(Vector3(0, -0.385, -0.065), Vector3(0.105, 0.04, 0.025), PLATE, 0, Vector2(1, 1), 0, false, 0.008)
	for i in 4:
		var fx := -0.042 + 0.028 * i
		k.put(Vector3(fx, -0.47, -0.008), Vector3(0.026, 0.055, 0.04), GLOVE, 0, Vector2(0.9, 1), 0, false, 0.006)
		k.put(Vector3(fx, -0.505, -0.008), Vector3(0.024, 0.03, 0.036), SKIN, 0, Vector2(0.95, 1), 0, false, 0.006)
	k.put(Vector3(0.065, -0.405, -0.035), Vector3(0.04, 0.07, 0.045), GLOVE, 0, Vector2(0.9, 1), 0, false, 0.008)  # thumb
	if lod == GAME:
		k.put(Vector3(0, -0.485, -0.008), Vector3(0.1, 0.085, 0.045), GLOVE, 0, Vector2(0.9, 1), 1)


# ------------------------------------------------------------------------------------------------------ legs

static func _thigh(k: M, lod: int, side: float) -> void:
	var S := _sides(lod)
	if lod == LOW:
		k.loft(M.Axis.Y, [[0.04, 0.12, 0.125, 0, 0], [-0.44, 0.09, 0.095, 0, 0]], 4, W, M.ID_LEG, Vector2(0.85, 1), 1)
		return
	k.loft(M.Axis.Y, [[0.04, 0.12, 0.125, 0, 0], [-0.2, 0.13, 0.135, 0, 0], [-0.44, 0.09, 0.095, 0, 0]], S, W, M.ID_LEG, Vector2(0.8, 1), 1)
	# cargo pocket with a flap on the outside, leg holster with straps on the right thigh
	k.put(Vector3(0.135 * side, -0.2, 0.0), Vector3(0.06, 0.17, 0.14), W, M.ID_LEG, Vector2(0.75, 0.95), 1, true, 0.02)
	k.put(Vector3(0.14 * side, -0.12, 0.0), Vector3(0.065, 0.05, 0.15), W, M.ID_LEG, Vector2(0.9, 1.05), 0, false, 0.01)
	k.put(Vector3(0.158 * side, -0.2, 0.0), Vector3(0.012, 0.06, 0.08), GUN_LT, 0, Vector2(1, 1), 0)
	if side > 0.0:
		k.put(Vector3(0.0, -0.3, -0.135), Vector3(0.085, 0.19, 0.06), GUN, 0, Vector2(0.8, 1), 1, false, 0.015)    # holster, front of the thigh
		k.put(Vector3(0.0, -0.2, -0.135), Vector3(0.095, 0.04, 0.07), FLAP, 0, Vector2(0.9, 1), 0, false, 0.008)
		k.strut(Vector3(-0.07, -0.26, -0.12), Vector3(-0.07, -0.26, 0.12), 0.03, 0.02, WEB, 0, 0)
		k.put(Vector3(0.0, -0.37, -0.07), Vector3(0.1, 0.03, 0.2), WEB, 0, Vector2(1, 1), 0)                      # drop strap
		k.put(Vector3(0.0, -0.1, -0.13), Vector3(0.05, 0.1, 0.04), WEB, 0, Vector2(1, 1), 0)


static func _shin(k: M, lod: int) -> void:
	var S := _sides(lod)
	# The boot shaft belongs to the shin (it tilts with the leg, so the ankle flexes); only the foot stays level on the floor.
	if lod == LOW:
		k.loft(M.Axis.Y, [[0.0, 0.08, 0.085, 0, 0], [-0.26, 0.064, 0.068, 0, 0], [-0.33, 0.09, 0.095, 0, 0]], 4, W, M.ID_LEG, Vector2(0.95, 0.8), 0)
		k.put(Vector3(0, -0.02, -0.09), Vector3(0.14, 0.15, 0.06), W, M.ID_TRIM, Vector2(0.85, 1), 2)
		k.put(Vector3(0, -0.33, 0), Vector3(0.18, 0.2, 0.19), W, M.ID_BOOT, Vector2(0.85, 1), 2)
		return
	# trousers bloused over the boot tops
	k.loft(M.Axis.Y, [[0.0, 0.08, 0.085, 0, 0], [-0.12, 0.078, 0.083, 0, 0], [-0.26, 0.066, 0.07, 0, 0], [-0.32, 0.092, 0.097, 0, 0]], S, W, M.ID_LEG, Vector2(1.0, 0.72), 0)
	k.put(Vector3(0, -0.02, -0.095), Vector3(0.145, 0.17, 0.07), W, M.ID_TRIM, Vector2(0.85, 1), 1, true, 0.025)    # knee pad
	k.put(Vector3(0, 0.035, -0.115), Vector3(0.1, 0.04, 0.03), W, M.ID_TRIM, Vector2(1, 1.1), 0, false, 0.01)
	k.strut(Vector3(-0.085, -0.09, 0.0), Vector3(-0.085, -0.09, -0.08), 0.03, 0.02, WEB, 0, 0)
	k.strut(Vector3(0.085, -0.09, 0.0), Vector3(0.085, -0.09, -0.08), 0.03, 0.02, WEB, 0, 0)
	# boot shaft (ankle is at y -0.40 here), collar, laces and tongue
	k.loft(M.Axis.Y, [[-0.2, 0.084, 0.09, 0, 0], [-0.4, 0.092, 0.098, 0, 0]], S, W, M.ID_BOOT, Vector2(0.72, 1.05), 3)
	k.loft(M.Axis.Y, [[-0.2, 0.089, 0.095, 0, 0], [-0.225, 0.089, 0.095, 0, 0]], S, WEB, M.ID_FIXED, Vector2(1, 1), 0)
	for ly in [-0.25, -0.29, -0.33, -0.37]:
		k.put(Vector3(0, ly, -0.097), Vector3(0.1, 0.014, 0.012), LACE, 0, Vector2(1, 1), 0)
	k.put(Vector3(0, -0.31, -0.099), Vector3(0.045, 0.2, 0.014), WEB, 0, Vector2(1, 1), 0)


static func _boot(k: M, lod: int, _side: float) -> void:
	# the foot only: it stays level with the floor while the shaft (in the shin part) leans with the leg
	if lod == LOW:
		k.put(Vector3(0, -0.04, -0.075), Vector3(0.17, 0.12, 0.36), W, M.ID_BOOT, Vector2(0.75, 1), 2)
		return
	k.profile([Vector2(0.105, -0.075), Vector2(0.105, 0.05), Vector2(0.07, 0.085), Vector2(-0.07, 0.05), Vector2(-0.18, 0.025), Vector2(-0.245, -0.01), Vector2(-0.255, -0.075)],
		-0.09, 0.09, W, M.ID_BOOT, Vector2(0.75, 1.0), 1)
	k.put(Vector3(0, -0.095, -0.075), Vector3(0.19, 0.045, 0.4), SOLE, 0, Vector2(0.8, 1), 1, false, 0.012)              # sole
	k.put(Vector3(0, -0.07, 0.1), Vector3(0.175, 0.07, 0.06), SOLE, 0, Vector2(0.8, 1), 0, false, 0.01)                   # heel block
	k.put(Vector3(0, -0.045, -0.235), Vector3(0.175, 0.08, 0.05), SOLE, 0, Vector2(0.85, 1), 0, false, 0.012)             # toe cap
	for lace in [[0.035, -0.1], [0.018, -0.13]]:
		k.put(Vector3(0, lace[0] + 0.03, lace[1]), Vector3(0.1, 0.014, 0.012), LACE, 0, Vector2(1, 1), 0)


# ------------------------------------------------------------------------------------------------------ rifle

## Origin: the middle of the receiver. Stock butt at +Z (0.32), muzzle at -Z (0.7: the model puts its muzzle marker there).
## Pistol grip at z +0.04, foregrip at z -0.26. Optic on top, rail along the top and the handguard.
static func _rifle(k: M, lod: int) -> void:
	if lod == LOW:
		k.put(Vector3(0, 0.0, -0.1), Vector3(0.07, 0.1, 0.62), GUN, 0, Vector2(0.8, 1), 2)
		k.put(Vector3(0, -0.02, 0.2), Vector3(0.05, 0.1, 0.24), GUN_LT, 0, Vector2(1, 1), 2)
		k.put(Vector3(0, 0.085, -0.1), Vector3(0.06, 0.06, 0.3), LENS, M.ID_VISOR, Vector2(1, 1), 2)
		k.put(Vector3(0, 0.0, -0.57), Vector3(0.03, 0.03, 0.26), GUN, 0, Vector2(1, 1), 2)
		return
	k.put(Vector3(0, 0.005, -0.06), Vector3(0.062, 0.085, 0.32), GUN, 0, Vector2(0.9, 1), 1, false, 0.012)               # upper receiver
	k.put(Vector3(0, -0.055, 0.0), Vector3(0.055, 0.05, 0.19), GUN, 0, Vector2(0.75, 0.9), 1)                          # lower receiver / magwell
	k.put(Vector3(0, 0.0, -0.37), Vector3(0.07, 0.075, 0.28), GUN_LT, 0, Vector2(1, 1), 1, false, 0.012)                # handguard
	k.put(Vector3(0, 0.0, -0.58), Vector3(0.022, 0.022, 0.2), GUN, 0, Vector2(1, 1), 1)                                # barrel
	k.put(Vector3(0, 0.0, -0.67), Vector3(0.04, 0.04, 0.065), GUN_LT, 0, Vector2(1, 1), 1, false, 0.008)               # flash hider
	k.put(Vector3(0, 0.05, -0.37), Vector3(0.03, 0.02, 0.28), GUN_LT, 0, Vector2(1, 1), 0, false, 0.005)               # top rail
	k.put(Vector3(0, 0.035, -0.58), Vector3(0.012, 0.045, 0.012), GUN, 0, Vector2(1, 1), 0)                            # front sight
	# stock with a cheek riser and a butt pad
	k.profile([Vector2(0.1, 0.05), Vector2(0.3, 0.035), Vector2(0.32, -0.1), Vector2(0.2, -0.06), Vector2(0.1, -0.03)], -0.024, 0.024, GUN_LT, 0, Vector2(0.8, 1), 1)
	k.put(Vector3(0, -0.03, 0.325), Vector3(0.04, 0.13, 0.03), WEB, 0, Vector2(1, 1), 1)
	# pistol grip, trigger guard, charging handle, foregrip
	k.profile([Vector2(0.01, -0.05), Vector2(0.075, -0.05), Vector2(0.095, -0.16), Vector2(0.04, -0.16)], -0.022, 0.022, GUN, 0, Vector2(0.8, 1), 1)
	k.put(Vector3(0, -0.085, -0.03), Vector3(0.012, 0.03, 0.08), GUN_LT, 0, Vector2(1, 1), 0)
	k.put(Vector3(0, 0.04, 0.13), Vector3(0.03, 0.025, 0.03), GUN_LT, 0, Vector2(1, 1), 0)
	k.put(Vector3(0, -0.095, -0.26), Vector3(0.036, 0.1, 0.04), GUN, 0, Vector2(0.8, 1), 1, false, 0.01)
	# optic: body, mounts and the lens
	k.loft(M.Axis.Z, [[0.07, 0.028, 0.028, 0, 0.095], [0.0, 0.034, 0.034, 0, 0.095], [-0.1, 0.034, 0.034, 0, 0.095], [-0.21, 0.04, 0.04, 0, 0.095]],
		8 if lod == 0 else 6, GUN_LT, 0, Vector2(1, 1), 3)
	k.put(Vector3(0, 0.065, 0.03), Vector3(0.03, 0.03, 0.04), GUN, 0, Vector2(1, 1), 1)
	k.put(Vector3(0, 0.065, -0.12), Vector3(0.03, 0.03, 0.04), GUN, 0, Vector2(1, 1), 1)
	k.put(Vector3(0, 0.095, -0.225), Vector3(0.05, 0.05, 0.012), LENS, M.ID_VISOR, Vector2(1, 1), 1)


static func _mag(k: M, lod: int) -> void:
	if lod == LOW:
		k.put(Vector3(0, -0.09, 0.0), Vector3(0.04, 0.18, 0.06), WEB, 0, Vector2(1, 1), 2)
		return
	k.loft(M.Axis.Y, [[0.0, 0.021, 0.03, 0, 0], [-0.1, 0.021, 0.03, 0, 0.005], [-0.21, 0.021, 0.032, 0, 0.035]], 4, WEB, 0, Vector2(1, 0.8), 3)
	k.put(Vector3(0, -0.215, 0.036), Vector3(0.046, 0.016, 0.07), GUN_LT, 0, Vector2(1, 1), 0, false, 0.005)
