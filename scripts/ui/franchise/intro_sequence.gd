class_name IntroSequence
extends Control
## Launch intro: a short "KINESYS" company card, then a pro-sports-style PSL27 opening (light sweeps, the league
## emblem, streaming team crests, the title and tagline). All drawn procedurally. Any key or click skips the card on
## screen. `finished` fires once when both cards are done or skipped.
## Time is driven by `advance(dt)` so tests can step it without a window.

signal finished

const KINESYS_LEN := 3.0
const PSL_LEN := 14.0
const FADE := 0.5
const KINESYS_COL := Color("#38bdf8")
const ABBREVS := ["ARL", "ATL", "BKN", "BOS", "CHA", "CHI", "DEN", "DET", "IND", "LAS", "LOU", "LRK", "MIA", "NSH", "NYE", "ORL", "REN", "SDV", "SEA", "STL"]

var t := 0.0
var done := false
var _tex_psl: Texture2D
var _crests: Array = []


## True only when the game is launched as the main scene in a real window: tests, headless runs and
## tools that instantiate the franchise scene themselves never see the intro. PSL_SKIP_INTRO=1 also disables it.
static func should_play(app: Node) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.get_environment("PSL_SKIP_INTRO") != "":
		return false
	return app.is_inside_tree() and app.get_tree().current_scene == app


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	UiKit.install_fonts()
	if ResourceLoader.exists(FrontEnd.LOGO_PATH):
		_tex_psl = load(FrontEnd.LOGO_PATH)
	for ab in ABBREVS:
		var tx := UiKit.logo_tex(ab)
		if tx != null:
			_crests.append(tx)


func _ready() -> void:
	grab_focus.call_deferred()


func _process(delta: float) -> void:
	advance(delta)


func advance(dt: float) -> void:
	if done:
		return
	t += dt
	if t >= KINESYS_LEN + PSL_LEN:
		_finish()
	queue_redraw()


## Skip the card on screen: Kinesys jumps to the PSL opening, the PSL opening ends the sequence.
func skip() -> void:
	if done:
		return
	if t < KINESYS_LEN:
		t = KINESYS_LEN
	else:
		_finish()


func _finish() -> void:
	if done:
		return
	done = true
	finished.emit()


func _gui_input(ev: InputEvent) -> void:
	if (ev is InputEventKey and ev.pressed and not ev.echo) or (ev is InputEventMouseButton and ev.pressed) \
			or (ev is InputEventJoypadButton and ev.pressed):
		accept_event()
		skip()


func _unhandled_input(ev: InputEvent) -> void:
	if (ev is InputEventKey and ev.pressed and not ev.echo) or (ev is InputEventJoypadButton and ev.pressed):
		get_viewport().set_input_as_handled()
		skip()


# --- drawing ----------------------------------------------------------------------------------

static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)


func _text(s: String, center: Vector2, fsize: int, col: Color, heavy := true, spacing := 0.0) -> void:
	var f: Font = UiKit.font_heavy if heavy else UiKit.font_display
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x + spacing * maxi(s.length() - 1, 0)
	var x := center.x - w / 2.0
	for i in s.length():
		var ch := s.substr(i, 1)
		draw_string(f, Vector2(x, center.y + fsize * 0.35), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
		x += f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x + spacing


func _draw() -> void:
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Color("#04060c"))
	if t < KINESYS_LEN:
		_draw_kinesys(sz, t)
	else:
		_draw_psl(sz, t - KINESYS_LEN)
	# Skip hint, bottom right.
	var f: Font = UiKit.font_display
	var msg := "PRESS ANY KEY TO SKIP"
	var w := f.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	draw_string(f, Vector2(sz.x - w - 28, sz.y - 24), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.35))


