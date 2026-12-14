class_name MatchViewer3D
extends Control
## Live 3D three-quarter broadcast view of a match, driven tick-by-tick by the same MatchEngine used for simming.
## Same public surface as the 2D MatchViewer (`setup`, `finished`, `speed`, `paused`, `toggle_pause`, `set_speed`,
## `sim_to_end`), so the hub can open either one.
##
## Read-only on the engine: it steps it on a real-time clock and reads Combatant fields and `visual_events`
## (never RNG). All visual randomness (miss spread, sparks) uses its own RandomNumberGenerator, so a match watched
## here finishes with exactly the same MatchResult as `MatchEngine.simulate` with the same seed.
##
## Parts: Arena3D (floor, props, weather) + 10 SoldierActors + BroadcastCamera inside a SubViewport, the
## BroadcastHud over it (scorebug, lower-thirds, kill feed, performers, box score, cards), a squad list to pick a
## soldier to follow, and a control strip.
##
## Keys: Space pause, 1-4 speed (1x 2x 3x 5x), B broadcast cam, C cinematic cuts, T tactical (top-down),
## F follow the selected soldier, Q low/high quality, Tab (held) box score.

signal finished(result: MatchResult)
## Career bench flow (`stop_for`): the coach brought the person back on at a game break. The engine is left at that break; the
## owner takes the match back into first person.
signal returned
## Emitted when the viewer's quality switch is toggled, so the owner can persist it.
signal quality_changed(low: bool)
## Emitted when Auto quality dropped the viewer to Low (not a choice: the owner must not persist it).
signal quality_auto_dropped
## Emitted when the uniform style (solid kit / camo) is switched, so the owner can persist it.
signal uniform_changed(camo: bool)
## Audio hooks from the victory screen (&"slam", &"whoosh", &"flash", &"mvp_reveal", &"count_tick", &"ready", &"continue").
signal victory_cue(name: StringName)

const SPEEDS := [1.0, 2.0, 3.0, 5.0]
const SPARK_POOL := 40
## Real seconds the sim waits after a round ends so the celebration and lower-third can play.
const ROUND_HOLD_S := 1.4
const CELEBRATE_S := 2.2

## Clutch moment: a decisive kill (last kill of a round, a 1vN win, the kill that ends the match) slows the viewer to
## CLUTCH_SCALE for CLUTCH_S real seconds with ease in/out. Playback only: the engine still steps the same ticks.
const CLUTCH_S := 1.2
const CLUTCH_SCALE := 0.3
const CLUTCH_IN := 0.2
const CLUTCH_OUT := 0.4

enum View { BROADCAST, CINEMATIC, TACTICAL, FOLLOW }

var engine: MatchEngine
var match_ref: ScheduledMatch
var teams: Array = []
var speed := 2.0
var paused := false
## Cheaper rendering: no shadows or crowd, thinner particles, no MSAA. Set before adding to the tree.
var low_quality := false
## Auto quality: starts on whatever low_quality says (High) and drops to Low when the frame rate cannot hold about 60.
var auto_quality := false
var _governor := QualityGovernor.new()
## Uniform style: camouflage in the team colours (true) or solid kits (false, the default). Applied live (key U).
var camo := false

## The user's club (the hub sets it). With stamina v2 on, that side's substitutions are made on the sub screen at each game
## break; everyone else subs automatically. Null = nobody (both sides auto, no screen).
var user_team: Team
var subs: SubScreen
## Career bench flow: the person's soldier, who is not on the floor. The viewer stops at the first game break after which he is
## (`returned`), and offers "Sim to my return". Null = a normal viewer.
var stop_for: Soldier = null
var _return_btn: Button
var _ragdoll_props: Array = []

var hud: BroadcastHud
var cam: BroadcastCamera
var arena3d: Arena3D
var actors := {}  # soldier id -> SoldierActor

var _by_id := {}  # soldier id -> Combatant
var _squads: Array = []
var _rings: Array = []  # ground ring colours [home, away]
var _kits: Array = []  # [{main, trim}] for [home, away], see TeamKit
var _acc := 0.0
var _clutch_t := -1.0   # real seconds into a clutch moment, -1 = none
var clutch_count := 0
var _clutch_punch := true   # camera punch/shake only on the match-ending kill, not on team wipes
var _clock := 0.0
var _hold := false  # waiting on an intermission / final card
var _hold_until := 0.0
var _done := false
var _rng := RandomNumberGenerator.new()  # visual jitter only; never touches the engine
var _view := View.BROADCAST
var _selected := -1
var _prev_hp := {}
var _hit_flags := {}
var _fire_until := {}  # soldier id -> _clock until which he counts as firing (camera framing)
var _celebrate := [0.0, 0.0]
var _hill_state := -9
var victory: BroadcastVictory
## The league season for the pre-match intro's facts (the hub sets it); null = no season context (fewer cards).
var season: Season
## Play the broadcast intro before the first tick (the hub turns it on from the franchise setting).
var intro_enabled := false
var intro: BroadcastIntro
var istage: IntroStage
var _hud_in := -1.0
var vstage: VictoryStage
var _instant_final := false   # Sim to End: show the plain final card, not the victory screen
var _vstage_live := false     # the victory stage owns the camera

## Round replay: after each game, and each sudden-death round, the best play of it is shown again (see ReplayRecorder,
## BestPlay, ReplayStage, BroadcastReplay). The hub turns it on from the franchise setting; Sim to End never plays one.
const REPLAY_ENTER_S := 0.8
const REPLAY_EXIT_S := 0.8
enum Replay { NONE, ENTER, PLAY, EXIT }
var replay_enabled := false
var replays_played := 0
var last_plan: Dictionary = {}
var _rec := ReplayRecorder.new()
var _rp := Replay.NONE
var _rp_t := 0.0
var _rp_stage: ReplayStage
var _rp_ui: BroadcastReplay
var _rp_plan: Dictionary = {}
var _rp_after := Callable()
var _rp_cheer := -1
var _rp_switched := false
var _gate_cb := Callable()
var _gate_pending := false
var _last_snaps: Array = []
var _replay_focus := -1
var _rp_ticks: Array = []        # the clip's ticks (from the recorder, or a highlight bank entry)
var _rp_deaths := {}             # soldier id -> SoldierActor.death_info() when the replay began (restored after)
## Postgame highlight reel (the victory screen's WATCH HIGHLIGHTS): the match's best plays one after another through the
## same replay, kept in a HighlightBank harvested as the match goes. Only when replays are on.
var highlights := HighlightBank.new()
var reel_played := 0             # clips of the reel shown (tests)
var _reel: Array = []
var _reel_i := -1
var _reel_on := false
var _sun_mask := 0xFFFFF

var _svc: SubViewportContainer
var _vp: SubViewport
var _world: Node3D
var _actor_root: Node3D
var _spark_root: Node3D
var _sparks: Array = []  # {node, age, life, base}
var _spark_next := 0
var _fx: ImpactFx   # casings, dust and scuffs (High tier only)
var _roster_cols: Array = []  # [away column (left), home column (right)]
var _rows := {}  # soldier id -> RosterRow
var _perf_hits: Array = []
var _speed_btns: Array = []
var _view_btns: Array = []
var _pause_btn: Button
var _quality_btn: Button
var _camo_btn: Button
var _sim_btn: Button
var _bar: PanelContainer
var _paused_label: Label


func setup(m: ScheduledMatch) -> void:
	match_ref = m
	if m.is_scrimmage():
		intro_enabled = false   # a scrimmage gets a plain SCRIMMAGE title instead of the broadcast intro / victory / replays
		replay_enabled = false
	setup_engine(m, m.live_engine())


