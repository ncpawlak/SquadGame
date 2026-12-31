# PSL27: Pro Squad League

> Codename and repository: **SquadGame**. The game is officially **PSL27** (Pro Squad League). At launch it plays a Kinesys card and a PSL27 opening intro; any key or click skips, and `PSL_SKIP_INTRO=1` disables them. The league emblem lives at
> `assets/branding/psl_logo.png` (generate it from the source art with `python tools/prep_psl_logo.py <source image>`).

A squad-based 5v5 shooter that runs like a pro sports franchise: teams, rosters, soldier stats and
progression. Built in **Godot 4.7** (GDScript). It's currently a headless-friendly sim with a debug UI. Visual combat comes later.

## Running

1. Install Godot 4.7+ (`winget install GodotEngine.GodotEngine`).
2. Open `project.godot` in the Godot editor and press **F5**.

You can also run it from the command line with `./run.ps1`, which imports any new assets first. Plain
`godot --path .` skips the import, so after pulling new portrait heads they show as blank discs until you
open the editor once or run `godot --headless --path . --import`.

### In the browser

One-time setup: install the Godot 4.7.2 export templates (Editor → Manage Export Templates → Download). Then:

```powershell
godot --headless --path . --export-release "Web" build/web/index.html
python tools/serve_web.py          # http://127.0.0.1:8060/
```

The Web preset is the no-threads build, so it runs on any static host without special server headers.

## Franchise mode (main screen)

Title → **Franchise** (New / Continue / Load) → pick one of 20 teams → franchise hub (Madden/CFB-style). Title → **Career** (New Career / Continue / Load Career) plays one soldier instead: see **Player mode** below.

- **The league** (`scripts/core/league_data.gd`, `data/league.json`): 20 fixed franchises in 4 divisions of 5 -
  East (NYE, DET, BOS, IND, BKN), South (CHA, ATL, MIA, NSH, ORL), Central (ARL, CHI, STL, LOU, LRK) and West
  (LAS, SEA, SDV, REN, DEN) - each with its city, colours, home state, backstory and a **hand-authored 12-man
  roster** (names, ratings, ages, dev stars, DNA, home states and contracts are fixed; the same in every new
  franchise). Team OVRs start from 85 (New York Empire) down to 65 (Little Rock Riverhawks), league average ~75: most players sit between 60 and 85 and only a handful are 90+. Each team carries 2-4 players with 3-4 dev stars (better teams more); most have 1-2. Stars are fixed (mapped from the old grade: F/D 1, C 2, B 3, A 4; 90+ OVR at least 3, 85+ at least 2; promising rookies 3-4); only draft prospects roll them. Every team has the same
  cap, so payrolls (and cap space) differ. `tools/build_league.gd` regenerates `league.json` from the table in
  `league_data.gd` with one fixed seed (only needed if the table changes).
- **Franchise settings** (`scripts/season/franchise_settings.gd`): a popup at team select (and the Franchise Settings card in
  Settings) holds the per-franchise options: **trade difficulty** (Easy / Normal / Hard), **reduced animations** and
  **Fantasy draft**. They are stored on `Season.settings` (old saves keep the defaults) and pushed into `Trades` and `Fx`; the
  in-game settings cards write to them too.
- **Fantasy draft** (`scripts/season/fantasy_draft.gd`, `scripts/ui/franchise/fantasy_draft_pages.gd`): turn it on at team
  select and, before Week 1, every soldier in the league (rosters and Green Teams) goes into one pool and the 20 clubs draft them
  back over 15 snake rounds (random round-1 order, reversing each round). Picks keep their contracts and careers; each lands on the
  roster first, then the Green Team. The draft room has a pick-slots panel, a next-pick banner, a sortable board with star ratings
  and group stats, and View buttons on player rows; AI picks weigh OVR/upside, role need and a little noise. Leftovers are released
  to free agency, then a **Set Roster** step opens before the usual preseason camp. A draft in progress is saved.
- **Storylines** (`scripts/season/storylines.gd`, `story_defs.gd`, `scripts/ui/franchise/story_pages.gd`, issue #104): a
  season-long narrative layer. Stories are state machines over real league state (rivalries, schedule, results, contracts, trust);
  they are seeded at season start or triggered by what your club is doing, move Setup > Escalation > Showdown > Resolved, and some
  pause for a decision whose effects (rivalry heat, buzz, morale, XP, skill points, trust, trade requests) are listed before you
  choose. Up to 3 run at once, at most 2 of them arcs. There are 20 kinds: **arcs** (Rivalry Run, Rookie's Rise, Cinderella,
  Veteran's Last Ride, Title Chase, Hot Seat), **spotlights** (Revenge Game, Derby Week, Statement Game, Must-Win, Milestone Chase,
  Banner Night) and **conditionals** (Contract Standoff, Bench Grumble, Press Storm, Comeback Trail, Bromance, Locker Room Rift,
  Poaching Rumor, Promise Kept or Broken). Home has a Storylines to-do (it flags decisions waiting), Home > Storylines lists active
  and finished stories with detail pages, and a season-end **summary page** totals each story's earnings. Story beats also feed
  the Weekly News. Hot Seat is narrative only.
- **Player mode** - see the section below.
- **Team logos** (`assets/logos/<ABBR>.png`, 256x256 transparent PNGs): shown on team-select tiles (inside an
  OVR ring), the hub header, home matchup, standings, playoff bracket, scores, news, draft and roster screens via
  `UiKit.team_logo` / `UiKit.logo_bb`; a team without a logo falls back to its coloured abbreviation chip.
  **Rating shape**: every player has a role-driven profile - one signature group above the rest, his role's core
  groups at his level and one or two clear holes - so nobody is 90+ in every group and 99s are rare. Players
  21 and under start around 60-66 (a couple of story prodigies excepted); ratings climb
  toward a 26-30 prime, which is where most of the league's best players sit.
- **Team fields** (`data/fields.json`, `scripts/sim/arena_map.gd`): every match is played on the home team's field.
  A field is a venue name, a floor surface (asphalt, concrete, turf or sand; weather ignores surface for now)
  and a list of props: tall ones (building walls, containers, bleachers, trees, hedges, pillars) block movement
  and sight, low ones (cars, dumpsters, crates, sandbags, barriers, boats, tables) block movement and give cover,
  fences only block movement; floor decals (interior, grass, boards, dirt, shallow water) are cosmetic. Layouts are
  point-symmetric: the file lists half and the game reflects it, but the reflected copy of each prop keeps its
  footprint and cover value and is drawn as a different object (`ArenaMap.mirror_skin`), so cover is identical on
  both sides while the scenery isn't. Each team starts in a starting area behind a vertical line at x = +-35
  (`ArenaMap.START_X`); the team's logo sits on the floor in the middle. That starting area is a spawn zone: nobody
  may fire on a soldier standing in his own team's zone (`ArenaMap.in_spawn_zone`), and hunters ignore enemies there.
  Fields are authored in
  `tools/field_designs.gd` and written by `tools/build_fields.gd` (checks: nothing on a spawn, hold, flank point,
  the hill or a starting area; one connected floor; some sight lanes); set `"locked": true` on an entry in the JSON
  to keep hand edits when the tool is re-run (`-- sheet=<png>` also renders a contact sheet). Teams without an
  entry play on the legacy crate layout (`ArenaMap.legacy()`).
- **Weather** (`scripts/sim/weather.gd`, `data/climates.json`): each match is clear, or rain / snow at level 1 (light) or
  2 (inclement). It is rolled from the match seed and the home team's climate (a rain chance and a snow chance per team,
  so Miami rains far more than Reno and San Diego never snows), never from the engine's RNG, so a watched match gets the
  same weather as a simulated one and clear matches play exactly as before. Two effects. Match-wide, everyone loses
  rating points: rain takes 3 / 6 off short, medium and long accuracy, Sway and Composure; snow takes 4 / 8 off those
  accuracies, Reload, Grouping and Endurance. Locally, patches of puddles or snow cover 11-20% (light) or 25-50%
  (inclement) of the open floor - random, never in a start zone, possibly on the hill - and a soldier standing in one
  moves at x0.8 / x0.7 (rain) or x0.65 / x0.5 (snow) speed and dodges with the same multiplier on Agility. The patch
  map is a 1 m grid shared by the engine and the viewer. A chip ("LIGHT RAIN", "INCLEMENT SNOW") shows on the Home
  matchup, Match Preview, Matchup and recap pages for this week's matches (the forecast stays a surprise until match
  week; clear weather shows nothing), and the viewer draws the patches, rain streaks or snow.
- **Look**: sports-broadcast style themed in your team's colours (`UiKit.set_team`) - Barlow / Barlow Condensed
  fonts (`assets/fonts/`, OFL), slanted accent buttons and tabs, a team-colour header banner with a score-bug
  (year + phase), a gradient backdrop with your logo watermarked, and short fade/slide transitions between pages.
  The title screen uses the default gold. Matchup, recap and player-card headers use the teams' colour banners.
- **Header**: team banner only (the Play button moved to Home). **Sim To** (next to Play in the week card) sims ahead to the next week, the trade deadline, the end of
  the regular season or the end of the season, stopping early if your roster needs fixing.
- **Loading screen** (`scripts/ui/franchise/loading_screen.gd`): anything that isn't instant - simming a week (Sim,
  Play/Advance, or Continue to Results after watching), Sim To, starting the next season, starting a new franchise
  and loading a save - shows a full-screen loading screen in your team's colours with your logo, a progress bar and
  what it's working on (preparing the week, each match being played, wrapping up injuries/news/trades, saving).
  `Season.sim_week` is split into `begin_week` / `play_week_match` / `finish_week` so the bar moves per match.
- **Home layout**: **This Week** to-dos on the left (Roster Cuts / Spots Open, Trade Offers, Re-sign whenever the
  re-sign window is open, Draft Room, Free Agency, Training Camp, Weekly Training, Upgrade Players (only when someone
  can level up), Weekly News (the latest issue and how many are unread; checked off once read), Scout (in season),
  Adjust Lineup); the current week on the right. **<** / **>** arrows on the
  "WEEK n of 12" bar browse back and forward through the season and playoffs: past weeks show the final score, each
  game and the MVP with a Box Score button; future weeks show the matchup preview (two-tone team banner, logos, team OVRs
  and stat-comparison bars). The card always reads "AWAY @ HOME": the visiting team on the left, the home team on the
  right. **SIM TO ▾** and **PLAY WEEK X** sit in the week card's top bar next to Match Preview.
  Urgent to-dos come first in orange with a "!"; finished ones are greyed out with a check.
- **Home news box**: a fixed-height scrolling feed under everything, filtered by All / Around the League (Player
  of the Week with his season count, upsets - wins over a roster rated 4+ OVR higher - wire stories, trades, signings,
  injuries, player stories, retirements) / Prospect News. After the trade deadline, < > arrows flip it to the
  **Playoff Picture**: a logo bracket (projected seeds in-season, live series in the playoffs) with a champion slot.
- **Team tab**: one big pane (Lineup sizes to fit the field + bench; the Roster scrolls inside a fixed height) whose < > arrows flip between the full **Roster**, **Lineup** and **Green Team** screens
- **League tab**: one big pane whose < > arrows flip between **Standings** (the four divisions as a 2x2 grid of mini tables with logos, W-L, game record, diff, streak and playoff seed - or one whole-league table), **Scores** (a week of results with week arrows), **League Leaders** and the **Playoff Picture** bracket. Under it, live cards (your OVR rank, the kills leader, the latest headline, the MVP favourite, free agents) and a second row of cards (Schedule, Team Stats, Teams, Retirements)
- **Personnel tab**: one big pane whose < > arrows flip between **Contracts & Payroll** and **Trades** (plus the **Draft Room** while the draft runs). Trades lists incoming offers, then the trade block, then a card into the manual **Trade Center** builder. It opens on the view the current phase needs (trades in season, the Draft Room on draft day) and the header shows payroll, cap space and roster size. Under it, live cards (Free Agency, Re-sign, your next pick, scout points) and a second row of cards (Trade Log, Draft Recap, Weekly News archive with a NEW badge, Extensions: your final-year players and their extension status). Trade block rows show portrait, big OVR, POT, the six stat-group bars, contract pips and morale; offers put Accept / Counter / Decline on the right. The live draft order table also shows age, scout grade, hometown and each team's need
- **Training Camp**: a focus plan, then a scrimmage. Pick one rating group for each of your 16 players (Auto-Set picks the best fit; groups at their ceiling show MAX), confirm once, then play the **Offseason Scrimmage** (Blue vs Red fives built from your org, a full match, no fatigue or injury, or Quick Sim). The camp report shows every gain; the scrimmage is where a breakout can happen.
- **Settings tab**: two rows of cards - Franchise (Sim Options, Save, Load, Franchise Settings) and System (Debug Sim Tools, Main Menu)
- **Buttons**: all slanted; main actions (Make Offer, Sign, Propose Trade, Accept, Draft) use the team accent colour
- **Player page**: slanted OVR/POT plates, contract / season / career chips in the header, and a right-hand season snapshot (GP, kills, K/D, assists, accuracy, damage) with the last 5 matches  (sorting, swaps and scheme changes refresh in place). Under it, live cards for Player Progression (can level up),
  Training (avg fatigue), Injuries (out), Team Stats (K/D + league rank) and Schedule (record, last / next) with pulsing
  alert chips (LEVEL UP / TRAIN / STARTER OUT), then a dimmed Coming Soon strip.
