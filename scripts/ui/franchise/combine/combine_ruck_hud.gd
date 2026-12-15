class_name CombineRuckHud
extends Control
## The Ruck Track's lap HUD (approved mockups ruck_1 / ruck_2): the bottom strip (lap clock, pace with its par / elite
## band and lap average, distance, stamina with the 25% unlock tick and the SPRINTING / JOG / GASSED state, the lap bar
## with its four corner ticks), the lap map (top right) and the other prospects' tags over their heads.
## CombineRuckStation fills it with show_lap(state); nothing here knows the rules.
##
## state: {clock (s), live (bool), pace, avg, par, elite, top (m/s, the bar's right end), dist, lap (m), corners [m],
##   stamina (0..1), unlock (0..1), gassed, sprinting, count (3..1 on the line, 0 after GO), practice,
##   you (Vector2, XZ), pacers [{name, pos Vector2, ahead (m, + ahead)}],
##   wind (Vector2 lo, hi: the second-wind band on the stamina meter), wind_t / wind_secs (free sprint left / full),
##   wind_cd (miss cooldown, s), wind_flash (1..0 after a press), wind_hit (that press hit), wind_key ("E / A")}

const STRIP := Vector2(660, 172)
const MAP := Vector2(220, 196)
const BG := Color(0.06, 0.08, 0.12, 0.9)
const BORDER := Color(1, 1, 1, 0.12)
const GREY := Color(0.42, 0.45, 0.5)
const TRACK_RECT := Rect2(-86, -83, 184, 166)
const MAP_INNER := Rect2(-80, -77, 172, 154)
const TAG_RANGE := 90.0

var state := {}
## The camera the prospects' tags are projected through (null: no tags).
var camera: Camera3D


func _init() -> void:
	name = "RuckHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.install_fonts()


func show_lap(s: Dictionary) -> void:
	state = s
	visible = true
	queue_redraw()


func hide_lap() -> void:
	state = {}
	visible = false


## "ELITE" / "PAR" / "BELOW PAR" for `pace` m/s, and its colour.
static func pace_band(pace: float, par: float, elite: float) -> Array:
	if pace >= elite:
		return ["ELITE", UiKit.GOOD]
	if pace >= par:
		return ["PAR", CombineHudKit.AMBER]
	return ["BELOW PAR", GREY]


## "SPRINTING" / "JOG" / "GASSED" and its colour.
static func stamina_state(gassed: bool, sprinting: bool) -> Array:
	if gassed:
		return ["GASSED", UiKit.BAD]
	return ["SPRINTING", CombineHudKit.AMBER] if sprinting else ["JOG", UiKit.INFO]


func _draw() -> void:
	if state.is_empty():
		return
	var view := size if size.x > 0.0 else Vector2(1600, 900)
	_draw_strip(Rect2(Vector2((view.x - STRIP.x) * 0.5, view.y - STRIP.y - 40), STRIP))
	_draw_map(Rect2(Vector2(view.x - MAP.x - 24, 24), MAP))
	_draw_tags()


func _panel(r: Rect2, border := BORDER) -> void:
	var sb := UiKit.flat(BG, 8, 1, border)
	draw_style_box(sb, r)


func _text(pos: Vector2, text: String, sz: int, color: Color, font: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT,
		width := -1.0) -> void:
	var f := font if font != null else UiKit.font_body
	draw_string_outline(f, pos, text, align, width, sz, 3, Color(0, 0, 0, 0.6))
	draw_string(f, pos, text, align, width, sz, color)


