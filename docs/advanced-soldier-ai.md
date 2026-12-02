# Advanced soldier AI

Engine: `scripts/sim/match_engine.gd` (0.5 s ticks, seeded, deterministic). This file records what Phase 1 does, how to
switch it off and tune it, and the design for Phases 2 and 3 (documented, not built).

## Phase 1 (built): fight more

All constants live in one block ("Fight behaviour") in `match_engine.gd`. They are `static var` (not `const`) only so
`tools/sim_ai_probe.gd` can try values from the command line (`SET=NAME=value,...`, hold distances as `FIGHT_HOLD_M=28:34:38`).

### Switches (compare any behaviour on its own)

| Switch | Effect |
|---|---|
| `MatchEngine.legacy_fight = true` | all four behaviours off: the engine reproduces the previous fight exactly (checked against the 240-match baseline) |
| `fight_states`, `fight_rate`, `fight_strafe`, `fight_cq` | one behaviour each (default true) |
| `legacy_combat = true` | implies all of them off |

The flags are read once in `start()` into `_f_*` instance bools, so one match never mixes modes.

### 1. Engagement states

Per soldier (`Combatant.eng`, for the viewer and the telemetry): `ENG_ADVANCE` (no contact), `ENG_ENGAGE` (planted in
the open, firing), `ENG_HOLD` (in cover), `ENG_REPOSITION` (bounding between cover spots or closing), `ENG_RETREAT`
(breaking away). Every sighting commits him for `commit_ticks` (6 to 24 ticks by Composure); while committed

* he does not drift back to his role goal when contact lapses: he pushes the last known contact (`threat_pos`) until he is
  within 4 m of it or the commitment runs out;
* he stops closing the distance at `FIGHT_HOLD_M` by role (Frontman 20 m, Flex 26 m, Center 32 m; flankers still run
  their flank), instead of the shorter role standoff, and no longer hops on to more cover once he is inside it;
* in cover he bounds on toward his goal `COMMIT_BOUND_MULT` (0.3) as often;
* a planted soldier (engaged or holding, not moving) hits more often: `PLANT_ACC_BONUS` (0.3) x (0.6 to 1.4 by Sway).

### 2. Fire rate by distance (`shot_chance`)

The per-tick chance of a burst is multiplied by `RATE_BASE_MULT` (1.3) x the soldier's skill (0.85 to 1.2), by
`FAR_RATE_MULT` (0.75) beyond 40 m, and rises smoothly closer than `CLOSE_FADE_M` (22 m) to `CLOSE_RANGE_MULT` (2.0) at
melee, the strength of that rise 0.5 to 1.25 by skill. An enemy within `REACT_RANGE` (3 m) sets a floor on the chance
(0.3 to 0.9 by skill): the quick reaction. Standing still to aim (cover, or planted in the open) doubles the chance as
cover already did; a mover fires at the base rate. Skill = 0.4 Reload + 0.3 Grouping + 0.3 Composure (curve below).

### 3. Strafe and fire

A committed soldier planted in the open (enemy within 35 m) side-steps across the line to the threat in bursts of 3
ticks, alternating sides, kept within 2.5 m of where he stood and out of teammates' firing lanes. The share of time he
does it is 10 to 70 % by Sway (60 %) and Agility (40 %); the step runs at 0.55 x his speed (more with Agility). He fires
at the mover's rate with the existing Sway penalty for firing on the move; a strafing target is harder to hit
(`STRAFE_DODGE` 0.14 x his Agility). No random numbers: the on/off phase comes from `strafe_duty`.

### 4. Close quarters

An enemy within `CQ_RANGE` (3 m) is the preferred target (weight x1 to x6 by Composure), the soldier never ducks away
from him and never walks on past him (his goal is where he stands). A soldier hurt below his break HP
(55 HP at the bottom of Composure 50 %, Strength 30 %, Agility 20 % down to 12 HP at the top) breaks away for 4 ticks:
backs off along the line away from the enemy, bending round obstacles, at up to 0.9 x speed (Agility). Then a cooldown.

### Rating curve

Every rating goes through `smoothstep(0.2, 0.95, rating / 100)` (a 45 soldier is about 0.1, a 95 one 1) and the derived
constants are computed once per match in `Combatant.setup_fight()`: no per-tick cost.

### Determinism and RNG

No new random draws. The draw order does change in two places, on purpose, when the behaviours are on: a settled
soldier skips the cover pre-plan draw, and the shot chance feeding the existing per-act draw is different. A watched
match equals the simmed one (tests/sim_fight_tests.gd).

