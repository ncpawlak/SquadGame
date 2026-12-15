class_name CombineDashStride
extends RefCounted
## The interactive 40 m dash (mockup g1b): he alternates two inputs (A / D, pad LT / RT), one per stride. Cadence
## (strides per second, steadied by an even rhythm) sets his target speed, clamped at his SPEED-rating top speed `cap`,
## so mashing past it adds nothing. The same foot twice stumbles. The first stride after GO is the launch: inside
## GREAT_WINDOW / GOOD_WINDOW it takes GREAT_BONUS / GOOD_BONUS off his time; a stride before GO is a false start.
##   var d := CombineDashStride.new(8.5)
##   d.start_go()                 # the GO call
##   d.press(0 / 1) -> {type}     # launch {grade, bonus} / stride / stumble / false_start / {} (ignored)
##   d.step(dt)                   # every frame; d.speed is his pace (m/s)

enum Mark { ON_BEAT, UNEVEN, STUMBLE }

## Strides per second that reach his top speed.
const FULL_CADENCE := 6.5
## Gaps averaged for the cadence and rhythm.
const WINDOW := 4
## Before a second stride, the launch's assumed gap (s).
const FIRST_GAP := 0.35
const ACCEL := 4.5
const DECEL := 5.0
## A ragged rhythm (gap spread / mean at RAGGED or worse) runs at this share of the cadence's speed.
const RHYTHM_FLOOR := 0.75
const RAGGED := 0.5
## A gap this far off the recent mean (as a share) logs as uneven.
const UNEVEN_AT := 0.25
const STUMBLE_LOSS := 0.35
const STUMBLE_LOCK := 0.3
const GREAT_WINDOW := 0.25
const GREAT_BONUS := 0.08
const GOOD_WINDOW := 0.5
const GOOD_BONUS := 0.03
## The drive off the line: his pace on the launch stride (m/s).
const LAUNCH_KICK := 3.0
const HISTORY := 8

var cap := 8.0
var speed := 0.0
## The foot the next stride must be (0 left, 1 right; -1 either).
var next_foot := -1
var strides := 0
## The last HISTORY strides as Mark values, oldest first.
var rhythm: Array[int] = []
## "", "great", "good" or "late" once he has launched.
var launch := ""
var bonus := 0.0
## Seconds since GO (-1 before it).
var go_t := -1.0
var stumble_t := 0.0
## 1 on a stumble, fading out (the HUD's red flash).
var flash := 0.0
## Per foot: 1 on its press, fading out (the HUD's pad pulse).
var pulse: Array[float] = [0.0, 0.0]
var _since := 0.0
var _gaps: Array[float] = []


func _init(top_speed := 8.0) -> void:
	cap = maxf(top_speed, 0.1)


func start_go() -> void:
	if go_t < 0.0:
		go_t = 0.0


func is_go() -> bool:
	return go_t >= 0.0


## One stride press on `foot` (0 / 1).
func press(foot: int) -> Dictionary:
	if go_t < 0.0:
		return {"type": "false_start"}
	if stumble_t > 0.0:
		return {}
	pulse[clampi(foot, 0, 1)] = 1.0
	if strides == 0:
		strides = 1
		next_foot = 1 - foot
		_since = 0.0
		speed = maxf(speed, LAUNCH_KICK)
		if go_t <= GREAT_WINDOW:
			launch = "great"
			bonus = GREAT_BONUS
		elif go_t <= GOOD_WINDOW:
			launch = "good"
			bonus = GOOD_BONUS
		else:
			launch = "late"
		_log(Mark.ON_BEAT)
		return {"type": "launch", "grade": launch, "bonus": bonus}
	if next_foot >= 0 and foot != next_foot:
		speed *= 1.0 - STUMBLE_LOSS
		stumble_t = STUMBLE_LOCK
		flash = 1.0
		next_foot = -1
		_gaps.clear()
		_since = 0.0
		_log(Mark.STUMBLE)
		return {"type": "stumble"}
	var gap := _since
	var mean := _mean()
	_gaps.append(gap)
	if _gaps.size() > WINDOW:
		_gaps.pop_front()
	_log(Mark.UNEVEN if mean > 0.0 and absf(gap - mean) / mean > UNEVEN_AT else Mark.ON_BEAT)
	_since = 0.0
	next_foot = 1 - foot
	strides += 1
	return {"type": "stride"}


func step(dt: float) -> void:
	if go_t < 0.0:
		return
	go_t += dt
	_since += dt
	stumble_t = maxf(0.0, stumble_t - dt)
	flash = maxf(0.0, flash - dt * 2.5)
	for i in 2:
		pulse[i] = maxf(0.0, pulse[i] - dt * 6.0)
	var want := target()
	if stumble_t <= 0.0:
		speed = move_toward(speed, want, (ACCEL if want > speed else DECEL) * dt)


## Strides per second now (falls away while he stops pressing).
func cadence() -> float:
	if strides == 0:
		return 0.0
	var gap := _mean() if not _gaps.is_empty() else FIRST_GAP
	return 1.0 / maxf(maxf(gap, _since), 0.05)


## 1 for an even rhythm down to RHYTHM_FLOOR for a ragged one.
func rhythm_factor() -> float:
	if _gaps.size() < 2:
		return 1.0
	var mean := _mean()
	var v := 0.0
	for g in _gaps:
		v += (g - mean) * (g - mean)
	var cv := sqrt(v / _gaps.size()) / maxf(mean, 0.001)
	return lerpf(1.0, RHYTHM_FLOOR, clampf(cv / RAGGED, 0.0, 1.0))


## The pace his cadence and rhythm ask for, before the cap (the HUD's cadence bar; can run past the cap).
func asked() -> float:
	return cap * cadence() / FULL_CADENCE * rhythm_factor()


func target() -> float:
	return speed if stumble_t > 0.0 else minf(asked(), cap)


## The dash HUD's stride panel (see CombineGauntletHud): his pace against the cap, the cadence's ask, the next foot,
## the rhythm strip.
func hud_state() -> Dictionary:
	return {"go": is_go(), "cap": cap, "speed": speed, "asked": asked(), "next": next_foot, "rhythm": rhythm.duplicate(),
		"flash": flash, "pulse": pulse.duplicate()}


func _mean() -> float:
	if _gaps.is_empty():
		return 0.0
	var s := 0.0
	for g in _gaps:
		s += g
	return s / _gaps.size()


func _log(m: Mark) -> void:
	rhythm.append(m)
	if rhythm.size() > HISTORY:
		rhythm.pop_front()
