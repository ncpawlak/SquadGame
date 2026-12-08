class_name Season
extends RefCounted
## Franchise season loop (Madden/FIFA career style). The franchise league is the fixed 20-team
## league (League.load_fixed): four divisions of five, a 12-week regular season (home and away
## against each division rival, one game against a team from each other division, one bye),
## then an 8-team bracket - the four division winners (seeds 1-4 by record) and four wild cards
## (seeds 5-8) - 1v8, 4v5, 2v7, 3v6, quarterfinals to the final. The compact test fixture
## (`fixture_teams` > 0: one generated division, double round robin, top 4) still works.
##
## Weekly flow (sim_week): AI teams set training intensity and lineups (resting tired/injured
## soldiers; the user's injured starters are auto-replaced), every team trains at each soldier's
## intensity, the week's matches are simulated and match XP awarded, then fatigue/injuries are
## updated (Conditioning) and AI teams auto-spend skill points. Records and standings are
## derived from the played fixtures, so there is no separate record state.

const DIVISION_NAME := "Premier Division"
const TEAM_COUNT := 20
const DIVISION_WEEKS := 12
const DIVISION_PLAYOFF_TEAMS := 8
const FIXTURE_PLAYOFF_TEAMS := 4
## Tests: > 0 makes new_franchise build a generated single-division league of this many teams.
static var fixture_teams := 0
## New franchises start with made-up past seasons for their veterans (see CareerBackfill). Tests turn it off.
static var backfill_careers := true
## New franchises start with the fixed record books of RecordSeed (tests that check real data turn it off).
static var seed_records := true
const PHASE_REGULAR := &"regular"
const PHASE_PLAYOFFS := &"playoffs"
const PHASE_OFFSEASON := &"offseason"
const STAGE_REGULAR := &"regular"
const STAGE_QUARTERFINAL := &"quarterfinal"
const STAGE_SEMIFINAL := &"semifinal"
const STAGE_FINAL := &"final"
## Offseason stages: re-sign your expiring players (awards and retirements are in), then free
## agency (FA_DAYS bidding rounds), then the draft, then a roster-review week (undrafted
## prospects join free agency; get under the apron), then training camp (Camp drills), then the
## next season. Every offseason step is a "week" for XP: rostered soldiers earn
## OFFSEASON_WEEK_XP (scaled by potential), and the training-camp week pays CAMP_WEEK_XP instead.
const OFF_RESIGN := &"resign"
const OFF_FREE_AGENCY := &"free_agency"
const OFF_DRAFT := &"draft"
const OFF_REVIEW := &"review"
const OFF_CAMP := &"camp"
const OFF_DONE := &"done"
const OFFSEASON_WEEK_XP := 100.0
const CAMP_WEEK_XP := 250.0
const FA_DAYS := 3
## Roster rules: Week 1 is played with exactly Team.ROSTER_SIZE; after that a team plays with
## ROSTER_MIN..ROSTER_SIZE. Trades may push a team over the limit (or, before Week 1, down to
## Trades.MIN_ROSTER_OFFSEASON); it must be fixed before the team's next match. AI teams fix it
## at once (Trades.restructure); the user is held at the hub (user_roster_error).
const ROSTER_MIN := 8
const INITIAL_FREE_AGENTS := 18
## Only the best undrafted prospects turn pro as free agents; the rest go home.
const UNDRAFTED_TO_FA := 12
## Chance an AI team extends each final-year player it wants to keep, once at midseason.
const AI_EXTEND_CHANCE := 0.6
## AI teams only pay luxury tax to keep players this good (see _ai_salary_room).
const AI_TAX_OVR := 85

var league: League


func _init() -> void:
	Team.career_mode = false  # a fresh season starts without the career lineup rule until player_mode is set
## Per-franchise options (trade difficulty, animations, fantasy draft).
var settings := FranchiseSettings.new()
## Player mode (#100): true when the user plays one created soldier instead of running a club.
var player_mode := false:
	set(v):
		player_mode = v
		Team.career_mode = v
## The created soldier and his archetype id (see Archetypes). Null / &"" in manager mode.
var player: Soldier = null
var player_archetype: StringName = &""
## The combine (phase 2): drill scores so far, and whether it is locked in (ratings written to `player`).
var player_combine: Combine = null
var player_combine_done := false
## The player's draft (phase 3): the pre-season rookie class with him in it, his entry in it, the state (see
## PlayerDraft.STATE_*), the pick he went at (0 = undrafted) and the club he landed with.
var player_draft: Draft = null
var player_prospect: Prospect = null
var player_draft_state: StringName = &""
var player_pick := 0
var player_team: Team = null
## Player mode: one entry per match he was in the squad for (see PlayerGrade.record), and the coach's notes
## ({year, week, text}).
var player_log: Array = []
## Scratch for PlayerGrade.record: his state just before a match's XP was paid (never saved).
var player_pre: Dictionary = {}
var player_notes: Array = []
## His OVR the day he was drafted, for "since you were drafted" lines.
var player_start_ovr := 0
## Milestones reached: {id, name, year, week, seen} (see PlayerLegacy).
var player_milestones: Array = []
## Camp outing level waiting to give its morale after the season rollover (see WeeklyPlan.apply_camp_outing).
var camp_outing_level := 0
## What the player camp plan did this offseason (WeeklyPlan.apply_camp).
var camp_report: Dictionary = {}
## Regular-season length and playoff field (set from the league's shape when the franchise starts).
var regular_weeks := DIVISION_WEEKS
var playoff_teams := DIVISION_PLAYOFF_TEAMS
## Seed of every playoff team this season (Team -> 1..playoff_teams).
var playoff_seeds := {}
## Salary scale the league's contracts are on (Contracts.ECONOMY_VERSION; 0 = a pre-#41 save,
## rescaled on load by ensure_economy).
var economy_version := 0
var news := LeagueNews.new()
## The Weekly News: the user's beat writer's feature on every week and offseason step.
var newsroom := Newsroom.new()
## Stat ledger: match counts by phase, and later single-game records and streaks (issue #11).
var ledger := StatLedger.new()
var year: int = 2026:
	set(v):
		year = v
		Team.year_now = v
var week: int = 1
var phase: StringName = PHASE_REGULAR
var champion: Team = null
## Injuries from the most recent sim_week, and every injury this season.
## Each is {soldier, team, weeks, name, week, year}.
var last_injuries: Array = []
var injury_log: Array = []
## schedule[w - 1] is the Array of ScheduledMatch for regular-season week w.
var schedule: Array = []
var _stand_sig := -1
var _stand_cache: Array = []
## Semifinals (created when the regular season ends) and the final (created after the semis).
var playoff_matches: Array = []
## This year's draft class: scouted during the season, drafted in the offseason.
var draft: Draft
## Awards and potential changes, set when the final is played (null during the season).
var review: SeasonReview = null
## Every past review, oldest first (includes `review` once the season is over).
var review_history: Array = []
## One SeasonSnapshot per finished season (champion, runner-up, final table, bracket), oldest first.
var history: Array = []
## Hall of Fame members, oldest induction first (see HallOfFame).
var hall_of_fame: Array = []
## Who declined with age at the start of this season: Array of Aging.age_soldier reports.
var aging_report: Array = []
## Current offseason stage (OFF_*; "" during the season) and free-agency day (1..FA_DAYS).
var offseason_stage: StringName = &""
var fa_day := 0
## Offseason step being advanced right now (see step_label); "" otherwise.
var _step := ""
## Free-agent offers and signing history.
var fa := FreeAgency.new()
## League-wide teammate chemistry (DNA module).
var relationships := Relationships.new()
## Divisional and team-specific rivalries: heat, head-to-head records and emergent rivalries.
var rivalries := Rivalries.new()
## Season-long storylines (see Storylines).
var storylines := Storylines.new()
## Team market (a fixed rating) and the buzz that moves with results.
var market := Market.new()
## Club revenue and cash (behind the scenes: nothing in contracts or the cap reads it).
var revenue := Revenue.new()
## Club facilities (issue #38): upgrades bought with the club fund.
var facilities := Facilities.new()
var trades := Trades.new()
## Signings from the most recent resolution (free-agency day or week).
var last_signings: Array = []
## Every retirement, oldest first: Retirement.run and run_unsigned records.
var retirements: Array = []
## Every re-signing: {soldier, team, salary, years, year}.
var resign_log: Array = []
## Your re-signing talks this offseason: soldier id -> Negotiation.
var negotiations: Dictionary = {}
## Resolved starter promises: {soldier, team, year, games, started, kept, request}.
var promise_log: Array = []
## Contract-talk flashpoints for storylines: {year, when, soldier, team, kind, text}. Kinds:
## &"walked", &"insulted", &"backfired", &"keep_broken", &"keep_kept".
var talks_log: Array = []
## Expiring soldiers who left their team when free agency opened: {soldier, team, year}.
var departures: Array = []
## Green Team moves: {year, when, team, soldier, kind, other}. Kinds: &"call_up", &"send_down",
## &"cover" (injury replacement for `other`), &"cover_done", &"refused" (left instead of renewing),
## &"sign" (free agent signed straight to the Green Team).
var green_log: Array = []
## 1 once every club has a Green Team (new franchises, or old saves after ensure_green_team).
var green_version := 0
## This offseason's training camp (null until the first offseason).
var camp: Camp = null
## True while a new franchise's opening (preseason) training camp is open, before Week 1.
var preseason_camp := false
## Fantasy draft (new franchise option): the draft while it runs / after it finishes, and its state
## (&"" none, &"drafting", &"done"). `roster_set_open` is true from the end of the draft until camp closes.
var fantasy_draft: FantasyDraft = null
var fantasy_draft_state: StringName = &""
var roster_set_open := false
## Completed drafts, oldest first (the current one stays in `draft` until the next season).
var past_drafts: Array = []
## Prospect stories from the most recent sim_week.
var last_prospect_news: Array = []
## Regular-season week w -> the teams on bye (Array).
var _byes: Array = []
var _week_prepared := false
## Week key (see _week_key) of the user's last weekly training.
var user_trained_key := -1
## soldier_id -> Training report from the user's most recent weekly training.
var user_training_report := {}
var _rng := RandomNumberGenerator.new()