- **Team select**: tiles rest in a muted team tint with a team-colour bottom stripe and light up in full colour on
  hover; each logo sits on a dark disc inside a thin OVR ring, with an expectation tag (Title Favorite / Contender /
  Playoff Team / Bubble / Rebuild). Divisions are vertical badges. A big pane on top shows the hovered/focused team - logo in its colours, division, OVR and
  preseason rank, cap space, average age, expectation, backstory (a fixed 5-line box), starters' average group
  ratings and its top 3 players in the team's uniform - over 4 division rows of 5 team tiles (name and a big OVR).
  Click to start.
- **Season loop** (`scripts/season/`): 12 weeks. Each team plays its 4 division rivals home and away (8), one team
  from each other division (3) and has one **bye**. The **playoffs** take 8 teams: the 4 division winners are seeds
  1-4 (by record), then the 4 best other records are wild cards 5-8. Bracket 1v8, 4v5, 2v7, 3v6 (no reseeding),
  higher seed hosts: Quarterfinals → Semifinals → Final.
  Then the end-of-season review (awards and dev star changes), the offseason (re-sign → free agency → draft → roster review → training camp),
  and aging → next season (rosters, ratings and contracts carry over).
- **Standings** (League → Standings): Divisions / Whole league toggle with W-L, division record and a SEED column
  (DIV / WC) for the current playoff picture. League → Playoffs shows the projected logo bracket in-season and the live
  bracket in the playoffs. Ties: match W/L, then head-to-head, then game differential (games won − lost across the best-of-3
  matches), then TDM point differential.
- **Match day**: Play Week opens a matchup screen (`match_pages.gd` `matchup()`, rows from `chars/lineup_stage.gd`): the away
  starting five on top and the home five below, split by an **@**. Each row stands live 3D soldiers in a V over the team's
  zoomed logo, with a spotlight on each man and a callsign + OVR pill (click a pill for his player card). On web or with
  the 3D viewer off, the rows show portraits instead. Each row has an **Outfit** dropdown (Auto / Primary / Secondary /
  Black / White, from `TeamKit.Style`) that re-dresses that five at once. A red **CLASH** chip on the seam warns when
  both mains are too close. The picks are cosmetic only: they are worn in the watched or played match (`TeamKit.choice`),
  never saved, never touch the sim, and reset after the match. Per-game comparison stats sit on the right, and
  **MATCH OPTIONS** (Play / **Watch** / **Sim**) sit below. Page headers are just Back plus the title (no breadcrumb).
  Sim plays the week behind the loading screen. Watch opens the live viewer (`scripts/ui/franchise/match_viewer.gd`): a top-down
  tactical map with walls (block movement and sight), crates (low cover) and the hill; soldiers are circles in team
  colours with their callsign, moving and fighting in real time. Shots draw a tracer + muzzle flash and a pop-up
  (MISS / HIT / HEADSHOT / KILL / RELOAD). Scoreboard on top (TDM points, KOTH hold clocks with the hill tinted by
  the holder, sudden-death rounds), team panels with HP bars and live K/D/A, saves, hits/shots and hill time,
  and a kill feed under the map. Controls: Pause (Space), 2x / 3x / 5x real-time speed (keys 1-3) and Sim to End.
  An intermission card shows each game's winner and the series score. A watched match plays out exactly like a
  simmed one with the same seed.
  The default viewer is the **3D broadcast** (`scripts/ui/franchise/match_viewer_3d.gd`): the home team's 3D arena
  and weather, ten soldiers, a broadcast camera and the broadcast HUD (scorebug, lower-thirds, kill feed, top
  performers, box score on Tab/pause, intermission and final cards). Keys: Space pause, 1-4 speed (1x 2x 3x 5x),
  B broadcast, C cinematic cuts, T tactical top-down, F follow (click a name on the squad list or in Top Performers
  to pick who), Q low/high quality. Settings (hub Settings page, saved with the franchise) switch between
  **3D Broadcast** and the **2D Tactical Map** (the web build defaults to 2D and Low) and set the 3D quality.
  When a watched match ends, a ~10 s **victory screen** plays (`broadcast/broadcast_victory.gd` + `victory_stage.gd`): FINAL slam,
  winner celebration with confetti, PLAYER OF THE MATCH on a podium with a stat count-up, then the match leaders and
  Continue to Results. Space / Enter / click skips; Sim to End goes straight to the plain final card.
  **Replays and kill cam** (`scripts/ui/franchise/replay/`, Settings → Round Replay): the viewer keeps the round's sim
  snapshots (view-only, the sim is untouched) and after a round `BestPlay` picks its best play (multi-kills, clutches) and
  `ReplayStage` re-runs it on the real Mixamo soldiers, driven tick by tick from the snapshots. A kill play becomes a
  **kill cam**: an over-the-shoulder shot behind the shooter (`ReplayShots`, cleared of walls), then a slow-motion close-up
  of the victim playing his death clip. In TDM a wiped team respawns in the kill's own tick, so `ReplayStage.pin_respawned`
  keeps such victims dead for the rest of the clip; clips stop at the round's end. `HighlightBank` keeps each round's
  best play, and the victory screen offers **Watch Highlights**: the match's top 5 plays as a reel, each as a kill cam.
    `ViewerReplay` runs the viewer's replay / reel flow.
  Works at Low quality. Screenshots: `tools/shot_viewer3d.gd killcam <dir>`.
  Headless guard: `godot --headless --path . --script res://tests/viewer3d_tests.gd` (a match played through the 3D
  viewer equals `MatchEngine.simulate`); screenshots / frame time: `tools/shot_viewer3d.gd` (see its header).
  **Pregame intro** (`broadcast/broadcast_intro.gd`, 3D side `broadcast/intro_lineup.gd`): OPEN → logo CLASH → MATCHUP →
  the HOME then AWAY starting five → stakes / storyline cards → "GAME 1 - ...". Each team's five wait in the dark by their
  touchline boards as 3D soldiers in their look and kit, walk out one at a time (unarmed Mixamo walk) and, as each stops,
  his spotlight ignites and he does a random cheer or swagger before settling into the breathing idle; name, position and
  OVR plates sit under their feet. The home stand is packed and loud, the away stand sparse. After about 5 s the camera
  pushes in on the team's star (ring of team light, he celebrates) while his portrait, ratings and stat lines slide in.
  The match does not start until the intro has finished (or is skipped). Reduced animations: no walk-out, a still camera.
  The postgame MVP is shown as the 3D soldier in the middle of the real field doing the victory / cheer clips with his
  team mates applauding behind him (`victory_stage.gd`, `begin_mvp_field`); without the Meshy assets it falls back to the podium stage.
  **3D soldier (the default in matches):** `assets/characters/soldier/soldier_mixamo.scn` is the Meshy AI
  soldier re-rigged on Mixamo (41 bones with thumbs and index fingers, full 36k-tri mesh, no LODs, 2048 textures) with 49
  Mixamo Pro Rifle Pack clips plus reload, hit reactions and victory, built by `tools/build_mixamo_soldier.gd` (loops made
  in place; also writes the team mask and `assets/weapons/m4/`). Combine clips (unarmed gaits, sled push, drills,
  scout/coach gestures, injured "out" poses) are added from `tools/combine_clips.json` with
  `--script res://tools/build_mixamo_soldier.gd -- --add-clips <fbx dir> tools/combine_clips.json` (entries: `file`,
  `name`, `loop`, optional `slice` [from, to] s, `strip` hips drift, `alias`, `armed`; clips get `unarmed` meta unless
  armed). Preview any clip in the Outfit Lab's POSE dropdown. `chars/gltf_soldier_model.gd` (`GltfSoldierModel`) plays
  it in the broadcast viewer: 8-direction walk / run / sprint / crouch-walk clips picked from the move hint, the gait
  (walk / run / sprint) chosen by ground speed so the clip plays near 1x and the feet don't slide, idle / aim / crouch-aim / reload / victory, hit reactions by the state he was hit in, and a deterministic
  death clip by the killing shot's direction.   The M4 is placed each frame by a `RifleRig` skeleton modifier (`chars/gltf_rifle_rig.gd`; the leg layer and foot plant modifiers are `gltf_leg_layer.gd` and `gltf_foot_plant.gd`): along the line between the palms, with the stock pinned in the
  right shoulder for the aim clips and both arms IK'd onto the pistol grip and vertical foregrip (left palm facing in, fingers curled round it; one-handed for reload, victory and
  deaths). Its muzzle is at `get_muzzle()`. `chars/gltf_soldier_kit.gdshader` paints the kit through an RGBA mask
  (R shirt, G trousers, B skin, A armband): the shirt takes the team's main colour, the trousers the base colour (solid, or the
  multicam recoloured to three team tones with the Uniform: Camo toggle), an upper-arm band the trim, all muted to dark cloth
  tones and keeping the fabric's folds; the face and neck take the player's `Look` skin tone. Hair, face shape and gloves stay
  as baked. `SoldierActor.USE_GLTF` (on) gives every match actor this model on the undressed **base body**, wearing his
  player's 3D look; set it false to go back to the procedural `SoldierV2Model` (`tools/shot_viewer3d.gd` `gltfshots <dir>` saves
  close-ups, posed frames, skin tones and wide shots). Rig and deformation report:
  `godot --headless --path . --script res://tools/gltf_soldier_report.gd`. Standby (unarmed) plays a breathing idle with
  random fidgets; `flourish(clip)` plays a one-off cheer from it.
  **Modular parts** (`scripts/ui/franchise/chars/parts/`, assets in `assets/characters/parts/`): each garment, piece of gear,
  head and beard is a `SoldierPart` (`.tres` + skinned mesh) fitted onto the base body by `tools/fit_garment.gd`,
  `fit_accessory.gd` and `fit_facial_hair.gd` (shell cuts: `export_shell.gd`, `split_top.gd`; team-tint masks:
  `build_tint_masks.gd`). A `SoldierLoadout` maps slot → part id; `OutfitAssembler` resolves hides and tucks, drops the body
  triangles a part covers and shares meshes between soldiers in the same loadout. `PartCatalog` indexes the part files and
  loads each one on first use (`warm(ids)` preloads in the background; the hub calls `GltfSoldierModel.warm_up()` so the first
  player card opens in about 0.3 s). `SoldierLook3D` is a player's look: the standard kit (helmet, plate carrier, combat
  shirt, boots, gloves) with a per-player roll of variations seeded by his id, the head, beard and facial-hair colour
  `FaceMatch` (`scripts/core/face_match.gd`, data from `tools/match_faces.gd`) matches to his portrait, then any Data Edit
  changes. Team colours tint masked shirt panels, the multicam and the forearm guards. `SoldierStage` (`chars/soldier_stage.gd`)
  is the turnable soldier used on the player card and in Data Edit.
  **Outfit Lab** (`tools/outfit_lab.tscn`): dress, pose and inspect the modular soldier (a part per slot, clip scrub, rifle,
  bone-following camera presets, bare-body / covered-skin / x-ray / bone debug views, a part-rule inspector that saves the
  `.tres`, auto-reload when a fitter rewrites a part). `godot --path . res://tools/outfit_lab.tscn -- --shots <dir> --parts a,b
  --pose idle_aiming@0.5 --views full_34,hand_R` saves screenshots without the UI (see its header).
  **Combine NPCs** (`chars/combine_npc_schedule.gd`, `chars/combine_npc_director.gd`): `CombineNpcSchedule` is the seeded,
  headless clip picker for the Combine Center's unarmed NPCs (roles `warmup_prospect`, `waiting_prospect`, `standing_scout`,
  `seated_scout`, `range_officer`, `opfor_out`): a base loop, a random beat every 4-10 s, chains such as push-ups
  (in, loop ×N, out) or sit-ups (`situp_out` backwards, loop, out), a random start offset per NPC, and reactions to
  `player_good_rep` / `player_bad_rep` plus the `player_at_table` mode. `CombineNpcDirector` plays it on a
  `GltfSoldierModel` or `SoldierActor` (rifle hidden): `CombineNpcDirector.attach(soldier, role, seed)`, or
  `for_anchor(marker)` for a facility Marker3D with a `role` meta; pass the player's events with `notify(event, active)`.
  `godot --path . --windowed --script res://tools/shot_combine_npcs.gd -- <dir>` films every role on a grey floor, with the
  events fired part way through (overview frames and a contact sheet per role).