## Like setup, with the engine already built (the career bench flow starts it part-way with start_from, see FpsBench).
func setup_engine(m: ScheduledMatch, eng: MatchEngine) -> void:
	match_ref = m
	if m.is_scrimmage():
		intro_enabled = false
		replay_enabled = false
	engine = eng
	engine.record = true
	teams = [m.home, m.away]
	if MatchEngine.stamina_v2 and user_team != null and teams.has(user_team):
		var modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]
		modes[teams.find(user_team)] = MatchEngine.SUBS_MANUAL
		engine.team_sub_mode = modes
	_squads = _floor_now()
	for squad in engine.squads:
		for c in squad:
			_by_id[c.soldier.id] = c
	_rng.seed = m.match_seed ^ 0x5eed
	_kits = TeamKit.outfits(m.home, m.away)
	_rings = TeamKit.ring_colours(_kits)
	UiKit.team_accent = {teams[0].abbrev: TeamKit.ui_colour(_kits[0]["main"]), teams[1].abbrev: TeamKit.ui_colour(_kits[1]["main"])}


func _exit_tree() -> void:
	UiKit.team_accent = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	UiKit.install_fonts()
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_build_world()
	hud = BroadcastHud.new()
	hud.own_cards = true
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.left_index = 1  # "AWAY @ HOME": away on the left, home on the right (the camera is on the -z sideline)
	hud.setup(engine, match_ref)
	hud.card_continued.connect(func(_kind): continue_from_card())
	hud.final_handler = _on_match_end_final
	hud.card_gate = _gate
	_build_rosters()
	_build_controls()
	_paused_label = UiKit.label("PAUSED", 20, UiKit.ACCENT)
	_paused_label.visible = false
	_paused_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_paused_label)
	resized.connect(_layout)
	_layout()
	_apply_quality()
	set_speed(speed)
	_push_all(true)
	cam.snap()
	cam.update(0.016, _cam_soldiers())
	if intro_enabled:
		_start_intro()
	elif match_ref.is_scrimmage():
		_start_scrimmage_title()


## Offseason scrimmage: no flyover or cards, just a short title over the starting positions.
func _start_scrimmage_title() -> void:
	_hold = true
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UiKit.label("OFFSEASON SCRIMMAGE", 72, Color.WHITE)
	t.add_theme_font_override("font", UiKit.font_heavy)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	t.add_theme_constant_override("outline_size", 8)
	v.add_child(t)
	var sub := UiKit.label("%s  vs  %s" % [teams[0].name.to_upper(), teams[1].name.to_upper()], 30, UiKit.ACCENT.lightened(0.3))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	sub.add_theme_constant_override("outline_size", 6)
	v.add_child(sub)
	center.add_child(v)
	add_child(center)
	center.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(center, "modulate:a", 1.0, 0.4)
	tw.tween_interval(1.7)
	tw.tween_property(center, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func():
		center.queue_free()
		_hold = false)


func _build_world() -> void:
	_svc = SubViewportContainer.new()
	_svc.stretch = true
	_svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_svc)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.handle_input_locally = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_svc.add_child(_vp)
	_world = Node3D.new()
	_vp.add_child(_world)
	var colors: Array = [_kits[0]["main"], _kits[1]["main"]]
	# The game's hand-built prop set (no third-party assets); a null library would draw the old box props.
	if Arena3D.prop_library == null:
		Arena3D.prop_library = ProceduralProps.library()
	arena3d = Arena3D.build(engine.arena, engine.weather, {
		"home": teams[0].abbrev, "away": teams[1].abbrev, "team_colors": colors,
		"quality": Arena3D.Quality.LOW if low_quality else Arena3D.Quality.HIGH, "far_side": true})
	_world.add_child(arena3d)
	_actor_root = Node3D.new()
	_world.add_child(_actor_root)
	_spark_root = Node3D.new()
	_world.add_child(_spark_root)
	_ragdoll_props = SoldierRagdoll.pack_props(engine.arena.props)
	for i in 2:
		for c: MatchEngine.Combatant in engine.squads[i]:
			_add_actor(c, i)
	cam = BroadcastCamera.new()
	cam.sideline = -1.0  # camera on the -z sideline: +x (away) is screen-left, -x (home) screen-right
	_world.add_child(cam)
	cam.setup(arena3d.bounds(), ArenaMap.HILL.get_center())
	cam.camera.current = true
	_build_sparks()
	_fx = ImpactFx.new()
	_fx.enabled = not low_quality
	_world.add_child(_fx)


## The combatants on the floor now (copies of the engine's arrays: a game break replaces the engine's combatants as soon as
## the lineups are final, but the viewer keeps showing the finished game's until the next one starts, see sync_squads).
func _floor_now() -> Array:
	return [engine.squads[0].duplicate(), engine.squads[1].duplicate()]


func _add_actor(c: MatchEngine.Combatant, i: int) -> void:
	var a := SoldierActor.new()
	a.ragdoll_props = _ragdoll_props
	a.set_camo(camo)
	a.callsign = c.soldier.tag()
	a.set_outfit(_kits[i]["main"], _kits[i]["trim"], _kits[i].get("base", Color(0, 0, 0, 0)))
	if c.soldier.look:
		a.set_skin(Look.SKIN[c.soldier.look.skin])
	a.set_look_soldier(c.soldier)
	a.set_ring_color(_rings[i])
	a.show_stamina = MatchEngine.stamina_v2
	_actor_root.add_child(a)
	a.snap_to(c.pos)
	actors[c.soldier.id] = a
	_prev_hp[c.soldier.id] = c.hp


## After a game break the engine holds new combatants (a bench player came on, someone went off): the soldier actors, the
## squad lists and the HUD follow engine.squads. `_by_id` keeps everyone seen, for the screens that look players up by id.
func sync_squads() -> void:
	var live := {}
	for i in 2:
		for c: MatchEngine.Combatant in engine.squads[i]:
			live[c.soldier.id] = true
			_by_id[c.soldier.id] = c
			if not actors.has(c.soldier.id):
				_add_actor(c, i)
	for id in actors.keys():
		if not live.has(id):
			(actors[id] as SoldierActor).queue_free()
			actors.erase(id)
			_prev_hp.erase(id)
			_fire_until.erase(id)
	if _selected >= 0 and not actors.has(_selected):
		_selected = -1
		if _view == View.FOLLOW:
			set_view(View.BROADCAST)
	_squads = _floor_now()
	hud.refresh_squads()
	_fill_rosters()
	_apply_quality()
	set_speed(speed)
	_push_all(true)
	cam.snap()


func _build_sparks() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.1
	mesh.height = 0.2
	mesh.radial_segments = 8
	mesh.rings = 4
	for i in SPARK_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_spark_root.add_child(mi)
		_sparks.append({"node": mi, "age": 99.0, "life": 0.3, "base": 1.0, "vel": Vector3.ZERO})


# --- public surface (same as MatchViewer) ---------------------------------------------------

func toggle_pause() -> void:
	if _hold and _rp == Replay.NONE:
		return
	paused = not paused
	if _pause_btn:
		_pause_btn.text = "Resume" if paused else "Pause"
	if _paused_label:
		_paused_label.visible = paused
	if hud:
		hud.set_paused(paused)


func set_speed(s: float) -> void:
	speed = s
	for a in actors.values():
		a.set_playback_speed(s)
	for i in _speed_btns.size():
		UiKit.style_button(_speed_btns[i], UiKit.ACCENT.darkened(0.45) if SPEEDS[i] == s else UiKit.PANEL_HI)


## Finish the match instantly (same engine, so the result is identical to watching it out).
func sim_to_end() -> void:
	if engine.finished or _done:
		return
	if intro != null:
		_end_intro()   # Sim to End during the intro: no intro, straight to the result
	_replay_abort()   # and no replay
	_clutch_end()
	hud.card.visible = false
	_hold = false
	paused = false
	hud.set_paused(false)
	engine.record = false
	engine.visual_events.clear()
	if subs != null:
		subs.queue_free()   # an open sub screen: the rule decides the rest
		subs = null
		_hud_show(true)
	while engine.step():
		for i in 2:
			if engine.awaiting_team(i):
				engine.use_auto_subs(i)
				engine.confirm_lineup(i)
	engine.record = true
	if _needs_sync():
		sync_squads()
	_push_all(true)
	cam.snap()
	_instant_final = true
	hud.push_events([{"t": "match_end"}])
	_instant_final = false
	_hold = true


