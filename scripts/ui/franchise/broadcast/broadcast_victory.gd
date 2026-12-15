class_name BroadcastVictory
extends Control
## Pro-sport "final whistle" sequence drawn over the 3D viewer once a watched match ends (about 10 s, skippable):
##   FINAL slam (both logos, series score, winner highlighted)  ->  winner celebration (3D camera + confetti, the
##   viewer drives that)  ->  PLAYER OF THE MATCH (portrait, 3D hero on a podium, stat count-up, best stat, one line
##   on why)  ->  MATCH LEADERS per team + the Continue to Results button.
## Slanted wipes in the team colours join the beats. Space / Enter / click skips to the leaders slide, then continues.
##
## Pure view over MatchResult / MatchEngine: it never touches engine state or RNG.
##
## Signals for the host: `beat_started(beat)` (the 3D side reacts), `cue(name)` audio hooks (&"slam", &"whoosh",
## &"flash", &"mvp_reveal", &"count_tick", &"ready", &"continue"; also forwarded to `Fx.cue`), `continued`.

signal beat_started(beat: int)
signal cue(name: StringName)
signal continued
## WATCH HIGHLIGHTS was pressed (only offered when `has_highlights` is set before `setup`).
signal highlights_requested

enum Beat { FINAL, CELEBRATION, MVP, LEADERS }

## Seconds at which each beat takes over (the wipe covers the screen at that moment).
## Start second of each beat: the final score holds 3 s, the celebration 4 s and the player of the match 5 s.
const BEAT_AT := [0.0, 3.0, 7.0, 14.0]   # MVP beat holds 7 s
const WIPE_S := 0.62
const NAVY := Color("#070b14")
const PANEL := Color("#0d1424")
const AMBER := Color("#f59e0b")
const SLANT := 22.0
const COUNT_S := 1.9
const COUNT_AT := 1.3          # into the MVP beat
## Rows per team on the leaders slide: the whole five, ordered by match impact.
const LEADER_ROWS := 5
const LEADER_Y := 288.0
const LEADER_STEP := 90.0
const LEADER_H := 80.0

var result: MatchResult
var teams: Array = []        # [home, away] (Team)
var colors: Array = []       # [home, away] HUD colours (kit, readable)
var mvp: MatchEngine.Combatant
var mvp_team := 0
var winner := 0
## Skip the flash and pulsing (the "Reduce animations" setting).
var reduced := false

var _t := 0.0
var _beat := -1
## Recap mode (a simmed match shown after the fact, no 3D scene behind it): the celebration beat is skipped.
var recap := false
var _u := 1.0                # stage scale (BroadcastSafe): 1600x900 design -> viewport pixels
var _o := Vector2.ZERO       # stage origin in viewport pixels
var _c := BroadcastCanvas.new()   # drawing front: forwards to draw_* and can record element rects
var _stats: Array = []       # rows: {label, value, fmt, bar, best, bad}
var _why := ""
var _best_key := ""
var _best_led := false
var _best_tied := false
var _best_rank := 1
var _leaders: Array = [[], []]   # per team index: rows {id, tag, k, d, a, dmg, impact, mvp}
var _portrait: Portrait
var _mini: Array = []        # [{node, team, idx}]
var _button: Button
var has_highlights := false  # the viewer has a highlight reel: the leaders slide offers WATCH HIGHLIGHTS beside Continue
var _hl_button: Button
var _ticks := 0
var _cue_fired := {}


## `known` = combatants the caller has seen over the whole match (a substitute who left the floor is no longer in engine.squads).
## `engine` may be null (the first-person career match has none): every player is then read from the result's box score rows.
func setup(r: MatchResult, engine: MatchEngine, hud_colors: Array, known: Dictionary = {}) -> void:
	result = r
	teams = r.teams
	colors = hud_colors
	winner = r.winner_index
	var by_id := known.duplicate()
	if engine != null:
		for squad in engine.squads:
			for c in squad:
				by_id[c.soldier.id] = c
	for ti in 2:
		for row in r.players_used(ti):   # substitutes who left the floor before the end still lead the match
			if not by_id.has(row["id"]) and row["soldier"] != null:
				by_id[row["id"]] = _stub(row, ti)
	mvp = by_id.get(r.mvp_id)
	if mvp != null:
		mvp_team = mvp.team
	reduced = Fx.is_reduced()
	_build_stats()
	_build_leaders(by_id)
	UiKit.install_fonts()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if mvp != null:
		_portrait = Portrait.new(mvp.soldier, 300, colors[mvp_team], teams[mvp_team])
		_portrait.visible = false
		_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_portrait)
	_button = UiKit.primary_button("Continue to Results", func(): _continue(), 22)
	_button.visible = false
	add_child(_button)
	if has_highlights:
		_hl_button = UiKit.button("Watch Highlights", func(): highlights_requested.emit(), 22)
		_hl_button.visible = false
		add_child(_hl_button)
	for i in 2:
		var rows: Array = _leaders[i]
		for k in rows.size():
			var c: MatchEngine.Combatant = by_id[rows[k]["id"]]
			var p := Portrait.new(c.soldier, 52, colors[i], teams[i])
			p.visible = false
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(p)
			_mini.append({"node": p, "team": i, "idx": k})


