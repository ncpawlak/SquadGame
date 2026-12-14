class_name ViewerReplay
extends RefCounted
## The 3D match viewer's round replay and highlight reel flow: the wipe in, the ReplayStage playback on the match's own
## soldiers, the wipe out and the hand back to the live scene. The state lives on the viewer (MatchViewer3D: _rp,
## _rp_stage, _rp_ui, _reel...) so the viewer, tests and tools read it as before; this only runs it.

var v   # the MatchViewer3D (untyped: a typed back-reference makes a script cycle that crashes Godot at exit)


func _init(viewer: Control) -> void:
	v = viewer


func begin(plan: Dictionary, after: Callable, cheer: int, clip: Array = [], extra: Dictionary = {}) -> void:
	var ticks: Array = clip if not clip.is_empty() else v._rec.slice(int(plan["start_n"]), int(plan["end_n"]))
	if ticks.size() < 2:
		if after.is_valid():
			after.call()
		return
	v.last_plan = plan
	v._rp_plan = plan
	v._rp_ticks = ticks
	v._rp_after = after
	v._rp_cheer = cheer
	v._rp = v.Replay.ENTER
	v._rp_t = 0.0
	v._rp_switched = false
	v._hold = true
	v.hud.visible = false
	for col in v._roster_cols:
		col.visible = false
	var kc: MatchEngine.Combatant = v._by_id[int(plan["killer"])]
	var role: String = String(Scheme.ROLE_NAMES.get(kc.role, "")).to_upper()
	var soldiers := {}
	for id in v._by_id:
		soldiers[id] = v._by_id[id].soldier
	v._rp_ui = BroadcastReplay.new()
	v._rp_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	v._rp_ui.reduced = Fx.is_reduced()
	v._rp_ui.low = v.low_quality
	var info := {"title": plan["title"], "tag": kc.soldier.tag(), "sub": "%s  -  %s" % [role, plan["headline"]], "desc": plan["desc"],
		"team": kc.team, "soldier_id": kc.soldier.id}
	info.merge(extra, true)
	v._rp_ui.setup(info, v.teams, v._rings, soldiers)
	v.add_child(v._rp_ui)
	v.move_child(v._rp_ui, v._bar.get_index())   # the control bar (pause) stays on top
	v.victory_cue.emit(&"whoosh")


func frame(delta: float) -> void:
	if v._rp == v.Replay.NONE:
		return
	if v.paused:
		return
	v._rp_t += delta
	match v._rp:
		v.Replay.ENTER:
			v._rp_ui.enter_p = clampf(v._rp_t / v.REPLAY_ENTER_S, 0.0, 1.0)
			if v._rp_ui.enter_p >= 0.5 and not v._rp_switched:
				_switch()
			if v._rp_t >= v.REPLAY_ENTER_S:
				v._rp = v.Replay.PLAY
				v._rp_t = 0.0
		v.Replay.PLAY:
			var st: ReplayStage = v._rp_stage
			v._rp_ui.play_t += delta
			st.update(delta)
			v._rp_ui.progress = st.progress()
			v._rp_ui.marker = st.key_progress()
			v._rp_ui.rate = st.rate
			v._rp_ui.flash = st.flash
			v._rp_ui.remaining = maxf(st.duration - st.rt, 0.0)
			if st.done:
				v._rp = v.Replay.EXIT
				v._rp_t = 0.0
				v.victory_cue.emit(&"whoosh")
		v.Replay.EXIT:
			v._rp_ui.exit_p = clampf(v._rp_t / v.REPLAY_EXIT_S, 0.0, 1.0)
			if v._rp_ui.exit_p >= 0.5 and v._rp_switched:
				restore()
			if v._rp_t >= v.REPLAY_EXIT_S:
				finish()


## The wipe covers the screen: hand the soldiers and the camera to the replay.
func _switch() -> void:
	v._rp_switched = true
	v._rp_deaths = {}
	for id in v.actors:
		v._rp_deaths[id] = (v.actors[id] as SoldierActor).death_info()
	v._rp_stage = ReplayStage.new()
	v._world.add_child(v._rp_stage)
	v._rp_stage.tick_pushed.connect(_event)
	v._rp_stage.impact.connect(func(_n): v.victory_cue.emit(&"replay_impact"))
	v._rp_stage.begin(v._rp_plan, v._rp_ticks, v.actors, Fx.is_reduced(), v.engine.arena)
	v._replay_focus = int(v._rp_plan["killer"])
	v._rp_ui.marker = v._rp_stage.key_progress()
	v._rp_ui.remaining = v._rp_stage.duration