## Career bench flow: plays on at once until the person is back on the floor after a game break (or the match is over).
func sim_to_return() -> void:
	if stop_for == null or engine.finished or _done:
		return
	if intro != null:
		_end_intro()
	_replay_abort()
	_clutch_end()
	hud.card.visible = false
	_hold = false
	paused = false
	hud.set_paused(false)
	engine.record = false
	engine.visual_events.clear()
	var back := false
	var n := engine.result().games.size()
	while engine.step():
		var g := engine.result().games.size()
		if g > n:
			n = g
			if _user_on_floor():
				back = true
				break
	engine.record = true
	if back:
		_done = true
		returned.emit()
		return
	if _needs_sync():
		sync_squads()
	_push_all(true)
	cam.snap()
	_instant_final = true
	hud.push_events([{"t": "match_end"}])
	_instant_final = false
	_hold = true


func _user_on_floor() -> bool:
	if stop_for == null:
		return false
	for squad in engine.squads:
		for c: MatchEngine.Combatant in squad:
			if c.soldier == stop_for:
				return true
	return false


## Lines the ten soldiers up on their spawn zones, facing the field, for the intro (nothing is stepped).
func _line_up() -> void:
	for ti in 2:
		var zone := arena3d.spawn_rect(ti)
		var x := zone.get_center().x
		var k := 0
		for c: MatchEngine.Combatant in _squads[ti]:
			var p := Vector2(x, -10.0 + 5.0 * k)
			var a: SoldierActor = actors[c.soldier.id]
			a.snap_to(p)
			a.standby = GltfSoldierModel.Standby.ARMED   # rifle_idle while lined up (glTF soldiers only)
			a.push_snapshot({"pos": p, "prev_pos": p, "hp": 100.0, "alive": true, "posture": &"point", "target_pos": Vector2(0.0, p.y)})
			k += 1


## The broadcast intro: flyover, matchup, starting fives, the cards the data supports, then the hand-over to the broadcast.
func _start_intro() -> void:
	_hold = true
	hud.visible = false
	for col in _roster_cols:
		col.visible = false
	_bar.visible = false
	_line_up()
	cam.snap()
	cam.update(0.016, _cam_soldiers())
	var facts := IntroFacts.build(season, match_ref, true)
	var soldiers := {}
	for t: Team in teams:
		for so: Soldier in t.roster:
			soldiers[so.id] = so   # portraits for cards about players who are not starters too
	for id in _by_id:
		soldiers[id] = _by_id[id].soldier
	intro = BroadcastIntro.new()
	add_child(intro)
	intro.setup(facts, teams, _rings, soldiers)
	istage = IntroStage.new()
	_world.add_child(istage)
	istage.begin(intro.duration(), intro.finish_at(), cam.camera.global_transform, cam.camera.fov, Fx.is_reduced())
	if IntroLineup.available():
		# the starting fives as 3D models on their touchlines; each team's star gets the push-in there
		intro.lineup_3d = true
		var fives: Array = [[], []]
		for ti in 2:
			for row: Dictionary in facts["fives"][ti]:
				fives[ti].append(soldiers.get(row["id"]))
		istage.attach_lineup(arena3d, actors, fives, _kits, _rings, intro.lineup_windows(), low_quality)
	else:
		istage.attach_spotlight(arena3d, actors, _rings, intro.star_windows(), low_quality)   # the star spotlight beats
	intro.cue.connect(func(n): victory_cue.emit(n))
	intro.finished.connect(_end_intro)
	intro.start()


## Intro over (or cut short by Sim to End): back to the broadcast camera, HUD slides in, play starts.
func _end_intro() -> void:
	if intro == null:
		return
	intro.queue_free()
	intro = null
	if istage != null:
		istage.queue_free()
		istage = null
	for a: SoldierActor in actors.values():
		a.standby = GltfSoldierModel.Standby.OFF
	cam.camera.current = true
	cam.snap()
	hud.visible = true
	for col in _roster_cols:
		col.visible = true
	_bar.visible = true
	_hud_in = 0.0
	_push_all(true)
	_hold = false


func _slide_hud_in(delta: float) -> void:
	if _hud_in < 0.0:
		return
	_hud_in += delta
	var u := clampf(_hud_in / 0.6, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - u, 3.0)
	hud.position.y = lerpf(-110.0, 0.0, e)
	hud.modulate.a = e
	for col in _roster_cols:
		col.modulate.a = e
	_bar.modulate.a = e
	if u >= 1.0:
		_hud_in = -1.0


## The match ended: play the victory screen (Sim to End shows the plain final card instead).
func _on_match_end_final() -> void:
	if match_ref.is_scrimmage():
		_clutch_end()
		_hold = true
		hud.open_classic_final()   # no victory celebration for a scrimmage: the plain SCRIMMAGE FINAL card
		return
	if _instant_final:
		hud.open_classic_final()
		return
	_hold = true
	if _gate(_start_victory):
		return   # the round replay comes first
	_start_victory()


func _start_victory() -> void:
	_clutch_end()
	_hold = true
	hud.visible = false
	for col in _roster_cols:
		col.visible = false
	_bar.visible = false
	_paused_label.visible = false
	var r := engine.result()
	var w := r.winner_index
	var mt := 0
	var mc: MatchEngine.Combatant = _by_id.get(r.mvp_id)
	if mc != null:
		mt = mc.team
	victory = BroadcastVictory.new()
	victory.has_highlights = replay_enabled and not _reel_clips().is_empty()
	add_child(victory)
	victory.setup(r, engine, _rings, _by_id)   # the vivid ring colours: a grey kit with blue trim shows blue here
	vstage = VictoryStage.new()
	_world.add_child(vstage)
	vstage.setup({"main": _kits[w]["main"], "trim": _kits[w]["trim"], "base": _kits[w].get("base", Color(0, 0, 0, 0)), "camo": camo, "ring": _rings[w]},
		{"main": _kits[mt]["main"], "trim": _kits[mt]["trim"], "base": _kits[mt].get("base", Color(0, 0, 0, 0)), "camo": camo, "ring": _rings[mt]}, low_quality, Fx.is_reduced())
	if arena3d.sun != null:
		_sun_mask = arena3d.sun.light_cull_mask
		arena3d.sun.light_cull_mask = 1   # the stage has its own lights
	victory.beat_started.connect(_on_victory_beat)
	victory.cue.connect(func(n): victory_cue.emit(n))
	victory.continued.connect(continue_from_card)
	victory.highlights_requested.connect(play_highlights)
	victory.start()


func _on_victory_beat(beat: int) -> void:
	var r := engine.result()
	match beat:
		BroadcastVictory.Beat.CELEBRATION:
			var winners: Array = []
			var losers: Array = []
			for i in 2:
				for c: MatchEngine.Combatant in _squads[i]:
					(winners if i == r.winner_index else losers).append(actors[c.soldier.id])
			for a: SoldierActor in winners + losers:
				a.emphasised = false
			vstage.begin_celebration(winners, losers, cam.camera.global_transform)
			_vstage_live = true
		BroadcastVictory.Beat.MVP:
			var mc: MatchEngine.Combatant = _by_id.get(r.mvp_id)
			if mc != null:
				if VictoryStage.field_mvp_available():
					var mates: Array = []
					for i in 2:
						if _squads[i].has(mc):
							for c: MatchEngine.Combatant in _squads[i]:
								if c != mc:
									mates.append(c.soldier)
					vstage.begin_mvp_field(arena3d, actors.values(), mc.soldier, mates)   # the MVP cheering mid-field
				else:
					vstage.begin_mvp(mc.soldier.tag())
				_vstage_live = true


