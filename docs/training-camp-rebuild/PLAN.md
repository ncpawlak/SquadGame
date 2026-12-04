# Training camp rebuild and offseason scrimmage: plan

Branch: `feature/training-camp-rebuild` (off `main`). **Planning only. No game code has been changed.**
Screenshots: `docs/training-camp-rebuild/current/` (the real game today) and `docs/training-camp-rebuild/screenshots/` (mock-ups of the new screens, built from the real palette and fonts; the HTML sources are in `mockups/`).

## 1. What changes

| | Today | After |
|---|---|---|
| Camp | 5 drills (one per rating group); you send **one** soldier to each; one drill per soldier per camp | **Every** player in your org (roster and Green Team) gets a **focus group**. You confirm once. |
| Rating bump | A point pool by dev stars, spread at random over the group | A point pool by dev stars, then scaled by age, distance to potential, facilities and Green Team status |
| Dev star | 4% per drill attendee (5 rolls a camp), shown only as a tag | A **Breakout** only when a bottom-half-OVR player leads the scrimmage in kills or hill time (rare). Spotlight card "stood out" on the scrimmage result and the Camp Report |
| Scrimmage | Does not exist | Offseason match: your whole org (roster and Green Team) split into two fives. A full match with no fatigue and no injuries. Normal match XP, plus a Green Team XP bonus |

Out of scope: career/player mode (it has its own Camp Plan, `WeeklyPlan.apply_camp`) and the FPS combine drills in `scripts/fps/drills`.

## 2. How it works today (verified in code)

- `scripts/season/camp.gd`: `DRILLS` (5 groups), `run()` rolls `POINT_POOLS[dev]` plus `Facilities.camp_points`, spreads points over the group (max 4 per stat, caps respected), rolls `DEV_UP_CHANCE` (4% x age band x `Facilities.lab_gain_mult`), logs via `Soldier.log_progress`.
- `Season`: `camp_open()`, `run_drill()`, `_camp_star_news()`. `advance_offseason()` at `OFF_CAMP` runs AI drills (`Camp.ai_run`), then `offseason_xp(CAMP_WEEK_XP, Camp.DRILL_XP)`. The opening preseason camp of a new franchise shares all of this (`preseason_camp`).
- UI: `franchise_pages.gd` lines ~5175-5880 (`training_camp`, `_camp_card`, `_camp_board`, `_camp_report`, `_camp_confirm_card`, `drill_pick`, `drill_result`). Entry points in `hub.gd` (lines ~709, 754, 854, 2128).
- Matches: `ScheduledMatch.play()` -> `MatchEngine.simulate()`; XP via `Progression.award_match_xp`; weekly fatigue and injuries only in `Conditioning.end_week`, which the scrimmage never calls. Stamina in the engine is `Conditioning.stamina_enabled` plus `MatchEngine.stamina_v2` and the per-combatant `c.fatigue`.
- Org = `Team.roster` (10) + `Team.green_team` (6) = 16. `GreenTeam.XP_MULT` = 1.5 already applies to Green Team XP.

## 3. Part A: focus camp

### 3.1 Rules
- Focus groups: Accuracy, Handling, Physicality, Mentality, Objective (the 5 existing). Injury/Toughness stay with the Medical Center.
- Every org player gets exactly one focus. Unassigned players at confirm time get **Auto-Set** (the best group for their role: `Progression.group_value`).
- Capped groups are not selectable for that player (existing `group_caps` rules). If every group is capped the player gets nothing and is shown as "Capped".
- Injured players: shown as REHAB and get half points (decision Q3).
- Confirm is one-way. The screen then shows the Camp Report.

### 3.2 Point formula (starting numbers, to be tuned in phase 2)
```
base   = roll(BASE_POOL[dev])            # 1*: 1-2   2*: 2-4   3*: 3-5   4*: 4-7
points = round(base * age_mult * gap_mult * green_mult) + Facilities.camp_points(team)
age_mult : <=22 1.30   <=26 1.00   <=30 0.70   31+ 0.45
gap_mult : potential_ovr - best_ovr  >=10: 1.15   4-9: 1.00   1-3: 0.70   <=0: 0.40
green_mult: 1.25 for Green Team
```
Points are placed one at a time on the focus group's stats with the existing `Progression.pick_gain_stat` (max 3 per stat, cap and 99 respected). Training Facility and Drill Rooms keep their existing roles (Drill Rooms: +points at levels 3-5 and camp-week XP). Hidden potential stays hidden: the planning screen shows `known_pool`-style ranges, never the true grade.

Why these numbers: a 23-year-old 4-star gets about 6-9 points, a 29-year-old 2-star about 1-3 (matches the mock-ups). Team total is about 60 points across 16 players against about 40 today, so the league-wide growth must be re-checked (3.5).

