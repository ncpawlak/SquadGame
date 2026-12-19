class_name PlayerFreeAgency
extends RefCounted
## Player mode: the undrafted player as an unsigned free agent.
##
## Undrafted, he belongs to no club and the league plays on without him. Each week he trains on his weekly plan
## (XP and study points, no matches), may work out for up to WORKOUTS clubs, and every club's interest in him moves:
## his OVR, his dev stars, a need at his role or a short roster, and how his workouts went. A club whose interest
## reaches OFFER_AT makes a Green Team offer that he accepts or declines; it expires after OFFER_WEEKS. AI clubs never
## sign him on their own (he is kept out of the league pool), so every signing is his choice.
##
## The offseason before year 2 is his last chance: still unsigned when that regular season starts, his career is
## over (he retires as Retirement.REASON_UNSIGNED). Every roll is seeded from the league seed, his id and the week.
##
## State lives in `season.player_fa` (plain values, abbrevs for clubs, so it saves as is):
## {since, weeks, interest {abbrev: float}, offers [{abbrev, salary, expires}], declined [abbrev], workouts [abbrev],
## worked [abbrev] (this week), tryouts (count), log [{year, week, text}], peak}.

const STATE := &"free_agent"
const STATE_OVER := &"career_over"

const WORKOUTS := 2
const OFFER_AT := 1.0
const OFFER_WEEKS := 3
const MAX_OFFERS := 3
## Weekly drift of interest: interest decays by DECAY, then gains BASE_GAIN x (fit + 1, 0..2) x a need multiplier plus
## a little per dev star and seeded noise. Fit is his OVR against the club's weakest Green Team soldier, per FIT_SPAN.
## So interest settles near gain / (1 - DECAY): a club offers only if he is about as good as its worst Green Teamer
## (a few points below with a need at his role, a few above without one).
const DECAY := 0.9
const FIT_SPAN := 8.0
const BASE_GAIN := 0.12
const DEV_GAIN := 0.01
const NEED_ROLE := 1.6
const NEED_SHORT := 1.4
const NEED_NONE := 0.6
const NOISE := 0.02
## A workout: a seeded roll, more likely to impress the better he fits. Impressing adds WORKOUT_GOOD, else WORKOUT_MEH.
const WORKOUT_GOOD := 0.2
const WORKOUT_MEH := 0.03
## A declined club cools off to this.
const DECLINED_TO := 0.2
const LOG_KEEP := 12


static func is_free_agent(season: Season) -> bool:
	return season.player_mode and season.player_draft_state == STATE


static func is_over(season: Season) -> bool:
	return season.player_mode and season.player_draft_state == STATE_OVER


## Puts the undrafted player on the market. Called by PlayerDraft.run instead of landing him.
static func enter(season: Season) -> void:
	season.player_fa = {"since": season.year, "weeks": 0, "interest": {}, "offers": [], "declined": [],
		"workouts": [], "worked": [], "tryouts": 0, "log": [], "peak": season.player.best_ovr()}
	for t in season.league.teams:
		season.player_fa["interest"][t.abbrev] = 0.0
	season.player_team = null
	season.player_draft_state = STATE
	season.player_fa["workouts"] = workout_clubs(season)
	_note(season, "The draft is over. You are a free agent: train, work out for clubs and wait for a call.")


## Saves from before free agency (undrafted, choosing between three offers): the class settles and he goes on the
## market. Call on load. Returns true if it changed anything.
static func normalize(season: Season) -> bool:
	if not season.player_mode or season.player_draft_state != PlayerDraft.STATE_OFFERS:
		return false
	PlayerDraft._settle(season)
	enter(season)
	return true


## The quickest way onto a roster (tests and tools): the club most interested in him offers and he signs.
static func sign_best(season: Season) -> String:
	if not is_free_agent(season):
		return "He is not a free agent."
	var fa := season.player_fa
	var best: Team = interest_rows(season)[0]["team"]
	if not _has_offer(fa, best.abbrev):
		(fa["offers"] as Array).append({"abbrev": best.abbrev, "salary": Contracts.green_salary_for(season.player), "expires": OFFER_WEEKS})
	return accept(season, best.abbrev)


