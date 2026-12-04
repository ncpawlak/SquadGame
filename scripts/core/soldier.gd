class_name Soldier
extends RefCounted
## A single player/soldier. Ratings live in `stats`. Each upgradable stat group has a hidden cap
## in `group_caps`: skill points can't raise a group past its cap.
## Two development ratings, both shown:
## - `dev` (1-4 stars): how fast he gains XP. Moves with awards, performance and camp drills.
## - Potential (A-F, potential_grade()): his stat ceiling, i.e. the OVR he'd reach with every
##   group at its cap. Not stored; it falls naturally as aging lowers caps.

const INTENSITY_REST := &"rest"
const INTENSITY_LIGHT := &"light"
const INTENSITY_NORMAL := &"normal"
const INTENSITY_HEAVY := &"heavy"

## Potential grades, worst to best (index = potential_grade()).
const POTENTIAL_LETTERS := ["F", "D", "C", "B", "A"]
const POTENTIAL_A := 4
## Minimum ceiling (potential_ovr) for D, C, B and A.
const POTENTIAL_CUTOFFS := [68, 76, 83, 89]
## Dev trait range (stars).
const DEV_MIN := 1
const DEV_MAX := 4
## Old saves / league data stored a single F..A grade; it maps to stars like this.
const LEGACY_GRADE_TO_DEV := [1, 1, 2, 3, 4]

var id: int
var first_name: String
var last_name: String
var age: int
var stats: Dictionary = {}
## group id -> cap (0-99) for each of Stats.UPGRADABLE_GROUPS.
var group_caps: Dictionary = {}
## Dev trait, 1-4 stars: scales XP gain. Moves at most one star a season.
var dev: int = 2
## Season year of his last dev star change (one change per season).
var dev_year: int = 0
## Year he was drafted (0 = not a draftee). Used for Rookie of the Year.
var draft_year: int = 0
## Overall pick number he went at (0 = undrafted / unknown).
var draft_pick: int = 0
## League-news story kinds already written about him: kind -> year (see LeagueNews).
var news_tags: Dictionary = {}

# Contract / free agency
## Current deal (null = free agent, retired, or a debug soldier).
var contract: Contract = null
## Season year he entered the free-agent pool (free agents only).
var fa_since: int = 0
## Free agents lower their asking price the longer they go unsigned (1.0 = full market value).
var ask_mult: float = 1.0
## Year he retired (0 = active).
var retired_year: int = 0

# Progression (levels are internal: each one just grants skill points)
var level: int = 1
var xp: int = 0
var skill_points: int = 0
## Per-stat "usage" accumulated from match actions since the last level-up.
## Nudges how the AI spends skill points.
var usage: Dictionary = {}

## Abilities he holds (see Abilities): [{id, tier, year}] in the order earned, at most Abilities.MAX_SLOTS.
## Tier 0 = locked (keeps its slot). Kept current by Abilities.refresh.
var abilities: Array = []

# Condition
## 0-100. Builds from matches and training, recovers each week. Hurts performance above ~50
## and raises injury chance.
var fatigue: float = 0.0
## Weekly training intensity (Soldier.INTENSITY_*).
var intensity: StringName = INTENSITY_NORMAL
## Weeks left on the injury list (0 = healthy).
var injury_weeks: int = 0
var injury_name: String = ""

## Nickname shown on cards, rows and the kill feed (unique within the league; "" = none yet).
var callsign: String = ""
## Procedural portrait appearance (see Look); rolled at creation.
var look: Look = null
var face: FaceSpec = null
## Re-roll count that gives him a head no teammate has (set at league seeding; see FaceSpec.dedupe).
var face_salt := 0
## Hand-picked head from Data Edit (see FaceSpec.make_override); {} = the rolled face.
var face_override: Dictionary = {}

