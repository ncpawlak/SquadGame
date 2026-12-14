class_name BestPlay
extends RefCounted
## Picks the best play of a round or a game from the recorded ticks (see ReplayRecorder) and describes it. Plain data in,
## plain data out: no engine, no nodes.
##
## Every kill gets a score from weighted components (below); a run of kills by one player within MULTI_WINDOW ticks is a
## multi-kill candidate (sum of its kills plus a bonus); a hill capture is a candidate of its own. The highest score wins
## (a tie goes to the later play, the one nearer the finish). Below MIN_SCORE nothing is worth replaying and `find`
## returns {}.
##
## Weights (points):
##   kill 4, assist +2 each, headshot +10, long range (from 55 m) 12 + 0.9 per metre past 55, save +14, team wipe +30,
##   deciding kill (the last kill of the round / game, by the side that won it) +30,
##   outnumbered (alive allies <= 2 and the other side has 2+ more) +10 per extra enemy, round clutch flag +20,
##   kill-streak milestone (4, 6, 8, ...) +6 x streak, multi-kill within 6 ticks (3 s): double +20, triple +45, 4+ +75,
##   hill capture 32, contested retake (from a side that held it 20 s+) 45.
## Minimum to be worth a replay: 30.

const BASE_KILL := 4.0
const ASSIST := 2.0
const HEADSHOT := 10.0
const RANGE_MIN := 55.0
const RANGE_BASE := 12.0
const RANGE_PER_M := 0.9
const SAVE := 14.0
const WIPE := 30.0
const DECIDING := 30.0
const OUTNUMBERED_PER := 10.0
const CLUTCH_FLAG := 20.0
const STREAK_MIN := 4
const STREAK_PER := 6.0
const MULTI := {2: 20.0, 3: 45.0, 4: 75.0}
const HILL_CAPTURE := 32.0
const HILL_RETAKE := 45.0
const RETAKE_HOLD_TICKS := 40
const MIN_SCORE := 30.0

const MULTI_WINDOW := 6        # ticks (0.5 s each)
const DECIDE_TICKS := 2        # a kill this close to the end of the round / game decided it
const CLUTCH_WINDOW := 12
const LEAD_TICKS := 8          # clip lead-in before the first kill of the play: 4 s
const TAIL_TICKS := 4          # clip tail after the last kill: 2 s
const MAX_LEAD := 16           # never more than 8 s before the key kill


## ctx: {from_n: int (first tick of the round / game), scope: "round" | "game", game_no: int, round_no: int,
##       names: {soldier id: tag}, hill: Vector2 (centre of the hill), buffer_first: int (optional)}
static func find(ticks: Array, ctx: Dictionary) -> Dictionary:
	var cands := candidates(ticks, ctx)
	var best := {}
	var best_score := -1.0
	for c: Dictionary in cands:
		if float(c["score"]) >= best_score:   # a tie goes to the later play
			best_score = float(c["score"])
			best = c
	if best.is_empty() or best_score < MIN_SCORE:
		return {}
	return _plan(best, ctx, ctx.get("scope", "game"), int(best["end_n"]), ticks)


