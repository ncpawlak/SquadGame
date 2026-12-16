extends SceneTree
## Player mode phase 3 tests (draft entry, report, draft night, undrafted path, save):
##   godot --headless --path . --script res://tests/player_draft_tests.gd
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


## A player-mode season with the combine locked in at `score` on every task.
func _season(seed_value: int, score: float, archetype := &"sniper") -> Season:
	var season := Season.new_franchise(seed_value)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	season.player_mode = true
	season.player_archetype = archetype
	season.player = PlayerCareer.create_soldier(season.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[0], 1, archetype)
	season.league.next_soldier_id += 1
	season.player_combine = Combine.make(archetype)
	for g in Combine.DRILL_ORDER:
		var scores := {}
		for t in Combine.drill_tasks(g):
			scores[t["stat"]] = score
		season.player_combine.record_try(g, scores)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	season.player_combine.finalize(season.player, rng)
	season.player_combine_done = true
	return season


func test_begin_puts_the_player_in_the_class() -> void:
	var s := _season(2024, 0.8)
	PlayerDraft.begin(s)
	var d := s.player_draft
	check(d != null and s.player_prospect != null, "no draft or prospect")
	check(d.prospects.size() == Draft.CLASS_SIZE + 1, "class is %d, expected %d" % [d.prospects.size(), Draft.CLASS_SIZE + 1])
	check(d.prospects.has(s.player_prospect) and s.player_prospect.soldier == s.player, "player is not in the class")
	check(d.year == s.year - 1, "class year should be last year's")
	check(d.order.size() == Draft.ROUNDS * s.league.teams.size(), "wrong number of picks")
	check(s.player_draft_state == PlayerDraft.STATE_READY, "state should be ready")
	check(s.player_prospect.projected_rank >= 1 and s.player_prospect.projected_rank <= d.prospects.size(), "rank out of range")
	var first := d.prospects.size()
	PlayerDraft.begin(s)
	check(d == s.player_draft and d.prospects.size() == first, "begin must be idempotent")
	check(not s.draft.is_started() and s.draft.year == s.year, "the normal class must be untouched")
	# Worst team picks first.
	check(d.order[0].team_ovr() <= d.order[1].team_ovr(), "the weakest team should pick first")


func test_report_is_consistent() -> void:
	var s := _season(2025, 0.8)
	PlayerDraft.begin(s)
	var r := PlayerDraft.report(s)
	check(int(r["lo"]) <= int(r["rank"]) and int(r["rank"]) <= int(r["hi"]), "rank %s outside range %s-%s" % [r["rank"], r["lo"], r["hi"]])
	check(r["windows"].size() == Stats.UPGRADABLE_GROUPS.size(), "a window per rating group")
	for g in r["windows"]:
		var w: Vector2i = r["windows"][g]
		check(w.x >= 0 and w.y < Draft.TIER_COUNT and w.x <= w.y, "bad tier window %s for %s" % [w, g])
		check(Draft.window_text(g, w) != "", "no text for %s" % g)
	check(String(r["round_text"]) != "", "no projection text")
	check(r["area_grade"] != "", "no area grade")
	# A stronger combine should project at least as high.
	var weak := _season(2025, 0.1)
	PlayerDraft.begin(weak)
	check(PlayerDraft.report(weak)["rank"] >= r["rank"], "a weaker combine projected higher")


