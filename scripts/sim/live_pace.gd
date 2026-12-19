class_name LivePace
extends RefCounted
## Live fire's movement and reload for MatchEngine (the dice sim's stay in the engine, untouched): his Speed sets his walk
## (walk_rate) and, more, his sprint (sprint_mult); his Agility how soon he is back to full pace after a start or a turn
## (agile); his Reload how long a magazine change takes (RELOAD_BASE_S, RELOAD_STAT_S).
## Draws no random numbers, so it never shifts the engine's dice.

const WALK_MIN := 0.8    ## metres per tick (0.5 s) at a walk at Speed 0 and 99: 1.6 to 2.8 m/s
const WALK_MAX := 1.4
const SPRINT_MIN := 2.1  ## metres per tick at a sprint at Speed 0 and 99: 4.2 to 8.0 m/s
const SPRINT_MAX := 4.0
const RELOAD_BASE_S := 6.0   ## seconds to reload at Reload 0, and what each Reload point takes off (1.8 s at 99)
const RELOAD_STAT_S := 0.0424
const CUT := 0.7         ## the pace a reversal costs (a start from a stand costs it all; a right angle half)
const REGAIN_MIN := 0.15 ## share of full pace won back per tick at Agility 0 and 99
const REGAIN_MAX := 0.6

## Whether pilot `p` (MatchEngine.pilot) plays live fire.
static func on(p: MatchPilot) -> bool:
	return p != null and p.is_live()


## Per soldier: [share of full pace, last step's heading, its tick].
var _state := {}


static func walk_rate(c: MatchEngine.Combatant) -> float:
	return lerpf(WALK_MIN, WALK_MAX, c.curve(c.stat(Stats.SPEED)))


## Sprint over walk.
static func sprint_mult(c: MatchEngine.Combatant) -> float:
	return lerpf(SPRINT_MIN, SPRINT_MAX, c.curve(c.stat(Stats.SPEED))) / walk_rate(c)


## The share of full pace soldier `c` moves at on tick `tick`, heading `dir`.
func agile(c: MatchEngine.Combatant, dir: Vector2, tick: int) -> float:
	var st: Array = _state.get(c, [1.0, Vector2.ZERO, -10])
	var cut := 1.0 if tick - int(st[2]) > 1 or st[1] == Vector2.ZERO else (1.0 - dir.dot(st[1])) * 0.5
	var frac := minf(float(st[0]), 1.0 - CUT * cut)
	var regain := lerpf(REGAIN_MIN, REGAIN_MAX, c.curve(c.stat(Stats.AGILITY)))
	_state[c] = [minf(1.0, frac + regain), dir, tick]
	return frac