## With `with_camp`, the franchise opens in preseason training camp (close_preseason_camp starts Week 1).
static func new_franchise(seed_value: int, user_team_index := 0, start_year := 2026, with_camp := false) -> Season:
	var s := Season.new()
	s.year = start_year
	s.economy_version = Contracts.ECONOMY_VERSION
	var crng := RandomNumberGenerator.new()
	crng.seed = _mix([seed_value, start_year, 0xC0475])
	if fixture_teams > 0:
		s.league = League.generate(seed_value, fixture_teams)
		Contracts.assign_initial(s.league, start_year, crng)
		var roles := [Scheme.Role.FRONTMAN, Scheme.Role.CENTER, Scheme.Role.FLEX]
		for i in INITIAL_FREE_AGENTS:
			var so := PlayerGenerator.generate(crng, s.league.next_soldier_id, roles[i % roles.size()], crng.randf_range(60.0, 74.0))
			s.league.next_soldier_id += 1
			s.league.add_free_agent(so, start_year - 1)
	else:
		s.league = League.load_fixed(seed_value)
	for i in s.league.teams.size():
		s.league.teams[i].user_controlled = (i == user_team_index)
	s._configure()
	s._setup_green_team(seed_value)
	var mrng := RandomNumberGenerator.new()
	mrng.seed = _mix([seed_value, start_year, 0x307A1E])
	for so in s.league.all_soldiers():
		so.morale = mrng.randf_range(68.0, 84.0)
	var rrng := RandomNumberGenerator.new()
	rrng.seed = _mix([seed_value, start_year, 0xC4E3])
	s.relationships.seed_league(s.league, rrng)
	if backfill_careers:
		var brng := RandomNumberGenerator.new()
		brng.seed = _mix([seed_value, start_year, 0xBAC4F])
		CareerBackfill.run(s.league, start_year, brng)
	if seed_records:
		s.ledger.seed_records()
	s._begin_season()
	if s.has_divisions():
		s._apply_opening_pick_trades()
	if with_camp:
		s.camp = Camp.make(start_year - 1)
		s.preseason_camp = true
		# Scouting opens in Week 1: the first week's points arrive when camp closes.
		s.draft.scout_points = 0
	Abilities.refresh_league(s.league, start_year)
	s._stamp_log()
	return s


func _setup_green_team(seed_value: int) -> void:
	var grng := RandomNumberGenerator.new()
	grng.seed = _mix([seed_value, year, 0x6EE4])
	GreenTeam.setup_league(league, year, grng)
	green_version = 1


## Saves from before the Green Team: builds every club's Green Team (see GreenTeam.setup_league).
func ensure_green_team() -> void:
	if green_version >= 1:
		return
	_setup_green_team(league.league_seed)
	for t in league.teams:
		for so in t.green_team:
			if so.morale == 0.0:
				so.morale = 75.0


## Points new progression-history entries (Soldier.log_progress) at the current week / stage.
func _stamp_log() -> void:
	Relationships.active = relationships
	Relationships.league_now = league
	apply_stamina_setting()
	Soldier.log_year = year
	if preseason_camp:
		Soldier.log_when = "Preseason camp"
	elif phase == PHASE_OFFSEASON:
		Soldier.log_when = "Offseason"
	else:
		Soldier.log_when = week_label(week)


## Season shape from the league: divisions -> the division format, otherwise a double round robin.
func _configure() -> void:
	if has_divisions():
		regular_weeks = DIVISION_WEEKS
		playoff_teams = DIVISION_PLAYOFF_TEAMS
	else:
		var n := league.teams.size()
		regular_weeks = 2 * (n - 1 if n % 2 == 0 else n)
		playoff_teams = mini(FIXTURE_PLAYOFF_TEAMS, n)


func has_divisions() -> bool:
	return divisions().size() > 1


## Division names in display order ([DIVISION_NAME] for a single-division league).
func divisions() -> Array:
	var out: Array = []
	for d in LeagueData.DIVISIONS:
		for t in league.teams:
			if t.division == d:
				out.append(d)
				break
	return out if not out.is_empty() else [DIVISION_NAME]


func division_of(team: Team) -> String:
	return team.division if team.division != "" else DIVISION_NAME


func division_teams(div: String) -> Array:
	return league.teams.filter(func(t: Team): return division_of(t) == div)


## The division table: standings() rows of that division, in order.
func division_standings(div: String) -> Array:
	return standings().filter(func(r: StandingRow): return division_of(r.team) == div)


## Opening-day pick trades from the league's backstory (Louisville and Little Rock stockpiled picks).
func _apply_opening_pick_trades() -> void:
	for pt in LeagueData.OPENING_PICK_TRADES:
		var owner := league.team_by_abbrev(pt[3])
		if owner != null and league.team_by_abbrev(pt[2]) != null:
			trades.pick_owner["%d:%d:%s" % [year + int(pt[0]), int(pt[1]), pt[2]]] = owner


func user_team() -> Team:
	# Player mode: the user is one soldier, his club is run by the AI like every other, but it is still "his" team.
	if player_mode and player_team != null:
		return player_team
	for t in league.teams:
		if t.user_controlled:
			return t
	return null


func total_weeks() -> int:
	return regular_weeks + playoff_rounds()


## Number of knockout rounds for the playoff field (8 -> quarters, semis, final = 3).
func playoff_rounds() -> int:
	var rounds := 0
	var n := playoff_teams
	while n > 1:
		n = ceili(n / 2.0)
		rounds += 1
	return rounds


func week_label(w: int) -> String:
	if w <= regular_weeks:
		return "Week %d" % w
	var from_end := total_weeks() - w
	match from_end:
		0:
			return "Final"
		1:
			return "Semifinals"
		2:
			return "Quarterfinals"
	return "Playoffs Round %d" % (w - regular_weeks)


func stage_for_week(w: int) -> StringName:
	if w <= regular_weeks:
		return STAGE_REGULAR
	if w == total_weeks():
		return STAGE_FINAL
	return STAGE_SEMIFINAL if w == total_weeks() - 1 else STAGE_QUARTERFINAL


func matches_for_week(w: int) -> Array:
	if w >= 1 and w <= schedule.size():
		return schedule[w - 1]
	var out: Array = []
	for m in playoff_matches:
		if m.week == w:
			out.append(m)
	return out


## Teams on bye in regular-season week w (empty in the playoffs).
func bye_teams(w: int) -> Array:
	if w >= 1 and w <= _byes.size():
		return _byes[w - 1]
	return []


func is_bye(team: Team, w: int) -> bool:
	return bye_teams(w).has(team)


## The week `team` is on bye (0 = none).
func bye_week_of(team: Team) -> int:
	for w in _byes.size():
		if _byes[w].has(team):
			return w + 1
	return 0


func next_match_for(team: Team) -> ScheduledMatch:
	for m in matches_for(team):
		if not m.is_played():
			return m
	return null


func matches_for(team: Team) -> Array:
	var out: Array = []
	for wk in schedule:
		for m in wk:
			if m.involves(team):
				out.append(m)
	for m in playoff_matches:
		if m.involves(team):
			out.append(m)
	return out


func regular_matches() -> Array:
	var out: Array = []
	for wk in schedule:
		out.append_array(wk)
	return out


## What the standings depend on: the teams' divisions, the regular-season fixtures and which result each one holds.
func _standings_sig() -> int:
	var h := league.teams.size()
	for t in league.teams:
		h = (h * 31 + t.division.hash()) & 0x7fffffffffff
	for wk in schedule:
		for m in wk:
			h = (h * 1000003 + m.get_instance_id() + (m.result.get_instance_id() * 7 if m.result != null else 0)) & 0x7fffffffffff
	return h


## Memoised on _standings_sig(): the UI asks for the table a dozen times per page build (a record per team row).
## Rows are shared between callers; callers read them.
func standings() -> Array:
	var sig := _standings_sig()
	if sig != _stand_sig or _stand_cache.is_empty():
		_stand_cache = _compute_standings()
		_stand_sig = sig
	return _stand_cache.duplicate()


func _compute_standings() -> Array:
	var rows := {}
	for t in league.teams:
		var r := StandingRow.new()
		r.team = t
		rows[t] = r
	var h2h := {}  # Team -> { opponent Team -> wins }
	for t in league.teams:
		h2h[t] = {}
	var results := {}  # Team -> Array[String] "W"/"L" in chronological order
	for t in league.teams:
		results[t] = []
	for m in regular_matches():
		if not m.is_played():
			continue
		for t: Team in [m.home, m.away]:
			var row: StandingRow = rows[t]
			var opp: Team = m.opponent_of(t)
			row.games_won += m.games_for(t)
			row.games_lost += m.games_for(opp)
			row.points_for += m.points_for(t)
			row.points_against += m.points_for(opp)
			var div_game := t.division != "" and t.division == opp.division
			if m.winner() == t:
				row.wins += 1
				if div_game:
					row.div_wins += 1
				h2h[t][opp] = int(h2h[t].get(opp, 0)) + 1
				results[t].append("W")
			else:
				row.losses += 1
				if div_game:
					row.div_losses += 1
				results[t].append("L")
	for t in league.teams:
		var row: StandingRow = rows[t]
		var res: Array = results[t]
		row.last5 = "".join(PackedStringArray(res.slice(maxi(0, res.size() - 5))))
		if res.is_empty():
			row.streak = "-"
		else:
			var last: String = res[-1]
			var n := 0
			for i in range(res.size() - 1, -1, -1):
				if res[i] != last:
					break
				n += 1
			row.streak = "%s%d" % [last, n]
	# Tiebreakers: head-to-head wins among the teams tied on wins, then division record, then
	# round (game) differential, then point differential.
	var h2h_score := {}
	for t in league.teams:
		var score := 0
		var my_wins: int = rows[t].wins
		for opp in h2h[t]:
			if rows[opp].wins == my_wins:
				score += int(h2h[t][opp])
		h2h_score[t] = score
	var list: Array = rows.values()
	list.sort_custom(func(a: StandingRow, b: StandingRow) -> bool:
		if a.wins != b.wins:
			return a.wins > b.wins
		if h2h_score[a.team] != h2h_score[b.team]:
			return h2h_score[a.team] > h2h_score[b.team]
		if a.div_wins != b.div_wins:
			return a.div_wins > b.div_wins
		if a.game_diff() != b.game_diff():
			return a.game_diff() > b.game_diff()
		if a.point_diff() != b.point_diff():
			return a.point_diff() > b.point_diff()
		return a.team.id < b.team.id)
	for i in list.size():
		list[i].rank = i + 1
	return list


