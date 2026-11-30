class_name IntroStarView
extends RefCounted
## The broadcast graphics of the intro's star spotlight (the 3D scene is IntroSpotlight). Drawn through the intro's own
## canvas front on its 1600x900 design stage, inside the 8% safe rect like every other beat: the soldier stands in the
## middle of the picture, so the graphics sit to his left and right.
##
##   left : tag chip (PLAYER TO WATCH / STAR OF THE NIGHT), large portrait cutout, team logo, callsign, name, role
##   right: OVR and POT with dev stars, then 3 to 4 verified stat lines
##
## Staggered reveals with slanted wipes in the team colours; with reduced animations the text just fades in (no slides, no
## flash). Everything is data from IntroFacts.stars; nothing is computed or invented here.

const LEFT_X := 70.0
const RIGHT_X := 1040.0
const PANEL_W := 490.0
const PANEL_Y := 150.0
const PANEL_H := 610.0
const PORTRAIT := 250.0
const OUT_S := 0.3   # fade at the end of a window


## Portrait position in stage coordinates (top-left) and its slide-in.
static func portrait_rect() -> Rect2:
	return Rect2(LEFT_X + 44.0, PANEL_Y + 44.0, PORTRAIT, PORTRAIT)


static func _eo(x: float) -> float:
	return BroadcastIntro._ease_out(x)


static func _rp(t: float, t0: float, dur: float) -> float:
	return BroadcastIntro._ramp(t, t0, dur)


## 0..1 visibility of the whole overlay at local time `lt` of a window of `dur` seconds.
static func alpha(lt: float, dur: float) -> float:
	return _eo(_rp(lt, 0.0, 0.25)) * (1.0 - _eo(_rp(lt, dur - OUT_S, OUT_S)))


static func draw(it: BroadcastIntro, star: Dictionary, lt: float, dur: float, col: Color) -> void:
	var a := alpha(lt, dur)
	var reduced: bool = it.reduced
	var slide := 1.0 if not reduced else 0.0
	var team: Team = it.teams[int(star["team"])]
	# scrims behind the panels so the text reads on a bright floor or a bright sky
	_panel(it, LEFT_X, PANEL_Y, col, a * _eo(_rp(lt, 0.15, 0.45)), -(1.0 - _eo(_rp(lt, 0.15, 0.45))) * 200.0 * slide)
	_panel(it, RIGHT_X, PANEL_Y, col, a * _eo(_rp(lt, 0.3, 0.45)), (1.0 - _eo(_rp(lt, 0.3, 0.45))) * 200.0 * slide)
	_left(it, star, lt, a, col, team, slide)
	_right(it, star, lt, a, col, slide)


static func _panel(it: BroadcastIntro, x0: float, y0: float, col: Color, a: float, off: float) -> void:
	var x := x0 + off
	it._c.poly(it._para(x, x + PANEL_W, y0, y0 + PANEL_H, 22.0), Color(BroadcastIntro.NAVY, 0.8 * a))
	it._c.poly(it._para(x, x + 12.0, y0, y0 + PANEL_H, 22.0), Color(col, a))
	it._c.poly(it._para(x + 12.0, x + PANEL_W, y0, y0 + PANEL_H, 22.0), Color(col, 0.16 * a))


