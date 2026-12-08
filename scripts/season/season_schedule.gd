class_name SeasonSchedule
extends RefCounted
## Builds a season's regular-season fixture list (split out of Season): the division format (4 divisions of 5) or a single-division
## circle-method round robin. Writes Season.schedule and Season._byes. Every random number comes from one generator seeded per league
## seed + year, so the draw order here is part of the schedule: change it and every seeded league gets a different fixture list.


## Fills `s.schedule` and `s._byes` (both already empty).
static func build(s: Season) -> void:
	if s.has_divisions():
		_build_division_schedule(s)
	else:
		_build_round_robin(s)


## The division format: each division plays a home-and-away round robin (10
## rounds; each team sits out 2). In the first leg the four teams sitting out meet across
## divisions (pairing A-B / C-D); in the second leg they take their bye. Two more full rounds
## pair the remaining division matchups (A-C / B-D, A-D / B-C), so every team plays 8 division
## games, one game against each other division, and has exactly one bye in 12 weeks.
## Cross-division opponents are shuffled (rivalries don't shape the schedule). Week order is shuffled per league seed + year.
static func _build_division_schedule(s: Season) -> void:
	var srng := RandomNumberGenerator.new()
	srng.seed = Season._mix([s.league.league_seed, s.year, 0x5C4E])
	var divs := s.divisions()
	var members := {}
	for d in divs:
		var ts: Array = s.division_teams(d)
		Season._shuffle(ts, srng)
		members[d] = ts
	var pairings: Array = [[[0, 1], [2, 3]], [[0, 2], [1, 3]], [[0, 3], [1, 2]]]
	Season._shuffle(pairings, srng)
	var rounds: Array = []  # each: {pairs: [[home, away]], byes: []}
	var div_rounds := _division_round_robins(divs, members)
	_add_division_rounds(rounds, divs, div_rounds, pairings[0], srng)
	_add_cross_division_rounds(rounds, divs, members, pairings, srng)
	Season._shuffle(rounds, srng)
	for w in rounds.size():
		var wk: Array = []
		var pairs: Array = rounds[w]["pairs"]
		for k in pairs.size():
			var m := ScheduledMatch.new()
			m.week = w + 1
			m.stage = Season.STAGE_REGULAR
			m.home = pairs[k][0]
			m.away = pairs[k][1]
			m.match_seed = s._match_seed(w + 1, k)
			wk.append(m)
		s.schedule.append(wk)
		s._byes.append(rounds[w]["byes"])


## Division round robin, circle method on 5 + a dummy slot: division -> Array of {pairs, sitting}. Draws no random numbers.
static func _division_round_robins(divs: Array, members: Dictionary) -> Dictionary:
	var div_rounds := {}  # div -> Array of {pairs, sitting}
	for d in divs:
		var order: Array = members[d].duplicate()
		order.append(null)
		var n := order.size()
		var legs: Array = []
		for r in n - 1:
			var pairs: Array = []
			var sitting: Team = null
			for i in n / 2:
				var a: Team = order[i]
				var b: Team = order[n - 1 - i]
				if a == null or b == null:
					sitting = b if a == null else a
					continue
				pairs.append([a, b] if (r + i) % 2 == 0 else [b, a])
			legs.append({"pairs": pairs, "sitting": sitting})
			order.insert(1, order.pop_back())
		div_rounds[d] = legs
	return div_rounds


## The ten within-division rounds (two legs of five): leg one adds the cross-division game of the teams sitting out, leg two gives
## them their bye.
static func _add_division_rounds(rounds: Array, divs: Array, div_rounds: Dictionary, bye_pairing: Array, srng: RandomNumberGenerator) -> void:
	for leg in 2:
		for r in 5:
			var pairs: Array = []
			var byes: Array = []
			var sitting := {}
			for d in divs:
				var rd: Dictionary = div_rounds[d][r]
				for p in rd["pairs"]:
					pairs.append(p if leg == 0 else [p[1], p[0]])
				sitting[d] = rd["sitting"]
			if leg == 0:
				for dp in bye_pairing:
					var a: Team = sitting[divs[dp[0]]]
					var b: Team = sitting[divs[dp[1]]]
					pairs.append([a, b] if srng.randf() < 0.5 else [b, a])
			else:
				for d in divs:
					byes.append(sitting[d])
			rounds.append({"pairs": pairs, "byes": byes})


## The two full rounds that pair the remaining division matchups (pairings 1 and 2).
static func _add_cross_division_rounds(rounds: Array, divs: Array, members: Dictionary, pairings: Array, srng: RandomNumberGenerator) -> void:
	for k in [1, 2]:
		var pairs: Array = []
		for dp in pairings[k]:
			var a_list: Array = members[divs[dp[0]]]
			var b_list: Array = members[divs[dp[1]]].duplicate()
			Season._shuffle(b_list, srng)
			for i in a_list.size():
				pairs.append([a_list[i], b_list[i]] if srng.randf() < 0.5 else [b_list[i], a_list[i]])
		rounds.append({"pairs": pairs, "byes": []})


## Single-division fixture: circle-method round robin (dummy BYE slot for odd counts); second
## half mirrors the first with home/away swapped. Team order shuffled per league seed + year.
static func _build_round_robin(s: Season) -> void:
	var order: Array = s.league.teams.duplicate()
	var srng := RandomNumberGenerator.new()
	srng.seed = Season._mix([s.league.league_seed, s.year, 0x5C4E])
	for i in range(order.size() - 1, 0, -1):
		var j := srng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	if order.size() % 2 == 1:
		order.append(null)
	var n := order.size()
	var half_weeks := n - 1
	var first_half: Array = []  # Array of Array[[home, away]]
	var first_byes: Array = []
	for r in half_weeks:
		var pairs: Array = []
		var bye: Team = null
		for i in n / 2:
			var a: Team = order[i]
			var b: Team = order[n - 1 - i]
			if a == null or b == null:
				bye = b if a == null else a
				continue
			# Alternate home/away by round (and flip the anchor pairing) to balance venues.
			if (r + i) % 2 == 0:
				pairs.append([a, b])
			else:
				pairs.append([b, a])
		first_half.append(pairs)
		first_byes.append([bye] if bye != null else [])
		# Rotate all but the first slot.
		var last = order.pop_back()
		order.insert(1, last)
	var rounds_needed := s.regular_weeks
	var w := 0
	while w < rounds_needed:
		var leg := w / half_weeks
		var idx := w % half_weeks
		var wk: Array = []
		var pairs: Array = first_half[idx]
		for k in pairs.size():
			var m := ScheduledMatch.new()
			m.week = w + 1
			m.stage = Season.STAGE_REGULAR
			var p: Array = pairs[k]
			m.home = p[0] if leg % 2 == 0 else p[1]
			m.away = p[1] if leg % 2 == 0 else p[0]
			m.match_seed = s._match_seed(w + 1, k)
			wk.append(m)
		s.schedule.append(wk)
		s._byes.append(first_byes[idx])
		w += 1