## Dismiss the open intermission / final card (what its Continue button does).
func continue_from_card() -> void:
	hud.card.visible = false
	if engine.finished:
		if not _done:
			_done = true
			finished.emit(engine.result())
	elif stop_for != null and _user_on_floor():
		if not _done:
			_done = true
			returned.emit()  # the coach brought him back: the next game is his
	elif _wants_subs():
		_open_subs()
	else:
		_hold = intro != null   # never let play start under the intro


## True while the match waits at a game break for the user's lineup.
func _wants_subs() -> bool:
	var ui := _user_index()
	return ui >= 0 and engine.awaiting_team(ui)


func _user_index() -> int:
	if user_team == null or not MatchEngine.stamina_v2:
		return -1
	return teams.find(user_team)


## True when the engine's floors are not what the actors show (a game break changed a lineup).
func _needs_sync() -> bool:
	for i in 2:
		for c: MatchEngine.Combatant in engine.squads[i]:
			if actors.get(c.soldier.id) == null or _by_id.get(c.soldier.id) != c:
				return true
	return actors.size() != engine.squads[0].size() + engine.squads[1].size()


## The sub screen over the paused match (the HUD steps aside like it does for the intro).
func _open_subs() -> void:
	if subs != null:
		return
	_hold = true
	var ti := _user_index()
	subs = SubScreen.new()
	add_child(subs)
	subs.setup(engine, ti, UiKit.accent_of(teams[ti]))
	subs.confirmed.connect(_close_subs)
	_hud_show(false)


func _close_subs() -> void:
	if subs == null:
		return
	subs.queue_free()
	subs = null
	_hud_show(true)
	_hold = intro != null


func _hud_show(on: bool) -> void:
	hud.visible = on
	for col in _roster_cols:
		col.visible = on
	_bar.visible = on
	if not on:
		_paused_label.visible = false


func select_soldier(id: int) -> void:
	if not _by_id.has(id):
		return
	_selected = id
	for rid in _rows:
		_rows[rid].selected = rid == id
		_rows[rid].queue_redraw()
	set_view(View.FOLLOW)


func set_view(v: int) -> void:
	if v == View.FOLLOW and _selected < 0:
		_selected = _best_soldier()
		for rid in _rows:
			_rows[rid].selected = rid == _selected
			_rows[rid].queue_redraw()
	_view = v
	match v:
		View.BROADCAST:
			cam.set_mode(BroadcastCamera.Mode.BROADCAST)
		View.CINEMATIC:
			cam.set_mode(BroadcastCamera.Mode.CINEMATIC)
		View.TACTICAL:
			cam.set_mode(BroadcastCamera.Mode.TACTICAL)
		View.FOLLOW:
			cam.follow(_selected)
	for i in _view_btns.size():
		UiKit.style_button(_view_btns[i], UiKit.ACCENT.darkened(0.45) if i == v else UiKit.PANEL_HI)


func toggle_camo() -> void:
	set_camo(not camo)
	uniform_changed.emit(camo)


func set_camo(on: bool) -> void:
	camo = on
	for a in actors.values():
		(a as SoldierActor).set_camo(on)
	if _camo_btn:
		_camo_btn.text = "Uniform: Camo" if on else "Uniform: Solid"


## Soldier detail by distance to the camera that is actually rendering (the broadcast, follow or replay camera), HERO for
## the intro and the podium.
func _update_lod() -> void:
	var c := _vp.get_camera_3d()
	if c == null:
		return
	var force := 0 if (intro != null or victory != null or _vstage_live) else -1
	for a in actors.values():
		(a as SoldierActor).update_lod(c.global_position, force)


func toggle_quality() -> void:
	auto_quality = false   # a manual choice ends Auto
	low_quality = not low_quality
	_apply_quality()
	quality_changed.emit(low_quality)


## Advance the match by `delta` real seconds (the whole driving loop; `_process` just calls this).
func advance(delta: float) -> void:
	_clock += delta
	_clutch_tick(delta)
	if not paused and not _hold and intro == null and not engine.finished and _clock >= _hold_until:
		_acc += delta * speed * clutch_time_scale() / MatchEngine.TICK_SECONDS
		var guard := 0
		while _acc >= 1.0 and not _hold and not engine.finished and guard < 40:
			_acc -= 1.0
			guard += 1
			_hit_flags.clear()
			engine.step()
			var evs := engine.visual_events.duplicate()
			_consume_events()
			_push_all(false)
			_record_tick(evs)
			if _clock < _hold_until:
				break
		_acc = minf(_acc, 1.0)


# --- clutch moment ---------------------------------------------------------------------------------------

## Pure trigger rule (see tests): the kill ends a round (team wipe), is a 1vN win, or ends the match.
static func is_clutch_kill(wipe: bool, killer_alive: int, victim_team_alive: int, ends_match: bool) -> bool:
	if ends_match:
		return true
	return wipe or (victim_team_alive == 0 and killer_alive == 1)


## 0..1 envelope over a clutch moment: eases in, holds, eases out.
static func clutch_envelope(t: float) -> float:
	if t < 0.0 or t >= CLUTCH_S:
		return 0.0
	if t < CLUTCH_IN:
		return smoothstep(0.0, 1.0, t / CLUTCH_IN)
	if t > CLUTCH_S - CLUTCH_OUT:
		return smoothstep(0.0, 1.0, (CLUTCH_S - t) / CLUTCH_OUT)
	return 1.0


func clutch_time_scale() -> float:
	return lerpf(1.0, CLUTCH_SCALE, clutch_envelope(_clutch_t))


func clutch_active() -> bool:
	return _clutch_t >= 0.0


func _clutch_start(killer_pos: Vector2, punch: bool = true) -> void:
	if _rp != Replay.NONE or intro != null or victory != null or _instant_final:
		return
	_clutch_t = 0.0
	_clutch_punch = punch
	clutch_count += 1
	cam.notify_event(&"kill", killer_pos)   # lean the framing onto the killer


func _clutch_apply() -> void:
	var env := clutch_envelope(_clutch_t)
	if _clutch_punch:
		cam.punch(env)
	for a in actors.values():
		a.set_playback_speed(speed * lerpf(1.0, CLUTCH_SCALE, env))


func _clutch_end() -> void:
	if _clutch_t < 0.0:
		return
	_clutch_t = -1.0
	cam.punch(0.0)
	for a in actors.values():
		a.set_playback_speed(speed)


func _clutch_tick(delta: float) -> void:
	if _clutch_t < 0.0:
		return
	if victory != null or _rp != Replay.NONE:
		_clutch_end()
		return
	_clutch_t += delta
	if _clutch_t >= CLUTCH_S:
		_clutch_end()
	else:
		_clutch_apply()


# --- frame ------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	advance(delta)
	for i in 2:
		if _celebrate[i] > 0.0:
			_celebrate[i] -= delta
			if _celebrate[i] <= 0.0:
				_set_celebrating(i, false)
	_update_sparks(delta)
	_fx.update(delta)
	_update_hill()
	if auto_quality and not low_quality and _governor.feed(delta, not paused and intro == null and victory == null):
		low_quality = true
		_apply_quality()
		quality_auto_dropped.emit()
	if intro != null:
		istage.seek(intro.time())
		if intro.lineup_3d:
			intro.set_lineup_anchors(istage.lineup_team, istage.lineup_anchors)
	elif _vstage_live:
		vstage.update(delta)
	elif _rp_stage != null:
		pass   # the replay director owns the camera
	else:
		cam.update(delta, _cam_soldiers())
	_replay_frame(delta)
	_declutter_plates()
	_update_rings()
	_update_lod()
	hud.update(delta)
	_slide_hud_in(delta)
	_refresh_rows()


