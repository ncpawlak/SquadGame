class_name BroadcastLowerThird
extends Control
## Big-play lower-third: portrait (or team logo for team plays), callsign, role + game line, play description,
## with an amber headline chip on top. Slides in from the left, holds, slides out.
## Feed it dictionaries via `present()`:
##   {kind: "KILL STREAK x4", title: "GHOST", sub: "FRONTMAN  -  GAME 2  KOTH", desc: "...", team: Team, soldier: Soldier or null}

const W := 700.0
const H := 128.0
const SLIDE_S := 0.32
const HOLD_S := 4.2
const PORTRAIT := 104
const AMBER := Color("#f59e0b")
const NAVY := Color("#070b14")
const SLANT := 16.0

var _play := {}
var _age := -1.0  # < 0: idle
var _holder: Control
var _logo_tex: Texture2D


func _ready() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	visible = false
	UiKit.install_fonts()


func is_busy() -> bool:
	return _age >= 0.0


func present(play: Dictionary) -> void:
	_play = play
	_age = 0.0
	if _holder != null:
		_holder.queue_free()
		_holder = null
	var t: Team = play["team"]
	var s: Soldier = play.get("soldier")
	if s != null:
		_holder = Portrait.new(s, PORTRAIT, UiKit.accent_of(t), t)
		_holder.position = Vector2(0, 12)
	else:
		var disc := UiKit.logo_disc(t, PORTRAIT, false)
		disc.position = Vector2(0, 12)
		_holder = disc
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	visible = true
	queue_redraw()


func tick(dt: float) -> void:
	if _age < 0.0:
		return
	_age += dt
	var total := SLIDE_S * 2.0 + HOLD_S
	if _age >= total:
		_age = -1.0
		visible = false
		if _holder != null:
			_holder.queue_free()
			_holder = null
		return
	# slide: ease out going in, ease in going out
	var k := 1.0
	if _age < SLIDE_S:
		k = _age / SLIDE_S
		k = 1.0 - pow(1.0 - k, 3.0)
	elif _age > SLIDE_S + HOLD_S:
		k = 1.0 - (_age - SLIDE_S - HOLD_S) / SLIDE_S
		k = k * k * k
	modulate.a = clampf(k * 1.4, 0.0, 1.0)
	position.x = _rest_x - (1.0 - k) * 120.0
	queue_redraw()


var _rest_x := 0.0


## Where the card rests (x of its left edge); call after positioning it.
func set_rest(x: float) -> void:
	_rest_x = x
	position.x = x


func _draw() -> void:
	if _age < 0.0 or _play.is_empty():
		return
	var t: Team = _play["team"]
	var acc := UiKit.accent_of(t)
	var font_h: Font = UiKit.font_heavy
	var font_d: Font = UiKit.font_display
	var panel_x := PORTRAIT * 0.5
	var y0 := 30.0
	var y1 := H - 4.0
	# body
	draw_colored_polygon(PackedVector2Array([Vector2(panel_x + SLANT, y0), Vector2(W, y0), Vector2(W - SLANT, y1), Vector2(panel_x, y1)]), Color(NAVY, 0.94))
	# team wash across the top-left of the body
	var wash := PackedVector2Array([Vector2(panel_x + SLANT, y0), Vector2(W * 0.7, y0), Vector2(W * 0.7 - SLANT, y1), Vector2(panel_x, y1)])
	draw_polygon(wash, PackedColorArray([Color(t.color, 0.55), Color(t.color, 0.0), Color(t.color, 0.0), Color(t.color, 0.45)]))
	# team accent edge at the bottom
	draw_colored_polygon(PackedVector2Array([Vector2(panel_x + 2.0, y1 - 4.0), Vector2(W - SLANT - 2.0, y1 - 4.0), Vector2(W - SLANT - 4.0, y1), Vector2(panel_x, y1)]), acc)
	# headline chip
	var kind: String = _play["kind"]
	var cw := font_h.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 36.0
	var cx := PORTRAIT + 14.0
	draw_colored_polygon(PackedVector2Array([Vector2(cx + 10.0, 0), Vector2(cx + cw + 10.0, 0), Vector2(cx + cw, 32.0), Vector2(cx, 32.0)]), AMBER)
	draw_string(font_h, Vector2(cx + 18.0, 24.0), kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("#1a1204"))
	# text
	var tx := PORTRAIT + 24.0
	var title: String = _play["title"]
	draw_string(font_h, Vector2(tx + 2.0, 74.0), title, HORIZONTAL_ALIGNMENT_LEFT, W - tx - 40.0, 38, Color(0, 0, 0, 0.5))
	draw_string(font_h, Vector2(tx, 72.0), title, HORIZONTAL_ALIGNMENT_LEFT, W - tx - 40.0, 38, Color.WHITE)
	var sub: String = _play["sub"]
	draw_string(font_d, Vector2(tx, 94.0), sub, HORIZONTAL_ALIGNMENT_LEFT, W - tx - 40.0, 18, Color(acc.lightened(0.2), 1.0))
	var desc: String = _play["desc"]
	draw_string(UiKit.font_body, Vector2(tx, 116.0), desc, HORIZONTAL_ALIGNMENT_LEFT, W - tx - 40.0, 17, Color("#d5dbe6"))
