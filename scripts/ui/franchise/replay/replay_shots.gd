class_name ReplayShots
extends RefCounted
## Camera placement for the round replay: picks a shot position around the shooter-victim line by scoring candidates, and
## answers "is the line of sight blocked" / "is the camera inside a prop" against the sim's own prop footprints.
## Plain data in and out (no nodes), so it is unit-testable.
##
## A candidate sits on an arc around the pair (three-quarter angles on both sides plus close over-the-shoulder ones),
## 6 to 12 m out and 3 to 4.2 m up. It is scored on:
##   - line of sight from the camera to the shooter and to the victim (chest and head) not crossing a prop box,
##   - the camera not being inside or right against a prop (CAM_MARGIN), at the start of the push-in and at its end,
##   - both soldiers staying inside the middle FRAME_KEEP (60%) of the frame at the start and at the end of the push-in,
##   - the two not lining up behind each other on screen,
##   - a mild preference for ~50 degrees off the line, ~9 m out and the side the last shot used (so cuts do not flip).

const FRAME_KEEP := 0.6
const CAM_MARGIN := 0.7
const CHEST := 1.5
const HEAD := 2.3
const MIN_PUSH_RADIUS := 4.5
const PUSH_END_SCALE := 0.62
const PUSH_END_HEIGHT := 2.6
## Approximate prop heights in metres by kind (the sim only stores footprints). Kinds not listed do not block sight.
const HEIGHTS := {
	&"wall": 3.2, &"pillar": 3.4, &"container": 2.6, &"bleachers": 3.0, &"tree": 6.0, &"hedge": 1.8,
	&"car": 1.5, &"truck": 2.8, &"bus": 3.0, &"dumpster": 1.5, &"barrels": 1.0, &"sandbags": 0.9, &"barrier": 1.0,
	&"stall": 2.4, &"crate": 1.2, &"planter": 1.0, &"dugout": 2.2, &"boat": 1.5, &"cabana": 2.5, &"hay": 1.5, &"table": 0.9,
}
const ANGLES := [10.0, 30.0, 50.0, 75.0, 105.0]
const HEIGHTS_CAM := [3.0, 4.2]


## The arena's solid props as [{rect: Rect2 (x, z), h: float}].
static func solids(arena: ArenaMap) -> Array:
	var out: Array = []
	if arena == null:
		return out
	for p: Dictionary in arena.props:
		var k: StringName = p["k"]
		if HEIGHTS.has(k):
			out.append({"rect": p["rect"], "h": float(HEIGHTS[k])})
	return out


## True when the segment a -> b passes through any prop box.
static func blocked(solids_: Array, a: Vector3, b: Vector3) -> bool:
	var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z))
	var seg := Rect2(lo, Vector2(absf(b.x - a.x), absf(b.z - a.z)))
	var d := b - a
	for s: Dictionary in solids_:
		var r: Rect2 = s["rect"]
		if not seg.intersects(r, true):
			continue
		var t0 := 0.0
		var t1 := 1.0
		var ok := true
		for ax in 3:
			var lo_v: float = [r.position.x, 0.0, r.position.y][ax]
			var hi_v: float = [r.end.x, float(s["h"]), r.end.y][ax]
			var av: float = [a.x, a.y, a.z][ax]
			var dv: float = [d.x, d.y, d.z][ax]
			if absf(dv) < 0.000001:
				if av < lo_v or av > hi_v:
					ok = false
					break
			else:
				var ta := (lo_v - av) / dv
				var tb := (hi_v - av) / dv
				t0 = maxf(t0, minf(ta, tb))
				t1 = minf(t1, maxf(ta, tb))
				if t0 > t1:
					ok = false
					break
		if ok:
			return true
	return false


## False when the camera at `p` would sit inside, or within CAM_MARGIN of, a prop.
static func camera_clear(solids_: Array, p: Vector3, margin := CAM_MARGIN) -> bool:
	for s: Dictionary in solids_:
		if p.y < float(s["h"]) + 0.5 and (s["rect"] as Rect2).grow(margin).has_point(Vector2(p.x, p.z)):
			return false
	return true