func _gui_input(event: InputEvent) -> void:
	if _rp != Replay.NONE and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		skip_replay()


func _unhandled_input(event: InputEvent) -> void:
	if _rp != Replay.NONE:
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_RIGHT]:
				skip_replay()
				accept_event()
			elif event.keycode == KEY_ESCAPE and _reel_on:
				end_highlights()
				accept_event()
			elif event.keycode == KEY_P:
				toggle_pause()
				accept_event()
		return
	if victory != null or intro != null or subs != null:
		return   # the victory screen, the intro and the sub screen have the keys
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var handled := true
	match event.keycode:
		KEY_SPACE:
			toggle_pause()
		KEY_1, KEY_2, KEY_3, KEY_4:
			set_speed(SPEEDS[event.keycode - KEY_1])
		KEY_B:
			set_view(View.BROADCAST)
		KEY_C:
			set_view(View.CINEMATIC)
		KEY_T:
			set_view(View.TACTICAL)
		KEY_F:
			set_view(View.FOLLOW)
		KEY_Q:
			toggle_quality()
		KEY_U:
			toggle_camo()
		_:
			handled = false
	if handled:
		accept_event()


# --- engine -> 3D -----------------------------------------------------------------------------

func _consume_events() -> void:
	if engine.visual_events.is_empty():
		return
	hud.push_events(engine.visual_events)
	for e in engine.visual_events:
		match e["t"]:
			"shot":
				var shooter: MatchEngine.Combatant = _by_id[e["id"]]
				_fire_until[e["id"]] = _clock + 1.0
				_hit_flags[e["id"]] = true
				if e.get("result", "") == "HEADSHOT" and actors.has(e.get("target")):
					(actors[e["target"]] as SoldierActor).notify_headshot()
				cam.notify_event(&"shot", shooter.pos)
				_shot_fx(e)
			"kill":
				var v: MatchEngine.Combatant = _by_id[e["victim"]]
				var killer: MatchEngine.Combatant = _by_id.get(e["killer"])
				if killer != null and _clutch_t < 0.0:
					var ends := false
					for e2 in engine.visual_events:
						if e2["t"] == "match_end":
							ends = true
					var ka := 0
					var va := 0
					for c: MatchEngine.Combatant in _squads[killer.team]:
						ka += 1 if c.alive else 0
					for c: MatchEngine.Combatant in _squads[v.team]:
						va += 1 if c.alive else 0
					if is_clutch_kill(bool(e.get("wipe", false)), ka, va, ends):
						_clutch_start(killer.pos, ends)
				if killer != null and actors.has(v.soldier.id):
					(actors[v.soldier.id] as SoldierActor).notify_kill(killer.pos, bool(e.get("headshot", false)))
				cam.notify_event(&"kill", v.pos)
				_burst(Vector3(v.pos.x, 1.4, v.pos.y), Color(1.0, 0.3, 0.2), 7, 3.0)
			"hill":
				cam.notify_event(&"capture", ArenaMap.HILL.get_center())
			"game_start":
				if _needs_sync():
					sync_squads()
				_celebrate = [0.0, 0.0]
				_set_celebrating(0, false)
				_set_celebrating(1, false)
				_selected = -1 if _view != View.FOLLOW else _selected
			"round_start":
				_set_celebrating(0, false)
				_set_celebrating(1, false)
				_snap_all()
			"round_end":
				var info: Dictionary = e["round"]
				_cheer(int(info["winner"]))
				_hold_until = _clock + ROUND_HOLD_S
			"game_end":
				_cheer(int(e["game"]["winner"]))
				if not engine.finished:
					_hold = true
			"match_end":
				_cheer(engine.result().winner_index)
				_hold = true
	engine.visual_events.clear()


func _cheer(team: int) -> void:
	_celebrate[team] = CELEBRATE_S
	_set_celebrating(team, true)


func _set_celebrating(team: int, on: bool) -> void:
	for c: MatchEngine.Combatant in _squads[team]:
		actors[c.soldier.id].celebrating = on and c.alive


func _shot_fx(e: Dictionary) -> void:
	var to: Vector2 = e["to"]
	var from: Vector2 = e["from"]
	_fx.casing(from, to - from, _rng)   # every shot throws a brass casing
	if e["hits"] > 0:
		_burst(Vector3(to.x, 1.45, to.y), Color(1.0, 0.75, 0.3), 3, 2.0)
	else:  # the round lands near the target: dust, and a scuff left on the floor
		var dir := (to - from).normalized()
		var side := Vector2(-dir.y, dir.x) * _rng.randf_range(0.8, 2.2) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var at := to + side + dir * _rng.randf_range(1.0, 4.0)
		_fx.dust(at, 4, _rng)
		_fx.scuff(at, _rng)
		if _fx.enabled:
			return
		_burst(Vector3(at.x, 0.15, at.y), Color(0.7, 0.68, 0.62), 2, 1.2)   # Low tier: the plain puff


## Snapshot of every soldier after an engine tick. `quiet` (after a replay): straight back into that state without its
## transitions (no spawn pop, no flinch; the dead lie as they fell, see SoldierActor.restore_snapshot).
func _push_all(snap: bool, quiet := false) -> void:
	_last_snaps = []
	for squad in _squads:
		for c: MatchEngine.Combatant in squad:
			var id: int = c.soldier.id
			var a: SoldierActor = actors[id]
			a.stamina = 1.0 - c.fatigue
			if snap:
				a.snap_to(c.pos)
			var tp := Vector2.INF
			if c.target != null and c.target.alive and c.alive:
				tp = c.target.pos
			var hit: bool = c.hp < float(_prev_hp.get(id, c.hp)) - 0.01
			_prev_hp[id] = c.hp
			var d := {
				"id": id, "team": c.team,
				"pos": c.pos, "prev_pos": c.pos if snap else c.prev_pos, "hp": c.hp, "alive": c.alive,
				"posture": c.posture, "reload_ticks": c.reload_ticks, "ammo": c.mag, "firing": _hit_flags.has(id) and c.alive,
				"aim_pos": _aim_point(c),
				"target_pos": tp, "hit_recently": hit and c.alive, "threat_pos": c.threat_pos if c.alive else Vector2.INF,
				"ground": _ground_kind(c), "ground_depth": engine.weather.depth_at(c.pos),
				"suppressed": engine.is_suppressed(c) or engine.is_surprised(c), "called": engine.is_called(c)}
			if c.alive and c.cover_spot != Vector2.INF and (c.posture == MatchEngine.POSTURE_PEEK or c.posture == MatchEngine.POSTURE_DUCK):
				var cov := _cover_prop(c.cover_spot)
				if not cov.is_empty():
					d["cover_rect"] = cov["rect"]
					d["cover_h"] = cov["h"]
			_last_snaps.append(d)
			if quiet:
				a.restore_snapshot(d, _rp_deaths.get(id, {}))
			else:
				a.push_snapshot(d)


## What a soldier keeps his rifle on: a visible target, else the last known threat while the contact is recent
## (the sim's CONTACT_MEMORY); Vector2.INF when he is not engaged. Read only.
func _aim_point(c: MatchEngine.Combatant) -> Vector2:
	if not c.alive:
		return Vector2.INF
	if c.target != null and c.target.alive and c.visible.has(c.target):
		return c.target.pos
	var tick := int(roundf(engine.clock_s() / MatchEngine.TICK_SECONDS))
	if c.threat_pos != Vector2.INF and tick - c.threat_tick <= MatchEngine.CONTACT_MEMORY:
		return c.threat_pos
	return Vector2.INF