## Start the sequence (call once, after adding to the tree).
func start() -> void:
	_t = 0.0
	_enter_beat(Beat.FINAL)


## Jump the clock (storyboard tool and skip).
func seek(t: float) -> void:
	_t = t


func _process(delta: float) -> void:
	_t += delta
	if recap and _t >= BEAT_AT[Beat.CELEBRATION] and _t < BEAT_AT[Beat.MVP]:
		_t = BEAT_AT[Beat.MVP]   # the recap has no 3D stage: straight from the final score to the player of the match
	while _beat + 1 <= Beat.LEADERS and _t >= BEAT_AT[_beat + 1]:
		_enter_beat(_beat + 1)
	_fire_timed_cues()
	_layout_nodes()
	queue_redraw()


func _enter_beat(b: int) -> void:
	_beat = b
	beat_started.emit(b)
	if b == Beat.MVP:
		_emit_cue(&"mvp_reveal")
	elif b == Beat.LEADERS:
		_emit_cue(&"whoosh")


func _fire_timed_cues() -> void:
	if not _cue_fired.has("slam") and _t >= 0.5:
		_cue_fired["slam"] = true
		_emit_cue(&"slam")
		if not reduced:
			_emit_cue(&"flash")
	for i in [1, 2, 3]:
		var key := "wipe%d" % i
		if not _cue_fired.has(key) and _t >= BEAT_AT[i] - WIPE_S * 0.5:
			_cue_fired[key] = true
			_emit_cue(&"whoosh")
	if _beat == Beat.MVP:
		var n := int(_count_progress() * 12.0)
		if n > _ticks:
			_ticks = n
			_emit_cue(&"count_tick")
	if _beat == Beat.LEADERS and not _cue_fired.has("ready") and _t >= BEAT_AT[3] + 1.0:
		_cue_fired["ready"] = true
		_emit_cue(&"ready")


func _emit_cue(n: StringName) -> void:
	cue.emit(n)
	Fx.cue(n)


func _unhandled_input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_START]):
		accept_event()
		_advance()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_advance()


## First press skips to the leaders slide, the next one continues.
func _advance() -> void:
	if _beat < Beat.LEADERS:
		_t = BEAT_AT[Beat.LEADERS] + 0.8
		return
	if _t >= BEAT_AT[3] + 1.0:
		_continue()


func _continue() -> void:
	_emit_cue(&"continue")
	continued.emit()


## Hide and freeze while the highlight reel plays (`pause_for_highlights`), then back on the leaders slide, buttons up.
func pause_for_highlights() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED


func resume_from_highlights() -> void:
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	_t = maxf(_t, BEAT_AT[Beat.LEADERS] + 1.5)
	while _beat + 1 <= Beat.LEADERS and _t >= BEAT_AT[_beat + 1]:
		_enter_beat(_beat + 1)
	_layout_nodes()
	if _button != null:
		_button.grab_focus()


# --- data -----------------------------------------------------------------------------------------

