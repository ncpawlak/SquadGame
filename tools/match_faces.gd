extends SceneTree
## Tags every portrait photo (assets/portraits/heads) with the closest 3D head part (H1-H8), the beard style that
## matches the photo's facial hair, and the hair colour, writing res://assets/portraits/face_match.json.
## Beards are read from the photo: landmark-anchored patches (moustache, chin, jaw, cheek) are compared with the
## subject's own cheekbone skin. Run: godot --headless --path . -s res://tools/match_faces.gd [-- --debug <dir>]
## (--debug copies each photo into <dir>/<style>/ with the sample patches marked, for checking by eye).

const OUT := "res://assets/portraits/face_match.json"
## Candidate heads per skin group, [narrow/paler, broad/rugged]; H3 (older) is picked at runtime by age (FaceMatch).
const HEADS := {"light": ["head_h1", "head_h2"], "dark": ["head_h4", "head_h5"], "brown": ["head_h6", "head_h7"], "asian": ["head_h8", "head_h8"]}
## A pixel counts as hair when darker than this fraction of the cheekbone skin, or clearly less saturated;
## a patch's hair share is then discounted unless it also has hair grain (shadow is smooth, hair is not).
const DARK := 0.74

var _dbg := ""


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var k := args.find("--debug")
	if k >= 0:
		_dbg = args[k + 1]
	var db: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/portraits/heads.json"))
	var idx: Array = db["indices"]
	var ids: Array = db["heads"].keys()
	ids.sort()
	var rows := {}
	for id: String in ids:
		var h: Dictionary = db["heads"][id]
		var lm := {}
		for i in idx.size():
			lm[int(idx[i])] = Vector2(h["pts"][i][0], h["pts"][i][1])
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/portraits/heads/%s.webp" % id))
		img.convert(Image.FORMAT_RGBA8)
		var mask := Image.load_from_file(ProjectSettings.globalize_path("res://assets/portraits/heads/%s_m.png" % id))
		rows[id] = _analyse(id, h, lm, img, mask)
	_pick_heads(rows)
	var out := {}
	for id in ids:
		var r: Dictionary = rows[id]
		out[id] = {"head": r["head"], "beard": r["beard"], "hair": r["hair"].to_html(false),
			"m": {"mo": snappedf(r["mo"], 0.01), "ch": snappedf(r["ch"], 0.01), "jw": snappedf(r["jw"], 0.01),
				"ck": snappedf(r["ck"], 0.01), "mo_t": snappedf(r["mo_t"], 0.001), "ch_t": snappedf(r["ch_t"], 0.001), "jw_t": snappedf(r["jw_t"], 0.001), "ck_t": snappedf(r["ck_t"], 0.001), "w": snappedf(r["w"], 0.001), "gray": snappedf(r["gray"], 0.01)}}
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t", false) + "\n")
	f.close()
	var tally := {}
	for id in ids:
		var key: String = "%s %s" % [rows[id]["head"], rows[id]["beard"] if rows[id]["beard"] != "" else "-"]
		tally[key] = int(tally.get(key, 0)) + 1
	var keys := tally.keys()
	keys.sort()
	for key in keys:
		print("%-28s %d" % [key, tally[key]])
	print("wrote %s (%d faces)" % [OUT, ids.size()])
	quit()


func _analyse(id: String, h: Dictionary, lm: Dictionary, img: Image, mask: Image) -> Dictionary:
	var fw: float = h["fw"]
	var r := fw * 0.045
	var mw: float = lm[291].x - lm[61].x
	var ref_c := [lerp(lerp(lm[1], lm[234], 0.5), lm[33], 0.35), lerp(lerp(lm[1], lm[454], 0.5), lm[263], 0.35)]
	var ref := _skin(img, ref_c, r)
	var mo_c: Vector2 = lerp(lm[2], lm[0], 0.55)
	var ch_c: Vector2 = lerp(lm[17], lm[152], 0.5)
	var regions := {
		"mo": [[mo_c, mo_c + Vector2(-mw * 0.3, 0), mo_c + Vector2(mw * 0.3, 0)], r * 0.8],
		"ch": [[ch_c, ch_c + Vector2(-mw * 0.3, 0), ch_c + Vector2(mw * 0.3, 0)], r],
		"jw": [[lerp(lm[61], lm[172], 0.5), lerp(lm[291], lm[397], 0.5), lerp(lm[17], lm[148], 0.6), lerp(lm[17], lm[377], 0.6)], r],
		"ck": [[lerp(lm[61], lm[132], 0.5), lerp(lm[291], lm[361], 0.5)], r],
	}
	var row := {"group": h["group"]}
	var hair_px := []
	for key in regions:
		var res := _hairy(img, regions[key][0], regions[key][1], ref)
		row[key] = res[0]
		row[key + "_t"] = res[2]
		hair_px.append_array(res[1])
	row["beard"] = _classify(row)
	# Face width: jaw-angle span over brow-to-chin height (taller, narrower faces score lower).
	row["w"] = (lm[397] - lm[172]).length() / maxf(1.0, lm[152].y - lm[10].y)
	row["lum"] = ref.get_luminance()
	# Hair colour: the beard's own pixels when there is one, else the masked scalp/brow hair.
	var scalp := _masked(img, mask)
	var src: Array = hair_px if row["beard"] not in ["", "beard_stubble"] and hair_px.size() > 20 else scalp
	row["hair"] = _median(src) if not src.is_empty() else Color("#3b2618")
	row["gray"] = _grayness(scalp)
	if _dbg != "":
		var dbg := img.duplicate() as Image
		for key in regions:
			for c: Vector2 in regions[key][0]:
				_ring(dbg, c, regions[key][1], Color.MAGENTA)
		for c: Vector2 in ref_c:
			_ring(dbg, c, r, Color.CYAN)
		var dir: String = _dbg.path_join(row["beard"] if row["beard"] != "" else "none")
		DirAccess.make_dir_recursive_absolute(dir)
		dbg.save_png(dir.path_join("%s.png" % id))
	return row


