class_name CoachVoice
extends RefCounted
## Career mode: what the coach says, in his own words. The coach never quotes a number for fatigue or form: he
## says "you looked gassed" or "fresh legs for the next game". Every line is picked deterministically from a seed
## (so a replayed or reloaded match says the same thing) and the caller can pass the previous line (`avoid`) so
## two decisions in a row never repeat.
##
## The match flow calls `sub_message({kind, seed, ...})` for a substitution decision; `PlayerCoach.status` and the
## post-game screen use the other helpers. Pure text: nothing here changes the game.

## Decision kinds for `sub_message`.
const PULLED := &"pulled"        # taken off
const BACK := &"back"            # brought back on
const STAYS := &"stays"          # stays in

## Fatigue bands (0-100 under the hood; the player only ever reads the words).
const TIRED_AT := 45.0
const GASSED_AT := 65.0
const FRESH_BELOW := 20.0

const PULLED_TIRED := [
	"You looked gassed out there, I'm giving you a breather.",
	"You're running on fumes. Sit this one out and get your wind back.",
	"Legs are gone, I can see it. Take a seat for a bit.",
	"You've given me everything. Time to rest up.",
	"I need you fresh later. Take a breather now.",
]
const PULLED_PLAIN := [
	"Going with a different look for this one. Stay ready.",
	"I need a change of pace. Watch from the bench and keep your head in it.",
	"Sitting you for now. Pay attention, I'll need you again.",
	"Not your game right now. Take a minute and reset.",
	"Fresh legs are coming in. Stay loose.",
]
const BACK_LINES := [
	"You're back in. Show me what you've got.",
	"Rested? Good. Get back out there.",
	"Fresh legs: go get it.",
	"Your turn. Play like you did before the break.",
	"You've had your breather. Back in.",
]
const STAYS_LINES := [
	"I'm sticking with what's working.",
	"You're staying in. Keep doing what you're doing.",
	"No change. You're earning this.",
	"Stay on the floor, you're moving well.",
	"Not touching a thing. Keep it up.",
]
const STAYS_TIRED := [
	"You're tired and I know it, but I need you out there. Dig in.",
	"Hang on a little longer. I'll get you a rest soon.",
]

## Why he started, or did not.
const START_HOT := [
	"I'm sticking with what's working.",
	"You've earned more minutes.",
	"Keep playing like that and the spot is yours.",
]
const START_PLAIN := [
	"You're in the lineup. Go earn it again.",
	"You start. Prove I was right.",
	"You've got the nod. Make it count.",
]
const START_COLD := [
	"You start, but I need more from you.",
	"I'm giving you another look. Don't waste it.",
]
const START_FRESH := [
	"Fresh legs for the next game.",
	"You've had time to recover. You start.",
]
const BENCH_CLOSE := [
	"You're close. A little more and I'd move you ahead of %s.",
	"%s is holding you off, but not by much. Keep pushing.",
	"It's tight between you and %s. Show me something in practice.",
]
const BENCH_FAR := [
	"%s has the spot for now. You've got work to do.",
	"You're behind %s. Put in the work and it changes.",
	"Not yet. %s is ahead of you, so earn it in practice.",
]
const BENCH_TIE := [
	"You match %s, but I'm sticking with the starter for now.",
	"It's close with %s. I like his age and what he can become. Make me change my mind.",
]
const GREEN_LINES := [
	"You're on the Green Team. Get better and I'll call you up.",
	"Keep working down here. When you pass %s, you're up.",
]
const INJURED_LINES := [
	"Get healthy first. The spot will be here.",
	"Rest up. No point rushing it and making it worse.",
]
const DNP_LINES := [
	"Stay ready. Your chance will come.",
	"Watch and learn today. You're one good week from a start.",
	"Use the time. Work in practice and I'll notice.",
]
const REACT_GREAT := [
	"That's what I'm talking about.",
	"Outstanding. You're earning more minutes.",
	"You carried us out there.",
]
const REACT_GOOD := [
	"Solid game. Keep stacking those.",
	"Good work. Nothing flashy, just what I need.",
	"You did your job, and did it well.",
]
const REACT_OK := [
	"Not your best, not your worst. Clean it up.",
	"Mixed bag. Watch the tape and come back sharper.",
]
const REACT_POOR := [
	"Rough night. Shake it off, we go again.",
	"That wasn't good enough, and you know it. Reset.",
	"Forget it. Next game is a new one.",
]
const REST_TIRED := [
	"You looked gassed out there, I'm giving you a breather.",
	"You're worn down. I'll be watching your legs next week.",
]
const REST_OK := ["You came through it fine.", "You're holding up well."]
const REST_FRESH := ["Fresh legs for the next game.", "You're fine, barely broke a sweat."]