# Off-field
## Contract personality (see Dna); rolled lazily from the id.
var dna: Dna = null
## 0-100 trust in his current club's front office (50 = neutral). Moved by negotiations and
## kept/broken promises; resets when he joins a new club.
var trust: float = TRUST_NEUTRAL
## Active starter promise: {year, team (abbrev), games, started}; {} = none.
var promise: Dictionary = {}
## Active "keep the core" promise: {year (cap year), team (abbrev), id (teammate's soldier id),
## name}: his club won't trade or release that teammate this season. {} = none.
var keep_promise: Dictionary = {}
## Agreed in-season extension, applied when his current deal runs out (Contracts.rollover):
## yearly salary ($K) and years (0 = none), signing bonus (already paid from the club fund) and
## no-trade clause.
var ext_salary: int = 0
var ext_years: int = 0
var ext_bonus: int = 0
var ext_no_trade := false
## Season he broke off extension talks (0 = never): that offseason's re-sign talks open sour.
var ext_walked_year: int = 0
## Set when a broken promise makes him want out (trades act on it later).
var trade_request := false
## Abbrev of the last club that released him (free-agent loyalty).
var former_team := ""
## Two-letter home state ("" = unknown). Hometown DNA pulls him toward clubs near home.
var home_state := ""
## Player mode (#100): true for the user's created soldier. AI front offices never cut, trade or auto-train him.
var player_controlled := false
## Lifetime per-stat caps (stat -> rating) for a created soldier (see Archetypes.growth_caps); {} = none.
var stat_caps: Dictionary = {}
## Player mode weekly plan (see WeeklyPlan): the plan that repeats each week, whether he has ever confirmed one, the
## same for camp, study points toward the next star, brand (0-100) and the hidden talent roll (1-4) behind his caps.
var plan: Dictionary = {}
var plan_confirmed := false
var camp_plan: Dictionary = {}
var camp_plan_confirmed := false
var study_progress := 0.0
var brand := 0.0
var talent := 0
## Career-mode starting story (Backstory id); empty for league soldiers.
var backstory: StringName = &""
## Career-mode Wear (see Wear): the meter, and this season's running counters.
var wear := 0.0
var wear_fatigue_sum := 0.0
var wear_spa_sum := 0.0
var wear_weeks := 0
var wear_games := 0
var wear_injuries := 0
var wear_rehab := 0
## Career-mode growth (see CapRaise): the year of his last cap raise, the group a camp special points at, and story
## points waiting to add to the next raise.
var cap_raise_year := 0
var camp_focus: StringName = &""
var cap_story_bonus := 0
## Gear (see Gear): the bonus the equipped items have added to `stats` (stat -> points actually applied). `stats` is always the
## effective rating the sim reads; the base rating is stats minus this.
var gear_delta: Dictionary = {}
## Career-mode match warm-up (WarmUp): the pending bonus, and what is on his stats right now (only during his match).
var warmup: Dictionary = {}
var match_delta: Dictionary = {}
var warmup_last: StringName = &""
var warmup_streak := 0
## Career-mode trade requests (PlayerRequest): the season he last changed clubs, and when he may ask again.
var moved_year := 0
var request_block := 0
var trade_offers: Array = []
## True only while his own trade request is being shopped or executed (Trades.tradeable lets him go then and never otherwise).
var shopped := false
## Sponsors (v2): influence per brand (0-100), and the items a deal ever granted / he bought, as "brand:slot" keys.
var influence: Dictionary = {}
var unlocked_gear: Array = []
var owned_gear: Array = []
var meters: Dictionary = {}  # hidden ceiling meters per stat group (see CapMeters)
var assets: Dictionary = {}  # what he spent cash on (see Assets)
var foot_gear: Array = []  # items bought from a brand with no deal ("brand:slot"), they build a little influence
var trade_offers_key := 0
## Equipped items by slot: slot -> item dict (see Gear.item).
var gear_slots: Dictionary = {}
## Sponsor deals he holds (see Sponsors) and the money they have paid him.
var deals: Array = []
var offers: Array = []
## Stories waiting on an answer, the year each kind last fired, his club's current win streak and whether he is captain.
var stories: Array = []
var story_years: Dictionary = {}
var streak := 0
var captain := false
var cash := 0

