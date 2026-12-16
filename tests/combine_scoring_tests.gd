extends SceneTree
## Combine 2.0 scoring core tests (CombineScoring scorers, CombineField NPC prospects, CombineDay reps, bands,
## draft projection and leaderboard):
##   godot --headless --path . --script res://tests/combine_scoring_tests.gd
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


func _score(task: StringName, raw: Dictionary) -> float:
	return float(CombineScoring.score_task(task, raw)["score"])


func _room(hits: int, secs: float, spot := 0.6, no_shoot := 0, targets := 4, shots := -1) -> Dictionary:
	var sp: Array = []
	for i in hits:
		sp.append(spot)
	return {"targets": targets, "hits": hits, "shots": hits if shots < 0 else shots, "secs": secs, "spot": sp, "no_shoot_hits": no_shoot}


## A full set of raws for a station, from a 0..1 quality (1 = perfect, 0 = nothing).
func _raws(station: StringName, q: float) -> Dictionary:
	match station:
		CombineScoring.RANGE:
			var hits: Array = []
			for i in roundi(10.0 * q):
				hits.append({"reaction": lerpf(1.5, 0.0, q), "closeness": q})
			return {&"range_10": {"hits": hits}, &"range_25": {"hits": hits}, &"range_50": {"hits": hits}}
		CombineScoring.WEAPONS_LAB:
			var presses: Array = []
			for i in 5:
				presses.append(0.62 if q > 0.5 else -1.0)
			var g: Array = []
			for i in 3:
				g.append([Vector2.ZERO, Vector2(0.4 * (1.0 - q) + 0.002, 0.0)])
			return {&"reload": {"presses": presses, "hits": roundi(15 * q)}, &"grouping": {"groups": g},
				&"sway": {"plates": [{"on_target": 3.0 * q, "held": 3.0, "shot_dist": 0.0 if q > 0.5 else -1.0}]}}
		CombineScoring.GAUNTLET:
			return {&"dash": {"secs": lerpf(8.0, 4.8, q)}, &"cones": {"secs": lerpf(24.0, 11.0, q)},
				&"sled": {"finished": q > 0.2, "secs": lerpf(30.0, 1.0, q), "dist": 20.0 * q},
				&"ruck": {"dist": 676.0 * maxf(q, 0.01), "secs": 676.0 / lerpf(3.0, 7.0, q)}}
		CombineScoring.SHOOT_HOUSE:
			var rooms: Array = []
			for i in 5:
				rooms.append(_room(roundi(4.0 * q), lerpf(16.0, 6.0, q)))
			var order := [1, 2, 3]
			var buddy: Array = []
			for i in 5:
				buddy.append({"called": order, "engaged": order if q > 0.5 else [3, 2, 1]})
			return {&"rooms": {"rooms": rooms}, &"buddy": {"rounds": buddy},
				&"strobe": {"baseline": rooms.slice(0, 2), "pressure": [rooms[3]]}}
		CombineScoring.HILL:
			var k := roundi(5.0 * q)
			return {&"breach": {"secs": lerpf(120.0, 30.0, q), "shots": 20, "hits": roundi(20 * q), "health": q, "kills": k, "captured": k == 5},
				&"anchor": {"held": 60.0 * q, "kills": k, "attackers": 5, "downed": q < 1.0},
				&"retake": {"exposure": 12.0 * (1.0 - q), "arrive_secs": lerpf(40.0, 5.0, q), "clock": 30.0, "cover_share": q, "retaken": q > 0.5}}
	return {}


func _day(seed_value := 7, arch := &"marksman", age := 21) -> CombineDay:
	return CombineDay.make(Combine.make(arch, age), seed_value, "You", 12)


# ---- table ----------------------------------------------------------------------------------------------------------

func test_stations_cover_every_combine_stat() -> void:
	check(CombineScoring.STATION_ORDER.size() == 5, "five stations")
	for g in Combine.DRILL_ORDER:
		var s := CombineScoring.station_of_group(g)
		check(s != &"", "group %s has no station" % g)
		var want: Array = Combine.drill_tasks(g).map(func(t: Dictionary) -> StringName: return t["stat"])
		var got: Array = CombineScoring.station_tasks(s).map(func(t: Dictionary) -> StringName: return t["stat"])
		want.sort()
		got.sort()
		check(want == got, "station %s stats %s != combine %s" % [s, got, want])