func test_a_strong_player_is_drafted_and_lands() -> void:
	var s := _season(2026, 1.0)
	PlayerDraft.begin(s)
	var res := PlayerDraft.run(s)
	check(res["pick"] > 0 and res["team"] != null, "a perfect combine should be drafted (pick %s)" % res["pick"])
	if res["team"] == null:
		return
	var team: Team = res["team"]
	check(s.player_draft_state == PlayerDraft.STATE_DONE and s.player_team == team, "not landed on his club")
	check(team.green_team.has(s.player), "he should start on the Green Team")
	check(s.player_pick == res["pick"] and s.player.draft_pick == res["pick"], "pick not recorded")
	check(s.player.draft_year == s.year - 1, "draft year should be last year's")
	check(s.player.contract != null and s.player.contract.green, "needs a Green Team deal")
	check(s.player.contract.signed_year == s.year, "the deal should run from this season, not last year (%d)" % s.player.contract.signed_year)
	check(s.player.callsign == "Zzyzx", "callsign changed")
	check(s.user_team() == team, "the user's team should be his club")
	var users := 0
	for t in s.league.teams:
		if t.user_controlled:
			users += 1
		check(t.green_team.size() <= Team.GREEN_SIZE, "%s green team is over the limit" % t.abbrev)
	check(users == 0, "no club is user-controlled in player mode, got %d" % users)
	check(s.player.player_controlled and not s.player.stat_caps.is_empty(), "the player should be flagged and have archetype caps")
	check(s.past_drafts.has(s.player_draft), "draft not filed away")
	check(s.player_draft.is_complete(), "draft not complete")
	# No other soldier may share his callsign.
	var same := 0
	for so in s.league.all_soldiers():
		if so != s.player and so.callsign.to_lower() == "zzyzx":
			same += 1
	check(same == 0, "%d other soldiers share his callsign" % same)
	check(PlayerDraft.story(s) != "", "no story")


## An undrafted player on the market (seed 2027, floor-level combine).
func _free_agent(seed_value := 2027) -> Season:
	var s := _season(seed_value, 0.0)
	PlayerDraft.begin(s)
	PlayerDraft.run(s)
	return s


func test_a_weak_player_goes_undrafted_into_free_agency() -> void:
	var s := _season(2027, 0.0)
	PlayerDraft.begin(s)
	var res := PlayerDraft.run(s)
	check(res["pick"] == 0 and res["team"] == null, "a floor-level combine should go undrafted")
	check(PlayerFreeAgency.is_free_agent(s), "should be a free agent, state %s" % s.player_draft_state)
	check(s.player_team == null and s.user_team() == null, "no club yet")
	for t in s.league.teams:
		check(not t.org().has(s.player), "he is in the %s org" % t.abbrev)
		check(not t.user_controlled, "%s is user-controlled" % t.abbrev)
	check(not s.league.free_agents.has(s.player), "he must stay out of the league pool (AI clubs never sign him)")
	check(s.past_drafts.has(s.player_draft) and s.player.player_controlled, "the class did not settle")
	check((s.player_fa["workouts"] as Array).size() == PlayerFreeAgency.WORKOUTS, "no workouts offered")
	check(PlayerDraft.story(s).contains("free agent"), "story still talks about offers")


func test_free_agency_is_reproducible() -> void:
	var a := _free_agent()
	var b := _free_agent()
	for i in 6:
		var wa: String = a.player_fa["workouts"][0]
		PlayerFreeAgency.work_out(a, wa)
		PlayerFreeAgency.work_out(b, b.player_fa["workouts"][0])
		PlayerFreeAgency.advance(a)
		PlayerFreeAgency.advance(b)
	check(JSON.stringify(a.player_fa) == JSON.stringify(b.player_fa), "same seed, different free agency")
	check(int(a.player_fa["weeks"]) == 6 and int(a.player_fa["tryouts"]) == 6, "weeks/tryouts not counted")


func test_free_agency_training_can_raise_ovr() -> void:
	var s := _free_agent()
	var p := s.player
	p.plan = {WeeklyPlan.PRACTICE: WeeklyPlan.WEEK_MAX}
	var ovr0 := p.best_ovr()
	var spent := 0
	for i in 10:
		PlayerFreeAgency.advance(s)
		for g in Stats.UPGRADABLE_GROUPS:
			while PlayerFreeAgency.upgrade(s, g) == "":
				spent += 1
	check(spent > 0, "ten weeks of practice earned no affordable upgrade")
	check(p.best_ovr() > ovr0, "spending skill points did not raise OVR (%d -> %d)" % [ovr0, p.best_ovr()])