# Green Team (development roster; see Team.green_team and GreenTeam)
## Reps (0..REP_MAX): practice time with the club. They reveal his potential (see potential_text).
## Soldiers from before the Green Team existed are fully known.
var reps: float = REP_MAX
## True once he has used his one send-down (a regular send-down, or returning from an injury cover).
var send_down_used := false
## Called up this season on his Green Team deal: he must sign a real contract in the re-sign
## window (the Call-Ups section) or he becomes a free agent - even if he was sent back down.
var callup_pending := false
## Full seasons spent on the Green Team (GreenTeam.MAX_SEASONS, then call him up or let him go).
var green_seasons := 0
## Id of the injured teammate he is covering for as an injury replacement (0 = none).
var injury_cover_for := 0
const REP_MAX := 12.0
const TRUST_NEUTRAL := 50.0
## Share of his team's matches a promised starter must start (missed weeks injured don't count).
const PROMISE_SHARE := 0.75

# Morale
## 0-100 (75 = neutral). Below 75 each 5-point step drops a random stat by 1-3; above 85 each
## 5-point step boosts one. Driven by playing time, results and contract fairness.
var morale: float = MORALE_NEUTRAL
var _mods_key := -999
var _mods: Dictionary = {}

const MORALE_NEUTRAL := 75.0
const MORALE_BOOST_START := 85.0
## Morale never touches the durability stats.
const MORALE_EXCLUDED: Array[StringName] = [&"injury", &"toughness"]

# Career totals
const STAT_LINE_KEYS: Array[String] = ["matches", "rounds", "kills", "deaths", "assists", "damage", "saves",
	"headshots", "shots", "hits", "mvps", "clutches", "games", "wipes", "hill_s", "caps",
	"opening_kills", "kills_short", "kills_medium", "kills_long", "kill_dist", "bursts", "fire_dist", "distance",
	"cover_s", "first_shot_s", "first_shot_n", "contest_s"]
var career := {"matches": 0, "rounds": 0, "kills": 0, "deaths": 0, "assists": 0, "damage": 0, "saves": 0,
	"headshots": 0, "shots": 0, "hits": 0, "mvps": 0, "clutches": 0, "games": 0, "wipes": 0, "hill_s": 0, "caps": 0,
	"opening_kills": 0, "kills_short": 0, "kills_medium": 0, "kills_long": 0, "kill_dist": 0, "bursts": 0, "fire_dist": 0,
	"distance": 0, "cover_s": 0, "first_shot_s": 0, "first_shot_n": 0, "contest_s": 0}
## Season year -> totals with the same keys as `career` (plus "team" abbrev).
var season_lines: Dictionary = {}
## Playoff-only share of `career` and `season_lines` (same shape, empty until a playoff match is played).
## Regular season = combined minus playoffs. Totals from before the split stay combined.
var playoff_career := {}
var playoff_season_lines: Dictionary = {}
## Career totals split by match conditions, keys "wx|<kind>|<level>|<home/away>" (weather) and "sf|<surface>|<home/away>"
## (the home field's floor). Each value has the STAT_LINE_KEYS shape; read them with StatRegistry.weather_line / surface_line.
var split_career: Dictionary = {}

## Progression history, oldest first. Each: {year, when, reason, changes: stat -> delta,
## ovr_from, ovr_to, dev_from, dev_to (-1 when his stars didn't move)}. A note (log_note) changes nothing;
## an XP payout (log_xp) adds xp and sp (skill points earned). Entries from older saves
## carry pot_from / pot_to (the old F..A grade) instead. A group-cap change adds caps: group -> [from, to]
## (and pot_from / pot_to if the grade moved).
var history: Array = []
## Where new history entries are stamped; Season keeps this current ("Week 3", "Offseason", ...).
static var log_year := 0
static var log_when := ""


func _init() -> void:
	for s in Stats.ALL:
		usage[s] = 0.0


func get_look() -> Look:
	if look == null:
		look = Look.generate(id, age, Scheme.best_role(stats))
	return look


## Photo face (see FaceSpec): rolled lazily from id and name, so it always matches the final name.
func get_face() -> FaceSpec:
	if face == null:
		face = FaceSpec.generate(id, first_name, last_name, face_salt)
		if not face_override.is_empty():
			face.apply_override(face_override)
	return face


func get_dna() -> Dna:
	if dna == null:
		dna = Dna.generate(id, age)
	return dna


func add_trust(amount: float) -> void:
	trust = clampf(trust + amount, 0.0, 100.0)


