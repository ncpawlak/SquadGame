# Stamina and substitutions: plan (not started)

Decisions from the user (2026-12-01):
- Subs open between TDM and KOTH, and between KOTH and Sudden Death (only if a Sudden Death is needed).
- Stamina carries between matches through the existing weekly fatigue system (`Soldier.fatigue`, `Conditioning`).
- A soldier injured mid-match is forced out; an injury popup with a substitution picker is shown. Mid-match injuries are a separate later step (bookmarked).
- AI teams sub automatically.
- Sub screen: the starting 5, click one, click a bench player to swap in, any number of swaps, then a Confirm button locks them in. Bench players regain much more stamina than players on the floor, so a rested starter can return for Sudden Death.
- Simmed weeks: the user's team subs automatically by default; a setting switches it to "hold my lineup".

## What the code already gives us

| Piece | Where | Fit |
|---|---|---|
| `Team.ROSTER_SIZE = 10`, `lineup`, `bench()` (5 bench) | `scripts/core/team.gd` | Enough bench to rotate. |
| Fatigue per combatant: rises per tick scaled by Endurance, 0.8x on respawn, 0.6x per round, 0.6x between games (`GAME_RECOVERY`), `condition` from `Conditioning.penalty` | `match_engine.gd` ~63, 847, 872, 932, 1126, 2243 | This is the stamina system in embryo. Stamina = 1 - fatigue. |
| Fatigue lowers pace, accuracy, Sway, Reload, etc. through `FATIGUE_STATS` | `match_engine.gd` ~372, 524, 1667, 2459 | Already "lower stamina reduces ratings". |
| `Conditioning.injury_chance`, `fatigue_injury_mult` | `scripts/sim/conditioning.gd` | Injury risk already rises with fatigue, but is rolled once per week after the match. |
| Resumable engine: `first_game_index`, `games_won_a/b` | `match_engine.gd` ~791 | The match can be stopped after a game and continued with a changed lineup. This is the main hook for subs. |
| `Team.replace_injured_starters` | `team.gd` ~219 | Auto-fill logic to reuse for AI subs and forced swaps. |
| `Team.auto_lineup(consider_fatigue)` | `team.gd` 118 | Reuse as the AI sub rule. |
| Settings screen | `scripts/ui/franchise/settings_screen.gd` | Home for the "my team subs automatically" option. |

## Gaps

