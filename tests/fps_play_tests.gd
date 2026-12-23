extends SceneTree
## PLAY (3D career match) UI tests: the matchup page's PLAY button rules, the runner launching over a fake game with the
## FpsMatchGame API, pause / sim-the-rest returning a result ScheduledMatch accepts, and (when it exists) the real game.
## Run: godot --headless --path . --script tests/fps_play_tests.gd

var _failures := 0
var _fail_tests := 0
var _passes := 0
var _current := ""
var _app: Node = null
var _hub: Node = null
var _gm_pick_id := -1   # the soldier _gm_play picked


## Stand-in with the FpsMatchGame API the runner codes against.
class FakeGame extends Node3D:
	signal game_started(number: int, mode: StringName)
	signal game_ended(game: Dictionary)
	signal round_started(number: int)
	signal round_ended(info: Dictionary)
	signal kill_happened(info: Dictionary)
	signal human_died(killer_id: int)
	signal human_respawned()
	signal match_finished(result: MatchResult)
	var mode: StringName = &"tdm"
	var game_number := 1
	var round_number := 1
	var game_scores: Array = [3, 1]
	var games_won: Array[int] = [0, 0]
	var clock_s := 12.0
	var time_left := -1.0
	var human: FpsPlayer = null
	var bots: Array = [[], []]
	var finished := false
	var result: MatchResult = null
	var respawn_left := 0.0
	var team_a: Team
	var team_b: Team
	var sim_calls := 0

	func human_respawn_left() -> float:
		return respawn_left

	func scoreboard() -> Array:
		var rows: Array = []
		for i in 2:
			for so in (team_a if i == 0 else team_b).starters():
				rows.append({"team": i, "name": so.tag(), "kills": 1, "deaths": 0, "assists": 0, "alive": true})
		return rows

	func sim_rest() -> MatchResult:
		sim_calls += 1
		finished = true
		var r := MatchResult.new()
		r.teams = [team_a, team_b]
		r.score = [2, 1]
		r.winner_index = 0
		r.games = [{"number": 1, "mode": &"tdm", "score": [50, 40], "winner": 0, "duration_s": 100.0, "rounds": []}]
		return r


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(_app)
	await process_frame
	_app.show_team_select()
	await process_frame
	_app.start_franchise(4242, 2)
	while not (_app.screen is Control and _app.screen.has_method("advance")):
		await process_frame
	await process_frame
	_hub = _app.screen
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			_current = String(method["name"])
			var before := _failures
			await call(_current)
			if _failures == before:
				_passes += 1
				print("  PASS  %s" % _current)
			else:
				_fail_tests += 1
				print("  FAIL  %s" % _current)
	print("
%d passed, %d failed" % [_passes, _fail_tests])
	Arena3D.release_shared()   # a static holding lambdas segfaults at exit
	quit(0 if _failures == 0 else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _fixture() -> ScheduledMatch:
	_hub.season.prepare_week()
	var m := _hub.user_match_this_week() as ScheduledMatch
	if m == null:
		m = ScheduledMatch.new()
		m.home = _hub.season.league.teams[0]
		m.away = _hub.season.league.teams[1]
		m.match_seed = 77
	return m


func _play_button(m: ScheduledMatch) -> Button:
	var page: Control = _hub.pages.matchup(m)
	root.add_child(page)
	var found: Button = null
	for b in page.find_children("*", "Button", true, false):
		if b.text == "PLAY":
			found = b
	page.queue_free()
	return found


func test_play_button_in_franchise_mode_opens_the_picker() -> void:
	var m := _fixture()
	check(not _hub.season.player_mode, "fixture hub starts in franchise mode")
	var b := _play_button(m)
	check(b != null and not b.disabled and _hub.play_block_reason(m) == "", "franchise mode: PLAY enabled for the GM's match")
	_hub.play_match(m)
	await process_frame
	var p: PilotPicker = _hub.pilot_picker
	check(p != null and p.kind == PilotPicker.PRE and _hub.viewer == null, "franchise PLAY opens CHOOSE YOUR SOLDIER first")
	if p == null:
		return
	var ut: Team = _hub.season.user_team()
	check(p.cards.size() == ut.lineup.size(), "a card for each of the five (bench not offered)")
	check(p.go_button.disabled, "nothing picked yet: no PLAY AS")
	p.back()
	await process_frame
	check(_hub.pilot_picker == null and _hub.viewer == null, "BACK returns to the matchup")
	var v := await _gm_play(m, 1)
	check(v != null and v.gm_play, "PLAY AS opens the viewer in franchise PLAY")
	if v != null:
		check(v.pilot_id == _gm_pick_id, "the picked soldier is piloted")
		check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == v.pilot_id, "piloted from the first frame")
		check(v.engine.team_sub_mode[v._user_index()] == MatchEngine.SUBS_MANUAL, "the GM still makes the subs")
		check(v._return_btn == null, "no Sim-to-my-return in franchise PLAY")
		check(v.find_child("CoachCard", true, false) == null, "no coach cards in franchise PLAY")
	await _close_viewer()


func test_play_button_rules_in_career_mode() -> void:
	var m := _fixture()
	var s: Season = _hub.season
	var ut := s.user_team()
	var starter: Soldier = ut.starters()[0]
	var bench: Soldier = null
	for so in ut.roster:
		if not (so in ut.starters()) and not so.is_injured():
			bench = so
			break
	s.player_team = ut
	s.player = starter
	s.player_mode = true
	var b := _play_button(m)
	check(b != null and not b.disabled, "career starter: PLAY enabled")
	check(_hub.play_block_reason(m) == "", "career starter: no block reason")
	if bench != null:
		s.player = bench
		b = _play_button(m)
		check(b != null and b.disabled and _hub.play_block_reason(m) != "", "career bench player: PLAY disabled (watch or sim only)")
		_hub.play_match(m)
		check(_hub.viewer == null, "career bench player: play_match refuses")
	s.player_mode = false
	s.player = null
	s.player_team = null


func _launch_fake(parent: Control, m: ScheduledMatch, human_soldier: Soldier, done: Array) -> FpsMatchRunner:
	FpsMatchRunner.game_factory = func(p: Node, home: Team, away: Team, _seed: int, human: Soldier, _field, _wx) -> Node:
		var g := FakeGame.new()
		g.team_a = home
		g.team_b = away
		p.add_child(g)
		if human != null:
			var pl := FpsPlayer.new()
			pl.team_id = 0
			g.add_child(pl)
			pl.setup(human)
			g.human = pl
		return g
	return FpsMatchRunner.launch(parent, m, func(r: MatchResult) -> void: done.append(r), human_soldier)


func test_runner_pause_and_sim_rest() -> void:
	var m := _fixture()
	var parent := Control.new()
	var backdrop := ColorRect.new()
	parent.add_child(backdrop)
	root.add_child(parent)
	var done: Array = []
	var human: Soldier = m.home.starters()[0]
	var r := _launch_fake(parent, m, human, done)
	await process_frame
	await process_frame
	check(not backdrop.visible, "runner hides the opaque backdrop")
	check(r.hud != null and r.game != null, "runner has a hud and a game")
	check(r.hud.top_text().contains("TEAM DEATHMATCH"), "hud top bar names the mode")
	r.pause_play()
	check(get_root().get_tree().paused, "pause menu pauses the tree")
	check(r.find_child("SimRestButton", true, false) != null, "pause menu offers SIM THE REST")
	r.resume_play()
	check(not paused, "resume unpauses")
	r.pause_play()
	r.sim_rest()
	for i in 4:
		await process_frame
	check(done.size() == 1, "sim the rest calls on_done once")
	if done.size() == 1:
		check(done[0].score[0] == 2 and done[0].winner_index == 0, "on_done gets the sim result")
		m.set_live_result(done[0])
		check(m.is_played() and m.needs_xp, "ScheduledMatch accepts the result")
	check(backdrop.visible, "backdrop restored at the end")
	check(not paused, "tree unpaused at the end")
	parent.queue_free()
	FpsMatchRunner.game_factory = Callable()
	m.result = null


func test_runner_result_card_and_spectate() -> void:
	var m := _fixture()
	var parent := Control.new()
	root.add_child(parent)
	var done: Array = []
	var r := _launch_fake(parent, m, null, done)  # no human: spectates from the start
	await process_frame
	await process_frame
	check(r.spectating, "all-bot match spectates")
	var g: FakeGame = r.game
	var res := MatchResult.new()
	res.teams = [m.home, m.away]
	res.score = [2, 0]
	res.winner_index = 0
	g.match_finished.emit(res)
	await process_frame
	check(r.hud.is_result_shown(), "result card shows on match_finished")
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_SPACE
	r._unhandled_input(ev)
	await process_frame
	check(done.size() == 1 and done[0] == res, "any key on the card finishes with the real result")
	parent.queue_free()
	FpsMatchRunner.game_factory = Callable()
	m.result = null


func test_real_game_sim_rest_if_present() -> void:
	if not ResourceLoader.exists(FpsMatchRunner.GAME_SCRIPT):
		print("    (FpsMatchGame not present yet, skipped)")
		return
	var m := _fixture()
	var parent := Control.new()
	root.add_child(parent)
	var done: Array = []
	var r := FpsMatchRunner.launch(parent, m, func(res: MatchResult) -> void: done.append(res), null)
	for i in 5:
		await process_frame
	check(r.game != null, "real game built")
	r.sim_rest()
	for i in 6:
		await process_frame
	check(done.size() == 1, "real game sim_rest finishes the runner")
	if done.size() == 1:
		var res: MatchResult = done[0]
		check(res.winner_index >= 0 and res.box.size() > 0, "real result has a winner and a box score")
		m.set_live_result(res)
		check(m.is_played(), "match accepts the real result")
	parent.queue_free()
	m.result = null


## The franchise presentation on a real played match: Arena3D drawing, the broadcast scorebug and feed, the victory screen at
## the end (also after SIM THE REST) and a result that is identical with and without it.
func test_runner_broadcast_presentation() -> void:
	if not ResourceLoader.exists(FpsMatchRunner.GAME_SCRIPT):
		return
	var results: Array = []
	for presented in [false, true]:
		var m := _fixture()
		var parent := Control.new()
		root.add_child(parent)
		var done: Array = []
		var opts := {}
		if presented:
			opts = {"arena3d": true, "quality": Arena3D.Quality.LOW, "season": _hub.season, "intro": false, "victory": true}
		var r := FpsMatchRunner.launch(parent, m, func(res: MatchResult) -> void: done.append(res), null, opts)
		for i in 5:
			await process_frame
		if presented:
			check(r.game.arena.visuals != null, "game arena drawn by Arena3D")
			check(r.hud.bug != null and r.hud.bfeed != null and r.hud.performers != null, "hud has the broadcast scorebug, feed and performers")
			check(not r.hud._top.visible, "plain text bar replaced by the scorebug")
		r.sim_rest()
		for i in 6:
			await process_frame
		if presented:
			check(r.victory != null and done.is_empty(), "victory screen shows after sim the rest and waits")
			r.victory.continued.emit()
			await process_frame
		check(done.size() == 1, "runner finishes (presented=%s)" % presented)
		if done.size() == 1:
			results.append(done[0])
		parent.queue_free()
		m.result = null
	if results.size() == 2:
		var a: MatchResult = results[0]
		var b: MatchResult = results[1]
		check(a.score == b.score and a.winner_index == b.winner_index and a.mvp_id == b.mvp_id, "same result with or without the 3D presentation")
		check(a.box == b.box, "same box score with or without the 3D presentation")


## The broadcast intro runs over the frozen match and hands the controls over when it ends.
func test_runner_intro_then_play() -> void:
	if not ResourceLoader.exists(FpsMatchRunner.GAME_SCRIPT):
		return
	var m := _fixture()
	var parent := Control.new()
	root.add_child(parent)
	var done: Array = []
	var opts := {"arena3d": true, "quality": Arena3D.Quality.LOW, "season": _hub.season, "intro": true, "victory": true}
	var r := FpsMatchRunner.launch(parent, m, func(res: MatchResult) -> void: done.append(res), null, opts)
	for i in 3:
		await process_frame
	check(r.intro != null and get_root().get_tree().paused and not r.hud.visible, "intro plays over a frozen match, hud hidden")
	r.intro.finished.emit()
	await process_frame
	check(r.intro == null and not get_root().get_tree().paused and r.hud.visible, "intro hands over to the match")
	r.sim_rest()
	for i in 6:
		await process_frame
	check(r.victory != null, "victory screen after the intro'd match")
	r.victory.continued.emit()
	await process_frame
	check(done.size() == 1, "finished")
	parent.queue_free()
	m.result = null


# --- career PLAY: the 3D viewer piloted on his soldier (PilotMode) ---------------------------------------------------

## Career player mode on `who` ("starter" / "bench"); returns the soldier, or null when the team has no fit bench player.
func _career(who: String) -> Soldier:
	var s: Season = _hub.season
	var ut := s.user_team()
	var pick: Soldier = ut.starters()[0]
	if who == "bench":
		pick = null
		for so in ut.roster:
			if not (so in ut.starters()) and not so.is_injured():
				pick = so
				break
	s.player_team = ut
	s.player = pick
	s.player_mode = pick != null
	return pick


func _close_viewer() -> void:
	if _hub.viewer != null:
		_hub.viewer.queue_free()
		_hub.viewer = null
	_hub._root.visible = true
	_hub.season.player_mode = false
	_hub.season.player = null
	_hub.season.player_team = null
	await process_frame


func test_play_pilots_his_soldier_in_the_viewer() -> void:
	var m := _fixture()
	var me := _career("starter")
	_hub.season.settings.pad_sensitivity = 1.5
	_hub.season.settings.invert_look = true
	_hub.play_match(m)
	await process_frame
	var v := _hub.viewer as MatchViewer3D
	check(v != null, "PLAY opens the 3D match viewer")
	if v != null:
		check(v.pilot_id == me.id, "the viewer pilots the career soldier")
		check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == me.id, "a starter is piloted from the first frame")
		check(v.engine.get("pilot") != null, "the engine skips the AI for him")
		check(v.engine.team_sub_mode.find(MatchEngine.SUBS_MANUAL) < 0, "the coach makes the subs in PLAY")
		check(not v._return_btn.visible, "no Sim-to-my-return while he plays")
	check(is_equal_approx(PilotInput.pad_sens, 1.5) and PilotInput.invert_y, "PLAY pushes the look settings into PilotInput")
	_hub.season.settings.pad_sensitivity = 1.0
	_hub.season.settings.invert_look = false
	PilotInput.apply(_hub.season.settings)
	await _close_viewer()