func test_unknown_task_scores_zero() -> void:
	var r := CombineScoring.score_task(&"nope", {})
	check(r["score"] == 0.0 and r["stat"] == &"", "unknown task: %s" % r)


func test_empty_raw_scores_zero_everywhere() -> void:
	for s in CombineScoring.STATION_ORDER:
		for t in CombineScoring.station_tasks(s):
			var r := CombineScoring.score_task(t["task"], {})
			check(r["score"] <= 1.0, "%s scored %s on an empty raw" % [t["task"], r["score"]])
			check(r["stat"] == t["stat"], "%s mapped to %s" % [t["task"], r["stat"]])
			check(r["detail"] is String and r["detail"] != "", "%s has no detail" % t["task"])


func test_perfect_and_bad_reps_order_every_task() -> void:
	for s in CombineScoring.STATION_ORDER:
		var good := _raws(s, 1.0)
		var mid := _raws(s, 0.6)
		var bad := _raws(s, 0.0)
		for task in good:
			var g := _score(task, good[task])
			var m := _score(task, mid[task])
			var b := _score(task, bad[task])
			check(g >= 90.0, "%s perfect rep only %s" % [task, g])
			check(g >= m and m >= b, "%s not ordered: %s %s %s" % [task, g, m, b])
			check(b <= 25.0, "%s worst rep scored %s" % [task, b])
			check(g <= 100.0 and b >= 0.0, "%s out of range" % task)


# ---- per-task edge cases --------------------------------------------------------------------------------------------

func test_range_matches_popup_math_and_counts_misses() -> void:
	var hits: Array = [{"reaction": 0.5, "closeness": 0.9}, {"reaction": 1.0, "closeness": 0.3}]
	var want := FpsDrill.mean_value([FpsDrill.pop_value(0.5, 2.0, 0.9), FpsDrill.pop_value(1.0, 2.0, 0.3)], 10)
	var r := CombineScoring.score_task(&"range_10", {"hits": hits})
	check(is_equal_approx(r["score"], CombineScoring.to_100(want)), "range %s != %s" % [r["score"], want])
	check(r["detail"] == "2 / 10 hits - 1 bullseye", "detail: %s" % r["detail"])
	check(_score(&"range_50", {"hits": hits}) < _score(&"range_10", {"hits": hits}), "a shorter life at 50 m should cost")
	var extra: Array = []
	for i in 15:
		extra.append({"reaction": 0.0, "closeness": 1.0})
	check(_score(&"range_25", {"hits": extra}) <= 100.0, "extra hits overflow the score")


func test_reload_uses_reload_drill_rules() -> void:
	var presses := [0.62, 0.62, 0.62, 0.9, -1.0]
	var quals := [1.0, 1.0, 1.0, FpsReloadDrill.tap_quality(0.9, 0.55, 0.7), FpsReloadDrill.NO_TAP_QUALITY]
	var want := FpsReloadDrill.reload_score(quals, 12, 15, 5)
	var r := CombineScoring.score_task(&"reload", {"presses": presses, "hits": 12})
	check(is_equal_approx(r["score"], CombineScoring.to_100(want)), "reload %s != %s" % [r["score"], want])
	check(r["detail"] == "3 / 5 perfect - 1 fumble", "detail: %s" % r["detail"])


func test_grouping_and_sway_reuse_drill_math() -> void:
	var groups := [[Vector2(1, 1), Vector2(1.02, 1)], [Vector2(0, 0), Vector2(0.2, 0)]]
	check(is_equal_approx(_score(&"grouping", {"groups": groups}), CombineScoring.to_100(FpsDrill.group_ring_score(groups, FpsGroupingDrill.REF_SPREAD))), "grouping drifted from group_ring_score")
	var flat := {"on_target": 2.0, "held": 3.0, "shot_dist": 0.01}
	var want := FpsDrill.sway_score(2.0, 3.0, 0.01, FpsSwayDrill.RING * 2.0)
	check(is_equal_approx(_score(&"sway", flat), CombineScoring.to_100(want)), "flat sway raw")
	check(_score(&"sway", {"plates": [flat, {"on_target": 0.0, "held": 3.0, "shot_dist": -1.0}]}) < _score(&"sway", flat), "a missed plate should cost")


