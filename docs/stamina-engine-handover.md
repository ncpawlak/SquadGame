# Stamina and substitutions: engine hand-over (Phases 0 and 1 done)

Flag: `MatchEngine.stamina_v2` (static, default **false**; with it off the engine, golden and baselines are byte-identical).
Tools: `tools/sim_stamina_probe.gd` (env `STAMINA=1`, `MATCHES=n`, `SET=ST_WALK=0.002,...`), tests: `tests/stamina_tests.gd`.

## Phase 0: fatigue at game end (240 baseline matches, the 160 non-legacy ones; 0 = fresh, 1 = spent)

| Game | Old rule: mean / p90 / >0.75 | v2 (tuned): mean / p90 / >0.75 |
|---|---|---|
| TDM (median 248 s) | 0.42 / 0.87 / 16% | 0.41 / 0.82 / 13% |
| KOTH (median 169 s) | 0.41 / 0.82 / 13% | 0.47 / 0.80 / 16% |
| Sudden Death | 0.23 / 0.41 / 0% | 0.36 / 0.68 / 6% |

By Endurance (TDM, old): 55-69 -> 0.66, 70-84 -> 0.45, 85+ -> 0.32 (v2: 0.63 / 0.44 / 0.31). The old rule was a flat 0.006 x (1 - End/110) per living tick, so fatigue was
about time alive, not effort; v2 keeps the same overall level but makes it depend on movement. Favourite (higher team OVR) wins 74% old, 72% v2 (152 matches, noise +-3.5).
Sudden Death reached in 9% of matches (4% old): rested bench and recovery even games out a little. Subs: 367 swaps in 82 of 160 matches (about 2.3 per match, both teams).

## Constants (`MatchEngine.ST_*`, settable through `set_stamina_tunable(name, value)`)

| Constant | Value | Meaning |
|---|---|---|
| ST_WALK / ST_SPRINT / ST_FIRE_MOVE | 0.0025 / 0.010 / 0.003 | fatigue per tick moved / sprinting (or leap dash) / firing a burst while moving, times (1 - Endurance/110) |
| ST_DEATH | 0.08 | per death, times the same Endurance scale |
| ST_RESPAWN | 0.9 | fatigue multiplier when a wiped team respawns (old 0.8) |
| ST_SPRINT_CAP | 0.75 | no sprinting at or above this fatigue (stamina under 25%) |
| ST_PLAYED_RECOVERY / ST_BENCH_RECOVERY | 0.6 / 0.25 | fatigue multiplier at a game break for those who played / sat out |
| ST_STAT_PENALTY | 0.15 | FATIGUE_STATS scaled by (1 - 0.15 x fatigue at game start); the live effects on pace, accuracy and sway stay as before |
| ST_SUB_BELOW | 0.35 | auto rule: starter under 35% stamina at the end of the game he played is a swap candidate |
| ST_VALUE_FATIGUE | 0.30 | auto rule: how much of a soldier's value full fatigue costs when comparing him to a rested bench soldier |

## API for the UI session

Setup (before `start`): `engine.team_sub_mode = [mode_team0, mode_team1]` with `MatchEngine.SUBS_AUTO` (the rule), `SUBS_HOLD` (never sub) or `SUBS_MANUAL` (the engine waits).
`MatchEngine.simulate(a, b, seed, field, wx, crowd, sub_modes)` takes the same as its last argument (default both AUTO; this is what Season uses today).
The engine never touches `Team.lineup`; it keeps its own floor and bench (healthy roster minus the lineup).

At a game break (after game 1 and after game 2 when the match goes on) the engine recovers everyone and decides lineups. A MANUAL team makes `step()` return true without ticking
while `engine.awaiting_lineup()` (or `awaiting_team(i)`) is true. The viewer then:

1. `engine.sub_info(team_index)` returns `{mode: next game's mode, team, floor: [{slot, role, soldier, stamina 0..1, tired, ovr}] in slot order,
   bench: [{soldier, stamina, ovr, ovr_at: {slot_id: ovr}}], suggested: [{slot, out, in}], recovery: {played, bench}}`.
   `stamina` is what each soldier would start the next game with (after the break's recovery); `tired` = the auto rule would take him off.
2. `engine.substitute(team_index, slot_id, bench_soldier) -> bool` (any number of times; a soldier moved out is on the bench and can come back before confirm).
   `engine.use_auto_subs(team_index)` applies the rule's swaps to the pending lineup (an "Auto" button).
3. `engine.confirm_lineup(team_index)`; once all waited-for teams confirmed the next `step()` starts the game. A manual team that confirms the auto picks plays exactly the match
   an AUTO team plays (tested).

`engine.stamina_of(soldier)` is 0..1 for anyone (floor or bench), `engine.next_game_mode()`, `engine.fatigue_state()` / `engine.initial_fatigue` (carry stamina into a resumed `start_from`).
Combatants are rebuilt for the next game: after the break `engine.squads` holds the new combatants (same slot order), so the viewer must rebuild its soldier actors on the visual events
`{"t": "game_break", next_mode, awaiting}` and `{"t": "subs", team, subs: [...]}` (emitted once the lineups are final, before the next `game_start`). The engine does not need
`record` for any of it. **The 3D viewer and the FPS game (`start_from`) are not adapted yet: keep the flag off until the UI session lands, or both teams on SUBS_HOLD.**

Result (`MatchResult`): `subs` [{game, team, slot, out_id, in_id}], `minutes` {id: seconds}, `starters` [[ids], [ids]], `soldiers` {id: Soldier}, `game_fatigue` [{id: fatigue at the end of game n}]
(flag on only), helpers `minutes_of(id)`, `games_played(id)`, `load_share(id)` (games played / games; for `Conditioning.weekly_load(soldier, true, &"", share)`; `Conditioning.end_week` accepts
`played_ids[id] = share` as well as `true`), `players_used(team_index)` (every player who appeared: `{id, soldier, team, slot, starter, games, minutes, impact, line}`, starters in slot order then
subs in the order they came on; for the home-screen scroll list) and `top_performers(team_index, 5)` (same dictionaries ranked by impact, ties kills / deaths / id; for the leaders beat).
Box lines exist only for players who appeared, `games`/`rounds_played` count only games they were on the floor for, `mvp_id` can be a sub.

## Not done (Phase 2 onwards)

Season plumbing (user team auto/hold setting, weekly load from `load_share`, `Season.finish_week` still counts `team.starters()`), UI, HUD bars, in-match injuries. The sub rule ignores
the user-controlled-soldier special cases (career mode).
