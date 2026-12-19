extends SceneTree
## Career mode camp scrimmage (CareerScrimmage): the staff's pick, who is left out, and no double XP:
##   godot --headless --path . --script res://tests/career_scrimmage_tests.gd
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


## A career in preseason camp with a floor-level (37 OVR) player on the Green Team of the first club.
func _career(seed_value := 3031) -> Season:
	var s := Season.new_franchise(seed_value, 0, 2026, true)
	var heads: Array = FaceSpec.db()["heads"].keys()
	heads.sort()
	for t in s.league.teams:
		t.user_controlled = false
	s.player_mode = true
	s.player = PlayerCareer.create_soldier(s.league.next_soldier_id, "Ada", "Stone", "Zzyzx", heads[0], 1, &"sniper")
	s.league.next_soldier_id += 1
	s.player.player_controlled = true
	var team: Team = s.league.teams[0]
	team.green_team.append(s.player)
	s.player_team = team
	return s


func _boost(p: Soldier, to: int) -> void:
	for k in p.stats:
		p.stats[k] = to


func _xp(t: Team) -> Dictionary:
	var out := {}
	for so in t.org():
		out[so.id] = [so.xp, so.skill_points]
	return out


func test_a_weak_player_is_left_out_and_a_strong_one_picked() -> void:
	var s := _career()
	check(CareerScrimmage.pending(s), "the scrimmage should be open: %s" % CareerScrimmage.block(s))
	var sel := CareerScrimmage.selection(s)
	check(sel["picked"].size() == Scrimmage.SIDE * 2 and sel["blue"].size() == Scrimmage.SIDE and sel["red"].size() == Scrimmage.SIDE, "ten picked, two fives")
	check(sel["of"] > Scrimmage.SIDE * 2, "the org should have more than ten healthy players (%d)" % sel["of"])
	check(not sel["in"] and int(sel["rank"]) > Scrimmage.SIDE * 2, "a %d OVR player should be left out (rank %d)" % [s.player.best_ovr(), sel["rank"]])
	check(String(sel["why"]).begins_with("Left out"), "why: %s" % sel["why"])
	_boost(s.player, 95)
	var strong := CareerScrimmage.selection(s)
	check(strong["in"] and int(strong["rank"]) == 1, "a 95 OVR player should top the list (rank %d)" % strong["rank"])
	check((strong["blue"] + strong["red"]).has(s.player), "he should be on a five")


func test_the_selection_is_reproducible() -> void:
	var a := CareerScrimmage.selection(_career())
	var b := CareerScrimmage.selection(_career())
	var ids := func(sel): return sel["rows"].map(func(r): return r["soldier"].id)
	check(ids.call(a) == ids.call(b), "same seed, different ranking")
	var ma := CareerScrimmage.make_match(_career())
	var mb := CareerScrimmage.make_match(_career())
	check(ma.match_seed == mb.match_seed, "the match seed should be derived, not from the season RNG")


func test_simming_awards_xp_once_and_only_to_the_ten() -> void:
	var s := _career()
	var team := s.player_team
	var sel := CareerScrimmage.selection(s)
	var before := _xp(team)
	var report := CareerScrimmage.sim(s)
	check(not report.is_empty() and not s.camp.scrimmage.is_empty(), "sim should record the scrimmage")
	var after := _xp(team)
	check(after[s.player.id] == before[s.player.id], "left out, he must get no scrimmage XP")
	for so in team.org():
		if not sel["picked"].has(so):
			check(after[so.id] == before[so.id], "%s sat out but gained XP" % so.short_name())
	check(CareerScrimmage.sim(s).is_empty() and not CareerScrimmage.pending(s), "it can only be played once")
	# Camp closing must not add the AI stand-in on top for his club.
	var rng := RandomNumberGenerator.new()
	CareerScrimmage.ai_camp(s, team, rng)
	check(_xp(team) == after, "the stand-in ran on top of the real scrimmage")


func test_closing_camp_sims_an_unplayed_scrimmage() -> void:
	var s := _career()
	var team := s.player_team
	s.close_preseason_camp()
	check(not s.preseason_camp, "camp should be closed")
	check(s.camp.scrimmage.has("result"), "his club's scrimmage should have been simmed when camp closed")
	check(team.org().has(s.player), "he stays on the club")


func test_no_scrimmage_without_a_club() -> void:
	var s := _career()
	s.player_team = null
	check(CareerScrimmage.club(s) == null and not CareerScrimmage.pending(s) and CareerScrimmage.selection(s).is_empty(), "no club, no scrimmage")
	var franchise := Season.new_franchise(3031, 0, 2026, true)
	check(CareerScrimmage.club(franchise) == null, "franchise mode is untouched")