func has_extension() -> bool:
	return ext_years > 0


func clear_extension() -> void:
	ext_salary = 0
	ext_years = 0
	ext_bonus = 0
	ext_no_trade = false


static func trust_label(t: float) -> String:
	if t >= 80:
		return "Devoted"
	if t >= 62:
		return "Trusting"
	if t >= 40:
		return "Neutral"
	if t >= 20:
		return "Wary"
	return "Distrustful"


func full_name() -> String:
	return "%s %s" % [first_name, last_name]


func short_name() -> String:
	return "%s. %s" % [first_name.left(1), last_name]


## Jared "Ghost" Barrett.
func display_name() -> String:
	if callsign == "":
		return full_name()
	return "%s \"%s\" %s" % [first_name, callsign, last_name]


## GHOST (or the short name before a callsign is given).
func tag() -> String:
	return callsign.to_upper() if callsign != "" else short_name()


# --- morale -------------------------------------------------------------------

## Signed number of morale steps: -N below neutral, +N above the boost line, 0 in between.
func morale_steps() -> int:
	if morale < MORALE_NEUTRAL:
		return -int((MORALE_NEUTRAL - morale) / 5.0)
	if morale > MORALE_BOOST_START:
		return int((morale - (MORALE_BOOST_START - 5.0)) / 5.0)
	return 0


## stat -> temporary delta from morale. Deterministic per soldier and step.
func morale_mods() -> Dictionary:
	var steps := morale_steps()
	if steps == _mods_key:
		return _mods
	_mods_key = steps
	_mods = {}
	var pool: Array[StringName] = []
	for s in Stats.ALL:
		if not MORALE_EXCLUDED.has(s):
			pool.append(s)
	var dir := 1 if steps > 0 else -1
	var rng := RandomNumberGenerator.new()
	for i in absi(steps):
		rng.seed = hash([id, i, dir])
		var stat: StringName = pool[rng.randi_range(0, pool.size() - 1)]
		_mods[stat] = int(_mods.get(stat, 0)) + dir * rng.randi_range(1, 3)
	return _mods


## Chemistry bonus to each Mentality rating from linked teammates in his lineup (Relationships).
func chem_bonus() -> int:
	return Relationships.bonus_for(self)


## stat -> today's delta: morale plus lineup chemistry.
func stat_mods() -> Dictionary:
	var chem := chem_bonus()
	if chem == 0:
		return morale_mods()
	var out := morale_mods().duplicate()
	for st in Stats.group_stats(Stats.MENTALITY):
		out[st] = int(out.get(st, 0)) + chem
	return out


func eff_stat(stat: StringName) -> int:
	return clampi(int(stats[stat]) + int(stat_mods().get(stat, 0)), Stats.MIN_RATING, Stats.MAX_RATING)


## Ratings with morale and chemistry applied (what the match sim uses).
func effective_stats() -> Dictionary:
	var mods := stat_mods()
	if mods.is_empty():
		return stats
	var out := stats.duplicate()
	for s in mods:
		out[s] = clampi(int(out[s]) + int(mods[s]), Stats.MIN_RATING, Stats.MAX_RATING)
	return out


func effective_ovr_at_role(role: Scheme.Role) -> int:
	return Scheme.ovr_for_role(effective_stats(), role)


## Morale and chemistry's effect on an OVR at a role (e.g. -4 shows as "69 (-4)").
func morale_ovr_delta(role: Scheme.Role) -> int:
	return effective_ovr_at_role(role) - ovr_at_role(role)


func add_morale(amount: float) -> void:
	morale = clampf(morale + amount, 0.0, 100.0)


static func morale_label(m: float) -> String:
	if m >= 90.0:
		return "Ecstatic"
	if m >= 80.0:
		return "Happy"
	if m >= 70.0:
		return "Content"
	if m >= 55.0:
		return "Unhappy"
	return "Furious"


func get_stat(stat: StringName) -> int:
	return stats[stat]


func ovr_at_role(role: Scheme.Role) -> int:
	return Scheme.ovr_for_role(stats, role)


func best_ovr() -> int:
	return ovr_at_role(Scheme.best_role(stats))


