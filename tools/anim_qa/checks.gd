extends RefCounted
## Animation QA: the checks run over one scenario's frames (tools/anim_qa/rig.gd samples). Each returns findings
## {check, bone, value, limit, severity (how far past the limit, 1 = at it), frame, t, phase, clip, detail}; `run`
## keeps the worst frame per (check, bone) with the count of failing frames.

const Rig := preload("res://tools/anim_qa/rig.gd")

## Elbow / forearm / hand inside the chest (GltfRifleRig._clear_elbow's ellipse: half-widths across and through, the
## centre's forward offset, and the band along the spine it covers, from Spine2). Below this ellipse value it is inside.
const TORSO_HALF_X := 0.22
const TORSO_HALF_Z := 0.17
const TORSO_FWD := 0.03
const TORSO_BAND := Vector2(-0.30, 0.12)
const TORSO_LIMIT := 0.7
## A limb segment longer or shorter than its rest length by more than this fraction.
const STRETCH_LIMIT := 0.06
## A bone (in his own frame) moving more than this in one frame, and this many times more than the frames either side.
const POP_MIN := 0.07
const POP_RATIO := 3.5
## The whole soldier moving more than this (m) in one frame.
const ROOT_POP := 0.3
## Hips height (his own frame): crouched no higher than CROUCH_HIPS_MAX (a crouch-walk is ~0.93, standing gaits 1.05+),
## standing no lower than STAND_HIPS_MIN (a crouch is ~0.56); and how long a stance must hold before it counts.
const CROUCH_HIPS_MAX := 1.0
const STAND_HIPS_MIN := 0.85
const CROUCH_SETTLE := 0.45
const STAND_SETTLE := 0.6
## From this long after he starts shooting at a point, the barrel and the body must be on it (degrees).
const AIM_SETTLE := 0.25
const RIFLE_OFF := 12.0
const BODY_OFF := 30.0
## The support hand off the foregrip while the rifle rig holds it at full weight (m).
const HAND_OFF := 0.08
## A foot or toe below the floor (m).
const BELOW_GROUND := -0.06
## The planted foot's 90th-percentile horizontal speed (m/s) over a moving phase (soldier_motion_report.stance_slip).
const SLIDE_LIMIT := 0.9
const SLIDE_SETTLE := 0.6

const ARMS := [["Left", "LeftArm", "LeftForeArm", "LeftHand"], ["Right", "RightArm", "RightForeArm", "RightHand"]]
const LEGS := [["LeftUpLeg", "LeftLeg", "LeftFoot"], ["RightUpLeg", "RightLeg", "RightFoot"]]
const FEET := ["LeftFoot", "LeftToeBase", "RightFoot", "RightToeBase"]
const TRANSITION_CLIPS := ["stand_to_crouch", "crouch_to_stand"]


## Every check over `frames`, aggregated: one finding per (check, bone), its worst frame, with `frames` = failing count.
static func run(frames: Array, rig) -> Array:
	var raw: Array = []
	raw.append_array(_torso(frames))
	raw.append_array(_stretch(frames, rig))
	raw.append_array(_pops(frames))
	raw.append_array(_stance(frames))
	raw.append_array(_aim(frames))
	raw.append_array(_support_hand(frames))
	raw.append_array(_ground(frames))
	raw.append_array(_slide(frames))
	raw.append_array(_expect(frames))
	var best := {}
	for f: Dictionary in raw:
		var k := "%s|%s" % [f["check"], f["bone"]]
		if not best.has(k):
			best[k] = f
			f["frames"] = 1
			continue
		var b: Dictionary = best[k]
		var n: int = b["frames"] + 1
		if f["severity"] > b["severity"]:
			best[k] = f
		best[k]["frames"] = n
	var out := best.values()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["severity"] > b["severity"])
	return out


static func _f(check: String, bone: String, value: float, limit: float, severity: float, i: int, s: Dictionary,
		detail := "") -> Dictionary:
	var c: Dictionary = s["ctx"]
	return {"check": check, "bone": bone, "value": snappedf(value, 0.001), "limit": limit, "severity": severity,
		"frame": i, "t": snappedf(float(c.get("phase_t", 0.0)), 0.01), "phase": c.get("phase", ""), "clip": s["clip"],
		"state": s["state"], "detail": detail}


