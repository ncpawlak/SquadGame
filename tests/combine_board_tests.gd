extends SceneTree
## Combine 2.0 scout card + jumbotron tests (built from the scoring core's rep/row contract, stub data):
##   godot --headless --path . --script res://tests/combine_board_tests.gd
## Exits with code 0 if all tests pass, 1 otherwise.

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	var tests: Array = []
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			tests.append(String(method["name"]))
	for t in tests:
		_current = t
		var before := _failures
		call(t)
		if _failures == before:
			_passes += 1
			print("  PASS  ", t)
		else:
			print("  FAIL  ", t)
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _card(reps: Array) -> ScoutCard:
	var c := ScoutCard.new()
	c.show_reps(reps, false)
	return c


func test_stubs_match_contract() -> void:
	for s in CombineBoard.STATION_ORDER:
		for r in CombineBoard.stub_station_reps(s, 1, 5):
			check(CombineBoard.is_rep(r), "stub rep for %s is missing %s" % [s, CombineBoard.missing_keys(r, CombineBoard.REP_KEYS)])
			check(r["station"] is StringName and r["task"] is StringName and r["stat"] is StringName, "ids are StringNames")
			check(r["band_before"] is Vector2i and r["band_after"] is Vector2i, "bands are Vector2i")
	var rows := CombineBoard.stub_leaderboard()
	check(rows.size() == 32, "32 prospects")
	var players := 0
	for r in rows:
		check(CombineBoard.is_row(r), "row missing %s" % [CombineBoard.missing_keys(r, CombineBoard.ROW_KEYS)])
		players += 1 if r["is_player"] else 0
	check(players == 1, "exactly one player row")
	check(float(rows[0]["overall"]) >= float(rows[1]["overall"]), "board is sorted best first")


func test_card_builds_rows_from_reps() -> void:
	var reps := CombineBoard.stub_station_reps(&"weapons_lab", 2)
	var c := _card(reps)
	check(c.rows.size() == 3, "one row per task, got %d" % c.rows.size())
	check(c.title_label.text == "WEAPONS LAB - REP 1", "title: %s" % c.title_label.text)
	check((c.rows[0]["score"] as Label).text == "78%", "first task score: %s" % (c.rows[0]["score"] as Label).text)
	check((c.rows[0]["raw"] as Label).text.contains("4 / 5 perfect"), "raw summary shown")
	check(c.best_label.visible, "NEW BEST shows when score >= best")
	check(c.quote_label.text.contains("Breathe"), "scout line shown")
	c.free()


func test_card_again_button_counts_tries() -> void:
	var c := _card(CombineBoard.stub_station_reps(&"weapons_lab", 2))
	check(c.again_button != null, "again button while tries are left")
	check(c.again_button.text == "Rep again (2 left)", "again label: %s" % c.again_button.text)
	check(c.primary_button() == c.again_button, "again is the primary")
	check(c.concourse_button != null and c.practice_button != null, "secondary buttons exist")
	var fired := []
	c.again_pressed.connect(func(): fired.append(&"again"))
	c.again_button.pressed.emit()
	check(fired == [&"again"], "again_pressed emitted")
	c.free()


func test_card_zero_tries_left() -> void:
	var c := _card(CombineBoard.stub_station_reps(&"range", 0))
	check(c.again_button == null, "no again button with 0 tries left")
	check(c.primary_button() == c.concourse_button, "Back to concourse is the primary")
	check(c.rep_number == Combine.TRIES, "last rep number, got %d" % c.rep_number)
	check(c.title_label.text.ends_with("REP %d" % Combine.TRIES), "title: %s" % c.title_label.text)
	var fired := []
	c.concourse_pressed.connect(func(): fired.append(true))
	c.concourse_button.pressed.emit()
	check(fired.size() == 1, "concourse_pressed emitted")
	c.free()


func test_card_negative_tries_clamps() -> void:
	var rep := CombineBoard.stub_rep(&"hill", Stats.RELOAD, 50.0, -3)
	var c := _card([rep])
	check(c.tries_left == 0 and c.again_button == null, "negative tries treated as 0")
	c.free()


func test_card_empty_and_invalid_reps() -> void:
	var c := _card([])
	check(c.title_label.text == "NO REP RECORDED", "empty title: %s" % c.title_label.text)
	check(c.primary_button() == c.concourse_button, "can always leave")
	c.show_reps([{"station": &"weapons_lab"}, 42], false)
	check(c.reps.is_empty(), "contract-breaking reps dropped")
	var good := CombineBoard.stub_rep(&"weapons_lab", Stats.RELOAD, 70.0, 1)
	c.show_reps([{"score": 3}, good], false)
	check(c.reps.size() == 1 and c.rows.size() == 1, "valid rep kept next to a bad one")
	c.free()