## Every scored candidate play (single kills, multi-kill runs, hill captures), unsorted: {score, comps, group, key, hill}.
static func candidates(ticks: Array, ctx: Dictionary) -> Array:
	var from_n := int(ctx.get("from_n", -1))
	var kills: Array = []
	var hills: Array = []
	var clutches: Array = []   # [{id, n}]
	var end_n := -1
	var winner := -1
	for tk: Dictionary in ticks:
		var n: int = tk["n"]
		if n < from_n:
			continue
		end_n = maxi(end_n, n)
		for e: Dictionary in tk["events"]:
			match e["t"]:
				"kill":
					kills.append({"n": n, "e": e, "alive": _alive_counts(tk["snaps"]), "snaps": tk["snaps"]})
				"hill":
					hills.append({"n": n, "e": e, "snaps": tk["snaps"]})
				"round_end":
					var info: Dictionary = e["round"]
					winner = int(info["winner"])
					if int(info.get("clutch_soldier_id", -1)) >= 0:
						clutches.append({"id": int(info["clutch_soldier_id"]), "n": n})
				"game_end":
					winner = int(e["game"]["winner"])
	var cands: Array = []
	if kills.is_empty() and hills.is_empty():
		return cands
	var last_kill_n := -1
	for k in kills:
		last_kill_n = maxi(last_kill_n, k["n"])
	# --- per-kill scores ---
	for k in kills:
		var e: Dictionary = k["e"]
		var comps := {}
		comps["kill"] = BASE_KILL
		var assists: Array = e.get("assists", [])
		if not assists.is_empty():
			comps["assist"] = ASSIST * assists.size()
		if bool(e.get("headshot", false)):
			comps["headshot"] = HEADSHOT
		var dist := float(e.get("dist", 0.0))
		if dist >= RANGE_MIN:
			comps["range"] = RANGE_BASE + RANGE_PER_M * (dist - RANGE_MIN)
		if not (e.get("saved", []) as Array).is_empty():
			comps["save"] = SAVE
		if bool(e.get("wipe", false)):
			comps["wipe"] = WIPE
		var team: int = e["team"]
		if winner == team and int(k["n"]) >= end_n - DECIDE_TICKS and int(k["n"]) == last_kill_n:
			comps["deciding"] = DECIDING
		var counts: Array = k["alive"]
		var allies: int = counts[team]
		var enemies: int = counts[1 - team]
		if allies <= 2 and enemies - allies >= 2:
			comps["outnumbered"] = OUTNUMBERED_PER * (enemies - allies)
			k["vs"] = "%dv%d" % [allies, enemies]
		for c in clutches:
			if int(c["id"]) == int(e["killer"]) and int(k["n"]) <= int(c["n"]) and int(k["n"]) >= int(c["n"]) - CLUTCH_WINDOW and winner == team:
				comps["clutch"] = CLUTCH_FLAG
		var streak := int(e.get("streak", 0))
		if streak >= STREAK_MIN and (streak == STREAK_MIN or (streak >= 6 and streak % 2 == 0)):
			comps["streak"] = STREAK_PER * streak
		var total := 0.0
		for v in comps.values():
			total += float(v)
		k["comps"] = comps
		k["score"] = total
	# --- candidates ---
	for i in kills.size():
		var ki: Dictionary = kills[i]
		var chain: Array = []
		for j in range(i + 1):
			var kj: Dictionary = kills[j]
			if int(kj["e"]["killer"]) == int(ki["e"]["killer"]) and int(ki["n"]) - int(kj["n"]) < MULTI_WINDOW:
				chain.append(kj)
		for use_chain in ([false, true] if chain.size() >= 2 else [false]):
			var group: Array = chain if use_chain else [ki]
			var score := 0.0
			var key: Dictionary = group[0]
			var comps := {}
			for g in group:
				score += float(g["score"])
				if float(g["score"]) >= float(key["score"]):
					key = g
				for name in (g["comps"] as Dictionary):
					comps[name] = float(comps.get(name, 0.0)) + float(g["comps"][name])
			if use_chain:
				var bonus: float = MULTI[mini(group.size(), 4)]
				score += bonus
				comps["multi"] = bonus
			cands.append({"score": score, "comps": comps, "group": group, "key": key, "hill": false, "end_n": end_n})
	for h in hills:
		var e2: Dictionary = h["e"]
		var held := int(e2.get("held", 0))
		var retake := int(e2.get("prior", -1)) >= 0 and held >= RETAKE_HOLD_TICKS
		var sc := HILL_RETAKE if retake else HILL_CAPTURE
		cands.append({"score": sc, "comps": {"hill_retake" if retake else "hill": sc}, "group": [h], "key": h, "hill": true, "held": held, "end_n": end_n})
	return cands


static func _alive_counts(snaps: Array) -> Array:
	var c := [0, 0]
	for s: Dictionary in snaps:
		if bool(s["alive"]):
			c[int(s["team"])] += 1
	return c


## The plan (as `find` returns it) for one of `candidates`' plays, over `ticks` with `ctx` (as for `find`).
static func plan_for(cand: Dictionary, ctx: Dictionary, ticks: Array) -> Dictionary:
	return _plan(cand, ctx, ctx.get("scope", "game"), int(cand["end_n"]), ticks)


static func _plan(best: Dictionary, ctx: Dictionary, scope: String, end_n: int, ticks: Array) -> Dictionary:
	var group: Array = best["group"]
	var key: Dictionary = best["key"]
	var first_n: int = group[0]["n"]
	var last_n: int = group[group.size() - 1]["n"]
	var first_tick: int = ticks[0]["n"] if not ticks.is_empty() else 0
	var floor_n := maxi(int(ctx.get("from_n", first_tick)), first_tick)
	var key_n: int = key["n"]
	var start_n := maxi(maxi(first_n - LEAD_TICKS, key_n - MAX_LEAD), floor_n)
	var last_tick: int = ticks[ticks.size() - 1]["n"]
	var stop_n := mini(maxi(last_n, key_n) + TAIL_TICKS, last_tick)
	# never run on into the next round's respawn: the replay stage holds the round's last frame for the tail instead
	for tk: Dictionary in ticks:
		var tn: int = tk["n"]
		if tn >= maxi(last_n, key_n) and tn < stop_n and (tk["events"] as Array).any(func(e): return e["t"] == "round_end" or e["t"] == "game_end"):
			stop_n = tn
			break
	var names: Dictionary = ctx.get("names", {})
	var killer := -1
	var victim := -1
	var focus := Vector2.INF
	var team := -1
	if bool(best["hill"]):
		focus = ctx.get("hill", Vector2.ZERO)
		var e: Dictionary = key["e"]
		team = int(e["team"])
		killer = _nearest_alive(key["snaps"], team, focus)
	else:
		var e2: Dictionary = key["e"]
		killer = int(e2["killer"])
		victim = int(e2["victim"])
		team = int(e2["team"])
		for s: Dictionary in key["snaps"]:
			if int(s["id"]) == victim:
				focus = s["pos"]
	var plan := {
		"score": best["score"], "comps": best["comps"], "scope": scope, "killer": killer, "victim": victim, "focus": focus,
		"team": team, "key_n": key_n, "start_n": start_n, "end_n": stop_n, "first_n": first_n, "last_n": last_n,
		"kills": 0 if bool(best["hill"]) else group.size(),
	}
	plan["title"] = ("PLAY OF THE ROUND" if scope == "round" else "GAME %d PLAY OF THE GAME" % int(ctx.get("game_no", 1)))
	plan["headline"] = _headline(best)
	plan["desc"] = _describe(best, names, ctx)
	return plan


