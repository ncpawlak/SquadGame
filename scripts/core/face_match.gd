class_name FaceMatch
extends RefCounted
## Picks the 3D head part, beard part and facial-hair colour that best match a soldier's portrait.
## The per-photo analysis is precomputed by tools/match_faces.gd into face_match.json.

const JSON_PATH := "res://assets/portraits/face_match.json"
## Light-skinned soldiers this far into graying get the older head.
const OLD_HEAD := "head_h3"
const OLD_GRAY := 0.3
const GRAY := Color(0.72, 0.71, 0.69)

static var _db: Dictionary = {}


static func db() -> Dictionary:
	if _db.is_empty():
		var f := FileAccess.open(JSON_PATH, FileAccess.READ)
		if f:
			_db = JSON.parse_string(f.get_as_text())
	return _db


## {head: part id, beard: part id or "", hair: Color} for `face` at `age`.
static func for_face(face: FaceSpec, age: int) -> Dictionary:
	var row: Dictionary = db().get(face.head_id, {})
	var head: String = row.get("head", "head_h1")
	var gray := face.gray_at(age)
	if face.group == "light" and gray >= OLD_GRAY:
		head = OLD_HEAD
	var hair := _albedo(Color.html(row.get("hair", "2a2018")))
	var tint: Array = FaceSpec.HAIR_TINTS[clampi(face.tint, 0, FaceSpec.HAIR_TINTS.size() - 1)]
	var warm: Array = tint[2]
	hair = Color(hair.r * tint[1] + warm[0], hair.g * tint[1] + warm[1], hair.b * tint[1] + warm[2]).clamp()
	return {"head": head, "beard": row.get("beard", ""), "hair": hair.lerp(GRAY, gray)}


## A photo-sampled hair colour (lit, so 2-3x brighter than the material should be) as a facial-hair albedo:
## gray/white stays gray, anything else snaps to the nearest natural Look.HAIR shade after a gamma darkening.
static func _albedo(photo: Color) -> Color:
	if photo.s < 0.2 and photo.v > 0.55:
		return GRAY
	var lit := Color(pow(photo.r, 1.6), pow(photo.g, 1.6), pow(photo.b, 1.6))
	var best: Color = Look.HAIR[0]
	for i in 5:
		var c: Color = Look.HAIR[i]
		if Vector3(c.r - lit.r, c.g - lit.g, c.b - lit.b).length() < Vector3(best.r - lit.r, best.g - lit.g, best.b - lit.b).length():
			best = c
	return best
