class_name CombineGauntletHud
extends Control
## The Gauntlet's drill HUD (station 3, mockups g1-g3), drawn in one pass over the facility HUD:
##   every task   the big clock top centre with "par · best" under it and a call-out line (CONE DOWN, DRIVING...)
##   dash         the stamina bar and the lane strip: START / 10 m / 40 m lasers, green with their split once broken
##   cones        the course map top right (the weave, cones, next cone amber, him) and the "n / 9 cones · k down" chip
##   sled         the force bar against the red resistance line, the 0-20 m track and the SPACE ring that pulses per tap
## CombineGauntletSlice calls show_state(s) every frame; s = {} hides it. Keys: task (&"dash" / &"cones" / &"sled"),
## clock, live, par, best, call {text, color}, stamina (0..1), and per task: dash {frac, split, finish},
## cones {gate, total, down, penalty, cones [Vector2], tipped [bool], weave [Vector2], next (Vector2 or null), me},
## sled {force, resist, dist, tap (0..1 pulse)}.

const GREEN := Color("#3ecf5a")
const RED := Color("#e0533d")
const PALE := Color("#d9e6ff")
const MUTED := Color("#9aa3b5")
const DIRT := Color(0.6, 0.48, 0.33)

var state := {}


func _init() -> void:
	name = "GauntletHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_state(s: Dictionary) -> void:
	state = s
	visible = not s.is_empty()
	queue_redraw()


func _draw() -> void:
	if state.is_empty():
		return
	var view := size if size.x > 1.0 else Vector2(1600, 900)
	_clock(view)
	match state.get("task", &""):
		&"dash":
			_dash(view)
		&"cones":
			_cones(view)
		&"sled":
			_sled(view)


# --- Pieces ------------------------------------------------------------------------------------------------

func _font() -> Font:
	return ThemeDB.fallback_font


func _text(pos: Vector2, text: String, fsize: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0,
		outline := 6) -> void:
	var f := _font()
	if outline > 0:
		draw_string_outline(f, pos, text, align, width, fsize, outline, Color(0, 0, 0, 0.85))
	draw_string(f, pos, text, align, width, fsize, color)


func _card(r: Rect2) -> void:
	draw_style_box(CombineHudKit.card_style(Color(1, 1, 1, 0.12), 0), r)


## "4.92" (or "--.--" before a time exists).
static func secs_text(s: float) -> String:
	return "--.--" if s < 0.0 else "%.2f" % s


func _clock(view: Vector2) -> void:
	var clock: float = state.get("clock", 0.0)
	var live: bool = state.get("live", false)
	_text(Vector2(0, 214), secs_text(clock) if live or clock > 0.0 else "0.00", 64, Color.WHITE,
		HORIZONTAL_ALIGNMENT_CENTER, view.x, 8)
	var sub := "par %s" % secs_text(float(state.get("par", -1.0)))
	if state.get("task", &"") == &"sled":
		sub += "  ·  limit %d" % roundi(CombineScoring.SLED_LIMIT)
	var best: float = state.get("best", -1.0)
	if best >= 0.0:
		sub += "  ·  best %s" % secs_text(best)
	var d: Dictionary = state.get("dash", {})
	if state.get("task", &"") == &"dash" and float(d.get("split", -1.0)) >= 0.0:
		sub = "10 m split  %s  ·  %s" % [secs_text(float(d["split"])), sub]
	_text(Vector2(0, 242), sub, 17, PALE, HORIZONTAL_ALIGNMENT_CENTER, view.x)
	var call: Dictionary = state.get("call", {})
	if String(call.get("text", "")) != "":
		_text(Vector2(0, 282), call["text"], 24, call.get("color", Color.WHITE), HORIZONTAL_ALIGNMENT_CENTER, view.x)


