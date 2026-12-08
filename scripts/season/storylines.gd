class_name Storylines
extends RefCounted
## The season-long narrative layer (issue #104). A story is a small state machine over real league
## state: it is seeded (at season start) or triggered (by what the club and its players are doing),
## moves through stages as the season plays out, and ends. Stories only read state the game already
## keeps (rivalries, schedule, results, contracts, trust); a story can wait on a player decision
## (see StoryDefs), and the effects of a choice are applied by choose() and, when the story ends,
## by _finish().
##
## Kinds:
##   RIVALRY_RUN         arc: your hottest rival, decided over the regular-season meetings.
##   ROOKIE_RISE         arc: your best young prospect, decided by how many matches he starts.
##   REVENGE_GAME        spotlight: one match, a player facing his old club.
##   CONTRACT_STANDOFF   conditional: a star in his final contract year with low trust.
## Each story is a plain Dictionary so the generic save serializer handles it. Common keys: id,
## kind, year, team (user abbrev), title, stage, status, ended_week, choice (&"" until decided),
## open (a decision is waiting), applied (effect lines for the story page). Per kind: rival, total,
## results (Rivalry Run); soldier (id), name, age, dev, need, started, played, total (Rookie's Rise);
## soldier, name, rival, start_week (the spotlight and conditional stories).

const RIVALRY_RUN := &"rivalry_run"
const ROOKIE_RISE := &"rookie_rise"
const REVENGE_GAME := &"revenge_game"
const CONTRACT_STANDOFF := &"contract_standoff"
const CINDERELLA := &"cinderella"
const DERBY_WEEK := &"derby_week"
const BENCH_GRUMBLE := &"bench_grumble"
const LAST_RIDE := &"last_ride"
const STATEMENT_GAME := &"statement_game"
const PRESS_STORM := &"press_storm"
const TITLE_CHASE := &"title_chase"
const MUST_WIN := &"must_win"
const COMEBACK_TRAIL := &"comeback_trail"
const BROMANCE := &"bromance"
const LOCKER_RIFT := &"locker_rift"
const MILESTONE_CHASE := &"milestone_chase"
const BANNER_NIGHT := &"banner_night"
const POACHING_RUMOR := &"poaching_rumor"
const HOT_SEAT := &"hot_seat"
const PROMISE_DUE := &"promise_due"

## How many stories may run at once, and how many of them may be arcs.
const MAX_ACTIVE := 3
const MAX_ARCS := 2
const ARCS: Array[StringName] = [RIVALRY_RUN, ROOKIE_RISE, CINDERELLA, LAST_RIDE, TITLE_CHASE, HOT_SEAT]
const SPOTLIGHTS: Array[StringName] = [REVENGE_GAME, DERBY_WEEK, STATEMENT_GAME, MUST_WIN, MILESTONE_CHASE, BANNER_NIGHT]

const STAGE_SETUP := 0
const STAGE_ESCALATION := 1
const STAGE_SHOWDOWN := 2
const STAGE_RESOLVED := 3
const STAGE_NAMES: Array[String] = ["Setup", "Escalation", "Showdown", "Resolved"]

const STATUS_ACTIVE := &"active"
const STATUS_WON := &"won"
const STATUS_LOST := &"lost"
const STATUS_SPLIT := &"split"
## The story fell through (the player left, was not in the lineup...): no effects.
const STATUS_FIZZLED := &"fizzled"

const MAX_FINISHED := 60

## Rookie's Rise: who counts as a prospect, and the share of matches he must start.
const ROOKIE_MAX_AGE := 23
const ROOKIE_MIN_DEV := 3
const ROOKIE_START_SHARE := 0.75
## Revenge Game: a starter good enough to make a story of.
const REVENGE_MIN_OVR := 70
## Contract Standoff: the player is one of the club's best, trust is at or below this, and the story
## starts no earlier than this week.
const STANDOFF_TOP := 3
const STANDOFF_TRUST := 55.0
const STANDOFF_FROM_WEEK := 3
## Weeks the standoff decision stays open (counting the week it starts).
const STANDOFF_WINDOW := 2
## Trust at or above this settles a standoff; below STANDOFF_LOST_TRUST it is lost; in between it is
## left unresolved (no effects).
const STANDOFF_WON_TRUST := 62.0
const STANDOFF_LOST_TRUST := 30.0

## Cinderella: a club ranked in the bottom third by team OVR; "wins" means a .500+ record.
const CINDERELLA_FROM_RANK := 14
## Bench Grumble: a healthy bench player this unhappy, from this week; the window is two weeks.
const GRUMBLE_MORALE := 55.0
const GRUMBLE_FROM_WEEK := 2
const GRUMBLE_WINDOW := 2
## Veteran's Last Ride: a starter this old on an expiring deal; the tour needs this share of starts.
const RIDE_MIN_AGE := 33
const RIDE_START_SHARE := 0.75
## Statement Game: the opponent's team OVR is at least this far above yours.
const STATEMENT_GAP := 4
## Press Storm: this many losses in a row; the window is two matches.
const STORM_LOSSES := 3
const STORM_WINDOW := 2
## Title Chase: a club ranked this high by team OVR; it is won by a top-4 finish.
const TITLE_TOP_RANK := 4
const TITLE_FINISH := 4
## Must-Win: the last two regular-season weeks, with the club this close to the playoff line.
const MUST_WEEKS := 2
const MUST_BUBBLE := 2
## Comeback Trail: a top-5 player back from at least this many weeks out; the window is two matches.
const COMEBACK_MIN_WEEKS := 3
const COMEBACK_STAR_RANK := 5
const COMEBACK_WINDOW := 2
## Bromance: a pair of teammates this close (Relationships "Trusted"); it runs for three matches and is
## won when both start together in at least two of them.
const BROMANCE_POINTS := 50.0
const BROMANCE_WINDOW := 3
const BROMANCE_NEED := 2
## Locker Room Rift: a content starter and a bench player this unhappy who barely know each other.
const RIFT_STARTER_MORALE := 80.0
const RIFT_BENCH_MORALE := 55.0
const RIFT_MAX_POINTS := 20.0
const RIFT_WINDOW := 2
## Milestone Chase: a starter one match short of a career total that is a multiple of this.
const MILESTONE_STEP := 50
## Poaching Rumor: one of the user's top players this unhappy (but not yet in a contract standoff) is
## linked with a rival; it is won if trust is still at least POACH_KEEP two weeks later.
const POACH_TOP := 3
const POACH_TRUST := 58.0
const POACH_KEEP := 55.0
const POACH_FROM_WEEK := 3
const POACH_WINDOW := 2
## Hot Seat: the club missed the playoffs with a win share below this last season; it is won by making
## the playoff field this season.
const SEAT_MAX_WIN_SHARE := 0.5
## Promise Kept or Broken: a promised starter who has been in the club's matches at least this long and
## is behind the pace the promise needs (Soldier.PROMISE_SHARE). Honouring it means starting them in
## PROMISE_NEED of the next PROMISE_WINDOW matches.
const PROMISE_MIN_GAMES := 3
const PROMISE_WINDOW := 3
const PROMISE_NEED := 2

var active: Array = []
var finished: Array = []
var next_id := 1
## "kind:year" -> true: spotlight and conditional stories that already ran this season.
var fired: Dictionary = {}
## Longest injury seen on each of the user's players (soldier id -> weeks), for Comeback Trail.
var injured_seen: Dictionary = {}
## Beats that happened in the most recent seed / week: [{story, kind, headline, body}]. The newsroom
## reads these once for the issue it is writing; the league wire gets them as items.
var last_beats: Array = []
## Beats made between weeks (a story that starts when the week opens), shown in the next issue.
var carry: Array = []


