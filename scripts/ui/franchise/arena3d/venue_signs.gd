class_name VenueSigns
extends RefCounted
## One procedural sign atlas for the venue: 32 ad-hoarding panels (4 x 8 cells of 256 x 72) plus two scoreboard
## faces (512 x 192): the league board and the matchup board. Text is drawn from a 5x7 pixel font, so there is no
## font dependency and no real brand anywhere: every sponsor below is invented. Team panels use the team kits' colours.

const CELL := Vector2i(256, 72)
const COLS := 4
const ROWS := 8
const BOARD := Vector2i(512, 192)
const ATLAS := Vector2i(1024, 768)
const BOARD_Y := 576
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


## Builds the atlas texture. Team abbreviations and colours go on the home / away panels and the matchup board.
static func build(home: String, away: String, c0: Color, c1: Color) -> ImageTexture:
	var img := Image.create(ATLAS.x, ATLAS.y, true, Image.FORMAT_RGBA8)
	img.fill(Color(0.05, 0.05, 0.06))
	for k in CELLS:
		var r := Rect2i((k % COLS) * CELL.x, (k / COLS) * CELL.y, CELL.x, CELL.y)
		_panel(img, k, r, home, away, c0, c1)
	_board_league(img, Rect2i(0, BOARD_Y, BOARD.x, BOARD.y))
	_board_match(img, Rect2i(BOARD.x, BOARD_Y, BOARD.x, BOARD.y), home, away, c0, c1)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## UV rectangle of ad cell `k` (0..31), inset by a texel and a half so mip bleed stays inside the cell's dark frame.
static func cell_uv(k: int) -> Rect2:
	var c := Vector2((k % COLS) * CELL.x, (k / COLS) * CELL.y)
	return _uv(Rect2(c + Vector2(1.5, 1.5), Vector2(CELL) - Vector2(3, 3)))


## 0 = league board, 1 = matchup board.
static func board_uv(k: int) -> Rect2:
	return _uv(Rect2(Vector2(k * BOARD.x + 1.5, BOARD_Y + 1.5), Vector2(BOARD) - Vector2(3, 3)))


static func _uv(r: Rect2) -> Rect2:
	return Rect2(r.position / Vector2(ATLAS), r.size / Vector2(ATLAS))


## Cell indices: 0 league, 1 home, 2 away, 3 league alt; the rest sponsors.
static func sponsor_cell(n: int) -> int:
	return 4 + posmod(n, CELLS - 4)


static func _panel(img: Image, k: int, r: Rect2i, home: String, away: String, c0: Color, c1: Color) -> void:
	var bg: Color
	var fg: Color
	var acc: Color
	var text: String
	if k == 0 or k == 3:
		bg = LEAGUE_NAVY if k == 0 else LEAGUE_ORANGE
		fg = Color.WHITE if k == 0 else LEAGUE_NAVY
		acc = LEAGUE_ORANGE if k == 0 else LEAGUE_NAVY
		text = "PSL" if k == 0 else "PRO SQUAD LEAGUE"
	elif k == 1 or k == 2:
		var tc := c0 if k == 1 else c1
		bg = tc
		fg = Color.WHITE if tc.get_luminance() < 0.6 else Color(0.08, 0.08, 0.1)
		acc = fg
		text = (home if k == 1 else away)
		if text == "":
			text = "HOME" if k == 1 else "AWAY"
	else:
		var s: Array = SPONSORS[(k - 4) % SPONSORS.size()]
		text = s[0]
		bg = s[1]
		fg = s[2]
		acc = s[3]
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
	var tr := Rect2i(inner.position + Vector2i(30, 12), inner.size - Vector2i(60, 24))
	_text(img, text, tr, fg, bg.darkened(0.45))
	# Dark frame so mip bleed between cells stays dark.
	var fr := Color(0.04, 0.04, 0.05)
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 3), fr)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 3, r.size.x, 3), fr)
	img.fill_rect(Rect2i(r.position.x, r.position.y, 3, r.size.y), fr)
	img.fill_rect(Rect2i(r.end.x - 3, r.position.y, 3, r.size.y), fr)


static func _board_league(img: Image, r: Rect2i) -> void:
	img.fill_rect(r, LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x, r.position.y + 10, r.size.x, 14), LEAGUE_ORANGE)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 24, r.size.x, 14), LEAGUE_ORANGE)
	for i in 14:   # chevron strip
		img.fill_rect(Rect2i(r.position.x + 20 + i * 34, r.position.y + 30, 14, 6), LEAGUE_ORANGE.darkened(0.35))
	_text(img, "PRO SQUAD", Rect2i(r.position.x + 30, r.position.y + 42, r.size.x - 60, 52), Color.WHITE, Color(0, 0, 0, 0.6))
	_text(img, "LEAGUE", Rect2i(r.position.x + 90, r.position.y + 100, r.size.x - 180, 52), LEAGUE_ORANGE, Color(0, 0, 0, 0.6))
	_frame(img, r)


static func _board_match(img: Image, r: Rect2i, home: String, away: String, c0: Color, c1: Color) -> void:
	var hw := r.size.x / 2
	img.fill_rect(Rect2i(r.position.x, r.position.y, hw, r.size.y), c0.darkened(0.15))
	img.fill_rect(Rect2i(r.position.x + hw, r.position.y, hw, r.size.y), c1.darkened(0.15))
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 16), LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 16, r.size.x, 16), LEAGUE_NAVY)
	img.fill_rect(Rect2i(r.position.x + hw - 40, r.position.y + 16, 80, r.size.y - 32), LEAGUE_NAVY)
	var h := home if home != "" else "HOME"
	var a := away if away != "" else "AWAY"
	_text(img, h, Rect2i(r.position.x + 20, r.position.y + 40, hw - 70, r.size.y - 80), Color.WHITE, Color(0, 0, 0, 0.5))
	_text(img, a, Rect2i(r.position.x + hw + 50, r.position.y + 40, hw - 70, r.size.y - 80), Color.WHITE, Color(0, 0, 0, 0.5))
	_text(img, "VS", Rect2i(r.position.x + hw - 32, r.position.y + 70, 64, 52), LEAGUE_ORANGE, Color(0, 0, 0, 0.5))
	_frame(img, r)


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
