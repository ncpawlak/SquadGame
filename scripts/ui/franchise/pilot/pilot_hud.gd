class_name PilotHud
extends Control
## Player mode HUD over the broadcast HUD. It shows:
## - a crosshair that opens with the live spread (his ratings, movement, bloom), with a reload ring around it
## - hit / kill markers
## - red arcs toward whoever is shooting at him (white for near misses), a red flash when a round lands, and the edges
##   closing in white as fire rattles him (his rifle's suppression, which also shakes his aim)
## - chevrons toward enemies he would sense off screen (his Awareness radius, FpsRatings)
## - a broadcast-style vitals panel: his tag, ammo with pips, health and stamina
## While he is down it shows who got him, then who the camera follows.

const PANEL_W := 300.0
const PANEL_H := 118.0
const MARGIN := Vector2(36, 40)
const ARC_R := 150.0
const ARC_SPAN := deg_to_rad(28.0)
const FLASH_S := 0.45
const HIT_S := 1.4
const MISS_S := 0.8
const TICK_R := 150.0
const LOW_AMMO := 5
## The crosshair becomes an X this colour while his barrel is behind hard cover.
const BLOCKED_COLOR := Color(0.95, 0.2, 0.15, 0.95)
const FRIENDLY_COLOR := Color(0.25, 0.9, 0.35, 0.95)   # the X over a teammate under the crosshair

var mode: PilotMode
var marker := FpsHitMarker.new()
var _banner: Label
var _sub: Label
var _take: Label   # franchise PLAY while spectating: "E / Y  TAKE OVER <tag>"
var _incoming: Array = []   # {from: Vector2 (sim x,z), t: seconds left, life, hit}
var _flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.install_fonts()
	_banner = _centred(UiKit.label("", 54, Color(1.0, 0.3, 0.25)), -230)
	_sub = _centred(UiKit.label("", 24, Color.WHITE), -165)
	_take = _centred(UiKit.label("", 30, UiKit.GOLD), -235)
	_take.name = "TakeOver"


func _centred(l: Label, top: float) -> Label:
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	l.offset_left = -500
	l.offset_right = 500
	l.offset_top = top
	l.offset_bottom = top + 64
	add_child(l)
	return l


func hit_marker(head: bool, kill: bool) -> void:
	marker.show(head, kill)


## A shot at him from sim point `from`: a red arc if it hit, a faint one if it missed.
func incoming(from: Vector2, hit: bool) -> void:
	var life := HIT_S if hit else MISS_S
	_incoming.append({"from": from, "t": life, "life": life, "hit": hit})
	if _incoming.size() > 12:
		_incoming.pop_front()


## A round hit him: the screen flashes red (strength 0-1).
func flash(strength: float) -> void:
	_flash = maxf(_flash, clampf(strength, 0.2, 1.0))


func _process(delta: float) -> void:
	marker.tick(delta)
	_flash = maxf(0.0, _flash - delta / FLASH_S)
	for i in range(_incoming.size() - 1, -1, -1):
		_incoming[i]["t"] -= delta
		if _incoming[i]["t"] <= 0.0:
			_incoming.remove_at(i)
	_down_text()
	queue_redraw()


## While he is down: who got him, then whom the camera follows and when he is back in.
func _down_text() -> void:
	var s := mode.spectate
	_banner.visible = s.dead and not s.spectating()
	_sub.visible = s.dead
	var take := mode.take_over_target()
	_take.visible = take != null
	if take != null:
		_take.text = "E  /  Y    TAKE OVER  %s" % take.soldier.tag()
	if not s.dead:
		return
	if not s.spectating():
		_banner.text = "ELIMINATED"
		var k: MatchEngine.Combatant = mode.viewer._by_id.get(s.killer_id)
		_sub.text = ("by %s%s" % [k.soldier.tag(), "  ·  HEADSHOT" if s.headshot else ""]) if k != null else ""
		return
	var t: MatchEngine.Combatant = mode.viewer._by_id.get(s.subject)
	var back := "Back in next round" if mode.viewer.engine.mode() == MatchEngine.MODE_SUDDEN_DEATH \
		else "Back in when your squad respawns"
	_sub.text = "SPECTATING  %s  ·  HP %d\n%s   ·   LMB / RMB (pad RB / LB) switch" % [t.soldier.tag() if t else "?",
		roundi(LivePace.shown_hp(t)) if t else 0, back]


func _draw() -> void:
	var c := mode.pilot.combatant()
	if c == null or not c.alive:
		return
	var mid := size * 0.5
	_draw_tension()
	_draw_crosshair(mid)
	_draw_incoming(mid, c)
	_draw_awareness(mid, c)
	_draw_vitals(c)