func record_text(team: Team) -> String:
	for r in standings():
		if r.team == team:
			return "%d-%d" % [r.wins, r.losses]
	return "0-0"


func is_regular_season_over() -> bool:
	return phase != PHASE_REGULAR


## Pre-match half of a week: closes camp, resolves FA bids, sets lineups and runs training.
## Called by `sim_week` automatically; call it early to show/watch the week's matchups first.
func prepare_week() -> void:
	if phase == PHASE_OFFSEASON or _week_prepared:
		return
	close_preseason_camp()
	_stamp_log()
	last_signings = fa.resolve(self, _rng, week_label(week))
	_fix_rosters()
	PlayerCoach.weekly(self)
	Abilities.refresh_league(league, year)
	GreenTeam.auto_covers(self)
	_prepare_lineups()
	if player_mode and player != null:
		WeeklyPlan.apply_week(self)
	for t in league.teams:
		if t.user_controlled:
			train_user_team()
		else:
			Training.run_week(t)
		GreenTeam.weekly_reps(t)
	storylines.prepare_week(self)
	_week_prepared = true


## The user's weekly training: run on demand from the Weekly Training screen, or automatically
## (at the set intensities) when the week is played. Once per week.

func _week_key() -> int:
	return year * 1000 + week


func can_train_user_team() -> bool:
	return phase != PHASE_OFFSEASON and not preseason_camp


func user_trained() -> bool:
	return user_trained_key == _week_key()


## Does `t` have a match this week? (Before Week 1 it is assumed to, for the training preview.)
func team_plays_this_week(t: Team) -> bool:
	if week < 1 or phase == PHASE_OFFSEASON:
		return true
	for m in matches_for_week(week):
		if m.home == t or m.away == t:
			return true
	return false


## Runs the user's training for this week now (no-op if already done). Returns the report.
func train_user_team() -> Dictionary:
	if not can_train_user_team():
		return {}
	if not user_trained():
		_stamp_log()
		user_training_report = Training.run_week(user_team())
		user_trained_key = _week_key()
	return user_training_report


## Team's keep-value statics (draft-bonus year, picks per round) follow whichever season acts.
## Pushes the Stamina setting into the sim. Off: everyone is at full stamina (weekly fatigue 0) from now on; on again: fatigue
## builds from whatever it is then (fresh), starting with the next week simmed.
func apply_stamina_setting() -> void:
	Conditioning.stamina_enabled = settings.stamina_on
	if not settings.stamina_on:
		for so in league.all_soldiers() + league.free_agents:
			so.fatigue = 0.0


func sync_team_statics() -> void:
	Team.year_now = year
	Team.league_size = league.teams.size()
	Relationships.active = relationships
	Relationships.league_now = league


func sim_week() -> Array:
	if phase == PHASE_OFFSEASON:
		return []
	for m in begin_week():
		play_week_match(m)
	return finish_week()


## Fixtures of the week in progress (between begin_week and finish_week).
var _week_matches: Array = []


## Step 1 of sim_week (split so the UI can show progress between steps): prepares the week
## and returns its fixtures. Follow with play_week_match for each, then finish_week.
## `serial_team`: the fixture of this team is not threaded (the caller will play or watch it itself, e.g. the
## broadcast recap) - a threaded run cannot be taken back, because the engine records usage on the soldiers.
func begin_week(serial_team: Team = null) -> Array:
	if phase == PHASE_OFFSEASON:
		return []
	sync_team_statics()
	prepare_week()
	_stamp_log()
	_week_prepared = false
	_week_matches = matches_for_week(week)
	_par_started = false
	_par_serial = serial_team
	return _week_matches


## Step 2 of sim_week: plays one fixture (unless it was watched live) and awards its XP.
func play_week_match(m: ScheduledMatch) -> void:
	var ctx := {"playoffs": m.stage != STAGE_REGULAR}
	if not m.is_played():
		if not _par_started and _week_matches.has(m):
			par_start()
		if not _par_take(m):
			m.play(sub_modes_for(m))
		PlayerGrade.note_before(self, m)
		PlayerGrade.note_base_xp(self, Progression.award_match_xp(m.result, year, ctx))
		ledger.record_match(self, m)
		PlayerGrade.record(self, m)
	elif m.needs_xp:
		PlayerGrade.note_before(self, m)
		PlayerGrade.note_base_xp(self, Progression.award_match_xp(m.result, year, ctx))
		ledger.record_match(self, m)
		PlayerGrade.record(self, m)
	m.needs_xp = false


## Lineup rule for a fixture that is simmed rather than watched: the user's own team follows the "Substitutions in simmed
## weeks" setting (Auto or Hold lineup), every AI team (and a player-mode club, run by the AI) is always Auto. The choice is
## made here, on the main thread, and the engine does the swapping, so serial and threaded runs agree.
func sub_modes_for(m: ScheduledMatch) -> Array[int]:
	var modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]
	if settings.sim_subs_hold and not player_mode:
		var ut := user_team()
		if ut != null:
			if m.home == ut:
				modes[0] = MatchEngine.SUBS_HOLD
			elif m.away == ut:
				modes[1] = MatchEngine.SUBS_HOLD
	return modes


# --- parallel match simulation --------------------------------------------------------------------
## The week's fixtures are independent and seeded, so begin_week hands the unplayed ones to worker threads
## (WorkerThreadPool) and play_week_match collects each result on the main thread, in fixture order, where all
## the league-state changes (XP, ledger, grades) still happen. Results are bit-identical to the serial path
## (tests/parallel_sim_tests.gd). Only the pure engine run is threaded. What the engine reads that is shared is
## either built here on the main thread first (weather climates, field objects, ability index) or only read
## while the workers run (relationships, scheme and stat tables); what it writes is per soldier / per team /
## per field, and no two fixtures of a week share any of them (checked in _par_start). Nothing is applied
## until every worker has finished, so no worker ever sees a half-updated league.
## Serial fallback: `parallel_sim = false`, fewer than three cores, a web build, fewer than two fixtures, or a
## team appearing twice in the week.
## Worker count is capped (`par_max_workers`): on the dev machine (i7-13700HX, 24 threads) 8 matches take
## 7.4 s on 1 worker, 3.4 on 2, 2.8 on 4, but 4.7 on 6 and 5.4 on 8 - the GDScript engine contends on shared
## refcounts and allocator, so more threads than ~4 only slow it down.

## Master switch (tests and the web build turn it off; it also falls back by itself, see _par_enabled).
static var parallel_sim := true
## Most worker threads a week uses.
static var par_max_workers := 4

class SimJob extends RefCounted:
	var m: ScheduledMatch
	var field: ArenaMap
	var wx: Weather
	var crowd := 0.0
	var sub_modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]
	var result: MatchResult = null

	func run() -> void:
		result = MatchEngine.simulate(m.home, m.away, m.match_seed, field, wx, crowd, sub_modes)


## A set of fixtures run by a few worker tasks that pull "units" (the fixtures of one field, in order) off a
## shared counter, so two fixtures never touch one field's mutable caches at the same time.
class SimBatch extends RefCounted:
	var units: Array = []
	var total := 0
	var mutex := Mutex.new()
	var next := 0
	var finished := 0
	var tasks: Array[int] = []
	var joined := false

	func work() -> void:
		while true:
			mutex.lock()
			var i := next
			next += 1
			mutex.unlock()
			if i >= units.size():
				return
			for j: SimJob in units[i]:
				j.run()
				mutex.lock()
				finished += 1
				mutex.unlock()

	func done_count() -> int:
		mutex.lock()
		var n := finished
		mutex.unlock()
		return n

	func wait() -> void:
		if joined:
			return
		for t in tasks:
			WorkerThreadPool.wait_for_task_completion(t)
		joined = true


var _par_batches: Array = []
var _par_started := false
var _par_serial: Team = null
var _par_jobs := {}  # ScheduledMatch -> SimJob


static func par_workers_for(cores: int, units: int) -> int:
	return mini(mini(par_max_workers, cores - 1), units)


static func _par_enabled() -> bool:
	return parallel_sim and not OS.has_feature("web") and OS.get_processor_count() >= 3


## Threaded fixtures of the current week that have not been collected yet.
func par_pending() -> bool:
	return not _par_jobs.is_empty()


## True once every worker of the week has finished (the UI polls this between frames instead of blocking).
func par_ready() -> bool:
	for b: SimBatch in _par_batches:
		if b.done_count() < b.total:
			return false
	return true


## (finished, total) threaded fixtures.
func par_progress() -> Vector2i:
	var done := 0
	var total := 0
	for b: SimBatch in _par_batches:
		total += b.total
		done += b.done_count()
	return Vector2i(done, total)


## Starts the week's threaded run (once; no-op in serial mode). The UI calls it right after begin_week so the
## workers overlap with its progress screen; play_week_match calls it itself otherwise. It is separate from
## begin_week so that a week that is begun again (which re-prepares lineups and training) never has workers
## running on the old state.
func par_start() -> void:
	if _par_started:
		return
	_par_started = true
	_par_start(_week_matches, _par_serial)


func _par_start(fixtures: Array, serial_team: Team = null) -> void:
	if not _par_enabled():
		return
	var todo: Array = []
	var teams := {}
	for m: ScheduledMatch in fixtures:
		if m.is_played() or _par_jobs.has(m):
			continue
		if serial_team != null and m.involves(serial_team):
			continue
		if teams.has(m.home) or teams.has(m.away):
			return  # a team twice in one week: let the serial path keep its order
		teams[m.home] = true
		teams[m.away] = true
		todo.append(m)
	if todo.size() < 2:
		return
	Abilities.def(&"")  # builds the ability index on this thread
	var by_field := {}
	var batch := SimBatch.new()
	for m: ScheduledMatch in todo:
		var job := SimJob.new()
		job.m = m
		job.field = m.field()  # fills ArenaMap's static cache / reads its json here, not on a worker
		job.wx = m.weather()   # fills Weather's climate table here
		job.crowd = Market.crowd_edge(m.home)
		job.sub_modes = sub_modes_for(m)
		WarmUp.begin(m.home, m.away)
		_par_jobs[m] = job
		if not by_field.has(job.field):
			by_field[job.field] = []
			batch.units.append(by_field[job.field])
		by_field[job.field].append(job)
		batch.total += 1
	for i in par_workers_for(OS.get_processor_count(), batch.units.size()):
		batch.tasks.append(WorkerThreadPool.add_task(batch.work, false, "sim week"))
	_par_batches.append(batch)


