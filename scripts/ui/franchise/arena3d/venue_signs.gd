class_name VenueSigns
extends RefCounted
## One procedural sign atlas for the venue: 32 ad-hoarding panels (4 x 8 cells of 256 x 72) plus two scoreboard
## faces (512 x 192): the league board and the matchup board. Text is drawn from a 5x7 pixel font, so there is no
## font dependency and no real brand anywhere: every sponsor below is invented. Team panels use the team kits' colours.

const CELL := Vector2i(256, 72)
const COLS := 4
const ROWS := 8
const BOARD := Vector2i(512, 192)
const ATLAS := Vector2i(1024, 1536)
const BOARD_Y := 576
## Below the boards: 8 vertical banners (128 x 320), 3 name plates (512 x 64, two rows), 2 end murals (512 x 192) and
## 16 small crowd-sign cells (64 x 48; the last one is plain white, used for flags).
const BANNER := Vector2i(128, 320)
const BANNER_Y := 768
const PLATE := Vector2i(512, 64)
const PLATE_Y := 1088
const MURAL := Vector2i(512, 192)
const MURAL_Y := 1216
const SIGN := Vector2i(64, 48)
const SIGN_Y := 1408
const LOGO_DIR := "res://assets/logos/"
const PSL_LOGO := "res://assets/branding/psl_logo.png"
const CELLS := COLS * ROWS
const LEAGUE_NAVY := Color(0.07, 0.09, 0.16)
const LEAGUE_ORANGE := Color(0.96, 0.62, 0.1)

## Invented sponsors: name, background, text, accent.
const SPONSORS := [
	["VOLTRA", Color(0.98, 0.82, 0.12), Color(0.08, 0.08, 0.1), Color(0.08, 0.08, 0.1)],
	["NORTHSTAR", Color(0.1, 0.17, 0.38), Color(0.96, 0.96, 0.98), Color(0.95, 0.7, 0.15)],
	["KINETIC", Color(0.78, 0.14, 0.14), Color(0.98, 0.96, 0.94), Color(0.1, 0.1, 0.12)],
	["ALLOY", Color(0.26, 0.28, 0.32), Color(0.98, 0.58, 0.12), Color(0.82, 0.84, 0.88)],
	["HALCYON", Color(0.06, 0.45, 0.46), Color(0.96, 0.98, 0.98), Color(0.98, 0.84, 0.3)],
	["BRIGHTLINE", Color(0.42, 0.2, 0.58), Color(0.98, 0.96, 1.0), Color(0.98, 0.7, 0.9)],
	["STRATUS", Color(0.93, 0.94, 0.95), Color(0.1, 0.16, 0.36), Color(0.2, 0.55, 0.9)],
	["ORBITAL", Color(0.07, 0.08, 0.1), Color(0.7, 0.95, 0.2), Color(0.7, 0.95, 0.2)],
	["TERRA", Color(0.16, 0.45, 0.22), Color(0.97, 0.97, 0.9), Color(0.9, 0.78, 0.3)],
	["APEX", Color(0.96, 0.52, 0.1), Color(0.08, 0.08, 0.1), Color(0.98, 0.9, 0.7)],
	["ZENITH", Color(0.15, 0.4, 0.82), Color(0.98, 0.98, 1.0), Color(0.9, 0.95, 1.0)],
	["EMBER", Color(0.2, 0.08, 0.06), Color(1.0, 0.55, 0.2), Color(0.95, 0.3, 0.1)],
	["MERIDIAN", Color(0.88, 0.84, 0.74), Color(0.2, 0.14, 0.1), Color(0.62, 0.22, 0.18)],
	["QUARTZ", Color(0.12, 0.14, 0.18), Color(0.94, 0.96, 1.0), Color(0.4, 0.75, 1.0)],
]

