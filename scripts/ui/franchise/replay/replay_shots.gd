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
static func camera_clear(solids_: Array, p: Vector3) -> bool:
	for s: Dictionary in solids_:
		if p.y < float(s["h"]) + 0.5 and (s["rect"] as Rect2).grow(CAM_MARGIN).has_point(Vector2(p.x, p.z)):
			return false
	return true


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
