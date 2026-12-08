extends SceneTree
## Structure-refactor guard: plays seeded franchises through two seasons (offseason steps included) and prints a hash of the
## full serialized state after each stage. Run before and after a refactor; the lines must match.
##   godot --headless --path . --script res://tools/season_checksum.gd
## SEEDS=1,2,3 overrides the seeds; TEAM picks the user team index (default 0).


func _init() -> void:
	var seeds: Array = []
	for t in OS.get_environment("SEEDS").split(",", false):
		seeds.append(int(t))
	if seeds.is_empty():
		seeds = [1, 2, 3, 8]
	var team := int(OS.get_environment("TEAM")) if OS.get_environment("TEAM") != "" else 0
	for sd in seeds:
		var s := Season.new_franchise(sd, team)
		print("seed %d start    %s" % [sd, _h(s)])
		for yr in 2:
			s.sim_to_end_of_season()
			print("seed %d y%d end   %s" % [sd, yr, _h(s)])
			var guard := 0
			while s.offseason_stage != Season.OFF_DONE and guard < 40:
				s.advance_offseason()
				guard += 1
			print("seed %d y%d off   %s (%d steps)" % [sd, yr, _h(s), guard])
			s.start_next_season()
		print("seed %d y2 start %s" % [sd, _h(s)])
	quit(0)


func _h(s: Season) -> String:
	return SaveSystem.to_text(s).sha256_text().substr(0, 16)
