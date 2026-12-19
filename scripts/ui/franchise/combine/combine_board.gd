class_name CombineBoard
extends RefCounted
## Shared bits for the Combine 2.0 scout card (ScoutCard) and live board (Jumbotron): station names, colours, text
## formats, contract checks and stub data.
##
## Data contract (produced by the Combine scoring core, CombineDay on its branch; consumed here as-is):
##   Rep result:       {station: StringName, task: StringName, stat: StringName, raw: Dictionary, score: float (0-100),
##                      best: float, tries_left: int, band_before: Vector2i, band_after: Vector2i, scout_line: String,
##                      draft_round_before: int, draft_round_after: int}
##     optional extras the core also sends: label (task name), detail (one line of raw numbers), new_best, practice,
##                      rep (1-based), ovr_before/ovr_after, draft_range_after (Vector2i rounds)
##   Leaderboard row:  {name: String, is_player: bool, overall: float, percentile: float,
##                      per_station: Dictionary (station -> score), draft_round: int}
##     optional extras: rank, archetype, arch_short, stations_done, draft_range (Vector2i rounds)
## Rounds run 1..Draft.ROUNDS; UNDRAFTED (one past the last) or anything outside that reads "Undrafted".
## The stub_* generators return the same shapes, so the UI can be built and shot without the scorer.

const REP_KEYS: Array[String] = ["station", "task", "stat", "raw", "score", "best", "tries_left", "band_before",
	"band_after", "scout_line", "draft_round_before", "draft_round_after"]
const ROW_KEYS: Array[String] = ["name", "is_player", "overall", "percentile", "per_station", "draft_round"]
const UNDRAFTED := Draft.ROUNDS + 1

## Board station ids (CombineDay.BOARD_ORDER), in walking order.
const STATION_ORDER: Array[StringName] = [&"range", &"weapons_lab", &"gauntlet", &"ruck", &"shoot_house", &"hill"]
## Columns the board shows when no row has scored anything outside them.
const DEFAULT_STATIONS: Array[StringName] = [&"range", &"weapons_lab", &"gauntlet", &"ruck", &"shoot_house", &"hill"]
const STATION_TITLES := {
	&"range": "Marksmanship Range", &"weapons_lab": "Weapons Lab", &"gauntlet": "Gauntlet",
	&"shoot_house": "Shoot House", &"hill": "Hill", &"lab": "Weapons Lab", &"ruck": "Ruck Track",
}
const STATION_SHORT := {
	&"range": "RANGE", &"weapons_lab": "LAB", &"gauntlet": "GAUNT", &"shoot_house": "HOUSE", &"hill": "HILL",
	&"lab": "LAB", &"ruck": "RUCK",
}
## Stub only: which stats each board station's tasks score (as CombineDay.board_tasks).
const STATION_STATS := {
	&"range": [Stats.SHORT_ACC, Stats.MEDIUM_ACC, Stats.LONG_ACC],
	&"weapons_lab": [Stats.RELOAD, Stats.GROUPING, Stats.SWAY],
	&"gauntlet": [Stats.SPEED, Stats.AGILITY, Stats.STRENGTH],
	&"ruck": [Stats.ENDURANCE],
	&"shoot_house": [Stats.AWARENESS, Stats.TEAMWORK, Stats.COMPOSURE],
	&"hill": [Stats.BREACH, Stats.ANCHOR, Stats.OBJ_IQ],
}
## Task names by stat, for reps without the core's "label" (the stat's own label is long: "Reload Speed").
const TASK_TITLES := {
	Stats.SHORT_ACC: "10 m string", Stats.MEDIUM_ACC: "25 m string", Stats.LONG_ACC: "50 m string",
	Stats.RELOAD: "Reload", Stats.GROUPING: "Grouping", Stats.SWAY: "Sway",
	Stats.SPEED: "40 m dash", Stats.AGILITY: "Cone course", Stats.STRENGTH: "Sled push", Stats.ENDURANCE: "Ruck lap",
	Stats.AWARENESS: "Room clear", Stats.TEAMWORK: "Colour call", Stats.COMPOSURE: "Strobe room",
	Stats.BREACH: "Assault", Stats.ANCHOR: "Hold", Stats.OBJ_IQ: "Rotate and retake",
}
const ORANGE := Color("#f59e0b")
const OLIVE := Color("#6b7a3a")


# --- names & formats -----------------------------------------------------------------------------

