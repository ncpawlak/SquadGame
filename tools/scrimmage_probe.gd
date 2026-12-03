extends SceneTree
## Balance probe for the scrimmage (docs/training-camp-rebuild/PLAN.md, 3.3 and 4.2). Plays N scrimmages for every team of a
## real league (Scrimmage.make_match + play, nothing is awarded) and reports
##  - how often find_breakout fires (target about 0.1-0.2 per team per camp; sets Scrimmage.AI_BREAKOUT_CHANCE), for
##    balanced fives and for random fives, and which category,
##  - the average impact XP a player earns beyond participation and a half-win (sets Scrimmage.AI_IMPACT_XP).
##   godot --headless --path . --script res://tools/scrimmage_probe.gd -- seed=7 runs=6

var args := {"seed": "7", "runs": "6", "margin": "", "bottom": ""}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := String(a).split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	_main.call_deferred()


func _main() -> void:
	if args["margin"] != "":
		Scrimmage.lead_margin = float(args["margin"])
	if args["bottom"] != "":
		Scrimmage.bottom_share = float(args["bottom"])
	var season := Season.new_franchise(int(args["seed"]), 0, 2026, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(args["seed"])
	var runs := int(args["runs"])
	var modes := {"balanced": {"n": 0, "hits": 0, "kills": 0, "hill": 0}, "random": {"n": 0, "hits": 0, "kills": 0, "hill": 0}}
	var impact_total := 0.0
	var impact_n := 0
	for t in season.league.teams:
		for run in runs:
			for mode in ["balanced", "random"]:
				var split: Array
				if mode == "balanced":
					split = Scrimmage.balanced_split(t)
				else:
					var pool: Array = Scrimmage.healthy_pool(t).duplicate()
					for i in range(pool.size() - 1, 0, -1):
						var j := rng.randi_range(0, i)
						var tmp = pool[i]
						pool[i] = pool[j]
						pool[j] = tmp
					split = [pool.slice(0, 5), pool.slice(5, 10)]
				var m := Scrimmage.make_match(t, split[0], split[1], rng.randi())
				var r := m.play()
				var hit := Scrimmage.find_breakout(r)
				modes[mode]["n"] += 1
				if not hit.is_empty():
					modes[mode]["hits"] += 1
					modes[mode]["kills" if hit["category"] == &"kills" else "hill"] += 1
				if mode == "balanced":
					for i in 2:
						for u in r.players_used(i):
							var line: Dictionary = u["line"]
							impact_total += maxf(0.0, MatchResult.impact(line) / maxf(1.0, float(line.get("games", 1)))) * Progression.MATCH_IMPACT_XP_SCALE
							impact_n += 1
	for mode in modes:
		var d: Dictionary = modes[mode]
		print("%-9s %d scrimmages: breakout rate %.3f  (kills %d, hill %d)" % [mode, d["n"], float(d["hits"]) / maxf(1.0, float(d["n"])), d["kills"], d["hill"]])
	print("average impact XP per player: %.1f  (Scrimmage.AI_IMPACT_XP = %.1f)" % [impact_total / maxf(1.0, float(impact_n)), Scrimmage.AI_IMPACT_XP])
	quit(0)
