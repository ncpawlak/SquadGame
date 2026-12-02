## Prints the salary / bonus splits AI clubs choose through a simulated offseason: re-signs, then each free-agency day's signings.
##   godot --headless --path . --script res://tools/probe_deal_structure.gd -- [seed]
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_val := int(args[0]) if args.size() > 0 else 64
	var s := Season.new_franchise(seed_val)
	s.sim_to_end_of_season()
	var user := s.user_team()
	s.draft.sim_to_user()
	var p = s.draft.available()[0]
	s.draft.make_pick(p)
	s.finish_draft()
	var before := {}
	for t in s.league.teams:
		before[t.abbrev] = [s.revenue.cash_of(t), Contracts.cap_space(t, s.cap_year())]
	s.advance_offseason()
	print("== RE-SIGNS (year %d) ==" % s.year)
	var by_team := {}
	for e: Dictionary in s.resign_log:
		if e["year"] != s.year or e["team"] == user:
			continue
		var t: Team = e["team"]
		by_team[t.abbrev] = by_team.get(t.abbrev, []) + [e]
	_print_deals(by_team)
	var signed_all: Array = []
	var guard := 0
	while s.offseason_stage == Season.OFF_FREE_AGENCY and guard < 12:
		for e in s.advance_offseason():
			signed_all.append(e)
		guard += 1
	print("== FREE-AGENCY SIGNINGS ==")
	by_team = {}
	for e: Dictionary in signed_all:
		var t: Team = e["team"]
		if t == user:
			continue
		by_team[t.abbrev] = by_team.get(t.abbrev, []) + [e]
	_print_deals(by_team)
	var rel: Array = s.trades.moves.filter(func(m): return m.has("reason"))
	print("== RELEASES TO AFFORD A RE-SIGN: %d ==" % rel.size())
	for m: Dictionary in rel:
		var so: Soldier = m["soldier"]
		print("%-4s released %s (%d OVR, age %d)%s - %s" % [m["team"].abbrev, so.display_name(), so.best_ovr(), so.age, "", m["reason"]])
	print("== CLUB FUNDS (start -> now) ==")
	var low := 0
	for t in s.league.teams:
		if t == user:
			continue
		var now := s.revenue.cash_of(t)
		if now < 0.0:
			low += 1
		print("%-4s fund %9s -> %9s   cap space %8s -> %8s" % [t.abbrev, Contracts.money(roundi(before[t.abbrev][0])), Contracts.money(roundi(now)),
			Contracts.money(before[t.abbrev][1]), Contracts.money(Contracts.cap_space(t, s.cap_year()))])
	print("clubs under $0: %d" % low)
	quit(0)


func _print_deals(by_team: Dictionary) -> void:
	var n_bonus := 0
	var n_all := 0
	for ab in by_team.keys():
		var parts: Array = []
		for e: Dictionary in by_team[ab]:
			var b := int(e.get("bonus", 0))
			n_all += 1
			if b > 0:
				n_bonus += 1
			parts.append("%s x%d%s" % [Contracts.money(int(e["salary"])), int(e["years"]), (" +%s" % Contracts.money(b)) if b > 0 else ""])
		print("%-4s %s" % [ab, "  |  ".join(parts)])
	print("deals: %d, with a bonus: %d" % [n_all, n_bonus])
