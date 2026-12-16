class_name CareerScrimmage
extends RefCounted
## Career mode's camp scrimmage. The player's club is AI-run, so its staff pick the ten (OVR now, projected OVR, potential,
## dev stars and whether he starts, plus a little seeded noise) and he may well be left out. Picked: he plays it like a
## normal match (PilotMode). Left out: he can watch it or sim it. Skipped: it is simmed when camp closes. Either way the
## club's AI stand-in (Scrimmage.ai_equivalent) is replaced by the real match, so nobody gets scrimmage XP twice.

const SALT := 0x5C41
const W_OVR := 0.6
const W_PROJ := 0.25
const W_POT := 0.15
const W_DEV := 1.0
const STARTER_BONUS := 2.0
const NOISE := 1.5
const PROJ_YEARS := 2


## His club while it is in camp and he is on it (null otherwise).
static func club(season: Season) -> Team:
	if not season.player_mode or season.player == null or season.camp == null or not season.camp_open():
		return null
	if PlayerFreeAgency.is_free_agent(season) or PlayerFreeAgency.is_over(season):
		return null
	var t := season.player_team
	if t == null or not t.org().has(season.player):
		return null
	return t


## "" when the scrimmage can still be played, otherwise why not.
static func block(season: Season) -> String:
	var t := club(season)
	if t == null:
		return "There is no camp scrimmage for you right now."
	if not season.camp.scrimmage.is_empty():
		return "The scrimmage has already been played this camp."
	var n := Scrimmage.healthy_pool(t).size()
	if n < Scrimmage.SIDE * 2:
		return "The club needs %d healthy players for a scrimmage (it has %d)." % [Scrimmage.SIDE * 2, n]
	return ""


static func pending(season: Season) -> bool:
	return block(season) == ""


## How the staff rate `s` for the scrimmage. Deterministic: the noise is seeded by league, year, club and soldier.
static func rate(season: Season, t: Team, s: Soldier) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = Season._mix([season.league.league_seed, season.year, t.id, s.id, SALT])
	var ovr := s.best_ovr()
	var proj := Trades.projected_ovr(s, PROJ_YEARS)
	var pot := maxi(s.potential_ovr(), ovr)
	var starter := t.starters().has(s)
	var score := ovr * W_OVR + proj * W_PROJ + pot * W_POT + (s.dev - 2) * W_DEV + (STARTER_BONUS if starter else 0.0)
	score += rng.randf_range(-NOISE, NOISE)
	return {"soldier": s, "score": score, "ovr": ovr, "proj": roundi(proj), "dev": s.dev, "starter": starter}


## The staff's call: every healthy org player ranked, the top ten picked and snake-split into two fives by OVR.
## {"rows", "picked", "blue", "red", "in", "rank", "of", "why"}; "rank" is his place (0 when injured).
static func selection(season: Season) -> Dictionary:
	var t := club(season)
	if t == null:
		return {}
	var rows: Array = []
	for s in Scrimmage.healthy_pool(t):
		rows.append(rate(season, t, s))
	rows.sort_custom(func(a, b): return a["score"] > b["score"] if a["score"] != b["score"] else a["soldier"].id < b["soldier"].id)
	var picked: Array = rows.slice(0, Scrimmage.SIDE * 2).map(func(r): return r["soldier"])
	var by_ovr := picked.duplicate()
	by_ovr.sort_custom(func(a: Soldier, b: Soldier): return a.best_ovr() > b.best_ovr() if a.best_ovr() != b.best_ovr() else a.id < b.id)
	var blue: Array = []
	var red: Array = []
	for i in by_ovr.size():
		(blue if i % 4 == 0 or i % 4 == 3 else red).append(by_ovr[i])
	var rank := 0
	for i in rows.size():
		if rows[i]["soldier"] == season.player:
			rank = i + 1
	var sel := {"rows": rows, "picked": picked, "blue": blue, "red": red, "in": picked.has(season.player), "rank": rank, "of": rows.size()}
	sel["why"] = _why(season, sel)
	return sel


static func _why(season: Season, sel: Dictionary) -> String:
	var rows: Array = sel["rows"]
	var cut := Scrimmage.SIDE * 2
	if int(sel["rank"]) == 0:
		return "You are injured and sit this one out."
	if rows.size() < cut:
		return "The club doesn't have %d healthy players, so there is no scrimmage." % cut
	var me: Dictionary = rows[int(sel["rank"]) - 1]
	var team := "Team Blue" if sel["blue"].has(season.player) else "Team Red"
	if sel["in"]:
		return "The staff picked you for %s: #%d of %d in camp (the top %d play)." % [team, sel["rank"], sel["of"], cut]
	var last: Dictionary = rows[cut - 1]
	return "Left out: #%d of %d in camp. %s (%d OVR) was the last of the %d picked; you are %d OVR. Raise your OVR or dev to climb." % [
		sel["rank"], sel["of"], last["soldier"].short_name(), last["ovr"], cut, me["ovr"]]


## The scrimmage fixture for the staff's fives. Its seed is derived, so watching or simming never moves the season RNG.
static func make_match(season: Season) -> ScheduledMatch:
	var sel := selection(season)
	if sel.is_empty() or sel["picked"].size() < Scrimmage.SIDE * 2:
		return null
	var t := club(season)
	return Scrimmage.make_match(t, sel["blue"], sel["red"], Season._mix([season.league.league_seed, season.year, t.id, SALT, 1]))


## Sims it now (the "Sim" button, and camp closing with it unplayed). Returns the report ({} when it can't be played).
static func sim(season: Season) -> Dictionary:
	if not pending(season):
		return {}
	var m := make_match(season)
	return Scrimmage.finish(season, m, m.play(), true)


## Season._run_camps for an AI club: his club plays (or has played) the real scrimmage; every other club gets the stand-in.
static func ai_camp(season: Season, t: Team, rng: RandomNumberGenerator) -> void:
	if season.player_mode and t == club(season):
		sim(season)
		return
	Scrimmage.ai_equivalent(season, t, rng)
