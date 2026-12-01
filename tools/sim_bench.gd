extends SceneTree
## Engine speed benchmark: simulates a fixed set of matches (several fields, weather on/off) and prints ms/match.
## Each pass repeats the same matches; the fastest pass is reported (other processes only ever slow a pass down).
## FIGHT=legacy switches the fight behaviours off.
##   godot --headless --path . --script res://tools/sim_bench.gd -- [matches=20] [passes=3]
func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var a_ := OS.get_cmdline_user_args()
	var n := int(a_[0]) if a_.size() > 0 else 20
	var passes := int(a_[1]) if a_.size() > 1 else 3
	Season.fixture_teams = 0
	Season.backfill_careers = false
	Season.seed_records = false
	var teams: Array = Season.new_franchise(777, 0).league.teams
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var jobs: Array = []
	for i in n:
		var a: Team = teams[rng.randi() % teams.size()]
		var b: Team = teams[(teams.find(a) + 1 + rng.randi() % (teams.size() - 1)) % teams.size()]
		jobs.append([a, b, 9000 + i])
	# warm: builds each field's nav graph so that cost is not part of the figure
	for j in jobs:
		ArenaMap.for_team(j[0].abbrev).ensure_built()
	var best := INF
	var ticks := 0
	if OS.get_environment("FIGHT") == "legacy":
		MatchEngine.legacy_fight = true
	for p in passes:
		var t0 := Time.get_ticks_usec()
		ticks = 0
		for j in jobs:
			var e := MatchEngine.new()
			e.start(j[0], j[1], j[2], ArenaMap.for_team(j[0].abbrev), Weather.roll(j[2], j[0].abbrev), 0.0)
			while e.step():
				ticks += 1
		best = minf(best, (Time.get_ticks_usec() - t0) / 1000.0 / n)
	print("BENCH %.1f ms/match (best of %d passes, %d matches), %.0f ticks/match, %.3f ms per 1000 soldier-ticks of the match clock" % [best, passes, n, float(ticks) / n, best * n / maxf(ticks, 1) * 1000.0])
	quit()