## The nearest prop to a cover spot (the thing he hides behind): {rect, h} with its height in metres, or {}.
func _cover_prop(spot: Vector2) -> Dictionary:
	var best := {}
	var best_d := 3.0
	for p in engine.arena.props:
		var def: Dictionary = ArenaMap.KINDS.get(p["k"], {})
		if def.is_empty():
			continue
		var r: Rect2 = p["rect"]
		var d := (r.grow(0.01).get_center() - spot).length() - maxf(r.size.x, r.size.y) * 0.5
		if d < best_d:
			best_d = d
			best = {"rect": r, "h": PropSpec.height_of(p["k"])}
	if not best.is_empty() and float(best["h"]) <= 0.0:
		best["h"] = 1.5
	return best


## Ground rings: sized to stay readable as the camera pulls back (1.4 to 2.1 m across), the followed soldier's emphasised.
func _update_rings() -> void:
	var sc := clampf(float(cam.get_state()["distance"]) / 60.0, 0.75, 1.1)
	if _rp_stage != null:
		sc = 0.9
	for id in actors:
		var a: SoldierActor = actors[id]
		a.ring_scale = sc
		a.emphasised = (_view == View.FOLLOW and id == _selected) or id == _replay_focus


## &"rain" / &"snow" while the soldier stands in a patch the sim slows him in (reads Weather, never changes it).
func _ground_kind(c: MatchEngine.Combatant) -> StringName:
	if engine.weather.slow_at(c.pos) < 1.0:
		return engine.weather.kind
	return &""


func _snap_all() -> void:
	for squad in _squads:
		for c: MatchEngine.Combatant in squad:
			actors[c.soldier.id].snap_to(c.pos)
	cam.snap()


func _cam_soldiers() -> Array:
	var out: Array = []
	for squad in _squads:
		for c: MatchEngine.Combatant in squad:
			var a: SoldierActor = actors[c.soldier.id]
			out.append({"pos": Vector2(a.position.x, a.position.z), "team": c.team, "alive": c.alive, "hp": c.hp,
				"firing": _fire_until.get(c.soldier.id, 0.0) > _clock, "id": c.soldier.id})
	return out


func _update_hill() -> void:
	var s := engine.hill_state() if engine.mode() == MatchEngine.MODE_KOTH else -2
	if s == _hill_state:
		return
	_hill_state = s
	var col := Color(1.0, 0.85, 0.2)
	if s == 2:
		col = Color(1.0, 0.6, 0.15)
	elif s >= 0:
		col = UiKit.accent_of(teams[s])
	elif s == -1:
		col = Color(0.9, 0.9, 0.9)
	arena3d.set_hill_color(col)


func _best_soldier() -> int:
	var best := -1
	var best_score := -1.0
	var r := engine.result()
	for id in _by_id:
		if not actors.has(id):
			continue
		var sc := MatchResult.impact(r.box[id]) + (0.5 if _by_id[id].alive else 0.0)
		if sc > best_score:
			best_score = sc
			best = id
	return best


## Callsigns that would print on top of each other on screen: the one further from the camera is hidden (never the
## followed soldier's). Off while the intro, the replay or the victory screen own the plates.
func _declutter_plates() -> void:
	if intro != null or victory != null or _rp != Replay.NONE or _vp == null:
		return
	var c3 := _vp.get_camera_3d()
	if c3 == null:
		return
	var ids := actors.keys()
	var pos := {}
	var dist := {}
	for id in ids:
		var a: SoldierActor = actors[id]
		a.show_nameplate = true
		var wp := a.position + Vector3(0, 2.9, 0)
		pos[id] = c3.unproject_position(wp) if not c3.is_position_behind(wp) else Vector2(-9999, -9999)
		dist[id] = c3.global_position.distance_to(wp)
	var k := _vp.size.x / 1600.0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a_id: int = ids[i]
			var b_id: int = ids[j]
			var dv: Vector2 = (pos[a_id] - pos[b_id]).abs()
			if dv.x < 90.0 * k and dv.y < 26.0 * k:
				var hide: int = a_id if dist[a_id] > dist[b_id] else b_id
				if hide == _selected and _view == View.FOLLOW:
					hide = b_id if hide == a_id else a_id
				actors[hide].show_nameplate = false


# --- round replay ----------------------------------------------------------------------------------------

## The hud asks before it opens an intermission card (and the final handler before the victory screen): when replays are
## on, the card waits until the replay (if the round / game had a play worth showing) is over.
func _gate(open_cb: Callable) -> bool:
	if not replay_enabled or _instant_final:
		return false
	_gate_cb = open_cb
	_gate_pending = true
	return true


func _names() -> Dictionary:
	var d := {}
	for id in _by_id:
		d[id] = _by_id[id].soldier.tag()
	return d


## Called after each engine tick with its events: records the tick, and at the end of a game (or a sudden-death round)
## picks the best play and starts the replay.
func _record_tick(evs: Array) -> void:
	_rec.record(_last_snaps, evs)
	var scope := ""
	var cheer := -1
	for e: Dictionary in evs:
		if e["t"] == "game_end":
			scope = "game"
			cheer = int(e["game"]["winner"])
		elif e["t"] == "round_end" and scope == "":
			scope = "round"
			cheer = int(e["round"]["winner"])
	if scope == "round" and engine.mode() != MatchEngine.MODE_SUDDEN_DEATH:
		scope = ""
	if replay_enabled and not _instant_final and (scope != "" or _rec.n % HighlightBank.HARVEST_EVERY == 0):
		highlights.harvest(_rec, _names(), ArenaMap.HILL.get_center())
	if scope == "" and not _gate_pending:
		return
	var cb := _gate_cb if _gate_pending else Callable()
	_gate_pending = false
	_gate_cb = Callable()
	var plan := {}
	if replay_enabled and not _instant_final and scope != "":
		plan = _rec.best(scope, _names(), ArenaMap.HILL.get_center())
	if plan.is_empty():
		if cb.is_valid():
			cb.call()
		return
	_begin_replay(plan, cb, cheer)


func _begin_replay(plan: Dictionary, after: Callable, cheer: int, clip: Array = [], extra: Dictionary = {}) -> void:
	var ticks := clip if not clip.is_empty() else _rec.slice(int(plan["start_n"]), int(plan["end_n"]))
	if ticks.size() < 2:
		if after.is_valid():
			after.call()
		return
	last_plan = plan
	_rp_plan = plan
	_rp_ticks = ticks
	_rp_after = after
	_rp_cheer = cheer
	_rp = Replay.ENTER
	_rp_t = 0.0
	_rp_switched = false
	_hold = true
	hud.visible = false
	for col in _roster_cols:
		col.visible = false
	var kc: MatchEngine.Combatant = _by_id[int(plan["killer"])]
	var role: String = String(Scheme.ROLE_NAMES.get(kc.role, "")).to_upper()
	var soldiers := {}
	for id in _by_id:
		soldiers[id] = _by_id[id].soldier
	_rp_ui = BroadcastReplay.new()
	_rp_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rp_ui.reduced = Fx.is_reduced()
	_rp_ui.low = low_quality
	var info := {"title": plan["title"], "tag": kc.soldier.tag(), "sub": "%s  -  %s" % [role, plan["headline"]], "desc": plan["desc"],
		"team": kc.team, "soldier_id": kc.soldier.id}
	info.merge(extra, true)
	_rp_ui.setup(info, teams, _rings, soldiers)
	add_child(_rp_ui)
	move_child(_rp_ui, _bar.get_index())   # the control bar (pause) stays on top
	victory_cue.emit(&"whoosh")