## Fraction of hair pixels in the patches (0 = bare skin) and the hair pixels' colours.
func _hairy(img: Image, centres: Array, r: float, ref: Color) -> Array:
	var n := 0
	var hairy := 0
	var cols := []
	var tex := 0.0
	var ref_l := ref.get_luminance()
	for c: Vector2 in centres:
		for y in range(int(c.y - r), int(c.y + r) + 1):
			for x in range(int(c.x - r), int(c.x + r) + 1):
				if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height() or Vector2(x, y).distance_to(c) > r:
					continue
				var p := img.get_pixel(x, y)
				if p.a < 0.5:
					continue
				n += 1
				if x > 0 and y > 0 and x < img.get_width() - 1 and y < img.get_height() - 1:
					tex += absf(p.get_luminance() - 0.25 * (img.get_pixel(x - 1, y).get_luminance() + img.get_pixel(x + 1, y).get_luminance()
						+ img.get_pixel(x, y - 1).get_luminance() + img.get_pixel(x, y + 1).get_luminance()))
				if p.get_luminance() < ref_l * DARK or (p.s < ref.s * 0.55 and p.get_luminance() < ref_l * 0.92):
					hairy += 1
					cols.append(p)
	return [float(hairy) / maxi(1, n), cols, tex / maxi(1, n) / ref_l]


func _classify(m: Dictionary) -> String:
	var mo := _h(m, "mo")
	var ch := _h(m, "ch")
	var jw := _h(m, "jw")
	var ck := _h(m, "ck")
	var grain := (float(m["jw_t"]) + float(m["ck_t"])) * 0.5
	if jw > 0.6 and ch > 0.6 and ck > 0.35:
		return "beard_full"
	if jw > 0.55 and ch > 0.55:
		return "beard_boxed"
	if float(m["ch"]) > 0.25 and float(m["ch_t"]) > 0.025 and float(m["ch_t"]) > float(m["jw_t"]) * 1.2 and float(m["mo"]) > 0.3:
		return "beard_goatee"
	if ch > 0.3 and ch > jw * 1.3 and mo > 0.3:
		return "beard_goatee"
	if jw > 0.3 and ch > 0.3:
		return "beard_short"
	if mo > 0.6 and ch < 0.25 and jw < 0.3 and grain < 0.03:
		return "beard_mustache"
	if grain > 0.024 or maxf(jw, maxf(ch, ck)) > 0.25:
		return "beard_stubble"
	return ""


## Hair in a patch: its dark-pixel share, counted only as far as the patch has hair grain (shadow is smooth).
func _h(m: Dictionary, key: String) -> float:
	return float(m[key]) * clampf((float(m[key + "_t"]) - 0.015) / 0.015, 0.0, 1.0)


## Cheekbone skin: the median colour of the patches (robust to the odd freckle or hair strand).
func _skin(img: Image, centres: Array, r: float) -> Color:
	var px := []
	for c: Vector2 in centres:
		for y in range(int(c.y - r), int(c.y + r) + 1):
			for x in range(int(c.x - r), int(c.x + r) + 1):
				if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height() and Vector2(x, y).distance_to(c) <= r:
					px.append(img.get_pixel(x, y))
	return _median(px)


func _masked(img: Image, mask: Image) -> Array:
	var px := []
	for y in range(0, mini(img.get_height(), mask.get_height()), 2):
		for x in range(0, mini(img.get_width(), mask.get_width()), 2):
			if mask.get_pixel(x, y).r > 0.6 and img.get_pixel(x, y).a > 0.5:
				px.append(img.get_pixel(x, y))
	return px


## Median by luminance (keeps a real pixel colour rather than averaging hue).
func _median(px: Array) -> Color:
	px.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
	return px[px.size() / 2]


## How gray the scalp hair is: share of bright, unsaturated hair pixels.
func _grayness(px: Array) -> float:
	if px.is_empty():
		return 0.0
	var g := 0
	for p: Color in px:
		if p.s < 0.12 and p.v > 0.45:
			g += 1
	return float(g) / px.size()


## Within each skin group, the broader/more rugged half (by face width, darker skin as a tiebreak) gets the second head.
func _pick_heads(rows: Dictionary) -> void:
	for grp in HEADS:
		var ids := []
		for id in rows:
			if rows[id]["group"] == grp:
				ids.append(id)
		ids.sort_custom(func(a, b) -> bool: return _rug(rows[a]) < _rug(rows[b]))
		for i in ids.size():
			var r: Dictionary = rows[ids[i]]
			r["head"] = HEADS[grp][0 if i < ids.size() / 2 else 1]


func _rug(r: Dictionary) -> float:
	return float(r["w"]) - float(r["lum"]) * 0.15


func _ring(img: Image, c: Vector2, r: float, col: Color) -> void:
	for i in 48:
		var p := c + Vector2.from_angle(TAU * i / 48.0) * r
		if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
			img.set_pixelv(Vector2i(p), col)