### 3.3 Breakout (dev star gain): a standout scrimmage performance
A breakout is **earned on the floor in the scrimmage**, not rolled at camp and not tied to pace or the age of the year. The idea: a low-rated player outplaying everyone in the one full game of camp.

**The test**, run once when the scrimmage ends (from the match's stat lines, `MatchResult.lines`):
1. Find the **category leaders among the 10 players**: **most kills** (`kills`) and **most hill time** (`hill_s`, from King of the Hill; capture count `caps` is the alternative). Ties give no breakout for that category.
2. A leader earns a breakout only if he is an **underdog**: his OVR is in the **bottom half of the 10 players** on the floor (ranked by `best_ovr`). Examples: a 66 OVR who gets the most kills, or a 69 OVR who has the best hill time. A top-OVR leader is just doing his job and gets nothing.
3. He must have room: `dev < 4`.
4. At most **one breakout per team per camp**: if both categories qualify, the bigger OVR gap (leader vs the best OVR on the floor) wins.

A hit calls `Soldier.change_dev(1, year)` (+1 dev star). There are **no bonus rating points**: camp points come only from the focus plan. The once-per-year star rule (`dev_changed_in`) does **not** apply here, because camp is the start of the new season (verify against `Soldier.change_dev` in phase 1).

**Why it is rare:** high-OVR players win most kill and hill categories, so the leader is usually not in the bottom half. Expected: about one breakout every few camps per team, tuned in the probe (target 0.1-0.2 per team per camp). A camp with no breakout simply shows no spotlight card.

**Who can break out:** only the 10 who play. Players who sit out cannot (that is the price of leaving a prospect on the bench, and it makes picking the two fives matter). **If you skip the scrimmage, or use Quick Sim, you get no breakout.**

**What the player sees:** the scrimmage result page shows a **Breakout** card straight after the final score (portrait, name, dev stars old to new with the new stars glowing, a **What stood out** box: "Most kills, 21 (next best 19), 62 OVR, 9th of the 10 players on the floor", and a one-line message in the news font (Lora italic): "Mercedes stood out in the scrimmage. The 62 OVR led everyone in kills, and the staff have raised his development path to a 3-star ceiling."). The same card sits at the top of the **Camp Report** tab, the report row carries a `BREAKOUT` tag, and the player result page repeats it. Wording is picked per category (kills or hill). The existing wire story (`news.camp_star`) is reused; hidden potential stays hidden.
- League-wide breakouts appear in an "Around the league" strip (rare, so usually 2-4 per year).

### 3.4 AI teams
`Camp.ai_run` becomes: each AI soldier picks the group with the best `group_value` for his role, same point formula, no dev-star roll. AI teams do not play the scrimmage, so `Scrimmage.ai_equivalent` also gives each AI team a small breakout chance equal to the user-side rate measured in the probe (about 0.15), landing on a bottom-half-OVR org player with `dev < 4`. Deterministic given the season RNG.

### 3.5 Balance risk
Camp is about 16 rolls per team per year instead of 5, so rating points rise league-wide (breakouts do not scale with it: they come only from one scrimmage result, see 3.3). Phase 2 adds `tools/camp_probe.gd` (same style as `econ_probe`/`plan_tune`) that simulates N seasons and compares against today's baseline: league average OVR drift by age band, OVR gain per dev star, and breakouts per team per camp (target about 0.1-0.2: the probe plays many scrimmages and counts how often a bottom-half-OVR player leads kills or hill time). Constants live at the top of `camp.gd` so they can be tuned without code changes.

### 3.6 UI (see screenshots)
**Standard:** the screens are built to the game's own UI kit, not a new look. The mock-ups use the real header and nav bar, the real team-tinted gradient with the logo watermark, `UiKit` colours (PANEL, LINE, ACCENT gold, GOOD, INFO), Barlow and Barlow Condensed (plus Lora italic for news-style lines), the real `Portrait` faces of the actual Los Angeles roster, the real `DevInsignia` star formations, `UiKit.ovr_color` bands and the row/cell/bar patterns of today's camp board (`_camp_board`, `_rating_cell`, `_pot_cell`, `_camp_report`, `drill_result`). The gold primary button is `UiKit.primary_button` (skewed), the dialog is `_confirm_modal`. The phase chip in the header is whatever the game shows at that point (the real capture reads PRESEASON). Nothing new is invented except the spotlight card, which reuses the selected-row gold (`#f2b632` border on the dark-gold fill).
1. `1_focus_plan.png`: the camp page. Tabs: FOCUS PLAN / SCRIMMAGE / CAMP REPORT. One scrolling table of all 16 players (no group cards above it, so the list gets the room), Roster then Green Team. The five group ratings are the controls: click a cell to set that player's focus (gold cell, same gold as a selected row). **Each cell shows the rating with the group's ceiling beside it (`89 /94`, from `Soldier.group_cap`). A group at its ceiling is greyed out, reads `MAX` and cannot be picked** (it replaces today's "Capped" tag; a player with every group maxed shows as Capped and is skipped). Header: focused counter, facility chips, Auto-Set (never picks a maxed group), Set all..., Clear, Confirm Camp.
2. `2_confirm.png`: confirm dialog (`_confirm_modal`) with the group counts, the total expected points and a sample of the plan.
3. `3_camp_report.png`: CAMP COMPLETE header (breakouts, total points, average OVR), the Breakout card (only when the scrimmage produced one), the report in today's row format (`OVR 62 > 63 (+1)`, stat gains) and the rare league breakouts strip. The report opens as soon as the plan is confirmed; the breakout card appears once the scrimmage is played.
4. `4_player_result.png`: per-player result (click a report row), same layout as today's `drill_result` (big portrait, `+4 rating points`, stat bars), plus the breakout card when he earned one and a "how the points were worked out" strip (dev base, age, gap, Green Team, facilities, rolled, his group ceiling). Replaces `drill_result`.

The mock-ups show a camp with exactly one breakout, a 20-year-old Green Team Frontman (62 OVR, 2-star) who led the scrimmage in kills. The real numbers shown (names, OVR, potential, dev, group ratings, portraits) come from a real new-franchise save; the camp results are illustrative.

Removed: the five drill cards, `drill_pick`, the one-player-per-drill confirm card. Reused: `_confirm_modal`, `UiKit`, `DevInsignia`, `Portrait`, the stat bars from `drill_result`.

### 3.7 Data model
- `Camp`: `focus: {soldier_id -> group}`, `results: {Team -> {soldier_id -> result}}`, `confirmed: {Team -> bool}`. `DRILLS` becomes `FOCUS_GROUPS` (names kept for UI labels). `attended`, `drills_left`, `has_run`, `run`, `check` are replaced by `set_focus`, `check_focus`, `run_all`, `ai_run`.
- `Season`: `run_drill` -> `confirm_camp(focus)`; `camp_check` -> `focus_check`; `offseason_xp(CAMP_WEEK_XP)` loses the attendee bonus (everyone attends). `_camp_star_news` iterates all results.
- Saves: check how `Season` serialises `camp` (no direct hits in the save code, so it is probably generic property serialisation). Old saves mid-camp load as "camp already done" (safe default). Round-trip covered in `save_tests`.

## 4. Part B: scrimmage

### 4.1 Rules
- Available once per camp (offseason camp and the new-franchise preseason camp), any time while camp is open, before or after the focus plan.
- Pool: your org (roster + Green Team). Injured players cannot play. You need 10 healthy players (5 per side); fewer than that disables the button with a reason.
- You build Team Blue and Team Red, 5 each, into the scheme's slots (Frontman, Frontman, Center, Left Flex, Right Flex for Swing). Leftover players sit out and get no match XP. Buttons: Balance teams (snake draft by OVR), Starters vs Bench+Green Team, Clear. Each side uses your club scheme by default.
- Format: a normal match (TDM, KOTH, Sudden Death if needed, best of 3), no substitutions (5-man rosters), your home arena, clear weather, no crowd edge.
- **No fatigue, no injuries**: weekly fatigue and injury rolls (`Conditioning.end_week`) are simply not run, and the engine gets a new `fatigue_free` switch so in-match stamina does not drain either (see 4.3). Existing injuries are untouched.
- Watch (3D viewer) or Sim your own fives, like a normal match. Both can produce breakouts (3.3).
- **Quick Sim (auto)**: one button that auto-builds two balanced fives (the Balance teams snake draft over all healthy org players, so the 10 are chosen by the same rule every time), sims the match straight away with no viewer, and awards the normal XP and the Green Team bonus. **It never produces a breakout** (`Scrimmage.play(..., allow_breakout=false)`), so it is the "I just want the XP" option. The result page shows the XP table and a note "Quick Sim: no breakouts". It counts as the camp's one scrimmage.

### 4.2 XP
- Everyone who plays gets exactly the normal match XP (participation, win bonus, impact x Gear Sponsor, MVP) through the existing `Progression.award_match_xp`, with a `ctx.scrimmage` flag.
- Green Team players get **+150 base XP** extra (before their dev multiplier, same as one match's participation) so a Green Team player earns clearly more than a starter.
- The flag skips everything that records history: `_record_career`, season lines, ledger, `PlayerGrade`, standings, news, records. The performance log line reads "Scrimmage".
- AI parity: AI orgs do not play. Each AI team gets the average-case scrimmage XP applied in one call (`Scrimmage.ai_equivalent`), so skipping the scrimmage costs you XP relative to the league, as it should.
- XP only fills the XP bar (and skill points on level-up). It does not change ratings directly, so it cannot double-count camp points.

### 4.3 Engine and viewer work
- `MatchEngine.fatigue_free` (default false so `tests/engine_golden.gd` stays bit-identical): guards the in-match fatigue accrual sites (`match_engine.gd` around lines 983, 2609, 2831, 3020 and the respawn recovery) and the pre-match `Conditioning.penalty`.
- `Scrimmage.build_teams(user_team, blue_ids, red_ids)`: two ephemeral `Team` objects (scheme, lineup, roster = the five, club colour plus bib colour, `facility_levels` copied for Gear Sponsor). Not added to the league.
- A `ScheduledMatch` with `stage = &"scrimmage"` (not in the schedule) so `MatchViewer3D.setup(m)` and `BroadcastVictory` can be reused. The intro broadcast cards are skipped (they read standings), the victory screen is titled SCRIMMAGE.
- To verify in a spike before building the UI: kit and portrait colours with two ephemeral teams; `WarmUp.begin/end` is a no-op for non-career teams; the viewer's `season`/`user_team` assumptions; `ArenaMap.for_team` with the user's abbreviation.

### 4.4 UI (see screenshots)
- `5_scrimmage_setup.png`: org pool (filters, "Team Blue/Red" tags on placed players, Green Team marked GT) on the left, two five-slot teams with team OVR in the middle, footer with sit-out count, the breakout-watch rule, and Quick Sim (auto teams, XP only), Sim and Watch buttons.
- `6_scrimmage_result.png`: final score, MVP, the Breakout card (when earned), XP per player with a bar and a "+150 GREEN BONUS" tag, totals, and a note that nothing counts toward stats.

## 5. Offseason flow
- Camp stays the `OFF_CAMP` stage. The page gains the three tabs; the report tab unlocks after you confirm.
- Advancing while the focus plan is unconfirmed or the scrimmage unplayed shows the existing one-time warning (extended to name both), then skips them (focus plan unconfirmed = Auto-Set applied so nobody is left out; scrimmage skipped).
- `close_preseason_camp` and the OFF_CAMP step apply the same defaults.
- Player/career mode: unchanged.

## 6. Files expected to change
`scripts/season/camp.gd` (rewrite), new `scripts/season/scrimmage.gd`, `scripts/season/season.gd`, `scripts/sim/progression.gd` (ctx flag), `scripts/sim/match_engine.gd` (fatigue_free), `scripts/season/scheduled_match.gd` (scrimmage stage), `scripts/season/league_news.gd` (camp_star wording per focus), `scripts/ui/franchise/franchise_pages.gd` (camp pages; large block, consider moving to new `camp_pages.gd`), `hub.gd` (warnings, watch scrimmage), `help_text.gd`, README. Tests below.

## 7. Tests
Update `season_tests` (camp tests, offseason XP), `franchise_smoke` (camp walk-through, lines ~53-89, 372-412, 718), `save_tests`, `newsroom_sample`. New: `camp_tests` (formula bounds, caps, injured rehab, breakout rules, AI parity, determinism) and `scrimmage_tests` (no fatigue or injury change, XP equals the normal formula, Green bonus, nothing recorded in career or ledger, fewer than 10 healthy refused). Golden engine file must not change.

## 8. Phases
0. Spike (half day): ephemeral teams in the 3D viewer, `fatigue_free` flag, confirm no side effects.
1. Camp model and formula with tests, AI path, probe tool; tune constants.
2. Camp UI: plan, confirm, report, player result. Rewrite smoke tests.
3. Scrimmage logic and XP with tests.
4. Scrimmage UI and viewer wiring.
5. Flow, warnings, help text, README, saves, balance sign-off, screenshots from the real game.

## 9. Open questions (recommendation first)
1. **Green Team bonus size**: +150 base XP (about one match of participation). Alternative: x1.5 on all scrimmage XP. Recommend +150.
2. **Scrimmages per camp**: one. Alternative: unlimited (XP farm, so not recommended) or one per camp stage.
3. **Injured players in camp**: half points ("rehab"). Alternative: no points (as today).
4. **Breakout rule**: standout kills or hill time while in the bottom half of the 10 by OVR (3.3). Open: is bottom half the right bar, and should AI teams get the equivalent chance (recommended, so the league keeps pace)?
5. **Sitting players**: with 16 healthy, 6 sit out of the scrimmage. Recommend that is fine (they still get camp points and camp-week XP).