## Blocks until every worker of the week is done.
func par_wait_all() -> void:
	for b: SimBatch in _par_batches:
		b.wait()


## Gives the finished engine result of `m` to the match (as if `m.play()` had run). False when `m` has no
## threaded job (serial week, already played): the caller plays it itself.
func _par_take(m: ScheduledMatch) -> bool:
	var job: SimJob = _par_jobs.get(m)
	if job == null:
		return false
	par_wait_all()
	_par_jobs.erase(m)
	WarmUp.end(m.home, m.away)
	m.result = job.result
	if _par_jobs.is_empty():
		_par_batches.clear()
	return true


## Step 3 of sim_week: injuries, morale, news, awards and trades, then advances the week.
## Returns the week's fixtures.
func finish_week() -> Array:
	if phase == PHASE_OFFSEASON:
		return []
	var played := _week_matches
	_week_matches = []
	for m in played:
		play_week_match(m)
	if player_mode and player != null:
		PlayerPay.weekly(self)
	var played_ids := {}
	var playing_teams := {}
	for m in played:
		for t: Team in [m.home, m.away]:
			playing_teams[t] = true
			if m.result == null:
				continue
			# Everyone who appeared, by the share of the match they were on the floor (subs count, benched starters don't).
			for sid in m.result.box:
				if m.result.soldiers.has(sid) and (m.result.soldiers[sid] in t.roster):
					played_ids[sid] = maxf(float(played_ids.get(sid, 0.0)), m.result.load_share(sid)) if MatchEngine.stamina_v2 else true
	last_injuries = []
	for t in league.teams:
		# Teams without a match this week (bye, or knocked out of the playoffs) recover extra.
		var bye := not playing_teams.has(t)
		for inj in Conditioning.end_week(t, played_ids, bye, _rng):
			inj["team"] = t
			inj["week"] = week
			inj["year"] = year
			last_injuries.append(inj)
			injury_log.append(inj)
			if player_mode and inj["soldier"] == player:
				Wear.record_injury(player, int(inj["weeks"]))
	GreenTeam.update_covers(self)
	for t in league.teams:
		for so in t.org():
			if so.contract != null and so.contract.trade_lock > 0:
				so.contract.trade_lock -= 1
	_track_promises(played)
	for t in league.teams:
		Progression.auto_spend_team(t, _rng)
	Morale.update_week(league, played)
	relationships.week(league, played)
	rivalries.record_week(self, played)
	storylines.week(self, played, week)
	var news_week := week
	if phase == PHASE_REGULAR and week == midseason_week():
		_ai_extend()
	WarmUp.clear(self)
	_advance()
	market.week(self, played, news_week)
	revenue.week(self, played, news_week)
	news.week_stories(self, played, news_week)
	if phase == PHASE_OFFSEASON:
		newsroom.publish_wrap(self, news_week)
	else:
		newsroom.publish_week(self, news_week)
	if phase == PHASE_OFFSEASON:
		_resolve_promises()
		negotiations.clear()
	_stamp_log()
	last_prospect_news = []
	if phase != PHASE_OFFSEASON:
		last_prospect_news = draft.weekly_news(news_week)
		draft.scout_points += scout_points_per_week()
		fa.ai_offers(self, _rng, true)
	_trade_tick()
	return played


## Weekly trade activity on its own RNG so trades never shift match or injury rolls.
func _trade_tick() -> void:
	var trng := RandomNumberGenerator.new()
	trng.seed = _mix([league.league_seed, year, week, String(offseason_stage).hash(), fa_day, 0x7DADE])
	trades.weekly(self, trng)


## Counts this week's matches toward starter promises. Weeks a soldier sat out injured don't count.
func _track_promises(played: Array) -> void:
	for m in played:
		if not m.is_played():
			continue
		for t: Team in [m.home, m.away]:
			for so in t.roster:
				if so.promise.is_empty() or so.promise["team"] != t.abbrev or int(so.promise["year"]) != year:
					continue
				var started: bool = m.result.box.has(so.id)
				if not started and so.is_injured():
					continue
				so.promise["games"] += 1
				if started:
					so.promise["started"] += 1


## End of season: every promise for this year is judged. Kept builds trust; broken costs trust and
## morale, and players who need to start or take it personally ask for a trade.
func _resolve_promises() -> void:
	for t in league.teams:
		for so in t.roster:
			if so.promise.is_empty() or int(so.promise["year"]) != year:
				continue
			var games := int(so.promise["games"])
			var started := int(so.promise["started"])
			var kept := games == 0 or float(started) / games >= Soldier.PROMISE_SHARE
			var d := so.get_dna()
			var request := false
			if kept:
				so.add_trust(12.0)
				so.add_morale(5.0)
			else:
				so.add_trust(-25.0)
				so.add_morale(-10.0)
				request = d.playing_time >= 60 or d.temperament <= 35
				so.trade_request = so.trade_request or request
			promise_log.append({"soldier": so, "team": t, "year": year, "games": games, "started": started, "kept": kept, "request": request})
			so.promise = {}
		for so in t.roster:
			if so.keep_promise.is_empty() or int(so.keep_promise["year"]) != year:
				continue
			so.add_trust(6.0)
			log_talk(so, t, &"keep_kept", "%s's club kept its word: %s stayed." % [so.full_name(), so.keep_promise["name"]])
			so.keep_promise = {}


## AI teams pick intensities and rest tired/injured starters; every team (including the user's)
## gets injured starters swapped out so a match is never played by an injured soldier.
func _prepare_lineups() -> void:
	sync_team_statics()
	for t in league.teams:
		if t.user_controlled:
			t.fill_injured()
		else:
			t.pick_scheme()
			t.auto_lineup(true)
			Training.ai_set_intensities(t)


## Why the user can't play this week yet ("" = he can): Week 1 needs exactly Team.ROSTER_SIZE
## players; later weeks need ROSTER_MIN..ROSTER_SIZE.
func user_roster_error() -> String:
	if phase == PHASE_OFFSEASON or player_mode:
		return ""  # in player mode the AI keeps the roster legal
	var n := user_team().roster_count()
	var first := phase == PHASE_REGULAR and week == 1
	if n > Team.ROSTER_SIZE:
		var extra := n - Team.ROSTER_SIZE
		return "You have %d players. Release %d (or trade them away) to get down to %d before %s." % [
			n, extra, Team.ROSTER_SIZE, "Week 1" if first else "your next match"]
	var lo := Team.ROSTER_SIZE if first else ROSTER_MIN
	if n < lo:
		var short := lo - n
		if first:
			return "Week 1 needs exactly %d players. You have %d: sign %d more free agent%s or call up from the Green Team." % [lo, n, short, "" if short == 1 else "s"]
		return "You need at least %d players to play. You have %d: sign %d more or call up from the Green Team." % [lo, n, short]
	if first:
		return GreenTeam.user_error(user_team())
	return ""


## Answers the user's pending free-agent offers now (he needs players before he can play).
## Only soldiers he bid on decide. Returns the signings.
func resolve_user_offers() -> Array:
	var user := user_team()
	if fa.offers_by(user).is_empty():
		return []
	_stamp_log()
	var when := "Preseason" if preseason_camp or (phase == PHASE_REGULAR and week == 1) else week_label(week)
	var out := fa.resolve(self, _rng, when, user)
	last_signings = out
	return out


## Safety net before a week is played: AI teams over the limit restructure and short-handed
## AI teams sign free agents; an illegal user roster (only reachable outside the hub, e.g.
## headless sims) is cut/filled automatically.
func _fix_rosters() -> void:
	for t in league.teams:
		if t.user_controlled:
			if user_roster_error() != "":
				if phase == PHASE_REGULAR and week == 1:
					GreenTeam.enforce(self, t)
				for s in t.cut_to_limit():
					Contracts.charge_release(t, s, cap_year())
					league.add_free_agent(s, year)
				fa.fill_roster(self, t, Team.ROSTER_SIZE if week == 1 and phase == PHASE_REGULAR else ROSTER_MIN, week_label(week))
			continue
		if t.is_over_roster_limit():
			trades.restructure(self, t)
		GreenTeam.ai_week(self, t)
		if t.roster_count() < ROSTER_MIN:
			fa.fill_roster(self, t, Team.ROSTER_SIZE, week_label(week))


func sim_to_end_of_regular_season() -> void:
	while phase == PHASE_REGULAR:
		sim_week()


func sim_to_end_of_season() -> void:
	while phase != PHASE_OFFSEASON:
		sim_week()


## New season: every soldier's progression history of the seasons before it is folded into one XP line and one rating line per season.
func _collapse_histories() -> void:
	var seen := {}
	var all: Array = league.all_soldiers() + league.free_agents
	for r in retirements:
		if r is Dictionary and r.get("soldier") is Soldier:
			all.append(r["soldier"])
	for so: Soldier in all:
		if not seen.has(so.id):
			seen[so.id] = true
			so.collapse_history(year)


