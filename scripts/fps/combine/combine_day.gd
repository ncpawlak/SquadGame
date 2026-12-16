class_name CombineDay
extends RefCounted
## Combine 2.0: one combine day at the Combine Center. Wraps the career's `Combine` (tries, best scores, bands, the
## OVR cap and finalize stay exactly as they are) and adds what the 3D day shows: per-rep results for the scout card,
## a projected draft round, and a leaderboard against the NPC prospects (CombineField).
##
## A station rep is one Combine try of the station's group: `record_rep(station, raws)` scores every task the station
## reported (raws: task -> raw Dictionary, see CombineScoring) and returns one rep result per task:
##   {station, task, stat, raw, score (0..100), best (0..100), tries_left, band_before, band_after (Vector2i),
##    scout_line, draft_round_before, draft_round_after,
##    + label, detail, new_best, rep (1-based try), practice, ovr_before, ovr_after, draft_range_after}
## Tasks the station didn't report keep their best untouched. A practice rep (`practice = true`) is scored the same
## and shows where the band would have gone, but uses no try and records nothing.
##
## A scored rep spends its try when its scored part starts (range hot, start gun): `begin_rep(station)`. The
## record_rep that follows lands on that try; `forfeit_rep(station)` (aborted after the start) keeps it spent with the best
## untouched. Without begin_rep, record_rep spends the try itself.
##
## Sub-stations (SUB_STATIONS) have their own TRIES but score some of another station's tasks: the Ruck Track runs the
## Gauntlet's ruck task (Endurance, a Physicality stat), yet a lap spends a ruck try, never a Gauntlet one (and a Gauntlet
## rep never spends a ruck try). On the board the ruck is its own station (BOARD_ORDER): the Gauntlet's score is its
## dash, cones and sled only.
##
## Leaderboard rows (`leaderboard(progress, station)`):
##   {name, is_player, overall (0..100), percentile (0..100), per_station (station -> 0..100, run stations only),
##    draft_round, + archetype, rank, stations_done, draft_range}
## A station's score is the mean of its tasks' best reps; overall is the mean over stations run. Draft rounds are
## 1..Draft.ROUNDS, or CombineField.UNDRAFTED. The player's projection uses only his visible bands.

## Facility station -> {station (the scoring station its tasks belong to), tasks}: its own try budget (Combine.tries
## under the sub-station's id).
const SUB_STATIONS := {&"ruck": {"station": &"gauntlet", "tasks": [&"ruck"]}}
## Leaderboard / jumbotron stations in walking order (the facility's six, the ruck after the Gauntlet).
const BOARD_ORDER: Array[StringName] = [&"range", &"weapons_lab", &"gauntlet", &"ruck", &"shoot_house", &"hill"]

var combine: Combine
var field: CombineField
var player_name := "You"
## Every rep result recorded, in order (practice reps included).
var reps: Array[Dictionary] = []
## Scored tries aborted after their start: {station, rep (1-based try)}.
var forfeits: Array[Dictionary] = []
## Stations whose scored rep has begun (begin_rep) and not yet been recorded or forfeited.
var _live := {}


static func make(c: Combine, seed_value: int, name := "You", npc_count := CombineField.NPC_COUNT) -> CombineDay:
	var day := CombineDay.new()
	day.combine = c
	day.player_name = name
	day.field = CombineField.build(seed_value, npc_count)
	return day


static func _raw_for(raws: Dictionary, task: StringName) -> Variant:
	if raws.has(task):
		return raws[task]
	return raws.get(String(task))


## The scoring station whose tasks `station` runs (itself unless it is a sub-station).
static func scoring_station(station: StringName) -> StringName:
	return SUB_STATIONS[station]["station"] if SUB_STATIONS.has(station) else station


