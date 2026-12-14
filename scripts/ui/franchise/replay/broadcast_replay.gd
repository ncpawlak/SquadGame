class_name BroadcastReplay
extends Control
## The broadcast graphics of the round replay, drawn over the 3D view (ReplayStage owns the 3D side):
##   a REPLAY tag, a lower third for the player involved (portrait, callsign, role and play, team logo, play name chip and
##   one true line about the play), a progress bar with the key moment marked and the replay speed, letterbox bars, a
##   vignette, a white flash on the impact, and slanted wipes in the team's colours to enter and exit.
##
## The viewer drives it: it sets `enter_p` / `exit_p` (0..1 wipe progress), `play_t` (real seconds into the replay),
## `progress`, `marker`, `rate`, `flash` and calls `queue_redraw()`. It never touches the engine.
##
## Everything is drawn on the 1600x900 design stage scaled into the 8% presentation safe rect (BroadcastSafe), through
## BroadcastCanvas so a test can measure it; letterbox bars, vignette, flash and wipes are full-bleed background.

const NAVY := Color("#070b14")
const AMBER := Color("#f59e0b")
const RED := Color("#ef4444")
const SLANT := 18.0
const BARS := 56.0
const PORTRAIT := 112

var reduced := false
var low := false           # Low quality tier: no vignette, no impact flash
var enter_p := 0.0        # 0..1: wipe that covers the live scene (the scene switches at 0.5)
var exit_p := -1.0        # < 0: not leaving; 0..1: wipe that covers the replay
var play_t := 0.0         # real seconds the replay has been showing
var progress := 0.0       # 0..1 through the clip
var marker := 0.5         # where the key moment sits on the bar
var rate := 1.0           # replay speed
var flash := 0.0          # impact flash 0..1
var remaining := 6.0      # seconds of clip left (replay time)

var info: Dictionary = {}   # {title, tag, sub, desc, team (index), soldier_id}
var colors: Array = []      # [home, away] vivid team colours
var teams: Array = []       # [home, away]
var _portrait: Portrait
var _u := 1.0
var _o := Vector2.ZERO
var _c := BroadcastCanvas.new()


func _init() -> void:
	_c.ci = self
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(p_info: Dictionary, p_teams: Array, p_colors: Array, soldiers: Dictionary) -> void:
	UiKit.install_fonts()
	info = p_info
	teams = p_teams
	colors = p_colors
	var so: Soldier = soldiers.get(int(info["soldier_id"]))
	if so != null:
		_portrait = Portrait.new(so, PORTRAIT, colors[int(info["team"])], teams[int(info["team"])])
		_portrait.visible = false
		add_child(_portrait)


static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _ramp(t: float, t0: float, dur: float) -> float:
	return clampf((t - t0) / maxf(dur, 0.001), 0.0, 1.0)


func _full() -> Rect2:
	return BroadcastSafe.present_full_rect(size)


func _px(p: Vector2) -> Vector2:
	return BroadcastSafe.present_to_px(size, p)


