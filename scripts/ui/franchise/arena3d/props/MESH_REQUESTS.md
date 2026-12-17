# Mesh requests: framework pieces and custom props

What to model for the 20 match fields, in priority order, with the material and a **proposed** collision compound for
each, ready for Phase 2 (the prop and field collision rebuild for live fire, #192 / #193). Sizes come from
`data/fields.json` (footprint L x W, median and range) and `prop_spec.gd` (height). Nothing here is wired up yet.

## How a piece is used

- The sim still places every prop as a rect (`k`, `x`, `y`, `w`, `h` in `data/fields.json`). The model is fitted onto
  that rect by `PropFitter`: **TILE_X** repeats one tile along the long side (each tile stretched to L/n), **STRETCH**
  scales to L x W, **UNIFORM** scales evenly to fit inside the rect.
- Live fire: bullets will hit a **collision compound fitted to the mesh**, not the rect. So a palm trunk or a car gives
  partial cover: a head or arm showing past it can be hit, and so can legs under a car or a table.
- The sim's own cover and sight logic stays on the rect for now. Phase 2 has to decide whether AI "in cover" checks also
  move to the compound.

## Export contract (every file)

- GLB. +Y up, **+X along the long side**, +Z across it (the front of stalls, dugouts and cabanas is +Z). Origin at the
  bottom centre. Real metres, at the "model at" size below.
- Never taller than the kind's height (sim cover height): tall blockers 3.25 to 3.55 m, low cover about 1 to 1.25 m.
- Closed meshes, real upward-facing tops (snow and wet shader), no ground plane, no hidden interior faces.
- Budget: up to about 2k triangles per tile or prop (trees 3k, vehicles 5k). One PBR set (albedo, normal,
  ORM) at 1k; Low uses 512.
- At least 2 variants per kind (different silhouette or colour). Name: `<kind>_<variant>.glb`, e.g. `wall_brick_a.glb`.
- Tintable parts (car and truck paint, container paint, the field's prop colour): paint them white or light grey and say
  which parts. Those parts are recoloured per field.

## Delivering a Meshy model

Send the Meshy download zip as it comes (FBX or GLB + its PNGs; any size, any orientation, 4K textures are fine).
`tools/import_meshy_prop.gd` turns it into a contract GLB (metres, +Y up, long side on X, bottom-centre origin,
textures cut to 1k, normal map left out), then it is listed in `props_meshy.gd` `PACK` with its bullet material and
collision, and checked by `tests/props_meshy_tests.gd` and `tools/shot_props_meshy.gd` (close-ups, HIGH and LOW).
A Meshy kind replaces that kind's procedural models in the game. The sim rect still decides the size: a tile is
stretched to the rect's depth and the kind's height, so only the proportions of the model matter, not its exact size.

First delivery, `barrier_jersey_a` (concrete, convex): 2,000 tris, came in at 1.90 x 0.80 x 0.43 m and is stretched to
1.15 m tall and 1 to 1.5 m deep on the fields. It reads well; a chunkier, wider-base barrier would stretch less.

`pillar_concrete_a` came in slender (0.52 x 1.90 x 0.39 m). The pillar kind keeps a model's proportions (UNIFORM), which
would have made it 5 to 7 m tall, so its PACK entry sets `"fit": PropSpec.Fit.STRETCH`: it fills the 2 x 2 m rect at
3.55 m, matching the cover the sim and bullets use.

`crate_wood_a` (wood, box) came from a plain `_texture` export (not remeshed, 2,165 tris, separate roughness and
metallic maps). Both are fine: the importer packs the two maps, and the test allows 10% over the triangle budget.

**Known issue, `crate_wood_a`: bent.** Meshy built a row of three crates in a slight V (1.0 x 0.3 m from above), and
the crate kind STRETCHes it about 7x in depth onto its 2.2 m square rect, so in game the front looks curved and the
mesh bows away from its box collision. Still in the game until a replacement arrives. Replacement prompt: one large
cube-shaped crate (as wide as it is deep), not a cluster.

`barrels_drums_a` (steel, one cylinder per drum): Meshy made the cluster as one row of four drums (1.9 x 0.5 m).
Stretching it to the 1.6 m square rect made oval drums, so its PACK entry uses `"fit": PropSpec.Fit.GRID`: the drums
keep their true size (scaled only to the 1.0 m cap) and the row is laid out twice side by side (8 drums), the second
row turned 180 degrees. Meshy tends to make "clusters" as rows; GRID fits any such row without stretching.
GRID also stacks layers up to the kind's height, so the same GLB is reused as `wall_drums_a` (`"src"` points at the
barrels GLB, `"add": true` mixes it in with the procedural walls instead of replacing them): drums 3 high (about
3.1 m), up to 2 rows deep, along the wall. Phase 2: bullets can pass through the gaps between the drums.

## Meshy prompts

Each section below has a **base prompt**. Paste it into Meshy Text to 3D and replace `{custom}` with that row's
**primary** text, a comma, then the **variant addition** (a, then b for the second model). The `{style}` slot is always
the style line below. Example (pillar, variant b): `A thick square support column, about 2 m square and 3.5 m tall, red
brick with a flat stone cap. {style}`

- Settings: Text to 3D, art style **Realistic**, PBR textures on, target polycount 2,000 (trees 3,000, vehicles 5,000),
  then Remesh to that count and export **GLB**. Check the size in metres after export; Meshy ignores exact sizes, so the
  sizes in the prompts are only there to get the proportions right.
- Style line `{style}`: `game-ready prop, realistic with clean readable shapes, slightly weathered, muted desaturated
  colours, PBR, one single connected object, centred, standing upright, no ground, no base plate`
- Negative prompt (every time): `ground plane, floor, pedestal, base plate, text, letters, logo, brand, people, background
  scenery, multiple separate objects, floating parts`

## Bullet materials (proposed)

| Material | Rifle round | Used for |
|---|---|---|
| concrete | stops | walls (concrete, stone, brick, stucco), barriers, pillars, planters, dugout walls |
| steel | stops (thin sheet: penetrates, slowed) | containers (sheet), barrels, engine blocks, wheels, bleacher frames |
| sandbag | stops | sandbags, hay bales |
| wood | penetrates, slowed | crates, tables, wooden fences, stalls, cabanas, boats, plank walls |
| foliage | passes through, hides you only | palm fronds, tree canopies, hedges |
| glass | passes through (could shatter) | car and bus windows, inset windows on facades |

## Tier 1: framework pieces (most used, 14 to 19 fields)

| Kind (count) | Fit | Model at | Material | Proposed collision |
|---|---|---|---|---|
| **wall** (228, 19 fields) | TILE_X | 2.0 x 3.25 x 0.4 m tile (L 1.2 to 20.5, W 0.4 to 7.5: depth stretches) | concrete or wood | one box = the rect (exact) |
| **barrier** (39) | TILE_X | 2.0 x 1.15 x 1.0 m jersey barrier | concrete | convex hull of the profile, per tile |
| **pillar** (35) | UNIFORM | 2.0 x 3.55 x 2.0 m column or brick pier | concrete | box or cylinder fitted to the shaft |
| **crate** (27) | STRETCH | 2.2 x 1.25 x 2.2 m crate stack | wood | box per crate (gaps between crates stay open) |
| **barrels** (24) | STRETCH | 1.6 x 1.0 x 1.6 m cluster of 3 to 4 drums | steel | one cylinder per drum |
| **fence** (24) | TILE_X | 2.0 x 1.25 x 0.3 m tile | chain-link: none / wood rail: wood | chain-link: no bullet collision; rails: thin boxes for posts and rails |
| **table** (20) | STRETCH | 2.8 x 0.86 x 1.2 m | wood | top slab (5 cm) + 4 leg boxes: no cover underneath |

**Base prompt, props** (pillar, crate, barrels, table): `A {custom}. {style}`

**Base prompt, tiles** (barrier, fence; walls use their own below): `A straight modular section of {custom}. Flat clean
cut ends on the left and right so copies line up seamlessly side by side, both long faces finished. {style}`

| Kind | Primary custom | Variant a addition | Variant b addition |
|---|---|---|---|
| barrier (tile) | `concrete jersey traffic barrier, sloped trapezoid profile wider at the bottom, about 2 m long, 1.15 m tall, 1 m deep at the base` | `lifting slots near the base, chipped edges` | `faded yellow and black hazard stripes painted along the top` |
| pillar | `thick square support column, about 2 m square and 3.5 m tall` | `poured concrete with chamfered corners, a chipped corner showing rusty rebar, water stains at the base` | `red brick with a flat stone cap` |
| crate | `cluster of wooden crates pushed tightly together, about 2.2 m square and 1.25 m tall` | `three shipping crates of different sizes, plank sides with diagonal cross braces, stencilled marks with no readable text` | `two plywood military supply crates with metal corner brackets and rope handles, olive drab` |
| barrels | `cluster of 55-gallon steel oil drums close together, about 1.6 m square and 1 m tall` | `four standing drums, two rust red and two blue-grey, dents and rust streaks` | `three olive green drums standing and one lying on its side` |
| fence (tile) | `fence with a post at each end, about 2 m long and 1.25 m tall` | `chain-link: galvanised steel posts, a top rail, diamond chain-link mesh` | `wooden ranch fence: square posts and three horizontal split-rail planks` |
| table | `sturdy rectangular table, no benches, about 2.8 m long, 1.2 m wide and 0.86 m tall` | `wooden work table, thick plank top, four square legs with cross braces` | `steel folding table, scuffed grey top, folding legs` |

### Wall sets (one TILE_X tile each, + one variant)

The pattern must survive about +/-40 % stretch (short walls are 1.2 m, so one tile gets squeezed). The face pattern runs
along X, the top cap along Z.

| Set | Fields (suggested by theme) | Notes |
|---|---|---|
| `wall_brick` | The Brickyard, Ironworks, Empire Block, Honky-Tonk Row, Gateway Riverfront | red brick, concrete coping on top |
| `wall_stone` | Rocky Ridge Camp, Minuteman Common, Churchill Flats | fieldstone or dry-stone |
| `wall_concrete` | Hartsfield Apron, Lower Wacker, Bridge Anchorage, Storm Harbor, Queen City Plaza | poured panels, tie holes, stains |
| `wall_stucco` | Sunset Strip, Biggest Little Strip, Pirates Cove, Viper Bay, Comet Gardens | painted render, tintable band |
| `wall_plank` | Outlaw Ranch, Riverfront Sandbar | vertical boards, posts at the tile ends (wood: shoot-through) |
| `wall_facade` | city fields (only rects 2 m and longer) | one storey of an apartment or shopfront front: window openings (real holes you can see and shoot through, optional glass), door opening, sill, parapet. Model the window and door openings at fixed spots so their collision can be cut to match |

**Base prompt, walls:** `A straight modular wall section, a rectangular block about 2 m long, 3.25 m tall and 0.4 m
thick, made of {custom}. Flat clean cut ends on the left and right so copies line up seamlessly side by side, both
faces finished, flat top. {style}`

**Base prompt, facade** (`wall_facade` only): `The front wall of a one-storey building, a flat slab about 2 m long,
3.25 m tall and 0.4 m thick, {custom}, a flat parapet along the top. Every opening is cut fully through the wall. Flat
clean cut ends on the left and right so copies line up seamlessly side by side, both faces finished. {style}`

| Set | Primary custom | Variant a addition | Variant b addition |
|---|---|---|---|
| `wall_brick` | `brick masonry with mortar joints` | `red brick in running bond with dark mortar, a concrete coping slab along the top, a few chipped bricks and soot stains at the base` | `brown industrial brick, a band of darker brick at mid height, faded painted patches` |
| `wall_stone` | `natural stone` | `rough grey fieldstone, irregular dry-stacked, flat capstones along the top, moss in the cracks near the base` | `squared tan sandstone blocks with mortar joints and weathered rounded edges` |
| `wall_concrete` | `concrete` | `poured panel with form-tie holes in a grid, a vertical seam in the middle, water stains running down` | `cinder block masonry painted grey, peeling paint at the base` |
| `wall_stucco` | `render over masonry` | `smooth stucco painted plain white, a raised band along the top, cracked plaster showing brick in one lower corner` (white = tinted per field) | `rough adobe in warm sand colour, rounded top edge` |
| `wall_plank` | `weathered wooden boards nailed to a square post at each end` | `vertical planks with small gaps between the boards` | `horizontal grey barn boards, one board missing` |
| `wall_facade` | `one opening cut fully through the wall in the middle with a frame around it` | `brick apartment, the opening is a rectangular window with a stone sill and no glass` | `rendered shopfront, the opening is a doorway with a step` |

Facade check: Meshy often fills holes in. If the window or door isn't open all the way through, it has to be cut in
Blender (or I cut it) before import.

## Tier 2: theme pieces (2 to 10 fields)

| Kind (count) | Fit | Model at | Material | Proposed collision |
|---|---|---|---|---|
| **tree** (28) | UNIFORM | 3.0 x 4.3 x 3.0 m (canopy no wider than 3 m) | trunk wood, canopy foliage | trunk: 1 to 4 capsules along the trunk; canopy: none (hides only) |
| **car** (21) | STRETCH | 4.6 x 1.34 x 2.0 m, paint tintable | steel + glass | see the car below |
| **container** (17) | STRETCH | 6.1 x 2.6 x 2.6 m, paint tintable | steel (sheet) | one box; Phase 2: sheet penetrable or not |
| **hedge** (16) | TILE_X | 2.0 x 2.2 x 1.2 m | foliage | none for bullets (blocks sight only) |
| **planter** (12) | STRETCH | 2.2 x 1.25 x 2.2 m | concrete + foliage | box for the concrete tub only |
| **hay** (12) | UNIFORM | 2.4 x 1.9 x 2.4 m round or square bale | sandbag | cylinder or box |
| **truck** (11), **bus** (6) | STRETCH | 7.5 x 2.1 x 2.6 m | steel + glass | as the car: chassis, engine, wheels solid, glass cabin |
| **stall** (11) | STRETCH | 3.2 x 2.4 x 1.8 m market stall, front +Z | wood | counter box + post capsules; awning none |
| **bleachers** (10) | STRETCH | 13 x 3.0 x 3.2 m (TILE-able 3 m section ok) | steel | stepped boxes for the seats; open underneath |
| **boat** (5) | STRETCH | 7.5 x 2.0 x 2.6 m on a trailer or chocks | wood | convex hull of the hull |
| **sandbags** (4) | TILE_X | 2.0 x 1.1 x 1.2 m | sandbag | one box per tile |
| **dugout** (2), **cabana** (2) | STRETCH | 7.0 x 1.6 x 2.4 m / 3.0 x 3.3 x 3.0 m | concrete / wood | back wall + roof slab; open front |

**Base prompts:** the same as Tier 1: props `A {custom}. {style}`; tiles (hedge, sandbags) `A straight modular section
of {custom}. Flat clean cut ends on the left and right so copies line up seamlessly side by side, both long faces
finished. {style}`

| Kind | Primary custom | Variant a addition | Variant b addition |
|---|---|---|---|
| tree | `tree, about 4.3 m tall with the canopy 3 m wide` | `broadleaf deciduous, thick trunk, rounded dense leafy canopy` | `conifer pine, straight trunk, layered dark green branches` (for Rocky Ridge Camp) |
| car | `generic car with no logos or badges, body paint plain white, dark tinted windows, black tyres, about 4.6 m long, 2 m wide and 1.35 m tall` | `four-door sedan` | `compact hatchback` |
| container | `20-foot steel shipping container, corrugated sides, double cargo doors on one end with locking bars, plain white paint, no logos or text` | `rust on the edges` | `rust on the edges, a dented side, one door half open` |
| hedge (tile) | `hedge, dense small leaves, about 2 m long, 2.2 m tall and 1.2 m deep` | `trimmed boxwood, square clipped shape` | `slightly overgrown privet, rounded top` |
| planter | `large concrete planter, about 2.2 m square and 1.25 m tall` | `square box with low shrubs and flowers` | `round, with a small palm-like shrub` |
| hay | `straw hay, tightly packed, about 2.4 m across and 1.9 m tall` | `one large round bale lying on its side` | `stack of rectangular bales tied with twine` |
| truck | `work truck with a cab, plain white paint with no logos, about 7.5 m long, 2.6 m wide and 2.1 m tall` | `box delivery truck with a tall cargo box` | `flatbed with a few strapped crates on the bed` |
| bus | `bus, plain white body with no logos or text, dark windows, about 7.5 m long, 2.6 m wide and 2.1 m tall` | `city transit bus` | `short airport shuttle bus` |
| stall | `market stall facing forward, a counter across the front, about 3.2 m wide and 2.4 m tall` | `wooden, four corner posts, a striped canvas awning roof, crates of produce on the counter` | `metal food stand, a sliding front shutter half open, a flat tin roof` |
| bleachers | `aluminium outdoor bleachers, five rows of plank seats rising toward the back, steel frame, open underneath, 3 m tall and 3.2 m deep` | `about 13 m long` | `a 3 m long section` (tiles along the stand) |
| boat | `small boat, about 7.5 m long, 2.6 m wide and 2 m tall` | `fishing boat on a road trailer, white fibreglass hull, outboard motor` | `old wooden rowing skiff resting on wooden chocks` |
| sandbags (tile) | `a wall of stacked burlap sandbags in staggered rows, tan and khaki, about 2 m long, 1.1 m tall and 1.2 m deep` | `neat level top row` | `slightly slumped top row` |
| dugout | `baseball-style dugout: a low concrete back wall, open front, a flat roof on steel posts, about 7 m long and 1.6 m tall` | `a long bench inside` | (none: only one field) |
| cabana | `beach cabana, four wooden posts, open sides, about 3 m square and 3.3 m tall` | `thatched palm-leaf roof` | `striped canvas roof` |

## Custom props

### Palm tree (`tree_palm_a/b`)
- 4.3 m tall at most, canopy at most 3 m wide (UNIFORM shrinks anything bigger). A curved trunk reads best.
- Collision: 3 to 4 capsules (radius 0.15 to 0.2 m) following the trunk curve; fronds none. Gives almost no cover, as
  you expect: anything past about 20 cm either side of the trunk can be hit.
- Fields with trees: palms on Pirates Cove (4) and Riverfront Sandbar (2); pines on Rocky Ridge Camp (11); broadleaf on
  Gateway Riverfront, Comet Gardens, Empire Block and Queen City Plaza. The library's `accept(rect, surface)` can keep
  palms to the sand fields.
- Prompt: `A {custom}. {style}`

  | Kind | Primary custom | Variant a addition | Variant b addition |
  |---|---|---|---|
  | palm | `palm tree, a crown of long drooping green fronds, about 4.3 m tall with the crown 3 m wide` | `coconut palm, slightly curved ringed trunk, a few coconuts` | `young palm, straight thin trunk, a smaller crown` |

### Car (`car_sedan_a`, `car_hatch_b`, ...)
- 4.6 x 1.34 x 2.0 m, the body paint white (tinted per field), glass separate (its own material).
- Prompt: the car row in Tier 2.
- Collision:
  - chassis box from 0.3 m to 0.9 m high, the whole length: steel (**the gap under it stays open**: feet and shins
    can be hit)
  - engine block box, front 1.2 m, 0.35 to 0.9 m high: stops everything (the real cover spot)
  - 4 wheel cylinders: stop
  - cabin: a convex hull from 0.9 m up to the roof, glass (passes); the roof and pillars thin steel
- A soldier crouched behind the engine is covered; a head above the bonnet line or an elbow past the bumper can be hit.

## Decisions
1. Art style: **textured** models like the Meshy soldier (the budgets above). `STYLE_GUIDE.md`'s vertex-colour rules
   are for the procedural props only.
2. Facade windows and doors are **real openings** you can see and shoot through. That allows indoor maps later
   (room to room, building to building), so the sim's sight and cover checks can't treat a facade wall as one solid
   rect: Phase 2 has to give the wall compound its openings (boxes around the window holes) and line of sight must use it.

## Open question
- Should the AI's cover logic move from the rects to these compounds in Phase 2? (Facade openings need at least that.)