func start_next_season() -> void:
	if phase != PHASE_OFFSEASON:
		push_warning("start_next_season() is only valid in the offseason.")
		return
	if fantasy_draft_state == &"drafting":
		push_warning("start_next_season() has to wait for the fantasy draft.")
		return
	sync_team_statics()
	_stamp_log()
	while offseason_stage != OFF_DONE:
		advance_offseason()
	# Last call for free agency: pending offers (the user's too) are answered. The user's roster
	# is left as is - he must reach exactly ROSTER_SIZE before Week 1 (user_roster_error).
	fa.resolve(self, _rng, "Preseason")
	for t in league.teams:
		if t.user_controlled:
			continue
		GreenTeam.enforce(self, t)
		trades.restructure(self, t)
		fa.fill_roster(self, t, Team.ROSTER_SIZE, "Preseason")
	fa.offers.clear()
	negotiations.clear()
	# Free agents who sat out a full year may now retire (after the last free-agent calls).
	var urng := RandomNumberGenerator.new()
	urng.seed = _mix([league.league_seed, year, 0x2E72])
	var unsigned := Retirement.run_unsigned(self, urng)
	retirements.append_array(unsigned)
	RetiredCallsigns.process(self, unsigned)
	RetiredCallsigns.resolve_all(self)
	var irng := RandomNumberGenerator.new()
	irng.seed = _mix([league.league_seed, year, 0x1A57])
	facilities.institute(self, irng)
	var active_ids := {}
	for so in league.all_soldiers():
		active_ids[so.id] = true
	for so in league.free_agents:
		active_ids[so.id] = true
	relationships.prune(active_ids)
	year += 1
	_collapse_histories()
	for t in league.teams:
		Conditioning.reset(t)
		for so in t.org():
			so.morale = lerpf(so.morale, Soldier.MORALE_NEUTRAL, 0.5)
		if t.user_controlled:
			t.fill_injured()
		elif not t.pick_scheme():
			t.auto_lineup()
	if player_mode and player != null:
		WeeklyPlan.apply_camp_outing(self)
	_begin_season()


## The season whose cap applies right now: this season, or next season during the offseason.
func cap_year() -> int:
	return year + (1 if phase == PHASE_OFFSEASON else 0)


## Offers can be made in-season and once the re-signing window closes (through the draft,
## roster review and camp; offers outside FA days are answered when the review week ends).
func free_agency_open() -> bool:
	return phase != PHASE_OFFSEASON or offseason_stage in [OFF_FREE_AGENCY, OFF_DRAFT, OFF_REVIEW, OFF_CAMP, OFF_DONE]


## Picks `team` still has to make in this offseason's draft (0 once it's done or in-season).
func pending_picks(team: Team) -> int:
	if phase != PHASE_OFFSEASON or draft == null or not draft.is_started() or draft.is_complete():
		return 0
	return draft.picks_left_for(team)


## Green Team money `team` will owe for its remaining picks this offseason.
func rookie_reserve(team: Team) -> int:
	if pending_picks(team) == 0:
		return 0
	var total := 0
	for i in range(draft.next_pick, draft.order.size()):
		if draft.order[i] == team:
			total += Contracts.green_salary_for_pick(i + 1, draft.order.size())
	return total


## The user's scout points per week (Draft.POINTS_PER_WEEK, more with a Scouting Office upgrade).
func scout_points_per_week() -> int:
	return Facilities.scout_points(user_team())


## Why the user can't leave the roster-review week yet ("" = he can): payroll must be under
## the apron before training camp (rookie deals always sign, so a team can end up over).
func user_cap_error() -> String:
	if phase != PHASE_OFFSEASON or offseason_stage != OFF_REVIEW:
		return ""
	var over := -Contracts.apron_room(user_team(), cap_year())
	if over <= 0:
		return ""
	return "You're %s over the %s apron. Release or trade players to get under it before training camp." % [
		Contracts.money(over), Contracts.money(Contracts.APRON)]


func camp_open() -> bool:
	if fantasy_draft_state == &"drafting":
		return false
	return preseason_camp or (phase == PHASE_OFFSEASON and offseason_stage == OFF_CAMP)


## Ends the opening preseason camp: AI teams run their drills and everyone gets camp-week XP.
func close_preseason_camp() -> void:
	roster_set_open = false
	if not preseason_camp:
		return
	_run_camps()
	offseason_xp(CAMP_WEEK_XP)
	preseason_camp = false
	if player_mode and player != null:
		# The career's opening camp: the camp plan runs now and its outing morale lands straight away.
		camp_report = WeeklyPlan.apply_camp(self)
		WeeklyPlan.apply_camp_outing(self)
	draft.scout_points += scout_points_per_week()


## Starts the fantasy draft (new franchise, before Week 1): every soldier goes into one pool and the
## season waits in the offseason phase (no stage) until finish_fantasy_draft. Safe to call once.
func start_fantasy_draft() -> void:
	if fantasy_draft_state != &"":
		return
	sync_team_statics()
	var frng := RandomNumberGenerator.new()
	frng.seed = _mix([league.league_seed, year, 0xFA17])
	fantasy_draft = FantasyDraft.begin(self, frng)
	fantasy_draft_state = &"drafting"
	phase = PHASE_OFFSEASON
	offseason_stage = &""
	_stamp_log()


## Completes the fantasy draft (auto-picks whatever is left, the user's too) and opens the preseason:
## undrafted soldiers hit free agency, AI clubs get under the apron, sign free agents and fill their
## rosters, and the season opens in the same preseason camp a new franchise starts in (no rookie
## draft, re-signing, retirements or progression: ratings, contracts and careers are untouched).
## `roster_set_open` stays true until camp closes. Idempotent.
func finish_fantasy_draft() -> void:
	if fantasy_draft == null or fantasy_draft_state != &"drafting":
		return
	fantasy_draft.sim_to_end()
	phase = PHASE_REGULAR
	week = 1
	offseason_stage = &""
	sync_team_statics()
	for s in fantasy_draft.pool:
		league.add_free_agent(s, year)
		fantasy_draft.undrafted.append(s)
	fantasy_draft.pool.clear()
	for t in league.teams:
		if not t.user_controlled:
			_cut_to_cap(t)
			GreenTeam.enforce(self, t)
	fa.ai_offers(self, _rng)
	fa.resolve(self, _rng, "Preseason")
	for t in league.teams:
		if not t.user_controlled:
			fa.fill_roster(self, t, Team.ROSTER_SIZE, "Preseason")
	fa.offers.clear()
	for t in league.teams:
		if not t.user_controlled and t.pick_scheme():
			continue
		t.auto_lineup()
	camp = Camp.make(year - 1)
	preseason_camp = true
	draft.scout_points = 0
	fantasy_draft_state = &"done"
	roster_set_open = true
	_stamp_log()


## Picks the user's focus group for `s`. Returns the refusal reason ("" when it worked).
func set_camp_focus(s: Soldier, group: StringName) -> String:
	if not camp_open() or camp == null:
		return "Training camp opens after the roster review."
	return camp.set_focus(user_team(), s, group)


func focus_check(s: Soldier, group: StringName) -> String:
	if not camp_open() or camp == null:
		return "Training camp opens after the roster review."
	return camp.check_focus(user_team(), s, group)


## Confirms the user's camp plan: everyone trains their focus (Auto-Set for the unplanned). Returns soldier id -> result.
func confirm_camp() -> Dictionary:
	if not camp_open() or camp == null:
		return {}
	return camp.run_all(user_team(), _rng, func(s: Soldier) -> bool: return s.player_controlled)


## Why the user's scrimmage can't be played now ("" when it can).
func scrimmage_block() -> String:
	if not camp_open() or camp == null:
		return "Training camp isn't open."
	if not camp.scrimmage.is_empty():
		return "The scrimmage has already been played this camp."
	return Scrimmage.block_reason(user_team())


## A scrimmage fixture for the two fives (soldier arrays); its seed comes from the season RNG.
func scrimmage_match(blue: Array, red: Array) -> ScheduledMatch:
	return Scrimmage.make_match(user_team(), blue, red, _rng.randi())


## Finishes a scrimmage that was watched or simmed: XP, breakout, camp record. Returns the report ({} if not allowed).
func finish_scrimmage(m: ScheduledMatch, result: MatchResult, allow_breakout := true) -> Dictionary:
	if scrimmage_block() != "":
		return {}
	return Scrimmage.finish(self, m, result, allow_breakout)


## Quick Sim: two balanced fives from the whole healthy org, played straight away. XP only, never a breakout.
func quick_sim_scrimmage() -> Dictionary:
	if scrimmage_block() != "":
		return {}
	var split := Scrimmage.balanced_split(user_team())
	var m := scrimmage_match(split[0], split[1])
	var result := m.play()
	return Scrimmage.finish(self, m, result, false)


## Closes the camp: AI teams train on Auto-Set (and get their scrimmage stand-in), and the user's plan is confirmed with
## Auto-Set if it never was.
func _run_camps() -> void:
	if camp == null:
		return
	for t in league.teams:
		if t.user_controlled:
			confirm_camp()
		else:
			camp.ai_run(t, _rng)
			Scrimmage.ai_equivalent(self, t, _rng)
	_camp_star_news()


## Wire stories for every camp dev-star breakout (each soldier at most once a year).
func _camp_star_news() -> void:
	for t in league.teams:
		var by_soldier: Dictionary = camp.team_results(t)
		for id in by_soldier:
			var r: Dictionary = by_soldier[id]
			if r.get("dev_up", false):
				news.camp_star(self, t, r["soldier"], Stats.GROUP_LABELS[r["group"]])


func can_resign() -> bool:
	return phase == PHASE_OFFSEASON and offseason_stage == OFF_RESIGN


## Moves the offseason one step: re-sign (AI teams re-sign) -> free agency (expiring soldiers
## hit the pool) -> each free-agency day resolves offers -> draft (finished with AI picks if it
## isn't done) -> roster review (undrafted prospects join the pool, AI teams cut down and get
## under the apron) -> pending offers are answered -> training camp (AI teams run their drills,
## bonus XP) -> done. Each step is an XP week. Returns new signings.
func advance_offseason() -> Array:
	if phase != PHASE_OFFSEASON or fantasy_draft_state == &"drafting":
		return []
	_step = step_label()
	var label := _step
	var signed := _advance_offseason_step()
	Abilities.refresh_league(league, year)
	_step = ""
	market.tick(self, label)
	newsroom.publish_offseason(self, label)
	return signed


## Label of the offseason step in progress ("Re-signing", "FA Day 2", "Draft", "Roster Review", "Camp",
## "Preseason").
## Signings, cuts, trades and stories are filed under it so each step can be recapped
## (LeagueNews.digest). While a step is being advanced it stays that step's label.
func step_label() -> String:
	if _step != "":
		return _step
	match offseason_stage:
		OFF_RESIGN:
			return "Re-signing"
		OFF_DRAFT:
			return "Draft"
		OFF_FREE_AGENCY:
			return "FA Day %d" % fa_day
		OFF_REVIEW:
			return "Roster Review"
		OFF_CAMP:
			return "Camp"
	return "Preseason"