func _draw_crosshair(mid: Vector2) -> void:
	# Spread (degrees) -> pixels at the camera's field of view.
	var w := mode.weapon
	var px := tan(deg_to_rad(w.current_spread(30.0))) / tan(deg_to_rad(mode.camera.fov * 0.5)) * size.y * 0.5
	var gap := clampf(px, 4.0, 120.0)
	var col := Color(1, 1, 1, 0.9)
	var x_col := BLOCKED_COLOR if mode.body.barrel_blocked() else (FRIENDLY_COLOR if mode.body.aiming_at_teammate() else col)
	if x_col != col:   # red: his barrel is behind cover; green: a teammate is under the crosshair
		for d: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			draw_line(mid - d * 9.0, mid + d * 9.0, Color(0, 0, 0, 0.6), 5.0)
			draw_line(mid - d * 9.0, mid + d * 9.0, x_col, 3.0)
	else:
		for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_line(mid + d * gap, mid + d * (gap + 10.0), Color(0, 0, 0, 0.6), 4.0)
			draw_line(mid + d * gap, mid + d * (gap + 10.0), col, 2.0)
		draw_circle(mid, 1.6, col)
	marker.draw(self, mid)
	if w.reloading:
		var p := mode.body.reload_progress()
		draw_arc(mid, gap + 18.0, 0.0, TAU, 48, Color(0, 0, 0, 0.45), 4.0, true)
		draw_arc(mid, gap + 18.0, -PI * 0.5, -PI * 0.5 + TAU * p, 48, UiKit.GOLD, 3.0, true)


## Screen direction (from the screen centre) of sim point `at` as seen from him: up is where the camera looks.
func screen_dir(at: Vector2, c: MatchEngine.Combatant) -> Vector2:
	var b := mode.camera.global_basis
	var fwd := Vector2(-b.z.x, -b.z.z).normalized()
	var right := Vector2(b.x.x, b.x.z).normalized()
	var d := at - c.pos
	return Vector2(d.dot(right), -d.dot(fwd)).normalized()


func _draw_incoming(mid: Vector2, c: MatchEngine.Combatant) -> void:
	for s: Dictionary in _incoming:
		var dir := screen_dir(s["from"], c)
		if dir == Vector2.ZERO:
			continue
		var a := dir.angle()
		var k := clampf(float(s["t"]) / float(s["life"]), 0.0, 1.0)
		var col2 := Color(1.0, 0.18, 0.12, 0.9 * k) if s["hit"] else Color(1, 1, 1, 0.6 * k)
		draw_arc(mid, ARC_R, a - ARC_SPAN, a + ARC_SPAN, 24, Color(0, 0, 0, 0.4 * k), 14.0, true)
		draw_arc(mid, ARC_R, a - ARC_SPAN, a + ARC_SPAN, 24, col2, 10.0 if s["hit"] else 5.0, true)
		var tip := mid + Vector2.from_angle(a) * (ARC_R + 22.0)
		var side := Vector2.from_angle(a).orthogonal() * 10.0
		var base := mid + Vector2.from_angle(a) * (ARC_R + 8.0)
		draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]), col2)


## A small chevron toward each living enemy within his Awareness radius that he cannot see on screen.
func _draw_awareness(mid: Vector2, c: MatchEngine.Combatant) -> void:
	var radius := FpsRatings.awareness_radius(c.soldier.effective_stats())
	var view := Rect2(Vector2.ZERO, size)
	for e: MatchEngine.Combatant in mode.viewer.engine.squads[1 - c.team]:
		if not e.alive or e.pos.distance_to(c.pos) > radius:
			continue
		var p3 := Vector3(e.pos.x, 1.2, e.pos.y)
		if not mode.camera.is_position_behind(p3) and view.has_point(mode.camera.unproject_position(p3)):
			continue
		var dir := screen_dir(e.pos, c)
		if dir == Vector2.ZERO:
			continue
		var tip := mid + dir * (TICK_R + 12.0)
		var base := mid + dir * TICK_R
		var side := dir.orthogonal() * 7.0
		var pts := PackedVector2Array([tip, base + side, base - side])
		draw_colored_polygon(pts, Color(1.0, 0.25, 0.2, 0.8))
		draw_polyline(PackedVector2Array([tip, base + side, base - side, tip]), Color(0, 0, 0, 0.5), 1.5, true)


func _font(f: Font) -> Font:
	return f if f != null else get_theme_default_font()


