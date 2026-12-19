class_name LiveFireLab
extends Control
## Developer lab for live fire (Settings > Developer > Live-Fire Lab): a match on ArenaMap.meshy_lab, the small test field of
## only the Meshy props, kept out of league rotation. Every round is real, on every combatant:
## Pick a game mode (TDM, KOTH, Sudden Death) and drop straight in: one game, no title, intro, sub screen, cards or victory
## screen; when the game ends the lab menu is back.
## - WATCH: the broadcast viewer with WatchLive resolving every soldier's fire (the engine moves and aims, rounds do the
##   damage). Press P to take over a soldier of the home side and play him.
## - PLAY: franchise PLAY (PilotMode, gm_play) from the start; the Esc menu's Hand over gives him back and the watch carries on
##   live.
## The teams are the loaded season's (the user team at home), else a throwaway league's. Nothing is recorded: a scrimmage-
## stage fixture (clear weather, no crowd, no fatigue), and the result is dropped when the viewer closes.
## Headless runs (tests) build the same match through make_match / open_viewer.

signal closed

const TAKE_KEY := KEY_P
## The ratings override per side (0: the team's own): every rating of every soldier set to it for the lab game only.
const RATING_CHOICES := [0, 15, 50, 99]

var app: Node = null
var season: Season = null
var viewer: MatchViewer3D = null
var away_index := 1
var mode_index := 0   # into MatchEngine.GAME_ORDER
var _menu: Control
var _seed_label: Label
var _away_btn: Button
var _mode_btn: Button
var done_slide: Control = null   # FINISHED: REPLAY / EXIT
var _last_pilot := false
var _hint: Label
var _seed := 0
var rating_index := [0, 0]   # into RATING_CHOICES, home and away
var _rating_btns: Array[Button] = []
var _saved_stats := {}   # Soldier -> his own stats while an override is on


## Settings > Developer > Live-Fire Lab: opens the lab over `app`'s screen as its debug layer.
static func open(app: Node) -> void:
	if app.debug_layer:
		return
	var lab := LiveFireLab.new()
	lab.app = app
	app.debug_layer = lab
	app.add_child(lab)
	lab.closed.connect(func() -> void:
		app.debug_layer = null
		if app.screen:
			app.screen.visible = true
			app.focus_first.call_deferred(app.screen))
	if app.screen:
		app.screen.visible = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if season == null:
		season = app.season if app != null and app.get("season") != null else _throwaway()
	away_index = _first_opponent()
	_seed = randi() & 0x7fffffff
	_build_menu()


static func _throwaway() -> Season:
	return Season.new_franchise(4747, 0)


func home() -> Team:
	return season.user_team() if season.user_team() != null else season.league.teams[0]


func _first_opponent() -> int:
	var teams: Array = season.league.teams
	for i in teams.size():
		if teams[i] != home():
			return i
	return 0


## The lab fixture: home (the user team) against `away` on the lab field, seed `seed`.
static func make_match(home_team: Team, away: Team, seed: int) -> ScheduledMatch:
	var m := ScheduledMatch.new()
	m.stage = &"scrimmage"
	m.home = home_team
	m.away = away
	m.match_seed = seed
	m.field_abbrev = ArenaMap.LAB_ID
	return m