func _replay_frame(delta: float) -> void:
	if _rp == Replay.NONE:
		return
	if paused:
		return
	_rp_t += delta
	match _rp:
		Replay.ENTER:
			_rp_ui.enter_p = clampf(_rp_t / REPLAY_ENTER_S, 0.0, 1.0)
			if _rp_ui.enter_p >= 0.5 and not _rp_switched:
				_replay_switch()
			if _rp_t >= REPLAY_ENTER_S:
				_rp = Replay.PLAY
				_rp_t = 0.0
		Replay.PLAY:
			_rp_ui.play_t += delta
			_rp_stage.update(delta)
			_rp_ui.progress = _rp_stage.progress()
			_rp_ui.marker = _rp_stage.key_progress()
			_rp_ui.rate = _rp_stage.rate
			_rp_ui.flash = _rp_stage.flash
			_rp_ui.remaining = maxf(_rp_stage.duration - _rp_stage.rt, 0.0)
			if _rp_stage.done:
				_rp = Replay.EXIT
				_rp_t = 0.0
				victory_cue.emit(&"whoosh")
		Replay.EXIT:
			_rp_ui.exit_p = clampf(_rp_t / REPLAY_EXIT_S, 0.0, 1.0)
			if _rp_ui.exit_p >= 0.5 and _rp_switched:
				_replay_restore()
			if _rp_t >= REPLAY_EXIT_S:
				_replay_finish()


## The wipe covers the screen: hand the soldiers and the camera to the replay.
func _replay_switch() -> void:
	_rp_switched = true
	var ticks := _rp_ticks
	_rp_deaths = {}
	for id in actors:
		_rp_deaths[id] = (actors[id] as SoldierActor).death_info()
	_rp_stage = ReplayStage.new()
	_world.add_child(_rp_stage)
	_rp_stage.tick_pushed.connect(_replay_event)
	_rp_stage.impact.connect(func(_n): victory_cue.emit(&"replay_impact"))
	_rp_stage.begin(_rp_plan, ticks, actors, Fx.is_reduced(), engine.arena)
	_replay_focus = int(_rp_plan["killer"])
	_rp_ui.marker = _rp_stage.key_progress()
	_rp_ui.remaining = _rp_stage.duration


## The same effects the live view makes for a tick's events, from the recorded ones.
func _replay_event(evs: Array, _n: int) -> void:
	for e: Dictionary in evs:
		match e["t"]:
			"shot":
				_shot_fx(e)
			"kill":
				var v: SoldierActor = actors.get(int(e["victim"]))
				if v != null:
					_burst(Vector3(v.position.x, 1.4, v.position.z), Color(1.0, 0.3, 0.2), 7, 3.0)


## Back to the live scene: soldiers to where the engine has them, the broadcast camera current again.
func _replay_restore() -> void:
	if not _rp_switched:
		return
	_rp_switched = false
	_rp_stage.end()
	_rp_stage.queue_free()
	_rp_stage = null
	_replay_focus = -1
	_hit_flags.clear()
	for a: SoldierActor in actors.values():
		a.set_playback_speed(speed)
	_push_all(true, true)
	_rp_deaths = {}
	cam.camera.current = true
	cam.snap()
	if _rp_cheer >= 0:
		_cheer(_rp_cheer)


func _replay_finish() -> void:
	_replay_restore()
	_rp = Replay.NONE
	if _rp_ui != null:
		_rp_ui.queue_free()
		_rp_ui = null
	replays_played += 1
	if _reel_on:
		reel_played += 1
		_reel_next()
		return
	hud.visible = true
	for col in _roster_cols:
		col.visible = true
	var cb := _rp_after
	_rp_after = Callable()
	if cb.is_valid():
		cb.call()   # the intermission card or the victory screen
	else:
		_hold = false   # a sudden-death round: play on
		_hold_until = _clock + 0.6


## Space, Enter, Right or a click: straight past the replay (to the card or the next round; in the reel, the next play).
func skip_replay() -> void:
	if _rp == Replay.NONE:
		return
	_replay_finish()


func _reel_clips() -> Array:
	return highlights.reel(HighlightBank.REEL, func(id: int) -> bool: return actors.has(id))


## The victory screen's WATCH HIGHLIGHTS: the match's best plays one after another through the replay (the kill cam on
## each), then back to the leaders slide. The victory stage is closed for it: everyone on the floor back where the match
## left him, the arena lit again.
func play_highlights() -> void:
	if victory == null or _rp != Replay.NONE or _reel_on:
		return
	_reel = _reel_clips()
	if _reel.is_empty():
		return
	_reel_on = true
	_reel_i = -1
	victory.pause_for_highlights()
	if vstage != null:
		vstage.end()
	_vstage_live = false
	if arena3d.sun != null:
		arena3d.sun.light_cull_mask = _sun_mask
	for squad in _squads:
		for c: MatchEngine.Combatant in squad:
			var a: SoldierActor = actors[c.soldier.id]
			a.celebrating = false
			a.visible = true
	_push_all(true, true)
	cam.camera.current = true
	cam.snap()
	_reel_next()


func _reel_next() -> void:
	_reel_i += 1
	if _reel_i >= _reel.size():
		end_highlights()
		return
	var e: Dictionary = _reel[_reel_i]
	var plan: Dictionary = (e["plan"] as Dictionary).duplicate()
	plan["title"] = "MATCH HIGHLIGHTS  %d/%d" % [_reel_i + 1, _reel.size()]
	_begin_replay(plan, Callable(), -1, e["ticks"], {"hint": "SPACE  next     ESC  end"})
	if _rp == Replay.NONE:
		_reel_next.call_deferred()   # an empty clip: on to the next


## Esc, or the last play shown: back to the victory screen's leaders slide.
func end_highlights() -> void:
	if not _reel_on:
		return
	_reel_on = false
	if _rp != Replay.NONE:
		_rp_after = Callable()
		_replay_restore()
		_rp = Replay.NONE
		if _rp_ui != null:
			_rp_ui.queue_free()
			_rp_ui = null
	_reel = []
	_reel_i = -1
	_hold = true
	hud.visible = false
	for col in _roster_cols:
		col.visible = false
	if victory != null:
		victory.resume_from_highlights()


## Sim to End: no replay, drop any that is waiting or running.
func _replay_abort() -> void:
	_gate_pending = false
	_gate_cb = Callable()
	if _rp == Replay.NONE:
		return
	_rp_after = Callable()
	_replay_restore()
	_rp = Replay.NONE
	if _rp_ui != null:
		_rp_ui.queue_free()
		_rp_ui = null
	hud.visible = true
	for col in _roster_cols:
		col.visible = true


# --- sparks ------------------------------------------------------------------------------------

func _burst(at: Vector3, col: Color, n: int, spread: float) -> void:
	for i in n:
		var s: Dictionary = _sparks[_spark_next]
		_spark_next = (_spark_next + 1) % SPARK_POOL
		var mi: MeshInstance3D = s["node"]
		mi.position = at
		mi.visible = true
		(mi.material_override as StandardMaterial3D).albedo_color = col.lightened(_rng.randf_range(0.0, 0.4))
		s["age"] = 0.0
		s["life"] = _rng.randf_range(0.18, 0.4)
		s["base"] = _rng.randf_range(0.6, 1.2)
		s["vel"] = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.3, 1.2), _rng.randf_range(-1, 1)) * spread
		mi.scale = Vector3.ONE * s["base"]


func _update_sparks(delta: float) -> void:
	for s in _sparks:
		if s["age"] >= s["life"]:
			continue
		s["age"] += delta
		var mi: MeshInstance3D = s["node"]
		if s["age"] >= s["life"]:
			mi.visible = false
			continue
		mi.position += s["vel"] * delta
		s["vel"] += Vector3(0, -6.0, 0) * delta
		mi.scale = Vector3.ONE * s["base"] * (1.0 - s["age"] / s["life"])


# --- quality ------------------------------------------------------------------------------------

func _apply_quality() -> void:
	arena3d.set_quality(Arena3D.Quality.LOW if low_quality else Arena3D.Quality.HIGH)
	_vp.msaa_3d = Viewport.MSAA_DISABLED if low_quality else Viewport.MSAA_2X
	if _fx != null:
		_fx.enabled = not low_quality
	for a in actors.values():
		a.ground_fx = not low_quality
		a.ragdoll_fx = not low_quality
	if _quality_btn:
		_quality_btn.text = ("Quality: Low (auto)" if auto_quality else "Quality: Low") if low_quality else ("Quality: High (auto)" if auto_quality else "Quality: High")


