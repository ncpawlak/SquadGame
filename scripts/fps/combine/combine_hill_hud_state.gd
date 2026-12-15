class_name CombineHillHudState
extends RefCounted
## What the Hill HUD shows each frame, read off a CombineHillSlice: the phase banner and subline, the steps widget's
## live text, and the CombineHillHud state (ring dial, health, lane card, route card, cover pill, edge arrows, downed).

## The retake routes as the route card shows them: name, what it is, and how exposed it runs (0..1).
const ROUTES := [
	{"id": &"open", "name": "Open lane", "about": "straight down the slope", "exposure": 0.9},
	{"id": &"trench", "name": "Covered trench", "about": "below the skyline", "exposure": 0.35},
	{"id": &"flank", "name": "Long flank", "about": "round the left side", "exposure": 0.1, "call": true},
]
const LANE_NAMES := ["North lane", "East lane", "South lane"]
## Route card times: a jog over the painted lane.
const ROUTE_PACE := 3.6


static func route_def(id: StringName) -> Dictionary:
	for r in ROUTES:
		if r["id"] == id:
			return r
	return {"id": id, "name": String(id).capitalize(), "about": "", "exposure": 0.5}


## Length of route `id`'s painted lane (m).
static func route_length(id: StringName) -> float:
	var pts: Array = CombineStations.HILL_ROUTES[id]
	var n := 0.0
	for i in range(1, pts.size()):
		n += (pts[i - 1] as Vector2).distance_to(pts[i])
	return n


## Live text on the steps widget's right ("2 / 5", "0:41 left").
static func step_bests(sl: CombineHillSlice) -> Dictionary:
	var out := {}
	if sl.rep == null:
		return out
	out[&"breach"] = "%d / %d" % [sl.rep.b_kills, CombineScoring.BREACH_OPFOR]
	match sl.rep.phase:
		CombineHillRep.Phase.BREACH:
			out[&"ring_a"] = "%d%%" % roundi(sl.rep.capture_frac() * 100.0) if sl.rep.capture > 0.0 else ""
		CombineHillRep.Phase.ANCHOR:
			out[&"anchor"] = "%s left" % CombineHillSlice.clock(sl.rep.time_left())
		CombineHillRep.Phase.RETAKE:
			out[&"retake"] = CombineHillSlice.clock(sl.rep.time_left())
	if sl.rep.phase > CombineHillRep.Phase.ANCHOR:
		out[&"anchor"] = "%d / %d s" % [roundi(sl.rep.a_held), roundi(CombineScoring.ANCHOR_SECS)]
	return out


## The phase title (banner), its colour and the subline under it.
static func phase_lines(sl: CombineHillSlice) -> Array:
	if sl.rep == null or sl.mode != CombineHillSlice.Mode.REP:
		return ["", Color.WHITE, ""]
	var pre := "PRACTICE  " if sl.rep.practice else ""
	match sl.rep.phase:
		CombineHillRep.Phase.BREACH:
			return ["ASSAULT  -  TAKE A", CombineHillHud.GREEN, "%sOPFOR %d/%d  -  %s / PAR %d s  -  ACC %d%%  -  HP %d" % [pre,
				sl.rep.alive_opfor(), CombineScoring.BREACH_OPFOR, _secs(sl.rep.t), roundi(CombineScoring.BREACH_PAR),
				roundi(sl._acc() * 100.0), roundi(sl.body.health)]]
		CombineHillRep.Phase.CALL:
			return ["COUNTER-ATTACK", CombineHillHud.AMBER, "%sGet in ring A" % pre]
		CombineHillRep.Phase.ANCHOR:
			return ["HOLD A  -  %s" % CombineHillSlice.clock(sl.rep.time_left()), CombineHillHud.AMBER,
				"%sIN RING %d s  -  KILLS %d  -  DOWNS %d  -  HP %d" % [pre, roundi(sl.rep.a_held), sl.rep.a_kills,
				1 if sl.rep.a_downed else 0, roundi(sl.body.health)]]
		CombineHillRep.Phase.RADIO:
			return ["B IS FALLING", CombineHillHud.RED, "%sRotate to B" % pre]
		CombineHillRep.Phase.RETAKE:
			var r := "PICK A LANE" if sl.rep.route == &"" else String(route_def(sl.rep.route)["name"]).to_upper()
			return ["RETAKE B  -  %s" % CombineHillSlice.clock(sl.rep.time_left()), CombineHillHud.RED,
				"%sROUTE: %s  -  EXPOSED %.1f s  -  B %d m" % [pre, r, sl.rep.exposure,
				roundi(sl.pos2().distance_to(CombineHillRep.ring_b()))]]
		CombineHillRep.Phase.DOWNED:
			return ["DOWNED", CombineHillHud.RED, ""]
	return ["", Color.WHITE, ""]


