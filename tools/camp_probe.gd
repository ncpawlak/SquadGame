extends SceneTree
## Balance probe for the focus camp (docs/training-camp-rebuild/PLAN.md, 3.5). Rolls the camp for every org player of a
## real league WITHOUT touching anyone (pure formula) and prints what it would hand out, next to what the old
## one-drill-per-group camp handed out (5 drills, the old pools, no formula).
##   godot --headless --path . --script res://tools/camp_probe.gd -- seed=7 runs=20
## Prints: points per team (new vs old), points by age band and by dev stars, and how many players have every group maxed.

const OLD_POOLS := [[3, 6], [5, 8], [7, 10], [9, 13]]
var args := {"seed": "7", "runs": "20"}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := String(a).split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	_main.call_deferred()


func _main() -> void:
	var season := Season.new_franchise(int(args["seed"]), 0, 2026, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(args["seed"])
	var runs := int(args["runs"])
	var by_age := {}
	var by_dev := {}
	var new_total := 0.0
	var old_total := 0.0
	var teams := 0
	var maxed_players := 0
	var players := 0
	for t in season.league.teams:
		teams += 1
		for i in runs:
			for s in t.org():
				if Camp.auto_group(t, s) == &"":
					continue
				var p := Camp.roll_points(t, s, rng)
				new_total += p
				var band := "<=22" if s.age <= 22 else ("23-26" if s.age <= 26 else ("27-30" if s.age <= 30 else "31+"))
				by_age[band] = by_age.get(band, []) + [p]
				by_dev[s.dev] = by_dev.get(s.dev, []) + [p]
			# Old camp: five drills, one player each (best dev stars first), the old dev pools plus Drill Rooms points.
			var order: Array = t.org().duplicate()
			order.sort_custom(func(a: Soldier, b: Soldier) -> bool: return a.dev > b.dev)
			for j in mini(5, order.size()):
				var pool: Array = OLD_POOLS[clampi(order[j].dev, 1, 4) - 1]
				old_total += rng.randi_range(pool[0], pool[1]) + Facilities.camp_points(t)
		for s in t.org():
			players += 1
			if Camp.is_maxed_all(s):
				maxed_players += 1
	var n := float(teams * runs)
	print("teams %d, %d camps rolled each" % [teams, runs])
	print("points per team per camp: new %.1f, old %.1f (new/old %.2fx)" % [new_total / n, old_total / n, new_total / maxf(1.0, old_total)])
	print("by age band (mean points per player):")
	for k in ["<=22", "23-26", "27-30", "31+"]:
		if by_age.has(k):
			print("  %-6s %.2f  (n=%d)" % [k, _mean(by_age[k]), by_age[k].size()])
	print("by dev stars:")
	for k in [1, 2, 3, 4]:
		if by_dev.has(k):
			print("  %d star %.2f  (n=%d)" % [k, _mean(by_dev[k]), by_dev[k].size()])
	print("players with every group maxed: %d of %d" % [maxed_players, players])
	quit(0)


func _mean(a: Array) -> float:
	var t := 0.0
	for v in a:
		t += float(v)
	return t / maxf(1.0, float(a.size()))