func test_gauntlet_dnf_cones_and_partial_ruck() -> void:
	check(_score(&"dash", {"secs": -1.0}) == 0.0, "dash DNF")
	check(_score(&"dash", {"secs": 4.0}) == 100.0, "dash under par")
	check(_score(&"cones", {"secs": 12.0, "cones_hit": 4}) < _score(&"cones", {"secs": 12.0}), "cones hit should cost")
	check(_score(&"cones", {"secs": -1.0}) == 0.0, "cones DNF")
	check(_score(&"sled", {"finished": false, "dist": 10.0}) < _score(&"sled", {"finished": true, "secs": 20.0}), "stall < finish")
	var full := _score(&"ruck", {"dist": 676.0, "secs": 120.0})
	var half := _score(&"ruck", {"dist": 338.0, "secs": 60.0})
	check(full > 0.0 and is_equal_approx(half, snappedf(full / 2.0, 0.01)), "half a lap at the same pace = half credit (%s vs %s)" % [half, full])
	check(_score(&"ruck", {"dist": 0.0, "secs": 10.0}) == 0.0, "no distance")


func test_rooms_penalise_no_shoots_and_slow_spots() -> void:
	var clean := {"rooms": [_room(4, 6.0)]}
	check(_score(&"rooms", {"rooms": [_room(4, 6.0, 0.6, 1)]}) < _score(&"rooms", clean), "no-shoot hit should cost")
	check(_score(&"rooms", {"rooms": [_room(4, 6.0, 2.5)]}) < _score(&"rooms", clean), "slow time-to-spot should cost")
	check(_score(&"rooms", {"rooms": [_room(4, 6.0, 0.6, 0, 4, 12)]}) < _score(&"rooms", clean), "spraying should cost")
	check(is_equal_approx(_score(&"rooms", clean) * 5.0, 100.0 * CombineScoring.room_value(_room(4, 6.0))), "unrun rooms count 0")
	check(CombineScoring.room_value(_room(4, 6.0, 0.6, 9)) == 0.0, "no-shoots floor at 0")
	check(CombineScoring.room_value({"targets": 0}) == 0.0, "empty room")


func test_buddy_scores_sequence_memory() -> void:
	var called := [&"a", &"b", &"c", &"d"]
	var perfect := []
	var half := []
	for i in 5:
		perfect.append({"called": called, "engaged": called})
		half.append({"called": called, "engaged": [&"a", &"b", &"d", &"c"]})
	check(_score(&"buddy", {"rounds": perfect}) == 100.0, "perfect calls")
	var vals := []
	for i in 5:
		vals.append(FpsCalloutsDrill.round_value(2, 4))
	check(is_equal_approx(_score(&"buddy", {"rounds": half}), CombineScoring.to_100(FpsCalloutsDrill.callouts_score(vals, 5))), "partial order credit")
	check(CombineScoring.score_task(&"buddy", {"rounds": perfect})["detail"] == "5 / 5 calls followed", "detail")


func test_strobe_is_relative_to_baseline() -> void:
	var calm := [_room(4, 6.0), _room(4, 6.0)]
	var same := _score(&"strobe", {"baseline": calm, "pressure": [_room(4, 6.0)]})
	var worse := _score(&"strobe", {"baseline": calm, "pressure": [_room(2, 12.0)]})
	check(same >= 99.0, "kept the baseline: %s" % same)
	check(worse < same, "falling apart under the strobe should cost")
	var weak_calm := [_room(2, 12.0), _room(2, 12.0)]
	check(_score(&"strobe", {"baseline": weak_calm, "pressure": [_room(2, 12.0)]}) > worse, "steady but weak beats a collapse from the same level")
	check(_score(&"strobe", {"baseline": calm}) == 0.0, "no pressure room")


func test_breach_par_accuracy_health_and_ring() -> void:
	var base := {"secs": 40.0, "shots": 10, "hits": 10, "health": 1.0, "kills": 5, "captured": true}
	check(_score(&"breach", base) == 100.0, "par, perfect acc, full health")
	check(_score(&"breach", base.merged({"health": 100}, true)) == 100.0, "health 0..100")
	check(_score(&"breach", base.merged({"secs": 80.0}, true)) < 100.0, "slower than par")
	check(_score(&"breach", base.merged({"shots": 20}, true)) < 100.0, "missed shots")
	check(_score(&"breach", base.merged({"health": 0.3}, true)) < 100.0, "health lost")
	check(is_equal_approx(_score(&"breach", base.merged({"captured": false}, true)), 50.0), "ring not taken halves")
	check(_score(&"breach", base.merged({"kills": 3, "captured": true}, true)) <= 30.0, "can't capture with OPFOR left")


