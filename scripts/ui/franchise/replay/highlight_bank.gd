class_name HighlightBank
extends RefCounted
## The match's best plays, kept for the postgame highlight reel. The recorder's buffer only holds the last 3 minutes, so the
## viewer harvests it as the match goes (every HARVEST_EVERY ticks, well inside the buffer, and at each game's end): every
## candidate play (BestPlay.candidates) worth MIN_SCORE or more is planned and kept with its own slice of ticks. Plain
## data, read-only on the engine; the slices share the recorder's tick dictionaries (nothing is copied).
##
## An entry: {plan (BestPlay plan), ticks (the clip's recorded ticks), score, game_no, key ("game:key tick:killer")}.
## The same play seen by a later harvest replaces the earlier one when it scores higher, or the same with a longer slice
## (its tail was still to come). Only the best KEEP plays are kept.

const HARVEST_EVERY := 120     # ticks (60 s); the recorder keeps 360
const MIN_SCORE := 14.0        # a headshot kill is enough for the reel; the round replay needs BestPlay.MIN_SCORE
const KEEP := 16
const REEL := 5

var entries: Array = []


func clear() -> void:
	entries.clear()


## Takes every play worth keeping from what `rec` holds of the current game. `names`: soldier id -> tag; `hill`: the
## hill's centre.
func harvest(rec: ReplayRecorder, names: Dictionary, hill: Vector2) -> void:
	var ctx := {"from_n": rec.game_from, "scope": "game", "game_no": rec.game_no, "round_no": rec.round_no, "names": names, "hill": hill}
	for c: Dictionary in BestPlay.candidates(rec.ticks, ctx):
		if float(c["score"]) < MIN_SCORE:
			continue
		var plan := BestPlay.plan_for(c, ctx, rec.ticks)
		var ticks := rec.slice(int(plan["start_n"]), int(plan["end_n"]))
		if ticks.size() < 2 or int(plan["killer"]) < 0:
			continue
		add({"plan": plan, "ticks": ticks, "score": float(c["score"]), "game_no": rec.game_no,
			"key": "%d:%d:%d" % [rec.game_no, int(plan["key_n"]), int(plan["killer"])]})


## Adds one entry (see the class notes), keeping the best KEEP.
func add(entry: Dictionary) -> void:
	for i in entries.size():
		var old: Dictionary = entries[i]
		if old["key"] != entry["key"]:
			continue
		var better := float(entry["score"]) > float(old["score"])
		var longer := is_equal_approx(float(entry["score"]), float(old["score"])) and (entry["ticks"] as Array).size() > (old["ticks"] as Array).size()
		if better or longer:
			entries[i] = entry
		return
	entries.append(entry)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	if entries.size() > KEEP:
		entries.resize(KEEP)


## The reel: up to `count` of the best plays whose clips do not overlap, in match order. `has_actor(id) -> bool` says
## whether a soldier can still be shown (a substitute who has left the floor has no actor); plays whose shooter or victim
## cannot be shown are left out.
func reel(count := REEL, has_actor := Callable()) -> Array:
	var ranked := entries.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["score"]), float(b["score"])):
			return float(a["score"]) > float(b["score"])
		return int(a["plan"]["key_n"]) > int(b["plan"]["key_n"]))
	var out: Array = []
	for e: Dictionary in ranked:
		if out.size() >= count:
			break
		var p: Dictionary = e["plan"]
		if has_actor.is_valid():
			if not has_actor.call(int(p["killer"])):
				continue
			if int(p["victim"]) >= 0 and not has_actor.call(int(p["victim"])):
				continue
		var clash := false
		for o: Dictionary in out:
			var q: Dictionary = o["plan"]
			if int(p["start_n"]) <= int(q["end_n"]) and int(q["start_n"]) <= int(p["end_n"]):
				clash = true
				break
		if not clash:
			out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["plan"]["key_n"]) < int(b["plan"]["key_n"]))
	return out
