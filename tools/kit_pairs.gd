## Lists the matchups whose default kits clash most (home primary vs away secondary) and what TeamKit picks.
##   godot --headless --path . --script res://tools/kit_pairs.gd
extends SceneTree

func _init() -> void:
	Season.backfill_careers = false
	Season.seed_records = false
	var s := Season.new_franchise(4242, 2)
	var teams: Array = []
	for wk: Array in s.schedule:
		for m: ScheduledMatch in wk:
			for t in [m.home, m.away]:
				if not teams.has(t):
					teams.append(t)
	var rows: Array = []
	for h: Team in teams:
		for a: Team in teams:
			if h == a:
				continue
			var d0 := TeamKit.delta_e(TeamKit.kit(h.color), TeamKit.kit(a.color2))
			rows.append([d0, h, a])
	rows.sort_custom(func(x, y): return x[0] < y[0])
	for i in 30:
		var r: Array = rows[i]
		var o := TeamKit.outfits(r[1], r[2])
		print("%s (home %s / %s) v %s (away %s / %s): default dE %.1f -> away main %s (dE %.1f, L* home %.0f away %.0f)" % [
			r[1].abbrev, r[1].color.to_html(false), r[1].color2.to_html(false), r[2].abbrev, r[2].color.to_html(false),
			r[2].color2.to_html(false), r[0], o[1]["main"].to_html(false), TeamKit.delta_e(o[0]["main"], o[1]["main"]), TeamKit._lab(o[0]["main"]).x, TeamKit._lab(o[1]["main"]).x])
	quit(0)
