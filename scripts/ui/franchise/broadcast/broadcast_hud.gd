class_name BroadcastHud
extends Control
## Pro-sport broadcast HUD for the match viewer: top-centre scorebug with a situation strip, big-play lower-thirds,
## kill feed (bottom-left), top performers (right) and a box-score overlay (hold Tab / pause).
##
## A pure consumer: it only reads MatchEngine state and the `visual_events` list, and never touches engine RNG, so
## it can be mounted over the 2D viewer or the 3D one.
##
##   var hud := BroadcastHud.new()
##   viewer.add_child(hud)
##   hud.setup(engine, match_ref)
##   # every frame:                    hud.update(delta)
##   # whenever events are drained:    hud.push_events(engine.visual_events)   (before the viewer clears them)
##   # pause / resume:                 hud.set_paused(true)
##
## Designed at 1600x900 (the game's design size). Nothing important is below 14px.

signal card_continued(kind: String)

## A kill counts as a long-range play from this far (metres). The sim's engagement range reaches 95 m.
const TDM_FAR := 70.0
## Kill streak popups: first at this count, then again at 6 and every 2 after.
const STREAK_MIN := 4
## Minor plays (streak, long range, hill) share one cooldown (real seconds). Round, game and clutch plays ignore it.
const MINOR_COOLDOWN_S := 20.0
## A hill capture is only a play when the team that lost it had held it at least this long (game seconds).
const HILL_LONG_HOLD_S := 30.0
const QUEUE_MAX := 3
const PLAY_STALE_S := 7.0

## Hold Tab for the box score and show it while paused. Turn off if the host handles input itself.
var handle_input := true
## Draw the intermission / final cards. Off by default: the 2D viewer has its own.
var own_cards := false
## When true the HUD advances itself in _process; otherwise call update(delta).
var auto_update := false
## When valid, called instead of opening the classic final card at match end (the 3D viewer's victory screen).
var final_handler := Callable()
## When valid, called with the Callable that would open an intermission card; returns true to take over (the viewer plays
## the round replay first and calls it afterwards).
var card_gate := Callable()
## Index of the team shown on the left of the scorebug and box score (1 = away @ home, like the 2D viewer).
var left_index := 1

var engine: MatchEngine
var match_ref: ScheduledMatch
var teams: Array = []  # [home, away]

var bug: BroadcastScorebug
var lower_third: BroadcastLowerThird
var feed: BroadcastKillFeed
var performers: BroadcastPerformers
## The top-performers panel is built and updated but hidden unless a mount turns this on.
var show_performers := false
var box_score: BroadcastBoxScore
var card: BroadcastCard

var _by_id := {}
var _by_tag := {}
var _streak := {}
var _plays: Array = []
var _t := 0.0
var _last_minor := -100.0
var _hill_holder := -1
var _hill_since := 0.0
var _hill_shown := false
var _perf_since := 99.0
var _paused := false
var _tab_down := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)


func setup(e: MatchEngine, m: ScheduledMatch) -> void:
	engine = e
	match_ref = m
	teams = [m.home, m.away]
	UiKit.install_fonts()
	for squad in engine.squads:
		for c in squad:
			_by_id[c.soldier.id] = c
			_by_tag[c.soldier.tag()] = c
	bug = BroadcastScorebug.new()
	add_child(bug)
	bug.setup(teams, left_index)
	performers = BroadcastPerformers.new()
	performers.visible = false
	add_child(performers)
	feed = BroadcastKillFeed.new()
	add_child(feed)
	lower_third = BroadcastLowerThird.new()
	add_child(lower_third)
	box_score = BroadcastBoxScore.new()
	add_child(box_score)
	box_score.setup(engine, teams, left_index)
	card = BroadcastCard.new()
	add_child(card)
	card.continued.connect(func(): card_continued.emit(_card_kind))
	_layout()
	update(0.0)


