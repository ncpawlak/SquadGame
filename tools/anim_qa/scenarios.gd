extends RefCounted
## Animation QA: the scenario table. Every switch between two base states (hold the first, switch, hold the second), every
## event (hit, headshot, death, round reset) out of every base, each gait in every direction, and PLAY's live fire, for
## an AI soldier and for the player. A scenario is {id, who: "ai" | "player", phases: [{name, dur, base | event, expect}]}.

const AI_BASES := ["idle", "aim", "fire", "walk", "walk_aim", "run", "sprint", "crouch", "crouch_walk", "reload",
	"reload_crouched", "peek", "celebrate"]
const AI_EVENTS := ["hit", "headshot", "death", "death_head"]
const PLAYER_BASES := ["idle", "ads", "fire", "walk", "backpedal", "strafe", "sprint", "kneel", "kneel_walk", "reload",
	"reload_kneel", "walk_fire"]
const PLAYER_EVENTS := ["hit", "headshot", "death", "round_reset"]
## How long each side of a switch is held (s): long enough to settle into the first, and to play the second out.
const HOLD_A := 1.2
const HOLD_B := 1.6
## After a round reset, nothing of the last round may show from this long on (s).
const RESET_GRACE := 0.3
## Directions (stick / travel, x right, y back) for the gait sweeps.
const DIRS := {"forward": Vector2(0, -1), "forward_right": Vector2(0.7, -0.7), "right": Vector2(1, 0),
	"backward_right": Vector2(0.7, 0.7), "backward": Vector2(0, 1), "backward_left": Vector2(-0.7, 0.7),
	"left": Vector2(-1, 0), "forward_left": Vector2(-0.7, -0.7)}


## Every scenario, or those whose id contains `filter` (comma-separated alternatives).
static func all(filter := "") -> Array:
	var out: Array = []
	out.append_array(_switches("ai", AI_BASES))
	out.append_array(_events("ai", AI_BASES, AI_EVENTS))
	out.append_array(_switches("player", PLAYER_BASES))
	out.append_array(_events("player", PLAYER_BASES, PLAYER_EVENTS))
	out.append_array(_live_fire())
	out.append_array(_sweeps())
	if filter == "":
		return out
	var keys := filter.split(",", false)
	return out.filter(func(s: Dictionary) -> bool:
		for k in keys:
			if String(s["id"]).contains(k):
				return true
		return false)


static func _switches(who: String, bases: Array) -> Array:
	var out: Array = []
	for a: String in bases:
		for b: String in bases:
			if a != b:
				out.append({"id": "%s/%s>%s" % [who, a, b], "who": who, "kind": "switch",
					"phases": [{"name": a, "base": a, "dur": HOLD_A}, {"name": b, "base": b, "dur": HOLD_B}]})
	return out


static func _events(who: String, bases: Array, events: Array) -> Array:
	var out: Array = []
	for a: String in bases:
		for e: String in events:
			var after := {"name": e, "event": e, "dur": HOLD_B}
			if e == "round_reset":
				after["base"] = "idle"
				after["dur"] = RESET_GRACE
				out.append({"id": "%s/%s!%s" % [who, a, e], "who": who, "kind": "event", "phases": [
					{"name": a, "base": a, "dur": 0.5}, after,   # 0.5 s: a reload started here is still going at the reset
					{"name": "new_round", "base": "idle", "dur": 1.0, "expect": {"no_reload": true, "standing": true}}]})
				continue
			out.append({"id": "%s/%s!%s" % [who, a, e], "who": who, "kind": "event",
				"phases": [{"name": a, "base": a, "dur": HOLD_A}, after]})
	return out


## PLAY's live rounds from an AI soldier: standing, running away from the enemy, sprinting.
static func _live_fire() -> Array:
	var out: Array = []
	for b in ["live_fire", "live_fire_retreat", "live_fire_sprint"]:
		out.append({"id": "ai/%s" % b, "who": "ai", "kind": "live_fire",
			"phases": [{"name": "aim", "base": "aim", "dur": 0.8}, {"name": b, "base": b, "dur": 2.4}]})
	return out


## Each gait in every direction: the AI engaged (aiming at the enemy ahead while his legs go another way), the player
## walking, kneel-walking and sprinting on the stick.
static func _sweeps() -> Array:
	var out: Array = []
	for d: String in DIRS:
		for g in ["walk", "run"]:
			out.append({"id": "ai/sweep_%s_%s" % [g, d], "who": "ai", "kind": "sweep",
				"phases": [{"name": "%s_%s" % [g, d], "base": "sweep", "dir": DIRS[d], "gait": g, "dur": 3.0}]})
		for g in ["walk", "kneel_walk", "sprint"]:
			out.append({"id": "player/sweep_%s_%s" % [g, d], "who": "player", "kind": "sweep",
				"phases": [{"name": "%s_%s" % [g, d], "base": "sweep", "dir": DIRS[d], "gait": g, "dur": 3.0}]})
	return out