func _dash(view: Vector2) -> void:
	var cx := view.x * 0.5
	# Stamina under the clock area, above the strip.
	var st := Rect2(cx - 150, view.y - 232, 300, 8)
	draw_rect(st, Color(1, 1, 1, 0.15))
	draw_rect(Rect2(st.position, Vector2(st.size.x * clampf(float(state.get("stamina", 1.0)), 0.0, 1.0), 8)), PALE)
	var panel := Rect2(cx - 280, view.y - 206, 560, 92)
	_card(panel)
	var d: Dictionary = state.get("dash", {})
	var x0 := panel.position.x + 24
	var w := panel.size.x - 48
	var y := panel.position.y + 30
	draw_rect(Rect2(x0, y - 2, w, 4), Color(1, 1, 1, 0.18))
	var frac := clampf(float(d.get("frac", 0.0)), 0.0, 1.0)
	draw_rect(Rect2(x0, y - 2, w * frac, 4), CombineHudKit.AMBER)
	var split: float = d.get("split", -1.0)
	var finish: float = d.get("finish", -1.0)
	var live: bool = state.get("live", false) or finish >= 0.0
	var gates := [[0.0, "START", "laser", live], [0.25, secs_text(split), "10 m", split >= 0.0],
		[1.0, secs_text(finish), "40 m", finish >= 0.0]]
	for g in gates:
		var gx: float = x0 + w * float(g[0])
		var c: Color = GREEN if g[3] else RED
		draw_rect(Rect2(gx - 2, y - 13, 4, 26), c)
		var al := HORIZONTAL_ALIGNMENT_CENTER
		var lx := gx - 50
		if float(g[0]) >= 1.0:
			al = HORIZONTAL_ALIGNMENT_RIGHT
			lx = gx - 100
		elif float(g[0]) <= 0.0:
			al = HORIZONTAL_ALIGNMENT_LEFT
			lx = gx - 4
		_text(Vector2(lx, y + 32), g[1], 14, Color.WHITE, al, 100, 0)
		_text(Vector2(lx, y + 48), g[2], 13, MUTED, al, 100, 0)
	var me := Vector2(x0 + w * frac, y)
	draw_circle(me, 10, CombineHudKit.AMBER)
	draw_circle(me, 7, Color.WHITE)


