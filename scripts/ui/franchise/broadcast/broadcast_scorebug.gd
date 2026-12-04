class_name BroadcastScorebug
extends Control
## Top-centre pro-sport scorebug: [team logo box] [score] [series score + mode / clock tab] [score] [team logo box],
## with a situation strip underneath (sudden-death round pips, KOTH hill state, TDM wipe notice); the KOTH hold bars sit along the top of the two score boxes.
## Pure view: BroadcastHud feeds it through `refresh()` and `notice()`.
## All shapes lean the same way ("/") so the bug reads as one piece. Nothing here is smaller than 14px.

const H := 68.0
const SLANT := 14.0
const GAP := 4.0
const TEAM_W := 92.0
const SCORE_W := 158.0
const MID_W := 214.0
const TAB_H := 34.0
const STRIP_Y := 112.0
const NAVY := Color("#070b14")
const PANEL := Color("#0d1424")
const AMBER := Color("#f59e0b")

var teams: Array = []  # [home, away]
var left := 1  # index into teams shown on the left (away @ home)
var _mode: StringName = MatchEngine.MODE_TDM
var _game := 1
var _score := [0, 0]  # per team index, current game (TDM points / KOTH seconds / SD rounds)
var _series := [0, 0]
var _clock := "0:00"
var _hill := -1
var _round := 1
var _round_winners: Array = []  # sudden-death round winners in order
var _notice := {}
var _t := 0.0


func setup(team_list: Array, left_index := 1) -> void:
	teams = team_list
	left = left_index
	UiKit.install_fonts()
	custom_minimum_size = Vector2(_total_w() + 40.0, STRIP_Y + 90.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _total_w() -> float:
	return TEAM_W * 2.0 + SCORE_W * 2.0 + MID_W + GAP * 4.0 + SLANT


func refresh(engine: MatchEngine) -> void:
	var r := engine.result()
	var winners: Array = []
	for rd in r.rounds:
		winners.append(int(rd["winner"]))
	show_state(engine.mode(), engine.game_number(), engine.game_score(), [r.score[0], r.score[1]],
		MatchEngine._fmt_secs(engine.clock_s()), engine.hill_state(), engine.round_number(), winners)


## The same view fed by plain values (the first-person career match has no MatchEngine): game mode, game number, score of
## the current game per team, series score, clock text, hill state (-1 open, 0 / 1 holder, other = contested), round number and
## the sudden-death round winners so far.
func show_state(mode: StringName, game: int, score: Array, series: Array, clock: String, hill: int, round_n: int,
		round_winners: Array) -> void:
	_mode = mode
	_game = maxi(game, 1)
	_score = [score[0], score[1]]
	_series = [series[0], series[1]]
	_clock = clock
	_hill = hill
	_round = round_n
	_round_winners = round_winners.duplicate()
	queue_redraw()


## Flash a short banner under the bug (team wipe, ...).
func notice(text: String, color: Color, secs := 3.0) -> void:
	_notice = {"text": text, "color": color, "until": _t + secs, "born": _t}


func tick(dt: float) -> void:
	_t += dt
	if not _notice.is_empty() or _t - dt < 0.0:
		queue_redraw()
	if not _notice.is_empty() and _t > _notice["until"]:
		_notice = {}


# --- drawing -----------------------------------------------------------------------------

func _para(x0: float, x1: float, y0: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0 + SLANT, y0), Vector2(x1 + SLANT, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _text(s: String, at: Vector2, size: int, color: Color, font: Font, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string_outline(font, at, s, align, w, size, 0, Color(0, 0, 0, 0))
	draw_string(font, at + Vector2(0, 2), s, align, w, size, Color(0, 0, 0, 0.45))
	draw_string(font, at, s, align, w, size, color)


func _draw() -> void:
	if teams.size() < 2:
		return
	var font_h: Font = UiKit.font_heavy
	var font_d: Font = UiKit.font_display
	var x := (size.x - _total_w()) / 2.0
	var cx := size.x / 2.0
	var li := left
	var ri := 1 - left
	# left half
	var x_team_l := x
	var x_score_l := x_team_l + TEAM_W + GAP
	var x_mid := x_score_l + SCORE_W + GAP
	var x_score_r := x_mid + MID_W + GAP
	var x_team_r := x_score_r + SCORE_W + GAP
	_team_box(x_team_l, li)
	_score_box(x_score_l, li, true, font_h, font_d)
	_mid_box(x_mid, font_h, font_d)
	_score_box(x_score_r, ri, false, font_h, font_d)
	_team_box(x_team_r, ri)
	_tab(cx, font_h, font_d)
	_situation(cx, font_h, font_d)


func _team_box(x: float, ti: int) -> void:
	var t: Team = teams[ti]
	var pts := _para(x, x + TEAM_W, 0.0, H)
	draw_colored_polygon(pts, UiKit.accent_of(t).darkened(0.5))
	var tex := UiKit.logo_tex(t.abbrev)
	if tex != null:
		# Cover-fit: scale so the logo fills the whole box, crop what overflows, nudge in a little for punch.
		var zoom := 1.18
		var box := Vector2(TEAM_W + SLANT, H)
		var src_w := 1.0 / zoom
		var src_h := src_w * box.y / box.x
		var u0 := (1.0 - src_w) / 2.0
		var v0 := (1.0 - src_h) / 2.0
		var uvs := PackedVector2Array()
		for p in pts:
			var rel := Vector2((p.x - x) / box.x, p.y / box.y)
			uvs.append(Vector2(u0 + rel.x * src_w, v0 + rel.y * src_h))
		var cols := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
		draw_polygon(pts, cols, uvs, tex)
	# thin team-colour edge underneath
	var acc := UiKit.accent_of(t)
	draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT * 0.94, H - 4.0), Vector2(x + TEAM_W + SLANT * 0.94, H - 4.0), Vector2(x + TEAM_W, H), Vector2(x, H)]), acc)