1. **Per-tick movement cost.** Today fatigue rises at a flat rate per tick (`0.006 * (1 - Endurance/110)`), regardless of walking or sprinting. Needs walk / sprint / shoot-while-moving costs, a flat cost on death, and a small gain on respawn (today 20%).
2. **Bench recovery during a game.** Nothing recovers bench soldiers during a match. They are not in the engine at all. Needs a "rest" rule: bench fatigue falls a lot at each game boundary (for example x0.25 versus x0.6 for those who played).
3. **Mid-match lineup change.** The engine builds its `Combatant` list once from the two teams. Needs an API to swap a soldier for a bench player between games and keep the box score, usage XP and "games" counters correct (a substitute's per-game lines, MVP eligibility, Morale, Chemistry).
4. **Decision input for the human team.** `simulate` runs the whole match in one call. A watched match runs game by game, so the viewer can pause between games. A simmed match (Sim to End, whole-week sim) needs the same decision made by the auto rule, and both paths must give the same result for the same decisions (the standing "watched equals simmed" guarantee).
5. **Season sim and parallel simming.** `Season.par_start` runs matches on worker threads; a lineup choice must be fixed before a match starts, never asked mid-thread. The auto rule has to be deterministic and run inside the engine.
6. **Sudden Death reachability.** Only some matches reach it (1-1 after two games), so the second sub window is rarer.
7. **Result and stats effects of a sub.** Box lines are keyed by soldier id; a soldier who played only some games needs correct `games` counts; the weekly load (`Conditioning.weekly_load(played_match)`) should reflect minutes played, not only "played".
8. **UI.** No sub screen exists. The 3D viewer needs a pause point after each game (the victory flow between games already exists; confirm that it can host a screen).
9. **Mid-match injuries (bookmarked, later).** Injuries are only rolled after the match. A forced-out soldier mid-game needs an in-engine injury event, the popup, and a deterministic replacement.
10. **Tuning data.** No measurements exist for typical end-of-game fatigue. Phase 0 must measure the distribution of fatigue per game before choosing costs.

## Scope additions (user, 2026-12-01)
- Gap 6 (Sudden Death reachability): out of scope, ignore.
- Subs change the post-game screens. The victory-screen leaders animation (`BroadcastVictory` LEADERS beat, `LEADER_ROWS := 5`) shows the top 5 performers of each team for the match, whoever played (starters or subs), instead of the starting five.
- After the game, the home-screen match tab gets a scrollable list of every player who appeared in the game, with their stats (box lines are already keyed by soldier id and include a `games` count; sub lines must carry correct per-game stats).
- A new sub screen UI is required (gap 8 confirmed).

## Proposed design

### Stamina model (flag `MatchEngine.stamina_v2`, default off until tuned)
- Keep one value, `fatigue` (0 = fresh), and show stamina as `1 - fatigue`.
- Per tick cost: stand 0, walk small, sprint large, firing while moving a small extra. All scaled by `(1 - Endurance/110)`; Marathoner keeps its effect.
- Death: flat fatigue add (for example +0.04). Respawn: relief (keep 0.8x or lower to 0.9x).
- Existing `FATIGUE_STATS` penalties apply as now. Sprint capped when stamina is under about 25%.
- Bench: at each game break, bench fatigue is multiplied by about 0.25; players who played by about 0.6 (current `GAME_RECOVERY`).
- Weekly system unchanged: end-of-match fatigue still feeds `Soldier.fatigue` as today, using minutes played.

### Substitution mechanics
- The engine runs a match as a series of game segments using the existing `first_game_index` resume path. Between segments, a "lineup decision" step runs:
  - AI teams (and the user's team in auto mode): the sub rule, e.g. swap a starter under about 35% stamina for the best bench soldier at that slot, and bring a rested starter back for Sudden Death. Pure function of the state, so deterministic.
  - Watched user team (manual): the viewer shows the sub screen, then calls the engine with the confirmed lineup.
- Substitution keeps seat positions (slot ids) so the Scheme roles are preserved; the sub plays the slot's role with his own ratings.
- `MatchResult` records `subs` (game index, out, in) for the recap, news and tests.

### Forced injuries (later, bookmarked)
- In-engine injury roll with `fatigue_injury_mult`, a popup, and the sub picker. Needs the pause hook from the sub screen to already exist.

### UI
- Sub screen after the victory beat of a game: starters on the left as cards with a stamina bar, bench on the right with stamina bars. Tap starter, tap bench player to swap; any number of swaps; Confirm locks in. Colour only for status, no legends. Reuse the player cards.
- HUD: a thin stamina bar under each name in the 3D viewer; the name dims under about 25%.
- Settings: "Substitutions in simmed weeks: Auto / Hold lineup", default Auto.

## Phases

0. **Measure** (no behaviour change): log per-soldier fatigue at each game end across 240 baseline matches; check how fatigue and injuries correlate with Endurance now. Decide cost constants.
1. **Engine**: stamina costs behind `stamina_v2`; bench recovery; segment API with a lineup-decision step; AI auto-sub rule; box and games counting for subs. Tests: determinism, serial equals parallel, watched equals simmed, Endurance matters, no stalemates, old golden unchanged with the flag off.
2. **Season plumbing**: the user's lineup carried into simmed matches (auto or hold), setting added, weekly load by minutes played.
3. **UI**: sub screen, HUD bars, pause hooks in the 3D viewer; top-5-per-team leaders animation; scrollable all-players post-game stats tab on the home screen; screenshots.
4. **Forced injuries** (bookmarked): in-match injury event, popup, replacement; own session later.

## Risks
- Largest risk is breaking "watched equals simmed". Mitigation: one code path for the decision, parameterised by who decides.
- Balance: stamina costs must make Endurance matter without making late games feel like walking. Phase 0 data first, then tune in the compare tool (`tools/sim_compare_par.py`).
- The advanced AI work and this both change `match_engine.gd`; do not run them in parallel sessions.