func test_card_animation_end_state() -> void:
	var c := ScoutCard.new()
	c.show_reps(CombineBoard.stub_station_reps(&"weapons_lab", 2), true)
	c.anim_t = 0.0
	check((c.rows[0]["score"] as Label).text == "0%", "score counts up from 0")
	check(c.stock_label.text == "Rd 3", "stock starts at draft_round_before: %s" % c.stock_label.text)
	c.finish_animation()
	var bar: CombineBandBar = c.rows[0]["bar"]
	check(is_equal_approx(bar.t, 1.0), "band finished sliding")
	check(bar.current().is_equal_approx(Vector2(62, 70)), "band at band_after: %s" % bar.current())
	check(c.stock_label.text == "Rd 2", "stock at draft_round_after: %s" % c.stock_label.text)
	check(c.stock_delta.text == "▲1", "stock delta: %s" % c.stock_delta.text)
	check((c.rows[0]["score"] as Label).text == "78%", "score counted to the end")
	c.free()


func test_text_helpers() -> void:
	check(CombineBoard.band_text(Vector2i(55, 63), Vector2i(62, 70)) == "projected range 62-70 (↑ from 55-63)", "band up")
	check(CombineBoard.band_text(Vector2i(57, 65), Vector2i(57, 65)) == "projected range 57-65", "band unchanged")
	check(CombineBoard.band_text(Vector2i(60, 68), Vector2i(55, 63)).contains("↓"), "band down")
	check(CombineBoard.round_text(2) == "Rd 2", "round text")
	check(CombineBoard.round_text(0) == "Undrafted" and CombineBoard.round_text(CombineBoard.UNDRAFTED) == "Undrafted", "undrafted")
	check(CombineBoard.round_delta(CombineBoard.UNDRAFTED, 3) == 1, "undrafted -> last round is up one")
	check(CombineBoard.range_text(Vector2i(1, 2)) == "Rd 1-2", "range")
	check(CombineBoard.range_text(Vector2i(3, 3)) == "Rd 3", "one-round range")
	check(CombineBoard.range_text(Vector2i(3, 4)) == "Rd 3-Undrafted", "range into undrafted")
	check(CombineBoard.range_text(Vector2i(4, 4)) == "Undrafted", "undrafted range")
	check(CombineBoard.round_delta(1, 2) == -1, "Rd1 -> Rd2 is down one")
	check(CombineBoard.delta_text(-2) == "▼2", "down arrow")
	check(CombineBoard.raw_text({"hits": 12, "time_s": 23.5}) == "hits 12 - time s 23.5", "raw pairs")


func test_columns_for() -> void:
	var cols := CombineBoard.columns_for([{"per_station": {&"ruck": 50.0}}, {"per_station": {"zipline": 3.0}}])
	check(cols.size() == 7, "five defaults + unknowns in first-seen order: %s" % [cols])
	check(cols[5] == &"ruck" and cols[6] == &"zipline", "unknowns after the walking order: %s" % [cols])


func test_jumbotron_player_beyond_max_rows() -> void:
	var rows := CombineBoard.stub_leaderboard(32, 7, "J. Carter", 3)
	for r in rows:
		if r["is_player"]:
			r["per_station"] = {&"range": 20.0, &"weapons_lab": 20.0, &"gauntlet": 20.0}
	rows = CombineBoard.rank_rows(rows)
	var j := Jumbotron.new()
	j.max_rows = 6
	j.set_rows(rows, false)
	check(j.player_index == rows.size() - 1, "player is last, got %d" % j.player_index)
	check(j.shown.size() == 7 and j.shown[5] == -1 and j.shown[6] == j.player_index, "top 5, ..., player: %s" % [j.shown])
	check(j.player_row != null and j.proj_label.text == "Undrafted", "player row built with his range: %s" % j.proj_label.text)
	check(j.subtitle_label.text == "32 prospects - 3 of 5 stations complete", "subtitle: %s" % j.subtitle_label.text)
	j.free()


func test_jumbotron_top_rows_and_trailing_ellipsis() -> void:
	var j := Jumbotron.new()
	j.set_rows(CombineBoard.stub_leaderboard(), false)
	check(j.shown.size() <= j.max_rows + 2, "row cap respected: %s" % [j.shown])
	check(j.shown.has(j.player_index), "player always shown")
	check(j.shown[j.shown.size() - 1] == -1, "more prospects below: trailing ...")
	j.set_rows(CombineBoard.stub_leaderboard(3), false)
	check(Array(j.shown) == [0, 1, 2], "short board shows everyone: %s" % [j.shown])
	var seven := CombineBoard.stub_leaderboard(7)
	for r in seven:
		r["is_player"] = false
	seven[5]["is_player"] = true
	j.max_rows = 5
	j.set_rows(seven, false)
	check(not Array(j.shown).slice(0, 6).has(-1), "a ... hiding one row shows the row: %s" % [j.shown])
	j.max_rows = 8
	j.set_rows([], false)
	check(j.player_row == null and j.subtitle_label.text.begins_with("0 prospects"), "empty board")
	j.set_rows([{"name": "x"}], false)
	check(j.rows.is_empty(), "bad rows dropped")
	j.free()