## Clubs that want him in for a workout this week: those with a need at his role or a short roster first, then by
## interest; seeded tie-break. At most WORKOUTS.
static func workout_clubs(season: Season) -> Array:
	var fa := season.player_fa
	var rows: Array = []
	for t in season.league.teams:
		if (fa["declined"] as Array).has(t.abbrev) or _has_offer(fa, t.abbrev):
			continue
		var rng := _rng(season, t, 0x0B0)
		rows.append([_need(season, t) + float(fa["interest"].get(t.abbrev, 0.0)) + rng.randf() * 0.5, t.abbrev])
	rows.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	return rows.slice(0, WORKOUTS).map(func(r): return r[1])


## Works out for `abbrev` this week. Returns "" or why not.
static func work_out(season: Season, abbrev: String) -> String:
	if not is_free_agent(season):
		return "He is not a free agent."
	var fa := season.player_fa
	if not (fa["workouts"] as Array).has(abbrev):
		return "That club has not asked him in."
	if (fa["worked"] as Array).has(abbrev):
		return "He already worked out for them this week."
	var t := season.league.team_by_abbrev(abbrev)
	var rng := _rng(season, t, 0x70E)
	var good := rng.randf() < clampf(0.5 + 0.3 * _fit(season, t), 0.05, 0.9)
	fa["interest"][abbrev] = float(fa["interest"].get(abbrev, 0.0)) + (WORKOUT_GOOD if good else WORKOUT_MEH)
	(fa["worked"] as Array).append(abbrev)
	fa["tryouts"] = int(fa["tryouts"]) + 1
	_note(season, "Workout with %s: %s" % [t.name, "they liked what they saw." if good else "nothing special."])
	_make_offers(season)
	return ""


## Spends skill points on +1 to `group` (seeded, like an AI upgrade). Returns "" or why not.
static func upgrade(season: Season, group: StringName) -> String:
	if not is_free_agent(season):
		return "He is not a free agent."
	var s := season.player
	if not Progression.can_upgrade(s, group):
		return "Not enough skill points." if not Progression.is_capped(s, group) else "That group is capped."
	var rng := RandomNumberGenerator.new()
	rng.seed = Season._mix([season.league.league_seed, s.id, season.year, season.week, s.skill_points, hash(String(group))])
	Progression.upgrade_group(s, group, rng)
	return ""


## Signs with an offering club. Returns "" or why not.
static func accept(season: Season, abbrev: String) -> String:
	if not is_free_agent(season):
		return "He is not a free agent."
	var fa := season.player_fa
	var offer := _offer_from(fa, abbrev)
	if offer.is_empty():
		return "That club has no offer on the table."
	var team := season.league.team_by_abbrev(abbrev)
	var s := season.player
	s.contract = Contracts.green_contract(int(offer["salary"]), season.cap_year())
	s.draft_year = 0
	s.draft_pick = 0
	s.morale = 80.0
	s.reps = 0.0
	s.green_seasons = 0
	team.green_team.append(s)
	GreenTeam.enforce(season, team)
	season.player_team = team
	season.player_draft_state = PlayerDraft.STATE_DONE
	fa["signed"] = abbrev
	return ""


## Turns an offer down: the club cools off and does not ask again.
static func decline(season: Season, abbrev: String) -> String:
	var fa := season.player_fa
	if not is_free_agent(season) or _offer_from(fa, abbrev).is_empty():
		return "That club has no offer on the table."
	fa["offers"] = (fa["offers"] as Array).filter(func(o): return o["abbrev"] != abbrev)
	(fa["declined"] as Array).append(abbrev)
	fa["interest"][abbrev] = DECLINED_TO
	return ""


