# Career first-person match: parity with the franchise sim

The franchise sim (`MatchEngine`, 0.5 s ticks, rolled hit chances) and the career match (`scripts/fps/match/`, real-time
physics, a hitscan weapon with spread) are two engines that produce the same `MatchResult`. This note records what the
career match shared before this work, what it lacked, and how each missing feature was ported. Constants are never copied:
the career code reads `MatchEngine.*` / `Abilities.*` statics, so tuning the sim tunes career.

## Audit (before)

| Area | Shared already | Missing in career |
|---|---|---|
| Rules | TDM/KOTH/Sudden Death scoring, best of 3, box score keys, `MatchResult`, `sim_rest` via `start_from` | - |
| Role AI | `FpsRoleBrain`: role goals, flanks, cover bounding, peek/duck rhythm, hunting, contact memory, KOTH point decisions | engagement states and commitment, fight hold distances, close quarters, strafe, health/ammo fall-back, reaction and surprise, cover before the fight, score/mood awareness |
| Fire | burst of 3, fixed settle 0.45..0.95 s, aim error by Composure | fire rate by distance / skill, planted-accuracy bonus |
| Spawn | a soldier in his OWN zone cannot be hit (forever); `_role_scan` skips enemies in their zone | protection that fades (10 s), no firing out of any zone, no firing into one after protection, goals clamped outside zones, no cover inside zones, zone exit |
| Abilities | none (the weapon only reads ratings) | all 25: hit-chance, guard, headshot, reload, damage, fatigue, hill, late-game effects with the per-shot caps |
| Stamina | `FpsPlayer` sprint stamina (per-life, human only); weekly `Soldier.fatigue` ignored in match | v2 movement costs, death/respawn/round relief, bench recovery, game-break recovery, stat penalty, auto-sub, minutes, sub XP via result |
| Result | box lines, mvp, games | `minutes`, `subs`, `game_fatigue`, `soldiers` for subs |

## Port

Each feature is a pure rules class (testable without a scene) plus thin wiring in the bot/game:

| Feature | Rules | Wiring |
|---|---|---|
| Spawn rules | `FpsSpawnRules` | `FpsMatchGame.spawn_protected/may_fire`, `FpsBot`, `FpsPlayer` gates, brain goal clamp |
| Abilities | `FpsAbilityFx` (mirrors `_ability_hit_mult`, `_fire`, `_start_reload`) | weapon hooks (`hit_mult_hook`, `headshot_bonus_hook`, `reload_mult`), take_damage guard, hill hold pressure |
| Stamina / subs | `FpsStamina`, `FpsLineups` (the engine's auto-sub rule; career never uses `SUBS_MANUAL`, there is no player sub screen) | `FpsMatchGame` break between games, `sim_rest` carries lineup + fatigue |
| Soldier AI | `FpsFight` (constants per soldier from the same ratings and curve) | `FpsRoleBrain` (goal), `FpsBot` (strafe, retreat, fire rate, reaction) |

## Adaptations (real-time vs ticks)

- A hit chance cannot be rolled in 3D, so a hit-chance multiplier `m` shrinks the weapon's spread cone by `1/m`; a guard
  (hit chance cut against a target) is applied the same way to the shooter's cone, read from the target.
- Fire rate: the sim's per-tick burst chance becomes the pause between bursts (`settle / relative_rate`).
- Brain time stays in sim ticks (0.5 s), so every tick constant keeps its value.
- Stochastic sim draws are replaced by the bot's own seeded `rng`.

## Not ported (see the PR)

Focus-fire calls, suppression bookkeeping, leapfrog waiting, trade turns, sprint multiplier, KOTH commitment steps,
mid-match injuries. They need per-squad shared state across bots; the individual behaviours are in.

## Career rules for substitutions (revised)

The person cannot make substitutions: the CPU coach and the engine's auto-sub rule (`MatchEngine.SUBS_AUTO`, both teams) decide who
plays, and the franchise hold-subs setting is ignored in career. His own stamina is driven by the sim's v2 costs (`FpsStamina`), so a
tired player really is taken off at a game break.

When he is off the floor (taken off, or starting on the bench) the match is handed to `FpsBench`: `MatchEngine.start_from` from the same
lineups and stamina (a match started on the bench is `MatchEngine.simulate` for the same seed; a test compares them). `FpsBenchMenu`
offers Watch the match (the franchise `MatchViewer3D`, broadcast style, with `stop_for`), Sim until your next appearance, and Sim to
end. When the coach brings him back at a game break the next game resumes in first person (`FpsMatchGame.setup` with a prefix result,
the engine's lineups and his current stamina) and the results are merged into one `MatchResult` (minutes, subs, load share as the sim
credits them). `FpsCoachCard` holds the coach's line behind `FpsCoachCard.message(context)`, a placeholder until `CoachVoice.sub_message`
lands.

First-person ratings now read `Soldier.effective_stats()` (base, gear and warm-up folded into the stats, plus morale and chemistry), like the sim.