static func _left(it: BroadcastIntro, star: Dictionary, lt: float, a: float, col: Color, team: Team, slide: float) -> void:
	var x0 := LEFT_X
	# the tag chip rides above the panel: slanted amber wipe, then the text
	var tag := String(star["title"])
	var tw: float = UiKit.font_heavy.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x + 70.0
	var wipe := _eo(_rp(lt, 0.05, 0.4))
	it._c.poly(it._para(x0 + 20.0, x0 + 20.0 + tw * wipe, PANEL_Y - 62.0, PANEL_Y - 8.0, 12.0), Color(BroadcastIntro.AMBER, a))
	if wipe > 0.9:
		it._text(tag, Vector2(x0 + 20.0 + 32.0, PANEL_Y - 24.0), 34, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
	# portrait cutout and team logo
	var logo_r := Rect2(x0 + 320.0 + (1.0 - _eo(_rp(lt, 0.7, 0.4))) * 60.0 * slide, PANEL_Y + 60.0, 130.0, 130.0)
	it._logo(team.abbrev, logo_r, a * _eo(_rp(lt, 0.7, 0.4)))
	# callsign big, then the name, role and team
	var cs := String(star["tag"])
	var csz: int = it._fit(cs, PANEL_W - 70.0, 92, UiKit.font_heavy, 40)
	var ca: float = a * _eo(_rp(lt, 0.75, 0.4))
	var cx := x0 + 44.0 + (1.0 - _eo(_rp(lt, 0.75, 0.4))) * -80.0 * slide
	it._text(cs, Vector2(cx, PANEL_Y + 410.0), csz, Color(1, 1, 1, ca), UiKit.font_heavy)
	var bar := _eo(_rp(lt, 0.95, 0.45))
	it._c.poly(it._para(x0 + 44.0, x0 + 44.0 + 380.0 * bar, PANEL_Y + 428.0, PANEL_Y + 436.0, 8.0), Color(col.lightened(0.15), a))
	var na: float = a * _eo(_rp(lt, 1.05, 0.4))
	it._text(String(star["name"]).to_upper(), Vector2(x0 + 44.0, PANEL_Y + 488.0), it._fit(String(star["name"]).to_upper(), PANEL_W - 80.0, 38, UiKit.font_bold, 22), Color(0.88, 0.92, 0.98, na), UiKit.font_bold)
	var ra: float = a * _eo(_rp(lt, 1.2, 0.4))
	var role := String(star["role"]).to_upper()
	var sub := team.name.to_upper() if role == "" else "%s   -   %s" % [role, team.name.to_upper()]
	it._text(sub, Vector2(x0 + 44.0, PANEL_Y + 536.0), it._fit(sub, PANEL_W - 80.0, 26, UiKit.font_display, 18), Color(col.lightened(0.45), ra), UiKit.font_display)


static func _right(it: BroadcastIntro, star: Dictionary, lt: float, a: float, col: Color, slide: float) -> void:
	var x0 := RIGHT_X + 44.0
	# OVR, POT and the dev stars
	var oa: float = a * _eo(_rp(lt, 0.7, 0.4))
	var ovr := int(star["ovr"])
	var shown := int(round(float(ovr) * _eo(_rp(lt, 0.8, 0.7))))   # counts up to the real number
	it._text("OVR", Vector2(x0, PANEL_Y + 60.0), 24, Color(0.7, 0.76, 0.86, oa), UiKit.font_bold)
	it._text(str(shown), Vector2(x0, PANEL_Y + 168.0), 130, Color(UiKit.ovr_color(ovr), oa), UiKit.font_heavy)
	var px := x0 + 220.0
	it._text("POT", Vector2(px, PANEL_Y + 60.0), 24, Color(0.7, 0.76, 0.86, oa), UiKit.font_bold)
	it._text(String(star["pot"]), Vector2(px, PANEL_Y + 130.0), 64, Color(1, 1, 1, oa), UiKit.font_heavy)
	var dev := int(star["dev"])
	for k in 4:
		var sa: float = oa * _eo(_rp(lt, 0.95 + k * 0.1, 0.3))
		var c := Vector2(px + 18.0 + k * 40.0, PANEL_Y + 178.0)
		it._c.poly(DevInsignia.star_points(c, 17.0), Color(BroadcastIntro.AMBER if k < dev else Color(1, 1, 1, 0.2), sa))
	# the true lines, one after the other
	var lines: Array = star["lines"]
	var y := PANEL_Y + 262.0
	it._c.poly(it._para(x0, x0 + PANEL_W - 88.0, y - 12.0, y - 6.0, 6.0), Color(col.lightened(0.15), oa))
	y += 30.0
	for k in lines.size():
		var la: float = a * _eo(_rp(lt, 1.15 + k * 0.28, 0.4))
		var ox := (1.0 - _eo(_rp(lt, 1.15 + k * 0.28, 0.4))) * 70.0 * slide
		var rows: Array = it._wrap(String(lines[k]), PANEL_W - 110.0, 26, UiKit.font_bold)
		it._c.rect(Rect2(x0 + ox, y - 18.0, 6.0, 26.0 * rows.size() + 8.0 * (rows.size() - 1)), Color(BroadcastIntro.AMBER, la))
		for r in rows:
			it._text(String(r), Vector2(x0 + 20.0 + ox, y), 26, Color(1, 1, 1, la), UiKit.font_bold)
			y += 34.0
		y += 14.0