## 5x7 glyphs, one int per row (bit 4 = left pixel).
const GLYPHS := {
	"A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
	"D": [30, 17, 17, 17, 17, 17, 30], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
	"G": [14, 17, 16, 23, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
	"J": [7, 2, 2, 2, 2, 18, 12], "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
	"M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 25, 21, 19, 17, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
	"P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
	"S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14],
	"V": [17, 17, 17, 17, 17, 10, 4], "W": [17, 17, 17, 21, 21, 21, 10], "X": [17, 17, 10, 4, 10, 17, 17],
	"Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31], "-": [0, 0, 0, 31, 0, 0, 0],
	"0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 2, 4, 8, 31],
	"3": [30, 1, 1, 14, 1, 1, 30], "4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14],
	"6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8], "8": [14, 17, 17, 14, 17, 17, 14],
	"9": [14, 17, 17, 15, 1, 2, 12], " ": [0, 0, 0, 0, 0, 0, 0],
}


## Builds the atlas texture. `info`: c0 / c1 are the team colours, a0 / a1 the accent colours, home_name / away_name the
## full names (upper case) and venue the venue name. Missing keys fall back to the abbreviations.
static func build(home: String, away: String, c0: Color, c1: Color, info := {}) -> ImageTexture:
	var img := Image.create(ATLAS.x, ATLAS.y, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.05, 0.05, 0.06))
	var t := _Theme.new()
	t.home = home
	t.away = away
	t.c0 = c0
	t.c1 = c1
	t.a0 = info.get("a0", Color.WHITE)
	t.a1 = info.get("a1", Color.WHITE)
	t.home_name = _clean(info.get("home_name", home))
	t.away_name = _clean(info.get("away_name", away))
	t.venue = _clean(info.get("venue", ""))
	t.logo_h = _load_logo(LOGO_DIR + home + ".png")
	t.logo_a = _load_logo(LOGO_DIR + away + ".png")
	t.logo_p = _load_logo(PSL_LOGO)
	for k in CELLS:
		var r := Rect2i((k % COLS) * CELL.x, (k / COLS) * CELL.y, CELL.x, CELL.y)
		_panel(img, k, r, t)
	_board_league(img, Rect2i(0, BOARD_Y, BOARD.x, BOARD.y), t)
	_board_match(img, Rect2i(BOARD.x, BOARD_Y, BOARD.x, BOARD.y), t)
	for i in 8:
		_banner(img, i, Rect2i(i * BANNER.x, BANNER_Y, BANNER.x, BANNER.y), t)
	_plates(img, t)
	_mural(img, Rect2i(0, MURAL_Y, MURAL.x, MURAL.y), t.home_name, t.c0, t.a0, t.logo_h)
	_mural(img, Rect2i(MURAL.x, MURAL_Y, MURAL.x, MURAL.y), t.away_name, t.c1, t.a1, t.logo_a)
	_signs(img, t)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


class _Theme:
	var home := ""
	var away := ""
	var c0 := Color.WHITE
	var c1 := Color.WHITE
	var a0 := Color.WHITE
	var a1 := Color.WHITE
	var home_name := ""
	var away_name := ""
	var venue := ""
	var logo_h: Image
	var logo_a: Image
	var logo_p: Image


static func _clean(s: String) -> String:
	var out := ""
	for ch in s.to_upper():
		out += ch if GLYPHS.has(ch) else " "
	return out.strip_edges()


static func _load_logo(path: String) -> Image:
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var im := tex.get_image()
	if im == null:
		return null
	if im.is_compressed():
		im.decompress()
	im.convert(Image.FORMAT_RGBA8)
	return im


## Fits `logo` into `box` (aspect kept, centred) with alpha blending.
static func _blit(img: Image, logo: Image, box: Rect2i) -> void:
	if logo == null or box.size.x < 2 or box.size.y < 2:
		return
	var sc := minf(float(box.size.x) / logo.get_width(), float(box.size.y) / logo.get_height())
	var w := maxi(1, int(logo.get_width() * sc))
	var h := maxi(1, int(logo.get_height() * sc))
	var l := logo.duplicate() as Image
	l.resize(w, h, Image.INTERPOLATE_LANCZOS)
	img.blend_rect(l, Rect2i(0, 0, w, h), box.position + (box.size - Vector2i(w, h)) / 2)


