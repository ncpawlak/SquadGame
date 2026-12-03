extends SceneTree
## Phase 0 spike for the offseason scrimmage (docs/training-camp-rebuild/PLAN.md): checks that
##  1. MatchEngine.fatigue_free really stops fatigue and leaves ordinary matches alone,
##  2. a scrimmage between two ephemeral teams writes nothing to the soldiers, the user's team or the league,
##  3. the same seed gives the same scrimmage, and
##  4. MatchViewer3D can show it (kits, ring colours, no season context).
## Run: godot --path . --script tools/spike_scrimmage.gd   (prints PASS/FAIL lines, exits non-zero on failure)

## Soldier variables the engine is expected to touch in any match: `usage` (progression nudge, fed by every match action, like a
## normal match) and the morale-mod cache. Everything else must stay identical.
const IGNORED := ["usage", "_mods_key", "_mods"]
var fails := 0
var out_dir := "user://spike_scrimmage"


func _init() -> void:
	_main.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _snapshot(soldiers: Array) -> Dictionary:
	var snap := {}
	for so: Soldier in soldiers:
		var props := {}
		for p in so.get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and not IGNORED.has(p["name"]):
				var v = so.get(p["name"])
				if v is Object:
					continue
				props[p["name"]] = var_to_str(v)
		snap[so.id] = props
	return snap


func _played(season: Season) -> int:
	var n := 0
	for wk in season.schedule:
		var list: Array = wk if wk is Array else [wk]
		for m in list:
			if m is ScheduledMatch and m.is_played():
				n += 1
	return n


func _has_label(n: Node, text: String) -> bool:
	if n is Label and (n as Label).text == text:
		return true
	for c in n.get_children():
		if _has_label(c, text):
			return true
	return false


func _max_fatigue(e: MatchEngine) -> float:
	var m := 0.0
	for v in e.fatigue_state().values():
		m = maxf(m, float(v))
	return m


func _run_engine(m: ScheduledMatch, free: bool) -> MatchEngine:
	var e := MatchEngine.new()
	e.fatigue_free = free
	e.start(m.home, m.away, m.match_seed, m.field(), m.weather(), 0.0)
	while e.step():
		pass
	return e


