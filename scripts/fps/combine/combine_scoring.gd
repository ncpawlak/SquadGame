class_name CombineScoring
extends RefCounted
## Combine 2.0 scoring core: the 5 stations of the Combine Center, their tasks, and a pure scorer per task.
##
## `score_task(task, raw)` takes the raw result a station reports (times, shots, hits, order, health...) and returns
## {task, stat, score (0..100), detail (one line for the scout card)}. No scene tree, no 3D: the stations only collect
## numbers and hand them here. Where a task matches an existing FPS drill the same math is reused (FpsDrill and the
## drill classes' static rules), so a score means the same thing in the 2D, FPS and 3D versions.
##
## Raw keys per task (any missing key takes the default noted; String or StringName keys both work):
##   range_10/25/50  hits: Array of {reaction (s after pop), closeness (0..1 to bullseye)}, targets (10), life (s)
##   reload          presses: Array of bar progress at the tap (-1 = no tap), window (Vector2), reloads (5),
##                   hits, rounds (15); or taps: Array (one per reload) of Array of mark qualities 0..1 (the lab)
##   grouping        groups: Array (one per paper target) of Array[Vector2] hit points (m), fired, ref_spread
##   sway            plates: Array of {credit, steady, hit} (the Lab) or {on_target, held, shot_dist (-1 = no shot)} or
##                   those keys flat, ring (m)
##   dash            secs (40 m; < 0 = not finished)
##   cones           secs (< 0 = not finished), cones_hit
##   sled            finished (bool), secs, dist (m), limit (s)
##   ruck            dist (m covered), secs (elapsed), lap (676 m)
##   rooms           rooms: Array of room dicts (below), room_count (5)
##   buddy           rounds: Array of {called: Array, engaged: Array}, round_count (5)
##   strobe          baseline: Array of room dicts (R1-R2), pressure: Array of room dicts (R4)
##   breach          secs, par, shots, hits, health (0..1, or 0..100), kills, opfor (5), captured (bool)
##   anchor          held (s in the ring), hold_secs (60), kills, attackers (5), downs, downed (bool)
##   retake          route, exposure (s in the open), arrive_secs, clock (s), cover_share (0..1), retaken (bool)
## A room dict: {targets, hits, shots, secs, spot: Array of time-to-spot (s) per target, no_shoot_hits}.

const RANGE := &"range"
const WEAPONS_LAB := &"weapons_lab"
const GAUNTLET := &"gauntlet"
const SHOOT_HOUSE := &"shoot_house"
const HILL := &"hill"
const STATION_ORDER: Array[StringName] = [RANGE, WEAPONS_LAB, GAUNTLET, SHOOT_HOUSE, HILL]

## Station -> the Combine group it scores (tries are per station = per group), labels and its tasks in loop order.
const STATIONS := {
	RANGE: {"group": Stats.ACCURACY, "label": "Marksmanship Range", "short": "RANGE", "tasks": [
		{"task": &"range_10", "stat": Stats.SHORT_ACC, "label": "10 m string"},
		{"task": &"range_25", "stat": Stats.MEDIUM_ACC, "label": "25 m string"},
		{"task": &"range_50", "stat": Stats.LONG_ACC, "label": "50 m string"},
	]},
	WEAPONS_LAB: {"group": Stats.HANDLING, "label": "Weapons Lab", "short": "LAB", "tasks": [
		{"task": &"reload", "stat": Stats.RELOAD, "label": "Reload"},
		{"task": &"grouping", "stat": Stats.GROUPING, "label": "Grouping"},
		{"task": &"sway", "stat": Stats.SWAY, "label": "Sway"},
	]},
	GAUNTLET: {"group": Stats.PHYSICALITY, "label": "Gauntlet", "short": "GAUNT", "tasks": [
		{"task": &"dash", "stat": Stats.SPEED, "label": "40 m dash"},
		{"task": &"cones", "stat": Stats.AGILITY, "label": "Cone course"},
		{"task": &"sled", "stat": Stats.STRENGTH, "label": "Sled push"},
		{"task": &"ruck", "stat": Stats.ENDURANCE, "label": "Ruck lap"},
	]},
	SHOOT_HOUSE: {"group": Stats.MENTALITY, "label": "Shoot House", "short": "HOUSE", "tasks": [
		{"task": &"rooms", "stat": Stats.AWARENESS, "label": "Room clear"},
		{"task": &"buddy", "stat": Stats.TEAMWORK, "label": "Colour call"},
		{"task": &"strobe", "stat": Stats.COMPOSURE, "label": "Strobe room"},
	]},
	HILL: {"group": Stats.OBJECTIVE, "label": "Hill", "short": "HILL", "tasks": [
		{"task": &"breach", "stat": Stats.BREACH, "label": "Assault"},
		{"task": &"anchor", "stat": Stats.ANCHOR, "label": "Hold"},
		{"task": &"retake", "stat": Stats.OBJ_IQ, "label": "Rotate and retake"},
	]},
}