func _score_text(ti: int) -> String:
	var v: float = _score[ti]
	return MatchEngine._fmt_secs(v) if _mode == MatchEngine.MODE_KOTH else str(int(v))


func _score_box(x: float, ti: int, is_left: bool, font_h: Font, font_d: Font) -> void:
	var t: Team = teams[ti]
	draw_colored_polygon(_para(x, x + SCORE_W, 0.0, H), PANEL)
	# team-colour wash fading in from the logo side
	var acc := UiKit.accent_of(t)
	var wash := _para(x, x + SCORE_W, 0.0, H)
	var cols := PackedColorArray()
	var edge := Color(UiKit.accent_of(t), 0.38)
	var clear := Color(UiKit.accent_of(t), 0.0)
	var left_pts := [true, false, false, true]  # TL TR BR BL: which sit on the left of the box
	for k in 4:
		var on_left: bool = left_pts[k]
		cols.append(edge if on_left == is_left else clear)
	draw_polygon(wash, cols)
	var lead: bool = _score[ti] > _score[1 - ti]
	var col := Color.WHITE if lead or _score[ti] == _score[1 - ti] else Color("#b8c2d4")
	var abbr_col := Color(acc.lightened(0.15), 1.0)
	var score_s := _score_text(ti)
	var sz := 48 if score_s.length() <= 2 else 40
	if is_left:
		_text(t.abbrev, Vector2(x + SLANT + 12.0, 40.0), 22, abbr_col, font_d)
		_text(score_s, Vector2(x + 4.0, 53.0), sz, col, font_h, HORIZONTAL_ALIGNMENT_RIGHT, SCORE_W - 12.0)
	else:
		_text(t.abbrev, Vector2(x + SCORE_W - 48.0, 40.0), 22, abbr_col, font_d, HORIZONTAL_ALIGNMENT_RIGHT, 46.0 + 0.0)
		_text(score_s, Vector2(x + SLANT + 12.0, 53.0), sz, col, font_h)
	if _mode == MatchEngine.MODE_KOTH:
		_hold_bar(x, ti, is_left)
	# lead bar
	if lead and _mode != MatchEngine.MODE_KOTH:
		draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT + 2.0, 0), Vector2(x + SCORE_W + SLANT - 2.0, 0), Vector2(x + SCORE_W + SLANT - 4.0, 4.0), Vector2(x + SLANT, 4.0)]), acc)