## Two-line text: the name split at its last space, each line sized to fit.
static func _name_lines(img: Image, name: String, box: Rect2i, col: Color, shadow: Color) -> void:
	var sp := name.rfind(" ")
	if sp < 0:
		_text(img, name, box, col, shadow)
		return
	var h2 := box.size.y / 2
	_text(img, name.substr(0, sp), Rect2i(box.position, Vector2i(box.size.x, h2 - 2)), col, shadow)
	_text(img, name.substr(sp + 1), Rect2i(box.position + Vector2i(0, h2 + 2), Vector2i(box.size.x, h2 - 2)), col, shadow)


static func _contrast(bg: Color) -> Color:
	return Color.WHITE if bg.get_luminance() < 0.55 else Color(0.08, 0.08, 0.1)


## UV rectangle of ad cell `k` (0..31), inset by a texel and a half so mip bleed stays inside the cell's dark frame.
static func cell_uv(k: int) -> Rect2:
	var c := Vector2((k % COLS) * CELL.x, (k / COLS) * CELL.y)
	return _uv(Rect2(c + Vector2(1.5, 1.5), Vector2(CELL) - Vector2(3, 3)))


## 0 = league board, 1 = matchup board.
static func board_uv(k: int) -> Rect2:
	return _uv(Rect2(Vector2(k * BOARD.x + 1.5, BOARD_Y + 1.5), Vector2(BOARD) - Vector2(3, 3)))


static func banner_uv(i: int) -> Rect2:
	return _uv(Rect2(Vector2(i * BANNER.x + 1.5, BANNER_Y + 1.5), Vector2(BANNER) - Vector2(3, 3)))


## 0 venue name, 1 home name, 2 away name.
static func plate_uv(i: int) -> Rect2:
	return _uv(Rect2(Vector2((i % 2) * PLATE.x + 1.5, PLATE_Y + (i / 2) * PLATE.y + 1.5), Vector2(PLATE) - Vector2(3, 3)))


## 0 home mural, 1 away mural.
static func mural_uv(i: int) -> Rect2:
	return _uv(Rect2(Vector2(i * MURAL.x + 1.5, MURAL_Y + 1.5), Vector2(MURAL) - Vector2(3, 3)))


## Crowd sign cell `i` (0..15): its uv rectangle (origin plus the cell size).
static func sign_uv(i: int) -> Rect2:
	return _uv(Rect2(Vector2(i * SIGN.x + 1.0, SIGN_Y + 1.0), Vector2(SIGN) - Vector2(2, 2)))


static func _uv(r: Rect2) -> Rect2:
	return Rect2(r.position / Vector2(ATLAS), r.size / Vector2(ATLAS))


## Cell indices: 0 league, 1 home, 2 away, 3 league alt; the rest sponsors.
static func sponsor_cell(n: int) -> int:
	return 4 + posmod(n, CELLS - 4)