const RANGE_TARGETS := 10
## Seconds a target stays up per string (FpsRangeDrill lives).
const RANGE_LIFE := {&"range_10": 2.0, &"range_25": 1.8, &"range_50": 1.6}
const BULLSEYE := 0.8
const RELOAD_ROUNDS := 15
const DASH_PAR := 4.8
const DASH_LIMIT := 8.0
const CONE_PAR := 11.0
const CONE_LIMIT := 24.0
## Seconds added per cone knocked over.
const CONE_PENALTY := 0.5
const SLED_LIMIT := 30.0
const RUCK_LAP := 676.0
## The old ruck ran a fixed FpsRuckDrill duration; a lap's pace is turned into the distance that pace covers in that
## time, so the same pace_score curve (par 230 m, elite 280 m in 45 s) applies.
const RUCK_REF_SECS := 45.0
const ROOMS := 5
const ROOM_PAR := 6.0
const ROOM_LIMIT := 16.0
const SPOT_PAR := 0.6
const SPOT_LIMIT := 2.5
const NO_SHOOT_PENALTY := 0.25
const BUDDY_ROUNDS := 5
## Colour call reaction (call -> first right hit): full credit at par, 80 % at the limit.
const REACTION_PAR := 0.6
const REACTION_LIMIT := 2.5
const BREACH_OPFOR := 5
const BREACH_PAR := 40.0
const BREACH_LIMIT_MULT := 3.0
## Not standing in the ring at the end (downed or out of time) keeps this share of the score.
const BREACH_UNCAPTURED := 0.5
const ANCHOR_SECS := 60.0
const ANCHOR_DOWN_PENALTY := 0.1
## Counter-attackers in the wave when the station doesn't report it.
const ANCHOR_ATTACKERS := 5
const RETAKE_EXPOSURE_REF := 12.0
const RETAKE_FAILED := 0.6


# ---- table helpers --------------------------------------------------------------------------------------------------

static func station_tasks(station: StringName) -> Array:
	return STATIONS[station]["tasks"] if STATIONS.has(station) else []


static func station_group(station: StringName) -> StringName:
	return STATIONS[station]["group"] if STATIONS.has(station) else &""


static func station_label(station: StringName) -> String:
	return STATIONS[station]["label"] if STATIONS.has(station) else ""


## The station a Combine group is run at ("" when none).
static func station_of_group(group: StringName) -> StringName:
	for s in STATION_ORDER:
		if STATIONS[s]["group"] == group:
			return s
	return &""


## {task, stat, label} for a task id, or {} when unknown.
static func task_spec(task: StringName) -> Dictionary:
	for s in STATION_ORDER:
		for t in STATIONS[s]["tasks"]:
			if t["task"] == task:
				return t
	return {}


static func station_of_task(task: StringName) -> StringName:
	for s in STATION_ORDER:
		for t in STATIONS[s]["tasks"]:
			if t["task"] == task:
				return s
	return &""


## Scores one task. Returns {task, stat, score (0..100), detail}; an unknown task scores 0 with no stat.
static func score_task(task: StringName, raw: Dictionary) -> Dictionary:
	var spec := task_spec(task)
	var res := {"score": 0.0, "detail": ""}
	match task:
		&"range_10", &"range_25", &"range_50":
			res = range_string(raw, float(RANGE_LIFE[task]))
		&"reload":
			res = reload(raw)
		&"grouping":
			res = grouping(raw)
		&"sway":
			res = sway(raw)
		&"dash":
			res = dash(raw)
		&"cones":
			res = cones(raw)
		&"sled":
			res = sled(raw)
		&"ruck":
			res = ruck(raw)
		&"rooms":
			res = rooms(raw)
		&"buddy":
			res = buddy(raw)
		&"strobe":
			res = strobe(raw)
		&"breach":
			res = breach(raw)
		&"anchor":
			res = anchor(raw)
		&"retake":
			res = retake(raw)
	res["task"] = task
	res["stat"] = spec.get("stat", &"")
	res["score"] = to_100(float(res["score"]))
	return res