func _mid_box(x: float, font_h: Font, font_d: Font) -> void:
	draw_colored_polygon(_para(x, x + MID_W, 0.0, H), NAVY)
	draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT, 0), Vector2(x + MID_W + SLANT, 0), Vector2(x + MID_W + SLANT - 1.0, 3.0), Vector2(x + SLANT - 1.0, 3.0)]), AMBER)
	var c := x + MID_W / 2.0 + SLANT / 2.0
	var li := left
	var ri := 1 - left
	# series score: games won, best of 3
	_text(str(_series[li]), Vector2(c - 70.0, 44.0), 42, Color.WHITE, font_h, HORIZONTAL_ALIGNMENT_CENTER, 48.0)
	_text("-", Vector2(c - 12.0, 41.0), 34, Color("#8b97ab"), font_h, HORIZONTAL_ALIGNMENT_CENTER, 24.0)
	_text(str(_series[ri]), Vector2(c + 22.0, 44.0), 42, Color.WHITE, font_h, HORIZONTAL_ALIGNMENT_CENTER, 48.0)
	_text("SERIES", Vector2(c - 50.0, 62.0), 14, Color("#8b97ab"), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 100.0)
	# win pips beside each number
	for side in 2:
		var ti := li if side == 0 else ri
		var t: Team = teams[ti]
		for g in MatchEngine.GAMES_TO_WIN:
			var px := c + (-84.0 - g * 0.0 if side == 0 else 84.0)
			var py := 20.0 + g * 16.0
			var filled: bool = g < _series[ti]
			var cc := UiKit.accent_of(t)
			draw_circle(Vector2(px, py), 5.0, cc if filled else Color(1, 1, 1, 0.14))


func _tab(cx: float, font_h: Font, font_d: Font) -> void:
	var w := MID_W - 24.0
	var x := cx - w / 2.0 - SLANT / 2.0
	var y0 := H + 3.0
	var pts := PackedVector2Array([Vector2(x + SLANT * 0.5, y0), Vector2(x + w - SLANT * 0.0, y0), Vector2(x + w - SLANT * 0.5, y0 + TAB_H), Vector2(x, y0 + TAB_H)])
	draw_colored_polygon(pts, PANEL)
	# amber mode chip on the left, game number inside the tab, clock on the right
	var chip_w := 76.0
	var chip := PackedVector2Array([Vector2(x + SLANT * 0.5 + 6.0, y0 + 4.0), Vector2(x + 6.0 + chip_w + SLANT * 0.5, y0 + 4.0), Vector2(x + 6.0 + chip_w, y0 + TAB_H - 4.0), Vector2(x + 6.0, y0 + TAB_H - 4.0)])
	draw_colored_polygon(chip, AMBER)
	var mode_s: String = MatchEngine.MODE_SHORT.get(_mode, "TDM")
	draw_string(font_h, Vector2(x + 6.0 + 4.0, y0 + 25.0), mode_s, HORIZONTAL_ALIGNMENT_CENTER, chip_w, 20, Color("#1a1204"))
	_text(_clock, Vector2(x + 6.0 + chip_w + 8.0, y0 + 26.0), 24, Color.WHITE, font_h, HORIZONTAL_ALIGNMENT_CENTER, w - chip_w - 20.0)


func _situation(cx: float, font_h: Font, font_d: Font) -> void:
	var y := STRIP_Y
	if _mode == MatchEngine.MODE_KOTH:
		_hill_label(cx)
		y += 24.0
	elif _mode == MatchEngine.MODE_SUDDEN_DEATH:
		_sd_strip(cx, y, font_h, font_d)
		y += 48.0
	if not _notice.is_empty():
		_notice_banner(cx, y if _mode != MatchEngine.MODE_TDM else STRIP_Y, font_h)