## The same effects the live view makes for a tick's events, from the recorded ones.
func _event(evs: Array, _n: int) -> void:
	for e: Dictionary in evs:
		match e["t"]:
			"shot":
				v._shot_fx(e)
			"kill":
				var a: SoldierActor = v.actors.get(int(e["victim"]))
				if a != null:
					v._burst(Vector3(a.position.x, 1.4, a.position.z), Color(1.0, 0.3, 0.2), 7, 3.0)


## Back to the live scene: soldiers to where the engine has them, the broadcast camera current again.
func restore() -> void:
	if not v._rp_switched:
		return
	v._rp_switched = false
	v._rp_stage.end()
	v._rp_stage.queue_free()
	v._rp_stage = null
	v._replay_focus = -1
	v._hit_flags.clear()
	for a: SoldierActor in v.actors.values():
		a.set_playback_speed(v.speed)
	v._push_all(true, true)
	v._rp_deaths = {}
	v.cam.camera.current = true
	v.cam.snap()
	if v._rp_cheer >= 0:
		v._cheer(v._rp_cheer)


func finish() -> void:
	restore()
	v._rp = v.Replay.NONE
	_free_ui()
	v.replays_played += 1
	if v._reel_on:
		v.reel_played += 1
		_reel_next()
		return
	_show_hud(true)
	var cb: Callable = v._rp_after
	v._rp_after = Callable()
	if cb.is_valid():
		cb.call()   # the intermission card or the victory screen
	else:
		v._hold = false   # a sudden-death round: play on
		v._hold_until = v._clock + 0.6


func reel_clips() -> Array:
	return v.highlights.reel(HighlightBank.REEL, func(id: int) -> bool: return v.actors.has(id))


## The victory screen's WATCH HIGHLIGHTS: the match's best plays one after another through the replay (the kill cam on
## each), then back to the leaders slide. The victory stage is closed for it: everyone on the floor back where the match
## left him, the arena lit again.
func play_highlights() -> void:
	if v.victory == null or v._rp != v.Replay.NONE or v._reel_on:
		return
	v._reel = reel_clips()
	if v._reel.is_empty():
		return
	v._reel_on = true
	v._reel_i = -1
	v.victory.pause_for_highlights()
	if v.vstage != null:
		v.vstage.end()
	v._vstage_live = false
	if v.arena3d.sun != null:
		v.arena3d.sun.light_cull_mask = v._sun_mask
	for squad in v._squads:
		for c: MatchEngine.Combatant in squad:
			var a: SoldierActor = v.actors[c.soldier.id]
			a.celebrating = false
			a.visible = true
	v._push_all(true, true)
	v.cam.camera.current = true
	v.cam.snap()
	_reel_next()


func _reel_next() -> void:
	v._reel_i += 1
	if v._reel_i >= v._reel.size():
		end_highlights()
		return
	var e: Dictionary = v._reel[v._reel_i]
	var plan: Dictionary = (e["plan"] as Dictionary).duplicate()
	plan["title"] = "MATCH HIGHLIGHTS  %d/%d" % [v._reel_i + 1, v._reel.size()]
	begin(plan, Callable(), -1, e["ticks"], {"hint": "SPACE  next     ESC  end"})
	if v._rp == v.Replay.NONE:
		_reel_next.call_deferred()   # an empty clip: on to the next


## Esc, or the last play shown: back to the victory screen's leaders slide.
func end_highlights() -> void:
	if not v._reel_on:
		return
	v._reel_on = false
	if v._rp != v.Replay.NONE:
		v._rp_after = Callable()
		restore()
		v._rp = v.Replay.NONE
		_free_ui()
	v._reel = []
	v._reel_i = -1
	v._hold = true
	_show_hud(false)
	if v.victory != null:
		v.victory.resume_from_highlights()


## Sim to End: no replay, drop any that is waiting or running.
func abort() -> void:
	v._gate_pending = false
	v._gate_cb = Callable()
	if v._rp == v.Replay.NONE:
		return
	v._rp_after = Callable()
	restore()
	v._rp = v.Replay.NONE
	_free_ui()
	_show_hud(true)


func _free_ui() -> void:
	if v._rp_ui != null:
		v._rp_ui.queue_free()
		v._rp_ui = null


func _show_hud(on: bool) -> void:
	v.hud.visible = on
	for col in v._roster_cols:
		col.visible = on