# --- lifecycle -------------------------------------------------------------------------------

## Season start (after the schedule is built): closes last season's loose ends, then seeds arcs.
func begin_season(season: Season) -> void:
	last_beats = []
	carry = []
	for st in active.duplicate():
		_end(st, _verdict(st) if st["kind"] == RIVALRY_RUN else STATUS_FIZZLED, season.week)
	var user := season.user_team()
	if user == null:
		return
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS:
		var rival := _pick_rival(season, user)
		if rival != null:
			var st := _new_rivalry_run(season, user, rival)
			active.append(st)
			last_beats.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS and _is_contender(season, user):
		var st := _new_title_chase(season, user)
		active.append(st)
		last_beats.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS and _bad_last_year(season, user):
		var st := _new_hot_seat(season, user)
		active.append(st)
		last_beats.append(_beat(st, "seed", season))
	# An underdog club's story takes a slot before the prospect does.
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS and _is_underdog(season, user):
		var st := _new_cinderella(season, user)
		active.append(st)
		last_beats.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS:
		var rookie := _pick_rookie(user)
		if rookie != null:
			var st := _new_rookie_rise(season, user, rookie)
			active.append(st)
			last_beats.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and _arc_count() < MAX_ARCS:
		var vet := _pick_veteran(user)
		if vet != null:
			var st := _new_last_ride(season, user, vet)
			active.append(st)
			last_beats.append(_beat(st, "seed", season))
	_publish(season, "Preseason", last_beats)