- **Each week**: all teams train at each soldier's intensity, every match is played, XP is awarded, then fatigue
  and injuries update. AI teams train every week on Auto (rest the exhausted, ease veterans, push fresh young players) and auto-spend skill points. Home → **Weekly Training** opens the
  intensity screen; **Confirm & Train** runs this week's training right away and shows the results (XP gained, the
  new XP bar, level-ups and SP). Once per week; if you skip it, your team trains at its set intensities when the
  week is played. Spend SP on the player page (or **Auto-progress all** on the Progression page). The Home "Upgrade Players"
  to-do appears only when soldiers can afford an upgrade right now ("x players can level up"). Injured starters are
  auto-replaced by the best healthy bench soldier.
- **Scouting** (`scripts/season/draft.gd`, `prospect.gd`): each season has a class of 110 recruits (age 19–22)
  from every state. You only see name, age, listed position and home state. You get 20 scout points a week (unspent points carry over); scouting opens in Week 1, not during training camp.
  Each point spent on a prospect scouts **2 stat groups**, each shown as a range of named grades, e.g. Accuracy
  "Steady Aim - Marksman". The first look at a group shows 3 grades, a second narrows it to 2 (every group gets a
  first look before any gets a second). After 6 points every group is down to 2 grades; from then on each point
  pins **1 group** to its exact grade. Max 10 points per prospect; numbers and potential are never shown.
  Grades (worst → best) per group:
  - Accuracy: Spray & Pray, Inconsistent, Steady Aim, Marksman, Sharpshooter
  - Handling: Butterfingers, Clunky, Capable, Smooth Operator, Gunslinger
  - Physicality: Out of Shape, Average Build, Athletic, Explosive, Freak Athlete
  - Mentality: Lost, Rattled, Level-Headed, Leader, Field General
  - Objective: Point Shy, Wanderer, Contester, Point Man, King of the Hill
  - Injury: Glass, Fragile, Durable, Sturdy, Iron Man

  Grade thresholds: below 58, 58-67, 68-76, 77-85, 86+.
  **Area scouts** give every prospect a free, coarse **SCOUT** grade (A, B+, B, C+, C, D, F; noisy, from his
  true quality, shown with a "?" like "B+?" - hover it for the explanation). Scouting him to all 10 points drops the "?"
  and reveals his **true grade** (his real class percentile, no noise) - a cheap first sort of the big class. Once a season you can send a **region scout** trip (East, South,
  Central, West): every available prospect from that region gets 4 free points. **Auto-scout** spends your points
  for you: "Up to 3" gives everyone a first look, "Up to 6" deepens those already at 3 - favorites first, then
  the big board. Star a prospect (row star or the ☆ Favorite button on his card) to make him a **favorite**; Scouting
  filters by region and favorites, and the Draft Room and Mock Draft have a ★ Favorites filter too.
  Most classes hide one unlabelled **phenom** (sometimes none or two). A phenom lists one position but grades
  well in every group, so he can play anywhere. AI teams don't know who they are, and the league consensus
  underrates them.
  Every class also has **standouts**: 3-6 unlabelled **blue chips** (day-one contributors at 68-72 OVR, B/A potential, 2-4 stars),
  sometimes (about 1 class in 5) a **generational** talent (74-77 OVR, A potential, 4 stars), and 8-12 **specialists** (one
  stat in the 84-95 range). Scouting is how you find them.
- **Prospect news**: 0-2 stories a week during the season (Scouting page, League News → Prospect Watch, Home news box):
  stock rising, stock falling, and stat notes ("claimed #1 in the country for long range target practice").
  Stories nudge the consensus board, and none says outright who is a blue chip. **Facts** are always true:
  class rankings ("finished the ruck march first") go only to the real class leader (or last place) in that
  stat, and measured reports only to standout (82+) or poor (52-) ratings. **Rumors** ("Word is...", "reportedly",
  stock rising/falling) are true about half the time, so scout before you believe them.
  Every prospect shows a **projected pick** (Early/Mid/Late 1st or 2nd, or Undrafted) from a noisy league-consensus
  board. The **Mock Draft** page (Personnel → Draft, or the Scouting page) predicts every pick from the current
  standings. The Scouting list and Draft Room are a table: portrait, name/age/position, projection, then one column per
  stat group (a 5-segment bar lit where his grade could be, best grade on top). Click any header to sort (groups sort by
  the middle of the scouted range; unscouted sinks). Each grade is colored: red Poor, orange Below average, gray Average, blue Good, green Elite.
- **Draft**: after the Final, 3 rounds (60 picks), same order every round (like football). Teams that missed the playoffs pick first (worst record first),
  then quarterfinal losers, semifinal losers, the runner-up, and the champion last. AI teams pick from the consensus board with a little noise, leaning toward their weakest position.
  The Draft Room runs a **clock**: you have 2:00 on your pick (then the best available is auto-picked) and CPU teams
  pick after 5 seconds. The clock only runs while the Draft Room is open. **Sim to next pick** skips one CPU pick;
  you can also sim to your pick, draft a prospect or auto-pick. Draftees join the Green Team on Green Team deals (more
  for earlier picks; see Green Team below). The draft comes after free agency, so teams pick knowing their signings; AI teams hold roster spots and cap room for their picks during free agency. The best 12 undrafted prospects join free agency when the roster review opens; the rest leave.
  When the draft ends the Draft Room becomes the **Draft Recap**: every pick with all ratings and potential revealed,
  a note for blue chips, specialists, steals and reaches, and click-through to each player's profile. Past recaps
  stay under Personnel → Draft.