## A bench start can no longer be PLAYed from the hub (career PLAY is for starters), but the viewer still seats a pilot
## who is off the floor (pulled at a break, or the lineup moved under him): open it on the bench player directly.
func test_play_from_the_bench_watches_until_he_is_back() -> void:
	var m := _fixture()
	var me := _career("bench")
	if me == null:
		return
	_hub.play_match(m)
	await process_frame
	check(_hub.viewer == null, "the hub refuses career PLAY from the bench")
	_open_play(m, me)
	await process_frame
	var v := _hub.viewer as MatchViewer3D
	check(v != null and v.pilot_id == me.id, "the viewer opens on the bench player")
	if v == null:
		await _close_viewer()
		return
	check(v._pilot == null, "benched: not piloted")
	check(v.find_child("CoachCard", true, false) != null, "benched: the coach's card says so")
	check(v._return_btn.visible, "benched: Sim to my return is offered")
	v.sim_to_return()
	await process_frame
	if v._user_on_floor():
		check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == me.id, "back on: piloted again")
		check(not v._return_btn.visible, "back on: Sim to my return hidden")
	else:
		check(v.engine.finished, "never brought on: the match ran to its end")
	await _close_viewer()


## The seat follows the lineup at a game break: on -> piloted (coach card), pulled -> watching again. Manual subs stand in for
## the coach so the swap is certain; the first break always comes (a match is at least two games).
func test_play_seat_on_at_a_break() -> void:
	var me := _career("bench")
	if me == null:
		return
	var v := await _play_to_first_break(me, true)
	check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == me.id, "on at a break: piloted")
	check(not v._return_btn.visible, "on: Sim to my return hidden")
	check(v.find_child("CoachCard", true, false) != null, "on: the coach's card")
	await _close_viewer()