static func station_title(id: StringName) -> String:
	return STATION_TITLES.get(id, String(id).capitalize())


static func station_short(id: StringName) -> String:
	return STATION_SHORT.get(id, String(id).to_upper().left(5))


static func task_title(rep: Dictionary) -> String:
	if String(rep.get("label", "")) != "":
		return String(rep["label"])
	var stat: StringName = rep.get("stat", &"")
	if TASK_TITLES.has(stat):
		return TASK_TITLES[stat]
	if Stats.LABELS.has(stat):
		return Stats.LABELS[stat]
	return String(rep.get("task", stat)).capitalize()


## Score colour: green when strong, white in the middle, orange when weak (the card and the board agree).
static func score_color(score: float) -> Color:
	if score >= 70.0:
		return UiKit.GOOD
	if score >= 50.0:
		return UiKit.TEXT
	return ORANGE


static func pct_text(score: float) -> String:
	return "%d%%" % roundi(score)


static func is_drafted(r: int) -> bool:
	return r >= 1 and r <= Draft.ROUNDS


static func round_text(r: int) -> String:
	return "Rd %d" % r if is_drafted(r) else "Undrafted"


## A projected range of rounds: "Rd 1-2", "Rd 3" when it is one round, "Rd 3-Undrafted", "Undrafted".
static func range_text(rng: Vector2i) -> String:
	var a := mini(round_rank(rng.x), round_rank(rng.y))
	var b := maxi(round_rank(rng.x), round_rank(rng.y))
	if a == b:
		return round_text(a)
	if not is_drafted(b):
		return "Rd %d-Undrafted" % a
	return "Rd %d-%d" % [a, b]


## The rep's new-best flag (the core sends one), else score >= best.
static func is_new_best(rep: Dictionary) -> bool:
	if rep.has("new_best"):
		return bool(rep["new_best"])
	return float(rep["score"]) > 0.0 and float(rep["score"]) >= float(rep["best"])


## One line of raw numbers: the core's "detail", else raw_text of a flat raw Dictionary.
static func detail_text(rep: Dictionary) -> String:
	if String(rep.get("detail", "")) != "":
		return String(rep["detail"])
	return raw_text(rep["raw"]) if rep["raw"] is Dictionary else ""


## Board tags for archetype ids (the archetype data has no short code; the first letters read badly: RUNN, OBJE).
const ARCH_SHORT := {
	&"breacher": "BRE", &"bruiser": "BRU", &"rusher": "RSH", &"gunslinger": "GUN", &"wall": "WAL",
	&"sniper": "SNP", &"shotcaller": "SHC", &"marksman": "MRK", &"anchor": "ANC", &"overwatch": "OVW",
	&"runner": "RUN", &"skirmisher": "SKR", &"objective_hunter": "OBJ", &"scout": "SCT", &"utility": "UTL",
}


## Archetype tag for the board: the row's arch_short when the core sends one, else ARCH_SHORT for its archetype id.
static func arch_text(row: Dictionary) -> String:
	if String(row.get("arch_short", "")) != "":
		return String(row["arch_short"])
	var id := StringName(str(row.get("archetype", "")))
	if id == &"":
		return ""
	if ARCH_SHORT.has(id):
		return ARCH_SHORT[id]
	var a := Archetypes.find(id)
	return String(a.get("name", id)).left(3).to_upper()


## Rounds as a rank where smaller is better (undrafted sorts after the last round).
static func round_rank(r: int) -> int:
	return r if is_drafted(r) else Draft.ROUNDS + 1


## Rounds climbed from `before` to `after` (positive = better stock).
static func round_delta(before: int, after: int) -> int:
	return round_rank(before) - round_rank(after)


static func delta_text(d: int) -> String:
	if d > 0:
		return "▲%d" % d
	if d < 0:
		return "▼%d" % -d
	return ""


static func delta_color(d: int) -> Color:
	return UiKit.GOOD if d > 0 else (UiKit.BAD if d < 0 else UiKit.MUTED)


## The task's raw numbers in one line: the scorer's "summary" if it sends one, else "key value" pairs.
static func raw_text(raw: Dictionary) -> String:
	if raw.has("summary"):
		return String(raw["summary"])
	var parts: Array[String] = []
	var keys := raw.keys()
	keys.sort()
	for k in keys:
		var v = raw[k]
		var vs := ("%.2f" % v).rstrip("0").rstrip(".") if v is float else str(v)
		parts.append("%s %s" % [String(k).replace("_", " "), vs])
	return " - ".join(parts)