func _draw_kinesys(sz: Vector2, k: float) -> void:
	var a := minf(_ease(k / FADE), _ease((KINESYS_LEN - k) / FADE))
	var c := sz / 2.0
	# Mark: a hexagon outline that draws itself, then a lit core.
	var mc := c + Vector2(0, -70)
	var pts := PackedVector2Array()
	for i in 7:
		var ang := deg_to_rad(-90.0 + 60.0 * i)
		pts.append(mc + Vector2(cos(ang), sin(ang)) * 70.0)
	var prog := _ease(k / 1.4) * 6.0
	var segs := mini(int(floor(prog)), 6)
	for i in segs:
		draw_line(pts[i], pts[i + 1], Color(KINESYS_COL, a), 4.0, true)
	if segs < 6:
		draw_line(pts[segs], pts[segs].lerp(pts[segs + 1], prog - segs), Color(KINESYS_COL, a), 4.0, true)
	var core := _ease((k - 1.0) / 0.6)
	draw_circle(mc, 22.0 * core, Color(KINESYS_COL, a * 0.9))
	draw_circle(mc, 40.0 * core, Color(KINESYS_COL, a * 0.12))
	var spacing := lerpf(40.0, 14.0, _ease((k - 0.3) / 1.6))
	_text("KINESYS", c + Vector2(0, 50), 84, Color(1, 1, 1, a * _ease((k - 0.3) / 0.8)), true, spacing)
	_text("PRESENTS", c + Vector2(0, 118), 20, Color(KINESYS_COL, a * 0.8 * _ease((k - 1.4) / 0.6)), false, 8.0)


