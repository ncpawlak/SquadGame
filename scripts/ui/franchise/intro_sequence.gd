class_name IntroSequence
extends Control
## Launch intro: a short "KINESYS" company card, then a pro-sports-style PSL27 opening (light sweeps, the league
## emblem, streaming team crests, the title and tagline). All drawn procedurally. Any key or click skips the card on
## screen. `finished` fires once when both cards are done or skipped.
## Time is driven by `advance(dt)` so tests can step it without a window.

signal finished

const KINESYS_LEN := 3.0
const PSL_LEN := 7.0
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


func _draw_psl(sz: Vector2, k: float) -> void:
	var a := minf(_ease(k / FADE), _ease((PSL_LEN - k) / FADE))
	var c := sz / 2.0
	draw_circle(c, sz.y * 0.75, Color(FrontEnd.PSL_NAVY, 0.55 * a))
	draw_circle(c, sz.y * 0.4, Color(FrontEnd.PSL_NAVY.lightened(0.15), 0.35 * a))
	# Searchlight beams sweeping up from below, like an arena opening.
	for i in 6:
		var base := Vector2(sz.x * (0.1 + 0.16 * i), sz.y + 20.0)
		var dir := Vector2(0, -1).rotated(sin(k * 1.1 + i * 1.3) * 0.35 + (i - 2.5) * 0.12)
		var tip := base + dir * sz.y * 1.4
		var perp := dir.orthogonal() * 46.0
		draw_colored_polygon(PackedVector2Array([base - perp * 0.2, base + perp * 0.2, tip + perp, tip - perp]),
			Color(0.75, 0.85, 1.0, 0.09 * a * _ease(k / 1.2)))
	# Two rows of team crests streaming in opposite directions along the top and bottom.
	if not _crests.is_empty():
		for row in 2:
			var y := sz.y * (0.12 if row == 0 else 0.88)
			var dirn := 1.0 if row == 0 else -1.0
			for i in 14:
				var tx: Texture2D = _crests[(i + row * 7) % _crests.size()]
				var x := fposmod(i * 150.0 + dirn * k * 90.0, 14 * 150.0) - 150.0
				draw_texture_rect(tx, Rect2(x, y - 45.0, 90, 90), false, Color(1, 1, 1, 0.55 * a * _ease((k - 0.4) / 1.0)))
	# Red slashes cross the screen, then the emblem lands.
	var slash := _ease(k / 0.9)
	for i in 3:
		var y := c.y - 120.0 + i * 120.0
		var x0 := lerpf(-sz.x, 0.0, slash) + i * 60.0
		draw_colored_polygon(PackedVector2Array([Vector2(x0, y), Vector2(x0 + sz.x * 0.5, y - 30.0), Vector2(x0 + sz.x * 0.5, y - 14.0), Vector2(x0, y + 16.0)]),
			Color(FrontEnd.PSL_RED, 0.55 * a * (1.0 - _ease((k - 1.2) / 0.8))))
	var em := _ease((k - 0.9) / 0.7)
	var es := lerpf(380.0, 240.0, em)
	var ec := c + Vector2(0, -170)
	if _tex_psl != null:
		draw_texture_rect(_tex_psl, Rect2(ec - Vector2(es, es) / 2.0, Vector2(es, es)), false, Color(1, 1, 1, a * em))
	else:
		draw_circle(ec, es * 0.4, Color(FrontEnd.PSL_RED, a * em))
	# Title: PSL27 with a flash on impact, then the league name, a rule and the tagline.
	var tt := _ease((k - 1.9) / 0.6)
	var flash := clampf(1.0 - (k - 1.9) / 0.35, 0.0, 1.0) if k >= 1.9 else 0.0
	draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.25 * flash * a))
	_text(FrontEnd.GAME_SHORT, c + Vector2(0, 80), int(lerpf(220.0, 170.0, tt)), Color(1, 1, 1, a * tt), true, 8.0)
	_text(FrontEnd.LEAGUE_NAME, c + Vector2(0, 200), 38, Color(1, 1, 1, a * _ease((k - 2.8) / 0.6)), false, 18.0)
	var bar := _ease((k - 3.0) / 0.8)
	draw_rect(Rect2(c.x - 220.0 * bar, c.y + 240.0, 440.0 * bar, 4), Color(FrontEnd.PSL_RED.lightened(0.2), a))
	_text("20 TEAMS  -  ONE LEAGUE  -  EVERY FIGHT COUNTS", c + Vector2(0, 280), 22, Color(1, 1, 1, 0.75 * a * _ease((k - 3.6) / 0.6)), false, 5.0)