func _build_stats() -> void:
	if mvp == null:
		return
	var b: Dictionary = result.box[mvp.soldier.id]
	var koth := not result.game_of(MatchEngine.MODE_KOTH).is_empty()
	var maxes := {"kills": 0.0, "deaths": 0.0, "assists": 0.0, "damage": 0.0, "headshots": 0.0, "saves": 0.0, "hill_s": 0.0, "impact": 0.0}
	for id in result.box:
		var ln: Dictionary = result.box[id]
		for k in ["kills", "deaths", "assists", "damage", "headshots", "saves", "hill_s"]:
			maxes[k] = maxf(maxes[k], float(ln.get(k, 0)))
		maxes["impact"] = maxf(maxes["impact"], MatchResult.impact(ln))
	var acc := 0.0 if b["shots"] == 0 else 100.0 * float(b["hits"]) / float(b["shots"])
	var rows := [
		["KILLS", float(b["kills"]), "n", maxes["kills"], "kills"],
		["DEATHS", float(b["deaths"]), "n", maxes["deaths"], ""],
		["ASSISTS", float(b["assists"]), "n", maxes["assists"], "assists"],
		["DAMAGE", float(b["damage"]), "n", maxes["damage"], "damage"],
		["HEADSHOTS", float(b["headshots"]), "n", maxes["headshots"], "headshots"],
		["HIT %", acc, "pct", 100.0, ""],
		["SAVES", float(b["saves"]), "n", maxes["saves"], "saves"],
	]
	if koth:
		rows.append(["HILL TIME", float(b.get("hill_s", 0.0)), "secs", maxes["hill_s"], "hill_s"])
	rows.append(["IMPACT", MatchResult.impact(b), "n", maxes["impact"], ""])
	# Best stat: the first of kills, damage, assists, headshots, saves, hill time he leads the match in (ties count as
	# leading), else the one where he ranks best among the ten.
	var order := ["kills", "damage", "assists", "headshots", "saves"]
	if koth:
		order.append("hill_s")
	var best_key := ""
	for key in order:
		if float(b.get(key, 0)) > 0.0 and float(b.get(key, 0)) >= maxes[key]:
			best_key = key
			break
	if best_key == "":
		var best_rank := 99
		for key in order:
			var rk := _rank_of(key, float(b.get(key, 0)))
			if rk < best_rank and float(b.get(key, 0)) > 0.0:
				best_rank = rk
				best_key = key
		if best_key == "":
			best_key = "kills"
	_best_key = best_key
	var v := float(b.get(best_key, 0))
	_best_led = v > 0.0 and v >= maxes[best_key]
	_best_rank = _rank_of(best_key, v)
	_best_tied = _best_led and _count_equal(best_key, v) > 1
	for r in rows:
		_stats.append({"label": r[0], "key": r[4], "value": r[1], "fmt": r[2], "bar": clampf(r[1] / maxf(r[3], 0.001), 0.0, 1.0),
			"best": r[4] != "" and r[4] == best_key, "bad": r[0] == "DEATHS",
			"led": r[0] != "DEATHS" and r[0] != "HIT %" and r[1] > 0.0 and r[1] >= r[3]})
	_why = _why_line(best_key, b)
	if mvp_team != winner:
		_why = "In defeat: " + _why.substr(0, 1).to_lower() + _why.substr(1)


## 1 = most in the match (ties share the rank).
func _rank_of(key: String, v: float) -> int:
	var ahead := 0
	for id in result.box:
		if float(result.box[id].get(key, 0)) > v:
			ahead += 1
	return ahead + 1


func _count_equal(key: String, v: float) -> int:
	var n := 0
	for id in result.box:
		if is_equal_approx(float(result.box[id].get(key, 0)), v):
			n += 1
	return n


static func _ordinal(n: int) -> String:
	return "%d%s" % [n, "th" if n % 100 in [11, 12, 13] else ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]]


## One true sentence about the best stat: leading, tied for the lead, or his rank.
func _why_line(key: String, b: Dictionary) -> String:
	var n := int(b.get(key, 0))
	var things := {"kills": "kills", "damage": "damage", "assists": "assists", "headshots": "headshots", "saves": "saves"}
	var noun: String = things.get(key, "")
	if key == "hill_s":
		var held := MatchEngine._fmt_secs(float(b.get("hill_s", 0.0)))
		if _best_led:
			return ("Joint-longest on the hill: %s" if _best_tied else "Held the hill longest: %s") % held
		return "%s most hill time in the match: %s" % [_ordinal(_best_rank), held]
	if _best_led and _best_tied:
		return "Tied for the match lead with %d %s" % [n, noun]
	if _best_led:
		return "Led the match with %d %s" % [n, noun]
	return "%d %s, %s most in the match" % [n, noun, _ordinal(_best_rank)]


## A combatant stand-in for a player who is no longer on the floor (the screens read only soldier, team and role).
func _stub(row: Dictionary, ti: int) -> MatchEngine.Combatant:
	var c := MatchEngine.Combatant.new()
	c.soldier = row["soldier"]
	c.team = ti
	c.slot_id = row["slot"]
	c.role = result.teams[ti].scheme.role_for_slot(row["slot"])
	return c


## The top LEADER_ROWS of each team by impact, whoever played (starters or substitutes): MatchResult.top_performers.
func _build_leaders(_by_id: Dictionary) -> void:
	for i in 2:
		for row: Dictionary in result.top_performers(i, LEADER_ROWS):
			var b: Dictionary = row["line"]
			_leaders[i].append({"id": row["id"], "tag": row["soldier"].tag(), "k": b["kills"], "d": b["deaths"], "a": b["assists"],
				"dmg": int(b["damage"]), "impact": int(row["impact"]), "mvp": row["id"] == result.mvp_id})


# --- easing / helpers -----------------------------------------------------------------------------

static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _ease_back(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)


static func _ramp(t: float, t0: float, dur: float) -> float:
	return clampf((t - t0) / maxf(dur, 0.001), 0.0, 1.0)


## 0..1 progress of the stat count-up.
func _count_progress() -> float:
	if reduced:
		return 1.0 if _t >= BEAT_AT[2] + COUNT_AT else 0.0
	return _ease_out(_ramp(_t - BEAT_AT[2], COUNT_AT, COUNT_S))


func _vw() -> float:
	return BroadcastSafe.DESIGN.x   # the stage is always 1600 wide; the viewport remainder is centred (see BroadcastSafe)


## The whole viewport in stage coordinates: backdrops, bars, wipes and flashes are drawn over it.
func _full() -> Rect2:
	return BroadcastSafe.present_full_rect(size)