## True when a kill-cam camera at `p` stays on the field, inside the ad hoardings.
static func in_field(p: Vector3) -> bool:
	return absf(p.x) <= ArenaMap.HALF.x - 0.5 and absf(p.z) <= ArenaMap.HALF.y - 0.5


## How far outside the middle `keep` of the frame the points land (0 = all inside). Camera at `pos` looking at `aim`.
static func frame_error(pos: Vector3, aim: Vector3, fov_deg: float, aspect: float, pts: Array, keep := FRAME_KEEP) -> float:
	var fwd := (aim - pos).normalized()
	var right := fwd.cross(Vector3.UP)
	if right.length() < 0.001:
		return 99.0
	right = right.normalized()
	var up := right.cross(fwd)
	var hy := tan(deg_to_rad(fov_deg) * 0.5)
	var hx := hy * aspect
	var err := 0.0
	for p: Vector3 in pts:
		var v := p - pos
		var z := v.dot(fwd)
		if z < 0.1:
			return 99.0
		err += maxf(absf(v.dot(right) / z) / hx - keep, 0.0) + maxf(absf(v.dot(up) / z) / hy - keep, 0.0)
	return err


## Where the camera looks: the middle of a close pair, further toward the victim for a long shot; `u` (0..1) slides the
## look point halfway to the victim's chest during the push-in.
static func aim(k: Vector3, v: Vector3, u := 0.0) -> Vector3:
	var flat := Vector2(v.x - k.x, v.z - k.z).length()
	var kc := k + Vector3(0, CHEST, 0)
	var vc := v + Vector3(0, CHEST, 0)
	var a0 := kc.lerp(vc, 0.5 if flat < 14.0 else 0.65)
	return a0.lerp(vc, 0.5 * u)


static func fov_for(k: Vector3, v: Vector3, u := 0.0) -> float:
	var flat := Vector2(v.x - k.x, v.z - k.z).length()
	return lerpf(40.0 if flat < 14.0 else 36.0, 30.0 if flat < 14.0 else 27.0, u)


## Camera position for a candidate: `anchor` ("k" or "m"), horizontal offset `off` (x, z) scaled by `scale`, height `h`.
static func place(k: Vector3, v: Vector3, anchor: String, off: Vector2, scale: float, h: float) -> Vector3:
	var base := k if anchor == "k" else (k + v) * 0.5
	var o := off * scale
	var min_r := MIN_PUSH_RADIUS if anchor == "k" else MIN_PUSH_RADIUS + 1.0
	if o.length() < min_r:
		o = off.normalized() * min_r
	return Vector3(base.x + o.x, h, base.z + o.y)


## Picks the best shot position for the pair. Returns {anchor, off: Vector2, h, side, score, ok}; `ok` is false when no
## candidate could keep both soldiers in sight (the best of a bad lot is still returned).
## ctx: {bounds: Rect2 (x, z; the camera stays inside, grown by 5 m), aspect: float, prefer_side: int (-1, 0, 1)}
static func choose(solids_: Array, k: Vector3, v: Vector3, ctx: Dictionary) -> Dictionary:
	var bounds: Rect2 = ctx.get("bounds", Rect2(-48, -30, 96, 60)).grow(5.0)
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var prefer := int(ctx.get("prefer_side", 0))
	var dir := Vector3(v.x - k.x, 0.0, v.z - k.z)
	var flat := dir.length()
	dir = dir.normalized() if flat > 0.5 else Vector3(0, 0, 1)
	var back := -dir
	var short := flat < 24.0
	var pts := [k + Vector3(0, CHEST, 0), v + Vector3(0, CHEST, 0)]
	var best := {}
	var best_score := -INF
	for side in [-1, 1]:
		for ang in ANGLES:
			var rot := back.rotated(Vector3.UP, float(side) * deg_to_rad(ang))
			var opts: Array = []
			for r in [6.0, 8.5, 11.5]:
				opts.append(["k", r])
			if short:
				for r in [7.5, 10.5]:
					opts.append(["m", r])
			if flat >= 9.0:   # a wider arc around a pair that is further apart, so both fit the frame
				for r in [minf(flat * 0.9 + 4.0, 24.0), minf(flat * 1.3 + 6.0, 30.0)]:
					opts.append(["m", r])
			for o in opts:
				var off := Vector2(rot.x, rot.z) * float(o[1])
				for h in HEIGHTS_CAM:
					var sc := _score(solids_, k, v, pts, o[0], off, h, bounds, aspect)
					sc -= absf(ang - 50.0) * 0.35 + absf(float(o[1]) - 9.0) * 0.4
					if side == prefer:
						sc += 4.0
					if sc > best_score:
						best_score = sc
						best = {"anchor": o[0], "off": off, "h": h, "side": side, "score": sc}
	if best.is_empty():
		best = {"anchor": "k", "off": Vector2(back.x, back.z) * 8.0, "h": 3.5, "side": 1, "score": -999.0}
	best["ok"] = best_score > 0.0
	return best