## The CombineScoring tasks `station` runs (a sub-station: only its own).
static func station_tasks(station: StringName) -> Array:
	var tasks := CombineScoring.station_tasks(scoring_station(station))
	if SUB_STATIONS.has(station):
		var own: Array = SUB_STATIONS[station]["tasks"]
		tasks = tasks.filter(func(t: Dictionary) -> bool: return t["task"] in own)
	return tasks


## The Combine.tries key of `station`: its drill group, or a sub-station's own id.
static func try_key(station: StringName) -> StringName:
	return station if SUB_STATIONS.has(station) else CombineScoring.station_group(station)


func tries_left(station: StringName) -> int:
	return combine.tries_left(try_key(station))


## Tries used at `station` (scored reps recorded, begun or forfeited).
func tries_used(station: StringName) -> int:
	return Combine.TRIES - tries_left(station)


## The scored part of a rep at `station` has started: its try is spent now. False (nothing spent) with no try left or a
## rep already live.
func begin_rep(station: StringName) -> bool:
	var key := try_key(station)
	if key == &"" or _live.has(station) or combine.tries_left(key) <= 0:
		return false
	combine.tries[key] = int(combine.tries.get(key, 0)) + 1
	_live[station] = Combine.TRIES - combine.tries_left(key)
	return true


func is_live(station: StringName) -> bool:
	return _live.has(station)


## The live rep at `station` was aborted after its start: the try stays spent, the best is unchanged.
func forfeit_rep(station: StringName) -> void:
	if _live.has(station):
		forfeits.append({"station": station, "rep": int(_live[station])})
		_live.erase(station)


