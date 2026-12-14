class_name BroadcastIntro
extends Control
## Pro-sport broadcast intro drawn over the 3D viewer before a watched match (skippable):
##   OPEN (LIVE sting, week and phase, venue, away at home)  ->  CLASH (the two logos rush together, flash)  ->
##   MATCHUP (logos, records, table spot, OVR and rank, series and rivalry)  ->  HOME then AWAY (each team's starting
##   five, then a spotlight on that team's star: his portrait, ratings and true stat lines slide in; see IntroStarView)
##   ->  CARDS (record watch / stakes / storyline: only those the data supports)  ->  FINISH ("GAME 1 - TEAM DEATHMATCH").
## With `lineup_3d` the host shows the five as 3D models on their touchline under spotlights (IntroLineup) and feeds
## their feet in through `set_lineup_anchors`, and this overlay puts a name plate under each man; without it (the FPS
## runner, no Meshy assets) the five are drawn as 2D rows. Slanted wipes in the kit colours join the beats. Space /
## Enter skips to the end; click / Right goes to the next screen.
##
## Pure view over IntroFacts data: it never touches the engine. The 3D side is IntroStage's job; the host drives it
## from `time()`. Signals: `beat_started(beat)`, `cue(name)` audio hooks (&"sting", &"whoosh", &"card_in", &"spot",
## &"clash", &"flash", &"go"; also forwarded to `Fx.cue`), `finished` (the sequence is over).

signal beat_started(beat: int)
signal cue(name: StringName)
signal finished

enum Beat { OPEN, CLASH, MATCHUP, HOME, AWAY, CARDS, FINISH }

## Every screen holds 3 to 5 seconds, longer the more there is to read. A team beat is its line-up (LINEUP_S) and then
## STAR_S for each of that team's stars.
const OPEN_S := 3.0
const CLASH_S := 3.0
const MATCHUP_S := 4.5
const LINEUP_S := 5.0
const STAR_S := 5.0   # each star's spotlight
const FINISH_S := 3.0
const CLASH_AT := 0.75   # seconds into CLASH when the logos meet
## A fact card is held for CARD_BASE plus CARD_PER_WORD per word of text, between CARD_MIN and CARD_MAX; if the cards
## together would run past the budget they are scaled down (never below CARD_FLOOR), so the intro stays near 40 s.
## The budget gives way to the star spotlights: CARDS_BUDGET with none, CARDS_BUDGET_ONE_STAR with one, CARDS_BUDGET_STARS with two.
const CARD_BASE := 1.8
const CARD_PER_WORD := 0.25
const CARD_MIN := 3.0
const CARD_MAX := 5.0
const CARD_FLOOR := 3.0
const CARDS_BUDGET := 16.0
const CARDS_BUDGET_ONE_STAR := 13.0
const CARDS_BUDGET_STARS := 10.0
const WIPE_S := 0.55
const NAVY := Color("#070b14")
const PANEL := Color("#0d1424")
const AMBER := Color("#f59e0b")
const SLANT := 22.0
const LIVE_RED := Color("#ef4444")

var facts: Dictionary
var teams: Array = []        # [home, away] Team
var colors: Array = []       # [home, away] HUD colours (kit, readable)
var reduced := false
var lineup_3d := false       # the host shows the five as 3D models (and feeds set_lineup_anchors)

var _t := 0.0
var _beat := -1
var _u := 1.0
var _o := Vector2.ZERO
var _c := BroadcastCanvas.new()   # drawing front: forwards to draw_* and can record element rects
var _card_dur: Array = []     # seconds each fact card is held
var _beat_at: Array = []     # start second of each Beat, then the total length
var _cards: Array = []
var _stars: Array = []       # IntroFacts.stars rows, playing order (home first, away last)
var _star_nodes: Array = []  # Portrait or null per star
var _logo_psl: Texture2D
var _five_nodes: Array = []  # [{node, team, idx}]
var _card_nodes: Array = []  # Portrait or null per card
var _cue_fired := {}
var _done := false
var _anchor_team := -1
var _anchors: Array = []     # viewport px of the feet of the five on show (from the host), row order


## `soldiers`: soldier id -> Soldier (for portraits).
func setup(p_facts: Dictionary, p_teams: Array, hud_colors: Array, soldiers: Dictionary) -> void:
	facts = p_facts
	teams = p_teams
	colors = hud_colors
	_cards = facts["cards"]
	_stars = (facts.get("stars", []) as Array).duplicate()
	var home_first: Array = _stars.filter(func(s: Dictionary) -> bool: return int(s["team"]) == 0)
	home_first.append_array(_stars.filter(func(s: Dictionary) -> bool: return int(s["team"]) != 0))
	_stars = home_first
	reduced = Fx.is_reduced()
	UiKit.install_fonts()
	var psl := "res://assets/branding/psl_logo.png"
	if ResourceLoader.exists(psl):
		_logo_psl = load(psl)
	var budget := CARDS_BUDGET
	if _stars.size() >= 2:
		budget = CARDS_BUDGET_STARS
	elif _stars.size() == 1:
		budget = CARDS_BUDGET_ONE_STAR
	_card_dur = _card_durations(_cards, budget)
	var cards_total := 0.0
	for d in _card_dur:
		cards_total += d
	var at := 0.0
	_beat_at = []
	for d in [OPEN_S, CLASH_S, MATCHUP_S, LINEUP_S + STAR_S * _team_stars(0).size(), LINEUP_S + STAR_S * _team_stars(1).size(), cards_total, FINISH_S]:
		_beat_at.append(at)
		at += d
	_beat_at.append(at)
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for ti in 2:
		var rows: Array = facts["fives"][ti]
		for k in rows.size():
			var so: Soldier = soldiers.get(rows[k]["id"])
			if so == null:
				continue
			var p := Portrait.new(so, 84, colors[ti], teams[ti])
			p.visible = false
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(p)
			_five_nodes.append({"node": p, "team": ti, "idx": k})
	for st: Dictionary in _stars:
		var sti: int = st["team"]
		var so3: Soldier = soldiers.get(st["id"])
		var pn: Portrait = null
		if so3 != null:
			pn = Portrait.new(so3, int(IntroStarView.PORTRAIT), colors[sti], teams[sti])
			pn.visible = false
			pn.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(pn)
		_star_nodes.append(pn)
	for c: Dictionary in _cards:
		var nodes: Array = []
		var ids: Array = []
		match String(c["template"]):
			"spotlight":
				ids = [[c["soldier_id"], 230, c["team"] if c["team"] >= 0 else 0, "main"]]
			"duel":
				ids = [[c["data"]["away"]["id"], 190, 1, "away"], [c["data"]["home"]["id"], 190, 0, "home"]]
		for e in ids:
			var so2: Soldier = soldiers.get(e[0])
			if so2 == null:
				continue
			var p2 := Portrait.new(so2, int(e[1]), colors[e[2]], teams[e[2]])
			p2.visible = false
			p2.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(p2)
			nodes.append({"node": p2, "role": e[3], "size": float(e[1])})
		_card_nodes.append(nodes)


## Hold time of each card by how much there is to read, scaled down together when they would not fit the budget.
static func _card_durations(cards: Array, budget := CARDS_BUDGET) -> Array:
	var out: Array = []
	var total := 0.0
	for c: Dictionary in cards:
		var words := 0
		for l in c["lines"]:
			words += String(l).split(" ", false).size()
		words += String(c.get("name", "")).split(" ", false).size()
		var d := clampf(CARD_BASE + CARD_PER_WORD * words, CARD_MIN, CARD_MAX)
		out.append(d)
		total += d
	if total > budget and total > 0.0:
		for i in out.size():
			out[i] = maxf(out[i] * budget / total, CARD_FLOOR)
	return out