static func to_100(v01: float) -> float:
	return snappedf(FpsDrill.clamp01(v01) * 100.0, 0.01)


# ---- raw access -----------------------------------------------------------------------------------------------------

static func _v(raw: Dictionary, key: String, default: Variant) -> Variant:
	if raw.has(key):
		return raw[key]
	return raw.get(StringName(key), default)


static func _f(raw: Dictionary, key: String, default := 0.0) -> float:
	var v: Variant = _v(raw, key, default)
	return float(v) if (v is float or v is int) else default


static func _i(raw: Dictionary, key: String, default := 0) -> int:
	var v: Variant = _v(raw, key, default)
	return int(v) if (v is float or v is int) else default


static func _a(raw: Dictionary, key: String) -> Array:
	var v: Variant = _v(raw, key, [])
	return v if v is Array else []


static func _b(raw: Dictionary, key: String, default := false) -> bool:
	return bool(_v(raw, key, default))


# ---- 1 Range --------------------------------------------------------------------------------------------------------

## One string: every target shown is worth speed + bullseye (FpsDrill.pop_value), misses count 0 (FpsRangeDrill).
static func range_string(raw: Dictionary, life: float) -> Dictionary:
	var targets := maxi(_i(raw, "targets", RANGE_TARGETS), 0)
	life = _f(raw, "life", life)
	var vals: Array = []
	var eyes := 0
	for h in _a(raw, "hits").slice(0, targets):
		if not h is Dictionary:
			continue
		var close := _f(h, "closeness")
		vals.append(FpsDrill.pop_value(_f(h, "reaction", life), life, close))
		if close >= BULLSEYE:
			eyes += 1
	return {"score": FpsDrill.mean_value(vals, targets), "detail": "%d / %d hits - %d bullseye%s" % [vals.size(), targets, eyes, "" if eyes == 1 else "s"]}


# ---- 2 Weapons Lab --------------------------------------------------------------------------------------------------

## Active reload: each press's quality in the green window (FpsReloadDrill rules), plus a small share for hits. With `taps`
## (the lab's three marks a reload: one Array of mark qualities per reload) a reload's quality is the mean of its marks.
static func reload(raw: Dictionary) -> Dictionary:
	var reloads := maxi(_i(raw, "reloads", FpsReloadDrill.RELOADS), 1)
	if raw.has("taps"):
		return _reload_marks(raw, reloads)
	var win: Variant = _v(raw, "window", FpsReloadDrill.SWEET)
	var w: Vector2 = win if win is Vector2 else FpsReloadDrill.SWEET
	var quals: Array = []
	var perfect := 0
	var fumbles := 0
	for p in _a(raw, "presses").slice(0, reloads):
		var q := FpsReloadDrill.NO_TAP_QUALITY if float(p) < 0.0 else FpsReloadDrill.tap_quality(float(p), w.x, w.y)
		quals.append(q)
		if q >= 1.0:
			perfect += 1
		elif float(p) >= 0.0:
			fumbles += 1
	var score := FpsReloadDrill.reload_score(quals, _i(raw, "hits"), _i(raw, "rounds", RELOAD_ROUNDS), reloads)
	return {"score": score, "detail": "%d / %d perfect - %d fumble%s" % [perfect, reloads, fumbles, "" if fumbles == 1 else "s"]}


static func _reload_marks(raw: Dictionary, reloads: int) -> Dictionary:
	var quals: Array = []
	var clean := 0
	var marks := 0
	var perfect := 0
	for t in _a(raw, "taps").slice(0, reloads):
		var qs: Array = t if t is Array else []
		var sum := 0.0
		for q in qs:
			sum += clampf(float(q), 0.0, 1.0)
			clean += 1 if float(q) >= 1.0 else 0
		marks += qs.size()
		perfect += 1 if not qs.is_empty() and qs.all(func(q): return float(q) >= 1.0) else 0
		quals.append(sum / float(maxi(qs.size(), 1)))
	var all_marks := maxi(marks, reloads * CombineLabRep.TAPS)
	var score := FpsReloadDrill.reload_score(quals, _i(raw, "hits"), _i(raw, "rounds", RELOAD_ROUNDS), reloads)
	return {"score": score, "detail": "%d / %d marks - %d perfect reload%s" % [clean, all_marks, perfect, "" if perfect == 1 else "s"]}