## Every try at `station` in order, 1..TRIES: {rep, state ("done" / "forfeit" / "live" / "open"), scores (task ->
## 0..100), mean (0..100, -1 if none), best (the try with the highest mean)}.
func runs(station: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in Combine.TRIES:
		out.append({"rep": i + 1, "state": "open", "scores": {}, "mean": -1.0, "best": false})
	for r in reps:
		if r["station"] == station and not r["practice"] and int(r["rep"]) in range(1, Combine.TRIES + 1):
			var row: Dictionary = out[int(r["rep"]) - 1]
			row["state"] = "done"
			row["scores"][r["task"]] = float(r["score"])
	for f in forfeits:
		if f["station"] == station and int(f["rep"]) in range(1, Combine.TRIES + 1):
			out[int(f["rep"]) - 1]["state"] = "forfeit"
	if _live.has(station):
		out[int(_live[station]) - 1]["state"] = "live"
	var best := -1
	for row in out:
		if row["state"] == "open" and int(row["rep"]) <= tries_used(station):
			row["state"] = "done"   # spent before this day was tracked (no rows)
		if not (row["scores"] as Dictionary).is_empty():
			var sum := 0.0
			for k in row["scores"]:
				sum += float(row["scores"][k])
			row["mean"] = sum / float((row["scores"] as Dictionary).size())
			if best < 0 or float(row["mean"]) > float(out[best]["mean"]):
				best = int(row["rep"]) - 1
	if best >= 0:
		out[best]["best"] = true
	return out


func record_rep(station: StringName, raws: Dictionary, practice := false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var group := CombineScoring.station_group(scoring_station(station))
	var key := try_key(station)
	# A begun rep lands on the try begin_rep spent.
	var was_live := not practice and _live.has(station)
	if was_live:
		_live.erase(station)
		combine.tries[key] = int(combine.tries.get(key, 0)) - 1
	if key == &"" or (not practice and combine.tries_left(key) <= 0):
		return out
	var scored: Array[Dictionary] = []
	var scores := {}
	for t in station_tasks(station):
		var raw: Variant = _raw_for(raws, t["task"])
		if raw is Dictionary:
			var res := CombineScoring.score_task(t["task"], raw)
			res["raw"] = raw
			res["label"] = t["label"]
			scored.append(res)
			scores[t["stat"]] = float(res["score"]) / 100.0
	if scored.is_empty():
		if was_live:
			begin_rep(station)
		return out
	var target: Combine = _copy(combine) if practice else combine
	var before := target.bands()
	var best_before := target.best.duplicate()
	var ovr_before := target.ovr_range()
	var rnd_before := projected_round(target)
	var rep := Combine.TRIES - combine.tries_left(key) + 1
	if key == group:
		scores.merge(_kept(target, group, scores))
		target.record_try(group, scores)
	else:
		for stat in scores:
			target.best[stat] = maxf(float(target.best.get(stat, 0.0)), clampf(float(scores[stat]), 0.0, 1.0))
		target.tries[key] = int(target.tries.get(key, 0)) + 1
	var after := target.bands()
	var rnd_after := projected_round(target)
	for res in scored:
		var stat: StringName = res["stat"]
		var row := {
			"station": station, "task": res["task"], "stat": stat, "raw": res["raw"], "score": res["score"],
			"best": CombineScoring.to_100(float(target.best.get(stat, 0.0))), "tries_left": combine.tries_left(key),
			"band_before": before.get(stat, Vector2i.ZERO), "band_after": after.get(stat, Vector2i.ZERO),
			"draft_round_before": rnd_before, "draft_round_after": rnd_after,
			"label": res["label"], "detail": res["detail"], "practice": practice, "rep": rep,
			"new_best": float(res["score"]) / 100.0 > float(best_before.get(stat, 0.0)) and float(res["score"]) > 0.0,
			"ovr_before": ovr_before, "ovr_after": target.ovr_range(), "draft_range_after": projected_range(target),
		}
		row["scout_line"] = scout_line(stat, float(res["score"]), row["band_before"], row["band_after"], rep)
		out.append(row)
		reps.append(row)
	return out


## Tasks not reported this rep keep their best (Combine.record_try would treat them as 0, which max() keeps anyway).
static func _kept(c: Combine, group: StringName, scores: Dictionary) -> Dictionary:
	var out := {}
	for t in Combine.drill_tasks(group):
		if not scores.has(t["stat"]):
			out[t["stat"]] = float(c.best.get(t["stat"], 0.0))
	return out


static func _copy(c: Combine) -> Combine:
	var d := Combine.make(c.archetype, c.age)
	d.best = c.best.duplicate()
	d.tries = {}
	return d


# ---- projection -----------------------------------------------------------------------------------------------------

## Draft value the league would put on an OVR at the player's role: the same formula as Draft.true_value with the
## class's mean upside, plus PlayerDraft's age stock.
func value_for_ovr(ovr: float, c: Combine = null) -> float:
	c = combine if c == null else c
	return ovr + field.mean_upside * 0.4 + float(PlayerDraft.AGE_STOCK_PIVOT - c.age) * PlayerDraft.AGE_STOCK_BONUS


## Projected round from the middle of the visible OVR range.
func projected_round(c: Combine = null) -> int:
	c = combine if c == null else c
	var r := c.ovr_range()
	return field.round_for_value(value_for_ovr((float(r.x) + float(r.y)) / 2.0, c))


## Vector2i(best round, worst round) from the top and bottom of the OVR range (jumbotron "Rd 1-2").
func projected_range(c: Combine = null) -> Vector2i:
	c = combine if c == null else c
	var r := c.ovr_range()
	return Vector2i(field.round_for_value(value_for_ovr(float(r.y), c)), field.round_for_value(value_for_ovr(float(r.x), c)))


# ---- scout lines ----------------------------------------------------------------------------------------------------

const NOUNS := {
	Stats.SHORT_ACC: "close-range shooting", Stats.MEDIUM_ACC: "mid-range shooting", Stats.LONG_ACC: "long-range shooting",
	Stats.RELOAD: "reload", Stats.GROUPING: "grouping", Stats.SWAY: "steadiness", Stats.SPEED: "straight-line speed",
	Stats.AGILITY: "footwork", Stats.STRENGTH: "drive on the sled", Stats.ENDURANCE: "engine",
	Stats.AWARENESS: "room awareness", Stats.TEAMWORK: "listening to his buddy", Stats.COMPOSURE: "composure",
	Stats.BREACH: "assault", Stats.ANCHOR: "hold", Stats.OBJ_IQ: "read of the map",
}
const TIPS := {
	Stats.SHORT_ACC: "Let the dot settle before you break the shot.", Stats.MEDIUM_ACC: "Find the bullseye first, speed comes after.",
	Stats.LONG_ACC: "Needs to settle at distance.", Stats.RELOAD: "Watch the mag seat, not the bar.",
	Stats.GROUPING: "Same hold, same press, every round.", Stats.SWAY: "Breathe through the plate rack next time.",
	Stats.SPEED: "Drive out of the stance lower.", Stats.AGILITY: "Plant and cut, don't round the cones.",
	Stats.STRENGTH: "Keep the rhythm, the sled hates stalls.", Stats.ENDURANCE: "Pace the first half of the lap.",
	Stats.AWARENESS: "Check your corners, including behind you.", Stats.TEAMWORK: "Wait for the whole call before you move.",
	Stats.COMPOSURE: "Shoot it like it's room one.", Stats.BREACH: "Faster to the ring, don't trade health for it.",
	Stats.ANCHOR: "Stay in the ring and stay up.", Stats.OBJ_IQ: "Take the covered route and get there early.",
}
const TIERS := [
	[85.0, ["Elite %s. Teams will notice that.", "Best %s I've seen today."]],
	[65.0, ["Solid %s. Keep stacking reps like that.", "Good %s, that plays at the next level."]],
	[45.0, ["Average %s, there's more in the tank.", "%s is fine, not yet a strength."]],
	[0.0, ["%s needs work.", "That %s won't get you drafted yet."]],
]


## One line from the scout for a rep: how good the score was, plus a tip when it was weak or the band moved up.
static func scout_line(stat: StringName, score: float, before: Vector2i, after: Vector2i, variant := 0) -> String:
	var noun: String = NOUNS.get(stat, String(stat))
	var lines: Array = TIERS[TIERS.size() - 1][1]
	var tier := TIERS.size() - 1
	for i in TIERS.size():
		if score >= float(TIERS[i][0]):
			lines = TIERS[i][1]
			tier = i
			break
	var text: String = lines[absi(variant) % lines.size()] % noun
	text = text.left(1).to_upper() + text.substr(1)
	if tier >= 2:
		return "%s %s" % [text, TIPS.get(stat, "")]
	if after.y > before.y:
		return "%s Stock's up: %d-%d." % [text, after.x, after.y]
	return text


# ---- leaderboard ----------------------------------------------------------------------------------------------------

## The tasks a board station scores: a sub-station's own, or a station's minus those its sub-stations run.
static func board_tasks(station: StringName) -> Array:
	var tasks := station_tasks(station)
	for sub in SUB_STATIONS:
		if SUB_STATIONS[sub]["station"] == station:
			var taken: Array = SUB_STATIONS[sub]["tasks"]
			tasks = tasks.filter(func(t: Dictionary) -> bool: return not t["task"] in taken)
	return tasks


## 0..100 mean of a board station's tasks' best reps (board_tasks), or -1 before its own first scored try.
func station_score(station: StringName) -> float:
	if try_key(station) == &"" or not _has_score(station):
		return -1.0
	var tasks := board_tasks(station)
	var total := 0.0
	for t in tasks:
		total += float(combine.best.get(t["stat"], 0.0))
	return CombineScoring.to_100(total / float(maxi(tasks.size(), 1)))


func _has_score(station: StringName) -> bool:
	return combine.has_run(try_key(station)) and tries_used(station) > _unscored_tries(station)



## Spent tries at `station` that never scored (forfeited, or live and not yet recorded).
func _unscored_tries(station: StringName) -> int:
	var n := 1 if _live.has(station) else 0
	for f in forfeits:
		n += 1 if f["station"] == station else 0
	return n


func player_row() -> Dictionary:
	var per := {}
	for s in BOARD_ORDER:
		var v := station_score(s)
		if v >= 0.0:
			per[s] = v
	return {
		"name": player_name, "is_player": true, "per_station": per, "overall": _mean(per),
		"draft_round": projected_round(), "draft_range": projected_range(),
		"archetype": combine.archetype, "stations_done": per.size(),
	}


static func _mean(per: Dictionary) -> float:
	if per.is_empty():
		return 0.0
	var t := 0.0
	for k in per:
		t += float(per[k])
	return snappedf(t / float(per.size()), 0.01)


## Every prospect (the player and the NPCs as of `progress`, 0..1 through the day), ranked overall, or by one
## station when `station` is set. Rows without a score for the ranking sit at the bottom with percentile 0.
func leaderboard(progress := 1.0, station: StringName = &"") -> Array[Dictionary]:
	var rows: Array[Dictionary] = [player_row()]
	for n in field.npcs:
		var per := CombineField.posted(n, progress)
		rows.append({
			"name": n["name"], "is_player": false, "per_station": per, "overall": _mean(per),
			"draft_round": n["draft_round"], "draft_range": Vector2i(n["draft_round"], n["draft_round"]),
			"archetype": n["archetype"], "arch_short": n["arch_short"], "stations_done": per.size(),
		})
	var key := func(r: Dictionary) -> float:
		if station == &"":
			return float(r["overall"]) if int(r["stations_done"]) > 0 else -1.0
		return float(r["per_station"].get(station, -1.0))
	var ranked: Array = rows.filter(func(r: Dictionary) -> bool: return key.call(r) >= 0.0)
	for r in rows:
		var k: float = key.call(r)
		var lower := 0.0
		for o in ranked:
			if o == r:
				continue
			var ok: float = key.call(o)
			lower += 1.0 if ok < k else (0.5 if ok == k else 0.0)
		r["percentile"] = 0.0 if k < 0.0 else (100.0 if ranked.size() <= 1 else snappedf(100.0 * lower / float(ranked.size() - 1), 0.1))
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka: float = key.call(a)
		var kb: float = key.call(b)
		if ka != kb:
			return ka > kb
		if a["is_player"] != b["is_player"]:
			return a["is_player"]
		return String(a["name"]) < String(b["name"]))
	for i in rows.size():
		rows[i]["rank"] = i + 1
	return rows


## The player's percentile overall or at one station.
func percentile(progress := 1.0, station: StringName = &"") -> float:
	for r in leaderboard(progress, station):
		if r["is_player"]:
			return float(r["percentile"])
	return 0.0


# ---- leaving early (career) -----------------------------------------------------------------------------------------

## A drill he leaves without a scored rep is simmed to an average-to-below-average mark: a rating this share of the
## way from Archetypes.FLOOR up to his ceiling for it (before the start cap).
const SIM_SHARE := Vector2(0.3, 0.5)


## Every task with no scored rep yet: [{station, stat, label}] in station order.
func untried_tasks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for st in CombineScoring.STATION_ORDER:
		for t in CombineScoring.station_tasks(st):
			if not _scored(t["stat"]):
				out.append({"station": st, "stat": t["stat"], "label": t["label"]})
	return out


func _scored(stat: StringName) -> bool:
	for r in reps:
		if r["stat"] == stat and not r["practice"]:
			return true
	return false


## Leaves the Combine: sims every untried task (SIM_SHARE) into the career Combine's best. Returns what it simmed.
func sim_untried(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out := untried_tasks()
	for t in out:
		combine.best[t["stat"]] = sim_score(rng)
	return out


## A 0..1 score whose rating lands SIM_SHARE of the way up (Combine.center's curve inverted).
static func sim_score(rng: RandomNumberGenerator) -> float:
	return pow(rng.randf_range(SIM_SHARE.x, SIM_SHARE.y), 1.0 / Combine.CURVE)