## Before a week is played: stories that start when the week opens (a spotlight match, a standoff).
func prepare_week(season: Season) -> void:
	if season.phase != Season.PHASE_REGULAR or season.preseason_camp or season.week > season.regular_weeks:
		return
	var user := season.user_team()
	if user == null:
		return
	var made: Array = []
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [REVENGE_GAME, season.year]):
		var st := _try_revenge_game(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [CONTRACT_STANDOFF, season.year]):
		var st := _try_standoff(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not _has_spotlight() and not fired.has("%s:%d" % [DERBY_WEEK, season.year]):
		var st := _try_derby(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not _has_spotlight() and not fired.has("%s:%d" % [STATEMENT_GAME, season.year]):
		var st := _try_statement(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [PRESS_STORM, season.year]):
		var st := _try_storm(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not _has_spotlight() and not fired.has("%s:%d" % [MUST_WIN, season.year]):
		var st := _try_must_win(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [COMEBACK_TRAIL, season.year]):
		var st := _try_comeback(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not _has_spotlight() and not fired.has("%s:%d" % [MILESTONE_CHASE, season.year]):
		var st := _try_milestone(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [BROMANCE, season.year]):
		var st := _try_bromance(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [LOCKER_RIFT, season.year]):
		var st := _try_rift(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not _has_spotlight() and not fired.has("%s:%d" % [BANNER_NIGHT, season.year]):
		var st := _try_banner(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [POACHING_RUMOR, season.year]):
		var st := _try_poaching(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [PROMISE_DUE, season.year]):
		var st := _try_promise(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if active.size() < MAX_ACTIVE and not fired.has("%s:%d" % [BENCH_GRUMBLE, season.year]):
		var st := _try_grumble(season, user)
		if not st.is_empty():
			made.append(_beat(st, "seed", season))
	if not made.is_empty():
		carry.append_array(made)
		_publish(season, season.week_label(season.week), made)


## After a week is played: advances every active story and posts the beats.
func week(season: Season, played: Array, wk: int) -> void:
	last_beats = carry
	carry = []
	for st in active.duplicate():
		match st["kind"]:
			RIVALRY_RUN:
				_week_rivalry_run(season, st, played, wk)
			ROOKIE_RISE:
				_week_rookie_rise(season, st, played, wk)
			REVENGE_GAME:
				_week_revenge_game(season, st, played, wk)
			CONTRACT_STANDOFF:
				_week_standoff(season, st, wk)
			CINDERELLA:
				_week_cinderella(season, st, played, wk)
			DERBY_WEEK:
				_week_derby(season, st, played, wk)
			BENCH_GRUMBLE:
				_week_grumble(season, st, played, wk)
			LAST_RIDE:
				_week_last_ride(season, st, played, wk)
			STATEMENT_GAME:
				_week_statement(season, st, played, wk)
			PRESS_STORM:
				_week_storm(season, st, played, wk)
			TITLE_CHASE:
				_week_title_chase(season, st, played, wk)
			MUST_WIN:
				_week_derby(season, st, played, wk)
			COMEBACK_TRAIL:
				_week_comeback(season, st, played, wk)
			BROMANCE:
				_week_bromance(season, st, played, wk)
			LOCKER_RIFT:
				_week_rift(season, st, played, wk)
			MILESTONE_CHASE:
				_week_milestone(season, st, played, wk)
			BANNER_NIGHT:
				_week_derby(season, st, played, wk)
			POACHING_RUMOR:
				_week_poaching(season, st, wk)
			HOT_SEAT:
				_week_hot_seat(season, st, played, wk)
			PROMISE_DUE:
				_week_promise(season, st, played, wk)
	_note_injuries(season)
	_publish(season, season.week_label(wk), last_beats.filter(func(b): return not b.get("published", false)))


# --- queries ---------------------------------------------------------------------------------

func stage_name(st: Dictionary) -> String:
	return STAGE_NAMES[clampi(int(st["stage"]), 0, STAGE_NAMES.size() - 1)]


func is_arc(kind: StringName) -> bool:
	return ARCS.has(kind)


func _has_spotlight() -> bool:
	return active.any(func(st): return SPOTLIGHTS.has(st["kind"]))


func _arc_count() -> int:
	return active.filter(func(st): return ARCS.has(st["kind"])).size()


## "2-1" style tally from the user's side: meetings won - meetings lost.
static func tally(st: Dictionary) -> String:
	var w := 0
	for r in st["results"]:
		if r["won"]:
			w += 1
	return "%d-%d" % [w, st["results"].size() - w]


## One-line status for the story list.
func status_line(st: Dictionary, season: Season) -> String:
	var name := String(st.get("name", ""))
	var verdict := String(st["status"])
	match st["kind"]:
		RIVALRY_RUN:
			var rival := season.league.team_by_abbrev(st["rival"])
			var rn := rival.nickname if rival != null else String(st["rival"])
			if st["status"] != STATUS_ACTIVE:
				match st["status"]:
					STATUS_WON:
						return "Won the series %s vs the %s" % [tally(st), rn]
					STATUS_LOST:
						return "Lost the series %s vs the %s" % [tally(st), rn]
					_:
						return "Split the series %s vs the %s" % [tally(st), rn]
			if st["results"].is_empty():
				return "%d meetings vs the %s still to come" % [st["total"], rn]
			return "Series %s vs the %s  -  %d of %d played" % [tally(st), rn, st["results"].size(), st["total"]]
		ROOKIE_RISE:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s  -  started %d of %d" % [name, verdict.capitalize(), st["started"], st["played"]]
			return "%s: started %d of %d  -  needs %d" % [name, st["started"], st["played"], st["need"]]
		REVENGE_GAME:
			var opp := season.league.team_by_abbrev(st["rival"])
			var on := opp.nickname if opp != null else String(st["rival"])
			if st["status"] != STATUS_ACTIVE:
				return "%s vs the %s: %s" % [name, on, verdict.capitalize()]
			return "%s faces an old club, the %s: %s" % [name, on, season.week_label(st["start_week"])]
		CONTRACT_STANDOFF:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s" % [name, verdict.capitalize()]
			var s := find_soldier(season, st)
			return "%s  -  trust %s" % [name, Soldier.trust_label(s.trust) if s != null else "?"]
		CINDERELLA:
			if st["status"] != STATUS_ACTIVE:
				return "Underdog run: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
			return "Underdog run: %d-%d  -  needs %d wins" % [st["wins"], st["played"] - st["wins"], st["need"]]
		DERBY_WEEK:
			var dopp := season.league.team_by_abbrev(st["rival"])
			var don := dopp.nickname if dopp != null else String(st["rival"])
			if st["status"] != STATUS_ACTIVE:
				return "Derby vs the %s: %s" % [don, verdict.capitalize()]
			return "Derby vs the %s: %s" % [don, season.week_label(st["start_week"])]
		LAST_RIDE:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s  -  started %d of %d" % [name, verdict.capitalize(), st["started"], st["played"]]
			return "%s: started %d of %d  -  needs %d" % [name, st["started"], st["played"], st["need"]]
		STATEMENT_GAME:
			var sopp := season.league.team_by_abbrev(st["rival"])
			var son := sopp.nickname if sopp != null else String(st["rival"])
			if st["status"] != STATUS_ACTIVE:
				return "Statement game vs the %s: %s" % [son, verdict.capitalize()]
			return "Statement game vs the %s: %s" % [son, season.week_label(st["start_week"])]
		PRESS_STORM:
			if st["status"] != STATUS_ACTIVE:
				return "Press storm: %s" % verdict.capitalize()
			return "Press storm after %d straight losses" % st["streak"]
		TITLE_CHASE:
			if st["status"] != STATUS_ACTIVE:
				return "Title chase: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
			return "Title chase: %d-%d  -  needs a top-%d finish" % [st["wins"], st["played"] - st["wins"], TITLE_FINISH]
		MUST_WIN:
			var mopp := season.league.team_by_abbrev(st["rival"])
			var mon := mopp.nickname if mopp != null else String(st["rival"])
			if st["status"] != STATUS_ACTIVE:
				return "Must-win vs the %s: %s" % [mon, verdict.capitalize()]
			return "Must-win vs the %s: %s" % [mon, season.week_label(st["start_week"])]
		COMEBACK_TRAIL:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s" % [name, verdict.capitalize()]
			return "%s is back from injury" % name
		BROMANCE:
			if st["status"] != STATUS_ACTIVE:
				return "%s and %s: %s" % [name, st["partner_name"], verdict.capitalize()]
			return "%s and %s  -  together %d of %d" % [name, st["partner_name"], st["together"], st["played"]]
		LOCKER_RIFT:
			if st["status"] != STATUS_ACTIVE:
				return "%s and %s: %s" % [name, st["partner_name"], verdict.capitalize()]
			var rs := find_soldier(season, st)
			return "%s  -  morale %s" % [name, Soldier.morale_label(rs.morale) if rs != null else "?"]
		MILESTONE_CHASE:
			if st["status"] != STATUS_ACTIVE:
				return "%s's %dth match: %s" % [name, st["milestone"], verdict.capitalize()]
			return "%s plays match number %d: %s" % [name, st["milestone"], season.week_label(st["start_week"])]
		BANNER_NIGHT:
			if st["status"] != STATUS_ACTIVE:
				return "Banner night for %s: %s" % [name, verdict.capitalize()]
			return "Banner night for %s: %s" % [name, season.week_label(st["start_week"])]
		POACHING_RUMOR:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s" % [name, verdict.capitalize()]
			var ps := find_soldier(season, st)
			return "%s  -  trust %s" % [name, Soldier.trust_label(ps.trust) if ps != null else "?"]
		HOT_SEAT:
			if st["status"] != STATUS_ACTIVE:
				return "Hot seat: %s  -  %d-%d" % [verdict.capitalize(), st["wins"], st["played"] - st["wins"]]
			return "Hot seat: %d-%d  -  needs a playoff berth" % [st["wins"], st["played"] - st["wins"]]
		PROMISE_DUE:
			if st["status"] != STATUS_ACTIVE:
				return "%s's promise: %s" % [name, verdict.capitalize()]
			return "%s's promise: started %d of %d  -  needs %d" % [name, st["pstarted"], st["pgames"], st["pneed"]]
		BENCH_GRUMBLE:
			if st["status"] != STATUS_ACTIVE:
				return "%s: %s" % [name, verdict.capitalize()]
			var gs := find_soldier(season, st)
			return "%s  -  morale %s" % [name, Soldier.morale_label(gs.morale) if gs != null else "?"]
	return ""


## All of a season's finished stories, newest first.
func finished_in(year: int) -> Array:
	return finished.filter(func(st): return int(st["year"]) == year)


## Every story of a season, finished or still running, in the order they began.
func all_in(year: int) -> Array:
	var out: Array = finished_in(year)
	out.append_array(active.filter(func(st): return int(st["year"]) == year))
	out.sort_custom(func(a: Dictionary, b: Dictionary): return int(a["id"]) < int(b["id"]))
	return out


## The season in numbers: how many stories ended each way, and what they earned in total.
## {count, won, lost, split, fizzled, open, buzz, sp}
func season_totals(year: int) -> Dictionary:
	var t := {"count": 0, "won": 0, "lost": 0, "split": 0, "fizzled": 0, "open": 0, "buzz": 0.0, "sp": 0}
	for st: Dictionary in all_in(year):
		t["count"] += 1
		match st["status"]:
			STATUS_WON:
				t["won"] += 1
			STATUS_LOST:
				t["lost"] += 1
			STATUS_SPLIT:
				t["split"] += 1
			STATUS_FIZZLED:
				t["fizzled"] += 1
			_:
				t["open"] += 1
		var e: Dictionary = st.get("earned", {})
		t["buzz"] += float(e.get("buzz", 0.0))
		t["sp"] += int(e.get("sp", 0))
	return t


## Seasons that have any story on file, newest first.
func years_on_file() -> Array:
	var seen := {}
	for st in finished + active:
		seen[int(st["year"])] = true
	var out: Array = seen.keys()
	out.sort()
	out.reverse()
	return out


## A decision is open while the story is active, nothing has been picked and its window has not
## closed. Past that point the story plays out on its own (StoryDefs.STAY).
static func decision_open(st: Dictionary) -> bool:
	return st["status"] == STATUS_ACTIVE and st["choice"] == &"" and bool(st.get("open", st.get("results", []).is_empty()))


## Stories that are waiting on the player.
func pending_decisions() -> Array:
	return active.filter(func(st): return decision_open(st))


## The featured player, if he is still with the user's club (roster or Green Team).
static func find_soldier(season: Season, st: Dictionary) -> Soldier:
	var id := int(st.get("soldier", 0))
	if id == 0:
		return null
	var user := season.league.team_by_abbrev(st["team"])
	if user == null:
		return null
	for s in user.roster:
		if s.id == id:
			return s
	for s in user.green_team:
		if s.id == id:
			return s
	return null


# --- choices and effects ---------------------------------------------------------------------

## The featured player's partner (a teammate, in stories that involve two players), if still with the club.
static func find_partner(season: Season, st: Dictionary) -> Soldier:
	var id := int(st.get("partner", 0))
	var user := season.league.team_by_abbrev(st["team"])
	if id == 0 or user == null:
		return null
	for s in user.roster:
		if s.id == id:
			return s
	return null


## Locks in an option for a story. Returns "" on success, else why it cannot be done.
func choose(season: Season, id: int, option: StringName) -> String:
	var st := _find(id)
	if st.is_empty() or not decision_open(st):
		return "That decision is no longer open."
	var label := ""
	for o: Dictionary in StoryDefs.decision(st)["options"]:
		if o["id"] == option:
			label = String(o["label"])
	if label == "":
		return "Unknown option."
	st["choice"] = option
	_apply(season, st, StoryDefs.now_effects(st, option), "You chose: %s" % label.to_lower())
	return ""


## Applies an effect dictionary (see StoryDefs) and records what happened on the story.
func _apply(season: Season, st: Dictionary, e: Dictionary, label: String) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	if user == null:
		return
	if e.is_empty():
		# A choice with nothing right away still goes on the record; an empty result does not.
		if label.begins_with("You chose"):
			st["applied"].append(label)
		return
	var earned: Dictionary = st.get("earned", {})
	earned["buzz"] = float(earned.get("buzz", 0.0)) + float(e.get("buzz", 0.0))
	if find_soldier(season, st) != null:
		earned["sp"] = int(earned.get("sp", 0)) + roundi(float(e.get("t_sp", 0.0)))
	st["earned"] = earned
	if e.has("heat") and st.has("rival"):
		var rival := season.league.team_by_abbrev(st["rival"])
		if rival != null:
			season.rivalries.stoke(user, rival, float(e["heat"]))
	if e.has("buzz"):
		season.market.ensure(season)
		season.market.award(season, user, season.week_label(season.week), "%s: %s" % [st["title"], label], float(e["buzz"]))
	var everyone: Array = user.roster.duplicate()
	everyone.append_array(user.green_team)
	for s in everyone:
		if e.has("morale"):
			s.add_morale(float(e["morale"]))
		if e.has("xp"):
			Progression.gain_xp(s, float(e["xp"]))
	var t := find_soldier(season, st)
	if t != null:
		if e.has("t_morale"):
			t.add_morale(float(e["t_morale"]))
		if e.has("t_xp"):
			Progression.gain_xp(t, float(e["t_xp"]))
		if e.has("t_sp"):
			t.skill_points += roundi(float(e["t_sp"]))
		if e.has("t_trust"):
			t.add_trust(float(e["t_trust"]))
		if e.has("t_request"):
			t.trade_request = true
	var pt := find_partner(season, st)
	if pt != null:
		if e.has("p_morale"):
			pt.add_morale(float(e["p_morale"]))
		if e.has("p_xp"):
			Progression.gain_xp(pt, float(e["p_xp"]))
	var who := " (roster and Green Team)" if StoryDefs.reaches_players([e]) else ""
	st["applied"].append("%s  -  %s%s" % [label, StoryDefs.effect_text(e, st), who])


## Ends a story with a verdict, applies what that verdict earns for the choice made, and writes the beat.
func _finish(season: Season, st: Dictionary, status: StringName, wk: int) -> void:
	if st["choice"] == &"":
		st["choice"] = StoryDefs.STAY
	st["open"] = false
	_end(st, status, wk)
	if status != STATUS_FIZZLED:
		_apply(season, st, StoryDefs.end_effects(st, st["choice"], status), "Result: %s" % String(status))
	last_beats.append(_beat(st, "resolve", season))


## Closes a decision window; an undecided story falls back to STAY.
func _close_window(st: Dictionary) -> void:
	st["open"] = false
	if st["choice"] == &"":
		st["choice"] = StoryDefs.STAY


func _end(st: Dictionary, status: StringName, wk: int) -> void:
	st["status"] = status
	st["stage"] = STAGE_RESOLVED
	st["ended_week"] = wk
	active.erase(st)
	finished.push_front(st)
	if finished.size() > MAX_FINISHED:
		finished.resize(MAX_FINISHED)


func _base(season: Season, kind: StringName, user: Team, title: String) -> Dictionary:
	var st := {"id": next_id, "kind": kind, "year": season.year, "team": user.abbrev, "title": title,
		"stage": STAGE_SETUP, "status": STATUS_ACTIVE, "ended_week": 0, "choice": &"", "open": true, "applied": [],
		"results": [], "start_week": season.week, "earned": {}}
	next_id += 1
	return st


# --- Rivalry Run -----------------------------------------------------------------------------

## The user's most heated rival among the clubs they play in the regular season: intensity first,
## then the more meetings, then the abbrev (so the pick is deterministic).
func _pick_rival(season: Season, user: Team) -> Team:
	var meetings := {}
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			var o := m.opponent_of(user)
			meetings[o] = int(meetings.get(o, 0)) + 1
	var best: Team = null
	var best_key := [0.0, 0, ""]
	for o: Team in meetings:
		var intensity := season.rivalries.intensity(user, o)
		if intensity <= 0.0:
			continue
		var key := [intensity, int(meetings[o]), o.abbrev]
		if best == null or key[0] > best_key[0] or (key[0] == best_key[0] and (key[1] > best_key[1] or (key[1] == best_key[1] and key[2] < best_key[2]))):
			best = o
			best_key = key
	return best


func _new_rivalry_run(season: Season, user: Team, rival: Team) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR and m.opponent_of(user) == rival:
			total += 1
	var title := season.rivalries.title(user, rival)
	if title == "":
		title = "The %s-%s Rivalry" % [user.city, rival.city]
	var st := _base(season, RIVALRY_RUN, user, title)
	st["rival"] = rival.abbrev
	st["total"] = total
	return st


func _week_rivalry_run(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var rival := season.league.team_by_abbrev(st["rival"])
	if user == null or rival == null:
		_end(st, STATUS_FIZZLED, wk)
		return
	var met := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not (m.involves(user) and m.involves(rival)):
			continue
		met = true
		st["results"].append({"week": wk, "won": m.winner() == user,
			"score": "%d-%d" % [m.games_for(user), m.games_for(rival)]})
	if not met:
		return
	_close_window(st)
	var n: int = st["results"].size()
	if n >= int(st["total"]):
		_finish(season, st, _verdict(st), wk)
	else:
		st["stage"] = STAGE_SHOWDOWN if n == int(st["total"]) - 1 else STAGE_ESCALATION
		last_beats.append(_beat(st, "showdown" if st["stage"] == STAGE_SHOWDOWN else "meeting", season))


func _verdict(st: Dictionary) -> StringName:
	var w := 0
	for r in st["results"]:
		if r["won"]:
			w += 1
	var l: int = st["results"].size() - w
	if w > l:
		return STATUS_WON
	return STATUS_LOST if l > w else STATUS_SPLIT


# --- Rookie's Rise ---------------------------------------------------------------------------

## The best young prospect: roster players first, then the Green Team; highest development, then OVR.
func _pick_rookie(user: Team) -> Soldier:
	for pool: Array in [user.roster, user.green_team]:
		var best: Soldier = null
		for s: Soldier in pool:
			if s.age > ROOKIE_MAX_AGE or s.dev < ROOKIE_MIN_DEV:
				continue
			if best == null or s.dev > best.dev or (s.dev == best.dev and s.best_ovr() > best.best_ovr()):
				best = s
		if best != null:
			return best
	return null


func _new_rookie_rise(season: Season, user: Team, s: Soldier) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			total += 1
	var st := _base(season, ROOKIE_RISE, user, "%s's Rise" % s.short_name())
	st["soldier"] = s.id
	st["name"] = s.short_name()
	st["age"] = s.age
	st["dev"] = s.dev
	st["total"] = total
	st["need"] = ceili(ROOKIE_START_SHARE * total)
	st["started"] = 0
	st["played"] = 0
	return st


func _week_rookie_rise(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var s := find_soldier(season, st)
	if s == null:
		_close_window(st)
		_end(st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.result.box.has(s.id):
			st["started"] += 1
	if not played_now:
		return
	_close_window(st)
	var n: int = st["played"]
	var total: int = st["total"]
	if n >= total:
		var verdict := STATUS_WON if (st["choice"] == StoryDefs.SLOW or st["started"] >= st["need"]) else STATUS_LOST
		_finish(season, st, verdict, wk)
	elif n * 3 >= total * 2 and st["stage"] < STAGE_SHOWDOWN:
		st["stage"] = STAGE_SHOWDOWN
		last_beats.append(_beat(st, "showdown", season))
	elif n * 3 >= total and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION
		last_beats.append(_beat(st, "meeting", season))


# --- Revenge Game ----------------------------------------------------------------------------

## True if the soldier has played for the club `abbrev` before (a season line there, or it let him go).
static func played_for(s: Soldier, abbrev: String) -> bool:
	if s.former_team == abbrev:
		return true
	for year in s.season_lines:
		if String(s.season_lines[year].get("team", "")) == abbrev:
			return true
	return false


func _try_revenge_game(season: Season, user: Team) -> Dictionary:
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR:
		return {}
	var opp := m.opponent_of(user)
	var best: Soldier = null
	for s: Soldier in user.starters():
		if s.best_ovr() < REVENGE_MIN_OVR or s.is_injured() or not played_for(s, opp.abbrev):
			continue
		if best == null or s.best_ovr() > best.best_ovr():
			best = s
	if best == null:
		return {}
	var st := _base(season, REVENGE_GAME, user, "%s vs the %s" % [best.short_name(), opp.nickname])
	st["soldier"] = best.id
	st["name"] = best.short_name()
	st["rival"] = opp.abbrev
	active.append(st)
	fired["%s:%d" % [REVENGE_GAME, season.year]] = true
	return st


func _week_revenge_game(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var m: ScheduledMatch = null
	for x: ScheduledMatch in played:
		if x.is_played() and x.involves(user) and x.opponent_of(user).abbrev == st["rival"]:
			m = x
	if m == null:
		# The week passed without the game (a bye): the story is over.
		if wk > int(st["start_week"]):
			_close_window(st)
			_end(st, STATUS_FIZZLED, wk)
		return
	_close_window(st)
	var s := find_soldier(season, st)
	if s == null or not m.result.box.has(s.id):
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	_finish(season, st, STATUS_WON if m.winner() == user else STATUS_LOST, wk)


# --- Contract Standoff -----------------------------------------------------------------------

func _try_standoff(season: Season, user: Team) -> Dictionary:
	if season.week < STANDOFF_FROM_WEEK:
		return {}
	var ranked: Array = user.roster.duplicate()
	ranked.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	for s: Soldier in ranked.slice(0, STANDOFF_TOP):
		if s.contract == null or s.contract.rookie or s.contract.green or s.contract.years > 1 or s.has_extension():
			continue
		if s.trust > STANDOFF_TRUST or s.trade_request:
			continue
		var st := _base(season, CONTRACT_STANDOFF, user, "%s's Contract" % s.short_name())
		st["soldier"] = s.id
		st["name"] = s.short_name()
		active.append(st)
		fired["%s:%d" % [CONTRACT_STANDOFF, season.year]] = true
		return st
	return {}


func _week_standoff(season: Season, st: Dictionary, wk: int) -> void:
	if wk >= int(st["start_week"]) + STANDOFF_WINDOW - 1:
		_close_window(st)
	var s := find_soldier(season, st)
	if s == null:
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	if s.has_extension() or (s.contract != null and s.contract.years > 1):
		_finish(season, st, STATUS_WON, wk)
		return
	if s.trade_request or s.trust < STANDOFF_LOST_TRUST:
		_finish(season, st, STATUS_LOST, wk)
		return
	if wk >= season.regular_weeks:
		_finish(season, st, STATUS_WON if s.trust >= STANDOFF_WON_TRUST else STATUS_SPLIT, wk)
		return
	if wk > int(st["start_week"]) and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION


# --- Cinderella ------------------------------------------------------------------------------

func _is_underdog(season: Season, user: Team) -> bool:
	var rank := 1
	for t: Team in season.league.teams:
		if t != user and t.team_ovr() > user.team_ovr():
			rank += 1
	return rank >= CINDERELLA_FROM_RANK


func _new_cinderella(season: Season, user: Team) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			total += 1
	var st := _base(season, CINDERELLA, user, "The %s Underdog Run" % user.nickname)
	st["total"] = total
	st["need"] = ceili(total / 2.0)
	st["wins"] = 0
	st["played"] = 0
	return st


func _week_cinderella(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.winner() == user:
			st["wins"] += 1
	if not played_now:
		return
	_close_window(st)
	var n: int = st["played"]
	var total: int = st["total"]
	if n >= total:
		_finish(season, st, STATUS_WON if st["wins"] >= st["need"] else STATUS_LOST, wk)
	elif n * 3 >= total * 2 and st["stage"] < STAGE_SHOWDOWN:
		st["stage"] = STAGE_SHOWDOWN
		last_beats.append(_beat(st, "showdown", season))
	elif n * 3 >= total and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION
		last_beats.append(_beat(st, "meeting", season))


# --- Derby Week ------------------------------------------------------------------------------

## This week's regular-season match against a division mate or a heated rival.
func _try_derby(season: Season, user: Team) -> Dictionary:
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR:
		return {}
	var opp := m.opponent_of(user)
	if season.division_of(opp) != season.division_of(user) and season.rivalries.intensity(user, opp) <= 0.0:
		return {}
	var st := _base(season, DERBY_WEEK, user, "Derby Week: %s vs %s" % [user.nickname, opp.nickname])
	st["rival"] = opp.abbrev
	active.append(st)
	fired["%s:%d" % [DERBY_WEEK, season.year]] = true
	return st


func _week_derby(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var m: ScheduledMatch = null
	for x: ScheduledMatch in played:
		if x.is_played() and x.involves(user) and x.opponent_of(user).abbrev == st["rival"]:
			m = x
	if m == null:
		if wk > int(st["start_week"]):
			_close_window(st)
			_end(st, STATUS_FIZZLED, wk)
		return
	_close_window(st)
	_finish(season, st, STATUS_WON if m.winner() == user else STATUS_LOST, wk)


# --- Bench Grumble ---------------------------------------------------------------------------

func _try_grumble(season: Season, user: Team) -> Dictionary:
	if season.week < GRUMBLE_FROM_WEEK:
		return {}
	var worst: Soldier = null
	for s: Soldier in user.bench():
		if s.is_injured() or s.trade_request or s.morale >= GRUMBLE_MORALE:
			continue
		if worst == null or s.morale < worst.morale:
			worst = s
	if worst == null:
		return {}
	var st := _base(season, BENCH_GRUMBLE, user, "%s Wants Minutes" % worst.short_name())
	st["soldier"] = worst.id
	st["name"] = worst.short_name()
	st["played"] = 0
	st["started"] = 0
	active.append(st)
	fired["%s:%d" % [BENCH_GRUMBLE, season.year]] = true
	return st


## Two matches after the story opens: a promise is kept if the player started one of them; otherwise
## the player is judged on whether morale has come back above the floor.
func _week_grumble(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var s := find_soldier(season, st)
	if s == null:
		_close_window(st)
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.result.box.has(s.id):
			st["started"] += 1
	if not played_now:
		return
	_close_window(st)
	if st["choice"] == StoryDefs.MINUTES and st["started"] > 0:
		_finish(season, st, STATUS_WON, wk)
	elif st["played"] >= GRUMBLE_WINDOW:
		var ok: bool = st["started"] > 0 or s.morale >= GRUMBLE_MORALE
		_finish(season, st, STATUS_WON if ok else STATUS_LOST, wk)


# --- Veteran's Last Ride ---------------------------------------------------------------------

func _pick_veteran(user: Team) -> Soldier:
	var best: Soldier = null
	for s: Soldier in user.starters():
		if s.age < RIDE_MIN_AGE or s.contract == null or s.contract.rookie or s.contract.green or s.contract.years > 1:
			continue
		if best == null or s.age > best.age or (s.age == best.age and s.best_ovr() > best.best_ovr()):
			best = s
	return best


func _new_last_ride(season: Season, user: Team, s: Soldier) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			total += 1
	var st := _base(season, LAST_RIDE, user, "%s's Last Ride" % s.short_name())
	st["soldier"] = s.id
	st["name"] = s.short_name()
	st["age"] = s.age
	st["total"] = total
	st["need"] = ceili(RIDE_START_SHARE * total)
	st["started"] = 0
	st["played"] = 0
	return st


func _week_last_ride(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var s := find_soldier(season, st)
	if s == null:
		_close_window(st)
		_end(st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.result.box.has(s.id):
			st["started"] += 1
	if not played_now:
		return
	_close_window(st)
	var n: int = st["played"]
	var total: int = st["total"]
	if n >= total:
		var tour_kept: bool = st["choice"] != StoryDefs.TOUR or st["started"] >= st["need"]
		_finish(season, st, STATUS_WON if tour_kept else STATUS_LOST, wk)
	elif n * 3 >= total * 2 and st["stage"] < STAGE_SHOWDOWN:
		st["stage"] = STAGE_SHOWDOWN
		last_beats.append(_beat(st, "showdown", season))
	elif n * 3 >= total and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION
		last_beats.append(_beat(st, "meeting", season))


# --- Statement Game --------------------------------------------------------------------------

## This week's regular-season match against a club clearly stronger than yours.
func _try_statement(season: Season, user: Team) -> Dictionary:
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR:
		return {}
	var opp := m.opponent_of(user)
	if opp.team_ovr() - user.team_ovr() < STATEMENT_GAP:
		return {}
	var st := _base(season, STATEMENT_GAME, user, "Statement Game: %s vs %s" % [user.nickname, opp.nickname])
	st["rival"] = opp.abbrev
	active.append(st)
	fired["%s:%d" % [STATEMENT_GAME, season.year]] = true
	return st


func _week_statement(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	_week_derby(season, st, played, wk)


# --- Press Storm -----------------------------------------------------------------------------

## Losses in a row at the end of the user's played regular-season matches.
static func losing_streak(season: Season, user: Team) -> int:
	var games: Array = season.matches_for(user).filter(func(m: ScheduledMatch): return m.is_played() and m.stage == Season.STAGE_REGULAR)
	games.sort_custom(func(a: ScheduledMatch, b: ScheduledMatch): return a.week < b.week)
	var n := 0
	for i in range(games.size() - 1, -1, -1):
		if games[i].winner() == user:
			break
		n += 1
	return n


func _try_storm(season: Season, user: Team) -> Dictionary:
	var n := losing_streak(season, user)
	if n < STORM_LOSSES:
		return {}
	var st := _base(season, PRESS_STORM, user, "The %s Press Storm" % user.nickname)
	st["streak"] = n
	st["played"] = 0
	st["wins"] = 0
	active.append(st)
	fired["%s:%d" % [PRESS_STORM, season.year]] = true
	return st


## Won if the club wins either of the next two matches; lost if it loses both.
func _week_storm(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.winner() == user:
			st["wins"] += 1
	if not played_now:
		return
	_close_window(st)
	if st["wins"] > 0:
		_finish(season, st, STATUS_WON, wk)
	elif st["played"] >= STORM_WINDOW:
		_finish(season, st, STATUS_LOST, wk)


# --- Title Chase -----------------------------------------------------------------------------

func _is_contender(season: Season, user: Team) -> bool:
	var rank := 1
	for t: Team in season.league.teams:
		if t != user and t.team_ovr() > user.team_ovr():
			rank += 1
	return rank <= TITLE_TOP_RANK


func _new_title_chase(season: Season, user: Team) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			total += 1
	var st := _base(season, TITLE_CHASE, user, "The %s Title Chase" % user.nickname)
	st["total"] = total
	st["wins"] = 0
	st["played"] = 0
	return st


## The user's place in the table (1 = top), 0 if it cannot be found.
static func table_rank(season: Season, user: Team) -> int:
	var rows := season.standings()
	for i in rows.size():
		if rows[i].team == user:
			return i + 1
	return 0


func _week_title_chase(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.winner() == user:
			st["wins"] += 1
	if not played_now:
		return
	_close_window(st)
	var n: int = st["played"]
	var total: int = st["total"]
	if n >= total:
		var rank := table_rank(season, user)
		st["rank"] = rank
		_finish(season, st, STATUS_WON if rank > 0 and rank <= TITLE_FINISH else STATUS_LOST, wk)
	elif n * 3 >= total * 2 and st["stage"] < STAGE_SHOWDOWN:
		st["stage"] = STAGE_SHOWDOWN
		last_beats.append(_beat(st, "showdown", season))
	elif n * 3 >= total and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION
		last_beats.append(_beat(st, "meeting", season))


# --- Must-Win --------------------------------------------------------------------------------

## One of the last regular-season matches, with the club on the playoff bubble.
func _try_must_win(season: Season, user: Team) -> Dictionary:
	if season.week < season.regular_weeks - MUST_WEEKS + 1:
		return {}
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR:
		return {}
	var rank := table_rank(season, user)
	if rank == 0 or absi(rank - season.playoff_teams) > MUST_BUBBLE:
		return {}
	var opp := m.opponent_of(user)
	var st := _base(season, MUST_WIN, user, "Must-Win: %s vs %s" % [user.nickname, opp.nickname])
	st["rival"] = opp.abbrev
	st["rank"] = rank
	active.append(st)
	fired["%s:%d" % [MUST_WIN, season.year]] = true
	return st


# --- Comeback Trail --------------------------------------------------------------------------

## After a week is played: remembers how long each of the user's players has been out.
func _note_injuries(season: Season) -> void:
	var user := season.user_team()
	if user == null:
		return
	for s: Soldier in user.roster:
		if s.injury_weeks > 0:
			injured_seen[s.id] = maxi(int(injured_seen.get(s.id, 0)), s.injury_weeks)


func _try_comeback(season: Season, user: Team) -> Dictionary:
	var ranked: Array = user.roster.duplicate()
	ranked.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var stars: Array = ranked.slice(0, COMEBACK_STAR_RANK)
	var pick: Soldier = null
	for s: Soldier in user.roster:
		if not injured_seen.has(s.id) or s.is_injured():
			continue
		if pick == null and int(injured_seen[s.id]) >= COMEBACK_MIN_WEEKS and stars.has(s):
			pick = s
		injured_seen.erase(s.id)
	if pick == null:
		return {}
	var st := _base(season, COMEBACK_TRAIL, user, "%s's Comeback" % pick.short_name())
	st["soldier"] = pick.id
	st["name"] = pick.short_name()
	st["played"] = 0
	active.append(st)
	fired["%s:%d" % [COMEBACK_TRAIL, season.year]] = true
	return st


## Lost the moment the player is hurt again; won after two matches with a clean bill of health.
func _week_comeback(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var s := find_soldier(season, st)
	if s == null:
		_close_window(st)
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if m.is_played() and m.stage == Season.STAGE_REGULAR and m.involves(user):
			played_now = true
			st["played"] += 1
	if not played_now:
		return
	_close_window(st)
	if s.is_injured():
		_finish(season, st, STATUS_LOST, wk)
	elif st["played"] >= COMEBACK_WINDOW:
		_finish(season, st, STATUS_WON, wk)


# --- Bromance --------------------------------------------------------------------------------

func _try_bromance(season: Season, user: Team) -> Dictionary:
	if season.week < 2:
		return {}
	var best: Dictionary = {}
	var best_pts := BROMANCE_POINTS
	var ids := {}
	for s: Soldier in user.roster:
		ids[s.id] = s
	for k: Vector2i in season.relationships.pairs:
		var pts := float(season.relationships.pairs[k].get("pts", 0.0))
		if pts >= best_pts and ids.has(k.x) and ids.has(k.y):
			best = {"a": ids[k.x], "b": ids[k.y]}
			best_pts = pts
	if best.is_empty():
		return {}
	var a: Soldier = best["a"]
	var b: Soldier = best["b"]
	if b.best_ovr() > a.best_ovr():
		var t := a
		a = b
		b = t
	var st := _base(season, BROMANCE, user, "%s and %s" % [a.short_name(), b.short_name()])
	st["soldier"] = a.id
	st["name"] = a.short_name()
	st["partner"] = b.id
	st["partner_name"] = b.short_name()
	st["played"] = 0
	st["together"] = 0
	active.append(st)
	fired["%s:%d" % [BROMANCE, season.year]] = true
	return st


func _week_bromance(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var a := find_soldier(season, st)
	var b := find_partner(season, st)
	if a == null or b == null:
		_close_window(st)
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.result.box.has(a.id) and m.result.box.has(b.id):
			st["together"] += 1
	if not played_now:
		return
	_close_window(st)
	if st["together"] >= BROMANCE_NEED:
		_finish(season, st, STATUS_WON, wk)
	elif st["played"] >= BROMANCE_WINDOW:
		_finish(season, st, STATUS_LOST, wk)


# --- Locker Room Rift ------------------------------------------------------------------------

func _try_rift(season: Season, user: Team) -> Dictionary:
	if season.week < 2:
		return {}
	var grumbling := {}
	for st in active:
		if st["kind"] == BENCH_GRUMBLE:
			grumbling[int(st["soldier"])] = true
	var best: Dictionary = {}
	for b: Soldier in user.bench():
		if b.is_injured() or b.morale > RIFT_BENCH_MORALE or grumbling.has(b.id):
			continue
		for s: Soldier in user.starters():
			if s.morale < RIFT_STARTER_MORALE or season.relationships.points(s, b) >= RIFT_MAX_POINTS:
				continue
			if best.is_empty() or b.morale < best["b"].morale:
				best = {"s": s, "b": b}
	if best.is_empty():
		return {}
	var s: Soldier = best["s"]
	var b: Soldier = best["b"]
	var st := _base(season, LOCKER_RIFT, user, "%s and %s" % [b.short_name(), s.short_name()])
	st["soldier"] = b.id
	st["name"] = b.short_name()
	st["partner"] = s.id
	st["partner_name"] = s.short_name()
	st["played"] = 0
	active.append(st)
	fired["%s:%d" % [LOCKER_RIFT, season.year]] = true
	return st


## After two matches: won if the unhappy player's morale is back above the line.
func _week_rift(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var b := find_soldier(season, st)
	if b == null or find_partner(season, st) == null:
		_close_window(st)
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if m.is_played() and m.stage == Season.STAGE_REGULAR and m.involves(user):
			played_now = true
			st["played"] += 1
	if not played_now:
		return
	_close_window(st)
	if st["played"] >= RIFT_WINDOW:
		_finish(season, st, STATUS_WON if b.morale > RIFT_BENCH_MORALE else STATUS_LOST, wk)


# --- Milestone Chase -------------------------------------------------------------------------

## A starter playing this week's match as his 50th (100th, ...) career match.
func _try_milestone(season: Season, user: Team) -> Dictionary:
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR:
		return {}
	var best: Soldier = null
	for s: Soldier in user.starters():
		var n := int(s.career.get("matches", 0))
		if s.is_injured() or n == 0 or n % MILESTONE_STEP != MILESTONE_STEP - 1:
			continue
		if best == null or n > int(best.career["matches"]):
			best = s
	if best == null:
		return {}
	var st := _base(season, MILESTONE_CHASE, user, "%s's Milestone" % best.short_name())
	st["soldier"] = best.id
	st["name"] = best.short_name()
	st["rival"] = m.opponent_of(user).abbrev
	st["milestone"] = int(best.career["matches"]) + 1
	active.append(st)
	fired["%s:%d" % [MILESTONE_CHASE, season.year]] = true
	return st


func _week_milestone(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var m: ScheduledMatch = null
	for x: ScheduledMatch in played:
		if x.is_played() and x.involves(user) and x.opponent_of(user).abbrev == st["rival"]:
			m = x
	if m == null:
		if wk > int(st["start_week"]):
			_close_window(st)
			_end(st, STATUS_FIZZLED, wk)
		return
	_close_window(st)
	var s := find_soldier(season, st)
	if s == null or not m.result.box.has(s.id):
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	_finish(season, st, STATUS_WON if m.winner() == user else STATUS_LOST, wk)


# --- Banner Night ----------------------------------------------------------------------------

## Who the club honours: callsigns retired by its fans, then Hall of Fame inductees from its own ranks.
## Returns the most recent honouree as {name, kind}, or {} if there is none.
func _honouree(season: Season, user: Team) -> Dictionary:
	var best: Dictionary = {}
	var best_year := -1
	for e: Dictionary in RetiredCallsigns.of_team(season.league, user):
		if int(e.get("year", 0)) > best_year:
			best_year = int(e.get("year", 0))
			best = {"name": String(e["callsign"]).to_upper(), "kind": "retired callsign"}
	for e: Dictionary in season.hall_of_fame:
		if e.get("club") == user and int(e.get("year", 0)) > best_year and e.get("soldier") != null:
			best_year = int(e["year"])
			best = {"name": String(e["soldier"].callsign).to_upper() if e["soldier"].callsign != "" else e["soldier"].short_name(), "kind": "Hall of Fame"}
	return best


## A home match this week, with someone to honour.
func _try_banner(season: Season, user: Team) -> Dictionary:
	var m: ScheduledMatch = null
	for x: ScheduledMatch in season.matches_for_week(season.week):
		if x.involves(user) and not x.is_played():
			m = x
	if m == null or m.stage != Season.STAGE_REGULAR or m.home != user:
		return {}
	var who := _honouree(season, user)
	if who.is_empty():
		return {}
	var st := _base(season, BANNER_NIGHT, user, "Banner Night: %s" % who["name"])
	st["name"] = who["name"]
	st["honour"] = who["kind"]
	st["rival"] = m.opponent_of(user).abbrev
	active.append(st)
	fired["%s:%d" % [BANNER_NIGHT, season.year]] = true
	return st


# --- Poaching Rumor --------------------------------------------------------------------------

func _try_poaching(season: Season, user: Team) -> Dictionary:
	if season.week < POACH_FROM_WEEK:
		return {}
	var busy := {}
	for st in active:
		if st.has("soldier"):
			busy[int(st["soldier"])] = true
	var ranked: Array = user.roster.duplicate()
	ranked.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	var pick: Soldier = null
	for s: Soldier in ranked.slice(0, POACH_TOP):
		if s.trust <= POACH_TRUST and not s.trade_request and not busy.has(s.id):
			pick = s
			break
	if pick == null:
		return {}
	# The suitor: the strongest club in the user's division (or the league, with no division mates).
	var suitor: Team = null
	for t: Team in season.league.teams:
		if t == user:
			continue
		var mate := season.division_of(t) == season.division_of(user)
		var best_mate := suitor != null and season.division_of(suitor) == season.division_of(user)
		if suitor == null or (mate and not best_mate) or (mate == best_mate and t.team_ovr() > suitor.team_ovr()):
			suitor = t
	if suitor == null:
		return {}
	var st := _base(season, POACHING_RUMOR, user, "%s and the %s" % [pick.short_name(), suitor.nickname])
	st["soldier"] = pick.id
	st["name"] = pick.short_name()
	st["rival"] = suitor.abbrev
	active.append(st)
	fired["%s:%d" % [POACHING_RUMOR, season.year]] = true
	return st


## Two weeks on: won if the player's trust has held, lost (and a possible trade request) if not.
func _week_poaching(season: Season, st: Dictionary, wk: int) -> void:
	if wk >= int(st["start_week"]) + POACH_WINDOW - 1:
		_close_window(st)
	var s := find_soldier(season, st)
	if s == null:
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	if s.trade_request or s.trust < POACH_KEEP:
		_finish(season, st, STATUS_LOST, wk)
	elif wk >= int(st["start_week"]) + POACH_WINDOW - 1:
		_finish(season, st, STATUS_WON, wk)


# --- Hot Seat --------------------------------------------------------------------------------

## Last season's table row for the user's club, or {} if there is no finished season on file.
func _last_year_row(season: Season, user: Team) -> Dictionary:
	var snap: SeasonSnapshot = null
	for h: SeasonSnapshot in season.history:
		if h.year < season.year and (snap == null or h.year > snap.year):
			snap = h
	if snap == null:
		return {}
	for row: Dictionary in snap.standings:
		if row["team"] == user:
			return row
	return {}


## True after a season with no playoffs and a losing record.
func _bad_last_year(season: Season, user: Team) -> bool:
	var row := _last_year_row(season, user)
	if row.is_empty() or int(row["seed"]) > 0:
		return false
	var games := int(row["wins"]) + int(row["losses"])
	return games > 0 and float(row["wins"]) / games < SEAT_MAX_WIN_SHARE


func _new_hot_seat(season: Season, user: Team) -> Dictionary:
	var total := 0
	for m: ScheduledMatch in season.matches_for(user):
		if m.stage == Season.STAGE_REGULAR:
			total += 1
	var row := _last_year_row(season, user)
	var st := _base(season, HOT_SEAT, user, "The %s on the Hot Seat" % user.nickname)
	st["total"] = total
	st["wins"] = 0
	st["played"] = 0
	st["last_wins"] = int(row.get("wins", 0))
	st["last_losses"] = int(row.get("losses", 0))
	return st


func _week_hot_seat(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.winner() == user:
			st["wins"] += 1
	if not played_now:
		return
	_close_window(st)
	var n: int = st["played"]
	var total: int = st["total"]
	if n >= total:
		var rank := table_rank(season, user)
		st["rank"] = rank
		_finish(season, st, STATUS_WON if rank > 0 and rank <= season.playoff_teams else STATUS_LOST, wk)
	elif n * 3 >= total * 2 and st["stage"] < STAGE_SHOWDOWN:
		st["stage"] = STAGE_SHOWDOWN
		last_beats.append(_beat(st, "showdown", season))
	elif n * 3 >= total and st["stage"] < STAGE_ESCALATION:
		st["stage"] = STAGE_ESCALATION
		last_beats.append(_beat(st, "meeting", season))


# --- Promise Kept or Broken ------------------------------------------------------------------

## A promised starter who is behind the pace the promise needs (see Soldier.promise).
func _try_promise(season: Season, user: Team) -> Dictionary:
	var pick: Soldier = null
	var pick_share := 2.0
	for s: Soldier in user.roster:
		var p: Dictionary = s.promise
		if p.is_empty() or p.get("team", "") != user.abbrev or int(p.get("year", 0)) != season.year or s.is_injured():
			continue
		var games := int(p.get("games", 0))
		if games < PROMISE_MIN_GAMES:
			continue
		var share := float(p.get("started", 0)) / games
		if share < Soldier.PROMISE_SHARE and share < pick_share:
			pick = s
			pick_share = share
	if pick == null:
		return {}
	var st := _base(season, PROMISE_DUE, user, "%s's Promise" % pick.short_name())
	st["soldier"] = pick.id
	st["name"] = pick.short_name()
	st["pgames"] = int(pick.promise["games"])
	st["pstarted"] = int(pick.promise["started"])
	st["pneed"] = PROMISE_NEED
	st["played"] = 0
	st["window_started"] = 0
	active.append(st)
	fired["%s:%d" % [PROMISE_DUE, season.year]] = true
	return st


## Won if the player starts PROMISE_NEED of the next PROMISE_WINDOW matches; lost if not.
func _week_promise(season: Season, st: Dictionary, played: Array, wk: int) -> void:
	var user := season.league.team_by_abbrev(st["team"])
	var s := find_soldier(season, st)
	if s == null:
		_close_window(st)
		_finish(season, st, STATUS_FIZZLED, wk)
		return
	var played_now := false
	for m: ScheduledMatch in played:
		if not m.is_played() or m.stage != Season.STAGE_REGULAR or not m.involves(user):
			continue
		played_now = true
		st["played"] += 1
		if m.result.box.has(s.id):
			st["window_started"] += 1
			st["pstarted"] += 1
		st["pgames"] += 1
	if not played_now:
		return
	_close_window(st)
	if st["window_started"] >= PROMISE_NEED:
		_finish(season, st, STATUS_WON, wk)
	elif st["played"] >= PROMISE_WINDOW:
		_finish(season, st, STATUS_LOST, wk)


# --- beats (the words) -----------------------------------------------------------------------

func _beat(st: Dictionary, what: String, season: Season) -> Dictionary:
	var ht := StorylineBeats.text(st, what, season)
	return {"story": st["id"], "kind": st["kind"], "headline": ht[0], "body": ht[1]}


## Puts beats on the league wire (the newsroom reads last_beats itself). A beat is only posted once.
func _publish(season: Season, when: String, beats: Array) -> void:
	for b in beats:
		if b.get("published", false):
			continue
		b["published"] = true
		var st := _find(int(b["story"]))
		var teams: Array = [st["team"]] if not st.is_empty() else []
		if not st.is_empty() and st.has("rival"):
			teams.append(st["rival"])
		season.news.add_story_item(season, when, teams, b["headline"], b["body"])


func _find(id: int) -> Dictionary:
	for st in active:
		if int(st["id"]) == id:
			return st
	for st in finished:
		if int(st["id"]) == id:
			return st
	return {}