func _draw_vitals(c: MatchEngine.Combatant) -> void:
	var r := Rect2(size - MARGIN - Vector2(PANEL_W, PANEL_H), Vector2(PANEL_W, PANEL_H))
	draw_rect(r, Color(UiKit.PANEL, 0.86))
	draw_rect(Rect2(r.position, Vector2(4, PANEL_H)), UiKit.accent_of(mode.viewer.teams[c.team]))
	var x0 := r.position.x + 18.0
	var inner := r.size.x - 18.0 - 14.0
	var top := r.position.y
	var bold := _font(UiKit.font_bold)
	draw_string(bold, Vector2(x0, top + 22), c.soldier.tag(), HORIZONTAL_ALIGNMENT_LEFT, inner - 80, 15, UiKit.TEXT)
	draw_string(bold, Vector2(r.end.x - 94, top + 21), "ESC  MENU", HORIZONTAL_ALIGNMENT_RIGHT, 80, 11, UiKit.MUTED)
	# Ammo: the count (or RELOADING), "/ mag", and a pip per round.
	var w := mode.weapon
	var heavy := _font(UiKit.font_heavy)
	if w.reloading:
		draw_string(heavy, Vector2(x0, top + 64), "RELOADING", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UiKit.GOLD)
	else:
		var col := Color("#fb923c") if w.ammo <= LOW_AMMO else Color.WHITE
		var num := str(w.ammo)
		draw_string(heavy, Vector2(x0, top + 66), num, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, col)
		var nw := heavy.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, 44).x
		draw_string(bold, Vector2(x0 + nw + 6, top + 64), "/ %d" % w.mag_size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.MUTED)
	var mag := maxi(w.mag_size(), 1)
	var px0 := x0 + 120.0
	var pip := (r.end.x - 14.0 - px0) / float(mag)
	for i in mag:
		var on := i < w.ammo and not w.reloading
		draw_rect(Rect2(px0 + i * pip, top + 50, maxf(pip - 2.0, 1.0), 10), Color(1, 1, 1, 0.85) if on else Color(1, 1, 1, 0.12))
	# Health: bar and number.
	var hp := clampf(c.hp / 100.0, 0.0, 1.0)
	var bar := Rect2(x0 + 26, top + 80, inner - 26 - 44, 9)
	draw_string(bold, Vector2(x0, top + 89), "HP", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiKit.MUTED)
	draw_rect(bar, Color(1, 1, 1, 0.1))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp, bar.size.y)), UiKit.GOOD if hp > 0.5 else (UiKit.GOLD if hp > 0.25 else UiKit.BAD))
	draw_string(bold, Vector2(bar.end.x + 6, top + 90), str(roundi(LivePace.shown_hp(c))), HORIZONTAL_ALIGNMENT_RIGHT, 38, 15, UiKit.TEXT)
	# Stamina: a thin bar, dimmed while full.
	var st := mode.body.stamina_fraction()
	var sbar := Rect2(x0 + 26, top + 100, inner - 26 - 44, 3)
	draw_rect(sbar, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(sbar.position, Vector2(sbar.size.x * st, sbar.size.y)), Color(UiKit.INFO, 0.35 if st >= 0.999 else 0.9))

## Composure: the screen edges close in white with his suppression (FpsHud's vignette), and flash red at a hit.
func _draw_tension() -> void:
	var a := FpsHud.vignette_alpha(mode.weapon.suppression)
	var t := minf(size.x, size.y) * 0.26
	if a > 0.01:
		_edges(Color(1, 1, 1, a * 0.55), t)
	if _flash > 0.0:
		_edges(Color(0.85, 0.05, 0.03, 0.55 * _flash), t * 1.2)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.8, 0.0, 0.0, 0.12 * _flash))


func _edges(col: Color, t: float) -> void:
	var clear := Color(col, 0.0)
	var w := size.x
	var h := size.y
	var strips := [[Vector2(0, 0), Vector2(w, 0), Vector2(w, t), Vector2(0, t), true],
		[Vector2(0, h - t), Vector2(w, h - t), Vector2(w, h), Vector2(0, h), false],
		[Vector2(0, 0), Vector2(t, 0), Vector2(t, h), Vector2(0, h), true],
		[Vector2(w - t, 0), Vector2(w, 0), Vector2(w, h), Vector2(w - t, h), false]]
	for i in strips.size():
		var s: Array = strips[i]
		var pts := PackedVector2Array([s[0], s[1], s[2], s[3]])
		var cols: PackedColorArray
		if i < 2:   # top / bottom: the outer edge solid
			cols = PackedColorArray([col, col, clear, clear]) if s[4] else PackedColorArray([clear, clear, col, col])
		else:   # left / right
			cols = PackedColorArray([col, clear, clear, col]) if s[4] else PackedColorArray([clear, col, col, clear])
		draw_polygon(pts, cols)