static func _p(s: Dictionary, bone: String) -> Vector3:
	return s["world"][Rig.bi(bone)]


static func _l(s: Dictionary, bone: String) -> Vector3:
	return s["local"][Rig.bi(bone)]


## Elbow, forearm middle and hand inside the chest - the left arm vanishing into him (#225's sprint arm).
static func _torso(frames: Array) -> Array:
	var out: Array = []
	for i in frames.size():
		var s: Dictionary = frames[i]
		if not s["alive"]:
			continue
		var ch: Array = s["chest"]
		for arm: Array in ARMS:
			var el := _p(s, arm[2])
			var ha := _p(s, arm[3])
			var pts := {arm[0] + "Elbow": el, arm[0] + "ForeArmMid": (el + ha) * 0.5, arm[0] + "Hand": ha}
			for n: String in pts:
				var rel: Vector3 = pts[n] - ch[0]
				var u: float = rel.dot(ch[2])
				if u < TORSO_BAND.x or u > TORSO_BAND.y:
					continue
				var x: float = rel.dot(ch[1]) / TORSO_HALF_X
				var z: float = (rel.dot(ch[3]) - TORSO_FWD) / TORSO_HALF_Z
				var e := x * x + z * z
				if e < TORSO_LIMIT:
					out.append(_f("limb_in_torso", n, e, TORSO_LIMIT, TORSO_LIMIT / maxf(e, 0.05), i, s,
						"%s %.2f inside the chest ellipse (1 = its surface)" % [n, e]))
	return out


## A limb segment not its rest length (IK pulling the arm apart, a leg layer squashing the knee).
static func _stretch(frames: Array, rig) -> Array:
	var out: Array = []
	var segs: Array = []
	for a: Array in ARMS:
		segs.append([a[1], a[2]])
		segs.append([a[2], a[3]])
	for l: Array in LEGS:
		segs.append([l[0], l[1]])
		segs.append([l[1], l[2]])
	var rest := {}
	for sg: Array in segs:
		rest[sg[0] + ">" + sg[1]] = rig.rest_length(sg[0], sg[1])
	for i in frames.size():
		var s: Dictionary = frames[i]
		for sg: Array in segs:
			var r: float = rest[sg[0] + ">" + sg[1]]
			var d := absf(_p(s, sg[0]).distance_to(_p(s, sg[1])) / r - 1.0)
			if d > STRETCH_LIMIT:
				out.append(_f("limb_stretch", sg[1], d, STRETCH_LIMIT, d / STRETCH_LIMIT, i, s,
					"%s-%s %+.0f%% of rest" % [sg[0], sg[1], d * 100.0]))
	return out


## A bone jumping in one frame where the frames either side are still (a clip snapping instead of blending), and the
## whole soldier jumping (a snap or teleport). Read in his own frame, so his turning doesn't count.
static func _pops(frames: Array) -> Array:
	var out: Array = []
	var n := frames.size()
	if n < 4:
		return out
	var d: Array = []   # d[i][b]: bone b's move from frame i-1 to i
	d.append(PackedFloat32Array())
	for i in range(1, n):
		var row := PackedFloat32Array()
		var a: PackedVector3Array = frames[i - 1]["local"]
		var b: PackedVector3Array = frames[i]["local"]
		for k in Rig.BONES.size():
			row.append(a[k].distance_to(b[k]))
		d.append(row)
	for i in range(2, n - 1):
		var s: Dictionary = frames[i]
		if s["ctx"].get("snap", false):
			continue   # SoldierActor.aim_shot squares him up to a live round at once, by design
		var worst := -1
		var sev := 0.0
		var bones: PackedStringArray = []
		for k in Rig.BONES.size():
			var m: float = d[i][k]
			if m <= POP_MIN:
				continue
			var nb := maxf(maxf(d[i - 1][k], d[i + 1][k]), 0.01)
			if m > POP_RATIO * nb:
				bones.append(Rig.BONES[k])
				if (m / nb) / POP_RATIO > sev:
					sev = (m / nb) / POP_RATIO
					worst = k
		if worst >= 0:   # one finding per popping frame, named by the clip it popped into (bones listed)
			var m: float = d[i][worst]
			out.append(_f("pop", String(s["clip"]), m, POP_MIN, sev, i, s, "%s %.2f m in one frame (%d bones: %s)" % [
				Rig.BONES[worst], m, bones.size(), ", ".join(bones.slice(0, 5))]))
	for i in range(1, n):
		var s: Dictionary = frames[i]
		var c: Dictionary = s["ctx"]
		if c.get("phase", "") == "round_reset" and float(c.get("phase_t", 1.0)) < 0.05:
			continue
		var m: float = (s["pos"] as Vector3).distance_to(frames[i - 1]["pos"])
		if m > ROOT_POP:
			out.append(_f("root_pop", "root", m, ROOT_POP, m / ROOT_POP, i, s, "the soldier jumped %.2f m" % m))
	return out