static func band_label(b: Vector2i) -> String:
	return "%d-%d" % [b.x, b.y]


## "projected range 62-70 (↑ from 55-63)", or just the range when the band did not move.
static func band_text(before: Vector2i, after: Vector2i) -> String:
	var s := "projected range " + band_label(after)
	if before == after:
		return s
	var arrow := "↑" if (after.x + after.y) >= (before.x + before.y) else "↓"
	return s + " (%s from %s)" % [arrow, band_label(before)]


# --- contract checks -----------------------------------------------------------------------------

static func missing_keys(d: Dictionary, keys: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for k in keys:
		if not d.has(k):
			out.append(k)
	return out


static func is_rep(d: Dictionary) -> bool:
	return missing_keys(d, REP_KEYS).is_empty()


static func is_row(d: Dictionary) -> bool:
	return missing_keys(d, ROW_KEYS).is_empty()


## Board columns: the default six, plus any other station a row has scored (known ones in walking order).
static func columns_for(rows: Array) -> Array[StringName]:
	var seen := {}
	for r in rows:
		for k in (r as Dictionary).get("per_station", {}):
			seen[StringName(k)] = true
	var cols: Array[StringName] = []
	for s in STATION_ORDER:
		if DEFAULT_STATIONS.has(s) or seen.has(s):
			cols.append(s)
	for s in seen:
		if not cols.has(s):
			cols.append(s)
	return cols


# --- stub data (same shape as the scoring core) ---------------------------------------------------

const STUB_LINES := [
	"Hands are quick. Breathe through the plate rack next time.",
	"Good tempo. Your first shot is still a beat late.",
	"That's a pro rep. Do it again and I'll write it in ink.",
	"You rushed the last stage. Slow is smooth.",
	"Solid. Nothing flashy, nothing I can't coach.",
]
const STUB_NAMES := ["D. Okafor", "M. Vance", "T. Lindqvist", "R. Sato", "A. Brennan", "K. Mbeki", "L. Moreau",
	"S. Ivanova", "P. Quinn", "J. Alvarez", "N. Haddad", "E. Kowalski", "C. Duarte", "O. Larsen", "B. Achebe",
	"F. Romano", "G. Tanaka", "H. Novak", "I. Petrov", "V. Castillo", "W. Chen", "Y. Nakamura", "Z. Ferreira",
	"Q. Abara", "U. Lindgren", "X. Molina", "D. Mensah", "R. Kaur", "T. Brooks", "M. Silva", "A. Varga"]


## One rep result. `seed` picks the raw numbers and the scout line.
static func stub_rep(station: StringName, stat: StringName, score: float, tries_left: int, seed := 1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var prior := clampf(score - rng.randf_range(-8.0, 16.0), 0.0, 100.0)
	var before := Combine.raw_band(prior / 100.0, 90)
	var after := Combine.raw_band(maxf(prior, score) / 100.0, 90)
	var hits := rng.randi_range(12, 18)
	var round_before := rng.randi_range(2, 4)
	var round_after := clampi(round_before - (1 if score >= 70.0 else 0) + (1 if score < 40.0 else 0), 1, UNDRAFTED)
	var best := maxf(prior, score)
	return {
		"station": station, "task": StringName(String(stat) + "_drill"), "stat": stat,
		"raw": {"hits": hits, "secs": snappedf(rng.randf_range(18.0, 34.0), 0.1)},
		"score": score, "best": best, "tries_left": tries_left,
		"band_before": before, "band_after": after, "scout_line": STUB_LINES[rng.randi() % STUB_LINES.size()],
		"draft_round_before": round_before, "draft_round_after": round_after,
		"label": TASK_TITLES.get(stat, String(stat).capitalize()),
		"detail": "%d / 18 hits - %.1f s" % [hits, rng.randf_range(18.0, 34.0)],
		"new_best": score > 0.0 and score >= best, "practice": false,
		"rep": clampi(Combine.TRIES - tries_left, 1, Combine.TRIES),
		"draft_range_after": Vector2i(maxi(1, round_after - (1 if score >= 75.0 else 0)), round_after),
	}


## One rep per task of a station, as the card gets them after a run. Weapons Lab with the default seed reproduces
## the approved mockup's numbers.
static func stub_station_reps(station := &"weapons_lab", tries_left := 2, seed := 3) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var reps: Array = []
	var stats: Array = STATION_STATS.get(station, [Stats.RELOAD])
	for i in stats.size():
		reps.append(stub_rep(station, stats[i], roundf(rng.randf_range(38.0, 86.0)), tries_left, seed * 31 + i))
	if station == &"weapons_lab" and seed == 3:
		_mockup_lab(reps)
	return reps


static func _mockup_lab(reps: Array) -> void:
	var fixed := [
		[78.0, Vector2i(55, 63), Vector2i(62, 70), "4 / 5 perfect - 1 fumble"],
		[61.0, Vector2i(57, 65), Vector2i(57, 65), "avg spread 3.2 cm - 18 / 18 hits"],
		[44.0, Vector2i(50, 58), Vector2i(50, 58), "3 of 6 plates on cue - breath ran out twice"],
	]
	for i in mini(reps.size(), fixed.size()):
		var r: Dictionary = reps[i]
		r["score"] = fixed[i][0]
		r["best"] = fixed[i][0]
		r["band_before"] = fixed[i][1]
		r["band_after"] = fixed[i][2]
		r["raw"] = {"presses": [], "groups": []}
		r["detail"] = fixed[i][3]
		r["new_best"] = true
		r["scout_line"] = STUB_LINES[0]
		r["draft_round_before"] = 3
		r["draft_round_after"] = 2
		r["draft_range_after"] = Vector2i(2, 2)


## A whole board: `count` prospects, sorted best first. `done` is how many stations (in walking order) the player
## has finished; the others have finished between done - 1 and all of them.
static func stub_leaderboard(count := 32, seed := 7, player_name := "J. Carter", done := 3) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var archs := Archetypes.all()
	var rows: Array = []
	for i in count:
		var is_player := i == 0
		var skill := 80.0 if is_player else rng.randf_range(55.0, 88.0)
		var n := done if is_player else rng.randi_range(maxi(0, done - 1), DEFAULT_STATIONS.size())
		var per := {}
		for j in n:
			per[DEFAULT_STATIONS[j]] = roundf(clampf(skill + rng.randf_range(-12.0, 12.0), 20.0, 99.0))
		var name: String = player_name if is_player else STUB_NAMES[(i - 1) % STUB_NAMES.size()]
		var row := {"name": name, "is_player": is_player, "overall": 0.0, "percentile": 0.0, "per_station": per,
			"draft_round": UNDRAFTED, "stations_done": n}
		if not archs.is_empty():
			var a: Dictionary = archs[rng.randi() % archs.size()]
			row["archetype"] = StringName(a["id"])
			if not is_player:
				row["arch_short"] = arch_text({"archetype": StringName(a["id"])})
		rows.append(row)
	return rank_rows(rows)


## Fills overall (mean of scored stations), rank, percentile, a draft round from the rank and a draft range (the
## player's spans a round, like the core's projection), then sorts best first. The scorer does this for real; the
## stub and the tests use it to keep rows consistent.
static func rank_rows(rows: Array) -> Array:
	for r in rows:
		var per: Dictionary = r["per_station"]
		var sum := 0.0
		for k in per:
			sum += float(per[k])
		r["overall"] = snappedf(sum / per.size(), 0.1) if per.size() > 0 else 0.0
	rows.sort_custom(func(a, b): return a["overall"] > b["overall"])
	var n := rows.size()
	for i in n:
		var pct := 100.0 * float(n - 1 - i) / float(maxi(1, n - 1))
		var rd := 1 if pct >= 75.0 else (2 if pct >= 50.0 else (3 if pct >= 25.0 else UNDRAFTED))
		rows[i]["rank"] = i + 1
		rows[i]["percentile"] = roundf(pct)
		rows[i]["draft_round"] = rd
		var hi := mini(rd + 1, UNDRAFTED) if bool(rows[i]["is_player"]) else rd
		rows[i]["draft_range"] = Vector2i(rd, hi)
	return rows


## Ticker lines under the board: [{tag, color, text}].
static func stub_ticker() -> Array:
	return [
		{"tag": "LIVE", "color": ORANGE, "text": "M. Vance just posted 80 in the SHOOT HOUSE"},
		{"tag": "TOP", "color": UiKit.GOOD, "text": "Fastest 40 m dash today: R. Sato 4.62 s"},
	]