## Bench grouping: tightness of each paper target's group wherever it sits (FpsDrill.group_ring_score).
static func grouping(raw: Dictionary) -> Dictionary:
	var groups := _a(raw, "groups")
	var ref := _f(raw, "ref_spread", FpsGroupingDrill.REF_SPREAD)
	var score := FpsDrill.group_ring_score(groups, ref)
	var hits := 0
	var spread := 0.0
	var n := 0
	for g in groups:
		hits += (g as Array).size()
		if (g as Array).size() >= 2:
			spread += _spread(g)
			n += 1
	var fired := maxi(_i(raw, "fired", hits), hits)
	var cm := 100.0 * spread / float(maxi(n, 1))
	return {"score": score, "detail": "avg spread %.1f cm - %d / %d hits" % [cm, hits, fired]}


static func _spread(pts: Array) -> float:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(pts.size())
	var s := 0.0
	for p in pts:
		s += (p as Vector2).distance_to(c)
	return s / float(pts.size())


## Kneeling sway. Lab plates carry their `credit` (a steady hit 1, an unsteady hit less, a miss 0); older plates score
## half the hold time on target and half the closing shot (FpsDrill.sway_score).
static func sway(raw: Dictionary) -> Dictionary:
	var ring := _f(raw, "ring", FpsSwayDrill.RING * 2.0)
	var plates := _a(raw, "plates")
	if plates.is_empty() and (raw.has("held") or raw.has(&"held")):
		plates = [raw]
	var count := maxi(_i(raw, "plate_count", plates.size()), 1)
	var vals: Array = []
	var on_cue := 0
	var steady := 0
	var unsteady := 0
	var credited := false
	for p in plates.slice(0, count):
		if not p is Dictionary:
			continue
		if (p as Dictionary).has("credit"):
			credited = true
			vals.append(_f(p, "credit"))
			if bool(p.get("steady", false)):
				steady += 1
			elif bool(p.get("hit", false)):
				unsteady += 1
			continue
		var dist := _f(p, "shot_dist", -1.0)
		vals.append(FpsDrill.sway_score(_f(p, "on_target"), _f(p, "held", FpsSwayDrill.HOLD), dist, ring))
		if dist >= 0.0 and dist <= ring:
			on_cue += 1
	var detail := "%d of %d plates on cue" % [on_cue, count]
	if credited:
		detail = "%d of %d steady hits" % [steady, count] + (" · %d unsteady" % unsteady if unsteady > 0 else "")
	return {"score": FpsDrill.mean_value(vals, count), "detail": detail}


# ---- 3 Gauntlet -----------------------------------------------------------------------------------------------------

static func dash(raw: Dictionary) -> Dictionary:
	var secs := _f(raw, "secs", -1.0)
	if secs < 0.0:
		return {"score": 0.0, "detail": "did not finish"}
	return {"score": FpsDrill.time_score(secs, DASH_PAR, DASH_LIMIT), "detail": "40 m in %.2f s" % secs}


static func cones(raw: Dictionary) -> Dictionary:
	var secs := _f(raw, "secs", -1.0)
	if secs < 0.0:
		return {"score": 0.0, "detail": "did not finish"}
	var hit := maxi(_i(raw, "cones_hit"), 0)
	var eff := secs + CONE_PENALTY * float(hit)
	var down := "" if hit == 0 else " - %d cone%s down" % [hit, "" if hit == 1 else "s"]
	return {"score": FpsDrill.time_score(eff, CONE_PAR, CONE_LIMIT), "detail": "%.2f s%s" % [secs, down]}


## Sled push: the FpsSledDrill rule (finished pushes score on time, stalls get a little credit for distance).
static func sled(raw: Dictionary) -> Dictionary:
	var fin := _b(raw, "finished")
	var secs := _f(raw, "secs")
	var dist := _f(raw, "dist", FpsSledDrill.LANE_LENGTH if fin else 0.0)
	var score := FpsSledDrill.sled_score(fin, secs, dist, _f(raw, "limit", SLED_LIMIT))
	var detail := "pushed %.0f m in %.1f s" % [dist, secs] if fin else "stalled at %.0f m" % dist
	return {"score": score, "detail": detail}