## KOTH: each team's hold progress is a bar along the top of its score box, above the score: it fills from the middle outward
## in the team colour as the team holds the hill, with a bright cap while that team holds it right now.
func _hold_bar(x: float, ti: int, is_left: bool) -> void:
	var t: Team = teams[ti]
	var acc := UiKit.accent_of(t)
	var frac := clampf(float(_score[ti]) / MatchEngine.KOTH_HOLD_TO_WIN_S, 0.0, 1.0)
	var x0 := x + SLANT * 0.7 + 4.0
	var w := SCORE_W - SLANT * 0.7 - 12.0
	var y0 := 6.0
	var bh := 9.0
	draw_rect(Rect2(x0, y0, w, bh), Color(1, 1, 1, 0.12))
	var fw := w * frac
	var fx := x0 + (w - fw if is_left else 0.0)
	draw_rect(Rect2(fx, y0, fw, bh), acc)
	if _hill == ti or _hill == 2:
		var cap_x := fx if is_left else fx + fw - 3.0
		draw_rect(Rect2(cap_x, y0 - 2.0, 3.0, bh + 4.0), Color.WHITE if _hill == ti else AMBER)


## KOTH hill state as plain text under the clock tab (no box): HILL OPEN, CONTESTED or the holder.
func _hill_label(cx: float) -> void:
	var state := "HILL OPEN"
	var col := Color("#8b97ab")
	if _hill == 2:
		state = "CONTESTED"
		col = AMBER
	elif _hill >= 0:
		state = "%s HOLD" % teams[_hill].abbrev
		col = UiKit.accent_of(teams[_hill]).lightened(0.2)
	var p := Vector2(cx - 90.0 + SLANT * 0.3, STRIP_Y + 8.0)
	_text(state, p, 17, col, UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 180.0)


func _sd_strip(cx: float, y: float, font_h: Font, font_d: Font) -> void:
	var n := MatchEngine.MAX_ROUNDS
	var w := 400.0
	var x := cx - w / 2.0
	draw_colored_polygon(_para(x, x + w, y, y + 40.0), Color(PANEL, 0.94))
	_text("ROUND %d OF %d" % [clampi(_round, 1, n), n], Vector2(x + SLANT + 14.0, y + 28.0), 20, Color.WHITE, font_h)
	for i in n:
		var px := x + w - 26.0 - (n - 1 - i) * 24.0
		var py := y + 20.0
		var pts := PackedVector2Array([Vector2(px, py - 8.0), Vector2(px + 8.0, py), Vector2(px, py + 8.0), Vector2(px - 8.0, py)])
		if i < _round_winners.size():
			draw_colored_polygon(pts, UiKit.accent_of(teams[_round_winners[i]]))
		else:
			draw_colored_polygon(pts, Color(1, 1, 1, 0.12))
			if i == _round_winners.size():
				pts.append(pts[0])
				draw_polyline(pts, AMBER, 2.0)


func _notice_banner(cx: float, y: float, font_h: Font) -> void:
	var s: String = _notice["text"]
	var col: Color = _notice["color"]
	var age := _t - float(_notice["born"])
	var left_t: float = float(_notice["until"]) - _t
	var a := clampf(minf(age / 0.18, left_t / 0.35), 0.0, 1.0)
	var w := font_h.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 56.0
	var x := cx - w / 2.0
	var slide := (1.0 - clampf(age / 0.18, 0.0, 1.0)) * -10.0
	draw_colored_polygon(_para(x, x + w, y + slide, y + slide + 38.0), Color(NAVY, 0.95 * a))
	draw_colored_polygon(PackedVector2Array([Vector2(x + SLANT, y + slide), Vector2(x + SLANT + 6.0, y + slide), Vector2(x + 6.0, y + slide + 38.0), Vector2(x, y + slide + 38.0)]), Color(col, a))
	draw_string(font_h, Vector2(x + 28.0, y + slide + 28.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, a))
