class_name CombineRuckRep
extends RefCounted
## One Ruck Track lap (station 4, ENDURANCE), with no scene: the countdown at the toe line, the lap clock, the distance run
## along the track's centre line, the four corner checkpoints and their splits, and the finish. CombineRuckStation feeds
## it the player's position each frame and turns its events into the HUD, steps and scoring.
##
## The lap: from the start/finish line at x = 0 on the north straight, west to corner 1 (NW), south to corner 2 (SW),
## east to corner 3 (SE), north to corner 4 (NE), then west back over the line: CombineScoring.RUCK_LAP (676 m) on the
## centre line. Distance only counts forward along the current leg, so walls and corners can't be cut.
##
## advance(delta, pos) returns events in order:
##   {type: "count", n}           3, 2, 1 on the toe line (he is held there)
##   {type: "go"}                  the clock starts (the try is spent now)
##   {type: "split", corner, secs, dist}   corner 0..3 passed
##   {type: "done", finished, secs, dist}  lap complete (finished) or timed out (MAX_SECS, the share covered)
## raws() -> {"ruck": {dist, secs, lap}} for CombineDay.record_rep.

enum Phase { READY, COUNT, LIVE, DONE }

## The centre line of the lane, from the start line round the four corners and back.
const PATH: Array[Vector2] = [Vector2(0, -80), Vector2(-83, -80), Vector2(-83, 80), Vector2(95, 80), Vector2(95, -80),
	Vector2(0, -80)]
const CORNER_NAMES: Array[String] = ["NW", "SW", "SE", "NE"]
## A corner counts once he is within this of its end along the leg (the lane is 6 m wide: half of it).
const CORNER_REACH := 3.0
## He must be within this of the centre line for a leg's progress to count (the lane is 6 m wide, plus slack).
const LANE_HALF := 4.0
const COUNT_SECS := 1.0
const COUNT_FROM := 3
## A lap still going after this ends with the share covered.
const MAX_SECS := 420.0
## The projected lap time shows once this many seconds and metres are in (before that the average is noise).
const PROJECT_AFTER := Vector2(5.0, 20.0)

var phase := Phase.READY
var practice := false
## Seconds since GO.
var secs := 0.0
## Leg he is on (0..4) and the metres along it.
var leg := 0
var along := 0.0
var splits: Array[float] = []
var finished := false
var _count_t := 0.0
var _count_n := 0


func _init(is_practice := false) -> void:
	practice = is_practice


# ---- the course (pure) ------------------------------------------------------------------------------------------------

static func lap_length() -> float:
	var total := 0.0
	for i in range(1, PATH.size()):
		total += PATH[i].distance_to(PATH[i - 1])
	return total


static func leg_length(i: int) -> float:
	return PATH[i].distance_to(PATH[i + 1])


## Lap metres at the start of leg `i` (leg 5 / past the end: the whole lap).
static func leg_start(i: int) -> float:
	var total := 0.0
	for k in mini(i, PATH.size() - 1):
		total += leg_length(k)
	return total


## Lap metres at corner `c` (0..3); corner 4 is the finish.
static func corner_dist(c: int) -> float:
	return leg_start(c + 1)


## The centre-line point `d` metres into a lap (wraps).
static func lap_point(d: float) -> Vector2:
	var t := fposmod(d, lap_length())
	for i in PATH.size() - 1:
		var l := leg_length(i)
		if t <= l:
			return PATH[i].lerp(PATH[i + 1], t / l)
		t -= l
	return PATH[0]


## Unit direction of travel `d` metres into a lap.
static func lap_heading(d: float) -> Vector2:
	var t := fposmod(d, lap_length())
	for i in PATH.size() - 1:
		var l := leg_length(i)
		if t < l:
			return (PATH[i + 1] - PATH[i]).normalized()
		t -= l
	return (PATH[1] - PATH[0]).normalized()


## The lane's left-hand side seen running (metres to offset a runner off the centre line).
static func lap_side(d: float) -> Vector2:
	var h := lap_heading(d)
	return Vector2(h.y, -h.x)


## Metres along leg `i` of `pos` (projected on the centre line; unclamped) and its distance off the line.
static func project(i: int, pos: Vector2) -> Vector2:
	var a := PATH[i]
	var dir := (PATH[i + 1] - a).normalized()
	var rel := pos - a
	var t := rel.dot(dir)
	return Vector2(t, absf(rel.dot(Vector2(dir.y, -dir.x))))


## m/s that scores par and elite on CombineScoring.ruck (the FpsRuckDrill curve).
static func par_pace() -> float:
	return FpsRuckDrill.PAR_DISTANCE / CombineScoring.RUCK_REF_SECS


