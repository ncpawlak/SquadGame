# Soldier v2 design sheet (step 1: look only, not wired into the game)

Files: `scripts/ui/franchise/chars/soldier_v2_mesh.gd` (builder: chamfered boxes, side-profile extrusions, struts on top of SoldierMeshKit),
`soldier_v2_parts.gd` (geometry per part and level, with the part table and the old-to-new mapping in its header),
`soldier_v2_model.gd` (SoldierV2Model: PlaceholderSoldierModel's skeleton, animation, aim, death and kit API with the v2 meshes),
`soldier_v2_kit.gdshader` (kit colours plus the camo option). Tool: `tools/shot_soldier_design.gd` (sheets | field | perf).
Try it: `SoldierActor.set_model(SoldierV2Model.create(SoldierV2Parts.GAME, camo))`; `set_detail(0/1/2)`, `set_camo(bool)`.

Triangles per soldier (one model, all parts): HERO 4484, GAME 1620, LOW 374 (HERO 4000 / GAME 1500 / LOW 400 asked).
Draw calls: 14 per soldier at every level (same as now). Frame time, 10 GAME soldiers on a real field, DET-style rain-free match at 5x:
current soldier 3.03 ms High / 2.83 ms Low; v2 GAME 2.97 ms High / 2.58 ms Low (draw calls 382 / 328 vs 381 / 322).

Kit mapping: base (off-black home / off-white away) = trousers and belt; main = jacket and sleeves; trim = helmet, shoulder, elbow and knee
pads, sleeve and cuff bands, boots; plate carrier, pouches, holster, gloves, mask, rifle and backpack are neutral greys (lighter than the
black base so they stay readable on home soldiers). Camo (`camo` uniform / `set_camo`) paints jacket and sleeves and trousers in main,
trim and base blotches (object-space noise per part, so it does not swim); helmet, pads, boots and gear stay solid.

Same skeleton and pivots as today (hips, shoulders, elbows, knees, ankles, neck, rifle with the muzzle at z -0.7), same part names, so
animation, aim, ragdoll, kit and weather code work unchanged; the ragdoll shapes were sized for the old limbs and may want a small retune.

Sheets: turnaround_all (HERO, GAME, LOW x home and away x 5 views), turnaround_<level>_<home|away>, kits_home_away (IND v CHI, SDV v DET,
BOS v BKN), solid_vs_camo (+ the dark/light SDV v DET pair), poses (at ease, aiming, running, sprinting, crouching behind cover, peeking
over cover), reference_compare (HERO next to the three references), field_* (GAME on a real field in the viewer; field_broadcast_current is
today's soldier for comparison).
