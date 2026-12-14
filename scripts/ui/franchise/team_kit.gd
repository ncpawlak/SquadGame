class_name TeamKit
extends RefCounted
## Match-day kit colours for the 3D viewer. HOME wears its primary colour (`Team.color`) as the main kit with the
## secondary (`Team.color2`) as trim; AWAY wears the secondary as the main kit with the primary as trim. One
## colour per team is then used everywhere in the viewer (soldiers, scorebug, rosters, feed, tracers, hill) by
## publishing it through `UiKit.team_accent`, which `UiKit.accent_of` honours.
##
## CLASH RULE: the two main kits must differ by CIELAB delta-E (CIE76) >= MIN_DELTA_E (30, "clearly different
## at a glance"; ~2.3 is just noticeable) AND by CIELAB lightness L* >= MIN_DELTA_L (28), so a matchup reads as one
## light kit against one dark kit. Home never changes. Away tries, in order: its secondary (color2); that colour
## pushed lighter or darker with its hue kept (away from home's lightness first); its primary; the primary pushed
## likewise. The first candidate that passes both rules wins, otherwise the closest one. Trim is the team's other
## colour, replaced by white or near-black if it would vanish against the main.

## Base layer (trousers, undersuit sleeves, gloves, belt): off-black for HOME, off-white for AWAY, so the two sides also
## read apart by their lower half. Slightly lifted so black keeps shape in shadow and white does not blow out.
const BASE_HOME := Color(0.15, 0.15, 0.17)
const BASE_AWAY := Color(0.86, 0.87, 0.89)
const MIN_DELTA_E := 30.0
const MIN_TRIM_DELTA_E := 22.0
const MIN_DELTA_L := 28.0
## Rings are tiny on screen, so two rings must be further apart than two kits.
const RING_MIN_DELTA_E := 45.0

## OUTFIT PICK (the Matchup screen): per team, AUTO (the clash rule above) or a forced main kit: the team's primary,
## its secondary, black or white. Black and white take whichever team colour stands out more on them as trim.
## Purely visual: the sim never reads it, so results do not change.
enum Style { AUTO, PRIMARY, SECONDARY, BLACK, WHITE }
const STYLE_NAMES := ["Auto", "Primary", "Secondary", "Black", "White"]
const BLACK_MAIN := Color(0.11, 0.11, 0.12)
const WHITE_MAIN := Color(0.92, 0.92, 0.94)
## The picks for the match being launched, team abbrev -> Style; set by the hub just before Watch / Play and cleared
## when that match ends, so every 3D caller of `outfits` (viewer, first-person match, intro) honours it unchanged.
static var choice := {}


## One team's kit in a forced style (AUTO gives the no-opponent default, as `team_kit`).
static func kit_for(t: Team, style: int, away := false) -> Dictionary:
	var p := kit(t.color)
	var s := kit(t.color2)
	var main: Color
	var want: Color
	match style:
		Style.PRIMARY:
			main = p
			want = s
		Style.SECONDARY:
			main = s
			want = p
		Style.BLACK, Style.WHITE:
			main = BLACK_MAIN if style == Style.BLACK else WHITE_MAIN
			want = p if delta_e(main, p) >= delta_e(main, s) else s
		_:
			return team_kit(t, away)
	return {"main": main, "trim": _trim(main, want), "base": BASE_AWAY if away else BASE_HOME}


## True when two kits' main colours fail the clash rule (too alike to tell apart at a glance).
static func clashes(a: Dictionary, b: Dictionary) -> bool:
	return not _clear(a["main"], b["main"])


## [{main: Color, trim: Color, base: Color}, {...}] for [home, away]: the automatic kits, with any team in `choice`
## wearing its picked style instead.
static func outfits(home: Team, away: Team) -> Array:
	return picked_outfits(home, away, choice)


## As `outfits`, with `picks` (team abbrev -> Style) in place of `choice`: what the Matchup screen previews.
static func picked_outfits(home: Team, away: Team, picks: Dictionary) -> Array:
	var kits := auto_outfits(home, away)
	var hs: int = picks.get(home.abbrev, Style.AUTO)
	var as_: int = picks.get(away.abbrev, Style.AUTO)
	if hs != Style.AUTO:
		kits[0] = kit_for(home, hs, false)
	if as_ != Style.AUTO:
		kits[1] = kit_for(away, as_, true)
	return kits