## Second at which card `i` starts, and how long it is held.
func card_start(i: int) -> float:
	var t: float = _beat_at[Beat.CARDS]
	for k in i:
		t += _card_dur[k]
	return t


func card_duration(i: int) -> float:
	return _card_dur[i]


## Indices into the star list of team `ti`'s stars.
func _team_stars(ti: int) -> Array:
	var out: Array = []
	for i in _stars.size():
		if int(_stars[i]["team"]) == ti:
			out.append(i)
	return out


## Second at which star `i` (0 = the first spotlight) starts: after his team's line-up.
func star_start(i: int) -> float:
	var ti := int(_stars[i]["team"])
	return _beat_at[Beat.HOME + ti] + LINEUP_S + STAR_S * _team_stars(ti).find(i)


func star_count() -> int:
	return _stars.size()


## The spotlight windows for the 3D side: [{t0, t1, id, team}] in intro seconds.
func star_windows() -> Array:
	var out: Array = []
	for i in _stars.size():
		out.append({"t0": star_start(i), "t1": star_start(i) + STAR_S, "id": _stars[i]["id"], "team": _stars[i]["team"]})
	return out


## The team beats for the 3D line-ups: [{t0, t1, team, star_at (-1: no star), star_id}] in intro seconds.
func lineup_windows() -> Array:
	var out: Array = []
	for ti in 2:
		var ts := _team_stars(ti)
		out.append({"t0": _beat_at[Beat.HOME + ti], "t1": _beat_at[Beat.HOME + ti + 1], "team": ti,
			"star_at": star_start(ts[0]) if not ts.is_empty() else -1.0, "star_id": _stars[ts[0]]["id"] if not ts.is_empty() else -1})
	return out


## Second at which beat `b` starts.
func beat_at(b: int) -> float:
	return _beat_at[b]


## The star whose spotlight is on at `t`, or -1.
func _star_at(t: float) -> int:
	for i in _stars.size():
		if t >= star_start(i) and t < star_start(i) + STAR_S:
			return i
	return -1


## The host's 3D line-up: viewport-pixel feet of team `ti`'s five (row order). Empty: none on show.
func set_lineup_anchors(ti: int, pts_px: Array) -> void:
	_anchor_team = ti
	_anchors = pts_px


## Stage point under man `k` of team `ti`: from the host's anchors, else a fixed row across the bottom.
func _anchor(ti: int, k: int, n: int) -> Vector2:
	if ti == _anchor_team and k < _anchors.size():
		return ((_anchors[k] as Vector2) - _o) / _u
	return Vector2(_vw() * 0.5 + (k - (n - 1) * 0.5) * 290.0, 690.0)


## Total length in seconds.
func duration() -> float:
	return _beat_at[-1]


## Second at which the FINISH beat starts (the host glides the camera during it).
func finish_at() -> float:
	return _beat_at[Beat.FINISH]


func start() -> void:
	_t = 0.0
	_enter(Beat.OPEN)


func time() -> float:
	return _t


func seek(t: float) -> void:
	_t = t


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	while _beat + 1 <= Beat.FINISH and _t >= _beat_at[_beat + 1]:
		_enter(_beat + 1)
	_cues()
	if _t >= _beat_at[-1]:
		_done = true
		finished.emit()
		return
	_layout_nodes()
	queue_redraw()


func _enter(b: int) -> void:
	_beat = b
	beat_started.emit(b)


func _cues() -> void:
	if not _cue_fired.has("sting"):
		_cue_fired["sting"] = true
		_emit_cue(&"sting")
	for w in _wipes():
		var k := "w%d" % int(float(w["at"]) * 100.0)
		if not _cue_fired.has(k) and _t >= float(w["at"]) - WIPE_S * 0.5:
			_cue_fired[k] = true
			_emit_cue(&"whoosh")
	for si in _stars.size():
		var ks := "spot%d" % si
		if not _cue_fired.has(ks) and _t >= star_start(si) + IntroSpotlight.IGNITE_AT:
			_cue_fired[ks] = true
			_emit_cue(&"spot")
			if not reduced:
				_emit_cue(&"flash")
	for ci in _cards.size():
		var k2 := "card%d" % ci
		if not _cue_fired.has(k2) and _t >= card_start(ci):
			_cue_fired[k2] = true
			_emit_cue(&"card_in")
	var ca: float = _beat_at[Beat.CLASH]
	if not _cue_fired.has("clash") and _t >= ca + CLASH_AT:
		_cue_fired["clash"] = true
		_emit_cue(&"clash")
		if not reduced:
			_emit_cue(&"flash")
	if not _cue_fired.has("go") and _t >= _beat_at[Beat.FINISH] + 0.3:
		_cue_fired["go"] = true
		_emit_cue(&"go")


func _emit_cue(n: StringName) -> void:
	cue.emit(n)
	Fx.cue(n)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			accept_event()
			_skip()
		elif event.keycode == KEY_RIGHT:
			accept_event()
			next_beat()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		next_beat()


## Jump to the next beat (the next card while on the cards). Click and the Right arrow do this; Space skips it all.
func next_beat() -> void:
	if _beat == Beat.CARDS:
		for i in _cards.size():
			if _t < card_start(i) + _card_dur[i] - 0.05 and i + 1 < _cards.size():
				_t = card_start(i + 1)
				return
	if _beat == Beat.HOME or _beat == Beat.AWAY:
		for i in _team_stars(_beat - Beat.HOME):
			if _t < star_start(i) - 0.05:
				_t = star_start(i)
				return
	if _beat < Beat.FINISH:
		_t = _beat_at[_beat + 1]
	else:
		_skip()


## Skip to the last moments of the finish (the clash and the GAME 1 bar), then it ends.
func _skip() -> void:
	var target: float = _beat_at[-1] - 0.7
	if _t < target:
		_t = target


# --- helpers ----------------------------------------------------------------------------------------

static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _ease_back(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)


static func _ramp(t: float, t0: float, dur: float) -> float:
	return clampf((t - t0) / maxf(dur, 0.001), 0.0, 1.0)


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


## Shrinks the font until the string fits `w`.
func _fit(s: String, w: float, start: int, font: Font, floor_size := 18) -> int:
	var sz := start
	while sz > floor_size and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > w:
		sz -= 2
	return sz


## Greedy word wrap into lines no wider than `w`.
func _wrap(s: String, w: float, fsize: int, font: Font) -> Array:
	var lines: Array = []
	var cur := ""
	for word in s.split(" "):
		var test := word if cur == "" else cur + " " + word
		if cur != "" and font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > w:
			lines.append(cur)
			cur = word
		else:
			cur = test
	if cur != "":
		lines.append(cur)
	return lines


# --- child nodes ----------------------------------------------------------------------------------------

