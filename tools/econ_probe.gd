## League-economy probe: simulates N seasons (with every offseason: re-sign window, free agency, draft, review,
## camp) from a fixed seed and prints, per team per season, payroll / cap space / club fund / bonus spending /
## signings / releases / dead money / tax, plus league aggregates. Deterministic: the same seed prints the same text.
##   godot --headless --path . --script res://tools/econ_probe.gd -- [seed] [seasons] [out file]
## The user's club is unmanaged (its expiring players walk); it is printed but left out of the aggregates.
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_val := int(args[0]) if args.size() > 0 else 64
	var seasons := int(args[1]) if args.size() > 1 else 8
	var out_path := args[2] if args.size() > 2 else ""
	var lines: PackedStringArray = []
	var s := Season.new_franchise(seed_val)
	var user := s.user_team()
	lines.append("ECON PROBE  seed %d  %d seasons  %d teams (user club %s unmanaged, excluded from aggregates)" % [seed_val, seasons, s.league.teams.size(), user.abbrev])
	lines.append("money in $M; payroll = next season's payroll after the offseason; ovr = top-10 league OVR holders")
	for sn in seasons:
		var y := s.year
		var guard := 0
		while s.phase != Season.PHASE_OFFSEASON and guard < 80:
			guard += 1
			s.sim_week()
		# Who each AI club would like to keep, before the re-sign window.
		var wanted := {}
		for t in s.league.teams:
			if t == user:
				continue
			var bar := s._ai_keep_bar(t)
			wanted[t.abbrev] = Contracts.expiring(t).filter(func(x: Soldier): return s._ai_wants(x, bar))
		var cash_before := {}
		for t in s.league.teams:
			cash_before[t.abbrev] = s.revenue.cash_of(t)
		var steps := 0
		s.advance_offseason()
		var lost := {}
		for t in s.league.teams:
			if t != user:
				lost[t.abbrev] = (wanted[t.abbrev] as Array).filter(func(x: Soldier): return x.contract == null or x.contract.is_expiring()).size()
		while s.phase == Season.PHASE_OFFSEASON and steps < 40:
			steps += 1
			s.advance_offseason()
		if s.phase == Season.PHASE_OFFSEASON:
			s.start_next_season()
		lines.append("")
		lines.append("=== SEASON %d (offseason before %d) ===" % [y, s.year])
		lines.append("team  payroll   capspace   fund(now)  fund(chg)  bonus$  resign FAsign  rel(core)  dead$   tax$   cantkeep  ovr10")
		var top: Array = []
		for t in s.league.teams:
			for so in t.roster:
				top.append(so)
		top.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr() or (a.best_ovr() == b.best_ovr() and a.id < b.id))
		var top_ids := {}
		for i in mini(10, top.size()):
			top_ids[(top[i] as Soldier).id] = true
		var agg := {"pay": [], "over_cap": 0, "over_tax": 0, "cant": 0, "rel": 0, "core_rel": 0, "bonus": 0.0, "resign": 0, "fa": 0, "sal": 0.0, "bon_deals": 0, "yrs": 0.0, "deals": 0, "stars": []}
		for t in s.league.teams:
			var re := s.resign_log.filter(func(e): return e["year"] == y and e["team"] == t)
			var fa := s.fa.history.filter(func(e): return e["year"] == y and e["team"] == t)
			var cuts := s.trades.moves.filter(func(m): return m["year"] == y and m["team"] == t and m["kind"] == &"cut")
			var core := 0
			for m: Dictionary in cuts:
				var cs: Soldier = m["soldier"]
				if cs.best_ovr() >= s._ai_keep_bar(t):
					core += 1
			var pay := Contracts.payroll(t, s.year)
			var dead := int(t.dead_money.get(s.year, 0))
			var tax := s.revenue.tax_paid(y, t)
			var bon := s.revenue.bonuses_paid(y, t)
			var stars := 0
			for so in t.roster:
				if top_ids.has(so.id):
					stars += 1
			var flag := " (user)" if t == user else ""
			lines.append("%-4s %8.1f %9.1f %10.1f %10.1f %7.1f %6d %6d %5d(%d) %7.1f %6.1f %6d %6d%s" % [t.abbrev, pay / 1000.0, (Contracts.SALARY_CAP - pay) / 1000.0,
				s.revenue.cash_of(t) / 1000.0, (s.revenue.cash_of(t) - float(cash_before[t.abbrev])) / 1000.0, bon / 1000.0, re.size(), fa.size(), cuts.size(), core, dead / 1000.0,
				tax / 1000.0, int(lost.get(t.abbrev, 0)), stars, flag])
			if t == user:
				continue
			agg["pay"].append(pay)
			agg["over_cap"] += 1 if pay > Contracts.SALARY_CAP else 0
			agg["over_tax"] += 1 if pay > Contracts.TAX_LINE else 0
			agg["cant"] += int(lost.get(t.abbrev, 0))
			agg["rel"] += cuts.size()
			agg["core_rel"] += core
			agg["bonus"] += bon
			agg["resign"] += re.size()
			agg["fa"] += fa.size()
			agg["stars"].append(stars)
			for e: Dictionary in re + fa:
				agg["deals"] += 1
				agg["sal"] += float(e["salary"])
				agg["yrs"] += float(e["years"])
				agg["bon_deals"] += 1 if int(e.get("bonus", 0)) > 0 else 0
		var pays: Array = agg["pay"]
		pays.sort()
		var n := maxi(1, pays.size())
		var sum := 0
		for p in pays:
			sum += int(p)
		var stars_sorted: Array = agg["stars"]
		stars_sorted.sort()
		stars_sorted.reverse()
		var top3 := 0
		for i in mini(3, stars_sorted.size()):
			top3 += int(stars_sorted[i])
		var deals := maxi(1, int(agg["deals"]))
		lines.append("AGG  payroll avg %.1f min %.1f max %.1f | over cap %d/%d, over tax line %d | wanted-but-lost re-signs %d | releases %d (core %d)" % [
			sum / float(n) / 1000.0, int(pays[0]) / 1000.0, int(pays[pays.size() - 1]) / 1000.0, agg["over_cap"], n, agg["over_tax"], agg["cant"], agg["rel"], agg["core_rel"]])
		lines.append("AGG  signings: %d re-signs, %d FA | deals %d: avg salary %.2f, avg years %.2f, with a bonus %d%% | AI bonus spend %.1f | top-10 stars: top-3 clubs hold %d, clubs with one %d" % [
			agg["resign"], agg["fa"], agg["deals"], agg["sal"] / deals / 1000.0, agg["yrs"] / deals, roundi(100.0 * agg["bon_deals"] / deals), agg["bonus"] / 1000.0, top3,
			stars_sorted.filter(func(x): return int(x) > 0).size()])
		print("season %d done" % y)
	var text := "\n".join(lines)
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(text + "\n")
		f.close()
	else:
		print(text)
	quit(0)