- **Contracts & payroll** (`scripts/core/contract.gd`, `scripts/season/contracts.gd`): every soldier has a salary
  and years left. **Soft cap of $250M** per team, the same for everyone (NBA-style; `Contracts.SALARY_CAP`). Signing another
  team's free agent needs room under it. Minimum deals ($1M), re-signing your own expiring players, extensions and rookie/Green Team
  deals may go over it, up to the **apron** ($380M, a hard ceiling no signing, re-sign, extension or trade may cross). Payroll over the
  **luxury tax line** ($320M) at season end costs 1.5x the excess in club cash. There is no salary floor. A **signing bonus**
  (at most half of the deal's total salary) is paid from the club fund and never counts on the cap. A team ending a trade over the
  cap takes back at most 125% of the salary it sends out. Contracts tick down after the Final. Releasing a player leaves 50% of
  his remaining money on the cap as dead money, split over his remaining years. Personnel → Contracts & Payroll shows cap space,
  every contract and future commitments. The $150M hard cap only survives as `LEGACY_SALARY_CAP` to rescale old saves.
- **Player DNA** (`scripts/core/dna.gd`, player page → DNA tab, fully visible): five motivations - Money,
  Winning, Playing Time, Loyalty, Security - plus Temperament (thick- vs thin-skinned) and Savvy (negotiating
  skill), 1-99. Rolled once per soldier (young players lean money/playing time, veterans winning/security) with one
  clear headline motivation. **Hometown** (the DNA tab shows his home state): free agents add up to 10% interest for
  their home state's club (half for a club in the same region), scaled by this motivation. **Trust** (0-100, starts 50) is his relationship with his club: kept promises and fair
  talks build it, hardball, broken promises and walk-outs cost it; it carries across seasons and resets when he
  changes teams.
- **Re-sign negotiation** (`scripts/season/negotiation.gd`, Home → Re-sign Players): each expiring player names
  his price (the hometown-discount ask moved by his money/loyalty DNA, trust, star status and richer teammates) and
  has a hidden floor (higher for savvy players). **Sign at Ask**, or **Negotiate**: every offer or argument costs
  patience; run out and he walks to free agency. Offers under 85% of his number insult him. Arguments are built
  from data - production at his role, injuries, age 30+, comparable contracts, being a contender, a tight cap,
  competition at his spot, years with the club - and land by evidence × fit with his DNA × your leverage (lower
  for your best players), with diminishing returns. Weak evidence gets rebutted by savvy players; a bad fit
  (e.g. threatening a playing-time guy with his backup) backfires and raises his price. Arguments sit in two
  tabs: **SELL** (soft pitches - hometown club, his teammates, a starting role, the big stage, a young core,
  "we'll build around you") and **HARDBALL** (the evidence cases plus "you've peaked" and "we made you"); each
  only shows when the data backs it. Strong bonds soften his demand: the closer he is to a teammate (scaled by
  loyalty), the cheaper he comes, and the agent says so.
- **Deal terms**: beyond salary and years you can add a **signing bonus** (paid once, counted on this year's
  cap, worth more than salary to money players), a **no-trade clause** (security and loyalty players value it;
  he can't be traded unless he asks out), a **starter promise** (up to ~9% off to a player who wants to start)
  and **keep the core** (promise not to trade or cut his closest Familiar+ teammate this season; breaking it costs
  trust like a broken starter promise). The page prices every term to him and shows "your offer is worth
  $X / yr to him - n% of his ask"; he signs when that value clears his demand and the cash clears his floor.
- **Tactics**: **Ask what it'll take** (reveals a floor range, his preferred length and favourite term),
  **Smooth it over** (once, after a misstep or with low trust: wins back trust and undoes one misstep's price
  bump for some patience), **Sleep on it** (once: patience comes back, but his number drifts back toward his
  opening ask) and **Final Offer** (take it or leave it - he signs if it's close enough, scaled by savvy and temper,
  or walks). Walk-outs, backfires and insults are logged in Player Relations.
- **Contract extensions** (Personnel → Extensions card, a player's Contract tab, or "Extend them now" on the
  Re-sign page in season): from preseason camp until the playoffs you can open talks with any of your players in
  the last year of his deal. It's the same negotiation room and deal terms, but the new deal starts **next
  season** and must fit under next season's cap (payroll plus other agreed extensions). Two extra arguments: **Lock
  in now** (security- and loyalty-minded players like certainty) and **Test the market** (a gamble: money-minded
  or savvy players would rather see free agency, and it backfires harder). **Sleep on it** pauses talks until next
  week instead of the next day. An agreed extension sits on the player (shown as "ext" in contract rows, counted
  in Future Commitments and next season's payroll) and replaces his deal at the rollover, so he never hits the
  re-sign window. If he walks, extension talks are off until the re-sign window, where he opens with 20 less
  patience and a 3% higher ask. Released players lose their pending extension (any bonus stays booked). AI teams
  extend about 60% of the final-year players they'd re-sign anyway once, at midseason; extensions show in News.
- **Starter promises** (re-signs and free-agent offers): he must start 75% of next season's games (weeks out
  injured don't count). Kept → trust +12; broken → trust −25, morale −10, and players who need to start or are
  thin-skinned **request a trade**. His next negotiation opens sour. Results show under News → Player Relations.
- **Trades** (`scripts/season/trades.gd`, Personnel → Trades, or "Trade for Him" / "Shop" on any player card):
  up to 3 assets a side - players under contract past this season and this year's and next year's draft picks
  (expiring contracts can't be traded). The window is open in preseason camp, through Week 8 (the deadline), and
  for the whole offseason, from the re-sign week on (including during the live draft); closed for the rest of the season and the
  playoffs. Trades can push a roster past 12 (you must cut before your next match; AI teams restructure right away:
  shop their least valuable surplus to teams with room for a pick (the buyer must pass salary matching), else cut, weighing OVR, potential, age, years
  left, dead money and depth at his role). AI teams value incoming players by **need**: a would-be starter is worth
  full value, a top backup 85%, and a player buried behind better, higher-potential players at his role far less
  (young A/B prospects are discounted less); AI offers only target players who'd start or be the top backup. Player
  value also weighs his contract: market value minus salary over up to 3 seasons, so overpaid players are worth
  less and cheap productive or rookie deals more (teams over the cap weigh it more). A trade can't drop a team below 8 in-season or 5 in the offseason, and
  **salary matching** applies: a team that ends the trade over the $250M soft cap may take back at most **125%** of
  the salary it sends out (under the cap a team may absorb salary up to it; a minimum deal always fits), and nobody
  may end a trade over the $380M apron. The Trade Center shows each side's salary out / in and the 125% limit, and
  why a deal fails. Contracts and picks just move (no salary retention); a signing bonus is sunk: it was paid from
  the old club's fund, and the new club owes nothing and carries only his salary. Each AI team is a **Contender**, **Balanced** or **Rebuilding** (team OVR plus
  record): contenders pay for starters who fit their weakest role, rebuilders pay for youth, picks and cheap
  contracts and sell their 30+ veterans. The **Trade Center** shows a hidden-math interest bar and the GM's
  one-liner; **Propose** (accepted, countered, or refused), **What would it take?** (the cheapest package of yours
  they'd accept), patience pips (each refusal costs one, one recovers a week). Put players on the **Trade Block**
  and AI teams send **Trade Offers** (they expire at week's end). AI teams also trade with each other. Traded players
  lose morale by their Loyalty (players who asked out are relieved), trust resets, and requests clear. Trades show
  in News and the Trade Log; traded picks move in the mock and real draft order.
- **Offseason** (advance button walks the stages): **Re-sign** (Sign at Ask or Negotiate; AI teams re-sign
  their keepers; the week also has Season Awards, Retirements and a Hall of Fame card - coming soon) → **Free agency** (3 days) →
  **Draft** → **Roster review** (a week to cut, trade and sign; undrafted prospects join the pool) → **Training camp** → next season.
  Until free agency opens, each expiring contract stays on the cap as a **cap hold** at his old salary (a $1M payroll
  plus a $20M expiring star is $21M); re-signing him swaps the hold for his new deal (at $25M the payroll is $26M)
  and releasing him clears it.
  Rookie deals always sign, even over the soft cap, but a team over the apron must cut or trade down before camp (you
  can't advance past the roster review until you're under; AI teams cut their least valuable players to get there). Rosters max out at 10 (5 starters + 5 backups), plus a 6-man **Green Team** (below).
  In the offseason your roster can be any size (trades, draft picks, extra signings), but **Week 1 needs exactly 10** (and a Green Team of 6 or fewer):
  release down or sign up to it (an urgent "Roster Cuts" / "Roster Spots Open" to-do on Home). After Week 1
  you can play with 8-10; going over 10 by trade blocks your next match until you cut. AI teams carry up to 13 through
  free agency and the draft and cut to 10 when camp ends, by a **keep score**: current OVR, upside (ceiling gap x
  dev stars, weighted toward youth), age decline, depth at his role (starters and the top backup are safe; players buried
  behind better prospects drop), a bonus for recent draft picks (round 1 > 2 > 3, fading after two years) and contract
  (dead money, surplus value). So a young 4-star is kept over a late-20s 2-star, and fresh picks aren't cut into free agency.
- **Green Team** (`scripts/season/green_team.gd`, Team → Green Team): every club's development roster (up to 6), kept
  apart from the 10-man main roster. New leagues and old saves move each team's 2 lowest-OVR players (youngest first on
  ties) down and fill it with generated rookie-tier players. Draft picks start here on one-year **Green Team deals**
  ($100K-$500K, renewed each offseason while he stays down). Green Team players train at 1.5x XP and earn weekly
  **reps** faster than bench players; potential shows as a range (or ?) until he reaches 12 reps, then the true grade.
  - **Call Up** (any time, with a confirm popup): he keeps his Green Team deal for the rest of the season, then must be
    re-signed in the **Call-Ups** section of Re-sign Players or he leaves in free agency - even if he was sent back down.
    In the offseason a call-up signs at his asking price right away.
  - **Send Down**: a young player (24 or younger, 3 or fewer pro seasons) can be sent down **once in his career**. The
    roster table's SEND DN column shows AVAIL / USED / - (not eligible).
  - **Injury replacement**: while a main-roster player is out 2+ weeks, one Green Team player can cover for him without
    counting against the roster limit or new talks. When the injured player returns he goes back down (using his send-down)
    unless you **Keep Up for Good**; teams below 5 healthy players get one automatically.
  - **No offseason limit**: like the main roster, the Green Team can run past 6 in the offseason (draft picks, send-downs,
    signings) and call-ups can push the roster past 10; both must be back to 6 / 10 before Week 1.
  - **Sign to Green Team** (offseason, from a free agent's page): young free agents (24 or younger, 3 or fewer pro seasons,
    market value $2M or less, no rival offer pending) sign a Green Team deal at once, no negotiation.
  - A player can stay down 3 seasons, then must be called up or let go. After his first season a player who wants to
    play gets frustrated (by DNA) and may ask out. Green Team matches, poaching and loans are planned (#94).
- **Training camp** (`scripts/season/camp.gd`, `scripts/season/scrimmage.gd`, Home -> Training Camp): every player in the org (roster + Green Team) gets one focus rating group (Accuracy, Handling, Physicality, Mentality, Objective; Injury/Toughness are the Medical Center's). Points come from dev stars (base 1-2 / 2-4 / 3-5 / 4-7), age (x1.30 at 22 and under down to x0.45 at 31+), gap to potential (x1.15 down to x0.40), Drill Rooms, Green Team (x1.25) and rehab (x0.5), spread at random over the group (max +3 per stat, never past the group's cap). Confirming the plan runs everyone at once; unplanned players use Auto-Set.
  The **offseason scrimmage** is a full match between two fives of your own org (Blue vs Red, plain "OFFSEASON SCRIMMAGE" title, no fatigue or injury, no stats recorded). It pays normal match XP, plus 150 base XP for Green Team players. A **breakout** (+1 dev star) goes to the kills or hill-time leader if they are in the bottom half of the ten by OVR, have under 4 dev stars and beat the runner-up clearly; one per team, none for Quick Sim or skipping. AI teams get the equivalent XP and a 15% chance of a breakout. Advancing with an unconfirmed plan or an unplayed scrimmage asks first.
  A new franchise opens in a **preseason training camp** before Week 1 ("Start 2026 Season" closes it). Saves from the drill-era camp load as a confirmed, empty camp.
- **Offseason XP**: every offseason step is an XP week (100 base XP, scaled by age and dev stars), and camp week gives 250, and the scrimmage adds match XP (+150 base for Green Team players).
- **Free agency** (`scripts/season/free_agency.gd`, League → Free Agents): unsigned soldiers with all ratings
  visible. A big **Available to spend** readout on top shows cap − current salaries (incl. dead money) − pending offers. Bidding: make offers (salary and years) during FA days or in-season. In-season (training camp included) a free agent answers your offer on the spot, weighing every current
  offer: he signs with you, picks another team, or turns you down so you can raise it. In the offseason each round every free agent scores
  his offers and signs the best one that clears his bar. The weights come from his DNA (money ~55-85% vs.
  asking, team quality and playing time the rest), plus a starter promise (a backup treats it as nearly a starting
  job), a loyalty pull toward his former club (scaled by trust), a pull toward teams with his closest friends and a security bonus for his preferred length. The
  offer page shows what he weighs and has a starter-promise toggle. It lists every team's current offer with a bar for his interest in each (the tick marks his bar). Unsigned players lower their asking price over time. AI teams bid too: every team with
  cap room chases free agents who would upgrade its weakest starter or depth (so top free agents draw several offers).
  A full AI roster releases its least valuable player to make room. "Keep value" weighs OVR, age, dev stars, ceiling and
  salary, so a late-20s 2-star depth player is cut long before a young 3-4 star prospect.
- **Retirement** (`scripts/season/retirement.gd`): after the Final, soldiers may retire from age 35 (always at 40).
  The odds scale with OVR and role, so a soldier who is still 80+ and starting nearly always plays on until he falls off.
  Free agents unsigned for a full year (a season plus the offseason after it) may retire when the offseason closes:
  always below 55 OVR, never at 70+, in between more likely the lower they are. If the pool is still too big, the worst of them retire too.
  Home/League → Retirements lists them by year, toggling between your team and the league.
- **Other teams**: League → Teams lists every club's division, record, OVR, payroll and cap space; click one for its roster.
  League → **Team Stats** compares all 20 teams (record, games and point differential, kills, deaths, K/D, hit%,
  HS%, wipes, hill time, captures, payroll), sortable by any column.
- **League Wire** (`scripts/season/league_news.gd`, News page, Home news box): condition-based stories around the
  league, written from the real state of the league so they keep coming in future seasons with new players -
  a veteran star on a contender in his final contract year (or 35+) wants **one more ring** (and how it ended),
  hometown heroes, contract-year breakouts, rookie starters, busts, trade requests, **rivalry** results
  (see Rivalries below), the champion, and salary-floor penalties. Each story fires once per player per
  season, capped per kind per week.
- **Weekly News** (`scripts/season/newsroom.gd`, Home → This Week tile, Personnel → Weekly News archive): every
  week and every offseason step, your club's beat writer (each club has its own paper and writer in
  `LeagueData.PRESS`) files a full newspaper article - masthead, headline, dek, byline, dateline, body, pull quote,
  sidebar boxes (box score / standings / signings / draft class) and an Around the League roundup - with a letter
  grade. Articles are written from that week's facts (who won the decisive game, streaks, injuries, rivalries,
  milestones, returning players, prospect grades) by picking an angle and composing from interchangeable sentence
  pieces, so no two ledes repeat and the writer remembers earlier storylines. Game recaps, byes, injury-hit weeks,
  the season wrap, re-signing, free agency, the draft, season review, training camp and the preseason preview each
  have their own voice. Issues are plain data (saved with the season, newest 400 kept); deterministic per seed.
  Body text is set in **Lora** (`assets/fonts/Lora-*.ttf`, SIL OFL - see `Lora-OFL.txt`).
- **Rivalries** (`scripts/season/rivalries.gd`): two kinds that can stack. **Divisional**: every team in a division
  is a rival of the other four. **Team-specific**: 11 permanent named rivalries (Battle of the Snakes SDV-NSH, Battle
  of the Horses IND-LOU, Battle of the Coastal Powerhouses NYE-LAS, Battle for Florida ORL-MIA, Boroughs BKN-NYE, Old
  Money vs. New Money BOS-LAS, Bulwarks DET-STL, Weather CHI-SEA, Wild West Showdown ARL-REN, Crown and Crossbones
  MIA-CHA, Mid-South LRK-NSH) plus **emergent** ones. Every meeting adds heat to a pair (more for a three-game series
  and for playoff games, plus trades between the clubs); heat decays weekly and more over the offseason. Past 35 a
  pair becomes a new team-specific rivalry and it ends below 15 (the named ones never end). Intensity (kind + heat)
  sets the morale swing for a rivalry game (2 to 4). Head-to-head records and streaks are kept for every pair that
  meets (they move into the stat ledger, issue #11, later). Rivalries don't shape the schedule. On the Home
  matchup the big @ becomes a flame (team-specific) and/or clashing chevrons (divisional), stacked when both
  apply, with the rivalry name, series record and intensity on hover.
- **Stat ledger** (`scripts/season/stat_ledger.gd`, `stat_registry.gd`, issue #11): every league match is recorded
  once (exhibitions never are). One bullet per feature, so a new one is a new line here and never an edit to another.
  - **Phases**: split into regular season and playoffs (`Soldier.playoff_career` and `playoff_season_lines`; regular
    is combined minus playoffs, and seasons from before the split stay combined). League Leaders and the player Stats
    tab take season/career and combined/regular/playoffs filters.
  - **Records**: the ledger keeps the top 5 single-match performances for 13 stats (league-wide and per franchise, in
    each phase) and each team's longest win and losing streak. A match that beats a full book stamps a record on
    `ScheduledMatch.records`, which feeds a League Wire story, a box score banner and a line in the Weekly News.
  - **Seeded books** (`scripts/season/record_seed.gd`): every new franchise starts with the same fixed single-match,
    season, career, team and streak marks from made-up earlier years, so those are the targets your players can
    break; older saves are seeded on load.
  - **Next Gen telemetry**: the match engine also counts opening kills, kills by range, average kill and engagement
    range, distance covered, time in cover, time to first shot and time contesting the hill (pure bookkeeping, no
    random numbers; `tests/engine_golden.gd` guards the sim). They show in League Leaders and on a NEXT GEN panel on
    the player's Stats tab, and count from the first match played with telemetry. Opening kills, long-range kills
    and distance covered also have record books (single-match, season and career) with seeded targets.
  - **Team leaders** (`scripts/season/team_stats.gd`): League Leaders has a TEAMS view: wins, game differential,
    kills, kills per death, damage, assists, saves, headshots, team wipes and hill time and captures, summed for this
    season from the box scores (combined, regular season or playoffs).
  - **Head-to-head** (`StatLedger.head_to_head`): every league match also updates its pair's series: wins, games,
    current streak and the last 10 meetings. The rivalry badge tooltip, League Wire rivalry stories and the Weekly
    News read it (`Rivalries` keeps only heat); older saves move their records over on load.
  - **Condition splits**: each soldier's career is also kept by weather (clear, light/inclement rain and snow), home
    or away, and the home field's floor surface (`Soldier.split_career`). The player's Stats tab has a WEATHER AND
    FIELD table and calls out rain or snow where his kills per death clearly beat or trail his clear-weather ratio
    (6+ matches in both). Splits count from the first match played with them.
- **Save / Load** (`scripts/save/save_system.gd`, Settings → Save Franchise / Load Franchise, title → Load Franchise): 3 manual slots
  plus an **autosave** after every week, the season rollover and camp. A save is the whole league graph (shared
  objects, RNG states) as compressed text, so a loaded game continues exactly as the original would have.
- **Match-day form**: each match rolls a small team form swing (and a smaller per-soldier one), so close teams split
  results and upsets happen without changing ratings.
- **Awards** (scripts/season/season_review.gd, Home → Awards): after the Final the league hands out Season MVP,
  Best Frontman/Center/Flex, Rookie of the Year and a 5-man All-League team (2 FM, 1 C, 2 FX), ranked on impact
  per game (min 4 games). During the season the page shows the MVP race. It also lists dev star changes and
  this year's aging declines. Every season honor also pays one-time XP (before the dev multiplier: MVP 750,
  Rookie of the Year 500, Best role 400, All-League 300, stat leader 200; a Marketing Team adds more), shown in
  the player's progression history.
- **Home**: a big pane for this week's match (both teams' OVR and record, starter averages per group plus morale and
  energy as head-to-head bars, and two impact players per side), with the This Week to-dos and news box described
  above.
- **Week results / box score**: the final score and each game on top, then away and home panes side by side with
  all five players' K/D/A, damage, hit%, headshots and hill time (click a player for their card) and a Play-by-Play
  button that opens the full event log. Around the League below lists every match on one line, then FA signings.
  Training Results ends with a Continue button back to Home.
- **Your team stands out**: your team and players get a gold-bordered row in standings, league leaders, league and
  team stats, mock draft, draft order, awards and rankings. The Trade Center shows the partner's full name in a
  fixed-size box.
- **Portraits** are photo faces (`FaceSpec` + `Portrait`), rolled per soldier from his id and name and never saved. The
  name picks a skin group (`FacePrior`: "Jalen" leans dark, "Luca" and "Finn" light, "Diego" brown, "Kenji" east-Asian;
  ambiguous names like "Max" or "Tyler" fall back to the roster-wide mix; first and last name multiply, so mixed
  pairings are possible but rare). Then a head is drawn from that group's baked library (`assets/portraits/heads/`),
  mirrored or not, with a hair tint (and graying with age), an eye colour, and ten morph sliders (eye x/y/size, brow
  y, nose y/width, mouth y/width/lip height, head width) inside hand-approved limits. The head is warped by a small
  anchor grid (`FaceWarp`), tinted by `portrait_face.gdshader`, and clipped to a disc in the team's colours; the white
  jersey takes the team colour. Free agents and prospects get a neutral disc.
- **Data Edit** (title screen, `scripts/ui/franchise/data_edit.gd`, model in `scripts/core/league_editor.gd`): edits every player
  in `data/league.json`, the base league each New Franchise starts from (saved franchises keep their own copy). Editable: name,
  callsign (duplicates are rejected), age, home state, dev stars, draft year, all 18 ratings and the 5 group caps, and the
  picture. Contract, personality, career, morale and team are not editable. Change Picture opens a grid of all baked heads
  (filter by skin group; heads already worn by a league player are tagged IN USE, with an option to hide them), previews the
  morphed result, and applies it on Confirm; Reroll Morph re-rolls the ten sliders. A picked head is stored as `face_ov` in
  the player's row (`FaceSpec.make_override`); renaming a player freezes his current head first so it doesn't change with the
  name. **3D look**: a turnable preview with a picker per outfit slot (or "none") and a facial-hair colour; Auto is the
  standard kit plus the portrait-matched head and beard. Changes are stored as `look3d` in the player's row and apply by
  player ID in every franchise, including saves made before the edit. Save writes only the changed players' lines, and only works when run from the project folder (`res://` is read-only
  in exported builds). `tools/build_league.gd` regenerates the league and would discard these edits. Test:
  `godot --headless --path . --script res://tests/data_edit_tests.gd`.
- **Portrait tools** (`tools/portraits/`, Python 3.14 venv, not needed to run the game): `add_sheets.py <sheet>...`
  adds new 5x2 head sheets (copies them to `assets/portraits/source/`, cuts tiles, removes the backdrop, skips
  duplicates, proposes a skin group per head in `groups_extra.json`, writes `work/new_heads_review.png`, and re-bakes);
  `bake.py` rebuilds `assets/portraits/heads/` and `heads.json`; `warp.py` / `tint.py` are the Python prototypes of the
  morph and tints. Preview real portraits with `godot --path . --script res://tests/portrait_preview.gd -- out.png`.
- **Roster** (2K style): a big preview pane on top (portrait, name and callsign, salary, contract, OVR/POT, fatigue
  and morale rings, group ratings) that follows the hovered/focused row. Below it is a table you can sort by any
  column (click a header; click again to flip). Free Agents, Progression and Contracts use the same sortable tables.
- **Player page** (Madden style) with tabs: **Overview** (action rail, morale/health/energy/XP rings, morale
  factors, the six group ratings, and the player as a 3D soldier in his look and team kit on standby to their right;
  drag to turn him; Upgrade Ratings opens Player Progression for him), **Ratings** (every attribute, his abilities and his
  OVR at each position; only the current position is highlighted, read-only tiles have no button plate), **Contract** (details,
  re-sign, negotiate an extension (final-year players in season; an agreed extension is shown), release with a confirm step), **Stats** (a Season / Career toggle: Season lists every match this year - opponent, W/L score and the full line - with the season total; Career is the season-by-season lines and career total), **DNA** (motivations, personality, trust, promise status, trade request, chemistry bonds) and
  **Progression**: every rating change with when and why, newest first by season - level-ups (skill points), training
  camp drills, age decline and end-of-season dev star re-grades - with +/- per stat and OVR before → after.
  League Leaders, League/Team Stats, box scores, the matchup screen and Free Agents all open it.
- **Team Stats / League Stats** (Team → Team Stats, League → League Stats): every soldier's season line (callsign and
  name, team, position, GP, K, D, A, K/D, saves, damage, headshots, HS%, hit%, wipes, hill time, captures, MVPs),
  sortable by any column; click a row for the player card.
- **Player of the Week**: the single best match performance (impact score) across the week, shown on the week
  results page, the Home news box and League News.
- **Lineup**: the current scheme drawn as a formation. Cards show face, OVR and POT. Click a slot, then a bench card
  (or another slot), to swap. "Generate Best Lineup" picks the best five. **Change Scheme** lists all six schemes with
  each one's fit for your roster; hover one to preview its formation (auto-filled with your best players), click to
  use it. The match preview shows each side's scheme and the matchup edge.
- **Contracts & Payroll**: a sortable table (salary, years left, remaining, dead money if cut, OVR, morale...).
  Click a row to open that player's Contract tab, where you can release him.
- **Free agent offers** list your players at the free agent's best position with an OVR +/- column.
- **Morale** (`scripts/sim/morale.gd`): 0-100, no effect from 75 to 84. Every 5 points below 75 lowers a random stat
  by 1-3; every 5 points from 85 up raises one. OVR shows the effect, e.g. "69 (-4)". Each week: wins/losses (+/-2),
  starting (+2) or sitting healthy (-1.5), match MVP (+3), pay (under 75% of market value -1), then a 20% drift
  back toward 75.
- **Chemistry** (`scripts/core/relationships.gd`, a DNA module): every pair of soldiers who have shared a roster has a
  bond score (0-100) kept league-wide, so it survives trades, releases and re-signings. Starting a match together +1.5,
  formation neighbours (`Scheme.ADJACENT`, e.g. Wide-Left's two left flexes) +3 more, same roster +0.3 a week; pairs
  apart lose 1 a week (offseason too). New leagues seed current teammates with history (more for veterans). Levels:
  Familiar 20, Trusted 50, Inseparable 80. When both are in the lineup each linked teammate adds +1/+2/+3 to the
  soldier's Mentality ratings (Awareness, Composure, Teamwork), max +4, shown in the (±n) with morale. The DNA tab
  lists every bond (club logo, level, progress, games together, rising/fading); the lineup page draws lines between
  bonded starters (blue Familiar, green Trusted, gold Inseparable).
- **Saves**: a soldier saves a teammate when he eliminates an attacker who has the teammate nearly dead. Tracked in
  box scores, season lines and League Leaders.
- **Callsigns** (`scripts/core/callsigns.gd`): every soldier gets a unique callsign that fits his best group
  (e.g. Ivan "Ironside" Hart). Used in tables, leaders and the lineup instead of jersey numbers.
- **Hub tabs**: Home, Team, League, Personnel, Settings. Tiles marked **SOON** are laid out but not built yet
  (staff, facilities, records).

Controls:

| Action | Keyboard | Controller |
| --- | --- | --- |
| Move | Arrows / WASD | D-pad / left stick |
| Select | Enter | A |
| Back | Esc / Backspace | B |
| Switch tab | Q / E | LB / RB |
| Advance week | Space | Y |
| Scroll | Mouse wheel, PageUp/PageDown | Right stick |

The old debug UI is still available from the title screen or Settings → Debug Sim Tools:
- Generate a league from a seed.
- Simulate a match and view the play-by-play and box score.
- Train for a week (set each soldier's intensity).
- Upgrade stat groups with skill points, swap lineup slots.
- Batch-sim 200 matches.

## Player mode (issues #100, #101)

Title > **Career** > New Career makes you one soldier instead of the manager. Every club, yours included, is run by the AI
(`Soldier.player_controlled` stops it cutting, trading, auto-training or auto-spending for you; `Season.user_team()` names your club).

1. **Create-a-player** (`player_create.gd`, `scripts/season/archetypes.gd`, `data/archetypes.json`): face, name, callsign, an **age from
   18 to 23** (younger means lower combine ceilings and a small draft-stock bonus), role, one of 15 archetypes (5 per role) and a
   **starting story** (below). Each archetype raises and lowers specific stats and gives a per-stat ceiling (combine ceiling + 12
   lifetime growth cap, enforced on upgrades and skill-point spending). You start at the combine floor (`PlayerCareer`).
2. **The combine** (`combine.gd`, `combine_screen.gd`, `combine_tasks.gd`): five drills, one mini-game per drilled rating, up to 3 tries
   per drill (best kept) across nine task types. Scores become rating bands inside the archetype ceilings; the true rating sits at a
   hidden point in each band set by a rolled talent (dev stars). Starting OVR is capped at 75. Toughness and Injury are fixed at 90.
   The drills are playable **3D first-person scenes** (`scripts/fps/drills/`, see **First-person layer**) covering all 16 stats, with
   the 2D mini-games kept as the fallback. A standard loadout (every rating 50 plus per-drill overrides) makes a drill score skill only.
3. **Scouting report and draft night** (`player_draft.gd`, `player_draft_pages.gd`): you join an extra pre-season rookie class. The report
   shows a projected pick and range, class rank, area grade, a mock-draft landing spot and scout tiers per rating group. Draft night
   reveals picks live (slower before yours) with a story about a slide or a jump; undrafted players pick from three Green Team offers.
   Every rookie starts on his club's Green Team and you are never cut in the trim.
4. **The career loop** (`player_coach.gd`, `player_grade.gd`, `player_pages.gd`): a Green Team player is called up once he beats the
   weakest healthy roster player, with a status line saying why he is or is not starting. Every match gets a 0-100 score and a
   letter from your box score against the other nine players (plus a small win bonus); good games earn bonus XP, and every match
   goes in a season log, missed games included. The hub has a player header, a Career Home dashboard (status banner, gauges, last game, season, next game, this week, and a
   news pane with only your news), tabs Home / Career / League / Settings, and pages for My Player (training, skill points, gear),
   Game Log, Contract and Sponsors. A new career opens in preseason camp, and the offseason runs itself behind one loading screen.
   Grades have a higher base and win bonus, a positive K/D bonus and a C- floor for a win with K/D of at least 1. You can **PLAY**
   the match yourself from the career matchup page (3D layer below) or sim it.
5. **Hall of Fame path** (`player_legacy.gd`): a live Hall of Fame score from the league's own formula (provisional until the
   minimum games are played) with a projected pace over a 120-game career, 19 milestones (games, kills, MVP, grades, honors, titles,
   ratings, Hall pace) announced by toast, a career recap and a Hall of Fame card on Home. **Retirement is your choice**, made in
   the offseason (the age check no longer retires you before 40); the usual three-season wait then runs and the real vote decides,
   and the hub can play the league forward to it.

### Career growth (issues #138, #141)

All of this is career-only: AI soldiers keep the old progression and decline.

- **Weekly plan** (`weekly_plan.gd`, `player_plan_pages.gd`): each week you spend 4 points (at most 3 on one activity) across Practice
  (XP), Study (progress toward the next dev star), Team outing (morale for your group, half for the club), Brand exposure and Spa
  (recovery). Camp is 8 points (4 max, no spa). Every point except Spa adds fatigue; the plan starts blank, carries over, and unspent
  points are wasted. Skill points are placed by hand: click a group, place its stat points, preview and confirm.
- **Dev stars**: everyone starts with 1-3 stars (set by the starting story, see below); study fills a bar per star (one star a
  season, costs rise per star). Strong seasons, titles and yearly honors move the next-star meter and a stellar first roster season
  can earn one outright. Stars multiply young players' XP, and career XP and upgrade costs are tuned separately.
- **Starting stories** (`backstory.gd`): **Phenom** (3 stars, ceilings -6, brand and sponsor interest early), **Balanced** (2 stars, the
  baseline), **Late bloomer** (1 star, ceilings +5, cheaper stars) or **Walk-on** (1 star, extra skill points and morale, little early
  interest). The combine's hidden talent moves the star count one either way.
- **Brand**: earned every game (scaled by the grade) and by awards, All-League picks, titles and Player of the Week; it decays slowly
  and lifts market value, re-sign price and sponsor interest.
- **Ceiling meters and the cap raise** (`cap_meters.gd`, `cap_raise.gd`): a hidden meter per stat group is filled by what you do in
  matches (kills and headshots feed Accuracy and Handling, captures feed Objective, running feeds Physicality) and a little by
  practice; a full meter is one ceiling point. Once an offseason you pick a group and raise its ceiling: base +2 plus a point each for
  a strong season, a Performance Institute tier, a camp special and a story, +6 at most, never past 99. The age window follows each
  group's peak age.
- **Wear** (`scripts/sim/wear.gd`): one 0-100 regression meter fed by age, fatigue, games and major injuries and reduced by rest, spa,
  camp rehab and the Sports Science Lab. At the offseason each stat group rolls by tier and loses rating only (never the cap), so
  skill points can win it back. The status card shows the tier and per-group risk.
- **Gear** (`gear.gd`, `player_gear_pages.gd`): six slots (helmet, vest, rifle, attachments, boots, headset) and fifteen sponsor brands,
  three per brand tier, each selling a full line. An item adds bonuses to 1-4 stats (per-stat gear cap 12); effective rating is base
  + gear, so changing the loadout re-rates the player. Full brand sets give a bonus.
- **Sponsors** (`sponsors.gd`): sponsors come to you as interest (heat) builds from brand, recent form, draft slot, stars and youth.
  A deal is a contract of 1-3 seasons with clauses: it grants items and pays per match while the clauses are met (less when they
  are not). Each brand has an influence meter (cold, friendly, partner, ambassador) that grows when clauses are met and its gear is
  worn and sets what the next contract offers. Deals can be renewed or dropped, rivals exist, a deal cap applies, and items from a
  past deal can be bought back with cash. The Sponsors page has Deals / Offers / Brands / Shop tabs.
- **Money** (`assets.gd`, `player_pay.gd`): your team salary is paid weekly in season and the signing bonus once, up front. You can
  spend cash on a private coach (more XP), an agent (more brand and better sponsor pay), rental property (steady rent) and
  businesses (a gamble with a higher average). Retainers are paid weekly; the service drops a level when cash runs out.
- **Match warm-up** (`warm_up.gd`): before a match, pick a stat group and run its combine drill (or auto-run for a small bonus); the
  score becomes up to +15 on every rating in the group for that match only. One a week, with a small repeat discount.
- **Stories and camp specials** (`stories.gd`): automatic events (group training, breakthrough game, injury comeback) and ones that ask
  you something (media storm, captaincy, veteran mentor) feed skill points, morale, brand and the cap raise.
- **Trade requests** (`player_request.gd`): once a season, while the trade window is open, you can ask the club for a trade for a real
  reason (playing time, a better contender, unhappiness or star power). If the club shops you, other teams make real offers through the
  league trade logic and you pick one; a refusal costs morale and a cooldown. A move to a much better club adds brand.
- Tuning: `tools/plan_tune.gd` plays full careers (see `plan_tune_batch.sh`, `plan_tune_report.py`); `ui_shot_plan.gd` and
  `ui_shot_warmup.gd` capture the new screens.
- **Combine 2.0 scout card and live board** (`scripts/ui/franchise/combine/`): `ScoutCard` is the overlay after a station run (each
  task's score, its projected range band sliding to the new one, the scout's line and the projected draft round, with `Rep again (N
  left)` or `Back to concourse`). `Jumbotron` is the live leaderboard (per-station scores, overall, percentile, archetype and
  projected draft range, the player's row highlighted), shown as a 2D panel or, through `JumbotronScreen` (a SubViewport), on a 3D
  mesh: `JumbotronScreen.attach(mesh)` or `texture()`. Both consume the combine scoring core's rep and leaderboard dictionaries as-is;
  `CombineBoard` holds the contract, text helpers and stub data. Screenshots: `tools/shot_combine_board.gd -- <dir>` (windowed).

### First-person layer (`scripts/fps/`)

A 3D first-person layer built on Godot's 3D renderer, used for the combine drills and for playing your own career matches.

- **Core** (`fps/core/`): player controller, hitscan weapon with recoil, sway, active reload and flinch, health and damage, targets, HUD,
  and `FpsRatings`, which maps the soldier's ratings to how the weapon and movement behave.
- **Drills** (`fps/drills/`): short/medium/long range, popup targets, grouping, sway hold, steady aim, obstacle course and maze, active
  reload, under fire, squad callouts, sled push, ruck run, door breach, hill hold and hill defense, run through `FpsCombineRunner`
  over the combine screen and the warm-up page.
- **Combine 2.0 scoring core** (`fps/combine/`, headless): the scoring behind the 3D Combine Center's five stations (Range, Weapons
  Lab, Gauntlet, Shoot House, Hill). `CombineScoring` holds the station and task table and one pure scorer per task. Each scorer takes
  a raw result Dictionary (times, shots, hits, call order, health…) and returns a 0-100 score, its stat and a detail line. Scorers
  reuse the FpsDrill math wherever a task matches an old drill. `CombineDay` wraps the career's `Combine`:
  - Each station rep is one try of its group. Ratings, bands and the OVR cap stay identical to the old combine.
  - Each rep result has the band before and after, the best score, tries left, a scout line and the projected draft round before
    and after. A practice rep uses no try.
  - It also builds the jumbotron leaderboard, with overall, per-station, percentile and draft-round values.

  `CombineField` generates a seeded draft class. That class sets the round yardstick and supplies 31 NPC prospects whose station
  scores come from their ratings, so the leaderboard is reproducible per seed.
- **Match** (`fps/match/`): a playable best-of-3 (team deathmatch, hill, sudden death) on the same `ArenaMap` field the 2D viewer draws.
  Role-driven bots (`FpsBot`, `FpsRoleBrain`) follow the sim's role goals, standoffs, flank routes and cover-to-cover bounding.
  Individual respawns, a scoreboard, spectating and a pause menu with **sim the rest** (finishes the match with
  `MatchEngine.start_from`); the result is a normal `MatchResult`, so it flows through stats and the ledger like a simulated match.
- **Combine Center grey-box** (`fps/combine/`, Combine 2.0): `CombineFacility` builds the walkable 3D facility from primitives out of
  the data in `CombineStations`. It has a concourse hub (jumbotron, check-in, scout tables, warm-up mats) ringed by 1 Range (one firing
  line, target rows at 10/25/50 m), 2 Weapons Lab, 3 Gauntlet (40 m dash, cones, 20 m sled), 4 Shoot House (5 rooms around a raised
  scout catwalk) and 5 Hill (berm with A/B rings, attack and return lanes), plus the ruck gate onto a perimeter track. Every station is a
  one-way loop: its IN and OUT gates sit side by side on the concourse wall. Rifle stations (Range, Lab, Shoot House, Hill) have an
  arms rack at the entry and a return rack at the exit. Each station has a glowing start mark, a coach spot and a board.
  Later code reads named `Marker3D` anchors (`anchor(&"range", "booth_2")`, `entry_gate`, `start_mark`, `hill_ring_a`, ...) and NPC
  anchors (`npc_anchors(role)`, group `combine_npc_anchor`, meta `role`/`station`/`yaw` plus `activity`, `near_wall`, `seat_height`,
  `dead_zone`) for `CombineNpcDirector`. `CombineFacility.create(loops, pins, npcs)` with `npcs = true` (off by default, so tests
  and fast builds skip ~50 Mixamo models) puts a live directed soldier on every anchor through `CombineNpcCrowd`
  (`fps/combine/combine_npc_crowd.gd`). The crowd steps NPCs within 30 m of the camera every frame, steps those within 90 m at
  5 Hz, and freezes the rest. `notify_npcs(event)` passes `player_good_rep`, `player_bad_rep` and `player_at_table` to every
  director. Recruits (`warmup_prospect`, `waiting_prospect`) wear the fitted long sleeve and gloves, the kit's pants and boots, the fitted helmet and headset, and get a random 3D head, facial hair
  and hair colour, plus a procedural buzz-cut or crop scalp shell (`CombineRecruitLook`, seeded by the anchor name, so the look is stable). Body skin is tinted to the head's measured face tone. Scouts, range officers and OPFOR
  wear the camo-sleeved long-sleeve combat shirt, pants and boots (`CombineNpcCrowd.STAFF_GEAR`).
  Walk it with `scenes/fps/combine/combine_facility_viewer.tscn`. Keys: free fly by default, G walk mode, 1-6 station
  gates, T top-down, L loop paths; NPC events B good rep, V bad rep, J at the table on/off. Screenshots:
  `godot --path . --windowed --script res://tools/shot_combine_facility.gd -- <out dir> [WxH] [noloops] [npcs]` (a top-down plan
  plus per-station shots; with `npcs`, the live NPCs: top-down, concourse, range firing line, range officer, Hill dead zone and
  4 recruit close-ups).
- **Combine 2.0 Range vertical slice** (`fps/combine/combine_range_slice.gd`, scene `scenes/fps/combine/combine_range_slice.tscn`):
  the Range station played end to end in the Combine Center as the player's own soldier over the shoulder (`PilotBody`, standard 50
  loadout with accuracy at 99 like the old range drill, semi-auto, endless magazine). He wears the Combine kit (`CombineKit`: base body
  tank top, his pants, coyote boots, helmet shell and headset, his own head, facial hair and hair colour) and walks the concourse
  unarmed. The IN 1 arms rack issues the rifle (`rack_pickup` clip), and the OUT 1 return rack takes it back (the same clip backwards).
  A rifle carried into the concourse is checked back in. On the glowing mark in booth 3, E starts a rep (`CombineRangeRep`): the RO
  calls the range hot, and the lane lamps and the row bar light the 10 m row, then 25 m, then 50 m. Each string is 10 pop-ups across
  three slots and scores SHORT / MEDIUM / LONG accuracy (speed plus bullseye). The rep goes to `CombineDay.record_rep(&"range", ...)`.
  The scout card offers Again (N left), Practice (scored, uses no try) and Back to concourse; the station board and the jumbotron
  (`CombineFacility.attach_jumbotron`, `CombineDay.leaderboard`) update live, and the NPCs hear `player_good_rep` / `player_bad_rep`.
  Prospects shoot in the booths beside him (`booth_shooter` role, armed). The old first-person range drills are unchanged.
  The crosshair (`CombineCrosshair`, in the facility HUD every station shares) opens with the live spread (bloom, movement,
  ratings) and with sway above his idle sway (a tight crosshair is a steady one), and sits where the shot goes (recoil, sway
  and flinch move it), with a reload ring. The extra sway widens only the drawn gap, not the shot cone.
  Hit markers: the crosshair draws the career match marker (`FpsHitMarker`, shared with `PilotHud`) whenever one of his
  shots (`PilotBody.shot_fired`) lands on anything damageable: white for a body hit, gold for a headshot, red (held longer)
  for a kill. A kill is the shot result's `killed` flag, set by `FpsWeapon.is_down(target)`: the target's `is_down()`, else
  its `alive` / `dead` bool (`FpsDrillTarget` and `FpsTarget` are down when not up). A hit a station resolves itself, not
  through his rifle's shot, calls `hud.crosshair.hit_marker(head, kill)`.
  Screenshots: `godot --path . --windowed --script res://tools/shot_combine_range.gd -- <out dir> [WxH] [nonpcs]`.

## Tests

**Run them all:** `./tools/run-tests.ps1` (or `./tools/run-tests.sh`) imports once, discovers every `tests/*.gd` that extends `SceneTree`,
runs them in parallel and prints a PASS / FAIL / TIMEOUT / NO SUMMARY table with exit codes and durations. Exit code is non-zero if
anything is not a PASS. Logs and `summary.json` (also `results/latest.json`) go to the git-ignored `results/` folder.

```powershell
./tools/run-tests.ps1 -Fast                  # the quick suite: everything except tests tagged slow (about 13 minutes with -Quick on 6 jobs)
./tools/run-tests.ps1 -Fast -Quick           # same, plus PSL_TEST_QUICK=1 (shrinks the stat-sensitivity test, see below)
./tools/run-tests.ps1 -Full                  # everything at full size (the default with no switch; run_tests alone is ~1 h)
./tools/run-tests.ps1 -Group slow            # only the slow group (see below)
./tools/run-tests.ps1 -Group sim,fps         # by tag: fast, slow, sim, ui, fps, anim3d
./tools/run-tests.ps1 -Name save_tests,ledger_tests -Jobs 4 -TimeoutSec 900
./tools/run-tests.ps1 -List                  # what would run
./tools/lint.ps1                             # code guardrails alone (also in the quick suite as code_lint_tests)
```

**Groups** (tags in `tests/manifest.json`; a test can carry several, `-Group a,b` runs tests with any of them):

| Tag | Meaning | Tests |
|---|---|---|
| `fast` | The quick suite: each test finishes in about a minute or less. `-Fast` runs everything *not* tagged `slow`, so a test with no tag also runs there. | Most of them |
| `slow` | Skipped by `-Fast`; minutes to an hour each, with long timeouts. | `run_tests` (~1 h full, ~20 min with `-Quick`), `season_tests`, `parallel_sim_tests`, `save_tests`, `player_legacy_tests`, `viewer_soak` |
| `sim` | Touches the match engine or sim maths (also fast or slow). | `engine_golden`, `sim_*_tests`, `replay_tests`, `stamina_tests`, `run_tests`, `season_tests`, ... |
| `ui` | Builds scenes or controls headlessly (pages, 3D viewer, props, soldier models). | `franchise_smoke`, `ui_smoke`, `viewer3d_tests`, `props_*_tests`, ... |
| `fps` | The first-person play layer (arena, bots, drills, match rules). | `fps_*_tests` |
| `anim3d` | The 3D animation / movement QA. Runs only when the change touches a 3D, animation, movement or combat path (`tools/anim_qa_paths.json`, checked against `main`), or when asked for (`-Anim3d`, `-Group anim3d`, `-Name anim_qa_tests`). Franchise UI, sim or data work skips it. | `anim_qa_tests` |

**3D animation / movement QA** (`tools/anim-qa.ps1`, before a PR that touches those paths; it skips itself otherwise, `-Force` runs it
anyway). It plays the real glTF soldier through every animation switch in `tools/anim_qa/scenarios.gd` (walk, sprint, crouch, kneel,
reload, fire, hits, death, round reset and the switches between them; player and AI; standing and crouched), samples the skeleton every
frame after the rifle IK and flags limbs that stretch, collapse or sink into the torso, one-frame pops, hip height that doesn't match
the stance, feet under the floor or sliding, a rifle not pointed along the shot or a body not facing it, and state left over from the
last round. Findings not in `tests/baselines/anim_qa_baseline.json` fail it. It then opens a window to render frame sheets (12 frames
around each finding from the side, front and three-quarters, the bad frame in red) of the worst scenarios, new findings first, and
`.avi` clips of the worst three, into `results/anim_qa/<stamp>/shots/` for an agent or a person to look at. It can't judge feel, and
the pictures need a desktop session (`-NoVisual` for the checks alone). When a finding is intended, accept it with `-UpdateBaseline`
and say why in the baseline's notes.

```powershell
./tools/anim-qa.ps1                          # skips unless a 3D/animation path changed vs main
./tools/anim-qa.ps1 -Force -NoVisual         # headless checks only (~30 s)
./tools/anim-qa.ps1 -Force -Filter ai/crouch,player/sprint
godot --headless --path . --script res://tools/anim_qa/run.gd -- [--filter=a,b] [--out=results/anim_qa/x] [--update-baseline]
godot --path . --windowed --fixed-fps 60 --script res://tools/anim_qa/shots.gd -- --findings=<run>/findings.json [--top=12] [--scenarios=a,b]
```

**Running the slow group:** `./tools/run-tests.ps1 -Group slow` (add `-Quick` to shrink `run_tests`; it takes the longest, so start it
early and let the others overlap, jobs run longest first). Each slow test has its own timeout in the manifest (up to 4200 s for
`run_tests`); one test alone: `./tools/run-tests.ps1 -Name season_tests`, or the plain `godot --headless --path . --script
res://tests/season_tests.gd` commands below (`ONLY=` / `TEST_ONLY=` pick a subset). Run it before a release or after touching the sim,
season loop or saves; the quick suite is enough while iterating.

Groups, per-test timeouts (default 600 s) and the scripts that are tools rather than tests live in `tests/manifest.json`; a new test
file not listed there still runs (untagged) and the runner warns, as it does for tests missing from the list below. `-Jobs` defaults to 6.
`PSL_TEST_QUICK=1` makes `run_tests.gd`'s `test_each_combat_stat_matters` play 30 matches per stat instead of 200 (about 6 min instead of
about 40) and only fail when a 95 stat is clearly not helping (win rate under 0.40 instead of 0.52): it cannot see a small effect, so
use the full size before trusting a sim or stat change.