func _main() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(out_dir)
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	for i in 5: await process_frame
	app.start_franchise(4242, 2)
	while not (app.screen is Control and app.screen.has_method("advance")):
		await process_frame
	var hub = app.screen
	for i in 20: await process_frame
	var season: Season = hub.season
	var user: Team = season.user_team()

	# ---- pool and split
	_check(Scrimmage.block_reason(user) == "", "healthy org can field a scrimmage (%d healthy)" % Scrimmage.healthy_pool(user).size())
	var split := Scrimmage.balanced_split(user)
	_check(split[0].size() == 5 and split[1].size() == 5, "balanced split is 5 v 5")
	var ids := {}
	for s in split[0] + split[1]:
		ids[s.id] = true
	_check(ids.size() == 10, "no soldier is on both sides")

	var org: Array = user.org()
	var before := _snapshot(org)
	var roster_ids_before: Array = user.roster.map(func(s): return s.id)
	var green_ids_before: Array = user.green_team.map(func(s): return s.id)
	var lineup_before := {}
	for k in user.lineup:
		lineup_before[k] = user.lineup[k].id
	var played_before := _played(season)

	# ---- fatigue flag
	var m := Scrimmage.make_match(user, split[0], split[1], 777)
	_check(m.home.lineup.size() == 5 and m.away.lineup.size() == 5, "both ephemeral teams have a full lineup")
	var normal := _run_engine(m, false)
	var normal_fatigue := _max_fatigue(normal)
	var free := _run_engine(m, true)
	var free_fatigue := _max_fatigue(free)
	print("     max fatigue: normal %.3f, fatigue_free %.3f" % [normal_fatigue, free_fatigue])
	_check(normal_fatigue > 0.0, "an ordinary match still tires soldiers")
	_check(free_fatigue == 0.0, "fatigue_free: nobody tires")

	# ---- scrimmage through ScheduledMatch.play, twice (determinism)
	var r1 := m.play()
	var m2 := Scrimmage.make_match(user, split[0], split[1], 777)
	var r2 := m2.play()
	_check(r1 != null and r1.winner() != null or r1.score[0] == r1.score[1], "scrimmage produced a result (%s)" % m.score_text())
	_check(m.score_text() == m2.score_text(), "same seed, same score (%s vs %s)" % [m.score_text(), m2.score_text()])
	var k1 := 0
	var k2 := 0
	for id in r1.box:
		k1 += int(r1.box[id]["kills"])
	for id in r2.box:
		k2 += int(r2.box[id]["kills"])
	_check(k1 == k2 and k1 > 0, "same seed, same kill total (%d)" % k1)
	_check(m.field() != null, "field resolves from the user's club")
	_check(m.shown_weather().kind == Weather.clear().kind, "scrimmage weather is clear")

	# ---- no side effects
	var after := _snapshot(org)
	var same := true
	for id in before:
		if before[id] != after[id]:
			same = false
			var names: PackedStringArray = []
			for k in before[id]:
				if before[id][k] != after[id].get(k):
					names.append(k)
			print("     changed soldier id %d: %s" % [id, ", ".join(names)])
	_check(same, "no org soldier changed (all script variables identical)")
	_check(user.roster.map(func(s): return s.id) == roster_ids_before and user.green_team.map(func(s): return s.id) == green_ids_before, "user roster and Green Team untouched")
	var lineup_same := true
	for k in lineup_before:
		if user.lineup[k].id != lineup_before[k]:
			lineup_same = false
	_check(lineup_same and user.lineup.size() == lineup_before.size(), "user lineup untouched")
	var played_after := _played(season)
	_check(played_after == played_before, "no league fixture was played or recorded")
	_check(not m.needs_xp, "scrimmage does not owe XP through the normal path")

	# ---- viewer
	var kits := TeamKit.outfits(m.home, m.away)
	_check(kits[0]["main"] != kits[1]["main"], "kit colours differ (%s vs %s)" % [kits[0]["main"], kits[1]["main"]])
	var live := Scrimmage.make_match(user, split[0], split[1], 778)
	var v3 := MatchViewer3D.new()
	v3.intro_enabled = false
	v3.replay_enabled = false
	v3.season = null
	v3.user_team = null
	v3.setup(live)
	v3.set_anchors_preset(Control.PRESET_FULL_RECT)
	var finished := {"done": false}
	v3.finished.connect(func(r: MatchResult):
		finished["done"] = true
		live.set_live_result(r))
	hub._root.visible = false
	hub.add_child(v3)
	for i in 20: await process_frame
	_check(v3.intro == null and not v3.intro_enabled and not v3.replay_enabled, "scrimmage: no broadcast intro, no replays")
	_check(_has_label(v3, "OFFSEASON SCRIMMAGE"), "scrimmage: title card shown instead of the intro")
	await create_timer(3.5).timeout   # real time: the title tween is 2.6 s
	_check(not _has_label(v3, "OFFSEASON SCRIMMAGE"), "scrimmage: title card gone, match is being played")
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join("viewer.png"))
	print("     viewer screenshot: ", ProjectSettings.globalize_path(out_dir.path_join("viewer.png")))
	_check(is_instance_valid(v3) and v3.engine != null and v3.engine.fatigue_free, "viewer runs the fatigue-free engine")
	_check(_max_fatigue(v3.engine) == 0.0, "viewer match: no fatigue after 240 frames")
	v3.sim_to_end()
	for i in 10: await process_frame
	_check(v3.victory == null, "scrimmage: no victory celebration")
	_check(_has_label(v3.hud.card, "SCRIMMAGE FINAL"), "scrimmage: final card reads SCRIMMAGE FINAL")
	v3.queue_free()
	hub._root.visible = true

	print("")
	print("SPIKE %s (%d failure%s)" % ["OK" if fails == 0 else "FAILED", fails, "" if fails == 1 else "s"])
	quit(1 if fails > 0 else 0)