func group_rating(group: StringName) -> int:
	return Stats.group_rating(stats, group)


func group_cap(group: StringName) -> int:
	return int(group_caps.get(group, group_rating(group)))


## The highest rating `stat` can reach: his archetype's lifetime cap if he has one, else the maximum.
func stat_cap(stat: StringName) -> int:
	return int(stat_caps.get(stat, Stats.MAX_RATING))


## Group upgrades left before the cap (0 = capped). Gear does not eat into the room: it counts the base rating.
func group_headroom(group: StringName) -> int:
	return maxi(0, group_cap(group) - Stats.group_rating(base_stats(), group))


## One stat without the gear bonus.
func base_stat(stat: StringName) -> int:
	return int(stats[stat]) - int(gear_delta.get(stat, 0)) - int(match_delta.get(stat, 0))


## All stats without the gear bonus.
func base_stats() -> Dictionary:
	if gear_delta.is_empty() and match_delta.is_empty():
		return stats
	var out := stats.duplicate()
	for st in gear_delta:
		out[st] = int(out[st]) - int(gear_delta[st])
	for st in match_delta:
		out[st] = int(out[st]) - int(match_delta[st])
	return out


## Best-role OVR without the gear bonus (what milestones and the Hall of Fame should read).
func base_ovr() -> int:
	var b := base_stats()
	return Scheme.ovr_for_role(b, Scheme.best_role(b))


## Sets the gear bonus to `bonus` (stat -> points), replacing the previous one. Ratings clamp at 99; what was actually
## added is remembered so removing the gear restores the base exactly.
func set_gear_bonus(bonus: Dictionary) -> void:
	var on_match := match_delta.duplicate()
	if not on_match.is_empty():
		set_match_bonus({})
	var keys := {}
	for st in gear_delta:
		keys[st] = true
	for st in bonus:
		keys[st] = true
	var fresh := {}
	for st in keys:
		var base := int(stats[st]) - int(gear_delta.get(st, 0))
		var now := Stats.clamp_rating(base + int(bonus.get(st, 0)))
		stats[st] = now
		if now != base:
			fresh[st] = now - base
	gear_delta = fresh
	if not on_match.is_empty():
		set_match_bonus(on_match)


## Sets the match-only warm-up bonus (stat -> points), replacing the previous one. Clamps at 99 and remembers what was
## really added so clearing it restores the ratings exactly.
func set_match_bonus(bonus: Dictionary) -> void:
	for st in match_delta:
		stats[st] = int(stats[st]) - int(match_delta[st])
	var fresh := {}
	for st in bonus:
		var base := int(stats[st])
		var now := Stats.clamp_rating(base + int(bonus[st]))
		stats[st] = now
		if now != base:
			fresh[st] = now - base
	match_delta = fresh


func is_injured() -> bool:
	return injury_weeks > 0


## Potential grade 0 (F) .. 4 (A) from his stat ceiling (potential_ovr).
func potential_grade() -> int:
	return grade_for_ceiling(potential_ovr())


static func grade_for_ceiling(ceiling: int) -> int:
	var g := 0
	for c in POTENTIAL_CUTOFFS:
		if ceiling >= c:
			g += 1
	return g


## Sort key for a POT column: letter grade first, dev stars as the tiebreak within a grade, so a C
## with 1 star beats a D with 3 stars and a D with 3 stars beats a D with 1 star.
func potential_sort_key() -> int:
	return potential_grade() * (DEV_MAX + 1) + clampi(dev, DEV_MIN, DEV_MAX)


func potential_letter() -> String:
	return POTENTIAL_LETTERS[potential_grade()]


## Potential grade range the club knows, revealed by reps: [low, high] grade indexes. Under 4 reps
## nothing (F..A), 4+ three grades, 8+ two, REP_MAX the exact grade. The window is fixed per player
## (by id) so it doesn't jitter, but always contains his real grade.
func potential_range() -> Array:
	var g := potential_grade()
	var top := POTENTIAL_LETTERS.size() - 1
	if reps >= REP_MAX:
		return [g, g]
	if reps >= 8.0:
		var lo := clampi(g - id % 2, 0, top - 1)
		return [lo, lo + 1]
	if reps >= 4.0:
		var lo2 := clampi(g - id % 3, 0, top - 2)
		return [lo2, lo2 + 2]
	return [0, top]