func _layout_nodes() -> void:
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	var team_beat := _beat == Beat.HOME or _beat == Beat.AWAY
	var tb: float = _t - _beat_at[_beat] if _beat >= 0 else 0.0
	for m in _five_nodes:
		var p: Portrait = m["node"]
		var on: bool = team_beat and not lineup_3d and m["team"] == _beat - Beat.HOME and _lineup_out() < 1.0
		p.visible = on
		if on:
			var a := _ease_out(_ramp(tb, 0.35 + m["idx"] * 0.22, 0.45))
			var x0 := _rows_x()
			var ox := (1.0 - a) * 60.0
			p.size = Vector2(84, 84) * _u
			p.position = _px(Vector2(x0 + 40.0 + ox, _fives_y(m["idx"]) + 46.0))
			p.modulate.a = a * (1.0 - _lineup_out())
	for si in _star_nodes.size():
		var pn: Portrait = _star_nodes[si]
		if pn == null:
			continue
		var wt0 := star_start(si)
		var son: bool = team_beat and _t >= wt0 and _t < wt0 + STAR_S
		pn.visible = son
		if son:
			var slt := _t - wt0
			var pr := IntroStarView.portrait_rect()
			var pa := IntroStarView.alpha(slt, STAR_S) * _ease_out(_ramp(slt, 0.5, 0.4))
			var sl := (1.0 - _ease_out(_ramp(slt, 0.5, 0.4))) * (0.0 if reduced else 90.0)
			pn.size = pr.size * _u
			pn.position = _px(pr.position + Vector2(-sl, 0.0))
			pn.modulate.a = pa
	for i in _card_nodes.size():
		var t0: float = card_start(i)
		var on2: bool = _beat == Beat.CARDS and _t >= t0 and _t < t0 + float(_card_dur[i])
		for e in _card_nodes[i]:
			var node: Portrait = e["node"]
			node.visible = on2
			if not on2:
				continue
			var lt := _t - t0
			var a2 := _card_alpha(lt, _card_dur[i])
			var slide := (1.0 - _ease_out(_ramp(lt, 0.0, 0.4))) * 120.0
			var sz: float = e["size"]
			var pos := Vector2(_vw() * 0.5 - 450.0 - slide, 330.0)
			if e["role"] == "away":
				pos = Vector2(_vw() * 0.5 - 400.0 - slide, 356.0)
			elif e["role"] == "home":
				pos = Vector2(_vw() * 0.5 + 210.0 + slide, 356.0)
			node.size = Vector2(sz, sz) * _u
			node.position = _px(pos)
			node.modulate.a = a2


static func _card_alpha(lt: float, dur: float) -> float:
	return _ease_out(_ramp(lt, 0.0, 0.3)) * (1.0 - _ease_out(_ramp(lt, dur - 0.3, 0.3)))


## The 2D rows of one team's five, centred.
func _rows_x() -> float:
	return _vw() * 0.5 - 350.0


func _fives_y(idx: int) -> float:
	return 190.0 + idx * 118.0


## 0 -> 1 as the line-up part of the current team beat hands over to its star (or the beat ends).
func _lineup_out() -> float:
	if _beat != Beat.HOME and _beat != Beat.AWAY:
		return 1.0
	var ts := _team_stars(_beat - Beat.HOME)
	var end: float = star_start(ts[0]) if not ts.is_empty() else _beat_at[_beat + 1]
	return _ramp(_t, end - (0.45 if lineup_3d else WIPE_S), 0.45 if lineup_3d else WIPE_S)


# --- drawing ---------------------------------------------------------------------------------------

func _draw() -> void:
	if facts.is_empty() or _beat < 0:
		return
	_u = BroadcastSafe.present_scale(size)
	_o = BroadcastSafe.present_origin(size)
	_c.set_transform(_o, Vector2(_u, _u))
	var vw := _vw()
	# darkening under the graphics, lighter at the start and end so the arena shows through
	var dim := 0.5
	if _beat == Beat.OPEN:
		dim = 0.35 + 0.2 * _ramp(_t, 0.0, 1.0)
	elif _beat == Beat.FINISH:
		dim = 0.4 * (1.0 - _ramp(_t - _beat_at[Beat.FINISH], 0.5, 0.9))
	elif _beat == Beat.HOME or _beat == Beat.AWAY:
		if _star_at(_t) >= 0:
			dim = 0.1   # the 3D scene is the picture: the arena lights are down already
		elif lineup_3d:
			dim = 0.0
	_c.bleed_rect(_full(), Color(0.02, 0.03, 0.07, dim))
	var bars := _ease_out(_ramp(_t, 0.0, 0.5)) * 64.0 * (1.0 - _ramp(_t, _beat_at[-1] - 0.5, 0.5))
	_c.bleed_rect(Rect2(_full().position.x, _full().position.y, _full().size.x, bars), NAVY)
	_c.bleed_rect(Rect2(_full().position.x, _full().end.y - bars, _full().size.x, bars), NAVY)
	match _beat:
		Beat.OPEN:
			_draw_open(vw)
		Beat.CLASH:
			_draw_clash(vw)
		Beat.MATCHUP:
			_draw_matchup(vw)
		Beat.HOME, Beat.AWAY:
			_draw_team(vw, _beat - Beat.HOME)
		Beat.CARDS:
			_draw_cards(vw)
		Beat.FINISH:
			_draw_finish(vw)
	_draw_wipes(vw)
	if _t > 0.8 and _t < _beat_at[-1] - 0.7:
		_text("CLICK / RIGHT  next      SPACE  skip all", Vector2(vw - 520.0, 872.0), 20, Color(1, 1, 1, 0.5), UiKit.font_bold, HORIZONTAL_ALIGNMENT_RIGHT, 480.0)
	_c.reset_transform()


## Where the slanted wipes run: [{at (second the screen is covered), col}] - one into each beat that has content, and
## (2D line-ups only: in 3D the camera push carries it) one into each star.
func _wipes() -> Array:
	var out: Array = []
	for i in range(1, Beat.FINISH + 1):
		if i == Beat.CARDS and _cards.is_empty():
			continue
		var col: Color = colors[1] if i == Beat.AWAY else colors[0] if i == Beat.HOME else colors[i % 2]
		out.append({"at": _beat_at[i], "col": col})
	if not lineup_3d:
		for k in _stars.size():
			out.append({"at": star_start(k), "col": colors[int(_stars[k]["team"])]})
	return out


func _draw_wipes(_vw: float) -> void:
	_c.bleed = true
	for w in _wipes():
		var t0: float = float(w["at"]) - WIPE_S * 0.5
		if _t < t0 or _t > t0 + WIPE_S:
			continue
		var p := (_t - t0) / WIPE_S
		var col: Color = w["col"]
		var f := _full()
		var band := f.size.x * 0.95
		var x0 := lerpf(f.position.x - band - 140.0, f.end.x + 20.0, p)
		_c.poly(_para(x0, x0 + band, f.position.y, f.end.y, 140.0), col)
		_c.poly(_para(x0 + band * 0.9, x0 + band * 0.9 + 60.0, f.position.y, f.end.y, 140.0), Color(AMBER, 0.95))
		_c.poly(_para(x0 - 50.0, x0 - 24.0, f.position.y, f.end.y, 140.0), Color(1, 1, 1, 0.9))
	_c.bleed = false


func _draw_star(idx: int) -> void:
	var lt := _t - star_start(idx)
	var st: Dictionary = _stars[idx]
	IntroStarView.draw(self, st, lt, STAR_S, colors[int(st["team"])])
	# the light flash as the beam comes on
	if not reduced and lt >= IntroSpotlight.IGNITE_AT:
		var f := 1.0 - _ramp(lt, IntroSpotlight.IGNITE_AT, 0.35)
		_c.bleed_rect(_full(), Color(1, 1, 1, 0.55 * f * f))