## Advances the league one step without him (a week in season, an offseason step, or the start of next season),
## then runs his week. Returns {signings} from the league step. Sets STATE_OVER when the deadline passes.
static func advance(season: Season) -> Array:
	if not is_free_agent(season):
		return []
	var p := season.player
	var was_off := season.phase == Season.PHASE_OFFSEASON
	# Every player-mode hook in the season loop assumes he has a club, and the loop assumes a user team: hide him and
	# let a fixed stand-in club play "his" team (player mode already runs that club as AI) while the league moves on.
	season.player = null
	season.player_team = season.league.teams[0]
	var out: Array = []
	if not was_off:
		out = season.sim_week()
	elif season.offseason_stage == Season.OFF_DONE:
		season.start_next_season()
	else:
		out = season.advance_offseason()
	season.player = p
	season.player_team = null
	if not was_off and season.phase == Season.PHASE_OFFSEASON:
		# The league aged when the offseason opened; he is not in it, so he ages here.
		var arng := RandomNumberGenerator.new()
		arng.seed = Season._mix([season.league.league_seed, p.id, season.year, 0xA6E])
		Aging.age_soldier(p, arng)
	if season.phase != Season.PHASE_OFFSEASON and season.year > int(season.player_fa["since"]):
		_career_over(season)
		return out
	_week(season)
	return out


## Weeks left in this season before the offseason, his last chance (-1 once the offseason is under way).
static func weeks_left(season: Season) -> int:
	if season.phase == Season.PHASE_OFFSEASON:
		return -1
	return maxi(0, season.total_weeks() - season.week + 1)


## The interest table for the hub: [{team, interest, why}], highest first.
static func interest_rows(season: Season) -> Array:
	var fa := season.player_fa
	var rows: Array = []
	for t in season.league.teams:
		var v := float(fa["interest"].get(t.abbrev, 0.0))
		rows.append({"team": t, "interest": v, "why": _why(season, t, v)})
	rows.sort_custom(func(a, b): return a["interest"] > b["interest"] if a["interest"] != b["interest"] else a["team"].id < b["team"].id)
	return rows


## Summary for the career-over screen: {tryouts, offers_declined, peak, weeks, age}.
static func summary(season: Season) -> Dictionary:
	var fa := season.player_fa
	return {"tryouts": int(fa.get("tryouts", 0)), "declined": (fa.get("declined", []) as Array).size(),
		"peak": int(fa.get("peak", season.player.best_ovr())), "weeks": int(fa.get("weeks", 0)), "age": season.player.age}


# --- internals ------------------------------------------------------------------------------------------------

## His week: training on his plan, offers expire, interest drifts, new offers, next week's workouts.
static func _week(season: Season) -> void:
	var fa := season.player_fa
	var s := season.player
	fa["weeks"] = int(fa["weeks"]) + 1
	_train(season)
	fa["peak"] = maxi(int(fa["peak"]), s.best_ovr())
	var kept: Array = []
	for o in fa["offers"]:
		o["expires"] = int(o["expires"]) - 1
		if int(o["expires"]) > 0:
			kept.append(o)
		else:
			fa["interest"][o["abbrev"]] = DECLINED_TO
			_note(season, "The %s offer expired." % season.league.team_by_abbrev(o["abbrev"]).name)
	fa["offers"] = kept
	for t in season.league.teams:
		if (fa["declined"] as Array).has(t.abbrev) or _has_offer(fa, t.abbrev):
			continue
		var rng := _rng(season, t, 0x1A7)
		var fit := clampf(_fit(season, t) + 1.0, 0.0, 2.0)
		var gain := BASE_GAIN * fit * _need(season, t) + DEV_GAIN * float(s.dev) + rng.randfn(0.0, NOISE)
		fa["interest"][t.abbrev] = clampf(float(fa["interest"].get(t.abbrev, 0.0)) * DECAY + gain, 0.0, OFFER_AT)
	_make_offers(season)
	fa["worked"] = []
	fa["workouts"] = workout_clubs(season)