func test_play_seat_pulled_at_a_break() -> void:
	var me := _career("starter")
	var v := await _play_to_first_break(me, false)
	check(v._pilot == null and v.pilot_id == me.id, "pulled: watching, still his match to play")
	check(v._return_btn.visible, "pulled: Sim to my return offered")
	var ep: MatchPilot = v.engine.get("pilot")
	check(ep == null or ep.soldier_id < 0, "pulled: the engine runs everyone (no one piloted; WatchLive's live fire may be on)")
	check(v.find_child("CoachCard", true, false) != null, "pulled: the coach's card")
	await _close_viewer()


## Career PLAY on `me`: through the hub when he may play (a starter), else straight into the viewer (bench seat tests).
func _open_play(m: ScheduledMatch, me: Soldier) -> void:
	if _hub.play_block_reason(m) == "":
		_hub.play_match(m)
	else:
		PilotInput.apply(_hub.season.settings)
		_hub._open_match_viewer(m, me.id)


## PLAY with the user team on manual subs, run to the first break, swap `me` on (or off), and on to the next game's start.
func _play_to_first_break(me: Soldier, bring_on: bool) -> MatchViewer3D:
	_open_play(_fixture(), me)
	await process_frame
	var v := _hub.viewer as MatchViewer3D
	v.engine.team_sub_mode[v._user_index()] = MatchEngine.SUBS_MANUAL
	if v.intro != null:
		v._end_intro()   # a bench start keeps the broadcast intro
	v.set_speed(5.0)
	var swapped := false
	var guard := 0
	while guard < 200000 and not v.engine.finished:
		guard += 1
		if guard % 50 == 0:
			await process_frame   # timers (the intermission card) need real frames
		v.advance(1.0 / 30.0)
		if v.subs != null:
			var slot: StringName = v.subs.info["floor"][0]["slot"]
			for row: Dictionary in v.subs.info["floor"]:
				if row["soldier"] == me:
					slot = row["slot"]
			v.subs.pick_starter(slot)
			v.subs.pick_bench(me if bring_on else v.subs.info["bench"][0]["soldier"])
			v.subs.confirm()
			swapped = true
		elif v._hold and v.hud.card.visible:
			v.continue_from_card()
		elif swapped and not v._hold and not v._needs_sync():
			break
	check(swapped and v._user_on_floor() == bring_on, "the swap at the first break took (guard %d)" % guard)
	return v