## A stage point in viewport pixels (for child Controls).
func _px(p: Vector2) -> Vector2:
	return BroadcastSafe.present_to_px(size, p)


func _text(s: String, at: Vector2, fsize: int, color: Color, font: Font, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	_c.string(font, at + Vector2(0, 2.5), s, align, w, fsize, Color(0, 0, 0, color.a * 0.5))
	_c.string(font, at, s, align, w, fsize, color)


func _para(x0: float, x1: float, y0: float, y1: float, slant := SLANT) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0 + slant, y0), Vector2(x1 + slant, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _logo(abbrev: String, rect: Rect2, a := 1.0) -> void:
	var tex := UiKit.logo_tex(abbrev)
	if tex != null:
		_c.tex(tex, rect, false, Color(1, 1, 1, a))


func _on_dark(c: Color) -> Color:
	return Color.WHITE if c.get_luminance() < 0.6 else Color("#10141c")


# --- layout of child nodes ---------------------------------------------------------------------------

func _leader_col_x(team: int, vw: float) -> float:
	# away (team 1) on the left, home on the right, like the scorebug
	return vw * 0.5 - 640.0 - 30.0 if team == 1 else vw * 0.5 + 30.0


func _layout_nodes() -> void:
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	var vw := _vw()
	if _portrait != null:
		var in_mvp := _beat == Beat.MVP
		_portrait.visible = in_mvp
		if in_mvp:
			var slide := _ease_out(_ramp(_t - BEAT_AT[2], 0.45, 0.7))
			var d := 330.0 * _u
			_portrait.size = Vector2(d, d)
			_portrait.position = _px(Vector2(70.0 - (1.0 - slide) * 520.0, 285.0))
			_portrait.modulate.a = slide
	for m in _mini:
		var p: Portrait = m["node"]
		var on := _beat == Beat.LEADERS
		p.visible = on
		if on:
			var tb := _t - BEAT_AT[3]
			var col_x := _leader_col_x(m["team"], vw)
			var row_y: float = LEADER_Y + float(m["idx"]) * LEADER_STEP
			var a := _ease_out(_ramp(tb, 0.35 + m["idx"] * 0.12 + (0.05 if m["team"] == 0 else 0.0), 0.5))
			var ox := (1.0 - a) * (-50.0 if m["team"] == 1 else 50.0)
			p.size = Vector2(56, 56) * _u
			p.position = _px(Vector2(col_x + 84.0 + ox, row_y + 12.0))
			p.modulate.a = a
	if _button != null:
		var show_btn := _beat == Beat.LEADERS and _t >= BEAT_AT[3] + 1.0
		if show_btn and not _button.visible:
			_button.visible = true
			_button.grab_focus()
		var a2 := _ease_back(_ramp(_t - BEAT_AT[3] - 1.0, 0.0, 0.45))
		var bx := vw * 0.5 - 170.0 if _hl_button == null else vw * 0.5 + 10.0
		_button.size = Vector2(340.0, 60.0) * _u
		_button.position = _px(Vector2(bx, 800.0 + (1.0 - a2) * 60.0))
		_button.modulate.a = clampf(a2, 0.0, 1.0)
		if _hl_button != null:
			_hl_button.visible = show_btn
			_hl_button.size = Vector2(340.0, 60.0) * _u
			_hl_button.position = _px(Vector2(vw * 0.5 - 350.0, 800.0 + (1.0 - a2) * 60.0))
			_hl_button.modulate.a = clampf(a2, 0.0, 1.0)


# --- drawing ---------------------------------------------------------------------------------------

func _draw() -> void:
	if result == null or _beat < 0:
		return
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	_c.set_transform(_o, Vector2(_u, _u))
	var vw := _vw()
	match _beat:
		Beat.FINAL:
			_draw_final(vw)
		Beat.CELEBRATION:
			_draw_celebration(vw)
		Beat.MVP:
			_draw_mvp(vw)
		Beat.LEADERS:
			_draw_leaders(vw)
	_draw_wipes(vw)
	if not reduced and _t > 0.5 and _t < 0.95:
		var f := 1.0 - _ramp(_t, 0.5, 0.45)
		_c.bleed_rect(_full(), Color(1, 1, 1, 0.65 * f * f))
	_c.reset_transform()


func _draw_wipes(vw: float) -> void:
	_c.bleed = true
	for i in [1, 2, 3]:
		var t0: float = BEAT_AT[i] - WIPE_S * 0.5
		if _t < t0 or _t > t0 + WIPE_S:
			continue
		var p := (_t - t0) / WIPE_S
		var col: Color = colors[winner] if i < 3 else colors[mvp_team if mvp != null else winner]
		var f := _full()
		var band := f.size.x * 0.95
		var x0 := lerpf(f.position.x - band - 140.0, f.end.x + 20.0, p)
		_c.poly(_para(x0, x0 + band, f.position.y, f.end.y, 140.0), col)
		_c.poly(_para(x0 + band * 0.9, x0 + band * 0.9 + 60.0, f.position.y, f.end.y, 140.0), Color(AMBER, 0.95))
		_c.poly(_para(x0 - 50.0, x0 - 24.0, f.position.y, f.end.y, 140.0), Color(1, 1, 1, 0.9))
	_c.bleed = false


func _draw_final(vw: float) -> void:
	var t := _t
	var out := _ramp(t, BEAT_AT[1] - WIPE_S, WIPE_S)   # fades under the wipe
	_c.bleed_rect(_full(), Color(0.02, 0.03, 0.07, _ramp(t, 0.0, 0.45) * 0.62))
	var bars := _ease_out(_ramp(t, 0.0, 0.5)) * 70.0
	_c.bleed_rect(Rect2(_full().position.x, _full().position.y, _full().size.x, bars), NAVY)
	_c.bleed_rect(Rect2(_full().position.x, _full().end.y - bars, _full().size.x, bars), NAVY)
	var cx := vw * 0.5
	# FINAL slam
	var slam := _ramp(t, 0.15, 0.4)
	var sc := lerpf(3.2, 1.0, _ease_back(slam)) if not reduced else 1.0
	var fa := _ramp(t, 0.15, 0.15) * (1.0 - out)
	var fh: Font = UiKit.font_heavy
	var fs := int(250.0 * sc)
	var fw := fh.get_string_size("FINAL", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text("FINAL", Vector2(cx - fw * 0.5, 330.0 + (sc - 1.0) * 60.0), fs, Color(1, 1, 1, fa), fh)
	var sl := _ease_out(_ramp(t, 0.5, 0.5))
	_c.poly(_para(cx - 330.0 * sl, cx + 330.0 * sl, 346.0, 356.0, 10.0), Color(AMBER, fa))
	# team boxes: away left, home right
	var y0 := 400.0
	var h := 190.0
	for k in 2:
		var ti := 1 - k    # k = 0 is the left slot = away (team 1)
		var slide := _ease_out(_ramp(t, 0.75 + k * 0.1, 0.55))
		var won := ti == winner
		var bw := 560.0
		var x0 := cx - 40.0 - bw if k == 0 else cx + 40.0
		x0 += (1.0 - slide) * (-420.0 if k == 0 else 420.0)
		var col: Color = colors[ti]
		var a := slide * (1.0 - out) * (1.0 if won else 0.72)
		_c.poly(_para(x0, x0 + bw, y0, y0 + h), Color(NAVY, 0.92 * a))
		_c.poly(_para(x0, x0 + 14.0, y0, y0 + h), Color(col, a))
		if won:
			_c.poly(_para(x0 + 14.0, x0 + bw, y0, y0 + h), Color(col, 0.28 * a))
			_c.polyline(PackedVector2Array([Vector2(x0 + SLANT, y0), Vector2(x0 + bw + SLANT, y0), Vector2(x0 + bw, y0 + h), Vector2(x0, y0 + h), Vector2(x0 + SLANT, y0)]), Color(AMBER, a), 4.0)
		_logo(teams[ti].abbrev, Rect2(x0 + 40.0, y0 + 20.0, 150.0, 150.0), a)
		var nm: String = teams[ti].name.to_upper()
		var nsize := 46
		while nsize > 26 and UiKit.font_heavy.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nsize).x > bw - 330.0:
			nsize -= 2
		_text(nm, Vector2(x0 + 214.0, y0 + 74.0), nsize, Color(1, 1, 1, a), UiKit.font_heavy)
		_text(teams[ti].abbrev, Vector2(x0 + 214.0, y0 + 124.0), 34, Color(col.lightened(0.15), a), UiKit.font_display)
		var num: int = result.score[ti]
		_text(str(num), Vector2(x0 + bw - 90.0, y0 + 140.0), 120, Color(1, 1, 1, a if won else a * 0.7), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 70.0)
		if won:
			var chip := _ease_back(_ramp(t, 1.3, 0.4))
			var cw := 150.0 * chip
			_c.poly(_para(x0 + 214.0, x0 + 214.0 + cw, y0 - 18.0, y0 + 14.0, 8.0), Color(AMBER, a))
			if chip > 0.9:
				_text("WINNER", Vector2(x0 + 232.0, y0 + 8.0), 24, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
	var chips := _ease_out(_ramp(t, 1.7, 0.5)) * (1.0 - out)
	if chips > 0.01:
		var parts: Array = []
		for g in result.games:
			parts.append("%s  %s" % [MatchEngine.MODE_SHORT.get(g["mode"], "G"), MatchResult.game_score_text(g, true)])
		var line := "     |     ".join(parts)
		var lw: float = UiKit.font_bold.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		_text(line, Vector2(cx - lw * 0.5, 650.0 + (1.0 - chips) * 24.0), 30, Color(0.85, 0.89, 0.95, chips), UiKit.font_bold)


func _draw_celebration(vw: float) -> void:
	var tb := _t - BEAT_AT[1]
	var bars := 70.0 * _ease_out(_ramp(tb, 0.0, 0.5))
	_c.bleed_rect(Rect2(_full().position.x, _full().position.y, _full().size.x, bars), NAVY)
	_c.bleed_rect(Rect2(_full().position.x, _full().end.y - bars, _full().size.x, bars), NAVY)
	var col: Color = colors[winner]
	var slide := _ease_out(_ramp(tb, 0.5, 0.6))
	var x0 := 70.0 - (1.0 - slide) * 700.0
	var y0 := 680.0
	_c.poly(_para(x0, x0 + 800.0, y0, y0 + 120.0), Color(NAVY, 0.92))
	_c.poly(_para(x0, x0 + 14.0, y0, y0 + 120.0), col)
	_c.poly(_para(x0 + 14.0, x0 + 800.0, y0, y0 + 120.0), Color(col, 0.22))
	_logo(teams[winner].abbrev, Rect2(x0 + 36.0, y0 + 10.0, 100.0, 100.0), slide)
	var s2 := _ease_out(_ramp(tb, 0.75, 0.5))
	_text("%s WIN THE SERIES" % teams[winner].name.to_upper(), Vector2(x0 + 160.0 + (1.0 - s2) * 60.0, y0 + 60.0), 40, Color(1, 1, 1, s2), UiKit.font_heavy)
	_text("%d - %d" % [result.score[winner], result.score[1 - winner]], Vector2(x0 + 160.0 + (1.0 - s2) * 60.0, y0 + 102.0), 32, Color(AMBER, s2), UiKit.font_bold)
	var skip := _ramp(tb, 1.2, 0.5)
	_text("SPACE  skip", Vector2(vw - 230.0, 872.0), 20, Color(1, 1, 1, 0.5 * skip), UiKit.font_bold)


func _draw_mvp(vw: float) -> void:
	var tb := _t - BEAT_AT[2]
	var col: Color = colors[mvp_team]
	var won := mvp_team == winner
	var chip_col := AMBER if won else Color("#c3cbd8")
	var vig := _ramp(tb, 0.0, 0.5)
	# soft side scrims behind the read-outs, feathered out towards the MVP in the middle (no hard-edged centre column)
	var fy := _full().position.y
	var fh := _full().size.y
	_c.bleed_rect(Rect2(_full().position.x, fy, 420.0 - _full().position.x, fh), Color(NAVY, 0.55 * vig))
	_c.bleed_rect(Rect2(vw - 540.0, fy, _full().end.x - (vw - 540.0), fh), Color(NAVY, 0.55 * vig))
	var clear := Color(NAVY, 0.0)
	_c.bleed_hgrad(Rect2(420.0, fy, 280.0, fh), Color(NAVY, 0.55 * vig), clear)
	_c.bleed_hgrad(Rect2(vw - 700.0, fy, 160.0, fh), clear, Color(NAVY, 0.55 * vig))
	var h := _ease_out(_ramp(tb, 0.15, 0.55))
	var cw := 640.0 * h
	_c.poly(_para(vw * 0.5 - 320.0, vw * 0.5 - 320.0 + cw, 46.0, 118.0), chip_col)
	if h > 0.85:
		_text("PLAYER OF THE MATCH", Vector2(vw * 0.5 - 320.0 + 40.0, 98.0), 54, Color(0.1, 0.07, 0.01), UiKit.font_heavy)
	var sub := _ease_out(_ramp(tb, 0.55, 0.5))
	var sub_txt := "%s  -  %s" % [teams[mvp_team].name.to_upper(), "WINNING SIDE" if won else "IN DEFEAT"]
	var sw: float = UiKit.font_bold.get_string_size(sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	_text(sub_txt, Vector2(vw * 0.5 - sw * 0.5, 156.0), 26, Color(1, 1, 1, sub * 0.9), UiKit.font_bold)
	if mvp == null:
		return
	# left: portrait frame, name, role, logo
	var slide := _ease_out(_ramp(tb, 0.45, 0.7))
	var px := 70.0 - (1.0 - slide) * 520.0
	_c.poly(_para(px - 14.0, px + 360.0, 270.0, 630.0, 30.0), Color(NAVY, 0.85 * slide))
	_c.poly(_para(px - 14.0, px, 270.0, 630.0, 30.0), Color(col, slide))
	var nm := _ease_out(_ramp(tb, 0.85, 0.55))
	var tag: String = mvp.soldier.tag()
	var tsize := 76
	while tsize > 40 and UiKit.font_heavy.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tsize).x > 420.0:
		tsize -= 4
	_text(tag, Vector2(px + (1.0 - nm) * -80.0, 705.0), tsize, Color(1, 1, 1, nm), UiKit.font_heavy)
	_text(mvp.soldier.full_name().to_upper(), Vector2(px + (1.0 - nm) * -80.0, 745.0), 30, Color(0.85, 0.89, 0.95, nm), UiKit.font_display)
	var role: String = String(Scheme.ROLE_NAMES.get(mvp.role, "")).to_upper()
	var rw: float = UiKit.font_heavy.get_string_size(role, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 36.0
	_c.poly(_para(px, px + rw, 762.0, 794.0, 10.0), Color(col, nm))
	_text(role, Vector2(px + 20.0, 787.0), 22, Color(_on_dark(col), nm), UiKit.font_heavy)
	_logo(teams[mvp_team].abbrev, Rect2(px + rw + 30.0, 750.0, 56.0, 56.0), nm)
	# right: stat panel
	var sp := _ease_out(_ramp(tb, 0.6, 0.7))
	var rx := vw - 590.0 + (1.0 - sp) * 600.0
	_c.poly(_para(rx, rx + 540.0, 200.0, 780.0, 26.0), Color(NAVY, 0.9 * sp))
	_c.poly(_para(rx, rx + 12.0, 200.0, 780.0, 26.0), Color(col, sp))
	_text("MATCH STATS", Vector2(rx + 46.0, 246.0), 30, Color(chip_col, sp), UiKit.font_heavy)
	var prog := _count_progress()
	var row_h := 56.0
	for i in _stats.size():
		var st: Dictionary = _stats[i]
		var a := _ease_out(_ramp(tb, 0.9 + i * 0.1, 0.4))
		var y := 262.0 + i * row_h + (1.0 - a) * 24.0
		var x := rx + 46.0
		var best: bool = st["best"]
		if best:
			var pulse := 0.6 if reduced else 0.6 + 0.25 * sin(_t * 5.0)
			_c.poly(_para(rx + 20.0, rx + 530.0, y + 4.0, y + row_h - 6.0, 16.0), Color(AMBER, 0.22 * a * pulse))
			_c.poly(_para(rx + 20.0, rx + 28.0, y + 4.0, y + row_h - 6.0, 16.0), Color(AMBER, a))
		_text(st["label"], Vector2(x + 14.0, y + 38.0), 26, Color(0.8, 0.85, 0.93, a), UiKit.font_bold)
		var v: float = float(st["value"]) * prog
		_text(_fmt_stat(v, st), Vector2(x + 168.0, y + 40.0), 38, Color(chip_col if best else Color.WHITE, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 150.0)
		var bx := x + 346.0
		_c.rect(Rect2(bx, y + 22.0, 120.0, 8.0), Color(1, 1, 1, 0.10 * a))
		var bc: Color = Color("#ef4444") if st["bad"] else (chip_col if best else col.lightened(0.15))
		_c.rect(Rect2(bx, y + 22.0, 120.0 * float(st["bar"]) * prog, 8.0), Color(bc, a))
		if best and a > 0.9 and prog > 0.95:
			_text("BEST", Vector2(bx + 50.0, y + 16.0), 16, Color(AMBER, a), UiKit.font_heavy)
	var wy := _ease_out(_ramp(tb, COUNT_AT + COUNT_S + 0.1, 0.55))
	if wy > 0.01:
		var tw: float = UiKit.font_bold.get_string_size(_why, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x + 120.0
		var lx := vw * 0.5 - tw * 0.5
		var ly := 818.0 + (1.0 - wy) * 50.0
		_c.poly(_para(lx, lx + tw, ly, ly + 56.0, 14.0), Color(NAVY, 0.92 * wy))
		_c.poly(_para(lx, lx + 10.0, ly, ly + 56.0, 14.0), Color(chip_col, wy))
		_text(_why, Vector2(lx + 50.0, ly + 40.0), 34, Color(1, 1, 1, wy), UiKit.font_bold)


func _fmt_stat(v: float, st: Dictionary) -> String:
	match st["fmt"]:
		"pct":
			return "%d%%" % roundi(v)
		"secs":
			return MatchEngine._fmt_secs(v)
	return str(roundi(v))


func _draw_leaders(vw: float) -> void:
	var tb := _t - BEAT_AT[3]
	_c.bleed_rect(_full(), Color(0.02, 0.03, 0.07, 0.92 * _ramp(tb, 0.0, 0.4)))
	var th := _ease_out(_ramp(tb, 0.1, 0.5))
	var tw := 560.0 * th
	_c.poly(_para(vw * 0.5 - 280.0, vw * 0.5 - 280.0 + tw, 60.0, 130.0), AMBER)
	if th > 0.85:
		_text("MATCH LEADERS", Vector2(vw * 0.5 - 280.0 + 40.0, 112.0), 52, Color(0.1, 0.07, 0.01), UiKit.font_heavy)
	for ti in 2:
		var x0 := _leader_col_x(ti, vw)
		var col: Color = colors[ti]
		var a := _ease_out(_ramp(tb, 0.2 + (0.0 if ti == 1 else 0.1), 0.5))
		var slide := (1.0 - a) * (-60.0 if ti == 1 else 60.0)
		var won := ti == winner
		_c.poly(_para(x0 + slide, x0 + 640.0 + slide, 160.0, 266.0), Color(NAVY, 0.94 * a))
		_c.poly(_para(x0 + slide, x0 + 14.0 + slide, 160.0, 266.0), Color(col, a))
		_c.poly(_para(x0 + 14.0 + slide, x0 + 640.0 + slide, 160.0, 266.0), Color(col, 0.22 * a))
		_logo(teams[ti].abbrev, Rect2(x0 + 34.0 + slide, 170.0, 86.0, 86.0), a)
		var nm: String = teams[ti].name.to_upper()
		var nsize := 38
		while nsize > 24 and UiKit.font_heavy.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, nsize).x > 330.0:
			nsize -= 2
		_text(nm, Vector2(x0 + 140.0 + slide, 216.0), nsize, Color(1, 1, 1, a), UiKit.font_heavy)
		_text("%d" % result.score[ti], Vector2(x0 + 570.0 + slide, 240.0), 80, Color(AMBER, a) if won else Color(1, 1, 1, 0.7 * a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 70.0)
		if won:
			_c.poly(_para(x0 + 140.0 + slide, x0 + 250.0 + slide, 228.0, 252.0, 8.0), Color(AMBER, a))
			_text("WINNER", Vector2(x0 + 154.0 + slide, 247.0), 18, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
		var rows: Array = _leaders[ti]
		for k in rows.size():
			var r: Dictionary = rows[k]
			var ra := _ease_out(_ramp(tb, 0.35 + k * 0.12 + (0.0 if ti == 1 else 0.05), 0.5))
			var y := LEADER_Y + k * LEADER_STEP
			var ox := (1.0 - ra) * (-50.0 if ti == 1 else 50.0)
			_c.poly(_para(x0 + ox, x0 + 640.0 + ox, y, y + LEADER_H, 16.0), Color(PANEL, 0.92 * ra))
			if r["mvp"]:
				_c.poly(_para(x0 + ox, x0 + 8.0 + ox, y, y + LEADER_H, 16.0), Color(AMBER, ra))
			_text(str(k + 1), Vector2(x0 + 30.0 + ox, y + 58.0), 40, Color(1, 1, 1, 0.4 * ra), UiKit.font_heavy)
			var tsz := 34
			while tsz > 20 and UiKit.font_heavy.get_string_size(r["tag"], HORIZONTAL_ALIGNMENT_LEFT, -1, tsz).x > 165.0:
				tsz -= 2
			_text(r["tag"], Vector2(x0 + 160.0 + ox, y + 40.0), tsz, Color(1, 1, 1, ra), UiKit.font_heavy)
			if r["mvp"]:
				_text("MVP", Vector2(x0 + 160.0 + ox, y + 70.0), 20, Color(AMBER, ra), UiKit.font_heavy)
			_text("%d-%d-%d" % [r["k"], r["d"], r["a"]], Vector2(x0 + 345.0 + ox, y + 36.0), 28, Color(0.9, 0.93, 0.98, ra), UiKit.font_bold)
			_text("K-D-A", Vector2(x0 + 345.0 + ox, y + 66.0), 16, Color(0.6, 0.66, 0.76, ra), UiKit.font_bold)
			_text("%d" % r["dmg"], Vector2(x0 + 462.0 + ox, y + 36.0), 28, Color(0.9, 0.93, 0.98, ra), UiKit.font_bold)
			_text("DMG", Vector2(x0 + 462.0 + ox, y + 66.0), 16, Color(0.6, 0.66, 0.76, ra), UiKit.font_bold)
			_text("%d" % r["impact"], Vector2(x0 + 530.0 + ox, y + 40.0), 32, Color(AMBER, ra) if r["mvp"] else Color(1, 1, 1, ra), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 100.0)
			_text("IMPACT", Vector2(x0 + 584.0 + ox, y + 68.0), 14, Color(0.6, 0.66, 0.76, ra), UiKit.font_bold)


func _init() -> void:
	_c.ci = self


## Test hook: where every element of the beat at `t` seconds sits, in stage coordinates (1600x900 design box). Draws
## nothing; full-bleed backgrounds are left out. Returns [{rect, kind}].
func measure(t: float) -> Array:
	_c.rects = []
	_c.record = true
	_c.record_only = true
	_t = t
	_beat = -1
	while _beat + 1 <= Beat.LEADERS and _t >= BEAT_AT[_beat + 1]:
		_enter_beat(_beat + 1)
	_layout_nodes()
	_draw()
	var out: Array = _c.rects.duplicate()
	for n in get_children():
		if n is Control and n.visible and n.modulate.a > 0.05:
			var r := Rect2((n.position - _o) / _u, n.size / _u)
			out.append({"rect": r, "kind": "node"})
	_c.record = false
	_c.record_only = false
	return out