static func _secs(s: float) -> String:
	return "%d:%04.1f" % [floori(s / 60.0), fmod(s, 60.0)]


## Everything CombineHillHud draws this frame.
static func hill_state(sl: CombineHillSlice) -> Dictionary:
	var s := {"hp": -1.0}
	if sl.rep == null or sl.mode != CombineHillSlice.Mode.REP:
		return s
	s["hp"] = sl.body.health / maxf(sl.body.max_health, 1.0)
	if not sl.downed_info.is_empty():
		s["downed"] = sl.downed_info
	var w := sl.body.weapon
	if sl.body.armed and w != null:
		s["ammo"] = {"mag": w.ammo, "size": w.mag_size(), "reloading": w.reloading}
	var ph := sl.rep.phase
	match ph:
		CombineHillRep.Phase.BREACH:
			var alive := sl.rep.alive_opfor()
			s["ring"] = {"letter": "A", "status": "locked" if alive > 0 else "clear - stand in it",
				"sub": "%d OPFOR on A" % alive if alive > 0 else "capturing %d%%" % roundi(sl.rep.capture_frac() * 100.0),
				"frac": sl.rep.capture_frac(), "color": CombineHillHud.RED if alive > 0 else CombineHillHud.GREEN}
		CombineHillRep.Phase.CALL, CombineHillRep.Phase.ANCHOR:
			var held := sl.rep.in_ring_a()
			s["ring"] = {"letter": "A", "status": "held" if held else "step in",
				"sub": "in the ring · %d s of %d" % [roundi(sl.rep.a_held), roundi(CombineScoring.ANCHOR_SECS)],
				"frac": sl.rep.a_held / CombineScoring.ANCHOR_SECS, "color": CombineHillHud.GREEN if held else CombineHillHud.AMBER}
			if ph == CombineHillRep.Phase.ANCHOR:
				s["lanes"] = lane_counts(sl)
		CombineHillRep.Phase.RADIO, CombineHillRep.Phase.RETAKE:
			var radio := ph == CombineHillRep.Phase.RADIO
			# On the radio B's team and clock haven't started yet: show what's coming.
			var alive := CombineHillRep.B_DEFENDERS if radio else sl.rep.alive_opfor()
			var secs := CombineHillRep.B_CLOCK if radio else sl.rep.time_left()
			var clear := not radio and alive == 0
			s["ring"] = {"letter": "B", "status": "capturing" if clear else "falling",
				"sub": "%d OPFOR on B · %d s on the clock" % [alive, ceili(secs)] if not clear
					else "capturing %d%%" % roundi(sl.rep.capture_frac() * 100.0),
				"frac": sl.rep.capture_frac() if clear else sl.rep.time_left() / CombineHillRep.B_CLOCK if ph == CombineHillRep.Phase.RETAKE else 1.0,
				"color": CombineHillHud.GREEN if clear else CombineHillHud.RED}
			s["routes"] = route_rows(sl)
			if ph == CombineHillRep.Phase.RETAKE:
				var p := sl.pos2()
				if CombineHillRep.near_cover(p):
					s["cover"] = "IN COVER"
				elif sl.rep.seen_by_opfor():
					s["cover"] = "EXPOSED"
	if ph in [CombineHillRep.Phase.ANCHOR, CombineHillRep.Phase.RETAKE]:
		s["arrows"] = sl.offscreen_arrows()
	return s


## The hold's lanes and how many attackers are still on each.
static func lane_counts(sl: CombineHillSlice) -> Array:
	var out: Array = []
	for i in CombineStations.HILL_LANES.size():
		out.append({"name": LANE_NAMES[i], "left": 0})
	for o in sl.rep.opfor:
		if not o.alive or o.kind != CombineOpfor.Kind.ATTACK or o.spots.is_empty():
			continue
		for i in CombineStations.HILL_LANES.size():
			if (CombineStations.HILL_LANES[i][0] as Vector2).distance_to(o.spots[0]) < 0.1:
				out[i]["left"] += 1
	return out


static func route_rows(sl: CombineHillSlice) -> Array:
	var longest := 0.0
	for r in ROUTES:
		longest = maxf(longest, route_length(r["id"]))
	var out: Array = []
	for r in ROUTES:
		var secs := route_length(r["id"]) / ROUTE_PACE
		out.append({"name": r["name"], "sub": "~%d s · %s" % [roundi(secs), r["about"]],
			"time": route_length(r["id"]) / longest, "exposure": r["exposure"],
			"chosen": sl.rep.route == r["id"], "call": r.get("call", false)})
	return out