## A team beat: the line-up (3D name plates or 2D rows), then that team's star.
func _draw_team(vw: float, ti: int) -> void:
	var si := _star_at(_t)
	if si >= 0:
		_draw_star(si)
		return
	var tb: float = _t - _beat_at[Beat.HOME + ti]
	var out := _lineup_out()
	var col: Color = colors[ti]
	# header: HOME / AWAY  STARTING FIVE, with the logo and the team name
	var ha := _ease_out(_ramp(tb, 0.15, 0.45)) * (1.0 - out)
	var hx := 70.0 - (1.0 - ha) * 80.0
	_c.poly(_para(hx, hx + 600.0, 84.0, 196.0, 18.0), Color(NAVY, 0.9 * ha))
	_c.poly(_para(hx, hx + 12.0, 84.0, 196.0, 18.0), Color(col, ha))
	_logo(teams[ti].abbrev, Rect2(hx + 32.0, 92.0, 96.0, 96.0), ha)
	var tag := "%s  -  STARTING FIVE" % ("HOME" if ti == 0 else "AWAY")
	_text(tag, Vector2(hx + 146.0, 128.0), 24, Color(AMBER, ha), UiKit.font_display)
	var nm: String = teams[ti].name.to_upper()
	_text(nm, Vector2(hx + 146.0, 176.0), _fit(nm, 420.0, 44, UiKit.font_heavy, 24), Color(1, 1, 1, ha), UiKit.font_heavy)
	var rows: Array = facts["fives"][ti]
	if lineup_3d:
		for k in rows.size():
			_name_plate(rows[k], _anchor(ti, k, rows.size()), col, _ease_out(_ramp(tb, IntroLineup.arrive_at(k) - 0.1, 0.4)) * (1.0 - out))
	else:
		_draw_rows(ti, tb, out)