## Ruck lap: the lap's pace on the FpsRuckDrill pace curve. An unfinished lap only earns the share of it covered.
static func ruck(raw: Dictionary) -> Dictionary:
	var lap := maxf(_f(raw, "lap", RUCK_LAP), 1.0)
	var dist := clampf(_f(raw, "dist"), 0.0, lap)
	var secs := _f(raw, "secs")
	if dist <= 0.0 or secs <= 0.0:
		return {"score": 0.0, "detail": "did not start"}
	var score := FpsRuckDrill.pace_score(dist / secs * RUCK_REF_SECS)
	if dist < lap:
		return {"score": score * dist / lap, "detail": "%.0f / %.0f m" % [dist, lap]}
	return {"score": score, "detail": "lap in %d:%02d" % [int(secs) / 60, int(secs) % 60]}


# ---- 4 Shoot House --------------------------------------------------------------------------------------------------

## One room: share of targets hit, weighted by clear speed, precision and time-to-spot; each no-shoot hit costs.
static func room_value(room: Dictionary) -> float:
	var targets := _i(room, "targets")
	if targets <= 0:
		return 0.0
	var h := clampi(_i(room, "hits"), 0, targets)
	var ratio := float(h) / float(targets)
	var precision := float(h) / float(maxi(_i(room, "shots", h), maxi(h, 1)))
	var speed := FpsDrill.time_score(_f(room, "secs", ROOM_LIMIT), ROOM_PAR, ROOM_LIMIT)
	var spots := _a(room, "spot")
	var spot := 0.0
	for t in spots:
		spot += FpsDrill.time_score(float(t), SPOT_PAR, SPOT_LIMIT)
	spot = spot / float(spots.size()) if not spots.is_empty() else speed
	var v := ratio * (0.5 + 0.2 * speed + 0.15 * precision + 0.15 * spot)
	return FpsDrill.clamp01(v - NO_SHOOT_PENALTY * float(maxi(_i(room, "no_shoot_hits"), 0)))


static func _room_values(list: Array) -> Array:
	var out: Array = []
	for r in list:
		if r is Dictionary:
			out.append(room_value(r))
	return out


static func rooms(raw: Dictionary) -> Dictionary:
	var list := _a(raw, "rooms")
	var count := maxi(_i(raw, "room_count", ROOMS), 1)
	var vals := _room_values(list.slice(0, count))
	var hits := 0
	var targets := 0
	var ns := 0
	for r in list.slice(0, count):
		if r is Dictionary:
			hits += _i(r, "hits")
			targets += _i(r, "targets")
			ns += _i(r, "no_shoot_hits")
	var tail := "" if ns == 0 else " - %d no-shoot" % ns
	return {"score": FpsDrill.mean_value(vals, count), "detail": "%d rooms - %d / %d hits%s" % [vals.size(), hits, targets, tail]}


## Colour call: per round, the share of the called order engaged before the first mistake (FpsCalloutsDrill rules).
## A round may carry "reaction" (seconds from the call to the first right hit): slow reactions shave up to 20 % off it.
static func buddy(raw: Dictionary) -> Dictionary:
	var count := maxi(_i(raw, "round_count", BUDDY_ROUNDS), 1)
	var vals: Array = []
	var clean := 0
	var reactions: Array[float] = []
	for r in _a(raw, "rounds").slice(0, count):
		if not r is Dictionary:
			continue
		var called := _a(r, "called")
		var engaged := _a(r, "engaged")
		var ok := 0
		while ok < called.size() and ok < engaged.size() and engaged[ok] == called[ok]:
			ok += 1
		var v := FpsCalloutsDrill.round_value(ok, called.size())
		if r.has("reaction") and float(r["reaction"]) >= 0.0:
			reactions.append(float(r["reaction"]))
			v *= lerpf(0.8, 1.0, FpsDrill.time_score(float(r["reaction"]), REACTION_PAR, REACTION_LIMIT))
		vals.append(v)
		if called.size() > 0 and ok == called.size():
			clean += 1
	var detail := "%d / %d calls followed" % [clean, count]
	if not reactions.is_empty():
		var sum := 0.0
		for x in reactions:
			sum += x
		detail += " - %.2f s react" % (sum / reactions.size())
	return {"score": FpsCalloutsDrill.callouts_score(vals, count), "detail": detail}