static func _score(solids_: Array, k: Vector3, v: Vector3, pts: Array, anchor: String, off: Vector2, h: float, bounds: Rect2, aspect: float) -> float:
	var s := 100.0
	var a := place(k, v, anchor, off, 1.0, h)
	var b := place(k, v, anchor, off, PUSH_END_SCALE, PUSH_END_HEIGHT)
	for p: Vector3 in [a, b]:
		if not bounds.has_point(Vector2(p.x, p.z)) or not camera_clear(solids_, p):
			return -1000.0
	# line of sight from both ends of the move to both soldiers
	for cam: Vector3 in [a, b]:
		for t: Vector3 in [k, v]:
			if blocked(solids_, cam, t + Vector3(0, CHEST, 0)):
				s -= 60.0
			if blocked(solids_, cam, t + Vector3(0, HEAD, 0)):
				s -= 15.0
	# both inside the middle of the frame, at the start and at the end of the push-in
	s -= 80.0 * frame_error(a, aim(k, v, 0.0), fov_for(k, v, 0.0), aspect, pts)
	s -= 80.0 * frame_error(b, aim(k, v, 1.0), fov_for(k, v, 1.0), aspect, pts)
	# the two not stacked on one another on screen
	var ka: Vector3 = ((pts[0] as Vector3) - a).normalized()
	var va: Vector3 = ((pts[1] as Vector3) - a).normalized()
	var sep := rad_to_deg(ka.angle_to(va))
	if sep < 5.0:
		s -= (5.0 - sep) * 6.0
	return s


# --- kill cam ------------------------------------------------------------------------------------------------------
# The kill cam is two close shots on the kill itself: over the shooter's shoulder down his line of fire (the victim in the
# middle of the frame, the shooter's shoulder and rifle at the edge), then a slow-motion close-up of the victim as he
# goes down. Both are placed here and checked against the props like the arc shots above.

const OTS_HEIGHT := 2.35
const OTS_SIDE := 0.9
const OTS_BACKS := [2.6, 3.4, 1.9]
## Wider clearance than CAM_MARGIN: the long lens makes a wall beside the camera fill the edge of the frame.
const OTS_MARGIN := 1.6
const VICTIM_ANGLES := [40.0, 70.0, 15.0, 100.0]
const VICTIM_RADII := [5.0, 6.5]
const VICTIM_MIN_R := 4.5
const VICTIM_HEIGHT := 1.8
const VICTIM_FOV := 38.0


## Unit ground direction from `k` to `v` (+Z when they stand on top of each other).
static func line_dir(k: Vector3, v: Vector3) -> Vector3:
	var d := Vector3(v.x - k.x, 0.0, v.z - k.z)
	return d.normalized() if d.length() > 0.3 else Vector3(0, 0, 1)


## Over-the-shoulder camera: `back` metres behind the shooter `k` on his line to `v`, `side` (+1 right, -1 left) of it.
static func over_shoulder(k: Vector3, v: Vector3, side: int, back: float) -> Vector3:
	var d := line_dir(k, v)
	var right := d.cross(Vector3.UP).normalized()
	var p := k - d * back + right * float(side) * OTS_SIDE
	return Vector3(p.x, OTS_HEIGHT, p.z)


