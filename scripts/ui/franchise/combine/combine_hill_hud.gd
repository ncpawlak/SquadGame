class_name CombineHillHud
extends Control
## The Hill's live overlay on the facility HUD (mockups 6.1-6.3), fed plain dictionaries by the slice each frame with
## set_state(): the ring dial card under the banner, the health bar, the counter-attack lane card (hold), the route card
## (retake), the IN COVER / EXPOSED pill, red hit arcs toward whoever hit him, red edge arrows to attackers off screen
## and the DOWNED overlay. The phase title and the subline are the facility HUD's banner and string labels.
##   ring:    {letter, status, sub, frac 0..1, color}               (empty: no dial)
##   hp:      0..1 (negative: no bar)
##   lanes:   [{name, left}]                                        (empty: no lane card)
##   routes:  [{name, sub, time 0..1, exposure 0..1, chosen, call}] (empty: no route card)
##   cover:   "IN COVER" / "EXPOSED" / ""
##   arrows:  [screen angle (radians, 0 = right, clockwise)]
##   downed:  {title, lines: [String]}                              (empty: not down)
##   ammo:    {mag, size, reloading}                                (absent: no rifle card)

const AMBER := CombineHudKit.AMBER
const CARD_BG := CombineHudKit.CARD_BG
const RED := Color("#e5484d")
const GREEN := Color("#46c46c")
const GREY := Color(0.55, 0.58, 0.62)
const HIT_SECS := 0.9

var state := {}
## Live hit arcs: [{angle, t}], newest last.
var hits: Array = []
var _font: Font


func _init() -> void:
	name = "HillHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font


func set_state(s: Dictionary) -> void:
	state = s
	queue_redraw()


## A round hit him from screen angle `angle` (radians, 0 = right, clockwise; -PI/2 = in front).
func hit_from(angle: float) -> void:
	hits.append({"angle": angle, "t": HIT_SECS})
	if hits.size() > 4:
		hits.pop_front()
	queue_redraw()


func tick(dt: float) -> void:
	for h in hits:
		h["t"] -= dt
	hits = hits.filter(func(h: Dictionary) -> bool: return h["t"] > 0.0)
	queue_redraw()


func _draw() -> void:
	var vs := size if size.x > 0.0 else get_viewport_rect().size
	if state.has("downed") and not (state["downed"] as Dictionary).is_empty():
		_draw_downed(vs, state["downed"])
	var ring: Dictionary = state.get("ring", {})
	if not ring.is_empty():
		_draw_ring(vs, ring)
	var hp := float(state.get("hp", -1.0))
	if hp >= 0.0:
		_draw_health(vs, hp)
	var ammo: Dictionary = state.get("ammo", {})
	if not ammo.is_empty():
		_draw_ammo(vs, ammo)
	var lanes: Array = state.get("lanes", [])
	if not lanes.is_empty():
		_draw_lanes(vs, lanes)
	var routes: Array = state.get("routes", [])
	if not routes.is_empty():
		_draw_routes(vs, routes)
	var cover := String(state.get("cover", ""))
	if cover != "":
		_draw_pill(vs, cover)
	for a in state.get("arrows", []):
		_draw_arrow(vs, float(a))
	for h in hits:
		_draw_hit(vs, float(h["angle"]), float(h["t"]) / HIT_SECS)