# --- UI -----------------------------------------------------------------------------------------

func _build_rosters() -> void:
	# "AWAY @ HOME": the away squad list on the left of the screen, the home one on the right.
	for i in [1, 0]:
		var col := VBoxContainer.new()
		col.name = "RosterAway" if i == 1 else "RosterHome"
		col.add_theme_constant_override("separation", 3)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.position = Vector2(12, 128)
		add_child(col)
		_roster_cols.append(col)
		var head := UiKit.label(" %s " % teams[i].abbrev, 15, UiKit.accent_of(teams[i]).lightened(0.3))
		head.add_theme_stylebox_override("normal", UiKit.flat(Color(0.03, 0.05, 0.09, 0.85), 3))
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(head)
	_fill_rosters()


## One row per soldier on the floor (again after a game break, when the lineups may have changed).
func _fill_rosters() -> void:
	_rows.clear()
	for k in _roster_cols.size():
		var i: int = 1 - k   # _roster_cols = [away, home]
		var col: VBoxContainer = _roster_cols[k]
		for ch in col.get_children():
			if ch is RosterRow:
				col.remove_child(ch)
				ch.queue_free()
		for c: MatchEngine.Combatant in _squads[i]:
			var row := RosterRow.new()
			row.setup(c, UiKit.accent_of(teams[i]))
			row.picked.connect(select_soldier)
			col.add_child(row)
			_rows[c.soldier.id] = row


func _refresh_rows() -> void:
	var r := engine.result()
	for id in _rows:
		var b: Dictionary = r.box[id]
		(_rows[id] as RosterRow).refresh(_by_id[id], b["kills"], b["deaths"], actors[id]._ground)
	# Top performers panel: clickable rows laid over its drawn ones.
	var rows: Array = hud.performers._rows
	for i in _perf_hits.size():
		var h: Control = _perf_hits[i]
		h.visible = hud.performers.visible and i < rows.size()
		if h.visible:
			h.position = hud.performers.position + Vector2(0, BroadcastPerformers.HEAD_H + 3.0 + i * (BroadcastPerformers.ROW_H + 3.0))
			h.size = Vector2(BroadcastPerformers.W, BroadcastPerformers.ROW_H)
			h.set_meta("tag", rows[i]["tag"])


func _build_controls() -> void:
	for i in BroadcastPerformers.ROWS:
		var h := Control.new()
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		h.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		h.gui_input.connect(_perf_click.bind(h))
		h.visible = false
		add_child(h)
		_perf_hits.append(h)
	_bar = UiKit.panel(Color(0.03, 0.05, 0.09, 0.82), 6)
	var sb := _bar.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	sb.set_content_margin_all(3)
	_bar.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	_bar.add_child(h)
	_pause_btn = _btn("Pause", toggle_pause, 108)
	h.add_child(_pause_btn)
	for s in SPEEDS:
		var b := _btn("%dx" % int(s), set_speed.bind(s), 46)
		_speed_btns.append(b)
		h.add_child(b)
	_sim_btn = _btn("Sim to End >>", sim_to_end, 128)
	h.add_child(_sim_btn)
	if stop_for != null:
		_return_btn = _btn("Sim to my return >>", sim_to_return, 168)
		h.add_child(_return_btn)
	h.add_child(VSeparator.new())
	for v in [["Broadcast", View.BROADCAST], ["Cuts", View.CINEMATIC], ["Tactical", View.TACTICAL], ["Follow", View.FOLLOW]]:
		var b := _btn(v[0], set_view.bind(v[1]), 88)
		_view_btns.append(b)
		h.add_child(b)
	h.add_child(VSeparator.new())
	_quality_btn = _btn("Quality: High", toggle_quality, 128)
	h.add_child(_quality_btn)
	_camo_btn = _btn("Uniform: Camo" if camo else "Uniform: Solid", toggle_camo, 128)
	h.add_child(_camo_btn)
	add_child(_bar)
	set_view(View.BROADCAST)


func _btn(text: String, cb: Callable, w: float) -> Button:
	var b := UiKit.button(text, cb, 14)
	b.custom_minimum_size = Vector2(w, 28)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _perf_click(event: InputEvent, h: Control) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var tag: String = h.get_meta("tag", "")
		for id in _by_id:
			if _by_id[id].soldier.tag() == tag:
				select_soldier(id)
				return


func _layout() -> void:
	if _bar == null:
		return
	_bar.reset_size()
	var st := BroadcastSafe.hud_rect(size)   # 3% margin all round, same rect as the HUD
	_bar.position = Vector2(st.position.x + (st.size.x - _bar.size.x) / 2.0, st.end.y - _bar.size.y)
	_paused_label.position = Vector2(st.position.x + st.size.x / 2.0 - 40.0, st.position.y + 150.0)
	if _roster_cols.size() == 2:
		_roster_cols[0].position = Vector2(st.position.x, st.position.y + 118.0)
		_roster_cols[1].position = Vector2(st.end.x - 172.0, st.position.y + 118.0)


## One clickable squad-list row: team stripe, callsign, K-D and an HP bar. Dimmed while dead.
class RosterRow extends Control:
	signal picked(id: int)
	var id := -1
	var tag := ""
	var color := Color.WHITE
	var selected := false
	var hp := 1.0
	var stamina := 1.0
	var alive := true
	var kd := ""
	var ground: StringName = &""

	func setup(c: MatchEngine.Combatant, col: Color) -> void:
		id = c.soldier.id
		tag = c.soldier.tag()
		color = col
		custom_minimum_size = Vector2(172, 34)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func refresh(c: MatchEngine.Combatant, k: int, d: int, g: StringName) -> void:
		var h := clampf(c.hp / 100.0, 0.0, 1.0) if c.alive else 0.0
		var st := clampf(1.0 - c.fatigue, 0.0, 1.0) if MatchEngine.stamina_v2 else 1.0
		var t := "%d-%d" % [k, d]
		var gk: StringName = g if c.alive else &""
		if not is_equal_approx(st, stamina) or not is_equal_approx(h, hp) or c.alive != alive or t != kd or gk != ground:
			ground = gk
			stamina = st
			hp = h
			alive = c.alive
			kd = t
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			picked.emit(id)
			accept_event()

	func _draw() -> void:
		var a := 1.0 if alive else 0.45
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.03, 0.05, 0.09, 0.78 * a + 0.1))
		draw_rect(Rect2(0, 0, 5, size.y), Color(color, a))
		if selected:
			draw_rect(r, Color(1.0, 0.75, 0.2), false, 2.0)
		draw_string(UiKit.font_heavy, Vector2(12, 17), tag, HORIZONTAL_ALIGNMENT_LEFT, 88, 15, Color(1, 1, 1, a))
		if ground != &"":  # slowed by a weather patch
			draw_string(UiKit.font_bold, Vector2(104, 16), "SLOW", HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(0.55, 0.8, 1.0) if ground == &"rain" else Color(0.9, 0.95, 1.0))
		draw_string(UiKit.font_bold, Vector2(0, 17), kd, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 8, 13, Color(0.84, 0.86, 0.9, a))
		draw_rect(Rect2(12, 24, size.x - 20, 5), Color(0, 0, 0, 0.6))
		var bar := UiKit.GOOD if hp > 0.6 else (UiKit.ACCENT if hp > 0.3 else UiKit.BAD)
		draw_rect(Rect2(12, 24, (size.x - 20) * hp, 5), bar)
		if MatchEngine.stamina_v2:
			draw_rect(Rect2(12, 30, size.x - 20, 2), Color(0, 0, 0, 0.6))
			draw_rect(Rect2(12, 30, (size.x - 20) * stamina, 2), Color("#22c55e") if stamina > 0.5 else (Color("#f59e0b") if stamina > 0.25 else UiKit.BAD))