func _caps(pos: Vector2, text: String, color := UiKit.MUTED, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	_text(pos, text, 12, color, UiKit.font_bold, align, width)


func _draw_strip(r: Rect2) -> void:
	var gassed: bool = state.get("gassed", false)
	_panel(r, Color(UiKit.BAD, 0.7) if gassed else BORDER)
	var x0 := r.position.x + 16
	var x1 := r.end.x - 16
	var y := r.position.y
	var w := x1 - x0
	# Top row: lap clock | pace | distance.
	_caps(Vector2(x0, y + 24), "PRACTICE LAP" if state.get("practice", false) else "LAP")
	var clock := CombineRuckRep.clock(float(state.get("clock", 0.0)))
	_text(Vector2(x0, y + 62), clock, 34, Color.WHITE, UiKit.font_heavy)
	var pace := float(state.get("pace", 0.0))
	var par := float(state.get("par", 5.1))
	var elite := float(state.get("elite", 6.2))
	var live: bool = state.get("live", false)
	var band := pace_band(pace, par, elite)
	var px := x0 + w * 0.38
	_caps(Vector2(px, y + 24), "PACE")
	if live:
		_caps(Vector2(px + 44, y + 24), band[0], band[1])
		_text(Vector2(px, y + 62), "%.1f" % pace, 32, band[1], UiKit.font_heavy)
		_text(Vector2(px + 62, y + 62), "m/s", 16, UiKit.MUTED, UiKit.font_bold)
	else:
		_text(Vector2(px, y + 62), "-", 32, UiKit.MUTED, UiKit.font_heavy)
	var lap := float(state.get("lap", CombineScoring.RUCK_LAP))
	var dist := float(state.get("dist", 0.0))
	_caps(Vector2(x0, y + 24), "DISTANCE", UiKit.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, w)
	_text(Vector2(x0, y + 62), "%d / %d m" % [roundi(dist), roundi(lap)], 28, Color.WHITE, UiKit.font_heavy,
		HORIZONTAL_ALIGNMENT_RIGHT, w)
	# Pace bar: grey below par, amber par, green elite; white needle = now, blue = lap average.
	var top := float(state.get("top", 8.0))
	var bar := Rect2(x0, y + 74, w, 8)
	var to_x := func(v: float) -> float: return bar.position.x + bar.size.x * clampf(v / top, 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(to_x.call(par) - bar.position.x, 8)), Color(GREY, 0.55))
	draw_rect(Rect2(Vector2(to_x.call(par), bar.position.y), Vector2(to_x.call(elite) - to_x.call(par), 8)), CombineHudKit.AMBER)
	draw_rect(Rect2(Vector2(to_x.call(elite), bar.position.y), Vector2(bar.end.x - to_x.call(elite), 8)), UiKit.GOOD)
	if live:
		var avg := float(state.get("avg", 0.0))
		var ax: float = to_x.call(avg)
		draw_colored_polygon(PackedVector2Array([Vector2(ax - 5, bar.position.y - 8), Vector2(ax + 5, bar.position.y - 8),
			Vector2(ax, bar.position.y - 1)]), UiKit.INFO)
		var nx: float = to_x.call(pace)
		draw_rect(Rect2(nx - 1.5, bar.position.y - 4, 3, 16), Color.WHITE)
	_text(Vector2(x0, y + 98), "walk", 12, UiKit.MUTED)
	_text(Vector2(x0, y + 98), "sprint", 12, UiKit.MUTED, null, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var avg_txt := ("avg %.1f   " % float(state.get("avg", 0.0))) if live else ""
	_text(Vector2(x0, y + 98), "%spar %.1f   elite %.1f" % [avg_txt, par, elite], 12, UiKit.MUTED, null,
		HORIZONTAL_ALIGNMENT_CENTER, w)
	# Stamina: the 25% tick is where a dry tank unlocks sprinting again.
	# The second-wind band (green; grey while a miss cools down) and, during a second wind, a green tank and its clock.
	var st := stamina_state(gassed, state.get("sprinting", false))
	var wind_t := float(state.get("wind_t", 0.0))
	var wind_cd := float(state.get("wind_cd", 0.0))
	if wind_t > 0.0:
		st = ["SECOND WIND  %.1fs" % wind_t, UiKit.GOOD]
	_caps(Vector2(x0, y + 122), "STAMINA")
	_caps(Vector2(x0 + 70, y + 122), st[0], st[1])
	var sbar := Rect2(x0, y + 130, w, 12)
	var frac := clampf(float(state.get("stamina", 1.0)), 0.0, 1.0)
	draw_rect(sbar, Color(1, 1, 1, 0.08))
	var wb: Vector2 = state.get("wind", Vector2.ZERO)
	var band_r := Rect2(sbar.position.x + sbar.size.x * wb.x, sbar.position.y - 4, sbar.size.x * (wb.y - wb.x), sbar.size.y + 8)
	var band_c := Color(GREY, 0.6) if wind_cd > 0.0 else UiKit.GOOD
	if live and wb != Vector2.ZERO and wind_t <= 0.0:
		draw_rect(band_r, Color(band_c, 0.28))
	draw_rect(Rect2(sbar.position, Vector2(sbar.size.x * frac, sbar.size.y)), st[1])
	if live and wb != Vector2.ZERO and wind_t <= 0.0:
		draw_rect(band_r, band_c, false, 2.0)
	if wind_t > 0.0:
		var left := wind_t / maxf(float(state.get("wind_secs", 3.0)), 0.01)
		draw_rect(Rect2(sbar.position.x, sbar.end.y + 2, sbar.size.x * left, 3), UiKit.GOOD)
	var ux := sbar.position.x + sbar.size.x * float(state.get("unlock", 0.25))
	draw_rect(Rect2(ux - 1, sbar.position.y - 3, 2, sbar.size.y + 6), Color.WHITE)
	if live:
		var key := str(state.get("wind_key", "E / A"))
		var hint := "[%s]  SECOND WIND IN THE GREEN" % key
		var hint_c := UiKit.GOOD
		if wind_t > 0.0:
			hint = "SPRINT - IT'S FREE"
		elif wind_cd > 0.0:
			hint = "MISSED  -  %.1fs" % wind_cd
			hint_c = UiKit.BAD
		_caps(Vector2(x0, y + 122), hint, hint_c, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var flash := float(state.get("wind_flash", 0.0))
	if flash > 0.0:
		var hit: bool = state.get("wind_hit", false)
		_text(Vector2(0, r.position.y - 24), "SECOND WIND" if hit else "MISSED", 44,
			Color(UiKit.GOOD if hit else UiKit.BAD, clampf(flash * 1.5, 0.0, 1.0)), UiKit.font_heavy,
			HORIZONTAL_ALIGNMENT_CENTER, size.x if size.x > 0.0 else 1600.0)
	# Lap bar with the corner ticks.
	var lbar := Rect2(x0, y + 152, w, 6)
	draw_rect(lbar, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(lbar.position, Vector2(lbar.size.x * clampf(dist / maxf(lap, 1.0), 0.0, 1.0), lbar.size.y)), UiKit.INFO)
	for c in state.get("corners", []):
		var cx := lbar.position.x + lbar.size.x * float(c) / maxf(lap, 1.0)
		draw_rect(Rect2(cx - 1, lbar.position.y - 4, 2, lbar.size.y + 8), Color(1, 1, 1, 0.7))
	var n := int(state.get("count", 0))
	if n > 0:
		_text(Vector2(0, r.position.y - 60), str(n), 72, CombineHudKit.AMBER, UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER,
			size.x if size.x > 0.0 else 1600.0)


## World XZ -> the map panel.
func _map_point(r: Rect2, p: Vector2) -> Vector2:
	var inner := r.grow_individual(-16, -30, -16, -28)
	var k := minf(inner.size.x / TRACK_RECT.size.x, inner.size.y / TRACK_RECT.size.y)
	var off := inner.position + (inner.size - TRACK_RECT.size * k) * 0.5
	return off + (p - TRACK_RECT.position) * k


func _draw_map(r: Rect2) -> void:
	_panel(r)
	_caps(r.position + Vector2(12, 20), "LAP MAP")
	var a := _map_point(r, TRACK_RECT.position)
	var b := _map_point(r, TRACK_RECT.end)
	draw_rect(Rect2(a, b - a), CombineStations.C_TRACK)
	var ia := _map_point(r, MAP_INNER.position)
	var ib := _map_point(r, MAP_INNER.end)
	draw_rect(Rect2(ia, ib - ia), BG)
	var s0 := _map_point(r, Vector2(0, -83))
	var s1 := _map_point(r, Vector2(0, -77))
	draw_line(s0, s1, Color.WHITE, 2.0)
	for i in 4:
		var c: Vector2 = CombineRuckRep.PATH[i + 1]
		_text(_map_point(r, c) + Vector2(-3, 5), str(i + 1), 11, Color.WHITE, UiKit.font_bold)
	for p in state.get("pacers", []):
		draw_circle(_map_point(r, p["pos"]), 3.5, Color(0.85, 0.87, 0.9))
	if state.has("you"):
		draw_circle(_map_point(r, state["you"]), 5.5, UiKit.INFO)
		draw_arc(_map_point(r, state["you"]), 5.5, 0, TAU, 16, Color.WHITE, 1.5)
	_text(Vector2(r.position.x + 12, r.end.y - 10), "you", 11, UiKit.INFO)
	_text(Vector2(r.position.x + 48, r.end.y - 10), "prospects", 11, Color(0.85, 0.87, 0.9))


## The prospects' tags ("Reyes · 31 m ahead") over their heads, nearest first, within TAG_RANGE.
func _draw_tags() -> void:
	if camera == null or not camera.is_inside_tree():
		return
	for p in state.get("pacers", []):
		var ahead := float(p.get("ahead", 0.0))
		if absf(ahead) > TAG_RANGE:
			continue
		var pos: Vector2 = p["pos"]
		var w := Vector3(pos.x, 2.3, pos.y)
		if camera.is_position_behind(w):
			continue
		var s := camera.unproject_position(w)
		var label := "%s  ·  %d m %s" % [p["name"], roundi(absf(ahead)), "ahead" if ahead >= 0.0 else "behind"]
		_text(s + Vector2(-80, -6), label, 13, CombineHudKit.AMBER if ahead >= 0.0 else Color.WHITE, UiKit.font_bold,
			HORIZONTAL_ALIGNMENT_CENTER, 160)
		draw_colored_polygon(PackedVector2Array([s + Vector2(-5, 0), s + Vector2(5, 0), s + Vector2(0, 7)]),
			CombineHudKit.AMBER)