var _card_kind := ""


## After a game break the floors may have changed: look soldiers up in the new combatants.
func refresh_squads() -> void:
	for squad in engine.squads:
		for c in squad:
			_by_id[c.soldier.id] = c
			_by_tag[c.soldier.tag()] = c


func _layout() -> void:
	if bug == null:
		return
	# The HUD lives in BroadcastSafe.hud_rect: the viewport inset by 3% on every side with the 16:9 design box centred in
	# it, so nothing touches the screen edge and an ultrawide or tall display keeps the same layout.
	var st := BroadcastSafe.hud_rect(size)
	bug.size = Vector2(minf(st.size.x, 1100.0), bug.custom_minimum_size.y)
	bug.position = Vector2(st.position.x + (st.size.x - bug.size.x) / 2.0, st.position.y)
	feed.size = feed.custom_minimum_size
	feed.position = Vector2(st.position.x, st.end.y - feed.size.y - 44.0)
	performers.size = performers.custom_minimum_size
	performers.position = Vector2(st.end.x - performers.size.x, st.position.y + 150.0)
	lower_third.set_rest(st.position.x + maxf(st.size.x / 2.0 - 280.0, 440.0))
	# Clear the viewer's speed / sim / view control bar along the bottom edge (about 36 px tall).
	lower_third.position.y = st.end.y - lower_third.size.y - 48.0


