extends SceneTree
## Regression: Team.auto_lineup on a roster smaller than the lineup (an index error when free agency signed
## the first players onto a short roster).
##   godot --headless --path . --script res://tests/auto_lineup_short_roster_tests.gd

var _failures := 0


func _init() -> void:
	# A script error aborts _init without quitting; fail fast instead of hanging.
	create_timer(60.0).timeout.connect(func(): printerr("FAIL: timed out (script error)"); quit(1))
	var s := Season.new_franchise(1, 0)
	var team: Team = null
	for t in s.league.teams:
		if not t.user_controlled:
			team = t
			break
	var slots := team.scheme.slot_ids().size()
	# Down to a short roster, then sign free agents back up one at a time (as fill_roster does).
	while team.roster.size() > slots - 2:
		s.release_player(team, team.roster[-1])
	team.lineup.clear()
	check(team.roster.size() < slots, "setup: roster is shorter than the lineup")
	team.auto_lineup()
	check(team.lineup.is_empty(), "short roster: auto_lineup leaves the lineup empty")
	var signed: Array = s.fa.fill_roster(s, team, slots + 1, "test")
	check(signed.size() == slots + 1 - (slots - 2), "fill_roster signed up to the target")
	check(team.lineup.size() == slots, "full roster: every slot filled (%d of %d)" % [team.lineup.size(), slots])
	for id in team.scheme.slot_ids():
		check(team.lineup.get(id) != null and team.roster.has(team.lineup[id]), "slot %s holds a rostered soldier" % id)
	print("\n%s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)


func check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    ", msg)