## Hips at the wrong height for the stance he holds: standing up while crouched (#225's crouched hit), crouching while
## standing. Transitions (stand_to_crouch / crouch_to_stand) and the dead are left out.
static func _stance(frames: Array) -> Array:
	var out: Array = []
	var held := 0.0
	var prev: Variant = null
	for i in frames.size():
		var s: Dictionary = frames[i]
		var cr: bool = s["crouched"] or bool(s.get("kneeling", false))
		held = held + Rig.DT if cr == prev else 0.0
		prev = cr
		if not s["alive"] or String(s["clip"]) in TRANSITION_CLIPS or String(s["clip"]).contains("death"):
			continue
		var h: float = _l(s, "Hips").y
		if cr and held >= CROUCH_SETTLE and h > CROUCH_HIPS_MAX:
			out.append(_f("stance_crouched_hips_high", "Hips", h, CROUCH_HIPS_MAX, 1.0 + (h - CROUCH_HIPS_MAX) / 0.1, i, s,
				"crouched %.2f s but hips at %.2f m (standing height)" % [held, h]))
		elif not cr and held >= STAND_SETTLE and h < STAND_HIPS_MIN:
			out.append(_f("stance_standing_hips_low", "Hips", h, STAND_HIPS_MIN, 1.0 + (STAND_HIPS_MIN - h) / 0.1, i, s,
				"standing %.2f s but hips at %.2f m (crouched height)" % [held, h]))
	return out


## The rifle not pointing where he shoots, or his body not facing it (#225's AI rifle off its shots).
static func _aim(frames: Array) -> Array:
	var out: Array = []
	for i in frames.size():
		var s: Dictionary = frames[i]
		var c: Dictionary = s["ctx"]
		if not c.has("aim_at") or not s["alive"] or not s["rifle_visible"]:
			continue
		if float(s["t"]) - float(c["aim_since"]) < float(c.get("aim_settle", AIM_SETTLE)):
			continue
		if s["state"] == "sprint" and c.get("shot_state", "") != "sprint":
			continue   # he broke into a sprint after the round: the rifle comes down, fine (a round FROM a sprint is not)
		var at: Vector3 = c["aim_at"]
		var to: Vector3 = (at - s["muzzle"]).normalized()
		var off := rad_to_deg((s["barrel"] as Vector3).angle_to(to))
		if off > RIFLE_OFF:
			out.append(_f("rifle_off_target", "rifle", off, RIFLE_OFF, off / RIFLE_OFF, i, s,
				"barrel %.0f deg off the point he is shooting at" % off))
		var p: Vector3 = s["pos"]
		var flat := Vector2(at.x - p.x, at.z - p.z)
		if flat.length() > 0.5:
			var face := Vector2(-sin(s["yaw"]), -cos(s["yaw"]))
			var bo := rad_to_deg(absf(face.angle_to(flat)))
			if bo > BODY_OFF:
				out.append(_f("body_off_target", "root", bo, BODY_OFF, bo / BODY_OFF, i, s,
					"body faces %.0f deg away from the point he is shooting at" % bo))
	return out


## The support hand off the foregrip while the rig holds it there at full weight.
static func _support_hand(frames: Array) -> Array:
	var out: Array = []
	for i in frames.size():
		var s: Dictionary = frames[i]
		if float(s["two_hand"]) < 0.95 or not s["alive"] or not s["rifle_visible"]:
			continue
		var d := _p(s, "LeftHand").distance_to(s["left_target"])
		if d > HAND_OFF:
			out.append(_f("support_hand_off_rifle", "LeftHand", d, HAND_OFF, d / HAND_OFF, i, s,
				"left hand %.0f cm off the foregrip" % (d * 100.0)))
	return out