run_tests, season_tests, save_tests and ledger_tests run every `test_*` method in their file, in the order written, so a new
test is just a new function (no list to edit).

```powershell
godot --headless --path . --import                              # first run: builds class cache
godot --headless --path . --script res://tests/run_tests.gd     # sim/progression tests (~20 min; TEST_ONLY=<name part> for a subset)
godot --headless --path . --script res://tests/season_tests.gd  # season loop tests (slow; ONLY=test_a,test_b runs a subset)
godot --headless --path . --script res://tests/ui_smoke.gd      # debug UI smoke test
godot --headless --path . --script res://tests/franchise_smoke.gd  # franchise menus through a full season
godot --headless --path . --script res://tests/save_tests.gd    # save/load round trips and determinism after load
godot --headless --path . --script res://tests/save_format_tests.gd  # save format: committed v1 fixture loads, version gate, migrations (fast)
godot --headless --path . --script res://tests/code_lint_tests.gd  # guardrails: long functions/files, unseeded sim randomness, upward deps (fast; -- --update-baseline)
godot --headless --path . --script res://tests/ledger_tests.gd  # stat ledger: phase split, once-only recording, saves (fast; ONLY=test_a,test_b)
godot --headless --path . --script res://tests/matchup_outfit_tests.gd  # Matchup outfit picks, clash chip, picks worn then cleared, no breadcrumb
godot --headless --path . --script res://tests/ability_tests.gd  # player abilities: tiers, slots, locking, saves (fast; ONLY=test_a,test_b)
godot --headless --path . --script res://tools/ability_distribution.gd  # dev tool: how many players qualify for each ability at candidate cut-offs
godot --headless --path . --script res://tests/player_mode_tests.gd  # player mode 1: archetypes, created soldier, saves
godot --headless --path . --script res://tests/combine_tests.gd  # player mode 2: combine tasks, bands, cap, talent roll
godot --headless --path . --script res://tests/combine_scoring_tests.gd  # Combine 2.0: station scorers, bands per rep, draft round, NPC field, leaderboard
godot --headless --path . --script res://tests/combine_board_tests.gd  # combine scout card, live board, 3D screen texture
godot --headless --path . --script res://tests/combine_range_tests.gd  # Combine Range slice: 10/25/50 strings, racks arm/disarm, rep -> CombineDay try, practice, boards
godot --headless --path . --script res://tests/player_draft_tests.gd  # player mode 3: report, draft night, undrafted path
godot --headless --path . --script res://tests/player_career_tests.gd  # player mode 4: grades, coach, AI-run club, growth caps
godot --headless --path . --script res://tests/player_legacy_tests.gd  # player mode 5: Hall path, milestones, retirement
godot --headless --path . --script res://tests/player_hub_smoke.gd  # player hub pages, a week and an offseason through the UI
godot --headless --path . --script res://tests/weekly_plan_tests.gd  # career weekly plan, stars, brand (TEST_ONLY=<name part>)
godot --headless --path . --script res://tests/wear_tests.gd  # career Wear regression meter
godot --headless --path . --script res://tests/career_growth_tests.gd  # cap raise, gear, sponsors, stories, trade requests, warm-up
godot --headless --path . --script res://tests/fps_core_tests.gd  # first-person core: player, weapon, damage (ONLY=test_a,test_b)
godot --headless --path . --script res://tests/pilot_body_tests.gd  # over-the-shoulder PilotBody on its own: pin, damage/downed, reload hooks, unarmed, clip overrides (ONLY=test_a,test_b)
godot --headless --path . --script res://tests/match_pilot_tests.gd  # player mode in a live match: his state on the AI's dice, cone from target evasion + abilities, box/usage/suppression, rifle abilities, hits land once
godot --headless --path . --script res://tests/fps_drill_tests.gd  # 3D combine drills (also fps_drill_shooting/movement/objective_tests)
godot --headless --path . --script res://tests/fps_match_tests.gd  # first-person hill match rules and bots (also fps_arena/bot_role/match_game/play_tests)
godot --headless --path . --script res://tests/combine_facility_tests.gd  # Combine Center grey-box: gates on the concourse wall, walkable loops, anchors, racks, NPC anchors
godot --headless --path . --script res://tests/fantasy_draft_ui.gd  # fantasy draft room and Set Roster tile
godot --headless --path . --script res://tests/fx_tests.gd  # UI animation helpers and CapBar end states
godot --headless --path . --script res://tests/gltf_soldier_tests.gd  # Mixamo-rigged Meshy soldier: asset, clip choice, rifle, team colours
godot --headless --path . --script res://tests/anim_qa_tests.gd  # 3D animation QA: every animation switch, no pose findings beyond tests/baselines/anim_qa_baseline.json (tag anim3d)
godot --headless --path . --script res://tests/combine_npc_tests.gd  # Combine NPC director: role clips exist, chains, seeded schedules, events
godot --headless --path . --script res://tests/outfit_lab_tests.gd  # Outfit Lab: loads, dresses, poses
godot --headless --path . --script res://tests/face_match_tests.gd  # portrait -> 3D head, beard and facial-hair colour
# soldier_model/soldier_anim/soldier_facing_tests pin their actors to SoldierV2Model (the glTF rifle is posed by skeleton modifiers headless runs don't tick)
godot --headless --path . --script res://tests/data_edit_tests.gd  # Data Edit model on a scratch copy of league.json
godot --headless --path . --script res://tests/camp_tests.gd  # focus camp: formula, groups, run-all, determinism
godot --headless --path . --script res://tests/potential_sort_tests.gd  # POT sort key: grade first, stars tiebreak
godot --headless --path . --script res://tests/scrimmage_tests.gd  # scrimmage: splits, XP, breakouts
godot --headless --path . --script res://tools/camp_probe.gd  # camp points balance
godot --headless --path . --script res://tools/scrimmage_probe.gd  # breakout rate and AI impact XP
godot --headless --path . --script res://tests/engine_golden.gd  # match engine golden: fixed seeds keep their results, for the current and the legacy movement (GOLDEN_WRITE=1 only when the sim should change; LEGACY=1/0 picks one)
godot --headless --path . --script res://tests/sim_combat_tests.gd  # line of sight at the trigger, 20-round magazines, reload behaviour (MATCHES=<n>)
godot --headless --path . --script res://tests/dice_calibration_tests.gd  # dice sim vs the fully physical game (tests/baselines/live_calibration.json): hit %, heads, hits/rounds per kill per mode, rating effects
godot --headless --path . --script res://tools/calibrate_dice.gd -- mix dice  # Phase 9 calibration harness: the same games live (headless 3D) or dice; mix | sweep:<stat> | sweepall | report (fits MatchEngine.DICE_*)
godot --headless --path . --script res://tests/parallel_sim_tests.gd  # weeks simmed on worker threads equal the serial sim, bit for bit (SEEDS=<n>, WEEKS=<n>); tools/sim_week_timing.gd times it
godot --headless --path . --script res://tests/sim_separation_tests.gd  # soldier separation, deadlocks, friendly-lane crossings (SEEDS=<n>)
godot --headless --path . --script res://tools/sim_separation_compare.gd  # balance of the new movement vs legacy over MATCHES=<n> matches
```