## Beats: 0-2.5 dark build (pulse rings, first light), 2.5-5 searchlights and crests, 5-7.5 slashes and emblem slam,
## 7.5-10.5 PSL27 slam, 10.5-14 league name, crest rush and embers, then fade out.
func _draw_psl(sz: Vector2, k: float) -> void:
	var a := minf(_ease(k / 0.8), _ease((PSL_LEN - k) / 1.2))
	var c := sz / 2.0
	var shake := Vector2.ZERO
	for hit in [5.6, 7.9]:
		var d: float = k - hit
		if d >= 0.0 and d < 0.6:
			var amp := (1.0 - d / 0.6) * 14.0
			shake += Vector2(sin(d * 90.0), cos(d * 77.0)) * amp
	draw_set_transform(shake, 0.0, Vector2.ONE)
	# Arena glow swells over the whole piece.
	var glow := _ease(k / 5.0)
	draw_circle(c, sz.y * 0.8, Color(FrontEnd.PSL_NAVY, 0.55 * a * glow))
	draw_circle(c, sz.y * 0.42, Color(FrontEnd.PSL_NAVY.lightened(0.18), 0.35 * a * glow))
	# 0-2.5: heartbeat rings expand from the centre.
	for i in 3:
		var rp := fposmod(k * 0.7 - i * 0.33, 1.0)
		if k < 6.0:
			draw_arc(c, rp * sz.x * 0.45, 0.0, TAU, 96, Color(FrontEnd.PSL_RED.lightened(0.2), (1.0 - rp) * 0.5 * a), 3.0, true)
	# Searchlight beams, building from 2.5.
	var beams := _ease((k - 2.5) / 1.5)
	for i in 8:
		var base := Vector2(sz.x * (0.04 + 0.131 * i), sz.y + 20.0)
		var dir := Vector2(0, -1).rotated(sin(k * 0.9 + i * 1.3) * 0.4 + (i - 3.5) * 0.14)
		var tip := base + dir * sz.y * 1.5
		var perp := dir.orthogonal() * 52.0
		draw_colored_polygon(PackedVector2Array([base - perp * 0.2, base + perp * 0.2, tip + perp, tip - perp]),
			Color(0.75, 0.85, 1.0, 0.1 * a * beams))
	# Camera-flash strobes in the stands between 3 and 5.5.
	if k > 3.0 and k < 5.6:
		for i in 14:
			var ph := fposmod(k * 3.0 + _hash(i) * 7.0, 3.0)
			if ph < 0.12:
				var pos := Vector2(_hash(i + 40) * sz.x, sz.y * (0.55 + 0.4 * _hash(i + 80)))
				draw_circle(pos, 26.0, Color(1, 1, 1, 0.18 * (1.0 - ph / 0.12) * a))
				draw_circle(pos, 6.0, Color(1, 1, 1, 0.9 * (1.0 - ph / 0.12) * a))
	# Crest rows streaming along the top and bottom from 3; from 10.5 they rush outward past the camera.
	if not _crests.is_empty():
		var rush := _ease((k - 10.5) / 2.5)
		for row in 2:
			var y := sz.y * (0.12 if row == 0 else 0.88)
			var dirn := 1.0 if row == 0 else -1.0
			for i in 14:
				var tx: Texture2D = _crests[(i + row * 7) % _crests.size()]
				var x := fposmod(i * 150.0 + dirn * k * 110.0, 14 * 150.0) - 150.0
				var pos := Vector2(x + 45.0, y)
				pos = pos.lerp(c + (pos - c) * 2.6, rush)
				var cs := 90.0 * (1.0 + rush * 1.6)
				draw_texture_rect(tx, Rect2(pos - Vector2(cs, cs) / 2.0, Vector2(cs, cs)), false,
					Color(1, 1, 1, 0.55 * a * _ease((k - 3.0) / 1.2) * (1.0 - rush * 0.6)))
	# 5-7.5: red slashes cross the screen and the emblem slams in with a shockwave.
	var slash := _ease((k - 4.6) / 1.0)
	for i in 4:
		var y := c.y - 180.0 + i * 120.0
		var x0 := lerpf(-sz.x, 0.0, slash) + i * 70.0
		draw_colored_polygon(PackedVector2Array([Vector2(x0, y), Vector2(x0 + sz.x * 0.55, y - 34.0), Vector2(x0 + sz.x * 0.55, y - 14.0), Vector2(x0, y + 18.0)]),
			Color(FrontEnd.PSL_RED, 0.6 * a * (1.0 - _ease((k - 6.4) / 1.0))))
	var em := _ease((k - 5.5) / 0.35)
	var settle := _ease((k - 5.9) / 1.2)
	var es := lerpf(560.0, 250.0, em) + sin(settle * PI) * 12.0
	var ec := c.lerp(c + Vector2(0, -170), _ease((k - 7.6) / 0.8))
	if k >= 5.5:
		var sw := (k - 5.5) / 1.4
		if sw < 1.0:
			draw_arc(ec, sw * sz.x * 0.7, 0.0, TAU, 128, Color(1, 1, 1, (1.0 - sw) * 0.7 * a), 6.0 * (1.0 - sw) + 1.0, true)
		if _tex_psl != null:
			draw_texture_rect(_tex_psl, Rect2(ec - Vector2(es, es) / 2.0, Vector2(es, es)), false, Color(1, 1, 1, a * em))
		else:
			draw_circle(ec, es * 0.4, Color(FrontEnd.PSL_RED, a * em))
	# 7.5-10.5: PSL27 slams in letter by letter with a white flash.
	# Laid out at the final size with natural letter spacing; "PSL" and "27" are separated by one word space.
	var title := "PSL 27"
	var fin := 190
	var tf: Font = UiKit.font_heavy
	var tw := tf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fin).x
	var pen := c.x - tw / 2.0
	for i in title.length():
		var ch := title.substr(i, 1)
		var adv := tf.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fin).x
		var lt := _ease((k - 7.9 - i * 0.12) / 0.4)
		if lt > 0.0 and ch != " ":
			var fs := int(lerpf(420.0, float(fin), lt))
			_text(ch, Vector2(pen + adv / 2.0, c.y + 90.0), fs, Color(1, 1, 1, a * lt), true)
		pen += adv
	var flash := clampf(1.0 - (k - 7.9) / 0.5, 0.0, 1.0) if k >= 7.9 else 0.0
	flash = maxf(flash, clampf(1.0 - (k - 5.5) / 0.3, 0.0, 1.0) * 0.7 if k >= 5.5 else 0.0)
	draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.35 * flash * a))
	# 10.5+: the league name spreads wide under a red rule.
	var nm := _ease((k - 9.6) / 1.2)
	_text(FrontEnd.LEAGUE_NAME, c + Vector2(0, 210), 40, Color(1, 1, 1, a * nm), false, lerpf(60.0, 20.0, nm))
	var bar := _ease((k - 9.9) / 1.0)
	draw_rect(Rect2(c.x - 300.0 * bar, c.y + 250.0, 600.0 * bar, 4), Color(FrontEnd.PSL_RED.lightened(0.2), a))
	# Embers rising from 7.5 on.
	if k > 7.5:
		for i in 60:
			var life := fposmod(k * 0.35 + _hash(i + 200), 1.0)
			var pos := Vector2(_hash(i) * sz.x, sz.y * (1.05 - life * 1.1))
			var col := FrontEnd.PSL_RED.lightened(0.4) if i % 3 else Color(1.0, 0.85, 0.5)
			draw_circle(pos + Vector2(sin(k * 2.0 + i) * 18.0, 0), 2.0 + _hash(i + 90) * 2.5, Color(col, (1.0 - life) * 0.8 * a * _ease((k - 7.5) / 1.0)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Deterministic 0..1 noise for strobes and embers.
static func _hash(n: int) -> float:
	return fposmod(sin(float(n) * 12.9898) * 43758.5453, 1.0)
