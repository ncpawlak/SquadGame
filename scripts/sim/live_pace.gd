class_name LivePace
extends RefCounted
## Live fire's movement for MatchEngine (the dice sim's stays in the engine, untouched): everyone walks one pace, his
## Speed is his sprint (sprint_mult) and his Agility how soon he is back to full pace after a start or a turn (agile).
## Draws no random numbers, so it never shifts the engine's dice.

const WALK_RATE := 0.9   ## metres per tick at a walk (the dice sim's Speed-50 pace)
const SPRINT_MIN := 1.3  ## sprint over walk at Speed 0 and 99
const SPRINT_MAX := 2.2
const CUT := 0.7         ## the pace a reversal costs (a start from a stand costs it all; a right angle half)
const REGAIN_MIN := 0.15 ## share of full pace won back per tick at Agility 0 and 99
const REGAIN_MAX := 0.6

## Whether pilot `p` (MatchEngine.pilot) plays live fire.
static func on(p: MatchPilot) -> bool:
	return p != null and p.is_live()


## Per soldier: [share of full pace, last step's heading, its tick].
var _state := {}


static func sprint_mult(c: MatchEngine.Combatant) -> float:
	return lerpf(SPRINT_MIN, SPRINT_MAX, c.curve(c.stat(Stats.SPEED)))


## The share of full pace soldier `c` moves at on tick `tick`, heading `dir`.
func agile(c: MatchEngine.Combatant, dir: Vector2, tick: int) -> float:
	var st: Array = _state.get(c, [1.0, Vector2.ZERO, -10])
	var cut := 1.0 if tick - int(st[2]) > 1 or st[1] == Vector2.ZERO else (1.0 - dir.dot(st[1])) * 0.5
	var frac := minf(float(st[0]), 1.0 - CUT * cut)
	var regain := lerpf(REGAIN_MIN, REGAIN_MAX, c.curve(c.stat(Stats.AGILITY)))
	_state[c] = [minf(1.0, frac + regain), dir, tick]
	return frac