## Franchise PLAY through the hub: PLAY, pick card `card` of the five (stage order), into the viewer.
func _gm_play(m: ScheduledMatch, card: int) -> MatchViewer3D:
	_hub.play_match(m)
	await process_frame
	var p: PilotPicker = _hub.pilot_picker
	if p == null:
		return null
	p.select(card)
	_gm_pick_id = p.selected_soldier().id
	p.confirm()
	await process_frame
	var v := _hub.viewer as MatchViewer3D
	if v != null and _hub.season.settings.viewer_intro:
		check(v.intro != null and not (v._pilot as PilotMode).hud.visible, "PLAY keeps the broadcast intro, pilot HUD hidden")
		v._end_intro()
		check((v._pilot as PilotMode).camera.current and (v._pilot as PilotMode).hud.visible and not v._bar.visible,
			"after the intro: his shoulder camera and HUD, no watch bar")
		var mode := v._pilot as PilotMode
		var yaw := mode.body.yaw
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(40, 0)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:   # headless may not capture
			mode._input(mm)
			check(not is_equal_approx(mode.body.yaw, yaw), "mouse motion turns him (the SubViewport never gets it)")
	return v


## Franchise PLAY to the first break: checks the sub screen comes BEFORE any picker, subs `sub_out_pilot` (the piloted man,
## else another starter) for the first bench man, confirms, and returns the viewer with the picker up.
func _gm_to_break(sub_out_pilot: bool) -> MatchViewer3D:
	var v := await _gm_play(_fixture(), 2)
	if v == null:
		return null
	v.use_3d_picker = false
	v.set_speed(5.0)
	var guard := 0
	while guard < 200000 and not v.engine.finished:
		guard += 1
		if guard % 50 == 0:
			await process_frame
		v.advance(1.0 / 30.0)
		if v.subs != null:
			check(v.picker == null, "the sub screen comes first: no picker under it")
			var slot: StringName = &""
			for row: Dictionary in v.subs.info["floor"]:
				if (row["soldier"].id == v.pilot_id) == sub_out_pilot:
					slot = row["slot"]
			v.subs.pick_starter(slot)
			v.subs.pick_bench(v.subs.info["bench"][0]["soldier"])
			v.subs.confirm()
			await process_frame
			break
		elif v._hold and v.hud.card.visible:
			v.continue_from_card()
	check(v.subs == null and v.picker != null, "after the subs are confirmed: the picker (guard %d)" % guard)
	check(v._hold, "the match stays held while he picks")
	return v


