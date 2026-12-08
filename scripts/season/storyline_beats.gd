class_name StorylineBeats
extends RefCounted
## The words of a storyline (split out of Storylines._beat): one static builder per story kind, each returning
## [headline, body] for the beat `what` ("seed", "meeting", "showdown" or "resolve"). Pure text over the story
## Dictionary; it reads league state only to name the rival and never touches a random stream.


## Headline and body for one beat of story `st`. Unknown kinds give empty text, as before.
static func text(st: Dictionary, what: String, season: Season) -> Array:
	var user := season.league.team_by_abbrev(st["team"])
	var un := user.nickname
	var title: String = st["title"]
	var name := String(st.get("name", ""))
	match st["kind"]:
		Storylines.RIVALRY_RUN:
			return _rivalry_run(st, what, season, un, title, name)
		Storylines.ROOKIE_RISE:
			return _rookie_rise(st, what, season, un, title, name)
		Storylines.REVENGE_GAME:
			return _revenge_game(st, what, season, un, title, name)
		Storylines.CONTRACT_STANDOFF:
			return _contract_standoff(st, what, season, un, title, name)
		Storylines.CINDERELLA:
			return _cinderella(st, what, season, un, title, name)
		Storylines.DERBY_WEEK:
			return _derby_week(st, what, season, un, title, name)
		Storylines.LAST_RIDE:
			return _last_ride(st, what, season, un, title, name)
		Storylines.STATEMENT_GAME:
			return _statement_game(st, what, season, un, title, name)
		Storylines.BROMANCE:
			return _bromance(st, what, season, un, title, name)
		Storylines.LOCKER_RIFT:
			return _locker_rift(st, what, season, un, title, name)
		Storylines.MILESTONE_CHASE:
			return _milestone_chase(st, what, season, un, title, name)
		Storylines.PROMISE_DUE:
			return _promise_due(st, what, season, un, title, name)
		Storylines.HOT_SEAT:
			return _hot_seat(st, what, season, un, title, name)
		Storylines.BANNER_NIGHT:
			return _banner_night(st, what, season, un, title, name)
		Storylines.POACHING_RUMOR:
			return _poaching_rumor(st, what, season, un, title, name)
		Storylines.TITLE_CHASE:
			return _title_chase(st, what, season, un, title, name)
		Storylines.MUST_WIN:
			return _must_win(st, what, season, un, title, name)
		Storylines.COMEBACK_TRAIL:
			return _comeback_trail(st, what, season, un, title, name)
		Storylines.PRESS_STORM:
			return _press_storm(st, what, season, un, title, name)
		Storylines.BENCH_GRUMBLE:
			return _bench_grumble(st, what, season, un, title, name)
	return ["", ""]

