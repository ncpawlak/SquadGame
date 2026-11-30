# Procedural prop style guide

Goal: one coherent, stylised low-poly look for every field prop and venue piece, matching the soldiers (chunky, slightly
exaggerated proportions, chamfered edges, flat shading with bevel highlights, vertex colours, no textures). Built in
code with `PropMeshKit` (extend it only through additive helpers, never change existing behaviour).

Camera: the broadcast view is elevated three-quarter at 40 to 60 m, plus a close Follow view. Silhouette first:
big readable shapes, bold colour blocks, details that survive distance (ribs, stripes, windows, roofs); tiny detail
only where it helps the close view.

Contract (see `prop_spec.gd`): +Y up, +X is the long axis, origin at the bottom centre. A model must fit the sim's
footprint and NEVER exceed the sim's cover height for its kind (tall props block sight, low props give cover, fences
only block movement). Do not change `prop_spec.gd` heights or the sim.

Budgets: HIGH at most 700 triangles per prop (trees 900, vehicles and boats 1200, tiled walls and fences count one
tile), LOW at most 150 (vehicles 250). Whole-field totals stay near today's 49k HIGH / 14k LOW triangles.

Palette: muted, slightly desaturated bases (concrete greys, rust, weathered wood, dull greens, hazard yellow); one
accent per kind; small saturated details only. Keep pure team-kit blues and reds out of props. Use the vertex ALPHA tint
mask (1 = recoloured by the field's prop colour or the container and car palettes) as in `placeholder_props.gd`.
Bake ambient occlusion into vertex colours (darker at the base, under overhangs and in crevices); lighter on top.

Weather: keep real upward-facing top surfaces so snow reads; do not fight the `prop_weather` shader (wet sheen, snow on
tops). Check each prop in clear, rain and snow.

Variants: at least 2 per kind (different silhouette or colour blocking); the mirrored copy takes the next variant.
Determinism: variant and detail choices use the same seeded hash as the framework; no engine RNG, no runtime random.

Verification: a test per group (`tests/props_<group>_tests.gd`) checking footprint fit, height limit, +Y/+X/origin
contract, triangle budgets and that every kind registers; screenshots through the real viewer (broadcast and Follow)
in clear, rain and snow on at least three fields; frame time and draw calls High and Low.
