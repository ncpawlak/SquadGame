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

## Phases 2 and 3 (design only)

Same pattern: one flag per behaviour, constants in the fight block, derived values in `setup_fight()` from `Stats.*`
through the smooth curve, no per-tick loops over all soldiers where a cached value will do.

### Phase 2

* **Focus fire** (Teamwork). `_pick_target` already adds `1 + focus * 0.5` per teammate aiming at the same enemy. Add a
  squad "called target": the enemy with most damage taken in the last 6 ticks (updated when a bullet lands, no loop);
  weight `x (1 + call_gain * curve(Teamwork))` for everyone, plus finishing weight for enemies below 40 HP that grows
  with Awareness. Low Teamwork soldiers ignore the call.
* **Cover leapfrogging** (Teamwork). Of two teammates moving toward the same goal one holds (peek/duck, firing) while
  the other bounds; the holder is the one with fewer bounds so far. Gate `_choose_cover` by "not both bounding within
  8 m of each other" with a pass probability by Teamwork (one RNG draw replaces the existing urgency draw, documented).
* **Suppression** (dealt via Grouping and Strength, resisted via Composure). A burst that misses within 1.5 m of a
  target sets `suppressed_until` on him for `SUPPRESS_TICKS x (grouping_curve*0.6 + strength_curve*0.4)`
  scaled by `(1 - 0.7 x curve(Composure))`. Effects while suppressed: his shot chance x0.6, no strafing, cover seeking
  x2. Suppression is the use of the many long-range bursts that currently do nothing.
* **Trade and retaliate** (Teamwork, Awareness). When a teammate dies (`_kill`), living teammates with the killer in sight
  get `retaliate_until` (+4 ticks, scaled by Teamwork) and a target weight x3 on the killer; those without sight turn
  toward the dead man's `threat_pos` (reaction delayed by Awareness: 4 ticks at 30, 0 at 90).

### Phase 3

* **Score and mode awareness** (Objective IQ; Anchor and Breach for the point). Leading late (`_late()`): hold
  distance +25 %, cover seeking up, no flank pushes; trailing: hold distance -25 %, commitment +50 %. In King of the
  Hill the Objective IQ curve decides who contests a held point and when a Center is relieved (the existing
  `_point_decisions` thresholds become a function of it).
* **Health and ammo decisions** (Composure, Awareness, Reload). Retreat state generalised: below `retreat_hp`
  (Composure) or with an empty magazine and enemies near (Awareness decides whether he sees it coming), fall back to
  cover to reload instead of finishing the burst; Reload sets how long a reload takes, so it also sets how long the
  fall-back is worth it. Healthy soldiers with ammo never retreat.
* **Reaction and surprise** (Awareness). The first sighting in a fight is delayed by `reaction_ticks` (0 to 3 by
  Awareness) when the enemy appears from outside the soldier's facing cone (flank, behind); a surprised soldier gets a
  one-off hit-chance malus for `surprise_ticks`. Needs a `facing` field (the viewer already tracks one).

Not chosen by the user: role traits, personality tendencies.