## A line from `pool` chosen by `seed_value`; with `avoid` set, never that exact line while another is available.
static func pick(pool: Array, seed_value: int, avoid := "") -> String:
	if pool.is_empty():
		return ""
	var i := absi(hash(seed_value * 7919 + pool.size())) % pool.size()
	var line := String(pool[i])
	if avoid != "" and line == avoid and pool.size() > 1:
		line = String(pool[(i + 1) % pool.size()])
	return line


## The words for a fatigue level: &"fresh", &"ok", &"tired" or &"gassed". Never shown as a number.
static func fatigue_band(fatigue: float) -> StringName:
	if fatigue >= GASSED_AT:
		return &"gassed"
	if fatigue >= TIRED_AT:
		return &"tired"
	if fatigue < FRESH_BELOW:
		return &"fresh"
	return &"ok"


## What the coach says about a substitution decision. `context`: {kind (PULLED / BACK / STAYS), seed (int), fatigue
## (optional, only picks the wording), avoid (the previous line, optional)}. Several variants per kind.
static func sub_message(context: Dictionary) -> String:
	var kind: StringName = context.get("kind", STAYS)
	var seed_value := int(context.get("seed", 0))
	var avoid := String(context.get("avoid", ""))
	var band := fatigue_band(float(context.get("fatigue", 0.0)))
	var tired := band == &"tired" or band == &"gassed"
	match kind:
		PULLED:
			return pick(PULLED_TIRED if tired else PULLED_PLAIN, seed_value, avoid)
		BACK:
			return pick(BACK_LINES, seed_value, avoid)
		_:
			return pick(STAYS_TIRED if band == &"gassed" else STAYS_LINES, seed_value, avoid)


## How he came through the match, in words (fatigue after the game).
static func rest_line(fatigue: float, seed_value: int) -> String:
	match fatigue_band(fatigue):
		&"gassed", &"tired": return pick(REST_TIRED, seed_value)
		&"fresh": return pick(REST_FRESH, seed_value)
	return pick(REST_OK, seed_value)


## The coach's reaction to a graded game by its score.
static func reaction(score: float, seed_value: int) -> String:
	if score >= 90.0:
		return pick(REACT_GREAT, seed_value)
	if score >= 80.0:
		return pick(REACT_GOOD, seed_value)
	if score >= 70.0:
		return pick(REACT_OK, seed_value)
	return pick(REACT_POOR, seed_value)


## Why he is where he is (PlayerCoach.status fills `st`): the line for the Home banner and the pre-game card.
## `st`: {where, holder (Soldier or null), gap (OVR points behind; <= 0 means level or ahead)}.
static func standing_line(st: Dictionary, seed_value: int, fatigue := 0.0) -> String:
	var holder: Soldier = st.get("holder")
	var who: String = holder.short_name() if holder != null else "the starter"
	var gap := int(st.get("gap", 0))
	match st.get("where", PlayerCoach.WHERE_BENCH):
		PlayerCoach.WHERE_INJURED:
			return pick(INJURED_LINES, seed_value)
		PlayerCoach.WHERE_GREEN:
			var g := pick(GREEN_LINES, seed_value)
			return g % who if "%s" in g else g
		PlayerCoach.WHERE_STARTER:
			if fatigue_band(fatigue) == &"fresh":
				return pick(START_FRESH, seed_value)
			return pick(START_PLAIN, seed_value)
	if gap <= 0:
		return pick(BENCH_TIE, seed_value) % who
	return pick(BENCH_CLOSE if gap <= 3 else BENCH_FAR, seed_value) % who


## The coach's note for the post-game screen. `ctx`: {played, started, score (graded games), where, holder, gap,
## fatigue (after the game), seed}.
static func postgame_note(ctx: Dictionary) -> String:
	var seed_value := int(ctx.get("seed", 0))
	if not bool(ctx.get("played", false)):
		var st := {"where": ctx.get("where", PlayerCoach.WHERE_BENCH), "holder": ctx.get("holder"), "gap": ctx.get("gap", 0)}
		var base := standing_line(st, seed_value)
		if st["where"] == PlayerCoach.WHERE_BENCH or st["where"] == PlayerCoach.WHERE_GREEN:
			return base + " " + pick(DNP_LINES, seed_value + 1)
		return base
	var score := float(ctx.get("score", 0.0))
	var line := reaction(score, seed_value)
	var next := ""
	if bool(ctx.get("started", true)):
		next = pick(START_HOT if score >= 80.0 else (START_COLD if score < 70.0 else START_PLAIN), seed_value + 1)
	else:
		next = pick(START_HOT, seed_value + 1) if score >= 80.0 else ""
	var rest := rest_line(float(ctx.get("fatigue", 0.0)), seed_value + 2)
	var parts: Array = [line, next, rest].filter(func(t: String) -> bool: return t != "")
	return " ".join(parts)