func test_an_offer_can_be_declined_or_signed() -> void:
	var s := _free_agent()
	var fa := s.player_fa
	var abbrevs: Array = s.league.teams.map(func(t: Team): return t.abbrev)
	fa["interest"][abbrevs[0]] = PlayerFreeAgency.OFFER_AT
	fa["interest"][abbrevs[1]] = PlayerFreeAgency.OFFER_AT
	PlayerFreeAgency._make_offers(s)
	check((fa["offers"] as Array).size() == 2, "two clubs at the bar should offer, got %d" % (fa["offers"] as Array).size())
	check(PlayerFreeAgency.accept(s, abbrevs[2]) != "", "signed with a club that made no offer")
	check(PlayerFreeAgency.decline(s, abbrevs[0]) == "", "decline failed")
	check((fa["declined"] as Array).has(abbrevs[0]) and PlayerFreeAgency.is_free_agent(s), "decline should keep him on the market")
	check(PlayerFreeAgency.accept(s, abbrevs[0]) != "", "a declined offer must be gone")
	var team := s.league.team_by_abbrev(abbrevs[1])
	var err := PlayerFreeAgency.accept(s, abbrevs[1])
	check(err == "", "signing failed: %s" % err)
	check(s.player_draft_state == PlayerDraft.STATE_DONE and s.user_team() == team, "not landed")
	check(team.green_team.has(s.player) and s.player.contract != null and s.player.contract.green, "not on a Green Team deal")
	check(team.green_team.size() <= Team.GREEN_SIZE, "green team over the limit")
	check(s.player_pick == 0, "pick should stay 0")
	check(PlayerFreeAgency.accept(s, abbrevs[1]) != "", "a second signing must be refused")


func test_offers_expire() -> void:
	var s := _free_agent()
	var a: String = s.league.teams[0].abbrev
	s.player_fa["interest"][a] = PlayerFreeAgency.OFFER_AT
	PlayerFreeAgency._make_offers(s)
	for i in PlayerFreeAgency.OFFER_WEEKS:
		PlayerFreeAgency.advance(s)
	check(PlayerFreeAgency._offer_from(s.player_fa, a).is_empty(), "the offer should have expired")
	check(float(s.player_fa["interest"][a]) < PlayerFreeAgency.OFFER_AT, "an expired club should cool off")


func test_unsigned_by_year_two_ends_the_career() -> void:
	var s := _free_agent()
	var start := s.year
	var xp_before := s.player.xp
	var age_before := s.player.age
	var guard := 0
	while PlayerFreeAgency.is_free_agent(s) and guard < 80:
		guard += 1
		s.player_fa["offers"] = []   # he turns everything down
		for k in s.player_fa["interest"]:
			s.player_fa["interest"][k] = 0.0
		PlayerFreeAgency.advance(s)
	check(PlayerFreeAgency.is_over(s), "should be career over after %d steps, state %s" % [guard, s.player_draft_state])
	check(s.year == start + 1 and s.phase != Season.PHASE_OFFSEASON, "the deadline is year 2's season")
	check(s.player.retired_year == s.year and s.player.contract == null, "not retired")
	check(s.retirements.any(func(r): return r["soldier"] == s.player and r["reason"] == Retirement.REASON_UNSIGNED), "no retirement record")
	check(s.player.age > age_before, "he should have aged a year")
	check(s.player.xp != xp_before or s.player.best_ovr() >= int(s.player_fa["peak"]) - 5, "he never trained")
	check(PlayerFreeAgency.advance(s).is_empty() and PlayerFreeAgency.is_over(s), "advance after the end is a no-op")


func test_a_long_free_agency_can_end_either_way() -> void:
	# The model on its own (workouts every week, no declines): a floor player may or may not sign, but a good one should.
	var good := _season(2030, 0.45)
	PlayerDraft.begin(good)
	PlayerDraft.run(good)
	if not PlayerFreeAgency.is_free_agent(good):
		return
	var guard := 0
	while PlayerFreeAgency.is_free_agent(good) and (good.player_fa["offers"] as Array).is_empty() and guard < 40:
		guard += 1
		for w in good.player_fa["workouts"].duplicate():
			PlayerFreeAgency.work_out(good, w)
		if (good.player_fa["offers"] as Array).is_empty():
			PlayerFreeAgency.advance(good)
	check(not (good.player_fa["offers"] as Array).is_empty(), "a near-draftable free agent never got an offer in %d weeks" % guard)