static func _panel(img: Image, k: int, r: Rect2i, t: _Theme) -> void:
	var bg: Color
	var fg: Color
	var acc: Color
	var text: String
	var logo: Image = null
	if k == 0 or k == 3:
		bg = LEAGUE_NAVY if k == 0 else LEAGUE_ORANGE
		fg = Color.WHITE if k == 0 else LEAGUE_NAVY
		acc = LEAGUE_ORANGE if k == 0 else LEAGUE_NAVY
		text = "PSL" if k == 0 else "PRO SQUAD LEAGUE"
		logo = t.logo_p
	elif k == 1 or k == 2:
		var tc := t.c0 if k == 1 else t.c1
		bg = tc
		fg = _contrast(tc)
		acc = t.a0 if k == 1 else t.a1
		text = (t.home if k == 1 else t.away)
		if text == "":
			text = "HOME" if k == 1 else "AWAY"
		logo = t.logo_h if k == 1 else t.logo_a
	else:
		# Sponsors (invented) re-themed in the home colours: every third in the main colour, every third dark with the
		# main colour as the accent, the rest as authored.
		var s: Array = SPONSORS[(k - 4) % SPONSORS.size()]
		text = s[0]
		bg = s[1]
		fg = s[2]
		acc = s[3]
		match (k - 4) % 3:
			0:
				bg = t.c0
				fg = _contrast(bg)
				acc = t.a0
			1:
				bg = Color(0.09, 0.1, 0.14)
				fg = Color.WHITE
				acc = t.c0.lightened(0.15)
	img.fill_rect(r, bg)
	var motif := k % 4
	var inner := Rect2i(r.position + Vector2i(3, 3), r.size - Vector2i(6, 6))
	match motif:
		0:   # diagonal stripes on the right
			for i in 6:
				var x0 := inner.position.x + inner.size.x - 90 + i * 16
				for y in inner.size.y:
					var xs := x0 + (inner.size.y - y) / 2
					if xs > inner.position.x + inner.size.x - 4:
						continue
					img.fill_rect(Rect2i(xs, inner.position.y + y, mini(7, inner.position.x + inner.size.x - xs), 1), acc if i % 2 == 0 else bg.lerp(acc, 0.35))
		1:   # chevrons on the left
			for i in 3:
				var cx := inner.position.x + 6 + i * 14
				for y in inner.size.y:
					var off: int = absi(y - inner.size.y / 2) / 2
					img.fill_rect(Rect2i(cx + off, inner.position.y + y, 7, 1), acc.lerp(bg, 0.25 * i))
		2:   # bars top and bottom
			img.fill_rect(Rect2i(inner.position.x, inner.position.y, inner.size.x, 6), acc)
			img.fill_rect(Rect2i(inner.position.x, inner.end.y - 6, inner.size.x, 6), acc)
		3:   # corner blocks
			img.fill_rect(Rect2i(inner.position.x, inner.position.y, 22, inner.size.y), acc)
			img.fill_rect(Rect2i(inner.end.x - 22, inner.position.y, 22, inner.size.y), acc)
	if logo != null:
		var lb := Rect2i(inner.position + Vector2i(8, 4), Vector2i(inner.size.y - 8, inner.size.y - 8))
		img.fill_rect(lb, bg.darkened(0.25))
		_blit(img, logo, lb.grow(-2))
		var tr2 := Rect2i(lb.end.x + 12, inner.position.y + 12, inner.end.x - lb.end.x - 36, inner.size.y - 24)
		_text(img, text, tr2, fg, bg.darkened(0.45))
	else:
		var tr := Rect2i(inner.position + Vector2i(30, 12), inner.size - Vector2i(60, 24))
		_text(img, text, tr, fg, bg.darkened(0.45))
	_frame(img, r)


static func _board_league(img: Image, r: Rect2i, t: _Theme) -> void:
	img.fill_rect(r, LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x, r.position.y + 10, r.size.x, 14), LEAGUE_ORANGE)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 24, r.size.x, 14), LEAGUE_ORANGE)
	for i in 14:   # chevron strip
		img.fill_rect(Rect2i(r.position.x + 20 + i * 34, r.position.y + 30, 14, 6), LEAGUE_ORANGE.darkened(0.35))
	_blit(img, t.logo_p, Rect2i(r.position.x + 24, r.position.y + 28, 130, 136))
	_text(img, "PRO SQUAD", Rect2i(r.position.x + 170, r.position.y + 42, r.size.x - 200, 52), Color.WHITE, Color(0, 0, 0, 0.6))
	_text(img, "LEAGUE", Rect2i(r.position.x + 210, r.position.y + 100, r.size.x - 250, 52), LEAGUE_ORANGE, Color(0, 0, 0, 0.6))
	_frame(img, r)