static func _nearest_alive(snaps: Array, team: int, at: Vector2) -> int:
	var best := -1
	var bd := INF
	for s: Dictionary in snaps:
		if int(s["team"]) == team and bool(s["alive"]):
			var d: float = (s["pos"] as Vector2).distance_to(at)
			if d < bd:
				bd = d
				best = int(s["id"])
	return best


## Short name of the play, from its biggest component.
static func _headline(best: Dictionary) -> String:
	var comps: Dictionary = best["comps"]
	var group: Array = best["group"]
	if bool(best["hill"]):
		return "CONTESTED RETAKE" if comps.has("hill_retake") else "HILL CAPTURE"
	var top := ""
	var top_v := -1.0
	for name in comps:
		if name in ["kill", "assist"]:
			continue
		if float(comps[name]) > top_v:
			top_v = float(comps[name])
			top = name
	var key: Dictionary = best["key"]
	match top:
		"multi":
			if group.size() > 4:
				return "%d KILLS" % group.size()
			return ["", "", "DOUBLE KILL", "TRIPLE KILL", "QUAD KILL"][group.size()]
		"outnumbered", "clutch":
			return "CLUTCH %s" % String(key.get("vs", "1vN")).to_upper() if key.has("vs") else "CLUTCH"
		"deciding":
			return "WINNING KILL"
		"wipe":
			return "TEAM WIPE"
		"range":
			return "%d M KILL" % roundi(float(key["e"]["dist"]))
		"headshot":
			return "HEADSHOT"
		"save":
			return "SAVE"
		"streak":
			return "%d-KILL STREAK" % int(key["e"].get("streak", 0))
	return "BIG KILL"


## One true sentence: only things the recorded events say.
static func _describe(best: Dictionary, names: Dictionary, ctx: Dictionary) -> String:
	var key: Dictionary = best["key"]
	var comps: Dictionary = best["comps"]
	var scope: String = ctx.get("scope", "game")
	var who_scope := "the round" if scope == "round" else "the game"
	if bool(best["hill"]):
		var holder := String(names.get(_nearest_alive(key["snaps"], int(key["e"]["team"]), ctx.get("hill", Vector2.ZERO)), "A teammate"))
		if comps.has("hill_retake"):
			return "%s takes the hill back after %d s of the other side holding it" % [holder, int(best.get("held", 0)) / 2]
		return "%s takes control of the hill" % holder
	var group: Array = best["group"]
	var e: Dictionary = key["e"]
	var k: String = names.get(int(e["killer"]), "He")
	var v: String = names.get(int(e["victim"]), "his target")
	var dist := roundi(float(e.get("dist", 0.0)))
	var s := ""
	if group.size() >= 2:
		var secs := maxf(float(int(group[group.size() - 1]["n"]) - int(group[0]["n"])) * 0.5, 0.5)
		var word: String = {2: "Double", 3: "Triple", 4: "Quadruple"}.get(group.size(), "%d-kill" % group.size())
		s = "%s kill in %s s" % [word, ("%.1f" % secs) if secs < 10.0 else str(roundi(secs))]
		s += ", the best on %s from %d m" % [v, dist]
	else:
		s = "%s drops %s from %d m" % [k, v, dist]
	if bool(e.get("headshot", false)):
		s += " with a headshot"
	var saved: Array = e.get("saved", [])
	if not saved.is_empty():
		s += ", saving %s" % str(saved[0])
	if comps.has("wipe"):
		s += ", wiping out the team"
	if comps.has("outnumbered") and key.has("vs"):
		s += ", %s" % String(key["vs"]).replace("v", " vs ")
	if comps.has("clutch") and not comps.has("outnumbered"):
		s += ", winning it alone"
	if comps.has("deciding"):
		s += ", to win %s" % who_scope
	elif comps.has("streak"):
		s += ", a %d-kill streak" % int(e.get("streak", 0))
	return s
