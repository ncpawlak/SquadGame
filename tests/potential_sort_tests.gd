extends SceneTree
## Potential sort key tests (letter grade first, dev stars as the tiebreak):
##   godot --headless --path . --script res://tests/potential_sort_tests.gd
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


## A soldier whose potential grade is `grade` (0 F .. 4 A) with `stars` dev stars: his stats are
## set flat and the group caps pinned, then the flat level is searched until the grade lands.
func _soldier(grade: int, stars: int) -> Soldier:
	var s := PlayerGenerator.generate(RandomNumberGenerator.new(), 1, Scheme.Role.FLEX, 55.0, 24)
	for lvl in range(30, 100):
		for k in s.stats.keys():
			s.stats[k] = lvl
		for g in Stats.UPGRADABLE_GROUPS:
			s.group_caps[g] = 0
		if s.potential_grade() == grade:
			break
	s.dev = stars
	return s


func test_grade_beats_stars() -> void:
	var c1 := _soldier(2, 1)
	var d3 := _soldier(1, 3)
	check(c1.potential_grade() == 2 and d3.potential_grade() == 1, "built a C and a D")
	check(c1.potential_sort_key() > d3.potential_sort_key(), "C 1 star outranks D 3 stars")
	var a1 := _soldier(4, 1)
	var b4 := _soldier(3, 4)
	check(a1.potential_sort_key() > b4.potential_sort_key(), "A 1 star outranks B 4 stars")


func test_stars_break_ties_within_grade() -> void:
	var d3 := _soldier(1, 3)
	var d1 := _soldier(1, 1)
	check(d3.potential_sort_key() > d1.potential_sort_key(), "D 3 stars outranks D 1 star")
	check(_soldier(1, 2).potential_sort_key() == _soldier(1, 2).potential_sort_key(), "same grade and stars tie")


func test_sort_order_over_a_mixed_list() -> void:
	var list: Array = [_soldier(1, 1), _soldier(2, 1), _soldier(1, 3), _soldier(4, 2), _soldier(2, 4)]
	list.sort_custom(func(a: Soldier, b: Soldier): return a.potential_sort_key() > b.potential_sort_key())
	var got: Array = list.map(func(s: Soldier): return "%s%d" % [Soldier.POTENTIAL_LETTERS[s.potential_grade()], s.dev])
	check(got == ["A2", "C4", "C1", "D3", "D1"], "best-first order is %s" % [got])