func test_free_agency_survives_save() -> void:
	var s := _free_agent()
	PlayerFreeAgency.work_out(s, s.player_fa["workouts"][0])
	PlayerFreeAgency.advance(s)
	var text := SaveSystem.to_text(s)
	var loaded := SaveSystem.from_text(text)
	check(loaded != null, "from_text returned null")
	if loaded == null:
		return
	check(PlayerFreeAgency.is_free_agent(loaded) and loaded.player_team == null, "free agency lost")
	check(JSON.stringify(loaded.player_fa) == JSON.stringify(s.player_fa), "free agency state changed")
	PlayerFreeAgency.advance(s)
	PlayerFreeAgency.advance(loaded)
	check(JSON.stringify(loaded.player_fa) == JSON.stringify(s.player_fa), "a loaded save plays out differently")


func test_a_legacy_offers_save_moves_into_free_agency() -> void:
	var s := _season(2027, 0.0)
	PlayerDraft.begin(s)
	s.player_draft.sim_to_end()
	s.player_draft_state = PlayerDraft.STATE_OFFERS
	check(PlayerFreeAgency.normalize(s), "normalize should act on an offers save")
	check(PlayerFreeAgency.is_free_agent(s) and s.past_drafts.has(s.player_draft), "not moved into free agency")
	check(not PlayerFreeAgency.normalize(s), "normalize must be idempotent")
	check(PlayerFreeAgency.sign_best(s) == "" and s.user_team() != null, "sign_best should land him")


func test_the_draft_is_reproducible() -> void:
	var a := _season(31, 0.7)
	var b := _season(31, 0.7)
	PlayerDraft.begin(a)
	PlayerDraft.begin(b)
	var ra := PlayerDraft.run(a)
	var rb := PlayerDraft.run(b)
	check(ra["pick"] == rb["pick"], "same seed, different pick: %s vs %s" % [ra["pick"], rb["pick"]])
	check(a.player_prospect.projected_rank == b.player_prospect.projected_rank, "same seed, different projection")


func test_draft_state_survives_save() -> void:
	var s := _season(2028, 0.9)
	PlayerDraft.begin(s)
	PlayerDraft.run(s)
	var text := SaveSystem.to_text(s)
	var loaded := SaveSystem.from_text(text)
	check(loaded != null, "from_text returned null")
	if loaded == null:
		return
	check(SaveSystem.to_text(loaded) == text, "re-serialization not stable")
	check(loaded.player_draft_state == s.player_draft_state and loaded.player_pick == s.player_pick, "draft state lost")
	if s.player_team != null:
		check(loaded.player_team != null and loaded.league.teams.has(loaded.player_team), "player team is not the league's team object")
		check(loaded.player_team.green_team.has(loaded.player), "player not on the loaded team")
	check(loaded.player_prospect != null and loaded.player_prospect.soldier == loaded.player, "prospect lost its soldier")


func test_draft_night_beats_skip_to_the_players_pick() -> void:
	check(DraftNightStage.beats(60, 13) == [1, 2, 3, 0, 11, 12, 13], "mid first round: top 3, skip, lead-in, his pick")
	check(DraftNightStage.beats(60, 4) == [1, 2, 3, 4], "an early pick plays straight through")
	check(DraftNightStage.beats(60, 0) == [1, 2, 3, 0, 59, 60], "undrafted: top 3, skip, the last picks")


func test_draft_night_pace_holds_and_slows_toward_his_pick() -> void:
	var base := DraftNightStage.clock_secs(1, 13)
	check(DraftNightStage.clock_secs(10, 13) == base and DraftNightStage.clock_secs(40, 0) == base, "every other pick gets the same clock, late picks too")
	check(DraftNightStage.clock_secs(12, 13) > base and DraftNightStage.clock_secs(11, 13) > base, "the picks just before his run longer")
	check(DraftNightStage.clock_secs(13, 13) > DraftNightStage.clock_secs(12, 13), "his own pick runs longest")