## Strobe room: how much of the calm R1-R2 baseline survives the strobe, alarm and sim rounds (FpsComposureDrill's
## retention rule, with room values in place of popup values).
static func strobe(raw: Dictionary) -> Dictionary:
	var calm_vals := _room_values(_a(raw, "baseline"))
	var press_vals := _room_values(_a(raw, "pressure"))
	if calm_vals.is_empty() or press_vals.is_empty():
		return {"score": 0.0, "detail": "no pressure room"}
	var calm := FpsDrill.mean_value(calm_vals, calm_vals.size())
	var later := FpsDrill.mean_value(press_vals, press_vals.size())
	var retention := FpsDrill.clamp01(later / maxf(calm, FpsComposureDrill.BASELINE_FLOOR))
	var share := FpsComposureDrill.RETENTION_SHARE
	var score := share * retention + (1.0 - share) * later
	return {"score": score, "detail": "kept %d%% of baseline" % roundi(100.0 * later / maxf(calm, 0.001))}


# ---- 5 Hill ---------------------------------------------------------------------------------------------------------

## Assault: kills share x (time vs par, accuracy, health left); not ending in the ring halves it.
static func breach(raw: Dictionary) -> Dictionary:
	var opfor := maxi(_i(raw, "opfor", BREACH_OPFOR), 1)
	var kills := clampi(_i(raw, "kills"), 0, opfor)
	var hits := maxi(_i(raw, "hits"), 0)
	var shots := maxi(_i(raw, "shots", hits), hits)
	var par := maxf(_f(raw, "par", BREACH_PAR), 0.001)
	var secs := _f(raw, "secs", par * BREACH_LIMIT_MULT)
	var hp := health01(_f(raw, "health"))
	var speed := FpsDrill.time_score(secs, par, par * BREACH_LIMIT_MULT)
	var acc := float(hits) / float(maxi(shots, 1))
	var base := 0.45 * speed + 0.3 * acc + 0.25 * hp
	var captured := _b(raw, "captured") and kills >= opfor
	var score := base * float(kills) / float(opfor) * (1.0 if captured else BREACH_UNCAPTURED)
	var detail := "%d / %d down in %.1f s - %d%% acc - %d hp" % [kills, opfor, secs, roundi(acc * 100.0), roundi(hp * 100.0)]
	return {"score": score, "detail": detail if captured else detail + " - ring not taken"}


## Health as 0..1 (accepts 0..100 too).
static func health01(h: float) -> float:
	return clampf(h / 100.0 if h > 1.0 else h, 0.0, 1.0)


## Hold: time in the ring and kills (FpsDrill.hold_score), minus a share per down. Being downed ends the hold, so
## `held` is short and the presence share is partial credit.
static func anchor(raw: Dictionary) -> Dictionary:
	var total := maxf(_f(raw, "hold_secs", ANCHOR_SECS), 0.001)
	var held := clampf(_f(raw, "held"), 0.0, total)
	var kills := maxi(_i(raw, "kills"), 0)
	var attackers := maxi(_i(raw, "attackers", ANCHOR_ATTACKERS), kills)
	var downed := _b(raw, "downed")
	var downs := maxi(_i(raw, "downs"), 1 if downed else 0)
	var score := FpsDrill.hold_score(held, total, kills, attackers) - ANCHOR_DOWN_PENALTY * float(downs)
	var tail := " - downed" if downed else ""
	return {"score": score, "detail": "held %d / %d s - %d kill%s%s" % [roundi(held), roundi(total), kills, "" if kills == 1 else "s", tail]}


## Rotate and retake: route quality (time exposed), arriving before B's clock, contesting from cover.
static func retake(raw: Dictionary) -> Dictionary:
	var clock := maxf(_f(raw, "clock", 30.0), 0.001)
	var arrive := _f(raw, "arrive_secs", clock * 2.0)
	var route := FpsDrill.clamp01(1.0 - _f(raw, "exposure", RETAKE_EXPOSURE_REF) / RETAKE_EXPOSURE_REF)
	var on_time := FpsDrill.clamp01((clock - arrive) / clock * 2.0) if arrive <= clock else 0.0
	var cover := FpsDrill.clamp01(_f(raw, "cover_share"))
	var done := _b(raw, "retaken")
	var score := (0.35 * route + 0.3 * on_time + 0.35 * cover) * (1.0 if done else RETAKE_FAILED)
	var how := String(_v(raw, "route", "route"))
	var tail := "B retaken with %d s left" % roundi(maxf(clock - arrive, 0.0)) if done else "B lost"
	return {"score": score, "detail": "%s - %s" % [how, tail]}