func test_jumbotron_round_change() -> void:
	var rows := CombineBoard.stub_leaderboard()
	var j := Jumbotron.new()
	j.set_rows(rows, false, 3)
	var rd: int = j.round_to
	j.anim_t = 0.0
	check(j.proj_label.text == "Rd 3", "PROJ starts at from_round: %s" % j.proj_label.text)
	j.finish_animation()
	check(j.proj_label.text == Jumbotron.proj_text(rows[j.player_index]), "PROJ ends at the row's range: %s" % j.proj_label.text)
	check(j.proj_delta.text == CombineBoard.delta_text(CombineBoard.round_delta(3, rd)), "delta arrow")
	j.set_rows(rows, false)
	check(j.round_from == rd, "next board animates from the last one")
	j.free()


func test_jumbotron_screen_texture() -> void:
	var s := JumbotronScreen.new()
	root.add_child(s)
	check(s.texture() is ViewportTexture, "texture() is a ViewportTexture")
	check(s.size_2d_override == JumbotronScreen.LOGICAL and s.size.x > JumbotronScreen.LOGICAL.x, "rendered hi-res")
	check(s.board.max_rows == 5 and not s.board.show_footnote, "compact board for the 3D screen")
	var mesh := MeshInstance3D.new()
	root.add_child(mesh)
	var s2 := JumbotronScreen.attach(mesh)
	var mat := mesh.material_override as StandardMaterial3D
	check(mat != null and mat.albedo_texture is ViewportTexture, "attach wires the board onto the mesh")
	check(s2.get_parent() == mesh, "screen parented to the mesh by default")
	var boxed := MeshInstance3D.new()
	boxed.mesh = BoxMesh.new()
	root.add_child(boxed)
	JumbotronScreen.attach(boxed)
	var face := boxed.get_node_or_null("JumbotronFace") as MeshInstance3D
	check(face != null and face.mesh is QuadMesh and boxed.material_override == null, "box gets a front-face quad")
	check(face != null and (face.material_override as StandardMaterial3D).albedo_texture is ViewportTexture, "quad shows the board")
	boxed.free()
	s.free()
	mesh.free()


func test_core_rep_extras() -> void:
	var rep := CombineBoard.stub_rep(&"range", &"range_25", 90.0, 1)
	rep["label"] = "25 m string"
	rep["detail"] = "6 / 6 hits - 3.1 s"
	rep["raw"] = {"shots": [0.4, 0.5], "hits": [true, true]}
	rep["new_best"] = false
	rep["rep"] = 1
	var c := _card([rep])
	check(c.subtitle_label.text == "25 m string", "label preferred: %s" % c.subtitle_label.text)
	check((c.rows[0]["raw"] as Label).text == "6 / 6 hits - 3.1 s", "detail shown, not the raw arrays")
	check(not c.best_label.visible, "core new_best=false wins over score >= best")
	check(c.title_label.text == "MARKSMANSHIP RANGE - REP 1", "rep number from the core: %s" % c.title_label.text)
	rep["practice"] = true
	c.show_reps([rep], false)
	check(c.practice and c.title_label.text == "MARKSMANSHIP RANGE - PRACTICE", "practice title: %s" % c.title_label.text)
	check(c.subtitle_label.text.ends_with("(unscored)"), "practice subtitle: %s" % c.subtitle_label.text)
	rep["practice"] = false
	rep["draft_round_before"] = 3
	rep["draft_round_after"] = 2
	rep["draft_range_after"] = Vector2i(1, 2)
	c.show_reps([rep], false)
	check(c.stock_label.text == "Rd 1-2", "stock ends on the draft range: %s" % c.stock_label.text)
	c.free()


func test_core_row_extras() -> void:
	check(CombineBoard.arch_text({"arch_short": "MARK"}) == "MARK", "arch_short used")
	check(CombineBoard.arch_text({}) == "", "no archetype, no tag")
	check(CombineBoard.arch_text({"archetype": &"objective_hunter"}) == "OBJ", "short code from id")
	check(CombineBoard.arch_text({"archetype": &"runner", "arch_short": "RUNR"}) == "RUNR", "core arch_short wins")
	for x in Archetypes.all():
		check(CombineBoard.arch_text({"archetype": StringName(x["id"])}).length() == 3, "3-letter code for %s" % x["id"])
	var rows := CombineBoard.stub_leaderboard(10)
	rows.reverse()
	var j := Jumbotron.new()
	j.set_rows(rows, false)
	check(int(j.rows[0]["rank"]) == 1 and int(j.rows[9]["rank"]) == 10, "sorted by the core's rank")
	check(j.show_arch, "ARCH column on when rows carry archetypes")
	j.set_rows([{"name": "A", "is_player": true, "overall": 60.0, "percentile": 50.0, "per_station": {},
		"draft_round": 2, "draft_range": Vector2i(2, 3)}], false)
	check(not j.show_arch, "ARCH column off without archetypes")
	check(j.proj_label.text == "Rd 2-3", "PROJ shows draft_range: %s" % j.proj_label.text)
	j.free()