## The plate under one man of the 3D line-up: callsign, role, OVR. A read-out, not a button: a dark strip, no fill colour.
func _name_plate(r: Dictionary, feet: Vector2, col: Color, a: float) -> void:
	if a <= 0.0:
		return
	var w := 250.0
	var x0 := feet.x - w * 0.5
	var y0 := minf(feet.y + 16.0, 900.0 - 64.0 - 88.0) + (1.0 - a) * 18.0
	_c.poly(_para(x0, x0 + w, y0, y0 + 80.0, 10.0), Color(NAVY, 0.82 * a))
	_c.rect(Rect2(x0 + 10.0, y0, w, 4.0), Color(col, a))
	var tsz := _fit(r["tag"], 160.0, 30, UiKit.font_heavy, 18)
	_text(r["tag"], Vector2(x0 + 18.0, y0 + 40.0), tsz, Color(1, 1, 1, a), UiKit.font_heavy)
	_text(String(r["role"]).to_upper(), Vector2(x0 + 18.0, y0 + 68.0), 18, Color(0.72, 0.78, 0.88, a), UiKit.font_bold)
	var ovr: int = r["ovr"]
	_text(str(ovr), Vector2(x0 + w - 86.0, y0 + 56.0), 44, Color(UiKit.ovr_color(ovr), a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 70.0)
	_text("OVR", Vector2(x0 + w - 14.0 - 30.0, y0 + 72.0), 13, Color(0.6, 0.66, 0.76, a), UiKit.font_bold)


## The 2D line-up: one team's five as rows (portraits are child nodes).
func _draw_rows(ti: int, tb: float, out: float) -> void:
	var col: Color = colors[ti]
	var x0 := _rows_x()
	var rows: Array = facts["fives"][ti]
	for k in rows.size():
		var r: Dictionary = rows[k]
		var a := _ease_out(_ramp(tb, 0.35 + k * 0.22, 0.45)) * (1.0 - out)
		var y := _fives_y(k) + 40.0
		var ox := (1.0 - a) * 60.0
		_c.poly(_para(x0 + ox, x0 + 700.0 + ox, y, y + 98.0, 18.0), Color(PANEL, 0.97 * a))
		_c.poly(_para(x0 + ox, x0 + 10.0 + ox, y, y + 98.0, 18.0), Color(col, a))
		var tsz := _fit(r["tag"], 250.0, 40, UiKit.font_heavy, 22)
		_text(r["tag"], Vector2(x0 + 150.0 + ox, y + 46.0), tsz, Color(1, 1, 1, a), UiKit.font_heavy)
		_text(String(r["role"]).to_upper(), Vector2(x0 + 150.0 + ox, y + 82.0), 22, Color(0.7, 0.76, 0.86, a), UiKit.font_bold)
		var note: String = r["note"]
		if note != "":
			_text(note, Vector2(x0 + 400.0 + ox, y + 82.0), 22, Color(AMBER, a), UiKit.font_bold)
		var ovr: int = r["ovr"]
		_text(str(ovr), Vector2(x0 + 600.0 + ox, y + 70.0), 58, Color(UiKit.ovr_color(ovr), a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 80.0)
		_text("OVR", Vector2(x0 + 628.0 + ox, y + 26.0), 15, Color(0.6, 0.66, 0.76, a), UiKit.font_bold)


func _draw_open(vw: float) -> void:
	var t := _t
	var o: Dictionary = facts["opening"]
	var cx := vw * 0.5
	# league logo and LIVE chip
	var a0 := _ease_out(_ramp(t, 0.15, 0.5))
	if _logo_psl != null:
		_c.tex(_logo_psl, Rect2(80.0 - (1.0 - a0) * 120.0, 96.0, 150.0, 150.0), false, Color(1, 1, 1, a0))
	var live := _ease_back(_ramp(t, 0.35, 0.45))
	var lw := 120.0 * live
	_c.poly(_para(260.0, 260.0 + lw, 130.0, 180.0, 10.0), LIVE_RED)
	if live > 0.9:
		var blink := 1.0 if reduced else 0.55 + 0.45 * sin(t * 6.0)
		_c.circle(Vector2(290.0, 155.0), 8.0, Color(1, 1, 1, blink))
		_text("LIVE", Vector2(312.0, 168.0), 34, Color.WHITE, UiKit.font_heavy)
	_text(String(o["brand"]), Vector2(268.0, 232.0), 30, Color(1, 1, 1, _ease_out(_ramp(t, 0.5, 0.5))), UiKit.font_display)
	# week and phase: the big slam
	var wk := String(o["when"])
	if wk != "":
		var s := _ease_back(_ramp(t, 0.55, 0.5))
		var wsz := int(_fit(wk, 900.0, 190, UiKit.font_heavy, 60) * (0.7 + 0.3 * s))
		var ww := UiKit.font_heavy.get_string_size(wk, HORIZONTAL_ALIGNMENT_LEFT, -1, wsz).x
		_text(wk, Vector2(cx - ww * 0.5, 440.0), wsz, Color(1, 1, 1, _ramp(t, 0.55, 0.2)), UiKit.font_heavy)
		var sl := _ease_out(_ramp(t, 0.9, 0.5))
		_c.poly(_para(cx - 300.0 * sl, cx + 300.0 * sl, 458.0, 468.0, 10.0), Color(AMBER, sl))
		var ph := String(o["phase"])
		if ph != "":
			var pa := _ease_out(_ramp(t, 1.1, 0.4))
			var pw: float = UiKit.font_heavy.get_string_size(ph, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x + 50.0
			_c.poly(_para(cx - pw * 0.5, cx + pw * 0.5, 486.0, 526.0, 10.0), Color(AMBER, pa))
			_text(ph, Vector2(cx - pw * 0.5 + 24.0, 516.0), 30, Color(0.1, 0.07, 0.01, pa), UiKit.font_heavy)
	# venue, weather, matchup title
	var va := _ease_out(_ramp(t, 1.3, 0.5))
	var venue := String(o["venue"])
	var wx := String(o["weather"])
	var vtxt := venue if wx == "" else "%s   -   %s" % [venue, wx]
	var vwid: float = UiKit.font_bold.get_string_size(vtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	_text(vtxt, Vector2(cx - vwid * 0.5, 590.0 + (1.0 - va) * 26.0), 34, Color(0.85, 0.89, 0.95, va), UiKit.font_bold)
	var ta := _ease_out(_ramp(t, 1.6, 0.6))
	var title := String(o["title"])
	var tsz := _fit(title, 1100.0, 54, UiKit.font_heavy, 30)
	var twd: float = UiKit.font_heavy.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tsz).x
	_c.poly(_para(cx - twd * 0.5 - 150.0, cx + twd * 0.5 + 150.0, 630.0, 720.0, 18.0), Color(NAVY, 0.9 * ta))
	_logo(teams[1].abbrev, Rect2(cx - twd * 0.5 - 120.0 - (1.0 - ta) * 80.0, 638.0, 74.0, 74.0), ta)
	_logo(teams[0].abbrev, Rect2(cx + twd * 0.5 + 56.0 + (1.0 - ta) * 80.0, 638.0, 74.0, 74.0), ta)
	_text(title, Vector2(cx - twd * 0.5, 692.0), tsz, Color(1, 1, 1, ta), UiKit.font_heavy)


func _team_panel(x0: float, y0: float, w: float, h: float, ti: int, a: float, slide: float) -> void:
	var col: Color = colors[ti]
	var d: Dictionary = facts["teams"][ti]
	var px := x0 + slide
	_c.poly(_para(px, px + w, y0, y0 + h), Color(NAVY, 0.9 * a))
	_c.poly(_para(px, px + 14.0, y0, y0 + h), Color(col, a))
	_c.poly(_para(px + 14.0, px + w, y0, y0 + h), Color(col, 0.22 * a))
	_logo(teams[ti].abbrev, Rect2(px + 40.0, y0 + 30.0, 230.0, 230.0), a)
	var nm: String = teams[ti].name.to_upper()
	var nsz := _fit(nm, w - 330.0, 50, UiKit.font_heavy, 26)
	_text(nm, Vector2(px + 290.0, y0 + 90.0), nsz, Color(1, 1, 1, a), UiKit.font_heavy)
	_text("AWAY" if ti == 1 else "HOME", Vector2(px + 290.0, y0 + 50.0), 24, Color(col.lightened(0.15), a), UiKit.font_display)
	if String(d["record"]) != "":
		_text("RECORD  %s" % d["record"], Vector2(px + 290.0, y0 + 142.0), 36, Color(1, 1, 1, a), UiKit.font_bold)
	var sub: Array[String] = []
	if int(d["seed"]) > 0:
		sub.append("#%d SEED" % d["seed"])
	if int(d["table_rank"]) > 0:
		sub.append("#%d IN THE TABLE" % d["table_rank"])
	if int(d["div_rank"]) > 0:
		sub.append("%s IN %s" % [_ord(int(d["div_rank"])), String(d["division"]).to_upper()])
	var sy := y0 + 184.0
	for s in sub:
		_text(s, Vector2(px + 290.0, sy), 26, Color(0.8, 0.85, 0.93, a), UiKit.font_bold)
		sy += 34.0
	# OVR block
	var ovr: int = d["ovr"]
	_text("TEAM OVR", Vector2(px + 44.0, y0 + h - 100.0), 24, Color(0.7, 0.76, 0.86, a), UiKit.font_bold)
	_text(str(ovr), Vector2(px + 44.0, y0 + h - 22.0), 100, Color(UiKit.ovr_color(ovr), a), UiKit.font_heavy)
	if int(d["ovr_rank"]) > 0:
		_text("#%d IN THE LEAGUE" % d["ovr_rank"], Vector2(px + 220.0, y0 + h - 30.0), 30, Color(1, 1, 1, a), UiKit.font_bold)
	if String(d["streak"]).length() > 1 and int(String(d["streak"]).substr(1)) >= 2:
		var st: String = d["streak"]
		_text("STREAK %s" % st, Vector2(px + w - 250.0, y0 + 50.0), 26, Color(AMBER if st[0] == "W" else LIVE_RED, a), UiKit.font_heavy)


static func _ord(n: int) -> String:
	return "%d%s" % [n, "th" if n % 100 in [11, 12, 13] else ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]]


func _draw_matchup(vw: float) -> void:
	var tb: float = _t - _beat_at[Beat.MATCHUP]
	var cx := vw * 0.5
	var out := _ramp(_t, _beat_at[Beat.HOME] - WIPE_S, WIPE_S)
	var a_l := _ease_out(_ramp(tb, 0.3, 0.55)) * (1.0 - out)
	var a_r := _ease_out(_ramp(tb, 0.45, 0.55)) * (1.0 - out)
	_team_panel(cx - 120.0 - 650.0, 215.0, 650.0, 470.0, 1, a_l, (1.0 - a_l) * -300.0)
	_team_panel(cx + 120.0, 215.0, 650.0, 470.0, 0, a_r, (1.0 - a_r) * 300.0)
	# centre column
	var ca := _ease_out(_ramp(tb, 0.9, 0.5)) * (1.0 - out)
	_text("AT", Vector2(cx - 40.0, 440.0), 80, Color(1, 1, 1, ca * 0.9), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 80.0)
	var mu: Dictionary = facts["matchup"]
	var cy := 500.0
	var rivalry: String = mu["rivalry"]
	if rivalry != "":
		var rw := _ease_back(_ramp(tb, 1.3, 0.45))
		var rtxt := rivalry.to_upper()
		var rsz := _fit(rtxt, 360.0, 26, UiKit.font_heavy, 18)
		var rwid: float = UiKit.font_heavy.get_string_size(rtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, rsz).x + 40.0
		_c.poly(_para(cx - rwid * 0.5 * rw, cx + rwid * 0.5 * rw, 150.0, 190.0, 10.0), Color(AMBER, ca))
		if rw > 0.9:
			_text(rtxt, Vector2(cx - rwid * 0.5 + 20.0, 178.0), rsz, Color(0.1, 0.07, 0.01, ca), UiKit.font_heavy)
	var sa := _ease_out(_ramp(tb, 1.6, 0.5)) * (1.0 - out)
	for line in [String(mu["series"]), String(mu["last_meeting"])]:
		if line == "":
			continue
		for wl in _wrap(line, 230.0, 24, UiKit.font_bold):
			_text(wl, Vector2(cx - 115.0, cy), 24, Color(0.85, 0.89, 0.95, sa), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 230.0)
			cy += 30.0
		cy += 12.0


func _draw_cards(vw: float) -> void:
	var cx := vw * 0.5
	for i in _cards.size():
		var t0: float = card_start(i)
		if _t < t0 or _t >= t0 + _card_dur[i]:
			continue
		var lt := _t - t0
		var c: Dictionary = _cards[i]
		var a := _card_alpha(lt, _card_dur[i])
		var slide := (1.0 - _ease_out(_ramp(lt, 0.0, 0.4))) * 120.0
		var ti: int = c["team"]
		var col: Color = colors[ti] if ti >= 0 else AMBER
		var x0 := cx - 470.0 - slide
		var y0 := 250.0
		_c.poly(_para(x0, x0 + 940.0, y0, y0 + 400.0, 26.0), Color(NAVY, 0.92 * a))
		_c.poly(_para(x0, x0 + 16.0, y0, y0 + 400.0, 26.0), Color(col, a))
		_c.poly(_para(x0 + 16.0, x0 + 940.0, y0, y0 + 400.0, 26.0), Color(col, (0.18 if ti >= 0 else 0.05) * a))
		var title := String(c["title"])
		var cw: float = UiKit.font_heavy.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x + 60.0
		var chip := AMBER
		if c["kind"] == &"injury":
			chip = LIVE_RED
		elif c["kind"] == &"projection":
			chip = Color("#c3cbd8")
		_c.poly(_para(x0 + 40.0, x0 + 40.0 + cw, y0 - 30.0, y0 + 24.0, 12.0), Color(chip, a))
		_text(title, Vector2(x0 + 70.0, y0 + 14.0), 34, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
		for k in _cards.size():
			_c.rect(Rect2(x0 + 800.0 + k * 34.0, y0 + 376.0, 24.0, 6.0), Color(AMBER if k == i else Color(1, 1, 1, 0.25), a))
		var r := Rect2(x0, y0, 940.0, 400.0)
		match String(c["template"]):
			"spotlight":
				_card_spotlight(c, i, r, a, lt, col)
			"banner":
				_card_banner(c, r, a)
			"tape":
				_card_tape(c, r, a, lt)
			"duel":
				_card_duel(c, r, a, lt)
			"form":
				_card_form(c, r, a, lt)
			"timeline":
				_card_timeline(c, r, a, lt)
			"gauge":
				_card_gauge(c, r, a, lt)
			"venue":
				_card_venue(c, r, a, lt)
			"versus":
				_card_versus(c, r, a, lt)
			"list":
				_card_list(c, r, a, lt)
			_:
				_card_banner(c, r, a)


func _card_banner(c: Dictionary, r: Rect2, a: float) -> void:
	var ty := r.position.y + 120.0
	var lines: Array = c["lines"]
	for k in lines.size():
		var big := k == 0
		var fsz := 46 if big else 32
		var font: Font = UiKit.font_heavy if big else UiKit.font_bold
		for wl in _wrap(lines[k], r.size.x - 180.0, fsz, font):
			if ty > r.position.y + 360.0:
				return
			_text(wl, Vector2(r.position.x + 90.0, ty), fsz, Color(Color.WHITE, a), font)
			ty += fsz + 10.0
		ty += 8.0


func _card_spotlight(c: Dictionary, idx: int, r: Rect2, a: float, lt: float, col: Color) -> void:
	var has_face: bool = not _card_nodes[idx].is_empty()
	var tx := r.position.x + (330.0 if has_face else 80.0)
	var ty := r.position.y + 100.0
	var avail := r.size.x - (330.0 if has_face else 80.0) - 60.0
	if String(c["name"]) != "":
		var nsz := _fit(c["name"], avail, 74, UiKit.font_heavy, 36)
		_text(c["name"], Vector2(tx, ty), nsz, Color(1, 1, 1, a), UiKit.font_heavy)
		ty += 38.0
		if c["team"] >= 0:
			_text(teams[c["team"]].name.to_upper(), Vector2(tx, ty), 22, Color(col.lightened(0.2), a), UiKit.font_display)
		ty += 38.0
	var lines: Array = c["lines"]
	for k in lines.size():
		var fsz := 36 if k == 0 else 28
		_text(lines[k], Vector2(tx, ty), fsz, Color(AMBER if k == 0 else Color.WHITE, a), UiKit.font_heavy if k == 0 else UiKit.font_bold, HORIZONTAL_ALIGNMENT_LEFT, avail)
		ty += fsz + 10.0
	var d: Dictionary = c["data"]
	if d.has("goal"):
		var share := clampf(float(d["have"]) / float(d["goal"]), 0.0, 1.0) * _ease_out(_ramp(lt, 0.35, 0.7))
		var by := r.position.y + 332.0
		_c.rect(Rect2(tx, by, avail, 16.0), Color(1, 1, 1, 0.12 * a))
		_c.rect(Rect2(tx, by, avail * share, 16.0), Color(AMBER, a))
		_c.rect(Rect2(tx + avail - 4.0, by - 8.0, 4.0, 32.0), Color(1, 1, 1, a))
		_text("%d" % d["have"], Vector2(tx, by - 14.0), 22, Color(1, 1, 1, a), UiKit.font_bold)
		_text("%d" % d["goal"], Vector2(tx + avail - 80.0, by - 14.0), 22, Color(AMBER, a), UiKit.font_bold, HORIZONTAL_ALIGNMENT_RIGHT, 80.0)
	if d.has("stars"):
		for k in 4:
			var on := k < int(d["stars"])
			var sx := tx + k * 46.0
			var sy := r.position.y + 296.0
			var sa := a * _ease_out(_ramp(lt, 0.3 + k * 0.12, 0.3))
			_c.poly(PackedVector2Array([Vector2(sx, sy + 12.0), Vector2(sx + 20.0, sy + 12.0), Vector2(sx + 26.0, sy - 8.0), Vector2(sx + 32.0, sy + 12.0), Vector2(sx + 52.0, sy + 12.0), Vector2(sx + 36.0, sy + 26.0), Vector2(sx + 42.0, sy + 46.0), Vector2(sx + 26.0, sy + 34.0), Vector2(sx + 10.0, sy + 46.0), Vector2(sx + 16.0, sy + 26.0)]), Color(AMBER if on else Color(1, 1, 1, 0.2), sa))
	if d.has("injury"):
		_c.rect(Rect2(tx, r.position.y + 326.0, 70.0, 18.0), Color(LIVE_RED, a))
		_c.rect(Rect2(tx + 26.0, r.position.y + 306.0, 18.0, 58.0), Color(LIVE_RED, a))


func _card_tape(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var rows: Array = c["data"]["rows"]
	var cx := r.position.x + r.size.x * 0.5
	_text(String(teams[1].abbrev), Vector2(cx - 400.0, r.position.y + 100.0), 30, Color(colors[1].lightened(0.15), a), UiKit.font_heavy)
	_text(String(teams[0].abbrev), Vector2(cx + 400.0, r.position.y + 100.0), 30, Color(colors[0].lightened(0.15), a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 0.0)
	for i in rows.size():
		var row: Dictionary = rows[i]
		var y := r.position.y + 124.0 + i * 46.0
		var g := _ease_out(_ramp(lt, 0.25 + i * 0.1, 0.55))
		var hv: int = row["home"]
		var av: int = row["away"]
		var maxw := 270.0
		var aw := maxw * clampf(float(av) / 100.0, 0.0, 1.0) * g
		var hw := maxw * clampf(float(hv) / 100.0, 0.0, 1.0) * g
		_c.rect(Rect2(cx - 100.0 - maxw, y, maxw, 20.0), Color(1, 1, 1, 0.08 * a))
		_c.rect(Rect2(cx + 100.0, y, maxw, 20.0), Color(1, 1, 1, 0.08 * a))
		_c.rect(Rect2(cx - 100.0 - aw, y, aw, 20.0), Color(colors[1], a * (1.0 if av >= hv else 0.55)))
		_c.rect(Rect2(cx + 100.0, y, hw, 20.0), Color(colors[0], a * (1.0 if hv >= av else 0.55)))
		_text(str(av), Vector2(cx - 112.0 - maxw - 60.0, y + 20.0), 26, Color(1, 1, 1, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 52.0)
		_text(str(hv), Vector2(cx + 112.0 + maxw + 8.0, y + 20.0), 26, Color(1, 1, 1, a), UiKit.font_heavy)
		_text(String(row["label"]), Vector2(cx - 90.0, y + 17.0), 18, Color(0.8, 0.85, 0.93, a), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 180.0)
	if c["lines"].size() > 1:
		_text(c["lines"][1], Vector2(cx - 330.0, r.position.y + 372.0), 24, Color(AMBER, a), UiKit.font_bold)


func _card_duel(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	var cx := r.position.x + r.size.x * 0.5
	var role := String(d["role"]).to_upper()
	_text(role, Vector2(cx - 150.0, r.position.y + 90.0), 30, Color(AMBER, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 300.0)
	var pop := _ease_back(_ramp(lt, 0.3, 0.45))
	_text("VS", Vector2(cx - 90.0, r.position.y + 270.0), int(110.0 * clampf(pop, 0.1, 1.2)), Color(1, 1, 1, a * clampf(pop, 0.0, 1.0)), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 180.0)
	for k in 2:
		var side: Dictionary = d["away"] if k == 0 else d["home"]
		var ti := 1 - k
		var px := r.position.x + 70.0 if k == 0 else r.position.x + r.size.x - 250.0
		var col: Color = colors[ti]
		_text(String(side["tag"]), Vector2(px, r.position.y + 340.0), _fit(side["tag"], 200.0, 40, UiKit.font_heavy, 22), Color(1, 1, 1, a), UiKit.font_heavy)
		var ovr: int = side["ovr"]
		_text(str(ovr), Vector2(px + 200.0 if k == 0 else px - 130.0, r.position.y + 250.0), 72, Color(UiKit.ovr_color(ovr), a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_LEFT if k == 0 else HORIZONTAL_ALIGNMENT_RIGHT, 100.0)
		if String(side["note"]) != "":
			_text(String(side["note"]), Vector2(px, r.position.y + 370.0), 22, Color(AMBER, a), UiKit.font_bold)
		_c.rect(Rect2(px - 14.0, r.position.y + 118.0, 6.0, 200.0), Color(col, a))


func _card_form(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	for k in 2:
		var ti := 1 - k
		var y := r.position.y + 110.0 + k * 130.0
		var s: String = d["away"] if k == 0 else d["home"]
		var streak: String = d["away_streak"] if k == 0 else d["home_streak"]
		var ra := _ease_out(_ramp(lt, 0.2 + k * 0.2, 0.5))
		_logo(teams[ti].abbrev, Rect2(r.position.x + 70.0, y - 6.0, 96.0, 96.0), a * ra)
		_text(teams[ti].abbrev, Vector2(r.position.x + 180.0, y + 60.0), 44, Color(1, 1, 1, a * ra), UiKit.font_heavy)
		for j in 5:
			var ch := s.substr(j, 1) if j < s.length() else ""
			var px := r.position.x + 350.0 + j * 86.0
			var pa := _ease_back(_ramp(lt, 0.4 + k * 0.2 + j * 0.1, 0.35))
			if ch == "":
				_c.circle(Vector2(px + 32.0, y + 40.0), 26.0 * clampf(pa, 0.0, 1.0), Color(1, 1, 1, 0.1 * a))
				continue
			var win := ch == "W"
			_c.circle(Vector2(px + 32.0, y + 40.0), 34.0 * clampf(pa, 0.0, 1.2), Color(Color("#22c55e") if win else Color("#ef4444"), a))
			_text(ch, Vector2(px + 14.0, y + 56.0), int(40.0 * clampf(pa, 0.1, 1.0)), Color(1, 1, 1, a), UiKit.font_heavy)
		_text("STREAK %s" % streak, Vector2(r.position.x + 790.0, y + 52.0), 28, Color(AMBER, a * ra), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_RIGHT, 120.0)
	_text("LAST FIVE, OLDEST FIRST", Vector2(r.position.x + 350.0, r.position.y + 372.0), 18, Color(0.7, 0.76, 0.86, a), UiKit.font_bold)


func _card_timeline(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	var cx := r.position.x + r.size.x * 0.5
	var head := "ALL-TIME   %s %d  -  %d %s   (%d meetings)" % [d["away"], d["wins_away"], d["wins_home"], d["home"], d["n"]]
	_text(head, Vector2(cx - 400.0, r.position.y + 110.0), 32, Color(1, 1, 1, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 800.0)
	var ms: Array = d["meetings"]
	var n := ms.size()
	var bw := 150.0
	var gap := 16.0
	var total := n * bw + (n - 1) * gap
	var x := cx - total * 0.5
	for i in n:
		var e: Dictionary = ms[n - 1 - i]   # oldest first, left to right
		var ba := _ease_out(_ramp(lt, 0.25 + i * 0.12, 0.45))
		var by := r.position.y + 150.0 + (1.0 - ba) * 30.0
		var col: Color = colors[0] if e["winner"] == teams[0].abbrev else colors[1]
		_c.poly(_para(x, x + bw, by, by + 190.0, 12.0), Color(PANEL, 0.95 * a * ba))
		_c.poly(_para(x, x + bw, by, by + 10.0, 12.0), Color(col, a * ba))
		_text("%d" % e["year"], Vector2(x + 10.0, by + 46.0), 26, Color(0.8, 0.85, 0.93, a * ba), UiKit.font_bold)
		var wk := "WK %d" % e["week"] if e["stage"] == "regular" else String(e["stage"]).to_upper()
		_text(wk, Vector2(x + 10.0, by + 72.0), 18, Color(0.6, 0.66, 0.76, a * ba), UiKit.font_bold)
		_logo(e["winner"], Rect2(x + 40.0, by + 80.0, 70.0, 70.0), a * ba)
		_text(String(e["score"]), Vector2(x + 10.0, by + 180.0), 32, Color(AMBER, a * ba), UiKit.font_heavy)
		x += bw + gap
	_text(String(c["lines"][0]), Vector2(cx - 400.0, r.position.y + 378.0), 22, Color(0.85, 0.89, 0.95, a), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 800.0)


func _card_gauge(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	var cx := r.position.x + r.size.x * 0.5
	var title := String(d["title"]).to_upper()
	var tsz := _fit(title, 780.0, 64, UiKit.font_heavy, 30)
	_text(title, Vector2(cx - 400.0, r.position.y + 150.0), tsz, Color(1, 1, 1, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 800.0)
	var gx := cx - 380.0
	var gy := r.position.y + 190.0
	_c.rect(Rect2(gx, gy, 760.0, 34.0), Color(1, 1, 1, 0.1 * a))
	var inten := clampf(float(d["intensity"]) / 100.0, 0.0, 1.0) * _ease_out(_ramp(lt, 0.3, 0.8))
	for k in 20:
		if float(k) / 20.0 < inten:
			var hot := Color("#f59e0b").lerp(Color("#ef4444"), float(k) / 20.0)
			_c.rect(Rect2(gx + k * 38.0 + 2.0, gy + 2.0, 34.0, 30.0), Color(hot, a))
	_text("RIVALRY INTENSITY  %d / 100" % int(d["intensity"]), Vector2(gx, gy + 76.0), 28, Color(AMBER, a), UiKit.font_heavy)
	if String(d["series"]) != "":
		_text(String(d["series"]), Vector2(cx - 400.0, r.position.y + 330.0), 30, Color(0.88, 0.92, 0.98, a), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 800.0)


func _card_venue(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	var surf := {"asphalt": Color("#3a3d44"), "concrete": Color("#8a8a84"), "turf": Color("#2f6b34"), "sand": Color("#c9b384")}
	var sc: Color = surf.get(String(d["surface"]), Color("#8a8a84"))
	var w := _ease_out(_ramp(lt, 0.2, 0.5))
	_c.poly(_para(r.position.x + 70.0, r.position.x + 70.0 + 360.0 * w, r.position.y + 90.0, r.position.y + 340.0, 20.0), Color(sc, a))
	_logo(teams[0].abbrev, Rect2(r.position.x + 150.0, r.position.y + 150.0, 160.0, 160.0), a * 0.9 * w)
	var tx := r.position.x + 500.0
	var vname := String(d["venue"]).to_upper()
	_text(vname, Vector2(tx, r.position.y + 150.0), _fit(vname, 400.0, 54, UiKit.font_heavy, 26), Color(1, 1, 1, a), UiKit.font_heavy)
	_text("SURFACE  %s" % String(d["surface"]).to_upper(), Vector2(tx, r.position.y + 206.0), 28, Color(0.85, 0.89, 0.95, a), UiKit.font_bold)
	var y := r.position.y + 262.0
	if float(d["crowd"]) > 0.0:
		_text("HOME CROWD  +%.1f" % d["crowd"], Vector2(tx, y), 28, Color(AMBER, a), UiKit.font_heavy)
		y += 48.0
	if String(d["weather"]) != "":
		var wtxt := String(d["weather"]).to_upper()
		var ww: float = UiKit.font_heavy.get_string_size(wtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x + 40.0
		_c.poly(_para(tx, tx + ww, y - 28.0, y + 12.0, 10.0), Color(Color("#3b82f6"), a))
		_text(wtxt, Vector2(tx + 20.0, y), 26, Color(1, 1, 1, a), UiKit.font_heavy)


func _card_versus(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var d: Dictionary = c["data"]
	var cx := r.position.x + r.size.x * 0.5
	for k in 2:
		var side: Dictionary = d["away"] if k == 0 else d["home"]
		var ti := 1 - k
		var ra := _ease_out(_ramp(lt, 0.2 + k * 0.15, 0.5))
		var x0 := r.position.x + 80.0 + k * 440.0
		var off := (1.0 - ra) * (-80.0 if k == 0 else 80.0)
		_c.poly(_para(x0 + off, x0 + 380.0 + off, r.position.y + 100.0, r.position.y + 300.0, 18.0), Color(colors[ti], 0.25 * a * ra))
		_c.poly(_para(x0 + off, x0 + 8.0 + off, r.position.y + 100.0, r.position.y + 300.0, 18.0), Color(colors[ti], a * ra))
		_logo(teams[ti].abbrev, Rect2(x0 + 24.0 + off, r.position.y + 114.0, 84.0, 84.0), a * ra)
		var top := String(side["top"])
		_text(top, Vector2(x0 + 120.0 + off, r.position.y + 176.0), _fit(top, 250.0, 64, UiKit.font_heavy, 26), Color(1, 1, 1, a * ra), UiKit.font_heavy)
		var wrapped := _wrap(String(side["sub"]), 330.0, 22, UiKit.font_bold)
		for j in mini(wrapped.size(), 3):
			_text(String(wrapped[j]), Vector2(x0 + 30.0 + off, r.position.y + 232.0 + j * 28.0), 22, Color(0.85, 0.89, 0.95, a * ra), UiKit.font_bold)
	if d.get("projection", false):
		var pa := _ease_back(_ramp(lt, 0.6, 0.4))
		_c.poly(_para(cx - 150.0, cx - 150.0 + 300.0 * clampf(pa, 0.0, 1.0), r.position.y + 316.0, r.position.y + 356.0, 10.0), Color(AMBER, a))
		if pa > 0.9:
			_text("PROJECTION - NOT A RESULT", Vector2(cx - 130.0, r.position.y + 345.0), 22, Color(0.1, 0.07, 0.01, a), UiKit.font_heavy)
	elif c["kind"] == &"scheme" and not c["lines"].is_empty():
		_text(String(c["lines"][0]), Vector2(cx - 420.0, r.position.y + 346.0), 30, Color(AMBER, a), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 840.0)


func _card_list(c: Dictionary, r: Rect2, a: float, lt: float) -> void:
	var rows: Array = c["data"]["rows"]
	for i in rows.size():
		var e: Dictionary = rows[i]
		var ra := _ease_out(_ramp(lt, 0.2 + i * 0.12, 0.45))
		var y := r.position.y + 90.0 + i * 70.0
		var col: Color = colors[e["team"]]
		var ox := (1.0 - ra) * 80.0
		_c.poly(_para(r.position.x + 70.0 + ox, r.position.x + 850.0 + ox, y, y + 60.0, 14.0), Color(PANEL, 0.95 * a * ra))
		_c.poly(_para(r.position.x + 70.0 + ox, r.position.x + 80.0 + ox, y, y + 60.0, 14.0), Color(col, a * ra))
		_logo(teams[e["team"]].abbrev, Rect2(r.position.x + 96.0 + ox, y + 6.0, 48.0, 48.0), a * ra)
		var atxt := String(e["award"]).to_upper()
		var cwid: float = UiKit.font_heavy.get_string_size(atxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 36.0
		_c.poly(_para(r.position.x + 170.0 + ox, r.position.x + 170.0 + cwid + ox, y + 12.0, y + 48.0, 8.0), Color(AMBER, a * ra))
		_text(atxt, Vector2(r.position.x + 186.0 + ox, y + 40.0), 24, Color(0.1, 0.07, 0.01, a * ra), UiKit.font_heavy)
		_text(String(e["tag"]), Vector2(r.position.x + 200.0 + cwid + ox, y + 44.0), 34, Color(1, 1, 1, a * ra), UiKit.font_heavy)


## The logos rush in from the sides and meet in the middle (flash), then hold apart over the two team names.
func _draw_clash(vw: float) -> void:
	var tb: float = _t - _beat_at[Beat.CLASH]
	var cx := vw * 0.5
	var move := _ease_back(_ramp(tb, 0.0, CLASH_AT)) if not reduced else _ramp(tb, 0.0, 0.5)
	var settle := _ease_out(_ramp(tb, CLASH_AT, 0.5))
	var gap := lerpf(760.0, 20.0, minf(move, 1.0)) + 60.0 * settle
	var size_logo := 300.0
	var a := 1.0 - _ramp(tb, CLASH_S - 0.4, 0.35)
	var ly := 260.0 - 40.0 * (1.0 - minf(move, 1.0))
	_logo(teams[1].abbrev, Rect2(cx - gap - size_logo, ly, size_logo, size_logo), a)
	_logo(teams[0].abbrev, Rect2(cx + gap, ly, size_logo, size_logo), a)
	var na := settle * a
	if na > 0.0:
		for ti in 2:
			var nm: String = teams[ti].name.to_upper()
			var nx := cx + gap + size_logo * 0.5 if ti == 0 else cx - gap - size_logo * 0.5
			var nsz := _fit(nm, 420.0, 40, UiKit.font_heavy, 22)
			_text(nm, Vector2(nx - 220.0, 620.0 + (1.0 - settle) * 20.0), nsz, Color(1, 1, 1, na), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 440.0)
			_text("HOME" if ti == 0 else "AWAY", Vector2(nx - 220.0, 660.0 + (1.0 - settle) * 20.0), 22, Color(colors[ti].lightened(0.3), na), UiKit.font_display, HORIZONTAL_ALIGNMENT_CENTER, 440.0)
		_text("VS", Vector2(cx - 60.0, 445.0), 64, Color(AMBER, na), UiKit.font_heavy, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
	if not reduced and tb >= CLASH_AT:
		var f := 1.0 - _ramp(tb, CLASH_AT, 0.4)
		_c.bleed_rect(_full(), Color(1, 1, 1, 0.8 * f * f))


## "GAME 1 - <mode>": the match is about to start.
func _draw_finish(vw: float) -> void:
	var tb: float = _t - _beat_at[Beat.FINISH]
	var cx := vw * 0.5
	var ba := _ease_out(_ramp(tb, 0.2, 0.4))
	if ba > 0.0:
		var mode := MatchEngine.mode_name(MatchEngine.GAME_ORDER[0]).to_upper()
		var txt := "GAME 1   -   %s" % mode
		var tw: float = UiKit.font_heavy.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 60).x + 140.0
		var bx := cx - tw * 0.5
		var out := _ramp(tb, FINISH_S - 0.25, 0.25)
		var aa := ba * (1.0 - out)
		_c.poly(_para(bx, bx + tw, 400.0, 500.0, 20.0), Color(NAVY, 0.94 * aa))
		_c.poly(_para(bx, bx + 14.0, 400.0, 500.0, 20.0), Color(AMBER, aa))
		_text(txt, Vector2(bx + 70.0, 470.0), 60, Color(1, 1, 1, aa), UiKit.font_heavy)
		var sub := "BEST OF 3   -   FIRST TO WIN 2 GAMES"
		_text(sub, Vector2(cx - 220.0, 540.0), 26, Color(AMBER, aa), UiKit.font_bold, HORIZONTAL_ALIGNMENT_CENTER, 440.0)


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
	while _beat + 1 <= Beat.FINISH and _t >= _beat_at[_beat + 1]:
		_enter(_beat + 1)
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