## Plays on from a break to the next game's start (the lineup synced).
func _gm_on_to_next_game(v: MatchViewer3D) -> void:
	var guard := 0
	while guard < 20000 and not v.engine.finished and (v._hold or v._needs_sync()):
		guard += 1
		if guard % 50 == 0:
			await process_frame
		v.advance(1.0 / 30.0)


func test_franchise_break_keep_or_switch() -> void:
	var v := await _gm_to_break(false)
	if v == null or v.picker == null:
		await _close_viewer()
		return
	var me := v.pilot_id
	var before: Node = v._pilot
	check(v.picker.kind == PilotPicker.BREAK, "he is still on: KEEP OR SWITCH")
	check(v.picker.selected_soldier() != null and v.picker.selected_soldier().id == me, "his man is preselected")
	check(not (v._pilot as PilotMode).hud.visible and not v._bar.visible, "the pilot HUD steps aside, no watch bar")
	v.picker.confirm()
	await process_frame
	check(v.picker == null and v.pilot_id == me and v._pilot == before, "KEEP: the same pilot carries on")
	await _gm_on_to_next_game(v)
	check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == me, "next game: still piloting him")
	await _close_viewer()


func test_franchise_subbed_out_pick_next() -> void:
	var v := await _gm_to_break(true)
	if v == null or v.picker == null:
		await _close_viewer()
		return
	var old := v.pilot_id
	check(v.picker.kind == PilotPicker.SUBBED_OUT, "subbed out: PICK WHO TO PLAY NEXT")
	var men: Array = v.picker.order()
	check(men.size() == 5 and men.all(func(so: Soldier) -> bool: return so.id != old), "the five on the new floor, not him")
	check(v.picker.selected_soldier() == null, "nobody preselected")
	var incoming: Soldier = v.engine.sub_info(v._user_index())["floor"][0]["soldier"]
	for so: Soldier in men:
		if v.engine.result().subs.any(func(s: Dictionary) -> bool: return s["in_id"] == so.id):
			incoming = so   # the man he just brought on (no actor until the next game starts)
	v.picker.select_soldier(incoming)
	v.picker.confirm()
	await process_frame
	check(v.pilot_id == incoming.id, "the pick is the new pilot")
	await _gm_on_to_next_game(v)
	check(v._pilot != null and (v._pilot as PilotMode).pilot.soldier_id == incoming.id, "next game: piloting the sub")
	check(v.engine.get("pilot") != null and v.engine.pilot.soldier_id == incoming.id, "the engine skips the AI for him")
	await _close_viewer()


