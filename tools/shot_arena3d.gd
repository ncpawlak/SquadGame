## Renders the 3D arena (scripts/ui/franchise/arena3d) from a three-quarter camera, 1600x900 each.
##   godot --path . --windowed --script res://tools/shot_arena3d.gd -- <out dir> [only-case-name]
## Needs a real window (not --headless: the dummy renderer has no image).
extends SceneTree

const SIZE := Vector2i(1600, 900)

## name, team, weather kind, level, quality, away, camera pos, camera target
const CASES := [
	["bos_snow", "BOS", "snow", 2, 0, "MIA", Vector3(-30, 44, 66), Vector3(0, 0, 0)],
	["mia_rain", "MIA", "rain", 2, 0, "BOS", Vector3(30, 44, 66), Vector3(0, 0, 0)],
	["chi_clear", "CHI", "", 0, 0, "BKN", Vector3(0, 52, 72), Vector3(0, 0, 0)],
	["bkn_clear_low", "BKN", "", 0, 1, "CHI", Vector3(-35, 40, 62), Vector3(0, 0, 0)],
	["lou_light_rain", "LOU", "rain", 1, 0, "ATL", Vector3(-45, 30, 50), Vector3(0, 0, 0)],
	["sdv_clear", "SDV", "", 0, 0, "LAS", Vector3(40, 36, 58), Vector3(0, 0, 0)],
]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "shots/arena3d"
	var only: String = args[1] if args.size() > 1 else ""
	await process_frame
	for c in CASES:
		if only != "" and c[0] != only:
			continue
		await _shoot(c, out_dir)
	quit(0)


func _shoot(c: Array, out_dir: String) -> void:
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var w := Weather.clear()
	if c[2] != "":
		w.kind = Weather.RAIN if c[2] == "rain" else Weather.SNOW
		w.level = c[3]
		w.coverage = 0.4 if c[3] == 2 else 0.18
		w._seed = 99
	var t0 := Time.get_ticks_msec()
	var a := Arena3D.build(ArenaMap.for_team(c[1]), w, {"away": c[5], "quality": c[4]})
	var build_ms := Time.get_ticks_msec() - t0
	vp.add_child(a)
	var cam := Camera3D.new()
	cam.fov = 40.0
	cam.far = 800.0
	vp.add_child(cam)
	cam.position = c[6]
	cam.look_at(c[7])
	cam.current = true
	for i in 40:
		await process_frame
	var path: String = "%s/%s.png" % [out_dir, c[0]]
	DirAccess.make_dir_recursive_absolute(out_dir)
	vp.get_texture().get_image().save_png(path)
	print("%s: build %d ms, %s" % [c[0], build_ms, path])
	vp.queue_free()
	await process_frame