### Things measured (see the session report for numbers)

Walking is mostly structural: the first 20 s after a spawn, King of the Hill runs to the point and cover runs make up
most of it; the controllable part (open advance with contact, hops from cover to cover while settled) is what
Phase 1 reduces. Match length is bounded by the spawn traversal after each wipe and by the 120 s hold; faster fights
shorten Team Deathmatch but lengthen King of the Hill a little (more wipes, more respawn walks).

## Phases 1b, 2 and 3 (built)

Flags (all default on, all switched off by `legacy_fight`): `fight_sprint`, `fight_koth` (1b); `fight_focus`, `fight_suppress`,
`fight_leap`, `fight_trade` (2); `fight_mood`, `fight_health`, `fight_react` (3). Constants are in the same block as Phase 1.
No behaviour draws random numbers except where noted.

* **Sprint** (Endurance, Speed): no enemy in sight within 45 m and not shot at for 6 ticks, 1.45 to 1.8 x pace; no cover hopping
  beyond 50 m.
* **King of the Hill commitment** (Objective IQ, Breach): a non-Center within 8 to 22 m of an unheld (or outnumbered) point steps in.
* **Focus fire** (Teamwork, Awareness): one called target per squad (Center's, else the first shooter's, held 8 ticks); weight
  x(1 + 1.6 x Teamwork x spotting); wounded enemies x(1 + 1.2 x Teamwork x missing HP).
* **Suppression** (Grouping + Strength deal it, Composure resists): every burst keeps the target down 3 x power x resist ticks (x1.5 in
  cover, x1.25 from a Frontman); suppressed: shot chance x0.7, stays in cover, no strafing, looks for cover 1.8 x as often.
* **Leapfrog** (Teamwork, Speed, Agility): waits up to 6 x Teamwork ticks while a teammate within 12 m bounds (skips one random
  draw while waiting); bounders dash up to +35 %.
* **Trade** (Teamwork, Awareness): teammates within 40 m turn on the killer after 0 to 3 ticks (Awareness) for 4 to 10 ticks
  (Teamwork), heading for where he was when they cannot see him.
* **Score and mode awareness** (Objective IQ; Breach for the push): each team has a mood (-1..1, lead on kills, hold time or rounds,
  stronger late; existing `_late()` is only used by the Closer ability). Felt as far as Objective IQ: hold distance +-30 %; in King of
  the Hill a trailing soldier contests from up to 8 m plus Breach reach further, a leading one from up to 40 % nearer. Anchor keeps
  its existing hold effects on the point.
* **Health and ammo** (Composure, Awareness, Reload): below retreat HP (35 at Composure 0 down to 10) or at or below his ammo call
  (up to 6 rounds with top Awareness, halved by top Reload) a soldier in a fight falls back to cover within 10 m and holds there 12
  ticks (no bounding on); tactical reload then happens in cover.
* **Reaction and surprise** (Awareness): a first sighting outside his facing cone (cos 0.34) after 6 quiet ticks costs up to 3 ticks of
  fire at half rate; a hit from a shooter he cannot see does the same for up to 3 ticks and turns him toward it. Needs `Combatant.facing`.

Viewer cues: a small flinch when suppression or surprise starts, a faint pulsing mark on the floor under a soldier the enemy
squad has called (no text).

Not chosen by the user: role traits, personality tendencies.

## Phase 4: cover before the fight, spawn zones off limits

Flags `fight_cover` and `fight_zones` (both off under `legacy_fight`); constants in the "14" block of the Fight behaviour
constants.

- **Cover first.** A soldier who has stopped to fight at range (inside his hold distance) in the open looks for cover within
  7..16 m (reach by his cover sense: 0.5 Awareness, 0.3 Objective IQ, 0.2 Composure, all through the smooth curve), with a
  per-look chance of 0.35..1 by the same sense, every 3 ticks. With none available he stands and fights and does not look
  again for 10 ticks. Not while closing in (beyond his hold distance), flanking, falling back, on the point, or with an enemy
  within close-quarters range. He only fires from the open when he has no choice.
- **Spawn zones.** A soldier inside either team's zone (|x| >= START_X) cannot be targeted and cannot fire (before: only
  his own zone protected him, so a team could sit in its own zone and shoot out). Goals are clamped to 1.5 m outside the zones
  for anyone outside them, so nobody is led in to chase. The usual role goals are all outside the zones, so everyone leaves.
  Stalemate watch: a team that stays in its zone cannot score, so the engine's own clocks (TDM/KOTH score, the 1800 s guard)
  decide it; the 400-match comparison reports the longest game.
