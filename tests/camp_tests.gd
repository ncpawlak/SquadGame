extends SceneTree
## Training camp (focus camp) tests:
##   godot --headless --path . --script res://tests/camp_tests.gd
## Exits with code 0 if all tests pass, 1 otherwise. ONLY=test_a,test_b runs a subset.

var _failures := 0
var _passes := 0
var _current := ""


func _init() -> void:
	var tests: Array = []
	for method in get_method_list():
		if String(method["name"]).begins_with("test_"):
			tests.append(String(method["name"]))
	var only := OS.get_environment("ONLY")
	if only != "":
		tests = tests.filter(func(x): return only.split(",").has(x))
	for t in tests:
		_current = t
		var before := _failures
		call(t)
		print("  %s  %s" % ["PASS" if _failures == before else "FAIL", t])
		if _failures == before:
			_passes += 1
	print("\n%d passed, %d failed" % [_passes, tests.size() - _passes])
	quit(0 if _passes == tests.size() else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    [%s] %s" % [_current, msg])


func _rng(seed_value := 5) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func _team_with(rng: RandomNumberGenerator, n_roster: int, n_green: int) -> Team:
	var t := Team.new()
	for i in n_roster:
		t.roster.append(PlayerGenerator.generate(rng, i + 1, Scheme.Role.FLEX, 55.0, 24))
	for i in n_green:
		t.green_team.append(PlayerGenerator.generate(rng, 100 + i, Scheme.Role.FLEX, 45.0, 20))
	return t


func _open_up(s: Soldier) -> void:
	s.group_caps.clear()
	for g in Camp.focus_groups():
		s.group_caps[g] = 99


func test_formula_tables() -> void:
	check(Camp.focus_groups().size() == 5 and not Camp.DRILLS.has(Stats.DURABILITY), "five focus groups, no injury group")
	var rng := _rng()
	var t := _team_with(rng, 1, 1)
	var s: Soldier = t.roster[0]
	for age_case in [[21, 1.30], [22, 1.30], [24, 1.00], [26, 1.00], [28, 0.70], [30, 0.70], [31, 0.45], [36, 0.45]]:
		s.age = age_case[0]
		check(is_equal_approx(Camp.age_mult(s), age_case[1]), "age %d multiplier %.2f" % [age_case[0], Camp.age_mult(s)])
	check(Camp.base_range(1) == [1, 2] and Camp.base_range(2) == [2, 4] and Camp.base_range(3) == [3, 5] and Camp.base_range(4) == [4, 7], "base pools per dev star")
	check(Camp.base_range(0) == Camp.base_range(1) and Camp.base_range(9) == Camp.base_range(4), "dev stars are clamped")
	check(is_equal_approx(Camp.multipliers(t, t.green_team[0])["green"], Camp.GREEN_MULT) and is_equal_approx(Camp.multipliers(t, s)["green"], 1.0), "only the Green Team gets the Green bonus")


func test_points_scale_with_dev_age_and_green() -> void:
	var rng := _rng(11)
	var t := _team_with(rng, 2, 1)
	var kid: Soldier = t.roster[0]
	var vet: Soldier = t.roster[1]
	kid.age = 21
	vet.age = 33
	kid.dev = 4
	vet.dev = 4
	check(Camp.expected_range(t, kid)[1] > Camp.expected_range(t, vet)[1], "young players earn more than veterans")
	kid.dev = 1
	var lo: Array = Camp.expected_range(t, kid)
	kid.dev = 4
	var hi: Array = Camp.expected_range(t, kid)
	check(hi[1] >= lo[1] * 3, "4 stars earn far more than 1 star (%s vs %s)" % [hi, lo])
	var g: Soldier = t.green_team[0]
	check(Camp.multipliers(t, g)["green"] > Camp.multipliers(t, kid)["green"], "Green Team players get the bonus multiplier")
	var range: Array = Camp.expected_range(t, kid)
	for i in 200:
		var r := Camp.roll_points(t, kid, rng)
		check(r >= range[0] and r <= range[1], "roll %d within %s" % [r, range])


func test_gap_to_potential() -> void:
	var rng := _rng(3)
	var t := _team_with(rng, 1, 0)
	var s: Soldier = t.roster[0]
	var last := 99.0
	# Raise the stats until potential - ovr falls through every band; the multiplier must never rise.
	for i in 40:
		var m := Camp.gap_mult(s)
		check(m <= last + 0.0001, "gap multiplier never rises as the gap closes")
		last = m
		for st in Stats.ALL:
			s.stats[st] = mini(99, s.stats[st] + 3)
	check(is_equal_approx(Camp.gap_mult(s), Camp.GAP_MULT[-1][1]), "a maxed player gets the smallest multiplier")


func test_group_choice_and_ceiling() -> void:
	var rng := _rng(21)
	var t := _team_with(rng, 3, 0)
	var s: Soldier = t.roster[0]
	_open_up(s)
	var c := Camp.make(2026)
	check(Camp.ceiling(s, Stats.ACCURACY) == 99 and not Camp.is_maxed(s, Stats.ACCURACY), "an uncapped group is open to 99")
	var r := s.group_rating(Stats.HANDLING)
	s.group_caps[Stats.HANDLING] = r
	check(Camp.ceiling(s, Stats.HANDLING) == r and Camp.is_maxed(s, Stats.HANDLING), "a group at its cap is maxed")
	check(c.check_focus(t, s, Stats.HANDLING).contains("maxed") and c.set_focus(t, s, Stats.HANDLING) != "", "a maxed group can't be picked")
	var stranger := PlayerGenerator.generate(rng, 500, Scheme.Role.FLEX, 50.0, 24)
	check(c.set_focus(t, stranger, Stats.ACCURACY) != "", "only the org can train")
	check(c.set_focus(t, s, &"nonsense") != "", "unknown groups are refused")
	check(c.set_focus(t, s, Stats.ACCURACY) == "" and c.group_for(t, s) == Stats.ACCURACY, "a pick sticks")
	c.clear_focus(s)
	check(c.group_for(t, s) == Camp.auto_group(t, s) and Camp.auto_group(t, s) != Stats.HANDLING, "Auto-Set never picks a maxed group")
	for g in Camp.focus_groups():
		s.group_caps[g] = s.group_rating(g)
	check(Camp.is_maxed_all(s) and Camp.auto_group(t, s) == &"", "a fully maxed player has no group")


func test_auto_set_weighs_ovr_drive_and_room() -> void:
	var rng := _rng(31)
	var t := _team_with(rng, 2, 0)
	var s: Soldier = t.roster[0]
	_open_up(s)
	for st in Stats.ALL:
		s.stats[st] = 40
	for g in Camp.focus_groups():
		s.group_caps[g] = 99
	var slot := t.slot_of(s)
	var role := t.scheme.role_for_slot(slot) if slot != &"" else Scheme.best_role(s.stats)
	var top: StringName = &""
	var top_v := -INF
	for g in Camp.focus_groups():
		var v := Progression.group_value(role, g) / float(Stats.group_stats(g).size())
		if v > top_v:
			top_v = v
			top = g
	# Plenty of room everywhere: the group with the highest per-stat OVR weight wins.
	check(Camp.auto_group(t, s) == top, "the biggest OVR driver wins when every group is open")
	# Squeeze the top group's room to almost nothing: it loses to a group with room.
	s.group_caps[top] = s.group_rating(top) + 1
	check(Camp.auto_group(t, s) != top, "a group nearly at its ceiling is outweighed by one with room")
	# Maxed groups stay excluded however much they drive OVR.
	s.group_caps[top] = s.group_rating(top)
	check(Camp.is_maxed(s, top) and Camp.auto_group(t, s) != top, "a maxed group is never picked")


func test_run_all_trains_everyone_once() -> void:
	var rng := _rng(8)
	var t := _team_with(rng, 10, 6)
	for s in t.org():
		_open_up(s)
	var c := Camp.make(2026)
	var planned: Soldier = t.roster[0]
	c.set_focus(t, planned, Stats.MENTALITY)
	check(c.unplanned(t) == 15, "15 of 16 still unplanned")
	var before := {}
	for s in t.org():
		before[s.id] = s.stats.duplicate()
	var res := c.run_all(t, rng)
	check(res.size() == 16 and c.is_confirmed(t), "all 16 train and the plan is confirmed")
	check(res[planned.id]["group"] == Stats.MENTALITY and not res[planned.id]["auto"], "the pick is used")
	var autos := 0
	for s in t.org():
		var r: Dictionary = res[s.id]
		autos += 1 if r["auto"] else 0
		var gained := 0
		for st in Stats.ALL:
			var d: int = s.stats[st] - before[s.id][st]
			check(d >= 0 and d <= Camp.MAX_STAT_GAIN, "gain %d within the per-stat limit" % d)
			if not Stats.group_stats(r["group"]).has(st):
				check(d == 0, "only the focus group changes")
			gained += d
		check(gained == r["points"] and r["points"] <= r["rolled"], "points add up (%d)" % gained)
		check(r["dev_up"] == false and s.dev == r["dev_from"], "camp never moves dev stars")
	check(autos == 15, "15 players on Auto-Set")
	var snap := {}
	for s in t.org():
		snap[s.id] = s.stats.duplicate()
	c.run_all(t, rng)
	var same := true
	for s in t.org():
		same = same and snap[s.id] == s.stats
	check(same, "a second confirm changes nothing")
	check(c.set_focus(t, planned, Stats.ACCURACY) != "", "no changes after confirming")


func test_injured_players_get_fewer_points() -> void:
	var rng := _rng(14)
	var t := _team_with(rng, 2, 0)
	var well: Soldier = t.roster[0]
	var hurt: Soldier = t.roster[1]
	well.dev = 4
	hurt.dev = 4
	hurt.age = well.age
	hurt.stats = well.stats.duplicate()
	hurt.injury_weeks = 4
	var a: Array = Camp.expected_range(t, well)
	var b: Array = Camp.expected_range(t, hurt)
	check(b[1] < a[1], "an injured player earns fewer points (%s vs %s)" % [b, a])
	check(Camp.multipliers(t, hurt)["rehab"] == Camp.REHAB_MULT, "rehab multiplier applies")
	var c := Camp.make(2026)
	_open_up(hurt)
	check(c.run_all(t, rng).has(hurt.id), "injured players still train")


func test_determinism() -> void:
	var out: Array = []
	for run in 2:
		var rng := _rng(99)
		var t := _team_with(rng, 10, 6)
		for s in t.org():
			_open_up(s)
		var c := Camp.make(2026)
		c.run_all(t, rng)
		var sig: Array = []
		for s in t.org():
			sig.append(var_to_str(s.stats))
		out.append(hash(sig))
	check(out[0] == out[1], "same seed, same camp")


func test_ai_run_skips_the_career_player() -> void:
	var rng := _rng(31)
	var t := _team_with(rng, 5, 2)
	for s in t.org():
		_open_up(s)
	t.roster[2].player_controlled = true
	var c := Camp.make(2026)
	c.ai_run(t, rng)
	check(c.is_confirmed(t) and c.team_results(t).size() == 6 and not c.team_results(t).has(t.roster[2].id), "the career player is left to his own camp plan")


func test_camp_never_lowers_ovr_and_logs() -> void:
	var rng := _rng(17)
	var t := _team_with(rng, 1, 0)
	var s: Soldier = t.roster[0]
	_open_up(s)
	s.dev = 4
	s.age = 21
	var c := Camp.make(2026)
	var res: Dictionary = c.run_all(t, rng)[s.id]
	if res["points"] > 0:
		var e: Dictionary = s.history[-1]
		check(String(e["reason"]).begins_with("Training camp"), "camp is logged in the progress history")
	check(res["ovr_after"] >= res["ovr_before"], "camp never lowers OVR")