## The automatic kits [home, away] by the clash rule, ignoring `choice`.
static func auto_outfits(home: Team, away: Team) -> Array:
	var h_main := kit(home.color)
	var h_trim := _trim(h_main, kit(home.color2))
	var a_default := kit(away.color2)
	var a_alt := kit(away.color)
	# Candidates in order: away's secondary; the same hue pushed lighter/darker; the primary; that pushed likewise.
	var cands: Array[Color] = [a_default, _gap_variant(a_default, h_main), a_alt, _gap_variant(a_alt, h_main)]
	var a_main := a_default
	var from_alt := false
	var best := -1.0
	for i in cands.size():
		var c := cands[i]
		if _clear(h_main, c):
			a_main = c
			from_alt = i >= 2
			break
		var score := minf(delta_e(h_main, c) / MIN_DELTA_E, absf(_lab(h_main).x - _lab(c).x) / MIN_DELTA_L)
		if score > best:  # nothing may pass: keep the closest
			best = score
			a_main = c
			from_alt = i >= 2
	var a_other := kit(away.color2) if from_alt else kit(away.color)
	return [{"main": h_main, "trim": h_trim, "base": BASE_HOME}, {"main": a_main, "trim": _trim(a_main, a_other), "base": BASE_AWAY}]


## One team's kit with no opponent to dodge: home wears the primary, away the secondary (what `outfits` gives away when
## nothing clashes). For previews such as the Outfit Lab.
static func team_kit(t: Team, away := false) -> Dictionary:
	var main := kit(t.color2 if away else t.color)
	var other := kit(t.color if away else t.color2)
	return {"main": main, "trim": _trim(main, other), "base": BASE_AWAY if away else BASE_HOME}


## Ground-ring colours [home, away]: the main kit, lifted for dark floors, unless the main is a washed-out grey or white
## (saturation < 0.25) and the trim is vivid, in which case the trim colour carries the team on the ring so the
## rings are not all grey. If the two rings would look alike (delta-E < RING_MIN_DELTA_E) one team falls back to its main kit,
## home first.
## A ring colour that stays saturated: raise value (not white) until the colour is bright enough to show on dark floors.
static func ring_tone(c: Color) -> Color:
	var v := c
	for i in 10:
		if _lab(v).x >= 52.0 or v.v >= 1.0:
			break
		v = Color.from_hsv(v.h, v.s, minf(1.0, v.v + 0.07))
	return v


static func ring_colours(kits: Array) -> Array:
	var opts: Array = []   # per team: [preferred, alternative]
	for k in kits:
		var main: Color = k["main"]
		var trim: Color = k["trim"]
		var m := ring_tone(main)
		opts.append([ring_tone(trim), m] if main.s < 0.25 and trim.s >= 0.4 else [m, m])
	# both preferred; else home on its main kit; else away on its main kit; else both mains
	for combo in [[0, 0], [1, 0], [0, 1], [1, 1]]:
		var h: Color = opts[0][combo[0]]
		var a: Color = opts[1][combo[1]]
		if delta_e(h, a) >= RING_MIN_DELTA_E:
			return [h, a]
	return [opts[0][1], opts[1][1]]


static func _clear(home_main: Color, c: Color) -> bool:
	return delta_e(home_main, c) >= MIN_DELTA_E and absf(_lab(home_main).x - _lab(c).x) >= MIN_DELTA_L


## `c` with its hue kept and its lightness pushed away from home's until both rules pass (tries the direction that
## widens the gap first, then the other); returns the closest it got if neither works.
static func _gap_variant(c: Color, home_main: Color) -> Color:
	var hl := _lab(home_main).x
	var order := [-1, 1] if hl >= 50.0 else [1, -1]
	var best := c
	var best_gap := absf(_lab(c).x - hl)
	for dir in order:
		var v := c
		for i in 16:
			v = Color.from_hsv(v.h, v.s * (0.93 if dir > 0 else 1.0), minf(1.0, v.v + 0.07) if dir > 0 else maxf(0.14, v.v * 0.88))
			if _clear(home_main, v):
				return v
			var gap := absf(_lab(v).x - hl)
			if gap > best_gap:
				best_gap = gap
				best = v
	return best


## A team colour made readable on dark panels while keeping its hue and saturation: only a floor on value, greys and
## near-blacks lifted to a mid grey.
static func kit(c: Color) -> Color:
	if c.s < 0.12:
		return Color.from_hsv(0.0, 0.0, clampf(c.v, 0.4, 0.95))
	return Color.from_hsv(c.h, minf(c.s, 0.95), clampf(c.v, 0.55, 1.0))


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