func _text(at: Vector2, s: String, fs: int, c: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(_font, at, s, align, w, fs, c)


func _card(r: Rect2, border := Color(1, 1, 1, 0.1)) -> void:
	draw_style_box(CombineHudKit.card_style(border, 8), r)


## Ring dial card under the subline and the coach toast: the letter in a dial that fills with the capture (or drains with B's clock).
func _draw_ring(vs: Vector2, d: Dictionary) -> void:
	var c: Color = d.get("color", AMBER)
	var r := Rect2(vs.x * 0.5 - 140, 206, 280, 58)
	_card(r)
	var ctr := r.position + Vector2(32, 29)
	draw_circle(ctr, 19, Color(0, 0, 0, 0.35))
	draw_arc(ctr, 19, 0, TAU, 48, Color(1, 1, 1, 0.15), 4.0, true)
	var f := clampf(float(d.get("frac", 0.0)), 0.0, 1.0)
	if f > 0.0:
		draw_arc(ctr, 19, -PI * 0.5, -PI * 0.5 + TAU * f, 48, c, 4.0, true)
	_text(ctr + Vector2(-6, 7), String(d.get("letter", "A")), 20, Color.WHITE)
	_text(r.position + Vector2(62, 26), "RING " + String(d.get("letter", "A")), 16, Color.WHITE)
	var title_w := _font.get_string_size("RING " + String(d.get("letter", "A")), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_text(r.position + Vector2(62 + title_w + 12, 26), String(d.get("status", "")), 15, c)
	_text(r.position + Vector2(62, 46), String(d.get("sub", "")), 12, GREY)


func _draw_health(vs: Vector2, hp: float) -> void:
	var r := Rect2(vs.x * 0.5 - 180, vs.y - 98, 360, 52)
	_card(r)
	_text(r.position + Vector2(12, 20), "HEALTH", 13, GREY)
	var c := AMBER if hp > 0.3 else RED
	_text(r.position + Vector2(r.size.x - 48, 20), "%d" % roundi(hp * 100.0), 15, c, HORIZONTAL_ALIGNMENT_RIGHT, 36)
	var bar := Rect2(r.position + Vector2(12, 32), Vector2(r.size.x - 24, 8))
	draw_rect(bar, Color(1, 1, 1, 0.12))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(hp, 0.0, 1.0), bar.size.y)), c)


## The rifle card right of the health bar: rounds in the mag over its size, a pip per round, and the reload call
## (R RELOAD when it runs dry, RELOADING while he does; the crosshair ring shows the progress).
func _draw_ammo(vs: Vector2, d: Dictionary) -> void:
	var mag := int(d.get("mag", 0))
	var size_n := maxi(int(d.get("size", 30)), 1)
	var r := Rect2(vs.x * 0.5 + 196, vs.y - 98, 170, 52)
	var low := mag <= size_n / 5
	_card(r, RED if mag == 0 else Color(1, 1, 1, 0.1))
	var c := RED if low else Color.WHITE
	_text(r.position + Vector2(12, 20), "RIFLE · AUTO", 13, GREY)
	_text(r.position + Vector2(r.size.x - 70, 22), "%d" % mag, 18, c, HORIZONTAL_ALIGNMENT_RIGHT, 40)
	_text(r.position + Vector2(r.size.x - 28, 22), "/%d" % size_n, 12, GREY)
	var call := "RELOADING" if d.get("reloading", false) else ("R  RELOAD" if low else "")
	if call != "":
		_text(r.position + Vector2(12, 44), call, 13, AMBER if d.get("reloading", false) else RED)
	else:
		var pip := (r.size.x - 24) / float(size_n)
		for i in size_n:
			draw_rect(Rect2(r.position + Vector2(12 + i * pip, 34), Vector2(maxf(pip - 1.5, 1.0), 9)),
				AMBER if i < mag else Color(1, 1, 1, 0.12))


## Hold: the counter-attack's three lanes, a red pip per attacker still on it (grey once it's clear).
func _draw_lanes(vs: Vector2, lanes: Array) -> void:
	var r := Rect2(vs.x - 250, 72, 228, 36 + lanes.size() * 28)
	_card(r)
	_text(r.position + Vector2(14, 24), "COUNTER-ATTACK  ·  %d LANES" % lanes.size(), 12, AMBER)
	for i in lanes.size():
		var l: Dictionary = lanes[i]
		var n := int(l.get("left", 0))
		var y := r.position.y + 50 + i * 28
		var c := RED if n > 0 else GREY
		draw_colored_polygon(PackedVector2Array([Vector2(r.position.x + 16, y), Vector2(r.position.x + 22, y - 10),
			Vector2(r.position.x + 28, y)]), c)
		_text(Vector2(r.position.x + 36, y), String(l.get("name", "")), 15, Color.WHITE if n > 0 else GREY)
		for k in maxi(n, 2):
			draw_rect(Rect2(r.end.x - 40 + k * 13, y - 10, 9, 9), RED if k < n else Color(1, 1, 1, 0.18))