func _para(x0: float, x1: float, y0: float, y1: float, slant := SLANT) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0 + slant, y0), Vector2(x1 + slant, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _text(s: String, at: Vector2, fsize: int, color: Color, font: Font, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	_c.string(font, at + Vector2(0, 2.5), s, align, w, fsize, Color(0, 0, 0, color.a * 0.5))
	_c.string(font, at, s, align, w, fsize, color)


## Shrinks the font until the string fits `w`.
func _fit(s: String, w: float, start: int, font: Font, floor_size := 12) -> int:
	var sz := start
	while sz > floor_size and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > w:
		sz -= 1
	return sz


## How much of the replay graphics are on screen (0 while the live scene is still showing, 0 again once it is back).
func shown() -> float:
	var v := smoothstep(0.42, 0.62, enter_p)
	if exit_p >= 0.0:
		v *= 1.0 - smoothstep(0.38, 0.58, exit_p)
	return v


func _layout_nodes() -> void:
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	if _portrait != null:
		var a := _lt_alpha()
		_portrait.visible = a > 0.02 and enter_p > 0.7 and exit_p < 0.15
		_portrait.size = Vector2(PORTRAIT, PORTRAIT) * _u
		_portrait.position = _px(Vector2(14.0 - (1.0 - a) * 140.0, 706.0))
		_portrait.modulate.a = a


func _lt_alpha() -> float:
	return _ease_out(_ramp(play_t, 0.7, 0.5)) * shown()


func _process(_delta: float) -> void:
	_layout_nodes()
	queue_redraw()


func _draw() -> void:
	if info.is_empty():
		return
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	_c.set_transform(_o, Vector2(_u, _u))
	var v := shown()
	var f := _full()
	if v > 0.0:
		# vignette (darker toward the edges) and letterbox bars
		for i in (0 if low else 4):
			var w := 120.0 * float(4 - i) / 4.0
			var a := 0.1 * v
			_c.bleed_rect(Rect2(f.position.x, f.position.y, w, f.size.y), Color(0, 0, 0, a))
			_c.bleed_rect(Rect2(f.end.x - w, f.position.y, w, f.size.y), Color(0, 0, 0, a))
		var bars := BARS * _ease_out(v)
		_c.bleed_rect(Rect2(f.position.x, f.position.y, f.size.x, bars), NAVY)
		_c.bleed_rect(Rect2(f.position.x, f.end.y - bars, f.size.x, bars), NAVY)
		if flash > 0.01 and not low:
			_c.bleed_rect(f, Color(1, 1, 1, 0.45 * flash))
		_draw_tag(v)
		_draw_lower_third()
		_draw_progress(v)
	_draw_wipe()
	_c.reset_transform()


func _draw_tag(v: float) -> void:
	var a := _ease_out(_ramp(play_t, 0.1, 0.35)) * v
	var x := 10.0 - (1.0 - a) * 80.0
	_c.poly(_para(x, x + 210.0, 24.0, 76.0), Color(RED, a))
	_c.poly(PackedVector2Array([Vector2(x + 34.0, 38.0), Vector2(x + 34.0, 62.0), Vector2(x + 54.0, 50.0)]), Color(1, 1, 1, a))
	_text("REPLAY", Vector2(x + 66.0, 62.0), 34, Color(1, 1, 1, a), UiKit.font_heavy)
	var hint := _ease_out(_ramp(play_t, 1.5, 0.4)) * v
	_text(String(info.get("hint", "SPACE / CLICK  skip")), Vector2(1070.0, 56.0), 20, Color(1, 1, 1, 0.5 * hint), UiKit.font_bold, HORIZONTAL_ALIGNMENT_RIGHT, 520.0)


func _draw_lower_third() -> void:
	var a := _lt_alpha()
	if a <= 0.02:
		return
	var ti: int = info["team"]
	var col: Color = colors[ti]
	var slide := (1.0 - a) * 140.0
	var x0 := 70.0 - slide
	var y0 := 724.0
	var y1 := 836.0
	var w := 840.0
	_c.poly(_para(x0, x0 + w, y0, y1, 16.0), Color(NAVY, 0.94 * a))
	var wash := PackedVector2Array([Vector2(x0 + 16.0, y0), Vector2(x0 + w * 0.7 + 16.0, y0), Vector2(x0 + w * 0.7, y1), Vector2(x0, y1)])
	if a > 0.1:
		_c.poly(wash, Color(col, 0.34 * a))
	_c.poly(_para(x0 + 2.0, x0 + w - 2.0, y1 - 5.0, y1, 16.0), Color(col, a))
	# play name chip
	var chip: String = info["title"]
	var cw := UiKit.font_heavy.get_string_size(chip, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 40.0
	var cx := x0 + 112.0
	_c.poly(_para(cx, cx + cw, 688.0, 724.0, 10.0), Color(AMBER, a))
	_text(chip, Vector2(cx + 20.0, 714.0), 22, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
	# texts
	var tx := x0 + 142.0
	var tw := w - 142.0 - 128.0
	var tag: String = info["tag"]
	_text(tag, Vector2(tx, 776.0), _fit(tag, tw, 46, UiKit.font_heavy, 24), Color(1, 1, 1, a), UiKit.font_heavy)
	var sub: String = info["sub"]
	_text(sub, Vector2(tx, 803.0), _fit(sub, tw, 20, UiKit.font_display, 12), Color(col.lightened(0.25), a), UiKit.font_display)
	var desc: String = info["desc"]
	_text(desc, Vector2(tx, 826.0), _fit(desc, tw, 20, UiKit.font_body, 12), Color("#d5dbe6", a), UiKit.font_body)
	# team logo at the right end
	var logo := UiKit.logo_tex(String((teams[ti] as Team).abbrev))
	if logo != null:
		_c.tex(logo, Rect2(x0 + w - 108.0, y0 + 14.0, 84.0, 84.0), false, Color(1, 1, 1, a))


func _draw_progress(v: float) -> void:
	var a := _ease_out(_ramp(play_t, 0.3, 0.4)) * v
	var x0 := 1000.0
	var x1 := 1590.0
	var y := 866.0
	_c.rect(Rect2(x0, y, x1 - x0, 6.0), Color(1, 1, 1, 0.22 * a))
	_c.rect(Rect2(x0, y, (x1 - x0) * clampf(progress, 0.0, 1.0), 6.0), Color(RED, a))
	var mx := x0 + (x1 - x0) * clampf(marker, 0.0, 1.0)
	_c.poly(PackedVector2Array([Vector2(mx, y - 9.0), Vector2(mx + 7.0, y + 3.0), Vector2(mx, y + 15.0), Vector2(mx - 7.0, y + 3.0)]), Color(AMBER, a))
	var slow := rate < 0.9
	var label := "SLOW MOTION  %.2fx" % rate if slow else "REPLAY  -%s" % _clock(remaining)
	_text(label, Vector2(x0, y - 14.0), 20, Color(AMBER if slow else Color(1, 1, 1, 0.85), a), UiKit.font_bold, HORIZONTAL_ALIGNMENT_RIGHT, x1 - x0)


static func _clock(s: float) -> String:
	var t := maxi(ceili(s), 0)
	return "%d:%02d" % [t / 60, t % 60]


## Slanted wipes in the team's colours: one on the way in (covers the live scene) and one on the way out.
func _draw_wipe() -> void:
	var p := -1.0
	if exit_p >= 0.0:
		p = exit_p
	elif enter_p < 1.0:
		p = enter_p
	if p < 0.0 or p > 1.0:
		return
	var f := _full()
	if reduced:
		_c.bleed_rect(f, Color(0, 0, 0, sin(PI * p)))
		return
	var ti: int = info["team"]
	var col: Color = colors[ti]
	var band := f.size.x * 1.1
	var x0 := lerpf(f.position.x - band - 160.0, f.end.x + 20.0, p)
	_c.bleed = true
	_c.poly(_para(x0, x0 + band, f.position.y, f.end.y, 160.0), col)
	_c.poly(_para(x0 + band * 0.12, x0 + band * 0.12 + 90.0, f.position.y, f.end.y, 160.0), Color(NAVY, 0.9))
	_c.poly(_para(x0 + band * 0.9, x0 + band * 0.9 + 60.0, f.position.y, f.end.y, 160.0), Color(AMBER, 0.95))
	_c.poly(_para(x0 - 50.0, x0 - 24.0, f.position.y, f.end.y, 160.0), Color(1, 1, 1, 0.9))
	_c.bleed = false


## Test hook: where every element sits (stage coordinates) at a sampled moment. `s`: {play_t, progress, rate, ...}.
func measure(s: Dictionary) -> Array:
	_c.rects = []
	_c.record = true
	_c.record_only = true
	enter_p = float(s.get("enter_p", 1.0))
	exit_p = float(s.get("exit_p", -1.0))
	play_t = float(s.get("play_t", 3.0))
	progress = float(s.get("progress", 0.5))
	marker = float(s.get("marker", 0.6))
	rate = float(s.get("rate", 0.25))
	flash = float(s.get("flash", 0.0))
	remaining = float(s.get("remaining", 4.0))
	_layout_nodes()
	_draw()
	var out: Array = _c.rects.duplicate()
	for n in get_children():
		if n is Control and n.visible and n.modulate.a > 0.05:
			out.append({"rect": Rect2((n.position - _o) / _u, n.size / _u), "kind": "node"})
	_c.record = false
	_c.record_only = false
	return out
