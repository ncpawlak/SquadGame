extends SceneTree
## Multi-season inflation check for the focus camp: plays seeded franchises forward and prints the league's mean OVR
## (every team's roster, mean best_ovr) after each season. Run on two branches and compare.
##   godot --headless --path . --script res://tools/camp_inflation.gd -- seeds=1,2 seasons=8


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var seeds: Array = [1, 2]
	var seasons := 8
	for a in OS.get_cmdline_user_args():
		var kv := String(a).split("=", true, 1)
		if kv.size() == 2 and kv[0] == "seeds":
			seeds = Array(kv[1].split(",", false)).map(func(x): return int(x))
		elif kv.size() == 2 and kv[0] == "seasons":
			seasons = int(kv[1])
	var grand := 0.0
	for sd in seeds:
		var s := Season.new_franchise(sd, 0)
		var line := "seed %d:" % sd
		for yr in seasons:
			s.sim_to_end_of_season()
			var guard := 0
			while s.offseason_stage != Season.OFF_DONE and guard < 40:
				s.advance_offseason()
				guard += 1
			var m := _mean_ovr(s)
			grand += m
			line += " %.2f" % m
			s.start_next_season()
		print(line)
	print("mean over all: %.3f" % (grand / float(seeds.size() * seasons)))
	quit(0)


func _mean_ovr(s: Season) -> float:
	var total := 0.0
	var n := 0
	for t in s.league.teams:
		for so in t.roster:
			total += so.best_ovr()
			n += 1
	return total / maxf(1.0, float(n))