func _advance_offseason_step() -> Array:
	sync_team_statics()
	var signed: Array = []
	match offseason_stage:
		OFF_RESIGN:
			_ai_resign()
			# Free agency opens: the market, the AI cut-downs and day one's bids belong to Day 1.
			_step = "FA Day 1"
			_open_free_agency()
		OFF_FREE_AGENCY:
			last_signings = fa.resolve(self, _rng, "FA Day %d" % fa_day)
			signed = last_signings
			if fa_day >= FA_DAYS:
				offseason_stage = OFF_DRAFT
				if not draft.is_started():
					draft.set_order(draft_order())
					trades.apply_owners(self)
			else:
				fa_day += 1
				fa.ai_offers(self, _rng)
		OFF_DRAFT:
			finish_draft()
			# The review week's cut-downs and bids are recapped under their own step.
			_step = "Roster Review"
			_open_roster_review()
		OFF_REVIEW:
			last_signings = fa.resolve(self, _rng, "Roster Review")
			signed = last_signings
			for t in league.teams:
				_cut_to_cap(t)
			offseason_stage = OFF_CAMP
		OFF_CAMP:
			facilities.ai_spend(self)
			_run_camps()
			offseason_xp(CAMP_WEEK_XP)
			if player_mode and player != null:
				camp_report = WeeklyPlan.apply_camp(self)
			offseason_stage = OFF_DONE
			relationships.offseason_week(league)
			_trade_tick()
			return []
		_:
			return []
	offseason_xp(OFFSEASON_WEEK_XP)
	relationships.offseason_week(league)
	_trade_tick()
	return signed


## One offseason week of XP for every rostered soldier (potential-scaled, more with Drill Rooms); AI teams spend it.
## Returns soldier_id -> gain_xp report.
func offseason_xp(base_xp: float) -> Dictionary:
	var reports := {}
	for t in league.teams:
		var xp := base_xp * Facilities.drill_mult(t)
		for so in t.roster:
			reports[so.id] = Progression.gain_xp(so, xp)
		for so in t.green_team:
			reports[so.id] = Progression.gain_xp(so, xp * GreenTeam.XP_MULT)
		Progression.auto_spend_team(t, _rng)
	return reports


## Talks with one of `team`'s soldiers: re-sign talks with an expiring soldier in the re-sign
## window, or extension talks with one in his last contract year during the regular season.
## Started on first use and kept until the window closes. null when no talks are possible.
func negotiation(team: Team, s: Soldier) -> Negotiation:
	if negotiations.has(s.id):
		var cur: Negotiation = negotiations[s.id]
		if not cur.extension:
			return cur
		if cur.team == team and team.roster.has(s) and extension_open():
			cur.wake()
			return cur
		negotiations.erase(s.id)
	if not team.has_player(s):
		return null
	var n: Negotiation = null
	if can_resign() and s.contract != null and s.contract.is_expiring():
		n = Negotiation.start(self, team, s)
	elif extension_error(team, s) == "":
		n = Negotiation.start(self, team, s, true)
	if n != null:
		negotiations[s.id] = n
	return n


## Extensions can be negotiated during the regular season (camp and preseason included), up to
## the playoffs.
func extension_open() -> bool:
	return phase == PHASE_REGULAR


## The regular-season week after which AI teams make their extension decisions.
func midseason_week() -> int:
	return maxi(1, roundi(regular_weeks * 0.5))


## Why `team` can't open extension talks with `s` right now ("" = it can).
func extension_error(team: Team, s: Soldier) -> String:
	if not extension_open():
		return "Extensions can be negotiated during the regular season."
	if not team.roster.has(s):
		return "%s isn't on your roster." % s.full_name()
	if s.contract == null or s.contract.years != 1:
		return "Only players in the last year of their deal can be extended."
	if s.contract.green:
		return "%s is on a Green Team deal: he signs a real contract in the re-sign window." % s.full_name()
	if s.has_extension():
		return "%s already agreed to an extension." % s.full_name()
	if s.ext_walked_year == year:
		return "%s broke off extension talks. Re-sign talks open after the Final." % s.full_name()
	return ""


## `team`'s players in the last year of their deal (contract.years == 1), best first.
func extension_candidates(team: Team) -> Array[Soldier]:
	var out: Array[Soldier] = []
	for so in team.roster:
		if so.contract != null and so.contract.years == 1:
			out.append(so)
	out.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
	return out


## Extends one of `team`'s final-year soldiers at his current demand. Returns "" or the reason it failed.
func extend_player(team: Team, s: Soldier, years: int, terms := {}) -> String:
	var n := negotiation(team, s)
	if n == null or not n.extension:
		var err := extension_error(team, s)
		return err if err != "" else "%s can't be extended right now." % s.full_name()
	if n.state == Negotiation.WALKED:
		return "%s broke off talks. Re-sign talks open after the Final." % s.full_name()
	if n.state == Negotiation.SIGNED:
		return "%s already agreed to an extension." % s.full_name()
	var salary := n.required_salary(years, terms)
	var err2 := n.offer_error(salary, years, terms)
	if err2 != "":
		return "%s He wants %s." % [err2, Contracts.money(salary)] if err2.begins_with("Not enough") else err2
	n.accept(years, terms)
	return ""


## Re-signs one of `team`'s expiring soldiers at his current demand. Returns "" or the reason it failed.
func resign_player(team: Team, s: Soldier, years: int, terms := {}) -> String:
	if not can_resign():
		return "Re-signing is open from the end of the season until free agency."
	var n := negotiation(team, s)
	if n == null:
		return "%s isn't an expiring player on your roster." % s.full_name()
	if n.state == Negotiation.WALKED:
		return "%s broke off talks. He's headed to free agency." % s.full_name()
	if n.state == Negotiation.SIGNED:
		return "%s already re-signed." % s.full_name()
	var salary := n.required_salary(years, terms)
	var err := n.offer_error(salary, years, terms)
	if err != "":
		return "%s He wants %s." % [err, Contracts.money(salary)] if err.begins_with("Not enough") else err
	n.accept(years, terms)
	return ""


## `team` just traded or released `gone`: every teammate it promised to keep him around is let
## down (trust, morale, maybe a trade request) and the storyline log notes it.
func break_keep_promises(team: Team, gone: Soldier) -> void:
	for so in team.roster:
		if so == gone or so.keep_promise.is_empty() or so.keep_promise["team"] != team.abbrev or int(so.keep_promise["id"]) != gone.id:
			continue
		var d := so.get_dna()
		so.add_trust(-15.0)
		so.add_morale(-10.0)
		if d.temperament <= 35 or d.loyalty >= 70:
			so.trade_request = true
		so.keep_promise = {}
		log_talk(so, team, &"keep_broken", "%s was promised %s would stay. He's gone." % [so.full_name(), gone.full_name()])


## Adds a storyline flashpoint to talks_log.
func log_talk(s: Soldier, team: Team, kind: StringName, text: String) -> void:
	talks_log.append({"year": year, "when": Trades._when(self), "soldier": s, "team": team, "kind": kind, "text": text})


## Releases a soldier into free agency, booking dead money for what's left on his deal.
## Returns the dead money.
func release_player(team: Team, s: Soldier) -> int:
	if s.player_controlled:
		return 0  # no front office releases the user's player
	news.release(self, team, s)
	break_keep_promises(team, s)
	var dead := Contracts.charge_release(team, s, cap_year())
	team.release(s)
	league.add_free_agent(s, year)
	return dead


func retirements_in(y: int) -> Array:
	return retirements.filter(func(r): return r["year"] == y)


func _ai_resign() -> void:
	for t in league.teams:
		if t.user_controlled:
			continue
		var bar := _ai_keep_bar(t)
		var exp := Contracts.expiring(t)
		exp.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr())
		for s in exp:
			if _ai_wants(s, bar):
				_ai_lock_up(t, s, false)


## Once at midseason AI teams extend some of their final-year players (AI_EXTEND_CHANCE each of
## the ones they'd re-sign anyway), on their own RNG.
func _ai_extend() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix([league.league_seed, year, 0xE47E])
	for t in league.teams:
		if t.user_controlled:
			continue
		var bar := _ai_keep_bar(t)
		for s in extension_candidates(t):
			if s.has_extension() or s.ext_walked_year == year:
				continue
			if rng.randf() < AI_EXTEND_CHANCE and _ai_wants(s, bar):
				_ai_lock_up(t, s, true)


## AI keep bar: the 9th-best OVR on the roster.
func _ai_keep_bar(t: Team) -> int:
	var ovrs: Array = t.roster.map(func(x: Soldier): return x.best_ovr())
	ovrs.sort()
	ovrs.reverse()
	return ovrs[mini(8, ovrs.size() - 1)] if not ovrs.is_empty() else 0


## Whether an AI team wants to keep `s`: a rotation player, or a young prospect, under 34.
func _ai_wants(s: Soldier, bar: int) -> bool:
	if s.player_controlled:
		return true  # placeholder until player contract talks: his club always keeps him
	return s.age <= 33 and (s.best_ovr() >= bar - 2 or (s.age <= 25 and s.potential_grade() >= 3))