static func _board_match(img: Image, r: Rect2i, t: _Theme) -> void:
	var home := t.home
	var away := t.away
	var c0 := t.c0
	var c1 := t.c1
	var hw := r.size.x / 2
	img.fill_rect(Rect2i(r.position.x, r.position.y, hw, r.size.y), c0.darkened(0.15))
	img.fill_rect(Rect2i(r.position.x + hw, r.position.y, hw, r.size.y), c1.darkened(0.15))
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 16), LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 16, r.size.x, 16), LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x + hw - 40, r.position.y + 16, 80, r.size.y - 32), LEAGUE_NAVY)
	var h := home if home != "" else "HOME"
	var a := away if away != "" else "AWAY"
	_blit(img, t.logo_h, Rect2i(r.position.x + 12, r.position.y + 24, 84, 84))
	_blit(img, t.logo_a, Rect2i(r.end.x - 96, r.position.y + 24, 84, 84))
	_text(img, h, Rect2i(r.position.x + 100, r.position.y + 50, hw - 150, r.size.y - 110), Color.WHITE, Color(0, 0, 0, 0.5))
	_text(img, a, Rect2i(r.position.x + hw + 50, r.position.y + 50, hw - 150, r.size.y - 110), Color.WHITE, Color(0, 0, 0, 0.5))
	_text(img, "VS", Rect2i(r.position.x + hw - 32, r.position.y + 70, 64, 52), LEAGUE_ORANGE, Color(0, 0, 0, 0.5))
	_frame(img, r)


static func _banner(img: Image, i: int, r: Rect2i, t: _Theme) -> void:
	# 0 home, 1 home dark, 2 away, 3 away dark, 4 league, 5 home abbreviation, 6 / 7 spare.
	var home := i == 0 or i == 1 or i == 5 or i == 6
	var c: Color = t.c0 if home else t.c1
	var ac: Color = t.a0 if home else t.a1
	var logo: Image = t.logo_h if home else t.logo_a
	var name: String = t.home_name if home else t.away_name
	var abbr: String = t.home if home else t.away
	var bg := c
	if i == 1 or i == 3:
		bg = Color(0.08, 0.09, 0.13)
	elif i == 4:
		bg = LEAGUE_NAVY
		logo = t.logo_p
		name = "PRO SQUAD LEAGUE"
		abbr = "PSL"
		ac = LEAGUE_ORANGE
	elif i == 7:
		bg = c.darkened(0.3)
	for y in r.size.y:
		img.fill_rect(Rect2i(r.position.x, r.position.y + y, r.size.x, 1), bg.lerp(bg.darkened(0.4), float(y) / r.size.y))
	var stripe: Color = c if (i == 1 or i == 3) else ac
	img.fill_rect(Rect2i(r.position.x, r.position.y, 8, r.size.y), stripe)
	img.fill_rect(Rect2i(r.end.x - 8, r.position.y, 8, r.size.y), stripe)
	img.fill_rect(Rect2i(r.position.x + 8, r.position.y + 6, r.size.x - 16, 6), stripe)
	var fg := Color.WHITE if bg.get_luminance() < 0.6 else Color(0.08, 0.08, 0.1)
	if i == 5:
		_text(img, abbr, Rect2i(r.position.x + 14, r.position.y + 60, r.size.x - 28, 70), fg, bg.darkened(0.6))
		_blit(img, logo, Rect2i(r.position.x + 20, r.position.y + 150, r.size.x - 40, r.size.x - 40))
	else:
		_blit(img, logo, Rect2i(r.position.x + 12, r.position.y + 22, r.size.x - 24, r.size.x - 24))
		_name_lines(img, name, Rect2i(r.position.x + 12, r.position.y + 156, r.size.x - 24, 84), fg, bg.darkened(0.6))
		_text(img, abbr, Rect2i(r.position.x + 24, r.position.y + 250, r.size.x - 48, 40), stripe, bg.darkened(0.6))
	_frame(img, r)


static func _plates(img: Image, t: _Theme) -> void:
	# 0 venue name, 1 home name, 2 away name.
	var specs := [[t.venue if t.venue != "" else "ARENA", Color(0.07, 0.08, 0.12), Color.WHITE, LEAGUE_ORANGE],
		[t.home_name, t.c0, _contrast(t.c0), t.a0], [t.away_name, t.c1, _contrast(t.c1), t.a1]]
	for i in 3:
		var r := Rect2i((i % 2) * PLATE.x, PLATE_Y + (i / 2) * PLATE.y, PLATE.x, PLATE.y)
		var sp: Array = specs[i]
		img.fill_rect(r, sp[1])
		img.fill_rect(Rect2i(r.position.x, r.position.y + 4, r.size.x, 5), sp[3])
		img.fill_rect(Rect2i(r.position.x, r.end.y - 9, r.size.x, 5), sp[3])
		_text(img, sp[0], Rect2i(r.position + Vector2i(16, 12), r.size - Vector2i(32, 24)), sp[2], (sp[1] as Color).darkened(0.5))
		_frame(img, r)