## What the over-the-shoulder camera looks at: the victim's chest.
static func ots_look(v: Vector3) -> Vector3:
	return v + Vector3(0, 1.3, 0)


## Over-the-shoulder field of view: tighter for a long shot so the victim still reads; `u` (0..1) narrows it a little more
## as the shot lands.
static func fov_ots(dist: float, u := 0.0) -> float:
	return clampf(55.0 - 0.7 * dist, 30.0, 50.0) - 6.0 * u


## Valid when the camera is clear of props, sees the shooter's back and sees the victim's chest or, for a kill over
## cover, at least his head.
static func _ots_valid(solids_: Array, k: Vector3, v: Vector3, p: Vector3) -> bool:
	if not in_field(p) or not camera_clear(solids_, p, OTS_MARGIN) or blocked(solids_, p, k + Vector3(0, CHEST, 0)):
		return false
	return not blocked(solids_, p, ots_look(v)) or not blocked(solids_, p, v + Vector3(0, 1.75, 0))


## The over-the-shoulder position for shooter `k` and victim `v`: {side, back, pos, ok}. Tries the right shoulder first,
## then the left, each at a few distances back; `prefer_side` (when not 0) is tried first. `ok` is false when every
## candidate sits in a prop or loses the victim behind one.
static func choose_ots(solids_: Array, k: Vector3, v: Vector3, prefer_side := 0) -> Dictionary:
	var sides := [1, -1] if prefer_side >= 0 else [-1, 1]
	for side in sides:
		for back in OTS_BACKS:
			var p := over_shoulder(k, v, side, back)
			if _ots_valid(solids_, k, v, p):
				return {"side": side, "back": back, "pos": p, "ok": true}
	return {"side": sides[0], "back": OTS_BACKS[0], "pos": over_shoulder(k, v, sides[0], OTS_BACKS[0]), "ok": false}


## True while the over-the-shoulder shot `ots` (choose_ots) still sees the victim from where the shooter now is.
static func ots_still_valid(solids_: Array, k: Vector3, v: Vector3, ots: Dictionary) -> bool:
	return _ots_valid(solids_, k, v, over_shoulder(k, v, int(ots["side"]), float(ots["back"])))


## Victim close-up camera: `r` metres from the victim `v`, `ang` degrees round from the shooter's side of him toward `side`.
static func victim_close(k: Vector3, v: Vector3, side: int, ang: float, r: float) -> Vector3:
	var to_k := -line_dir(k, v)
	var dir := to_k.rotated(Vector3.UP, float(side) * deg_to_rad(ang))
	var p := v + dir * r
	return Vector3(p.x, VICTIM_HEIGHT, p.z)


static func victim_look(v: Vector3) -> Vector3:
	return v + Vector3(0, 0.9, 0)


## The victim close-up position: {side, ang, r, pos, ok}; the side the over-the-shoulder shot used is tried first so the
## cut keeps screen direction. `ok` is false when every candidate is inside a prop or blocked from the victim.
static func choose_victim(solids_: Array, k: Vector3, v: Vector3, prefer_side := 1) -> Dictionary:
	var sides := [1, -1] if prefer_side >= 0 else [-1, 1]
	for ang in VICTIM_ANGLES:
		for r in VICTIM_RADII:
			for side in sides:
				var p := victim_close(k, v, side, ang, r)
				if in_field(p) and camera_clear(solids_, p) and not blocked(solids_, p, victim_look(v)) and not blocked(solids_, p, v + Vector3(0, 0.3, 0)):
					return {"side": side, "ang": ang, "r": r, "pos": p, "ok": true}
	return {"side": sides[0], "ang": VICTIM_ANGLES[0], "r": VICTIM_RADII[0], "pos": victim_close(k, v, sides[0], VICTIM_ANGLES[0], VICTIM_RADII[0]), "ok": false}