func _process(delta: float) -> void:
	if auto_update:
		update(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not handle_input or not (event is InputEventKey) or event.echo or event.keycode != KEY_TAB:
		return
	_tab_down = event.pressed
	_sync_box_score()
	accept_event()


## Advance animations and refresh the scorebug and performers from the engine. Read-only on the engine.
func update(delta: float) -> void:
	if engine == null:
		return
	_t += delta
	bug.tick(delta)
	bug.refresh(engine)
	feed.tick(delta)
	lower_third.tick(delta)
	box_score.tick(delta)
	_pump_plays()
	_perf_since += delta
	if _perf_since > 0.5:
		_perf_since = 0.0
		_refresh_performers()


func set_paused(p: bool) -> void:
	_paused = p
	_sync_box_score()


func show_box_score(on: bool) -> void:
	_tab_down = on
	_sync_box_score()


func _sync_box_score() -> void:
	if box_score == null:
		return
	if _paused or _tab_down:
		if not box_score.visible:
			box_score.open()
	else:
		box_score.close()


# --- events ---------------------------------------------------------------------------------

## Feed engine visual events (shapes: see MatchEngine._emit). Does not clear the list.
func push_events(events: Array) -> void:
	for e in events:
		match e["t"]:
			"kill":
				_on_kill(e)
			"hill":
				_on_hill(e)
			"game_start":
				_streak.clear()
				feed.clear()
				_hill_holder = -1
				_hill_since = 0.0
				_hill_shown = false
			"round_start":
				_streak.clear()
			"round_end":
				_on_round_end(e)
			"game_end":
				_on_game_end(e)
			"match_end":
				if own_cards:
					_open_final()


func _col(ti: int) -> Color:
	return UiKit.accent_of(teams[ti])


func _on_kill(e: Dictionary) -> void:
	var k: MatchEngine.Combatant = _by_id.get(e["killer"])
	var v: MatchEngine.Combatant = _by_id.get(e["victim"])
	if k == null or v == null:
		return
	var tags: Array = []
	var saved: Array = e["saved"]
	if not saved.is_empty():
		tags.append("SAVE")
	if e["wipe"]:
		tags.append("WIPE")
	feed.add_kill({"killer": k.soldier.tag(), "kcol": _col(k.team), "victim": v.soldier.tag(), "vcol": _col(v.team),
		"hs": e["headshot"], "dist": e["dist"], "tags": tags})
	_streak[k.soldier.id] = int(_streak.get(k.soldier.id, 0)) + 1
	_streak[v.soldier.id] = 0
	var dist := roundi(e["dist"])
	if e["wipe"]:
		var bonus := " +%d" % MatchEngine.TDM_WIPE_BONUS if engine.mode() == MatchEngine.MODE_TDM else ""
		bug.notice("%s TEAM WIPE%s" % [teams[k.team].abbrev, bonus], _col(k.team), 3.2)
	# Few popups, like a TV broadcast: streaks (4, then 6, 8, ...) and truly long kills. Headshots and saves stay as
	# tags in the kill feed. Both share a cooldown so a busy stretch does not turn into a stream of cards.
	var n: int = _streak[k.soldier.id]
	var streak_play := n == STREAK_MIN or (n >= 6 and n % 2 == 0)
	if _t - _last_minor < MINOR_COOLDOWN_S:
		return
	if streak_play:
		_last_minor = _t
		_queue_play(_soldier_play(k, "KILL STREAK  x%d" % n, "%d kills in a row, the latest on %s from %dm" % [n, v.soldier.tag(), dist], 4))
	elif dist >= TDM_FAR:
		_last_minor = _t
		_queue_play(_soldier_play(k, "LONG RANGE KILL", "Drops %s from %dm out%s" % [v.soldier.tag(), dist, " with a headshot" if e["headshot"] else ""], 3))


func _on_hill(e: Dictionary) -> void:
	var new_holder: int = e["team"]
	var now := engine.clock_s()
	var prev_holder := _hill_holder
	var prev_hold := now - _hill_since
	_hill_holder = new_holder
	_hill_since = now
	# The first capture of a game, or taking the hill from a team that had held it for a long while.
	var first := not _hill_shown
	var broke_hold := prev_holder != -1 and prev_holder != new_holder and prev_hold >= HILL_LONG_HOLD_S
	if not (first or broke_hold) or _t - _last_minor < MINOR_COOLDOWN_S:
		return
	_hill_shown = true
	_last_minor = _t
	var t: Team = teams[new_holder]
	_queue_play({"kind": "HILL CAPTURED", "title": t.name.to_upper(), "sub": "GAME %d  -  KOTH" % engine.game_number(),
		"desc": "%s take control of the hill" % t.abbrev, "team": t, "soldier": null, "prio": 2})


func _on_round_end(e: Dictionary) -> void:
	var info: Dictionary = e["round"]
	var w: int = info["winner"]
	var t: Team = teams[w]
	var sc: Array = e["score"]
	var line := "Leads %d-%d" % [sc[w], sc[1 - w]] if sc[w] != sc[1 - w] else "Level at %d-%d" % [sc[w], sc[w]]
	var clutch: MatchEngine.Combatant = _by_id.get(int(info.get("clutch_soldier_id", -1)))
	if clutch != null:
		_queue_play(_soldier_play(clutch, "CLUTCH  -  ROUND %d" % info["number"], "Wins it alone for %s.  %s" % [t.abbrev, line], 4))
	else:
		_queue_play({"kind": "ROUND %d WON" % info["number"], "title": t.name.to_upper(), "sub": "SUDDEN DEATH  -  GAME %d" % engine.game_number(),
			"desc": line, "team": t, "soldier": null, "prio": 3})


func _on_game_end(e: Dictionary) -> void:
	var g: Dictionary = e["game"]
	var w: int = g["winner"]
	var t: Team = teams[w]
	var r := engine.result()
	_queue_play({"kind": "GAME %d WON" % g["number"], "title": t.name.to_upper(), "sub": "%s  -  %s" % [MatchEngine.mode_name(g["mode"]).to_upper(), MatchResult.game_score_text(g)],
		"desc": "Series %s %d - %d %s" % [teams[1].abbrev, r.score[1], r.score[0], teams[0].abbrev], "team": t, "soldier": null, "prio": 5})
	if own_cards and not engine.finished:
		_open_intermission(g)


func _soldier_play(c: MatchEngine.Combatant, kind: String, desc: String, prio: int) -> Dictionary:
	var role: String = Scheme.ROLE_NAMES.get(c.role, "").to_upper()
	return {"kind": kind, "title": c.soldier.tag(), "team": teams[c.team], "soldier": c.soldier, "desc": desc, "prio": prio,
		"sub": "%s  -  GAME %d  %s" % [role, maxi(engine.game_number(), 1), MatchEngine.MODE_SHORT.get(engine.mode(), "TDM")]}


func _queue_play(p: Dictionary) -> void:
	p["born"] = _t
	_plays.append(p)
	while _plays.size() > QUEUE_MAX:
		var worst := 0
		for i in _plays.size():
			if int(_plays[i]["prio"]) < int(_plays[worst]["prio"]):
				worst = i
		_plays.remove_at(worst)


func _pump_plays() -> void:
	_plays = _plays.filter(func(p): return _t - float(p["born"]) < PLAY_STALE_S)
	if not lower_third.is_busy() and not _plays.is_empty():
		var best := 0
		for i in _plays.size():
			if int(_plays[i]["prio"]) > int(_plays[best]["prio"]):
				best = i
		lower_third.present(_plays[best])
		_plays.remove_at(best)


func _refresh_performers() -> void:
	var r := engine.result()
	var all: Array = []
	for squad in engine.squads:
		for c in squad:
			all.append(c)
	all.sort_custom(func(a, b): return MatchResult.impact(r.box[a.soldier.id]) > MatchResult.impact(r.box[b.soldier.id]))
	var rows: Array = []
	for c: MatchEngine.Combatant in all:
		var b: Dictionary = r.box[c.soldier.id]
		if b["kills"] + b["assists"] == 0 or rows.size() >= BroadcastPerformers.ROWS:
			continue
		rows.append({"tag": c.soldier.tag(), "color": _col(c.team), "k": b["kills"], "d": b["deaths"], "a": b["assists"]})
	performers.set_rows(rows)
	performers.visible = show_performers and not rows.is_empty()


# --- cards ----------------------------------------------------------------------------------

func _open_intermission(g: Dictionary, gated := false) -> void:
	if not gated and card_gate.is_valid() and card_gate.call(_open_intermission.bind(g, true)):
		return
	var w: int = g["winner"]
	var r := engine.result()
	_card_kind = "intermission"
	card.open("GAME %d  -  %s" % [g["number"], MatchEngine.mode_name(g["mode"]).to_upper()], teams[w], [
		["%s WIN  %s" % [teams[w].name.to_upper(), MatchResult.game_score_text(g)], 38, Color.WHITE],
		["Series   %s %d - %d %s" % [teams[1].abbrev, r.score[1], r.score[0], teams[0].abbrev], 24, UiKit.accent_of(teams[w])],
		["Next: %s" % MatchEngine.mode_name(MatchEngine.GAME_ORDER[g["number"]]), 18, UiKit.MUTED],
	], "Continue")


func _open_final() -> void:
	if final_handler.is_valid():
		final_handler.call()
		return
	open_classic_final()


## The plain "FINAL ... Continue to Results" card (Sim to End uses it to skip the victory screen).
func open_classic_final() -> void:
	var r := engine.result()
	var mvp: MatchEngine.Combatant = _by_id.get(r.mvp_id)
	var w := r.winner()
	_card_kind = "final"
	var lines: Array = [["%s WIN  %d - %d" % [w.name.to_upper(), r.score[r.winner_index], r.score[1 - r.winner_index]], 38, Color.WHITE]]
	if mvp != null:
		lines.append(["MVP   %s" % mvp.soldier.tag(), 24, UiKit.accent_of(w)])
	card.open("SCRIMMAGE FINAL" if match_ref != null and match_ref.is_scrimmage() else "FINAL", w, lines, "Continue to Results")