func test_anchor_downed_gets_partial_credit() -> void:
	var full := _score(&"anchor", {"held": 60.0, "kills": 5, "attackers": 5})
	var downed := _score(&"anchor", {"held": 25.0, "kills": 2, "attackers": 5, "downed": true})
	check(full == 100.0, "full hold %s" % full)
	check(downed > 0.0 and downed < full, "downed early is partial credit: %s" % downed)
	check(_score(&"anchor", {"held": 60.0, "kills": 5, "attackers": 5, "downs": 2}) < full, "downs cost")


func test_retake_route_and_loss() -> void:
	var good := {"exposure": 0.0, "arrive_secs": 0.0, "clock": 30.0, "cover_share": 1.0, "retaken": true, "route": "north"}
	check(_score(&"retake", good) == 100.0, "perfect retake")
	check(is_equal_approx(_score(&"retake", good.merged({"retaken": false}, true)), 60.0), "lost B")
	check(_score(&"retake", good.merged({"arrive_secs": 40.0}, true)) < 100.0, "late")
	check(CombineScoring.score_task(&"retake", good)["detail"].begins_with("north"), "route in detail")


func test_string_and_stringname_keys_match() -> void:
	var a := _score(&"breach", {"secs": 50.0, "shots": 12, "hits": 9, "health": 0.5, "kills": 5, "captured": true})
	var b := _score(&"breach", {&"secs": 50.0, &"shots": 12, &"hits": 9, &"health": 0.5, &"kills": 5, &"captured": true})
	check(a == b and a > 0.0, "key kinds differ: %s %s" % [a, b])


# ---- field ----------------------------------------------------------------------------------------------------------

func test_field_is_deterministic_per_seed() -> void:
	var a := CombineField.build(42, 10)
	var b := CombineField.build(42, 10)
	var c := CombineField.build(43, 10)
	check(a.npcs.size() == 10, "npc count")
	check(var_to_str(a.npcs) == var_to_str(b.npcs), "same seed, different field")
	check(var_to_str(a.npcs) != var_to_str(c.npcs), "different seed, same field")
	check(a.class_values == b.class_values, "class values differ")


func test_npc_scores_track_ratings() -> void:
	var f := CombineField.build(5, 31)
	for n in f.npcs:
		check(n["station_scores"].size() == CombineDay.BOARD_ORDER.size(), "npc has all stations")
		for s in n["station_scores"]:
			var v: float = n["station_scores"][s]
			check(v >= 0.0 and v <= 100.0, "score out of range")
		check(n["draft_round"] >= 1 and n["draft_round"] <= CombineField.UNDRAFTED, "draft round")
		check(n["arch_short"] != "", "arch short")
	check(CombineField.score_for_rating(Archetypes.FLOOR, 90) == 0.0, "floor rating = 0")
	check(is_equal_approx(CombineField.score_for_rating(90, 90), 1.0), "ceiling rating = 1")
	var s := CombineField.score_for_rating(70, 90)
	check(absf(Combine.center(s, 90) - 70.0) < 0.01, "inverse of Combine.center")


func test_round_for_value_and_posting_progress() -> void:
	var f := CombineField.build(9, 4)
	check(f.round_for_value(f.class_values[0] + 1.0) == 1, "best value goes round 1")
	check(f.round_for_value(-999.0) == CombineField.UNDRAFTED, "nothing goes undrafted")
	check(f.round_for_value(f.class_values[f.picks_per_round + 1]) == 2, "pick 22 goes round 2")
	var n: Dictionary = f.npcs[0]
	check(CombineField.posted(n, 1.0).size() == CombineDay.BOARD_ORDER.size(), "all posted at end of day")
	check(CombineField.posted(n, 0.0).size() <= 1, "at most one posted at open")
	check(CombineField.round_text(CombineField.UNDRAFTED) == "Undrafted" and CombineField.round_text(2) == "Rd 2", "round text")


# ---- day: reps, bands, projection -----------------------------------------------------------------------------------