## Practice and study on his weekly plan, as WeeklyPlan does for a signed player (no team outing).
static func _train(season: Season) -> void:
	var s := season.player
	var lvl := clampi(WeeklyPlan.level(s.plan, WeeklyPlan.PRACTICE), 0, WeeklyPlan.WEEK_MAX)
	Progression.gain_xp(s, WeeklyPlan.BASELINE_XP + WeeklyPlan.PRACTICE_XP[lvl])
	var st := clampi(WeeklyPlan.level(s.plan, WeeklyPlan.STUDY), 0, WeeklyPlan.WEEK_MAX)
	if WeeklyPlan.add_study(s, WeeklyPlan.STUDY_POINTS[st], season.year):
		_note(season, "Your study paid off: you are now a %s." % s.dev_text())
	s.add_morale(WeeklyPlan.SPA_MORALE[clampi(WeeklyPlan.level(s.plan, WeeklyPlan.SPA), 0, WeeklyPlan.WEEK_MAX)])


static func _make_offers(season: Season) -> void:
	var fa := season.player_fa
	for t in season.league.teams:
		if (fa["offers"] as Array).size() >= MAX_OFFERS:
			return
		if float(fa["interest"].get(t.abbrev, 0.0)) < OFFER_AT or _has_offer(fa, t.abbrev) or (fa["declined"] as Array).has(t.abbrev):
			continue
		(fa["offers"] as Array).append({"abbrev": t.abbrev, "salary": Contracts.green_salary_for(season.player), "expires": OFFER_WEEKS})
		_note(season, "The %s made you an offer." % t.name)


static func _career_over(season: Season) -> void:
	var rec := Retirement._retire(season, season.player, null, Retirement.REASON_UNSIGNED)
	season.retirements.append(rec)
	season.player_draft_state = STATE_OVER


## His OVR against `t`'s weakest Green Team soldier, per FIT_SPAN (0 = level, negative = worse). An empty Green Team
## sets no bar.
static func _fit(season: Season, t: Team) -> float:
	var bar := 999
	for g in t.green_team:
		if g != season.player:
			bar = mini(bar, g.best_ovr())
	if bar == 999:
		return 1.0
	return float(season.player.best_ovr() - bar) / FIT_SPAN


static func _need(season: Season, t: Team) -> float:
	if t.roster_count() < Team.ROSTER_SIZE:
		return NEED_SHORT
	if Draft.weakest_role(t) == int(Archetypes.role_of(season.player_archetype)):
		return NEED_ROLE
	return NEED_NONE


static func _why(season: Season, t: Team, v: float) -> String:
	var fa := season.player_fa
	if (fa["declined"] as Array).has(t.abbrev):
		return "You turned them down"
	if _has_offer(fa, t.abbrev):
		return "Offer on the table"
	if (fa["worked"] as Array).has(t.abbrev):
		return "Worked out this week"
	if _fit(season, t) < -1.0:
		return "Not at their level"
	if t.roster_count() < Team.ROSTER_SIZE:
		return "Short-handed"
	if Draft.weakest_role(t) == int(Archetypes.role_of(season.player_archetype)):
		return "Thin at your role"
	return "Watching" if v >= 0.25 else "Cold"


static func _has_offer(fa: Dictionary, abbrev: String) -> bool:
	return not _offer_from(fa, abbrev).is_empty()


static func _offer_from(fa: Dictionary, abbrev: String) -> Dictionary:
	for o in fa.get("offers", []):
		if o["abbrev"] == abbrev:
			return o
	return {}


static func _rng(season: Season, t: Team, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var step := 0
	if season.phase == Season.PHASE_OFFSEASON:
		step = hash(String(season.offseason_stage)) + season.fa_day
	rng.seed = Season._mix([season.league.league_seed, season.player.id, season.year, season.week, step, t.id, salt])
	return rng


static func _note(season: Season, text: String) -> void:
	var log: Array = season.player_fa["log"]
	log.push_front({"year": season.year, "week": season.week, "text": text})
	if log.size() > LOG_KEEP:
		log.resize(LOG_KEEP)
