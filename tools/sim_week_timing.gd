extends SceneTree
## Times a week's match phase serially and on worker threads (same franchise, same week):
##   godot --headless --path . --script res://tools/sim_week_timing.gd
## Reports, for a regular-season week and a playoff week: prepare_week, the matches (begin_week's dispatch to the last
## play_week_match) and finish_week, serial vs parallel. REPEAT=<n> averages n franchises (default 2).

func _init() -> void:
	Trades.difficulty_override = Trades.Difficulty.NORMAL
	Season.backfill_careers = false
	Season.seed_records = false
	var reps := int(OS.get_environment("REPEAT")) if OS.get_environment("REPEAT") != "" else 2
	print("cores: %d" % OS.get_processor_count())
	for kind in ["regular", "playoff"]:
		for parallel in [false, true]:
			var prep := 0.0
			var matches := 0.0
			var fin := 0.0
			var n_matches := 0
			for r in reps:
				Season.parallel_sim = parallel
				var s := Season.new_franchise(500 + r)
				if kind == "playoff":
					Season.parallel_sim = true
					while s.phase == Season.PHASE_REGULAR:
						s.sim_week()
					Season.parallel_sim = parallel
				else:
					s.sim_week()  # week 1 builds the arenas' caches; time week 2
				var t0 := Time.get_ticks_usec()
				var fixtures: Array = s.begin_week()
				s.par_start()
				var t1 := Time.get_ticks_usec()
				for m in fixtures:
					s.play_week_match(m)
				var t2 := Time.get_ticks_usec()
				s.finish_week()
				var t3 := Time.get_ticks_usec()
				prep += (t1 - t0) / 1000.0
				matches += (t2 - t1) / 1000.0
				fin += (t3 - t2) / 1000.0
				n_matches = fixtures.size()
			print("%-8s %-8s matches=%d  begin_week %6.0f ms  play_week_match %6.0f ms  finish_week %6.0f ms" % [kind, "parallel" if parallel else "serial", n_matches, prep / reps, matches / reps, fin / reps])
	quit(0)
