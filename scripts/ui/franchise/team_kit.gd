class_name TeamKit
extends RefCounted
## Match-day kit colours for the 3D viewer. HOME wears its primary colour (`Team.color`) as the main kit with the
## secondary (`Team.color2`) as trim; AWAY wears the secondary as the main kit with the primary as trim. One
## colour per team is then used everywhere in the viewer (soldiers, scorebug, rosters, feed, tracers, hill) by
## publishing it through `UiKit.team_accent`, which `UiKit.accent_of` honours.
##
## CLASH RULE: the two main kits must differ by CIELAB delta-E (CIE76) >= MIN_DELTA_E (30, "clearly different
## at a glance"; ~2.3 is just noticeable). Home never changes. If away's default main (color2) is too close to
## home's main it tries, in order: away's other colour (kits swapped), then lighter and darker variants of both of
## away's colours; the first candidate that clears the threshold wins, otherwise the one that is furthest from
## home. Trim is the team's other colour, replaced by white or near-black if it would vanish against the main.

const MIN_DELTA_E := 30.0
const MIN_TRIM_DELTA_E := 22.0


## [{main: Color, trim: Color}, {main, trim}] for [home, away].
static func outfits(home: Team, away: Team) -> Array:
	var h_main := kit(home.color)
	var h_trim := _trim(h_main, kit(home.color2))
	var a_main := kit(away.color2)
	var a_alt := kit(away.color)
	if delta_e(h_main, a_main) < MIN_DELTA_E:
		var best := a_main
		var best_d := delta_e(h_main, a_main)
		var cands: Array[Color] = [a_alt]
		for base in [a_main, a_alt]:
			cands.append(_shift(base, 0.35))
			cands.append(_shift(base, -0.4))
		for c in cands:
			var d := delta_e(h_main, c)
			if d > best_d:
				best = c
				best_d = d
			if d >= MIN_DELTA_E:
				best = c
				break
		a_main = best
	var a_other := kit(away.color) if a_main.is_equal_approx(kit(away.color2)) else kit(away.color2)
	return [{"main": h_main, "trim": h_trim}, {"main": a_main, "trim": _trim(a_main, a_other)}]


## A team colour made readable on dark panels while keeping its hue: floors on saturation and value, greys and
## near-blacks lifted to a mid grey.
static func kit(c: Color) -> Color:
	if c.s < 0.12:
		return Color.from_hsv(0.0, 0.0, clampf(c.v, 0.4, 0.95))
	return Color.from_hsv(c.h, clampf(c.s, 0.45, 0.95), clampf(c.v, 0.55, 1.0))


## The kit colour for text and bars on dark HUD panels: the same hue, lifted until its CIELAB lightness is at least
## MIN_UI_L. Bright kits come back unchanged, so only dark kits (browns, deep blues) look lighter in the HUD than on
## the soldiers.
const MIN_UI_L := 62.0

static func ui_colour(main: Color) -> Color:
	var c := main
	for i in 12:
		if _lab(c).x >= MIN_UI_L:
			break
		c = c.lerp(Color.WHITE, 0.12)
	return c


## Lighter (amount > 0) or darker (< 0) variant of a colour.
static func _shift(c: Color, amount: float) -> Color:
	if amount > 0.0:
		return Color.from_hsv(c.h, c.s * (1.0 - amount * 0.8), minf(1.0, c.v + amount))
	return Color.from_hsv(c.h, c.s, maxf(0.18, c.v * (1.0 + amount * 1.4)))


static func _trim(main: Color, want: Color) -> Color:
	if delta_e(main, want) >= MIN_TRIM_DELTA_E:
		return want
	return Color(0.95, 0.95, 0.97) if main.get_luminance() < 0.5 else Color(0.12, 0.13, 0.16)


## CIE76 colour difference in CIELAB (D65), perceptual enough to tell "same blue" from "different blue".
static func delta_e(a: Color, b: Color) -> float:
	var la := _lab(a)
	var lb := _lab(b)
	return la.distance_to(lb)


static func _lab(c: Color) -> Vector3:
	var r := _lin(c.r)
	var g := _lin(c.g)
	var bl := _lin(c.b)
	var x := (0.4124 * r + 0.3576 * g + 0.1805 * bl) / 0.95047
	var y := 0.2126 * r + 0.7152 * g + 0.0722 * bl
	var z := (0.0193 * r + 0.1192 * g + 0.9505 * bl) / 1.08883
	var fx := _f(x)
	var fy := _f(y)
	var fz := _f(z)
	return Vector3(116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))


static func _lin(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)


static func _f(t: float) -> float:
	return pow(t, 1.0 / 3.0) if t > 0.008856 else 7.787 * t + 16.0 / 116.0