func _cones(view: Vector2) -> void:
	var c: Dictionary = state.get("cones", {})
	# Count chip, bottom centre.
	var chip := Rect2(view.x * 0.5 - 200, view.y - 196, 400, 50)
	_card(chip)
	var gate := int(c.get("gate", 0))
	var total := int(c.get("total", 9))
	var down := int(c.get("down", 0))
	_text(chip.position + Vector2(22, 33), "%d" % gate, 24, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	_text(chip.position + Vector2(52, 33), "/ %d cones" % total, 16, PALE, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	_text(chip.position + Vector2(190, 33), "%d" % down, 24, RED if down > 0 else Color.WHITE,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	_text(chip.position + Vector2(212, 33), "down (+%.1f s)" % float(c.get("penalty", 0.0)), 16, PALE,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	# The course map, top right: the weave in dirt, cones (green once passed, amber next), him in white.
	var map := Rect2(view.x - 272, 66, 250, 300)
	_card(map)
	_text(map.position + Vector2(14, 24), "COURSE", 13, CombineHudKit.AMBER, HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	_text(map.position + Vector2(0, 24), "cone %d of %d" % [mini(gate + 1, total), total], 13, MUTED,
		HORIZONTAL_ALIGNMENT_RIGHT, map.size.x - 14, 0)
	var area := Rect2(map.position + Vector2(20, 36), map.size - Vector2(40, 52))
	var cones: Array = c.get("cones", [])
	var weave: Array = c.get("weave", [])
	var pts: Array = cones.duplicate()
	pts.append_array(weave)
	if pts.is_empty():
		return
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for p: Vector2 in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var span := (hi - lo).max(Vector2(1, 1))
	var k := minf(area.size.x / span.x, area.size.y / span.y)
	var off := area.position + (area.size - span * k) * 0.5
	var to_map := func(p: Vector2) -> Vector2: return off + (p - lo) * k
	if weave.size() > 1:
		var line := PackedVector2Array()
		for p: Vector2 in weave:
			line.append(to_map.call(p))
		draw_polyline(line, Color(DIRT, 0.9), 3.0, true)
	var tipped: Array = c.get("tipped", [])
	for i in cones.size():
		var col := MUTED
		if i < gate:
			col = GREEN
		elif i == gate:
			col = CombineHudKit.AMBER
		if i < tipped.size() and tipped[i]:
			col = RED
		draw_circle(to_map.call(cones[i]), 6.0 if i != gate else 8.0, col)
	var me = c.get("me")
	if me is Vector2:
		var mp: Vector2 = to_map.call((me as Vector2).clamp(lo - Vector2(2, 2), hi + Vector2(2, 2)))
		draw_circle(mp, 6, Color.BLACK)
		draw_circle(mp, 4.5, Color.WHITE)
	_text(Vector2(map.position.x, map.end.y - 6), "START  ↑   ·   ↓  FINISH", 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER,
		map.size.x, 0)


func _sled(view: Vector2) -> void:
	var s: Dictionary = state.get("sled", {})
	var force: float = s.get("force", 0.0)
	var resist: float = s.get("resist", FpsSledDrill.RESIST_START)
	var dist: float = s.get("dist", 0.0)
	var cx := view.x * 0.5
	# SPACE ring: pulses on each tap.
	var ring := Vector2(cx, view.y - 306)
	var pulse := clampf(float(s.get("tap", 0.0)), 0.0, 1.0)
	draw_circle(ring, 33 + 10 * pulse, Color(GREEN, 0.25 * pulse))
	draw_circle(ring, 33, Color(0.06, 0.08, 0.12, 0.8))
	draw_arc(ring, 33, 0, TAU, 48, GREEN, 3.0, true)
	_text(Vector2(cx - 40, ring.y + 6), "SPACE", 15, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 80, 0)
	var panel := Rect2(cx - 300, view.y - 250, 600, 136)
	_card(panel)
	var x0 := panel.position.x + 18
	var w := panel.size.x - 36
	_text(Vector2(x0, panel.position.y + 24), "Force  ·  tap Space in rhythm, keep green past the red line", 14, MUTED,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 0)
	_text(Vector2(x0, panel.position.y + 24), "%.1f / %d m" % [dist, roundi(FpsSledDrill.LANE_LENGTH)], 14,
		Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, w, 0)
	var bar := Rect2(x0, panel.position.y + 36, w, 26)
	draw_rect(bar, Color(1, 1, 1, 0.08))
	draw_rect(bar, Color(1, 1, 1, 0.25), false, 1.0)
	var driving := force > resist
	draw_rect(Rect2(bar.position, Vector2(w * clampf(force / FpsSledDrill.MAX_FORCE, 0.0, 1.0), bar.size.y)),
		GREEN if driving else Color(0.55, 0.6, 0.66))
	var rx := x0 + w * resist / FpsSledDrill.MAX_FORCE
	draw_rect(Rect2(rx - 1.5, bar.position.y - 8, 3, bar.size.y + 16), RED)
	_text(Vector2(rx - 100, bar.end.y + 20), "resistance", 12, RED, HORIZONTAL_ALIGNMENT_CENTER, 200, 0)
	var trk := Rect2(x0, bar.end.y + 32, w, 10)
	draw_rect(trk, Color(1, 1, 1, 0.12))
	draw_rect(Rect2(trk.position, Vector2(w * clampf(dist / FpsSledDrill.LANE_LENGTH, 0.0, 1.0), 10)), PALE)
	for i in range(1, 4):
		draw_rect(Rect2(x0 + w * i * 0.25 - 1, trk.position.y - 4, 2, 18), Color(1, 1, 1, 0.35))
	for i in 5:
		var label := "%d" % (i * 5) if i in [1, 2, 3] else ("0 m" if i == 0 else "20 m · line")
		var al := HORIZONTAL_ALIGNMENT_CENTER
		var lx := x0 + w * i * 0.25 - 50
		if i == 0:
			al = HORIZONTAL_ALIGNMENT_LEFT
			lx = x0
		elif i == 4:
			al = HORIZONTAL_ALIGNMENT_RIGHT
			lx = x0 + w - 100
		_text(Vector2(lx, trk.end.y + 18), label, 13, Color(1, 1, 1, 0.8), al, 100, 0)