## Retake: the three routes with their time and exposure bars; the chosen one (or the coach's call) highlighted.
func _draw_routes(vs: Vector2, routes: Array) -> void:
	var r := Rect2(vs.x - 430, vs.y - 260, 410, 46 + routes.size() * 50)
	_card(r)
	_text(r.position + Vector2(14, 24), "ROUTE TO B", 13, AMBER)
	_text(r.position + Vector2(100, 24), "·  run into a lane to pick it", 12, GREY)
	_text(r.position + Vector2(252, 42), "TIME", 10, GREY)
	_text(r.position + Vector2(328, 42), "EXPOSURE", 10, GREY)
	for i in routes.size():
		var d: Dictionary = routes[i]
		var y := r.position.y + 50 + i * 50
		var row := Rect2(r.position.x + 6, y, r.size.x - 12, 46)
		if d.get("chosen", false):
			draw_rect(row, Color(AMBER, 0.16))
			draw_rect(Rect2(row.position, Vector2(3, row.size.y)), AMBER)
		_text(row.position + Vector2(10, 28), "%d" % (i + 1), 14, AMBER)
		_text(row.position + Vector2(30, 20), String(d.get("name", "")), 15, Color.WHITE)
		if d.get("call", false):
			_text(row.position + Vector2(30 + _font.get_string_size(String(d["name"]), 0, -1, 15).x + 8, 20),
				"COACH'S CALL", 11, AMBER)
		_text(row.position + Vector2(30, 38), String(d.get("sub", "")), 11, GREY)
		_bar(Rect2(row.position.x + 240, y + 20, 64, 5), float(d.get("time", 0.0)), GREEN.lerp(RED, float(d.get("time", 0.0))))
		_bar(Rect2(row.position.x + 316, y + 20, 64, 5), float(d.get("exposure", 0.0)),
			GREEN.lerp(RED, float(d.get("exposure", 0.0))))


func _bar(r: Rect2, f: float, c: Color) -> void:
	draw_rect(r, Color(1, 1, 1, 0.14))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0.0, 1.0), r.size.y)), c)


func _draw_pill(vs: Vector2, text: String) -> void:
	var c := GREEN if text == "IN COVER" else RED
	var w := _font.get_string_size(text, 0, -1, 14).x + 28
	var r := Rect2(vs.x * 0.5 - w * 0.5, vs.y * 0.5 + 50, w, 24)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(c, 0.22)
	sb.border_color = c
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	draw_style_box(sb, r)
	_text(r.position + Vector2(14, 17), text, 14, c.lightened(0.3))


## A red arc round the crosshair on the side the round came from, fading out.
func _draw_hit(vs: Vector2, angle: float, k: float) -> void:
	var ctr := vs * 0.5
	draw_arc(ctr, 90, angle - 0.32, angle + 0.32, 18, Color(RED, 0.85 * k), 6.0, true)


## A red triangle at the screen edge toward an attacker off screen.
func _draw_arrow(vs: Vector2, angle: float) -> void:
	var dir := Vector2(cos(angle), sin(angle))
	var half := vs * 0.5 - Vector2(40, 40)
	var s := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var tip := vs * 0.5 + dir * s
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 22 + side * 11, tip - dir * 22 - side * 11]), RED)


## Down: the screen greys and reddens at the edge; a panel says what the down cost and when he's up.
func _draw_downed(vs: Vector2, d: Dictionary) -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.25, 0.22, 0.22, 0.45))
	for i in 6:
		var m := 18.0 * i
		draw_rect(Rect2(Vector2(m, m), vs - Vector2(m, m) * 2.0), Color(0.75, 0.05, 0.05, 0.22 - i * 0.035), false, 18.0)
	var lines: Array = d.get("lines", [])
	var r := Rect2(vs.x * 0.5 - 220, vs.y * 0.5 - 80, 440, 86 + lines.size() * 22)
	_card(r)
	_text(Vector2(r.position.x, r.position.y + 52), String(d.get("title", "DOWNED")), 40, RED,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	for i in lines.size():
		_text(Vector2(r.position.x, r.position.y + 84 + i * 22), String(lines[i]), 15,
			Color.WHITE if i < lines.size() - 1 else GREY, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