static func _rivalry_run(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var rival := season.league.team_by_abbrev(st["rival"])
	var rn := rival.nickname
	var n: int = st["results"].size()
	var last: Dictionary = st["results"][-1] if n > 0 else {}
	match what:
		"seed":
			var plural := "meetings" if int(st["total"]) != 1 else "meeting"
			head = "%s: the %s and %s have %d %s on the calendar" % [title, un, rn, st["total"], plural]
			body = "%s is the story to watch in %s. The %s and %s meet %d time%s this regular season, and the series decides who owns the town." % [
				title, st["year"], un, rn, st["total"], "" if int(st["total"]) == 1 else "s"]
		"meeting":
			if last["won"]:
				head = "%s: the %s take round %d, %s" % [title, un, n, last["score"]]
			else:
				head = "%s: the %s hit back, %s" % [title, rn, last["score"]]
			body = "The series stands %s from the %s' side, with %d meeting%s to play." % [Storylines.tally(st), un, int(st["total"]) - n, "" if int(st["total"]) - n == 1 else "s"]
		"showdown":
			head = "%s: one meeting left, series %s" % [title, Storylines.tally(st)]
			body = "The %s and %s have played %d of %d. Next time they meet settles the series." % [un, rn, n, st["total"]]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: the %s win the series %s" % [title, un, Storylines.tally(st)]
					body = "The %s closed the %s series %s over the %s. Bragging rights are theirs until next year." % [un, title, Storylines.tally(st), rn]
				Storylines.STATUS_LOST:
					head = "%s: the %s take the series %s" % [title, rn, Storylines.tally(st)]
					body = "The %s went down %s to the %s in the %s series. The rematch next season already has a date in people's heads." % [un, Storylines.tally(st), rn, title]
				_:
					head = "%s: the series ends level at %s" % [title, Storylines.tally(st)]
					body = "Nothing settled. The %s and %s split the series, and both sides know it." % [un, rn]
	return [head, body]

static func _rookie_rise(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: the %s have a young talent to bring through" % [title, un]
			body = "%s (%d) is the %s' best young prospect and the league wants to know how much rope the club will give. Starts or patience: that call is the story of the season." % [name, st["age"], un]
		"meeting":
			head = "%s: %d of %d starts so far" % [title, st["started"], st["played"]]
			body = "%s has started %d of the %s' first %d matches. The club needs %d by the end of the season." % [name, st["started"], un, st["played"], st["need"]]
		"showdown":
			head = "%s: the final stretch" % title
			body = "%s sits on %d starts from %d matches, with %d needed. The last third of the schedule decides it." % [name, st["started"], st["played"], st["need"]]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: it worked" % title
					body = "%s finished with %d starts in %d matches. Whatever the %s were building, it is real." % [name, st["started"], st["played"], un]
				Storylines.STATUS_LOST:
					head = "%s: the starts never came" % title
					body = "%s was supposed to be given a real run and started only %d of %d. The promise of the season went unspent." % [name, st["started"], st["played"]]
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer part of the %s' plans, and the Rise ends there." % [name, un]
	return [head, body]

static func _revenge_game(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var opp := season.league.team_by_abbrev(st["rival"])
	var on := opp.nickname if opp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: homecoming of a kind" % title
			body = "%s walks into the %s' building this week as a visitor. Everyone in the room knows what this one means." % [name, on]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: %s gets the win" % [title, name]
					body = "%s beat the old club and the %s took the game. Some games are about more than the standings." % [name, un]
				Storylines.STATUS_LOST:
					head = "%s: the old club wins" % title
					body = "The %s took it, and %s walked off with nothing to show for a week of build-up." % [on, name]
				_:
					head = "%s: not this time" % title
					body = "%s did not play against the %s, and the grudge match went on without them." % [name, on]
	return [head, body]

static func _contract_standoff(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: a standoff is brewing" % title
			body = "%s is on an expiring deal and trust in the front office is running thin. Without a move from the %s, this ends in free agency or a trade request." % [name, un]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: the standoff is settled" % title
					body = "%s and the %s have found common ground. The talk of leaving has stopped, for now." % [name, un]
				Storylines.STATUS_LOST:
					head = "%s: the standoff turns sour" % title
					body = "%s and the %s never got on the same page, and the relationship is worse for it." % [name, un]
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer with the %s, and so the standoff is over." % [name, un]
	return [head, body]

static func _cinderella(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: nobody expects much from the %s" % [title, un]
			body = "The %s are projected near the bottom of the league in %s. A winning record would turn that into a story." % [un, st["year"]]
		"meeting":
			head = "%s: %d-%d so far" % [title, st["wins"], st["played"] - st["wins"]]
			body = "The %s have won %d of %d. They need %d wins from %d matches." % [un, st["wins"], st["played"], st["need"], st["total"]]
		"showdown":
			head = "%s: the final stretch" % title
			body = "The %s sit at %d-%d with %d wins needed. The last third of the season decides whether the run is real." % [un, st["wins"], st["played"] - st["wins"], st["need"]]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the underdogs deliver" % title
				body = "The %s finished %d-%d, well above where anybody had them. The league has noticed." % [un, st["wins"], st["played"] - st["wins"]]
			else:
				head = "%s: the run falls short" % title
				body = "The %s finished %d-%d. Nobody expected more, and the season ends quietly." % [un, st["wins"], st["played"] - st["wins"]]
	return [head, body]

static func _derby_week(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var dopp := season.league.team_by_abbrev(st["rival"])
	var don := dopp.nickname if dopp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: derby week" % title
			body = "The %s face the %s this week, and the whole region is talking about it." % [un, don]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s take the derby" % [title, un]
				body = "The %s beat the %s, and the town will not stop talking about it." % [un, don]
			else:
				head = "%s: the %s win the derby" % [title, don]
				body = "The %s took the bragging rights from the %s this week." % [don, un]
	return [head, body]

static func _last_ride(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: one more year for a veteran" % title
			body = "%s (%d) is in the final year of the deal and the %s have to decide how to send a veteran off. A farewell tour or a fight for every minute: that is the story." % [name, st["age"], un]
		"meeting":
			head = "%s: %d of %d starts" % [title, st["started"], st["played"]]
			body = "%s has started %d of the %s' first %d matches." % [name, st["started"], un, st["played"]]
		"showdown":
			head = "%s: the final stretch" % title
			body = "%s sits on %d starts from %d matches. The last third of the season decides how this one ends." % [name, st["started"], st["played"]]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: a proper send-off" % title
				body = "%s finished with %d starts in %d matches, and the %s got the season they wanted for a veteran." % [name, st["started"], st["played"], un]
			elif st["status"] == Storylines.STATUS_LOST:
				head = "%s: the tour that wasn't" % title
				body = "%s was promised a farewell season and started only %d of %d. The room noticed." % [name, st["started"], st["played"]]
			else:
				head = "%s: the story ends" % title
				body = "%s is no longer with the %s, and the Last Ride is over." % [name, un]
	return [head, body]

static func _statement_game(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var sopp := season.league.team_by_abbrev(st["rival"])
	var son := sopp.nickname if sopp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: a chance to make a statement" % title
			body = "The %s are big underdogs against the %s this week. A win would turn heads across the league." % [un, son]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s stun the %s" % [title, un, son]
				body = "The %s beat a stronger %s side, and the league has noticed." % [un, son]
			else:
				head = "%s: the %s hold the line" % [title, son]
				body = "The %s were beaten by the %s as expected. The statement will have to wait." % [un, son]
	return [head, body]

static func _bromance(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: an inseparable pair" % title
			body = "%s and %s have become close, and it shows on the court. Keep them together or mix things up: that is the story." % [name, st["partner_name"]]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: a partnership that works" % title
					body = "%s and %s started side by side and the %s are better for it." % [name, st["partner_name"], un]
				Storylines.STATUS_LOST:
					head = "%s: drifting apart" % title
					body = "%s and %s did not share the lineup much, and the bond is not what it was." % [name, st["partner_name"]]
				_:
					head = "%s: the story ends" % title
					body = "One of them is no longer with the %s, and the pairing is over." % un
	return [head, body]

static func _locker_rift(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: a rift in the locker room" % title
			body = "%s and %s are not on the same page, and the mood around %s is dropping." % [name, st["partner_name"], name]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: the air is clear" % title
					body = "%s is back in good spirits and the tension in the %s locker room has passed." % [name, un]
				Storylines.STATUS_LOST:
					head = "%s: the rift widens" % title
					body = "%s is still unhappy and the %s locker room knows it." % [name, un]
				_:
					head = "%s: the story ends" % title
					body = "One of them is no longer with the %s, and so the rift is over." % un
	return [head, body]

static func _milestone_chase(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var mopp := season.league.team_by_abbrev(st["rival"])
	var mon := mopp.nickname if mopp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: match number %d" % [title, st["milestone"]]
			body = "%s plays the %dth match of a career this week against the %s." % [name, st["milestone"], mon]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: a milestone and a win" % title
					body = "%s reached %d matches and the %s beat the %s to mark it." % [name, st["milestone"], un, mon]
				Storylines.STATUS_LOST:
					head = "%s: a milestone, but not the night" % title
					body = "%s reached %d matches, but the %s lost to the %s." % [name, st["milestone"], un, mon]
				_:
					head = "%s: it will have to wait" % title
					body = "%s did not play against the %s, so the milestone moves down the calendar." % [name, mon]
	return [head, body]

static func _promise_due(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: a promise comes due" % title
			body = "%s was promised a starting role and has started %d of %d. The season is moving on, and %s is keeping count." % [name, st["pstarted"], st["pgames"], name]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: the promise is kept" % title
					body = "%s got the starts the %s promised, and trust in the front office is stronger for it." % [name, un]
				Storylines.STATUS_LOST:
					head = "%s: the promise is broken" % title
					body = "%s did not get the starts, and the %s locker room knows a promise was not kept." % [name, un]
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer with the %s, and the promise is moot." % [name, un]
	return [head, body]

static func _hot_seat(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: pressure is on after a missed season" % title
			body = "The %s went %d-%d last year and missed the playoffs. Anything less than a berth this season and the questions get louder." % [un, st["last_wins"], st["last_losses"]]
		"meeting":
			head = "%s: %d-%d so far" % [title, st["wins"], st["played"] - st["wins"]]
			body = "The %s are %d-%d after %d matches, with the playoff line still the target." % [un, st["wins"], st["played"] - st["wins"], st["played"]]
		"showdown":
			head = "%s: the final stretch" % title
			body = "The %s sit at %d-%d with a third of the season to play. A playoff berth would settle the debate." % [un, st["wins"], st["played"] - st["wins"]]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the pressure lifts" % title
				body = "The %s finished %d-%d and made the playoffs. The talk about the future goes quiet." % [un, st["wins"], st["played"] - st["wins"]]
			else:
				head = "%s: another year without a berth" % title
				body = "The %s finished %d-%d and missed the playoffs again. The questions will not stop." % [un, st["wins"], st["played"] - st["wins"]]
	return [head, body]

static func _banner_night(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var bopp := season.league.team_by_abbrev(st["rival"])
	var bon := bopp.nickname if bopp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: a night to remember" % title
			body = "The %s honour %s at home this week against the %s, a %s moment for the fans." % [un, name, bon, String(st["honour"]).to_lower()]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s give the night a win" % [title, un]
				body = "The %s beat the %s on the night they honoured %s." % [un, bon, name]
			else:
				head = "%s: a night that ends flat" % title
				body = "The %s honoured %s, but lost to the %s." % [un, name, bon]
	return [head, body]

static func _poaching_rumor(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var popp := season.league.team_by_abbrev(st["rival"])
	var pon := popp.nickname if popp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: the rumours start" % title
			body = "The %s are said to be interested in %s, who has not been happy in %s lately. The %s have to decide how to respond." % [pon, name, un, un]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: the talk dies down" % title
					body = "%s is staying put and the %s rumours have gone quiet." % [name, pon]
				Storylines.STATUS_LOST:
					head = "%s: the rumours stick" % title
					body = "%s is no longer settled with the %s, and the %s are still circling." % [name, un, pon]
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer with the %s, and so the rumours are over." % [name, un]
	return [head, body]

static func _title_chase(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: the %s are title contenders" % [title, un]
			body = "The %s are among the favourites in %s. A top-%d finish would make it a real title run." % [un, st["year"], Storylines.TITLE_FINISH]
		"meeting":
			head = "%s: %d-%d so far" % [title, st["wins"], st["played"] - st["wins"]]
			body = "The %s are %d-%d after %d matches. The pressure of being favourites is starting to show." % [un, st["wins"], st["played"] - st["wins"], st["played"]]
		"showdown":
			head = "%s: the final stretch" % title
			body = "The %s sit at %d-%d with a third of the season to play. The table decides whether this is a title run." % [un, st["wins"], st["played"] - st["wins"]]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s deliver" % [title, un]
				body = "The %s finished %d-%d and in the top %d. The run is real." % [un, st["wins"], st["played"] - st["wins"], Storylines.TITLE_FINISH]
			else:
				head = "%s: the %s fall short" % [title, un]
				body = "The %s finished %d-%d and outside the top %d. The title talk ends with a whimper." % [un, st["wins"], st["played"] - st["wins"], Storylines.TITLE_FINISH]
	return [head, body]

static func _must_win(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	var mopp := season.league.team_by_abbrev(st["rival"])
	var mon := mopp.nickname if mopp != null else String(st["rival"])
	match what:
		"seed":
			head = "%s: everything on the line" % title
			body = "The %s are on the playoff bubble and the %s are next. Lose and the season is in real danger." % [un, mon]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s survive" % [title, un]
				body = "The %s beat the %s and keep their playoff hopes alive." % [un, mon]
			else:
				head = "%s: the %s stumble" % [title, un]
				body = "The %s lost to the %s, and the playoff picture just got harder." % [un, mon]
	return [head, body]

static func _comeback_trail(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: back from injury" % title
			body = "%s is cleared after a long layoff. How hard the %s push the comeback is the story." % [name, un]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: back to full strength" % title
					body = "%s came through the first matches back without a setback." % name
				Storylines.STATUS_LOST:
					head = "%s: a setback" % title
					body = "%s is hurt again, and the comeback is on hold." % name
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer with the %s, and the comeback is over." % [name, un]
	return [head, body]

static func _press_storm(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: questions after %d straight losses" % [title, st["streak"]]
			body = "The %s have lost %d in a row and the press wants answers. How the club responds sets the tone for the next few weeks." % [un, st["streak"]]
		"resolve":
			if st["status"] == Storylines.STATUS_WON:
				head = "%s: the %s stop the slide" % [title, un]
				body = "The %s got a win and the noise has quietened." % un
			else:
				head = "%s: the slide goes on" % title
				body = "The %s lost again, and the questions are getting louder." % un
	return [head, body]

static func _bench_grumble(st: Dictionary, what: String, season: Season, un: String, title: String, name: String) -> Array:
	var head := ""
	var body := ""
	match what:
		"seed":
			head = "%s: unhappy on the bench" % title
			body = "%s is not getting the minutes %s expected, and the mood in the room is starting to show." % [name, name]
		"resolve":
			match st["status"]:
				Storylines.STATUS_WON:
					head = "%s: sorted" % title
					body = "%s got a run in the lineup and the grumbling has stopped." % name
				Storylines.STATUS_LOST:
					head = "%s: still unhappy" % title
					body = "%s is no closer to the lineup, and the relationship with the %s is strained." % [name, un]
				_:
					head = "%s: the story ends" % title
					body = "%s is no longer with the %s, and so the story is over." % [name, un]
	return [head, body]