func test_rep_result_contract() -> void:
	var day := _day()
	var res := day.record_rep(CombineScoring.RANGE, _raws(CombineScoring.RANGE, 0.8))
	check(res.size() == 3, "one result per task")
	for key in ["station", "task", "stat", "raw", "score", "best", "tries_left", "band_before", "band_after", "scout_line", "draft_round_before", "draft_round_after"]:
		check(res[0].has(key), "missing key %s" % key)
	check(res[0]["station"] is StringName and res[0]["task"] is StringName and res[0]["stat"] is StringName, "StringName ids")
	check(res[0]["band_before"] is Vector2i and res[0]["band_after"] is Vector2i, "Vector2i bands")
	check(res[0]["tries_left"] == 2 and res[0]["score"] is float and res[0]["scout_line"] != "", "values")
	check(res[0]["best"] == res[0]["score"], "first rep is the best")


func test_band_moves_up_on_good_rep_not_on_bad() -> void:
	var day := _day()
	var first := day.record_rep(CombineScoring.GAUNTLET, _raws(CombineScoring.GAUNTLET, 0.5))
	var bad := day.record_rep(CombineScoring.GAUNTLET, _raws(CombineScoring.GAUNTLET, 0.1))
	for r in bad:
		check(r["band_after"] == r["band_before"], "%s band moved on a worse rep" % r["task"])
		check(not r["new_best"], "worse rep flagged as best")
	var good := day.record_rep(CombineScoring.GAUNTLET, _raws(CombineScoring.GAUNTLET, 1.0))
	for r in good:
		check(r["band_after"].y > r["band_before"].y, "%s band didn't move up on a great rep" % r["task"])
		check(r["new_best"] and r["tries_left"] == 0, "best flag / tries")
	check(first[0]["band_after"] == bad[0]["band_before"], "bands chain rep to rep")
	check(day.record_rep(CombineScoring.GAUNTLET, _raws(CombineScoring.GAUNTLET, 1.0)).is_empty(), "a fourth rep was allowed")
	check(day.record_rep(&"nope", {}).is_empty(), "unknown station")


func test_practice_uses_no_try_and_records_nothing() -> void:
	var day := _day()
	var res := day.record_rep(CombineScoring.HILL, _raws(CombineScoring.HILL, 1.0), true)
	check(res.size() == 3 and res[0]["practice"], "practice scored")
	check(res[0]["band_after"].y > res[0]["band_before"].y, "practice shows where the band would go")
	check(day.tries_left(CombineScoring.HILL) == 3, "practice used a try")
	check(day.combine.best.is_empty() and not day.combine.has_run(Stats.OBJECTIVE), "practice recorded a score")
	check(day.station_score(CombineScoring.HILL) == -1.0, "practice posted a station score")


func test_partial_rep_keeps_other_tasks_best() -> void:
	var day := _day()
	day.record_rep(CombineScoring.GAUNTLET, _raws(CombineScoring.GAUNTLET, 0.8))
	var ruck_best: float = day.combine.best[Stats.ENDURANCE]
	var res := day.record_rep(CombineScoring.GAUNTLET, {&"dash": {"secs": 4.8}})
	check(res.size() == 1 and res[0]["stat"] == Stats.SPEED, "only the reported task scored")
	check(day.combine.best[Stats.ENDURANCE] == ruck_best, "ruck best changed")
	check(day.record_rep(CombineScoring.GAUNTLET, {}).is_empty() and day.tries_left(CombineScoring.GAUNTLET) == 1, "an empty rep used a try")


func test_new_path_matches_old_combine_ratings() -> void:
	var day := _day(3, &"sniper", 20)
	var old := Combine.make(&"sniper", 20)
	var qs := [0.3, 0.9, 0.55, 0.7, 0.45]
	for i in CombineScoring.STATION_ORDER.size():
		var s: StringName = CombineScoring.STATION_ORDER[i]
		var res := day.record_rep(s, _raws(s, qs[i]))
		var scores := {}
		for r in res:
			scores[r["stat"]] = float(r["score"]) / 100.0
		old.record_try(CombineScoring.station_group(s), scores)
	check(day.combine.is_complete(), "every group run")
	check(var_to_str(day.combine.bands()) == var_to_str(old.bands()), "bands differ from the old combine")
	check(day.combine.ovr_range() == old.ovr_range(), "ovr range differs")
	var a := Soldier.new()
	var b := Soldier.new()
	var ra := RandomNumberGenerator.new()
	var rb := RandomNumberGenerator.new()
	ra.seed = 11
	rb.seed = 11
	check(var_to_str(day.combine.finalize(a, ra)) == var_to_str(old.finalize(b, rb)), "finalize differs")
	check(var_to_str(a.stats) == var_to_str(b.stats), "final ratings differ")


