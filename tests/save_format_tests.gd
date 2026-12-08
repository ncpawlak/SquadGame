extends SceneTree
## Save-format guard (fast): the committed fixture of the current format still loads, versions are checked, migrations chain.
##   godot --headless --path . --script res://tests/save_format_tests.gd
## The fixture is tests/fixtures/save_v<N>_franchise.save, made by tools/make_save_fixture.gd. Never regenerate an old one:
## when SaveSystem.VERSION goes up, add a new fixture, keep the old one and add its migration to SaveSystem.MIGRATIONS.

var _failures := 0


func _init() -> void:
	test_current_fixture_loads()
	test_every_version_has_fixture_and_migration()
	test_version_gate()
	test_migration_chain()
	print("%s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(0 if _failures == 0 else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("  FAIL: " + msg)


func _fixture_text(version: int) -> String:
	var f := FileAccess.open_compressed("res://tests/fixtures/save_v%d_franchise.save" % version, FileAccess.READ, SaveSystem.COMPRESSION)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func test_current_fixture_loads() -> void:
	var text := _fixture_text(SaveSystem.VERSION)
	check(text != "", "fixture for the current SaveSystem.VERSION exists")
	var tree = str_to_var(text)
	check(tree is Dictionary and int(tree.get("version", 0)) == SaveSystem.VERSION, "fixture carries version %d" % SaveSystem.VERSION)
	var s := SaveSystem.from_text(text)
	check(s != null, "fixture loads")
	if s == null:
		return
	check(s.year == 2026 and s.league.teams.size() > 0 and s.user_team() != null, "season basics survive: year %d, %d teams" % [s.year, s.league.teams.size()])
	check(s.league.all_soldiers().size() > 0 and s.schedule.size() > 0, "league and schedule survive")
	# and the loaded season saves again in a format that loads again
	var again := SaveSystem.from_text(SaveSystem.to_text(s))
	check(again != null and again.year == s.year and again.league.all_soldiers().size() == s.league.all_soldiers().size(), "re-save round trip")


func test_every_version_has_fixture_and_migration() -> void:
	for v in range(1, SaveSystem.VERSION + 1):
		check(_fixture_text(v) != "", "fixture for version %d" % v)
		if v < SaveSystem.VERSION:
			check(SaveSystem.MIGRATIONS.has(v), "migration from version %d" % v)
			var s := SaveSystem.from_text(_fixture_text(v))
			check(s != null, "version %d fixture loads through migrations" % v)


func test_version_gate() -> void:
	check(SaveSystem.migrate_tree({"objects": []}) != null, "a tree without a version is version 1")
	check(SaveSystem.migrate_tree({"version": SaveSystem.VERSION + 1, "objects": []}) == null, "a newer save is refused")
	check(SaveSystem.from_text("not a save") == null, "garbage is refused")


func test_migration_chain() -> void:
	# The chain walks one version at a time; check the walker with a stand-in table is not possible (const), so
	# only the no-op case is exercised here: a current tree comes back unchanged.
	var tree := {"version": SaveSystem.VERSION, "objects": [1]}
	check(SaveSystem.migrate_tree(tree) == tree, "current version is returned unchanged")