```powershell
# Dev tool: dump a season of Weekly News articles to markdown for proofreading
godot --headless --path . --script res://tests/newsroom_sample.gd -- out.md <seed> <team_index>
```

Exit code 0 = pass. The slow part is the stat-sensitivity test, which plays 200 matches per stat (30 with `PSL_TEST_QUICK=1`).

## Model (Milestone 1)

- **Stats (0–99), in groups (MLB The Show style).** Each group's rating is the average of its stats (`scripts/core/stats.gd`):
  - Accuracy: short, medium and long-range acc
  - Handling: reload, grouping, sway
  - Physicality: speed, agility, strength, endurance
  - Mentality: awareness, composure, teamwork
  - Objective: anchor (holding a point), breach (taking a held point), objective IQ (playing the point and rotating)
  - Injury: injury, toughness (view only, can't be upgraded)
- **What each stat does in a match:**
  - Short/medium/long acc: hit chance in that range band. Grouping: headshot chance and tighter bursts.
  - Reload: time spent reloading. **Sway**: aim steadiness when moving, tired or at long range (60 is neutral).
  - Speed: movement and flank pace. Agility: evasion when shot at. **Strength**: sustained fire and absorbing
    damage (up to 25% less). Endurance: fatigue gain and recovery.
  - **Awareness**: spotting and ducking to cover, plus role knowledge - when to push, hunt and flank (smart
    soldiers read a quiet fight sooner and flank faster). Composure: accuracy under fire. Teamwork: crossfire bonus.
  - Anchor / Breach / Objective IQ: King of the Hill (below). Injury: injury chance. **Toughness**: only how long
    an injury lasts.
- **Abilities** (`scripts/core/abilities.gd`, issue #124): 25 named
  combinations of ratings from different groups. A soldier holds up to 4 (`Soldier.abilities`). Tier = his lowest required rating:
  bronze 75, silver 88, gold 95. He earns an ability the first time its ratings are met and he has a free slot (ranked by margin over
  the ability's league median); below bronze it **locks** but keeps its slot, so slots are never freed and nothing replaces it; it
  returns if the ratings recover. Refreshed on every rating change (`Soldier.log_progress`) and by a league sweep (new league, each
  week, offseason steps, load).
  **Effects** are situational and always positive (tables in `Abilities`: POWER, GUARD, FRAC, ...; a gold is about +14% hit chance
  in its situation, bronze +5%). The engine multiplies them into a burst's first-bullet hit chance (`MatchEngine._ability_hit_mult`,
  bonus capped at x1.30, cuts floored at x0.75) and into a few built-in penalties (moving, long range, fatigue), reload time, headshot
  chance, follow-up bullets, damage taken and KOTH hold time; Iron Man and Quick Healer act in `Conditioning`. No random rolls.
  `Abilities.effects_enabled = false` switches them all off (the engine golden runs that way). `tools/ability_tuning.gd` measures the
  win-rate swing (a full set vs none is worth about 5 points between equal teams).
- **Schemes** (`scripts/core/scheme.gd`): six formations of the same three roles.
  - **Swing**: 2 Frontmen, Center, Left Flex, Right Flex. **Wide-Left / Wide-Right**: 2 Frontmen, Center, both
    Flexes on one side. **Wall**: 3 Frontmen, a Mid Flex behind, Center at the back. **Spread**: 4 Flexes (2 per
    side) around a Center. **Pack**: 2 Frontmen, a Mid Flex, 2 Centers.
  - Each role has its own OVR weights; role drives in-sim behaviour (frontmen push the middle, centers anchor back,
    flexes flank the edges; a Mid Flex picks a side each life).
  - Matchups are small rock-paper-scissors edges (about ±2-3% accuracy, capped at ±4%), plus a King of the Hill
    nudge (Wall +2%, Spread −2%). Ratings still decide most matches.
  - AI teams pick the scheme that best fits their roster (with a small per-team style lean) each week.
- **Rosters:** 10 soldiers each (5 starters + 5 bench), plus a Green Team of up to 6. The franchise league has 20 teams (the debug sim generates its own small league).
- **Match:**
  - **Best of 3 games**, always in this order (a 2-0 sweep skips game 3), 0.5s ticks. Same lineup all match;
    fatigue carries across games (partial recovery between them).
    1. **Team Deathmatch**: 1 point per kill, first to 50. Eliminated soldiers stay down until their whole team is
       wiped; then that team respawns in formation and the team that wiped them gets +5.
    2. **King of the Hill**: a point in the middle. A team banks hold time while it's alone on the point (nothing
       while contested); first to 2:00 total wins. Same wipe/respawn rule, no wipe bonus.
    3. **TDM Sudden Death**: elimination rounds, no respawns, first to 4 rounds.
  - Objective stats only matter in King of the Hill: Objective IQ decides who plays the point and how fast a squad
    rotates back onto it; Breach speeds the push onto a held point and adds accuracy against soldiers on it;
    Anchor adds accuracy and damage resistance while on the point. Frontmen lean Breach, Centers Anchor, Flexes OIQ.
  - New box/season stats: team wipes, hill time, hill captures (and contest time in the box score).
    Hill time, captures and wipes have League Leaders boards. XP impact is averaged per game played.
  - **2D arena** (`scripts/sim/arena_map.gd`): a symmetric 96x60 m map with walls, crates and the hill in the
    middle. Soldiers spawn in the scheme formation, path around obstacles (waypoint graph), hold lanes, flank,
    hunt when it goes quiet, and duck to nearby cover when shot at (Awareness). Only enemies in line of sight can be
    targeted; real distance sets the range band and shots through a crate hit less often.
  - **Ammo and line of sight**: a burst is 5 bullets (each its own hit roll, 3/5 of the old per-bullet damage) from a
    20-round magazine, so a soldier reloads every fourth burst, at a sensible moment (ducked, in cover or out of
    contact, not all teammates at once); a life, game or round starts with a full magazine. Line of sight is re-checked
    when a burst is fired: nothing is shot through a tall prop (low cover only lowers the hit chance), and the shot event
    carries `end` (where the bullet stops) and `ammo`. `MatchEngine.legacy_combat = true` restores the old 25/3 model.
    `tests/sim_combat_tests.gd` checks all of it.
  - Each shot is resolved on the range band, accuracy, sway, fatigue, composure, teamwork, and the target's evasion; damage is reduced by the target's strength.
  - **Soldiers respect each other** (`MatchEngine.legacy_movement = false`, the default): no two live soldiers (either
    team) are ever closer than `SEPARATION_M` (0.7 m); a step that would break that slides round the other soldier, a
    respawn that would land on one is moved clear, the dead never block, and a jam breaker (patience timer, then a
    sidestep, the lower-priority soldier backing off) stops two soldiers freezing in a corridor. Teammates steer around
    each other, never reserve the same cover or hill spot, keep out of an engaging teammate's firing lane (the corridor
    from him to his target, `LANE_HALF` 0.6 m each side, with role-based patience so it never stalls a push), step out
    of a lane they are standing in, and hold fire (or pick another enemy, or sidestep) when a teammate is in the line of
    fire. None of it uses random numbers. `legacy_movement = true` runs the old walk-through movement exactly (the legacy
    golden); `tools/sim_separation_compare.gd` and `tests/sim_separation_tests.gd` compare the two.
  - The engine is steppable (`start` / `step`), so Sim and the live viewer share it; `record` turns on visual events.
  - Deterministic for a given match seed (`scripts/sim/match_engine.gd`).
