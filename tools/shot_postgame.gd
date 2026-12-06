extends SceneTree
## Screenshots of the career post-game page: godot --path . --script res://tools/shot_postgame.gd -- out=shots/postgame score=0.9 tag=played
## score is the combine score (a low one keeps him on the bench, which makes the DNP page). Also shots the coach card.
var out := "shots/postgame"
var win := Vector2i(1600, 900)
var score := 0.9
var tag := "played"


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := String(a).split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"out": out = kv[1]
			"score": score = float(kv[1])
			"tag": tag = kv[1]
			"size":
				var wh := kv[1].split("x")
				win = Vector2i(int(wh[0]), int(wh[1]))
	_main.call_deferred()


func _main() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(win)
	var app = load("res://scenes/franchise.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var season := Season.new_franchise(8080)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.player_archetype = &"sniper"
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[0], 1, &"sniper")
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(&"sniper")
	for g in Combine.DRILL_ORDER:
		var sc := {}
		for t in Combine.drill_tasks(g):
			sc[t["stat"]] = score
		season.player_combine.record_try(g, sc)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	PlayerDraft.begin(season)
	PlayerDraft.run(season)
	if season.player_draft_state == PlayerDraft.STATE_OFFERS:
		PlayerDraft.sign_undrafted(season, PlayerDraft.undrafted_offers(season)[0])
	app.season = season
	app.show_player_landing()
	await process_frame
	for b in app.screen.find_children("*", "Button", true, false):
		if b.text == "Begin your rookie season":
			b.pressed.emit()
	for i in 5:
		await process_frame
	var hub = app.screen
	# Sim until his log has the kind of entry this run wants.
	var want_played := tag == "played"
	var entry := {}
	var mine: ScheduledMatch = null
	for w in 14:
		var ut := season.user_team()
		var fixture: ScheduledMatch = null
		for m in season.matches_for_week(season.week):
			if m.involves(ut):
				fixture = m
		season.sim_week()
		if fixture != null:
			var e := PostGame.entry_for(season, fixture)
			if not e.is_empty() and bool(e["played"]) == want_played:
				entry = e
				mine = fixture
				break
	if entry.is_empty():
		printerr("no %s entry found" % tag)
		quit(1)
		return
	hub.page_stack.clear()
	hub.refresh()
	hub.open("Post-Game", func(): return hub.post_game_ui.page(entry, mine, hub._leave_post_game), true)
	for i in 20:
		await process_frame
	await _save("1_%s" % tag)
	# The full-length page scrolled to the bottom.
	var sc2: ScrollContainer = hub._scroll
	if sc2:
		sc2.scroll_vertical = 100000
		for i in 5:
			await process_frame
		await _save("2_%s_bottom" % tag)
	if tag == "played":
		hub.page_stack.clear()
		hub.refresh()
		hub.open("Coach", func():
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 12)
			v.custom_minimum_size.x = 700
			for kind in [CoachVoice.PULLED, CoachVoice.BACK, CoachVoice.STAYS]:
				v.add_child(CoachCard.make(CoachVoice.sub_message({"kind": kind, "seed": 3, "fatigue": 80.0}), "COACH  ·  %s" % String(kind).to_upper()))
			return v)
		for i in 15:
			await process_frame
		await _save("3_coach_cards")
	quit(0)


func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])
	print("saved ", n)