## An AI team re-signs (or extends) `s` at his asking price for his preferred years if it fits (see
## _ai_salary_room), with the salary / bonus split FreeAgency.best_structure picks. Returns true if he signed.
func _ai_lock_up(t: Team, s: Soldier, extension: bool) -> bool:
	var yrs := Contracts.preferred_years(s)
	var mode := trades.mode(self, t)
	yrs = FreeAgency.mode_years(mode, s, yrs)
	var ask := float(Contracts.resign_asking(s, yrs))
	var lean: float = FreeAgency.MODE_BONUS_LEAN.get(mode, 1.0)
	var st := FreeAgency.best_structure(s, yrs, ask, ask, _ai_salary_room(t, s, extension), fa.ai_fund_room(self, t, false), lean)
	if not st["ok"] and _ai_release_for(t, s, extension, int(ask)):
		st = FreeAgency.best_structure(s, yrs, ask, ask, _ai_salary_room(t, s, extension), fa.ai_fund_room(self, t, false), lean)
	if not st["ok"]:
		return false
	var salary := int(st["salary"])
	var bonus := int(st["bonus"])
	if extension:
		s.ext_salary = salary
		s.ext_years = yrs
		s.ext_bonus = bonus
		s.ext_no_trade = false
	else:
		s.contract = Contract.make(salary, yrs, year)
		s.contract.bonus = bonus
		s.contract.bonus_years = yrs
	if s.contract != null:
		s.contract.trade_lock = Contracts.TRADE_LOCK_WEEKS
	revenue.pay_bonus(self, t, bonus)
	resign_log.append({"soldier": s, "team": t, "salary": salary, "years": yrs, "year": year, "extension": extension, "bonus": bonus})
	news.resign(self, t, s, salary, yrs, extension)
	return true


## Fund an AI club keeps back before it spends on free agents, so one signing can't leave it unable to keep
## its own: a floor, plus a bonus allowance for each wanted player whose deal runs out next year.
func ai_fund_forecast(t: Team) -> int:
	var total := 2000
	var bar := _ai_keep_bar(t)
	for so in t.roster:
		if so.contract != null and so.contract.years == 1 and _ai_wants(so, bar):
			var yrs := Contracts.preferred_years(so)
			total += mini(6000, roundi(Contracts.resign_asking(so, yrs) * FreeAgency.BALANCED_BONUS * yrs / 10.0) * 10)
	return total


## Releases AI clubs have made this year to free room for a re-sign or extension: {abbrev: [year, count]}.
var ai_releases: Dictionary = {}
const AI_RELEASE_MAX := 2
## The player kept must be worth this many keep_value points more than the one released.
const AI_RELEASE_MARGIN := 3.0


## The release `t` would make to keep `s` (re-sign or extension at `ask` a year), or null: only when the
## room is short, the player kept is clearly better value (keep_value, which weighs age, upside,
## role scarcity and contract) than the one let go, the cut frees enough net of dead money, and the
## roster and its roles survive it. Core players are fair game; a deal signed or extended this year is not.
func _ai_release_pick(t: Team, s: Soldier, extension: bool, ask: int) -> Soldier:
	var shortfall := ask - _ai_salary_room(t, s, extension)
	if shortfall <= 0:
		return null
	var done: Array = ai_releases.get(t.abbrev, [year, 0])
	if int(done[0]) == year and int(done[1]) >= AI_RELEASE_MAX:
		return null
	if t.roster.size() - 1 < Team.ROSTER_SIZE - 2:
		return null
	var want := t.keep_value(s)
	var ahead := 1 if extension else 0
	var best: Soldier = null
	var best_score := -INF
	var roster: Array = t.roster.duplicate()
	roster.sort_custom(func(a: Soldier, b: Soldier): return a.id < b.id)
	for c: Soldier in roster:
		if c == s or c.player_controlled or c.contract == null or c.contract.years <= 0 or c.contract.green:
			continue
		if c.contract.signed_year >= year or c.has_extension() or c.contract.salary <= Contracts.MIN_SALARY:
			continue
		var save := Contracts.release_savings(c, ahead)
		if save < shortfall:
			continue
		var v := t.keep_value(c)
		if want - v < AI_RELEASE_MARGIN or not _roles_survive(t, c, s):
			continue
		var score := float(save) / maxf(1.0, v - 50.0)
		if score > best_score:
			best_score = score
			best = c
	return best


## Whether `t` still has a player of each role its scheme uses once `gone` leaves (`keep` stays).
func _roles_survive(t: Team, gone: Soldier, keep: Soldier) -> bool:
	for slot_id in t.scheme.slot_ids():
		var role := t.scheme.role_for_slot(slot_id)
		var have := 0
		for o in t.roster:
			if o != gone and Scheme.best_role(o.stats) == role:
				have += 1
		if have == 0 and Scheme.best_role(gone.stats) == role:
			return false
	return true


## Makes the release _ai_release_pick finds. True if one was made.
func _ai_release_for(t: Team, s: Soldier, extension: bool, ask: int) -> bool:
	var c := _ai_release_pick(t, s, extension, ask)
	if c == null:
		return false
	release_player(t, c)
	var done: Array = ai_releases.get(t.abbrev, [year, 0])
	ai_releases[t.abbrev] = [year, (int(done[1]) if int(done[0]) == year else 0) + 1]
	trades.moves.append({"year": year, "when": trades._when(self), "team": t, "soldier": c, "kind": &"cut", "to": null,
		"reason": "freed room to %s %s" % ["extend" if extension else "re-sign", s.display_name()]})
	return true


## AI tax policy: re-sign (Bird rights) or extend over the soft cap up to the tax line; cross it
## only for an AI_TAX_OVR+ player while contending, with the cash to pay a year of the tax.
func _ai_salary_room(t: Team, s: Soldier, extension: bool) -> int:
	var before := Contracts.payroll(t, year, 1) if extension else Contracts.payroll(t, cap_year()) - Contracts.cap_hold(s)
	var room := Contracts.APRON - before
	var tax_room := Contracts.TAX_LINE - before
	if s.best_ovr() >= AI_TAX_OVR and trades.mode(self, t) == Trades.CONTENDER:
		room = mini(room, tax_room + floori(maxf(0.0, revenue.cash_of(t)) / Contracts.TAX_RATE))
	else:
		room = mini(room, tax_room)
	return maxi(0, room)


func _open_free_agency() -> void:
	offseason_stage = OFF_FREE_AGENCY
	fa_day = 1
	_release_expiring()
	GreenTeam.settle_callups(self)
	news.free_agency_opens(self)
	for t in league.teams:
		if t.user_controlled:
			continue
		trades.restructure(self, t, Team.OFFSEASON_MAX)
	fa.ai_offers(self, _rng)


## Expiring soldiers who weren't re-signed leave their teams for the free-agent pool.
func _release_expiring() -> void:
	for t in league.teams:
		for s in Contracts.expiring(t):
			departures.append({"soldier": s, "team": t, "year": year})
			t.release(s)
			league.add_free_agent(s, year)


## After the draft: the best undrafted prospects turn pro as free agents, AI teams trim to the
## offseason max and get under the apron, and they bid on the new pool.
func _open_roster_review() -> void:
	offseason_stage = OFF_REVIEW
	# Saves from the old order (draft before free agency) may still hold expiring deals.
	_release_expiring()
	var undrafted: Array = draft.available()
	undrafted.sort_custom(func(a: Prospect, b: Prospect): return Draft.true_value(a) > Draft.true_value(b))
	for p in undrafted.slice(0, UNDRAFTED_TO_FA):
		league.add_free_agent(p.soldier, year)
	for t in league.teams:
		if t.user_controlled:
			continue
		# Offseason rosters may run to OFFSEASON_MAX (final cut-down to ROSTER_SIZE comes at the
		# end of camp, in start_next_season); only extreme surpluses are shopped or cut now.
		trades.restructure(self, t, Team.OFFSEASON_MAX)
		_cut_to_cap(t)
	fa.ai_offers(self, _rng)


## Releases soldiers until `team`'s payroll is under the apron (each cut still leaves dead money):
## from its less valuable half, the cheapest-to-lose player whose savings clear the overage,
## else the one who saves the most. For the user this only runs as a safety net (headless
## sims); the hub holds him in the review week until he fixes it himself (user_cap_error).
func _cut_to_cap(team: Team) -> void:
	while Contracts.apron_room(team, cap_year()) < 0 and team.roster.size() > Trades.MIN_ROSTER_OFFSEASON:
		var over := -Contracts.apron_room(team, cap_year())
		var kv := {}
		for s in team.roster:
			kv[s] = team.keep_value(s)
		var order: Array = team.roster.duplicate()
		order.sort_custom(func(a: Soldier, b: Soldier): return kv[a] < kv[b])
		var pool: Array = order.slice(0, maxi(1, order.size() / 2)).filter(func(x: Soldier) -> bool: return not x.player_controlled)
		var cut: Soldier = null
		var best_save := 0
		for s: Soldier in pool:
			var save := _cap_savings(s)
			if save >= over:
				cut = s
				break
			if save > best_save:
				best_save = save
				cut = s
		if cut == null:
			break
		release_player(team, cut)
		trades.moves.append({"year": year, "when": "Offseason", "team": team, "soldier": cut, "kind": &"cut", "to": null})
	if team.roster.size() >= team.scheme.slot_ids().size():
		team.auto_lineup()


## Cap-year money freed by releasing `s` (his salary minus the dead money it leaves).
static func _cap_savings(s: Soldier) -> int:
	if s.contract == null or s.contract.years <= 0:
		return 0
	return s.contract.salary - roundi(s.contract.salary * Contracts.DEAD_MONEY_SHARE)


## Draft order (the same every round): teams that missed the playoffs first (worst record
## first), then playoff teams by how far they went (worst record first within a round), the
## runner-up, and the champion last.
func draft_order() -> Array:
	var finish := {}
	for t in league.teams:
		finish[t] = 0
	for m in playoff_matches:
		if not m.is_played():
			continue
		var rnd: int = m.week - regular_weeks
		for t: Team in [m.home, m.away]:
			finish[t] = maxi(finish[t], rnd)
		if m.stage == STAGE_FINAL:
			finish[m.winner()] = rnd + 1
	var rows := standings()
	rows.reverse()
	var teams: Array = []
	for r in rows:
		teams.append(r.team)
	var rank := {}
	for i in teams.size():
		rank[teams[i]] = i
	teams.sort_custom(func(a: Team, b: Team) -> bool:
		if finish[a] != finish[b]:
			return finish[a] < finish[b]
		return rank[a] < rank[b])
	return teams


## Every pick of the draft, for the mock draft: the real order once set, otherwise projected
## from the current standings and playoff results.
func mock_pick_order() -> Array:
	if draft.is_started():
		return draft.order
	return trades.owned_order(draft.year, draft_order())


