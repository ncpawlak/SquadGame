class_name QualityGovernor
extends RefCounted
## Watches frame times and says when the 3D viewer should drop from High to Low to hold about 60 fps (the Auto quality
## setting). It looks at windows of real time, skips the first seconds after a start (loading hitches), ignores huge
## frames (window drags, pauses, alt-tab) and only reports a drop after several slow windows in a row, so a single
## stutter never changes the look. It never asks to go back up: the owner starts the next match on High again.

const WARMUP := 3.0         # seconds ignored after start / reset
const WINDOW := 2.0         # seconds averaged per verdict
const MIN_FPS := 52.0       # a window slower than this is "slow"
const SLOW_WINDOWS := 2     # slow windows in a row that trigger the drop
const IGNORE_DT := 0.25     # frames longer than this are not counted (hitch, pause, window drag)

var _age := 0.0
var _acc := 0.0
var _frames := 0
var _slow := 0
var last_fps := 0.0         # the last window's average, for the settings and debugging


## Feed one frame. `active` is false while the viewer is paused or showing something that is not the live scene.
## Returns true when the viewer should drop to Low now.
func feed(dt: float, active := true) -> bool:
	if not active or dt > IGNORE_DT:
		return false
	_age += dt
	if _age < WARMUP:
		return false
	_acc += dt
	_frames += 1
	if _acc < WINDOW:
		return false
	last_fps = float(_frames) / _acc
	_acc = 0.0
	_frames = 0
	if last_fps < MIN_FPS:
		_slow += 1
	else:
		_slow = 0
	return _slow >= SLOW_WINDOWS


func reset() -> void:
	_age = 0.0
	_acc = 0.0
	_frames = 0
	_slow = 0
