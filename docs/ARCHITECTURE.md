# Architecture

SquadGame is a GDScript project (Godot 4.7). Code lives under `scripts/`, one folder per layer. This page says what each layer is
and what it may depend on. `tests/code_lint_tests.gd` enforces the part that matters most (domain code never uses UI/FPS classes).

## Layers

| Layer | Folder | What it holds | May depend on |
|---|---|---|---|
| **Core** | `scripts/core/` | The data model: `Soldier`, `Team`, `League`, `Stats`, `Scheme`, `Contract`, abilities, callsigns, face/look specs, player generator, league JSON editing. | Itself. Two small back-references exist today: `team.gd` uses `Contracts` (season) and `Conditioning` (sim). |
| **Sim** | `scripts/sim/` | The headless match engine (`MatchEngine`, `ArenaMap`, `MatchResult`, `Weather`) and the per-soldier maths that runs around it: progression, aging, wear, conditioning, morale, training. No scene nodes. | Core. Reads a few season helper classes (`Facilities`, `WeeklyPlan`, `GreenTeam`, `Contracts`, `Assets`) for modifiers. Never UI or FPS. |
| **Season** | `scripts/season/` | `Season` (the franchise state machine: schedule, standings, weeks, offseason) and everything that hangs off it: draft, trades, free agency, negotiation, contracts, sponsors, news and storylines, records, camp, and the **career** (player-mode) modules `player_*`, `combine`, `gear`, `cap_raise`, `weekly_plan`. Career is the same `Season` with `player_mode` on, not a separate engine. | Core, Sim. Never UI or FPS (two known exceptions, below). |
| **Save** | `scripts/save/` | `SaveSystem`: slots, header, generic object-graph serializer for a `Season`. | Core, Season. See "Saves" below. |
| **FPS / 3D play** | `scripts/fps/` | The playable first-person layer: `core/` (player, weapons, health), `drills/` (career combine drills), `combine/` (Combine 2.0 scoring core: station scorers, combine day, NPC field), `match/` (the FPS match, bots, rules, HUD, runner). | Core, Sim, Season. Reuses some broadcast/3D arena classes from the UI layer (`Arena3D`, `TeamKit`, `Broadcast*`, `UiKit`), see the lint baseline. |
| **UI** | `scripts/ui/` (`main.gd`, `franchise/`) | Scenes and controls: hub, pages, ui kit, the 3D match viewer, broadcast graphics, arena venue/props, soldier models (`franchise/chars/`: `SoldierActor` drives a `SoldierModel`, by default the Meshy `GltfSoldierModel` dressed from `chars/parts/`; `franchise/replay/`: round replays, kill cam and the highlight reel, replayed from recorded snapshots without touching the sim). | Everything below. Nothing below depends on it. |

Direction of dependency: **UI -> FPS -> Season -> Sim -> Core**, with `Save` beside Season. Sim and Season reference each other's
small helper classes in places (sim reads season modifiers); that is tolerated, the lower layers must simply never reach up into
`ui/` or `fps/`.

## Rules of thumb

- **Determinism lives in sim and season.** Match results, seasons and saves are reproducible from seeds. Sim code draws only from a
  `RandomNumberGenerator` it was handed or seeded itself. Never call global `randf()`/`shuffle()` there (the lint checks).
  `tests/engine_golden.gd`, the 240-match baseline and the seeded season checksums guard this.
- **No Nodes in domain code.** Core, sim, season and save are `RefCounted`/static classes so they run headless and in worker threads.
- **UI reads, season writes.** Pages call `Season` methods for changes and re-render; they do not edit league data directly.
- **Reaching up.** If domain code needs something from the UI, pass it in (a Callable, a value) or move the small piece down.

## Known upward dependencies

Both are in the lint baseline (`tests/baselines/lint_baseline.json`, section `layers`); fix and remove, never add:

- `season/franchise_settings.gd` uses `Fx` (the reduce-animations switch lives in a UI global).
- `season/player_grade.gd` uses `UiKit` colour constants.

They were left alone on purpose: moving them touches saved settings and every grade colour for no behaviour gain.

## Saves

`SaveSystem.VERSION` is written into every save (inside the encoded tree and in the slot header). `from_text` runs
`SaveSystem.migrate_tree`, which refuses a newer version and walks `SaveSystem.MIGRATIONS` one version at a time. Field renames and
removals inside objects use the object's `_migrate_prop`. To change the on-disk format: bump `VERSION`, add the migration, run
`tools/make_save_fixture.gd` for the new version and keep the old fixture in `tests/fixtures/` (`tests/save_format_tests.gd` loads
each one).

## Guardrails

`./tools/lint.ps1` (also the `code_lint_tests` entry in the quick suite) flags functions over 150 lines, files over 1000 lines,
unseeded randomness in `scripts/sim/` and upward dependencies. Existing offenders are a ratchet in `tests/baselines/lint_baseline.json`:
they may shrink, never grow. After paying one down, `./tools/lint.ps1 -UpdateBaseline`.