func test_franchise_watch_instead_at_a_break() -> void:
	var v := await _gm_to_break(false)
	if v == null or v.picker == null:
		await _close_viewer()
		return
	v.picker.back()
	await process_frame
	check(v.picker == null and v._pilot == null and v.pilot_id < 0, "WATCH INSTEAD: nobody piloted")
	check(v._bar.visible and not v._hold, "the watch bar is back and play goes on")
	await _close_viewer()


func test_franchise_take_over_a_teammate() -> void:
	var v := await _gm_play(_fixture(), 0)
	if v == null:
		await _close_viewer()
		return
	var ui := v._user_index()
	var mate: MatchEngine.Combatant = null
	var enemy: MatchEngine.Combatant = v.engine.squads[1 - ui][0]
	for c: MatchEngine.Combatant in v.engine.squads[ui]:
		if c.soldier.id != v.pilot_id:
			mate = c
	var me := v.pilot_id
	PilotMode.take_over(v, enemy.soldier.id)
	check(v.pilot_id == me, "an enemy can't be taken over")
	var p := v._pilot as PilotMode
	check(p.take_over_target() == null, "alive: no TAKE OVER prompt")
	PilotMode.take_over(v, mate.soldier.id)
	await process_frame
	check(v.pilot_id == mate.soldier.id and v._pilot != null and v._pilot != p, "take_over: a new pilot on the teammate")
	check(v.engine.pilot.soldier_id == mate.soldier.id, "the engine hands the AI's old man back and skips the new one")
	check(not is_instance_valid(p) or p.is_queued_for_deletion(), "the old pilot is released")
	await _close_viewer()