## A viewer on match `m` (not yet in the tree). `pilot`: PLAY with the home side's first starter. `mode` (a GAME_ORDER entry):
## just that one game, bare (no title or cards); &"" plays the whole scrimmage match. While it is open the props
## are drawn and collided from PropsMeshy.lab_library (only the Meshy pack, the walls drum walls).
static func open_viewer(m: ScheduledMatch, s: Season, pilot: bool, mode: StringName = &"") -> MatchViewer3D:
	var prev := Arena3D.prop_library
	Arena3D.prop_library = PropsMeshy.lab_library()
	var v := MatchViewer3D.new()
	v.tree_exited.connect(func() -> void: Arena3D.prop_library = prev, CONNECT_ONE_SHOT)
	v.season = s
	v.user_team = m.home
	v.gm_play = true   # the GM's PLAY rules: he can take a soldier, switch at breaks or watch
	v.bare = mode != &""
	v.setup(m)
	if v.bare:
		v.engine._game_number = MatchEngine.GAME_ORDER.find(mode)
		v.engine.single_game = true
	if pilot:
		v.pilot_id = v.engine.squads[0][0].soldier.id
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	return v


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.05, 0.07)
	_menu.add_theme_stylebox_override("panel", bg)
	add_child(_menu)
	var center := CenterContainer.new()
	_menu.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.custom_minimum_size.x = 620
	center.add_child(col)
	col.add_child(UiKit.display("LIVE-FIRE LAB", 54, Color.WHITE, true))
	var about := UiKit.label("A small field of only the Meshy props (jersey barriers, concrete pillars, wooden crates, steel drums,"
		+ " drum walls). Every round is a real projectile on every soldier: concrete, steel and drums stop it, wood lets it"
		+ " through weaker, and the damage is where it hits. Nothing is recorded.", 18, Color("#b4bfd0"))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(about)
	col.add_child(UiKit.label("%s (home)" % home().name.to_upper(), 20, UiKit.ACCENT))
	_away_btn = UiKit.button("", _cycle_away, 18)
	col.add_child(_away_btn)
	_mode_btn = UiKit.button("", _cycle_mode, 18)
	col.add_child(_mode_btn)
	for side in 2:
		var b := UiKit.button("", _cycle_rating.bind(side), 18)
		_rating_btns.append(b)
		col.add_child(b)
	_seed_label = UiKit.label("", 16, UiKit.MUTED)
	col.add_child(_seed_label)
	col.add_child(UiKit.button("NEW SEED", func() -> void:
		_seed = randi() & 0x7fffffff
		_refresh(), 16))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	var watch := UiKit.button("WATCH", _start.bind(false), 26)
	watch.custom_minimum_size = Vector2(200, 64)
	row.add_child(watch)
	var play := UiKit.button("PLAY", _start.bind(true), 26)
	play.custom_minimum_size = Vector2(200, 64)
	row.add_child(play)
	col.add_child(UiKit.label("WATCH: press P to take a soldier.   PLAY: Esc menu > Hand over to watch again.", 15, UiKit.MUTED))
	col.add_child(UiKit.back_button(_close, "< Back"))
	_refresh()
	watch.grab_focus.call_deferred()


func _refresh() -> void:
	_away_btn.text = "VS  %s  (change)" % (season.league.teams[away_index] as Team).name.to_upper()
	_seed_label.text = "Seed %d" % _seed
	_mode_btn.text = "MODE  %s  (change)" % String(MatchEngine.MODE_NAMES[mode()]).to_upper()
	for side in _rating_btns.size():
		var v: int = RATING_CHOICES[rating_index[side]]
		_rating_btns[side].text = "%s RATINGS  %s  (change)" % ["HOME" if side == 0 else "AWAY", "TEAM'S OWN" if v == 0 else "ALL %d" % v]


func _cycle_rating(side: int) -> void:
	rating_index[side] = (rating_index[side] + 1) % RATING_CHOICES.size()
	_refresh()


## Sets every soldier of 	eam to all- ratings for the lab game (restored by _restore_ratings); 0 leaves him be.
func _override_ratings(team: Team, v: int) -> void:
	if v <= 0:
		return
	for so: Soldier in team.roster:
		if not _saved_stats.has(so):
			_saved_stats[so] = so.stats.duplicate()
		so.stats = Stats.make_uniform(v)


func _restore_ratings() -> void:
	for so: Soldier in _saved_stats:
		so.stats = _saved_stats[so]
	_saved_stats.clear()


func mode() -> StringName:
	return MatchEngine.GAME_ORDER[mode_index]


func _cycle_mode() -> void:
	mode_index = (mode_index + 1) % MatchEngine.GAME_ORDER.size()
	_refresh()


func _cycle_away() -> void:
	var teams: Array = season.league.teams
	for k in teams.size():
		away_index = (away_index + 1) % teams.size()
		if teams[away_index] != home():
			break
	_refresh()


