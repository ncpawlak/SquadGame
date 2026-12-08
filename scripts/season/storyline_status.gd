class_name StorylineStatus
extends RefCounted
## The one-line status of a story for the story list (split out of Storylines.status_line): one static builder per story kind.
## Pure text over the story Dictionary and the season; no random numbers.


## One-line status for the story list ("" for an unknown kind).
static func line(st: Dictionary, season: Season) -> String:
	var name := String(st.get("name", ""))
	var verdict := String(st["status"])
	match st["kind"]:
		Storylines.RIVALRY_RUN:
			return _rivalry_run(st, season, name, verdict)
		Storylines.ROOKIE_RISE:
			return _rookie_rise(st, season, name, verdict)
		Storylines.REVENGE_GAME:
			return _revenge_game(st, season, name, verdict)
		Storylines.CONTRACT_STANDOFF:
			return _contract_standoff(st, season, name, verdict)
		Storylines.CINDERELLA:
			return _cinderella(st, season, name, verdict)
		Storylines.DERBY_WEEK:
			return _derby_week(st, season, name, verdict)
		Storylines.LAST_RIDE:
			return _last_ride(st, season, name, verdict)
		Storylines.STATEMENT_GAME:
			return _statement_game(st, season, name, verdict)
		Storylines.PRESS_STORM:
			return _press_storm(st, season, name, verdict)
		Storylines.TITLE_CHASE:
			return _title_chase(st, season, name, verdict)
		Storylines.MUST_WIN:
			return _must_win(st, season, name, verdict)
		Storylines.COMEBACK_TRAIL:
			return _comeback_trail(st, season, name, verdict)
		Storylines.BROMANCE:
			return _bromance(st, season, name, verdict)
		Storylines.LOCKER_RIFT:
			return _locker_rift(st, season, name, verdict)
		Storylines.MILESTONE_CHASE:
			return _milestone_chase(st, season, name, verdict)
		Storylines.BANNER_NIGHT:
			return _banner_night(st, season, name, verdict)
		Storylines.POACHING_RUMOR:
			return _poaching_rumor(st, season, name, verdict)
		Storylines.HOT_SEAT:
			return _hot_seat(st, season, name, verdict)
		Storylines.PROMISE_DUE:
			return _promise_due(st, season, name, verdict)
		Storylines.BENCH_GRUMBLE:
			return _bench_grumble(st, season, name, verdict)
	return ""

static func _rivalry_run(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	var rival := season.league.team_by_abbrev(st["rival"])
	var rn := rival.nickname if rival != null else String(st["rival"])
	if st["status"] != Storylines.STATUS_ACTIVE:
		match st["status"]:
			Storylines.STATUS_WON:
				return "Won the series %s vs the %s" % [Storylines.tally(st), rn]
			Storylines.STATUS_LOST:
				return "Lost the series %s vs the %s" % [Storylines.tally(st), rn]
			_:
				return "Split the series %s vs the %s" % [Storylines.tally(st), rn]
	if st["results"].is_empty():
		return "%d meetings vs the %s still to come" % [st["total"], rn]
	return "Series %s vs the %s  -  %d of %d played" % [Storylines.tally(st), rn, st["results"].size(), st["total"]]

static func _rookie_rise(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s  -  started %d of %d" % [name, verdict.capitalize(), st["started"], st["played"]]
	return "%s: started %d of %d  -  needs %d" % [name, st["started"], st["played"], st["need"]]

static func _revenge_game(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	var opp := season.league.team_by_abbrev(st["rival"])
	var on := opp.nickname if opp != null else String(st["rival"])
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s vs the %s: %s" % [name, on, verdict.capitalize()]
	return "%s faces an old club, the %s: %s" % [name, on, season.week_label(st["start_week"])]

static func _contract_standoff(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s" % [name, verdict.capitalize()]
	var s := Storylines.find_soldier(season, st)
	return "%s  -  trust %s" % [name, Soldier.trust_label(s.trust) if s != null else "?"]

static func _cinderella(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Underdog run: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
	return "Underdog run: %d-%d  -  needs %d wins" % [st["wins"], st["played"] - st["wins"], st["need"]]

static func _derby_week(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	var dopp := season.league.team_by_abbrev(st["rival"])
	var don := dopp.nickname if dopp != null else String(st["rival"])
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Derby vs the %s: %s" % [don, verdict.capitalize()]
	return "Derby vs the %s: %s" % [don, season.week_label(st["start_week"])]

static func _last_ride(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s  -  started %d of %d" % [name, verdict.capitalize(), st["started"], st["played"]]
	return "%s: started %d of %d  -  needs %d" % [name, st["started"], st["played"], st["need"]]

static func _statement_game(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	var sopp := season.league.team_by_abbrev(st["rival"])
	var son := sopp.nickname if sopp != null else String(st["rival"])
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Statement game vs the %s: %s" % [son, verdict.capitalize()]
	return "Statement game vs the %s: %s" % [son, season.week_label(st["start_week"])]

static func _press_storm(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Press storm: %s" % verdict.capitalize()
	return "Press storm after %d straight losses" % st["streak"]

static func _title_chase(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Title chase: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
	return "Title chase: %d-%d  -  needs a top-%d finish" % [st["wins"], st["played"] - st["wins"], Storylines.TITLE_FINISH]

static func _must_win(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	var mopp := season.league.team_by_abbrev(st["rival"])
	var mon := mopp.nickname if mopp != null else String(st["rival"])
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Must-win vs the %s: %s" % [mon, verdict.capitalize()]
	return "Must-win vs the %s: %s" % [mon, season.week_label(st["start_week"])]

static func _comeback_trail(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s" % [name, verdict.capitalize()]
	return "%s is back from injury" % name

static func _bromance(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s and %s: %s" % [name, st["partner_name"], verdict.capitalize()]
	return "%s and %s  -  together %d of %d" % [name, st["partner_name"], st["together"], st["played"]]

static func _locker_rift(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s and %s: %s" % [name, st["partner_name"], verdict.capitalize()]
	var rs := Storylines.find_soldier(season, st)
	return "%s  -  morale %s" % [name, Soldier.morale_label(rs.morale) if rs != null else "?"]

static func _milestone_chase(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s's %dth match: %s" % [name, st["milestone"], verdict.capitalize()]
	return "%s plays match number %d: %s" % [name, st["milestone"], season.week_label(st["start_week"])]

static func _banner_night(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Banner night for %s: %s" % [name, verdict.capitalize()]
	return "Banner night for %s: %s" % [name, season.week_label(st["start_week"])]

static func _poaching_rumor(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s" % [name, verdict.capitalize()]
	var ps := Storylines.find_soldier(season, st)
	return "%s  -  trust %s" % [name, Soldier.trust_label(ps.trust) if ps != null else "?"]

static func _hot_seat(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "Hot seat: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
	return "Hot seat: %d-%d  -  needs a playoff berth" % [st["wins"], st["played"] - st["wins"]]

static func _promise_due(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s's promise: %s" % [name, verdict.capitalize()]
	return "%s's promise: started %d of %d  -  needs %d" % [name, st["pstarted"], st["pgames"], st["pneed"]]

static func _bench_grumble(st: Dictionary, season: Season, name: String, verdict: String) -> String:
	if st["status"] != Storylines.STATUS_ACTIVE:
		return "%s: %s" % [name, verdict.capitalize()]
	var gs := Storylines.find_soldier(season, st)
	return "%s  -  morale %s" % [name, Soldier.morale_label(gs.morale) if gs != null else "?"]