- **Progression:**
  - XP from matches and weekly training gives skill points (SP): every 500 XP (+150 per batch) = 3 SP.
    Levels are internal; the UI shows an XP bar toward the next SP.
  - SP buy +1 to a whole group. That spreads N points (N = stats in the group) randomly across the group, at most +2 per stat.
  - **Player Progression screen**: the left list shows only soldiers who can afford an upgrade right now (OVR, POT,
    SP). Hover one to preview him on the right, click to select. The right panel shows his info and each stat group
    as a thin 0-99 bar: filled up to the group rating, black up to the cap (labelled above), grey past the cap.
    Upgradable group rows glow on hover; click one to spend SP on +1 (`scripts/ui/franchise/cap_bar.gd`). The screen
    closes itself once no one is left to level up, and the Team tab's Player Progression card is disabled until
    someone can.
  - Cost rises with the group rating: 1 SP below 60, 2 below 80, 3 below 90, 4 below 95, 6 at 95+. Stats already
    94+ are 4× less likely to receive upgrade points, so 99s stay rare.
  - Only a soldier's two highest group caps may exceed 89 (`PlayerGenerator.limit_elite_caps`), so even
    superstars keep a hole or two.
  - **Dev stars (1-4, military insignia: 1 star, 2 side by side, 3 in a triangle, 4 in a 2x2)** control how fast a
    soldier grows: XP gain scales with age AND stars (`Progression.AGE_DEV_XP`; e.g. 22 and under 0.25× / 0.75× /
    2.6× / 7.5× for 1-4 stars, shrinking with age) and the camp point pool. Most players have 1-2; 4 is rare.
    Draft prospects roll them by age (`PlayerGenerator.roll_dev`); phenoms and generationals are 4 (phenoms sometimes 3).
  - **Potential (A-F)** is "how good will he be": it comes only from his stat ceiling (OVR at his caps,
    `Soldier.potential_ovr()`), A 89+, B 83-88, C 76-82, D 68-75, F below 68. It never drops with age or a bad
    season, so a 90 OVR veteran is always B or better. Stars and Potential are separate: a 1-2 star player can have
    a high ceiling (slow to get there, cheap to grab early).
  - Each group has a hidden cap (CFB27 style). Headroom comes from age, a per-player ceiling roll and the stars
    (1★ 0.8× … 4★ 1.5×), plus a random per-group factor.
  - **End-of-season star re-grade** (`SeasonReview`): gain chances combine (MVP 60%, Rookie of the Year 35%, best
    role 30%, All-League 25%, breakout +4 OVR at 24 and under 30%, outplayed his rating 15%, veteran mentor 8%,
    Player of the Week 2% each up to 10%), scaled by age. Losses only without a gain or an award: 5+ week injury
    35%, barely played 35%, underperformed 25%, age 30+ 8% (33+ 15%). At most ±1 star a season (camp included).
    Star changes don't move caps.
  - **Aging** (scripts/sim/aging.gd): everyone ages a year each offseason. Past a group's peak age
    (Physicality 28, Injury 29, Accuracy 30, Handling 31, Objective 31, Mentality 33) its stats drop each year, ~1 per stat
    the first year and faster after (+0.75 a year, up to 6). Caps drop with them. Cap headroom also runs out
    earlier (physical ~28, skills ~30, mentality ~33), so most players peak between 26 and 30.
  - AI teams spend their points automatically, favouring groups their role uses (`scripts/sim/progression.gd`).