static func _ground(frames: Array) -> Array:
	var out: Array = []
	for i in frames.size():
		var s: Dictionary = frames[i]
		if not s["alive"]:
			continue
		for b: String in FEET:
			var y := _p(s, b).y
			if y < BELOW_GROUND:
				out.append(_f("below_ground", b, -y, -BELOW_GROUND, y / BELOW_GROUND, i, s, "%.0f cm under the floor" % (-y * 100.0)))
	return out


## Feet skating: the planted foot's horizontal speed over each moving phase, once its gait has settled.
static func _slide(frames: Array) -> Array:
	var out: Array = []
	var phases := {}
	for i in frames.size():
		var s: Dictionary = frames[i]
		var c: Dictionary = s["ctx"]
		if not s["alive"] or float(c.get("phase_t", 0.0)) < SLIDE_SETTLE:
			continue
		var k := String(c.get("phase", ""))
		if not phases.has(k):
			phases[k] = []
		phases[k].append(i)
	for k: String in phases:
		var idx: Array = phases[k]
		if idx.size() < 30:
			continue
		var p0: Vector3 = frames[idx[0]]["pos"]
		var p1: Vector3 = frames[idx[-1]]["pos"]
		if Vector2(p1.x - p0.x, p1.z - p0.z).length() / (idx.size() * Rig.DT) < 0.3:
			continue   # standing still: nothing to plant against
		var rows: Array = []
		for i: int in idx:
			rows.append([_p(frames[i], "LeftToeBase"), _p(frames[i], "RightToeBase")])
		var sl := _stance_slip(rows, Rig.DT)
		if sl[1] > SLIDE_LIMIT:
			var mid: int = idx[idx.size() / 2]
			out.append(_f("foot_slide", "feet", sl[1], SLIDE_LIMIT, sl[1] / SLIDE_LIMIT, mid, frames[mid],
				"planted foot slides %.2f m/s (p90; mean %.2f) in %s" % [sl[1], sl[0], k]))
	return out


## Like soldier_motion_report.stance_slip (mean and 90th-percentile horizontal speed of the lower toe while it is down),
## but "down" is measured from the 10th-percentile low point, so one deep frame (a blend dipping a toe) doesn't leave
## only a handful of odd frames counted; under 12 planted frames it reports nothing.
static func _stance_slip(rows: Array, dt: float) -> Array:
	var lows: Array[float] = []
	for r: Array in rows:
		lows.append(minf(r[0].y, r[1].y))
	lows.sort()
	var low: float = lows[int(lows.size() * 0.1)]
	var slips: Array[float] = []
	for i in rows.size() - 1:
		var k := 0 if rows[i][0].y <= rows[i][1].y else 1
		var a: Vector3 = rows[i][k]
		var b: Vector3 = rows[i + 1][k]
		if a.y < low + 0.04:
			slips.append(Vector2(b.x - a.x, b.z - a.z).length() / dt)
	if slips.size() < 12:
		return [0.0, 0.0]
	slips.sort()
	var mean := 0.0
	for x in slips:
		mean += x
	return [mean / slips.size(), slips[int(slips.size() * 0.9)]]


## A phase's expectations (state leaking where it shouldn't, e.g. a reload carried into the next round).
static func _expect(frames: Array) -> Array:
	var out: Array = []
	for i in frames.size():
		var s: Dictionary = frames[i]
		var c: Dictionary = s["ctx"]
		var e: Dictionary = c.get("expect", {})
		if e.is_empty():
			continue
		if e.get("no_reload", false):
			if bool(s.get("reloading", false)) or String(s["clip"]).begins_with("reload") or String(s["state"]).begins_with("reload"):
				out.append(_f("state_leak_reload", "weapon", 1.0, 1.0, 2.0, i, s,
					"still reloading in the new round (clip %s, state %s)" % [s["clip"], s["state"]]))
		if e.get("standing", false):
			if s["crouched"] or bool(s.get("kneeling", false)):
				out.append(_f("state_leak_stance", "Hips", 1.0, 1.0, 2.0, i, s, "still crouched/kneeling in the new round"))
	return out