func test_draft_projection_improves_with_good_reps() -> void:
	var good := _day(4)
	var bad := _day(4)
	check(good.projected_round() == bad.projected_round(), "same start")
	var last_good: Array[Dictionary] = []
	for s in CombineScoring.STATION_ORDER:
		last_good = good.record_rep(s, _raws(s, 1.0))
		bad.record_rep(s, _raws(s, 0.05))
	check(good.projected_round() < bad.projected_round(), "great day %d vs bad day %d" % [good.projected_round(), bad.projected_round()])
	check(good.projected_round() <= 2, "a perfect day should project early: %d" % good.projected_round())
	check(bad.projected_round() == CombineField.UNDRAFTED, "a terrible day should go undrafted: %d" % bad.projected_round())
	check(last_good[0]["draft_round_after"] <= last_good[0]["draft_round_before"], "round got worse on a great rep")
	var rr := good.projected_range()
	check(rr.x <= good.projected_round() and good.projected_round() <= rr.y, "round range %s" % rr)


func test_scout_lines() -> void:
	var up := CombineDay.scout_line(Stats.LONG_ACC, 90.0, Vector2i(55, 63), Vector2i(62, 70))
	check(up.begins_with("Elite long-range") and up.ends_with("62-70."), up)
	var weak := CombineDay.scout_line(Stats.LONG_ACC, 20.0, Vector2i(55, 63), Vector2i(55, 63))
	check(weak.contains("Needs to settle at distance."), weak)
	check(CombineDay.scout_line(Stats.SPEED, 70.0, Vector2i(1, 2), Vector2i(1, 2), 1) != CombineDay.scout_line(Stats.SPEED, 70.0, Vector2i(1, 2), Vector2i(1, 2), 0), "variants")


# ---- leaderboard ----------------------------------------------------------------------------------------------------

func test_leaderboard_shape_and_order() -> void:
	var day := _day()
	day.record_rep(CombineScoring.RANGE, _raws(CombineScoring.RANGE, 0.9))
	var rows := day.leaderboard(0.5)
	check(rows.size() == 13, "player + 12 npcs")
	var players := rows.filter(func(r: Dictionary) -> bool: return r["is_player"])
	check(players.size() == 1, "one player row")
	for key in ["name", "is_player", "overall", "percentile", "per_station", "draft_round"]:
		check(rows[0].has(key), "missing key %s" % key)
	var p: Dictionary = players[0]
	check(p["per_station"].keys() == [CombineScoring.RANGE], "player posted only the range: %s" % p["per_station"])
	check(is_equal_approx(p["overall"], p["per_station"][CombineScoring.RANGE]), "overall over stations run")
	for i in rows.size() - 1:
		var a: Dictionary = rows[i]
		var b: Dictionary = rows[i + 1]
		if b["stations_done"] > 0:
			check(a["stations_done"] > 0 and a["overall"] >= b["overall"], "not sorted at %d" % i)
		check(a["rank"] == i + 1, "rank")
		if a["stations_done"] == 0:
			check(a["percentile"] == 0.0, "unposted row has a percentile")


func test_leaderboard_percentiles_and_determinism() -> void:
	var day := _day(21)
	var day2 := _day(21)
	for s in CombineScoring.STATION_ORDER:
		day.record_rep(s, _raws(s, 1.0))
		day2.record_rep(s, _raws(s, 1.0))
	check(var_to_str(day.leaderboard()) == var_to_str(day2.leaderboard()), "leaderboard not deterministic")
	var rows := day.leaderboard(1.0)
	check(rows[0]["percentile"] == 100.0 and rows[rows.size() - 1]["percentile"] == 0.0, "percentile ends")
	check(day.percentile() >= 90.0, "a perfect day should be near the top: %s" % day.percentile())
	var by_range := day.leaderboard(1.0, CombineScoring.RANGE)
	check(by_range[0]["per_station"].get(CombineScoring.RANGE, -1.0) >= by_range[1]["per_station"].get(CombineScoring.RANGE, -1.0), "station sort")
	var bad := _day(21)
	bad.record_rep(CombineScoring.RANGE, _raws(CombineScoring.RANGE, 0.0))
	check(bad.percentile(1.0, CombineScoring.RANGE) < day.percentile(1.0, CombineScoring.RANGE), "station percentile")
	var empty := _day(21)
	check(empty.station_score(CombineScoring.RANGE) == -1.0 and empty.percentile() == 0.0, "nothing run yet")