- **Training intensity** (`scripts/sim/training.gd`), per soldier, per week:
  - Rest: 0.25× XP (film study), extra recovery. Injured soldiers also get film-study XP.
  - Light: 0.6× XP.
  - Normal: 1×.
  - Heavy: 1.6× XP, much more fatigue.
- **Fatigue (0–100)** (`scripts/sim/conditioning.gd`):
  - Builds from training and matches, and recovers weekly (byes recover more).
  - Endurance and age scale load and recovery.
  - In-match penalty: nothing below 50, mild from 50 to 75, steep above 75.
- **Injuries:**
  - Rolled each week. The Injury stat sets the chance: 99 means rarely injured, 70 means more often.
  - High fatigue multiplies the chance.
  - Toughness sets how many weeks the soldier is out.
  - Injured soldiers can't play or train. League injuries are on the Injuries page.

## Roadmap

- Seasons and schedules (done: 20 teams, 4 divisions, 8-team playoffs)
- Save / Load (done)
- Scouting and the end-of-season draft (done)
- Contracts, soft cap with luxury tax and apron, free agency, retirement, DNA, re-sign negotiation, contract extensions and starter promises (done)
- Trades: in-season (Week 8 deadline), offseason and draft-day, trade block and AI offers (done)
- Best-of-3 match modes (done; next: more modes and per-mode schemes)
- Weekly News: your club's beat writer files a generated newspaper article every week and offseason step (done)
- Stat ledger (#11): phase splits, league leaders, single-match records and streaks, record and MVP stories (done; next: Next Gen telemetry, weather splits)
- Fantasy draft and per-franchise settings (done)
- Player abilities (#124) and their match effects (done)
- Storylines (#104): 20 arcs, spotlights and conditionals with player choices and a season summary (done)
- Player mode (#100, #101): create-a-player, combine, draft night, career loop, Hall of Fame path and retirement (done)
- Career growth (#138, #141): weekly plan, stars, gear, sponsors, wear, cap raises, trade requests (done)
- First-person layer: 3D combine drills and playable career matches (done; next: more modes, franchise-mode play)
- 3D soldiers: Meshy/Mixamo model in matches, modular parts and per-player looks, player card, 3D pregame line-ups and postgame MVP (done; next: in-game character editor, more parts, over-the-shoulder view)
- Visual combat
- Android and PC exports
