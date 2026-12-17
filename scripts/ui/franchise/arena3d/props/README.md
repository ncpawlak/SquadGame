# Prop model framework

Swap the arena's procedural props (boxes and cylinders in `arena3d_props.gd`) for real models without touching the sim.
Opt-in: `Arena3D.prop_library = null` (default) keeps today's arena byte for byte.

    Arena3D.prop_library = PlaceholderProps.library()   # or your own PropLibrary

| File | Job |
|---|---|
| `prop_spec.gd` | per-kind heights and fit mode, the model contract (+Y up, +X long, origin bottom-centre) |
| `prop_fitter.gd` | placement (same hash/yaw rule as the procedural props) and scale/orient maths (STRETCH, UNIFORM, TILE_X) |
| `prop_model.gd` | one variant: `from_scene(kind, id, PackedScene)` / `from_mesh`; normalises pivot, rotation, long axis |
| `prop_library.gd` | registry kind -> variants; `pick()` also honours `accept(rect, surface)` and varies the mirrored copy |
| `prop_weather.gd/.gdshader` | turns any imported material into a one-pass shader with the arena's wet + snow look |
| `prop_set.gd` | per-arena drawing: MultiMesh (HIGH) or baked one-mesh-per-material (LOW), quality switch in place |
| `prop_mesh_kit.gd`, `placeholder_props.gd` | generated bevelled stand-ins for container, car, crate, barrels, wall, tree |

Fallback: a kind with no model, a decal kind, or a model whose `accept` refuses the rect is drawn procedurally.
Tint: vertex alpha is a mask (1 = recoloured by the field's per-prop colour or the container/car palette).
Textured packs just register; their material albedo/texture/roughness are kept.
Test: `godot --headless --path . --script res://tests/prop_framework_tests.gd`; screenshots and perf: `tools/shot_props.gd`.
Models wanted (sizes, materials and proposed collision for live fire): `MESH_REQUESTS.md`.
Textured Meshy models: `props_meshy.gd` (`PropsMeshy.over(ProceduralProps.library())`, used by the game), imported with
`tools/import_meshy_prop.gd`; test `tests/props_meshy_tests.gd`, close-ups `tools/shot_props_meshy.gd`.
