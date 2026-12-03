class_name ReplayRecorder
extends RefCounted
## Bounded rolling buffer of per-tick snapshots for the match viewer's round replay. The viewer feeds it once per engine
## tick with the snapshots it just pushed to the soldiers and the visual events of that tick; the buffer keeps the last
## BUFFER_TICKS ticks (3 minutes of match time), so memory is bounded however long a game runs.
##
## A tick record: {n: int (running tick number), snaps: [snapshot per soldier], events: [relevant visual events]}.
## A snapshot is exactly what SoldierActor.push_snapshot takes, plus "id" and "team". Replaying them through the same
## actors reproduces the positions, postures and shots exactly. Never reads or touches the engine.

const BUFFER_TICKS := 360

var ticks: Array = []
var n := 0                 # number the next recorded tick gets
var game_from := 0         # first tick of the current game
var round_from := 0        # first tick of the current sudden-death round
var game_no := 1
var round_no := 0
var _streaks := {}
var _holder := -1
var _holder_since := 0


func clear() -> void:
	ticks.clear()
	n = 0
	game_from = 0
	round_from = 0
	_streaks.clear()
	_holder = -1


## `snaps`: one snapshot dictionary per soldier for this tick. `events`: the tick's visual events.
func record(snaps: Array, events: Array) -> void:
	var evs: Array = []
	for e: Dictionary in events:
		match e["t"]:
			"game_start":
				game_from = n
				round_from = n
				game_no = int(e["game"])
				round_no = 0
				_streaks.clear()
				_holder = -1
			"round_start":
				round_from = n
				round_no = int(e["round"])
				_streaks.clear()
			"kill":
				var k := e.duplicate()
				var kid: int = e["killer"]
				_streaks[kid] = int(_streaks.get(kid, 0)) + 1
				_streaks[int(e["victim"])] = 0
				k["streak"] = _streaks[kid]
				evs.append(k)
			"shot", "round_end", "game_end":
				evs.append(e)
			"hill":
				var h := e.duplicate()
				h["prior"] = _holder
				h["held"] = n - _holder_since if _holder >= 0 else 0
				_holder = int(e["team"])
				_holder_since = n
				evs.append(h)
	ticks.append({"n": n, "snaps": snaps, "events": evs})
	n += 1
	if ticks.size() > BUFFER_TICKS:
		ticks.pop_front()


## The best play since the start of the current round (`scope` "round") or game ("game"), or {} for a quiet stretch.
func best(scope: String, names: Dictionary, hill: Vector2) -> Dictionary:
	return BestPlay.find(ticks, {
		"from_n": round_from if scope == "round" else game_from, "scope": scope, "game_no": game_no, "round_no": round_no,
		"names": names, "hill": hill})


## The recorded ticks from number `a` to `b` inclusive (clamped to what the buffer still holds).
func slice(a: int, b: int) -> Array:
	var out: Array = []
	for tk: Dictionary in ticks:
		if int(tk["n"]) >= a and int(tk["n"]) <= b:
			out.append(tk)
	return out