## Live fire: the AI's rounds are real BulletPool rounds that fly, then land on a body, the world or nothing.
func test_franchise_play_rounds_fly_and_land() -> void:
	var v := await _gm_play(_fixture(), 2)
	if v == null:
		await _close_viewer()
		return
	var mode := v._pilot as PilotMode
	check(mode.bullets != null and mode.bullets.visual != null and mode.weapon.projectiles == mode.bullets,
		"one pooled, drawn BulletPool for his rounds and the AI's")
	var most := 0
	var guard := 0
	while guard < 3600 and not v.engine.finished and int(mode.fire.tally[&"rounds"]) < 40:
		guard += 1
		v.advance(1.0 / 30.0)
		mode.frame(1.0 / 30.0)
		most = maxi(most, mode.bullets.live())
		if guard % 30 == 0:
			await physics_frame
	var t: Dictionary = mode.fire.tally
	var ended := int(t[&"body"]) + int(t[&"world"]) + int(t[&"air"])
	check(int(t[&"rounds"]) > 0, "the AI fired (%d rounds)" % int(t[&"rounds"]))
	check(most > 0 and mode.bullets.rays > 0, "rounds were in the air and swept (%d at once)" % most)
	check(ended > 0 and ended <= int(t[&"rounds"]), "rounds landed after flying (%d of %d)" % [ended, int(t[&"rounds"])])
	check(int(t[&"auto"]) + int(t[&"burst"]) + int(t[&"tap"]) > 0,
		"each string was fired by a discipline (auto %d, burst %d, tap %d)" % [t[&"auto"], t[&"burst"], t[&"tap"]])
	await _close_viewer()

## Last (it sims the week): the piloted match's result is the fixture's result.
func test_play_result_reaches_the_fixture() -> void:
	var m := _fixture()
	_career("starter")
	_hub.play_match(m)
	await process_frame
	var v := _hub.viewer as MatchViewer3D
	check(v != null, "viewer open")
	if v == null:
		return
	(v._pilot as PilotMode).release()
	v.sim_to_end()
	var guard := 0
	while _hub.viewer != null and guard < 3000:
		guard += 1
		await process_frame
		if not is_instance_valid(v):
			break
		if v.victory != null:
			v.victory._advance()
		elif v._hold and v.hud.card.visible:
			v.continue_from_card()
	check(_hub.viewer == null, "the viewer closes after the match")
	check(m.is_played() and m.result != null, "set_live_result stored the piloted match's result")
	_hub.season.player_mode = false
	_hub.season.player = null
	_hub.season.player_team = null