static func elite_pace() -> float:
	return FpsRuckDrill.ELITE_DISTANCE / CombineScoring.RUCK_REF_SECS


static func clock(t: float, tenths := true) -> String:
	var m := int(t) / 60
	var s := t - float(m * 60)
	return "%d:%04.1f" % [m, s] if tenths else "%d:%02d" % [m, int(s)]


## The lap time of the field's prospect `q` of the way down (0 = fastest, 0.5 = the median), from `times` sorted fastest
## first; 0 for an empty field.
static func field_mark(times: Array, q: float) -> float:
	if times.is_empty():
		return 0.0
	return float(times[clampi(roundi(q * float(times.size() - 1)), 0, times.size() - 1)])


## His 1-based place if he posts `secs` against the field's `times` (ties go his way).
static func field_place(times: Array, secs: float) -> int:
	var place := 1
	for t in times:
		if float(t) < secs:
			place += 1
	return place


## The verdict for a lap time against the field: ELITE in its top quarter, PAR in its top half, else BELOW PAR.
static func field_band(times: Array, secs: float) -> StringName:
	if times.is_empty() or secs <= 0.0:
		return &""
	if secs <= field_mark(times, 0.25):
		return &"elite"
	if secs <= field_mark(times, 0.5):
		return &"par"
	return &"below"


# ---- the lap ----------------------------------------------------------------------------------------------------------

## On the toe line: the 3-2-1 starts.
func start() -> Array[Dictionary]:
	phase = Phase.COUNT
	_count_t = 0.0
	_count_n = COUNT_FROM
	return [{"type": "count", "n": _count_n}]


func is_live() -> bool:
	return phase == Phase.LIVE


func is_done() -> bool:
	return phase == Phase.DONE


func counting() -> int:
	return _count_n if phase == Phase.COUNT else 0


## Lap metres run so far.
func distance() -> float:
	if finished:
		return lap_length()
	return leg_start(leg) + clampf(along, 0.0, leg_length(mini(leg, PATH.size() - 2)))


## Average m/s since GO.
func avg_pace() -> float:
	return distance() / secs if secs > 0.5 else 0.0


## His lap time at his average pace so far (the finish time once done); 0 until PROJECT_AFTER s and m are in.
func projected_secs() -> float:
	if finished:
		return secs
	if phase != Phase.LIVE or secs < PROJECT_AFTER.x or distance() < PROJECT_AFTER.y:
		return 0.0
	return minf(lap_length() / avg_pace(), MAX_SECS)


## Next corner he is running to (0..3), or 4 for the finish.
func next_corner() -> int:
	return mini(leg, 4)


func advance(delta: float, pos: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match phase:
		Phase.COUNT:
			_count_t += delta
			while _count_t >= COUNT_SECS and phase == Phase.COUNT:
				_count_t -= COUNT_SECS
				_count_n -= 1
				if _count_n > 0:
					out.append({"type": "count", "n": _count_n})
				else:
					phase = Phase.LIVE
					secs = 0.0
					out.append({"type": "go"})
		Phase.LIVE:
			secs += delta
			_track(pos, out)
			if phase == Phase.LIVE and secs >= MAX_SECS:
				_end(false, out)
	return out


## Ends the lap where he is (an abort or a timeout): the share covered.
func stop() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if phase == Phase.LIVE:
		_end(false, out)
	return out


func _track(pos: Vector2, out: Array[Dictionary]) -> void:
	while leg < PATH.size() - 1:
		var p := project(leg, pos)
		var l := leg_length(leg)
		if p.y > LANE_HALF + (CORNER_REACH if p.x > l - CORNER_REACH else 0.0):
			return   # off the lane (the station lanes before the start line): no progress
		along = maxf(along, minf(p.x, l))
		var last := leg == PATH.size() - 2
		if (last and p.x < l) or (not last and p.x < l - CORNER_REACH):
			return
		if last:
			_end(true, out)
			return
		splits.append(secs)
		out.append({"type": "split", "corner": leg, "secs": secs, "dist": leg_start(leg + 1)})
		leg += 1
		along = 0.0


func _end(done: bool, out: Array[Dictionary]) -> void:
	finished = done
	if done:
		splits.append(secs)
	phase = Phase.DONE
	out.append({"type": "done", "finished": done, "secs": secs, "dist": distance()})


## The scored raw for CombineDay.record_rep / CombineScoring.ruck.
func raws() -> Dictionary:
	return {&"ruck": {"dist": distance(), "secs": secs, "lap": lap_length()}}