## Potential as the club knows it (see potential_range): under 4 reps "?", 4+ a three-letter range
## ("C-A"), 8+ two letters ("B/A"), REP_MAX the exact letter.
func potential_text() -> String:
	var r := potential_range()
	if reps >= REP_MAX:
		return POTENTIAL_LETTERS[r[0]]
	if reps >= 8.0:
		return "%s/%s" % [POTENTIAL_LETTERS[r[0]], POTENTIAL_LETTERS[r[1]]]
	if reps >= 4.0:
		return "%s-%s" % [POTENTIAL_LETTERS[r[0]], POTENTIAL_LETTERS[r[1]]]
	return "?"


## True once his reps fully reveal his potential.
func potential_known() -> bool:
	return reps >= REP_MAX


func add_reps(amount: float) -> void:
	reps = clampf(reps + amount, 0.0, REP_MAX)


## "★★★" for dev 3 (text fallback where the insignia graphic doesn't fit).
static func dev_stars(stars: int) -> String:
	return "★".repeat(clampi(stars, DEV_MIN, DEV_MAX))


func dev_text() -> String:
	return dev_stars(dev)


## Moves his dev trait by `delta` stars (clamped 1-4) and stamps the season. Returns the change.
func change_dev(delta: int, year: int) -> int:
	var to := clampi(dev + delta, DEV_MIN, DEV_MAX)
	var moved := to - dev
	if moved != 0:
		dev = to
		dev_year = year
	return moved


## True if his dev trait already moved this season.
func dev_changed_in(year: int) -> bool:
	return dev_year == year and year > 0


## Save migration: old saves stored the F..A grade in `potential`.
func _migrate_prop(prop: String, val: Variant) -> void:
	if prop == "potential" and typeof(val) == TYPE_INT:
		dev = LEGACY_GRADE_TO_DEV[clampi(int(val), 0, LEGACY_GRADE_TO_DEV.size() - 1)]


## Ratings if every upgradable group reached its cap (each stat raised by the group's headroom).
func potential_stats() -> Dictionary:
	var out := stats.duplicate()
	for g in Stats.UPGRADABLE_GROUPS:
		var room := group_headroom(g)
		for s in Stats.group_stats(g):
			out[s] = mini(Stats.MAX_RATING, int(stats[s]) + room)
	return out


## Best-role OVR at full potential.
func potential_ovr() -> int:
	var p := potential_stats()
	return Scheme.ovr_for_role(p, Scheme.best_role(p))


func add_usage(stat: StringName, amount: float) -> void:
	usage[stat] += amount


## Records a progression event (stat deltas and/or a dev star change) in `history`, stamped with
## the current log_year / log_when. Repeats of the same reason at the same stamp are merged.
## `ovr_before` is best_ovr() before the change was applied.
func log_progress(reason: String, changes: Dictionary, ovr_before: int, dev_from := -1, dev_to := -1) -> void:
	var deltas := {}
	for st in changes:
		if int(changes[st]) != 0:
			deltas[st] = int(changes[st])
	if not deltas.is_empty():
		Abilities.refresh(self)
	if deltas.is_empty() and dev_from == dev_to:
		return
	if not history.is_empty() and dev_from == dev_to:
		var last: Dictionary = history[-1]
		if last["year"] == log_year and last["when"] == log_when and last["reason"] == reason and not history_has_grade_change(last):
			for st in deltas:
				last["changes"][st] = int(last["changes"].get(st, 0)) + deltas[st]
			last["ovr_to"] = best_ovr()
			return
	history.append({"year": log_year, "when": log_when, "reason": reason, "changes": deltas,
		"ovr_from": ovr_before, "ovr_to": best_ovr(), "dev_from": dev_from, "dev_to": dev_to})


## Records a note with no rating change (e.g. a dev star the Sports Science Lab kept).
func log_note(reason: String) -> void:
	history.append({"year": log_year, "when": log_when, "reason": reason, "changes": {},
		"ovr_from": best_ovr(), "ovr_to": best_ovr(), "dev_from": -1, "dev_to": -1})


