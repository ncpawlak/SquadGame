class_name CombineField
extends RefCounted
## Combine 2.0: the other prospects at the Combine Center and the draft class the player is projected against.
##
## `build(seed)` generates a normal rookie class (Draft.generate, so blue-chippers, phenoms and specialists are all in
## it). Its prospects' draft values (Draft.true_value, the number teams rank on) are the yardstick for a projected
## round. NPC_COUNT of them are the prospects you see at the combine: each gets an archetype for his listed role and his
## station scores come from his ratings (the inverse of Combine's score-to-rating curve) plus seeded rep-to-rep noise,
## best of 1-3 tries per station. Everything is fixed by the seed, so a leaderboard is reproducible.

const NPC_COUNT := 31
## Spread (0..1 score) of one NPC rep around the score his rating implies.
const REP_NOISE := 0.07
## Prospect ids for the generated class; never saved, only kept clear of real ids.
const FIRST_ID := 900000
## Round number for "goes undrafted" (one past the last round), so a lower number is always better.
const UNDRAFTED := Draft.ROUNDS + 1

## Draft values of the whole class, best first.
var class_values: Array[float] = []
## Mean (potential - best OVR) over the class: the upside a projection assumes for the player (hidden until finalize).
var mean_upside := 0.0
var picks_per_round := Season.TEAM_COUNT
## One Dictionary per NPC: {name, archetype, arch_short, role, value, draft_round, order (stations in the order he
## runs them), offset (0..1, how early in the day he starts), station_scores (station -> 0..100 best)}.
var npcs: Array[Dictionary] = []


static func build(seed_value: int, count := NPC_COUNT) -> CombineField:
	var f := CombineField.new()
	var d := Draft.generate(seed_value ^ 0xC0B1E, 0, FIRST_ID)
	var up := 0.0
	for p in d.prospects:
		f.class_values.append(Draft.true_value(p))
		up += float(p.soldier.potential_ovr() - p.soldier.best_ovr())
	f.class_values.sort()
	f.class_values.reverse()
	f.mean_upside = up / float(maxi(d.prospects.size(), 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0xF1E1D
	var pool: Array = d.prospects.duplicate()
	for i in mini(count, pool.size()):
		var p: Prospect = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		f.npcs.append(f._make_npc(p, rng))
	return f


func _make_npc(p: Prospect, rng: RandomNumberGenerator) -> Dictionary:
	var archs := Archetypes.for_role(p.listed_role)
	var a: Dictionary = archs[rng.randi_range(0, archs.size() - 1)] if not archs.is_empty() else {}
	var arch := StringName(a.get("id", ""))
	var ceils := Archetypes.ceilings(arch, clampi(p.soldier.age, Archetypes.AGE_MIN, Archetypes.AGE_MAX))
	var order: Array = CombineDay.BOARD_ORDER.duplicate()
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = order[i]
		order[i] = order[j]
		order[j] = t
	var value := Draft.true_value(p)
	return {
		"name": p.soldier.short_name(), "archetype": arch, "arch_short": String(a.get("name", "")).left(4).to_upper(),
		"role": p.listed_role, "value": value, "draft_round": round_for_value(value), "order": order,
		"offset": rng.randf(), "station_scores": npc_station_scores(p.soldier.stats, ceils, rng),
	}


## Board station (CombineDay.BOARD_ORDER) -> 0..100: per task the best of 1-3 noisy reps around the score the rating
## implies, averaged per station.
static func npc_station_scores(ratings: Dictionary, ceilings: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var out := {}
	for station in CombineDay.BOARD_ORDER:
		var tries := rng.randi_range(1, Combine.TRIES)
		var total := 0.0
		var tasks := CombineDay.board_tasks(station)
		for t in tasks:
			var stat: StringName = t["stat"]
			var s := score_for_rating(int(ratings.get(stat, Archetypes.FLOOR)), int(ceilings.get(stat, Archetypes.BASE_CEILING)))
			var best := 0.0
			for k in tries:
				best = maxf(best, FpsDrill.clamp01(s + rng.randfn(0.0, REP_NOISE)))
			total += best
		out[station] = CombineScoring.to_100(total / float(maxi(tasks.size(), 1)))
	return out


## The 0..1 combine score whose band centre is `rating` (inverse of Combine.center).
static func score_for_rating(rating: int, ceiling: int) -> float:
	var span := float(ceiling - Archetypes.FLOOR)
	if span <= 0.0:
		return 1.0
	return pow(clampf(float(rating - Archetypes.FLOOR) / span, 0.0, 1.0), 1.0 / Combine.CURVE)


## 1-based draft round a value would go in against this class (UNDRAFTED past the last round).
func round_for_value(value: float) -> int:
	var better := 0
	for v in class_values:
		if v > value:
			better += 1
		else:
			break
	var rnd := better / maxi(picks_per_round, 1) + 1
	return rnd if rnd <= Draft.ROUNDS else UNDRAFTED


## How many stations an NPC has finished by `progress` (0 = doors open, 1 = end of day).
static func stations_done(npc: Dictionary, progress: float) -> int:
	return clampi(floori(clampf(progress, 0.0, 1.0) * float(CombineDay.BOARD_ORDER.size()) + float(npc["offset"])), 0, CombineDay.BOARD_ORDER.size())


## station -> score for the stations an NPC has posted by `progress`.
static func posted(npc: Dictionary, progress: float) -> Dictionary:
	var out := {}
	var order: Array = npc["order"]
	for i in stations_done(npc, progress):
		out[order[i]] = npc["station_scores"][order[i]]
	return out


## Lap seconds a 0..100 ruck score stands for (CombineScoring.ruck run backwards: score -> FpsRuckDrill distance in
## RUCK_REF_SECS -> pace -> a lap). Nothing scored is the MAX_SECS timeout.
static func ruck_secs_for_score(score100: float) -> float:
	var s := clampf(score100 / 100.0, 0.0, 1.0)
	var par := FpsRuckDrill.PAR_DISTANCE
	var dist := 0.0
	if s < FpsRuckDrill.PAR_SCORE:
		dist = par * s / FpsRuckDrill.PAR_SCORE
	else:
		dist = par + (FpsRuckDrill.ELITE_DISTANCE - par) * (s - FpsRuckDrill.PAR_SCORE) / (1.0 - FpsRuckDrill.PAR_SCORE)
	if dist <= 0.0:
		return CombineRuckRep.MAX_SECS
	return minf(CombineScoring.RUCK_LAP / (dist / CombineScoring.RUCK_REF_SECS), CombineRuckRep.MAX_SECS)


## Every NPC's ruck lap time (from his ruck board score), fastest first.
func ruck_times() -> Array[float]:
	var out: Array[float] = []
	for n in npcs:
		out.append(ruck_secs_for_score(float(n["station_scores"].get(&"ruck", 0.0))))
	out.sort()
	return out


static func round_text(rnd: int) -> String:
	return "Undrafted" if rnd > Draft.ROUNDS or rnd <= 0 else "Rd %d" % rnd