static func _mural(img: Image, r: Rect2i, name: String, c: Color, ac: Color, logo: Image) -> void:
	for y in r.size.y:
		img.fill_rect(Rect2i(r.position.x, r.position.y + y, r.size.x, 1), c.lerp(c.darkened(0.55), float(y) / r.size.y))
	for i in 9:
		img.fill_rect(Rect2i(r.position.x + 230 + i * 30, r.position.y, 12, r.size.y), c.lerp(ac, 0.25))
	img.fill_rect(Rect2i(r.position.x, r.end.y - 16, r.size.x, 16), ac)
	_blit(img, logo, Rect2i(r.position.x + 14, r.position.y + 10, 168, 166))
	_name_lines(img, name, Rect2i(r.position.x + 196, r.position.y + 18, r.size.x - 210, 140), _contrast(c), c.darkened(0.7))
	_frame(img, r)


static func _signs(img: Image, t: _Theme) -> void:
	var cells := [
		[t.c0, t.logo_h, ""], [Color(0.95, 0.95, 0.96), t.logo_h, ""], [t.c0, null, t.home], [Color(0.08, 0.09, 0.13), null, t.home],
		[t.c1, t.logo_a, ""], [Color(0.95, 0.95, 0.96), t.logo_a, ""], [t.c1, null, t.away], [Color(0.92, 0.9, 0.85), null, t.away],
		[LEAGUE_NAVY, t.logo_p, ""], [t.c0, null, "GO"], [t.c1, null, "GO"], [LEAGUE_ORANGE, null, "PSL"],
		[t.c0.lightened(0.3), t.logo_h, ""], [t.c1.lightened(0.3), t.logo_a, ""], [Color(0.1, 0.1, 0.12), t.logo_p, ""], [Color.WHITE, null, ""]]
	for i in 16:
		var r := Rect2i(i * SIGN.x, SIGN_Y, SIGN.x, SIGN.y)
		var c: Color = cells[i][0]
		img.fill_rect(r, c)
		if i < 15:
			img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 3), c.darkened(0.3))
			img.fill_rect(Rect2i(r.position.x, r.end.y - 3, r.size.x, 3), c.darkened(0.3))
		var lg: Image = cells[i][1]
		var tx: String = cells[i][2]
		if lg != null:
			_blit(img, lg, r.grow(-5))
		elif tx != "":
			_text(img, tx, Rect2i(r.position + Vector2i(5, 9), r.size - Vector2i(10, 18)), _contrast(c), c.darkened(0.5))


static func _frame(img: Image, r: Rect2i) -> void:
	var fr := Color(0.03, 0.03, 0.04)
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 3), fr)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 3, r.size.x, 3), fr)
	img.fill_rect(Rect2i(r.position.x, r.position.y, 3, r.size.y), fr)
	img.fill_rect(Rect2i(r.end.x - 3, r.position.y, 3, r.size.y), fr)


## Draws `text` centred in `box` with the largest whole-pixel scale that fits, with a drop shadow.
static func _text(img: Image, text: String, box: Rect2i, col: Color, shadow: Color) -> void:
	var n := text.length()
	if n == 0:
		return
	var s := maxi(1, mini(box.size.y / 7, box.size.x / (n * 6 - 1)))
	var w := (n * 6 - 1) * s
	var x0 := box.position.x + (box.size.x - w) / 2
	var y0 := box.position.y + (box.size.y - 7 * s) / 2
	var sh := maxi(1, s / 3)
	for pass_i in 2:
		var o := sh if pass_i == 0 else 0
		var c := shadow if pass_i == 0 else col
		for ci in n:
			var g: Array = GLYPHS.get(text[ci], GLYPHS[" "])
			for row in 7:
				var bits: int = g[row]
				for col_i in 5:
					if bits & (16 >> col_i):
						img.fill_rect(Rect2i(x0 + (ci * 6 + col_i) * s + o, y0 + row * s + o, s, s), c)