func _start(pilot: bool) -> void:
	if viewer != null:
		return
	_last_pilot = pilot
	var m := make_match(home(), season.league.teams[away_index], _seed)
	_override_ratings(m.home, RATING_CHOICES[rating_index[0]])
	_override_ratings(m.away, RATING_CHOICES[rating_index[1]])
	TeamKit.choice = {}
	viewer = open_viewer(m, season, pilot, mode())
	viewer.finished.connect(func(_r: MatchResult) -> void: _end_match())
	_menu.visible = false
	add_child(viewer)
	_hint = UiKit.label("P  take a soldier", 16, Color(1, 1, 1, 0.75))
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.position = Vector2(16, -40)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)


func _process(_delta: float) -> void:
	if viewer != null and viewer.engine.finished and done_slide == null:
		_show_done()   # one game, no cards or victory screen: the FINISHED slide
	if _hint != null and viewer != null:
		_hint.visible = viewer._pilot == null and not viewer.engine.finished and viewer.picker == null
		_hint.position = Vector2(16, size.y - 40)


## The game is over: FINISHED over the frozen field, the score and the round counts, REPLAY (same mode and side, a new
## seed) or EXIT (the lab menu).
func _show_done() -> void:
	viewer.hud.card.visible = false   # no SCRIMMAGE FINAL card under the slide
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var r := viewer.engine._result
	var body := 0
	var world := 0
	for e: Dictionary in viewer.live_log:
		if int(e.get("hit_id", -1)) >= 0 and not bool(e.get("friendly", false)):
			body += 1
		elif bool(e.get("hit", false)):
			world += 1
	done_slide = PanelContainer.new()
	done_slide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.03, 0.05, 0.82)
	done_slide.add_theme_stylebox_override("panel", bg)
	add_child(done_slide)
	var center := CenterContainer.new()
	done_slide.add_child(center)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	center.add_child(col)
	col.add_child(UiKit.display("FINISHED", 64, Color.WHITE, true))
	var g: Dictionary = r.games[0] if not r.games.is_empty() else {}
	var won: Team = viewer.teams[int(g.get("winner", 0))]
	col.add_child(UiKit.label("%s  -  %s wins  %s" % [String(MatchEngine.MODE_NAMES[mode()]).to_upper(), won.name.to_upper(),
		MatchResult.game_score_text(g) if not g.is_empty() else ""], 22, UiKit.ACCENT))
	var kills := 0
	for id in r.box:
		kills += int(r.box[id]["kills"])
	col.add_child(UiKit.label("Seed %d   %d kills   %d rounds fired: %d on bodies, %d on props" % [_seed, kills,
		viewer.live_log.size(), body, world], 17, UiKit.MUTED))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	var again := UiKit.button("REPLAY", replay, 26)
	again.custom_minimum_size = Vector2(200, 64)
	row.add_child(again)
	var out := UiKit.button("EXIT", _end_match, 26)
	out.custom_minimum_size = Vector2(200, 64)
	row.add_child(out)
	again.grab_focus.call_deferred()


## Another game of the same mode, watched or played as the last one, on a new seed.
func replay() -> void:
	_end_match()
	_start(_last_pilot)


func _unhandled_input(event: InputEvent) -> void:
	if viewer == null or viewer._pilot != null or viewer.engine.finished:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TAKE_KEY:
		take_soldier()
		get_viewport().set_input_as_handled()


## While watching: the person takes the home soldier the camera favours (the first living one on the floor).
func take_soldier() -> bool:
	if viewer == null or viewer._pilot != null or viewer.engine.finished:
		return false
	for c: MatchEngine.Combatant in viewer.engine.squads[0]:
		if c.alive:
			viewer.pilot_id = c.soldier.id
			PilotMode.seat(viewer)
			return viewer._pilot != null
	return false


func _end_match() -> void:
	if done_slide != null:
		done_slide.queue_free()
		done_slide = null
	if viewer != null:
		viewer.queue_free()
		viewer = null
	if _hint != null:
		_hint.queue_free()
		_hint = null
	_restore_ratings()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_seed = randi() & 0x7fffffff
	_refresh()
	_menu.visible = true


func _close() -> void:
	if viewer != null:
		viewer.queue_free()
		viewer = null
	_restore_ratings()
	closed.emit()
	queue_free()