## Records a one-time XP payout (e.g. a season honor): `report` is a Progression.gain_xp report.
func log_xp(reason: String, report: Dictionary) -> void:
	history.append({"year": log_year, "when": log_when, "reason": reason, "changes": {},
		"ovr_from": best_ovr(), "ovr_to": best_ovr(), "dev_from": -1, "dev_to": -1,
		"xp": int(report.get("xp", 0)), "sp": int(report.get("points", 0))})


## Records a group-cap change (applied already): "caps" holds group -> [from, to], plus the potential
## grade if it moved. `ovr_before` / `pot_before` are best_ovr() / potential_grade() before the change.
func log_cap(reason: String, group: StringName, from: int, to: int, ovr_before: int, pot_before: int) -> void:
	var e := {"year": log_year, "when": log_when, "reason": reason, "changes": {}, "caps": {group: [from, to]},
		"ovr_from": ovr_before, "ovr_to": best_ovr(), "dev_from": -1, "dev_to": -1}
	if potential_grade() != pot_before:
		e["pot_from"] = pot_before
		e["pot_to"] = potential_grade()
	history.append(e)


## Season rollover housekeeping: every season strictly before `before_year` keeps ONE "Season XP" line (all its XP and skill points,
## with the names of its honors in `honors`) and ONE "Season rating gains" line (the summed stat changes). Entries that moved dev stars,
## the potential grade or a group cap, and plain notes, are kept as they are. Each collapsed line sits where its season's first
## such entry was. Idempotent; entries from older saves (no xp / sp keys) are fine.
func collapse_history(before_year: int) -> void:
	var out: Array = []
	var xp_line := {}   # year -> collapsed XP line (also in `out`)
	var rate_line := {}  # year -> collapsed rating line
	for e: Dictionary in history:
		var y := int(e.get("year", 0))
		if y >= before_year or history_has_grade_change(e) or e.has("caps"):
			out.append(e)
			continue
		var is_xp := e.has("xp") or e.has("sp")
		var changes: Dictionary = e.get("changes", {})
		if is_xp:
			var line: Dictionary = xp_line.get(y, {})
			if line.is_empty():
				line = {"year": y, "when": "Season", "reason": "Season XP", "changes": {}, "ovr_from": int(e.get("ovr_from", 0)),
					"ovr_to": int(e.get("ovr_to", 0)), "dev_from": -1, "dev_to": -1, "xp": 0, "sp": 0, "honors": []}
				xp_line[y] = line
				out.append(line)
			line["xp"] = int(line["xp"]) + int(e.get("xp", 0))
			line["sp"] = int(line["sp"]) + int(e.get("sp", 0))
			line["ovr_to"] = int(e.get("ovr_to", line["ovr_to"]))
			var names: Array = line["honors"]
			for n in e.get("honors", []):
				if not names.has(n):
					names.append(n)
			var reason := String(e.get("reason", ""))
			if reason.begins_with("Honor XP: "):
				reason = reason.substr(10).replace(" (+Marketing Team)", "")
			elif not reason.ends_with("(Marketing Team)"):
				reason = ""
			if reason != "" and not names.has(reason):
				names.append(reason)
		elif not changes.is_empty():
			var line: Dictionary = rate_line.get(y, {})
			if line.is_empty():
				line = {"year": y, "when": "Season", "reason": "Season rating gains", "changes": {}, "ovr_from": int(e.get("ovr_from", 0)),
					"ovr_to": int(e.get("ovr_to", 0)), "dev_from": -1, "dev_to": -1}
				rate_line[y] = line
				out.append(line)
			var sums: Dictionary = line["changes"]
			for st in changes:
				sums[st] = int(sums.get(st, 0)) + int(changes[st])
			line["ovr_to"] = int(e.get("ovr_to", line["ovr_to"]))
		else:
			out.append(e)  # a note
	history = out


## True if a history entry moved his dev stars or his potential grade (a cap change, or the retired
## grade in old saves).
static func history_has_grade_change(e: Dictionary) -> bool:
	return int(e.get("dev_from", -1)) != int(e.get("dev_to", -1)) or int(e.get("pot_from", -1)) != int(e.get("pot_to", -1))