## Completes the draft (AI picks for everyone still on the clock, including the user).
## Roster cut-downs happen when the roster review opens. Safe to call more than once.
func finish_draft() -> void:
	if phase != PHASE_OFFSEASON:
		return
	sync_team_statics()
	if not draft.is_started():
		draft.set_order(draft_order())
		trades.apply_owners(self)
	draft.sim_to_end()
	news.draft_stories(self)


# --- internals -------------------------------------------------------------

func _begin_season() -> void:
	if draft != null and draft.is_complete():
		past_drafts.append(draft)
	last_prospect_news = []
	week = 1
	phase = PHASE_REGULAR
	champion = null
	review = null
	offseason_stage = &""
	fa_day = 0
	last_signings = []
	playoff_matches = []
	last_injuries = []
	injury_log = []
	_rng.seed = _mix([league.league_seed, year, 0x5EA5])
	playoff_seeds = {}
	_build_schedule()
	trades.new_season(self)
	rivalries.new_season()
	draft = Draft.generate(_mix([league.league_seed, year, 0xD2AF]), year, league.next_soldier_id)
	draft.league = league
	league.next_soldier_id += Draft.CLASS_SIZE
	facilities.ensure(self)
	draft.scout_points = scout_points_per_week()
	league.ensure_callsigns()
	market.begin_season(self)
	revenue.begin_season(self)
	if player_mode and player != null:
		PlayerPay.settle_bonus(self)
	news.begin_season(self)
	storylines.begin_season(self)
	newsroom.publish_preseason(self)
	_stamp_log()


func _advance() -> void:
	week += 1
	if phase == PHASE_REGULAR:
		if week > regular_weeks:
			phase = PHASE_PLAYOFFS
			_create_first_playoff_round()
		return
	# Playoffs: create the next round from this round's winners, or crown the champion.
	var last_round := matches_for_week(week - 1)
	if last_round.size() == 1:
		champion = last_round[0].winner()
		phase = PHASE_OFFSEASON
		history.append(SeasonSnapshot.capture(self))
		if player_mode and player != null:
			Stories.season_end(self)
		var rrng := RandomNumberGenerator.new()
		rrng.seed = _mix([league.league_seed, year, 0x4E71])
		Soldier.log_year = year
		Soldier.log_when = "Season review"
		review = SeasonReview.run(self, rrng)
		review_history.append(review)
		if player_mode and player != null:
			WeeklyPlan.apply_honors(self)
			Stories.honors_study(self)
			Sponsors.season_end(self)
			Assets.season_end(self)
		var retire_rng := RandomNumberGenerator.new()
		retire_rng.seed = _mix([league.league_seed, year, 0x2E71])
		var retired := Retirement.run(self, retire_rng)
		retirements.append_array(retired)
		RetiredCallsigns.process(self, retired)
		HallOfFame.run(self)
		if player_mode and player != null:
			PlayerLegacy.update(self)
		# Everyone turns a year older (and takes any age decline) the moment the offseason opens, so a
		# free agent signed now is not hit by a regression at the start of next season.
		var arng := RandomNumberGenerator.new()
		arng.seed = _mix([league.league_seed, year, 0xA6E])
		Soldier.log_year = year + 1
		Soldier.log_when = "Offseason"
		aging_report = Aging.age_league(league, arng)
		news.end_season(self)
		news.luxury_tax(self, revenue.charge_tax(self))
		news.board_review(self, revenue.board_review(self))
		news.facility_drops(self, facilities.charge_upkeep(self))
		news.dev_changes(self, review.dev_changes)
		Contracts.rollover(league, year)
		var grng := RandomNumberGenerator.new()
		grng.seed = _mix([league.league_seed, year, 0x6EE5])
		GreenTeam.season_end(self, grng)
		offseason_stage = OFF_RESIGN
		fa_day = 0
		camp = Camp.make(year)
		draft.set_order(draft_order())
		trades.apply_owners(self)
		return
	var winners: Array = []
	for m in last_round:
		winners.append(m.winner())
	_create_round(winners)


## Saves from before `history` existed: if this season is already over, snapshot it now. Earlier
## seasons were never recorded and stay missing.
func ensure_history() -> void:
	if phase != PHASE_OFFSEASON or champion == null:
		return
	for snap: SeasonSnapshot in history:
		if snap.year == year:
			return
	history.append(SeasonSnapshot.capture(self))


## Saves from before the issue #41 salary scale: rescale every contract (and club cash) once.
func ensure_economy() -> void:
	if economy_version >= Contracts.ECONOMY_VERSION:
		return
	Contracts.migrate_legacy(league, fa.offers, cap_year())
	var f := float(Contracts.SALARY_CAP) / float(Contracts.LEGACY_SALARY_CAP)
	for k in revenue.cash:
		revenue.cash[k] = float(revenue.cash[k]) * f
	economy_version = Contracts.ECONOMY_VERSION


## The playoff field in seed order: with divisions, the division winners (seeded by record) then
## the best remaining records as wild cards; otherwise the top of the table.
func playoff_field() -> Array:
	var rows := standings()
	var field: Array = []
	if has_divisions():
		var led := {}
		for r in rows:
			if not led.has(r.team.division):
				led[r.team.division] = true
				field.append(r.team)
		for r in rows:
			if field.size() >= playoff_teams:
				break
			if not field.has(r.team):
				field.append(r.team)
	else:
		for r in rows.slice(0, playoff_teams):
			field.append(r.team)
	return field


## Bracket slots by seed for a field of n: 4 -> [1,4,2,3], 8 -> [1,8,4,5,2,7,3,6].
static func bracket_order(n: int) -> Array:
	var order: Array = [1]
	var size := 1
	while size < n:
		size *= 2
		var next: Array = []
		for s in order:
			next.append(s)
			next.append(size + 1 - s)
		order = next
	return order


func _create_first_playoff_round() -> void:
	var field := playoff_field()
	playoff_seeds = {}
	for i in field.size():
		playoff_seeds[field[i]] = i + 1
	var slots: Array = []
	for seed in bracket_order(field.size()):
		slots.append(field[seed - 1])
	_create_round(slots)


## `teams` in bracket order: slot 2k plays slot 2k+1, the better seed at home. Winners keep
## bracket order, so the bracket halves never cross until the final.
func _create_round(teams: Array) -> void:
	for i in teams.size() / 2:
		var a: Team = teams[2 * i]
		var b: Team = teams[2 * i + 1]
		var m := ScheduledMatch.new()
		m.week = week
		m.stage = stage_for_week(week)
		var a_top := int(playoff_seeds.get(a, 99)) <= int(playoff_seeds.get(b, 99))
		m.home = a if a_top else b
		m.away = b if a_top else a
		m.match_seed = _match_seed(week, i)
		playoff_matches.append(m)


func _build_schedule() -> void:
	schedule = []
	_byes = []
	if has_divisions():
		_build_division_schedule()
	else:
		_build_round_robin()


## The division format (4 divisions of 5): each division plays a home-and-away round robin (10
## rounds; each team sits out 2). In the first leg the four teams sitting out meet across
## divisions (pairing A-B / C-D); in the second leg they take their bye. Two more full rounds
## pair the remaining division matchups (A-C / B-D, A-D / B-C), so every team plays 8 division
## games, one game against each other division, and has exactly one bye in 12 weeks.
## Cross-division opponents are shuffled (rivalries don't shape the schedule). Week order is shuffled per league seed + year.
func _build_division_schedule() -> void:
	var srng := RandomNumberGenerator.new()
	srng.seed = _mix([league.league_seed, year, 0x5C4E])
	var divs := divisions()
	var members := {}
	for d in divs:
		var ts: Array = division_teams(d)
		_shuffle(ts, srng)
		members[d] = ts
	var pairings: Array = [[[0, 1], [2, 3]], [[0, 2], [1, 3]], [[0, 3], [1, 2]]]
	_shuffle(pairings, srng)
	var rounds: Array = []  # each: {pairs: [[home, away]], byes: []}
	# Division round robin, circle method on 5 + a dummy slot.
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
	var bye_pairing: Array = pairings[0]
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
	for k in [1, 2]:
		var pairs: Array = []
		for dp in pairings[k]:
			var a_list: Array = members[divs[dp[0]]]
			var b_list: Array = members[divs[dp[1]]].duplicate()
			_shuffle(b_list, srng)
			for i in a_list.size():
				pairs.append([a_list[i], b_list[i]] if srng.randf() < 0.5 else [b_list[i], a_list[i]])
		rounds.append({"pairs": pairs, "byes": []})
	_shuffle(rounds, srng)
	for w in rounds.size():
		var wk: Array = []
		var pairs: Array = rounds[w]["pairs"]
		for k in pairs.size():
			var m := ScheduledMatch.new()
			m.week = w + 1
			m.stage = STAGE_REGULAR
			m.home = pairs[k][0]
			m.away = pairs[k][1]
			m.match_seed = _match_seed(w + 1, k)
			wk.append(m)
		schedule.append(wk)
		_byes.append(rounds[w]["byes"])


static func _shuffle(arr: Array, srng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := srng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## Single-division fixture: circle-method round robin (dummy BYE slot for odd counts); second
## half mirrors the first with home/away swapped. Team order shuffled per league seed + year.
func _build_round_robin() -> void:
	var order: Array = league.teams.duplicate()
	var srng := RandomNumberGenerator.new()
	srng.seed = _mix([league.league_seed, year, 0x5C4E])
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
	var rounds_needed := regular_weeks
	var w := 0
	while w < rounds_needed:
		var leg := w / half_weeks
		var idx := w % half_weeks
		var wk: Array = []
		var pairs: Array = first_half[idx]
		for k in pairs.size():
			var m := ScheduledMatch.new()
			m.week = w + 1
			m.stage = STAGE_REGULAR
			var p: Array = pairs[k]
			m.home = p[0] if leg % 2 == 0 else p[1]
			m.away = p[1] if leg % 2 == 0 else p[0]
			m.match_seed = _match_seed(w + 1, k)
			wk.append(m)
		schedule.append(wk)
		_byes.append(first_byes[idx])
		w += 1


func _match_seed(w: int, index: int) -> int:
	return _mix([league.league_seed, year, w, index])


static func _mix(parts: Array) -> int:
	var h := 1469598103934665603
	for p in parts:
		h = (h ^ int(p)) * 1099511628211
	return absi(h) % 2147483647
