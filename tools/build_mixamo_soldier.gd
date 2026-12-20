extends SceneTree
## Builds the glTF-model soldier assets from the Mixamo downloads (not committed: 18 MB character + ~14 MB of clips + 31 MB rifle).
##   godot --headless --path . --script res://tools/build_mixamo_soldier.gd -- <source dir> [--rifle-only] [--base <fbx>]
##   --base <fbx>: build only the undressed base body (Mixamo FBX, albedo embedded) with the same clips, to
##                 assets/characters/soldier/soldier_base_body.scn + soldier_base_body_albedo.jpg (2048)
##   godot --headless --path . --script res://tools/build_mixamo_soldier.gd -- --add-clip <clip.fbx> <name> [once]
##                 adds (or replaces) one Mixamo animation-only clip (FBX, "without skin") in both built scenes,
##                 without the source downloads; it loops unless `once`
##   godot --headless --path . --script res://tools/build_mixamo_soldier.gd -- --add-clips <source dir> <manifest.json>
##                 the same for every entry of a manifest (tools/combine_clips.json), saving each scene once. An entry is
##                 {"file": "<fbx name without .fbx>", "name", "loop", optional "slice": [from, to] (seconds kept),
##                 "strip": true (a one-shot's straight hips travel removed and kept in the metas like a loop's, plus
##                 "travel" in metres, so code moves the body), "alias": [more names for the same clip]}. Each gets the
##                 meta "unarmed" (empty hands: the Outfit Lab hides the rifle) unless the entry has "armed": true
## The source dir holds:
##   character.fbx   the Meshy soldier re-rigged on Mixamo (skin, 41-bone mixamorig skeleton with fingers)
##   *.fbx           animation-only clips: the Mixamo Pro Rifle Pack names ("idle.fbx", "run forward left.fbx", ...) plus
##                   reload.fbx, victory.fbx, hit standing / walking / sprinting / crouched / headshot.fbx
##   m4.glb          the Meshy M4
## Writes (overwriting):
##   assets/characters/soldier/soldier_mixamo.scn   skeleton + full-resolution skinned mesh (no material, no LODs) +
##                                                  AnimationPlayer with every clip, scale baked to metres, loop clips
##                                                  in place (linear root drift removed; its speed and direction kept as
##                                                  the clip metas "speed" (m/s) and "move" (x right, y back, facing -Z))
##   assets/characters/soldier/soldier_team_mask.png  RGBA: R = shirt (primary kit colour), G = trousers (secondary),
##                                                  B = skin (face, neck, wrists: tinted to the player's skin tone),
##                                                  A = armband on both upper arms (trim colour). Its import must keep
##                                                  process/fix_alpha_border off, or the A = 0 texels lose their RGB.
##   assets/weapons/m4/m4.res + m4_albedo.jpg, m4_normal.jpg (2048), m4_metal_rough.png (1024)
## The soldier's own textures are the 2048 ones already in assets/characters/soldier (same UVs as the original GLB).

const OUT := "res://assets/characters/soldier/"
const RIFLE_OUT := "res://assets/weapons/m4/"
const ALBEDO := "res://assets/characters/soldier/soldier_base_texture_0.jpg"
const UNIT := 100.0    # the FBX loads in centimetre-sized units (a 0.018 tall man)
const MASK_SIZE := 1024

## clip file -> [library name, loops]
const CLIPS := {
	"idle": ["idle", true], "idle aiming": ["idle_aiming", true],
	"idle crouching": ["crouch", true], "idle crouching aiming": ["crouch_aiming", true],
	"reload": ["reload", false], "victory": ["victory", true],
	"hit standing": ["hit_standing", false], "hit walking": ["hit_walking", false],
	"hit sprinting": ["hit_sprinting", false], "hit crouched": ["hit_crouched", false],
	"hit headshot": ["hit_headshot", false],
	"death from the front": ["death_front", false], "death from the back": ["death_back", false],
	"death from right": ["death_right", false], "death from front headshot": ["death_front_headshot", false],
	"death from back headshot": ["death_back_headshot", false],
	"death crouching headshot front": ["death_crouch_headshot", false],
}
# The pack's death names don't match the falls: only "death from front headshot" falls backward; "death from the
# front" falls forward like the back ones. GltfSoldierModel.death_clip maps by the actual fall.
# Mixamo death names don't reliably say which way the body falls: check each new one's end pose (head and hips) before
# naming it. Measured falls (hips travel in m, + forward):
#   death_front            standing, falls forward (+1.06)       death_back            standing, falls forward (+1.17)
#   death_right            standing, falls to its right (0.89 m)  death_front_headshot  standing, falls backward (-0.23)
#   death_back_headshot    standing, falls forward (+0.99)       death_crouch_headshot crouched, falls forward (+0.97)
#   tools/combat_clips.json ("Crouch Death", "Rifle Hit To Back", "Rifle Run To Dying"), named by the real fall:
#   death_crouch_back      crouched, falls backward, slightly to its right (-0.97)
#   death_fall_back        standing, falls backward (-1.37)
#   death_running          running, falls forward and slightly left (+3.92, kept: the body carries on)
const DIRS := ["forward", "forward left", "forward right", "left", "right", "backward", "backward left", "backward right"]

var src := ""


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("usage: -- <source dir>")
		quit(1)
		return
	if args[0] == "--add-clip":
		_add_clip(args)
		quit()
		return
	if args[0] == "--add-clips":
		_add_clips(args)
		quit()
		return
	src = args[0].replace("\\", "/").trim_suffix("/") + "/"
	if args.has("--rifle-only"):
		_rifle()
		quit()
		return
	var clips := CLIPS.duplicate()
	for d in DIRS:
		for g in ["walk", "run", "sprint"]:
			clips["%s %s" % [g, d]] = ["%s_%s" % [g, d.replace(" ", "_")], true]
		clips["walk crouching %s" % d] = ["crouch_walk_%s" % d.replace(" ", "_"), true]
	var base_at := args.find("--base")
	if base_at >= 0:
		_base_body(args[base_at + 1].replace("\\", "/"), clips)
		quit()
		return
	var soldier := _soldier(clips, src + "character.fbx")
	var lum := _mask(soldier)
	var root := soldier.owner as Node3D
	root.set_meta("mask_luminance", lum)
	var ps := PackedScene.new()
	ps.pack(root)
	ResourceSaver.save(ps, OUT + "soldier_mixamo.scn", ResourceSaver.FLAG_COMPRESS)
	print("saved soldier_mixamo.scn")
	_rifle()
	quit()


func _load_fbx(path: String) -> Node:
	var doc := FBXDocument.new()
	var st := FBXState.new()
	if doc.append_from_file(path, st) != OK:
		printerr("cannot read ", path)
		return null
	return doc.generate_scene(st)


## The undressed base body (tank top and shorts) for layered outfits: the same skeleton and clips as the soldier, its own
## albedo (embedded in the Mixamo FBX) saved at 2048, no team mask and no rifle.
func _base_body(fbx: String, clips: Dictionary) -> void:
	var body := _soldier(clips, fbx)
	var mat := _source_material
	if mat != null and mat.albedo_texture != null:
		var img := mat.albedo_texture.get_image()
		img.resize(2048, 2048, Image.INTERPOLATE_LANCZOS)
		img.save_jpg(OUT + "soldier_base_body_albedo.jpg", 0.92)
		print("saved soldier_base_body_albedo.jpg")
	else:
		printerr("no embedded albedo in ", fbx)
	var ps := PackedScene.new()
	ps.pack(body.owner)
	ResourceSaver.save(ps, OUT + "soldier_base_body.scn", ResourceSaver.FLAG_COMPRESS)
	print("saved soldier_base_body.scn")


var _source_material: StandardMaterial3D


func _soldier(clips: Dictionary, fbx: String) -> MeshInstance3D:
	var root := _load_fbx(fbx) as Node3D
	root.name = "SoldierMixamo"
	var skel: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	mi.name = "Body"
	_source_material = mi.mesh.surface_get_material(0) as StandardMaterial3D
	for i in skel.get_bone_count():
		var r := skel.get_bone_rest(i)
		r.origin *= UNIT
		skel.set_bone_rest(i, r)
		skel.reset_bone_pose(i)
	var skin: Skin = mi.skin.duplicate()
	for i in skin.get_bind_count():
		var b := skin.get_bind_pose(i)
		b.origin *= UNIT
		skin.set_bind_pose(i, b)
	mi.skin = skin
	var arr := mi.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in pos.size():
		pos[i] *= UNIT
	arr[Mesh.ARRAY_VERTEX] = pos
	var mesh := ArrayMesh.new()
	var flags: int = mi.mesh.surface_get_format(0) & ~Mesh.ARRAY_FORMAT_VERTEX  # keep skin bone count flags
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	if arr[Mesh.ARRAY_TANGENT] == null:
		var st := SurfaceTool.new()
		st.create_from(mesh, 0)
		st.generate_tangents()
		mesh = st.commit()
	mesh.resource_name = "soldier_body"
	mi.mesh = mesh
	mi.set_surface_override_material(0, null)

	var player: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	for lib in player.get_animation_library_list():
		player.remove_animation_library(lib)
	var library := AnimationLibrary.new()
	for file in clips:
		var c := _load_fbx(src + file + ".fbx")
		if c == null:
			continue
		var ap: AnimationPlayer = c.find_children("*", "AnimationPlayer", true, false)[0]
		var a: Animation = ap.get_animation(ap.get_animation_list()[0]).duplicate(true)
		var info: Array = clips[file]
		_fix_clip(a, info[1])
		library.add_animation(info[0], a)
		print("%-24s %5.2f s  %-5s speed %.2f m/s move %s" % [info[0], a.length, "loop" if info[1] else "once", a.get_meta("speed"), a.get_meta("move")])
		c.free()
	player.add_animation_library("", library)
	for n in root.find_children("*", "", true, false):
		n.owner = root
	print("soldier: %d tris, %d clips" % [mesh.surface_get_array_index_len(0) / 3, library.get_animation_list().size()])
	return mi


func _add_clip(args: PackedStringArray) -> void:
	if args.size() < 3:
		printerr("usage: -- --add-clip <clip.fbx> <name> [once]")
		return
	var a := _clip(args[1].replace("\\", "/"), not args.has("once"))
	if a != null:
		_save_clips({args[2]: a})


func _add_clips(args: PackedStringArray) -> void:
	if args.size() < 3:
		printerr("usage: -- --add-clips <source dir> <manifest.json>")
		return
	var dir := args[1].replace("\\", "/").trim_suffix("/") + "/"
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(args[2].replace("\\", "/")))
	var clips := {}
	for e: Dictionary in entries:
		var a := _clip(dir + e.file + ".fbx", e.loop, e.get("slice", []), e.get("strip", false))
		if a == null:
			printerr("missing ", e.file)
			continue
		a.set_meta("unarmed", not e.get("armed", false))
		for n in [e.name] + e.get("alias", []):
			clips[n] = a
		print("%-20s %6.2f s  %-4s speed %.2f m/s move %s travel %.2f m" % [e.name, a.length, "loop" if e.loop else "once",
				a.get_meta("speed"), a.get_meta("move"), a.get_meta("travel", 0.0)])
	_save_clips(clips)


func _clip(path: String, loops: bool, slice := [], strip := false) -> Animation:
	var c := _load_fbx(path)
	if c == null:
		return null
	var ap: AnimationPlayer = c.find_children("*", "AnimationPlayer", true, false)[0]
	var a: Animation = ap.get_animation(ap.get_animation_list()[0]).duplicate(true)
	c.free()
	if slice.size() == 2:
		_slice(a, slice[0], minf(slice[1], a.length))
	_fix_clip(a, loops, strip)
	return a


## name -> Animation, added (or replaced) in both built scenes.
func _save_clips(clips: Dictionary) -> void:
	for file in ["soldier_mixamo.scn", "soldier_base_body.scn"]:
		var root := (load(OUT + file) as PackedScene).instantiate()
		var player: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
		var lib := player.get_animation_library("")
		for n in clips:
			if lib.has_animation(n):
				lib.remove_animation(n)
			lib.add_animation(n, clips[n])
		var ps := PackedScene.new()
		ps.pack(root)
		ResourceSaver.save(ps, OUT + file, ResourceSaver.FLAG_COMPRESS)
		root.free()
		print("%s: %d clips added, %d in all" % [file, clips.size(), lib.get_animation_list().size()])


## Keeps [from, to] of every track, shifted to start at 0, with keys sampled at both cuts.
func _slice(a: Animation, from: float, to: float) -> void:
	for t in a.get_track_count():
		var keep := []
		for k in a.track_get_key_count(t):
			var kt := a.track_get_key_time(t, k)
			if kt > from + 0.0005 and kt < to - 0.0005:
				keep.append([kt - from, a.track_get_key_value(t, k)])
		var head: Variant = _sample(a, t, from)
		var tail: Variant = _sample(a, t, to)
		while a.track_get_key_count(t) > 0:
			a.track_remove_key(t, 0)
		a.track_insert_key(t, 0.0, head)
		for kv in keep:
			a.track_insert_key(t, kv[0], kv[1])
		a.track_insert_key(t, to - from, tail)
	a.length = to - from


func _sample(a: Animation, t: int, time: float) -> Variant:
	match a.track_get_type(t):
		Animation.TYPE_POSITION_3D:
			return a.position_track_interpolate(t, time)
		Animation.TYPE_ROTATION_3D:
			return a.rotation_track_interpolate(t, time)
		Animation.TYPE_SCALE_3D:
			return a.scale_track_interpolate(t, time)
		Animation.TYPE_BLEND_SHAPE:
			return a.blend_shape_track_interpolate(t, time)
	return a.value_track_interpolate(t, time)


## Metres, and loops kept in place: the hips' straight-line travel over the clip is removed (the sway stays) and kept as
## the clip's speed and direction, so the sim's positions move the soldier and the playback rate can follow them.
## `strip` does the same to a one-shot (a launch, getting up) and also keeps the travel's length as the meta "travel".
func _fix_clip(a: Animation, loops: bool, strip := false) -> void:
	a.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
	a.set_meta("speed", 0.0)
	a.set_meta("move", Vector2.ZERO)
	for t in a.get_track_count():
		if a.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		var n := a.track_get_key_count(t)
		for k in n:
			a.track_set_key_value(t, k, a.track_get_key_value(t, k) * UNIT)
		if not str(a.track_get_path(t)).ends_with("mixamorig_Hips") or n < 2:
			continue
		var first: Vector3 = a.track_get_key_value(t, 0)
		var last: Vector3 = a.track_get_key_value(t, n - 1)
		var drift := Vector3(last.x - first.x, 0, last.z - first.z)
		var span := a.track_get_key_time(t, n - 1)
		if not (loops or strip) or span <= 0.0:
			continue
		for k in n:
			var f := a.track_get_key_time(t, k) / span
			a.track_set_key_value(t, k, a.track_get_key_value(t, k) - drift * f)
		if drift.length() > 0.05:
			a.set_meta("speed", drift.length() / span)
			# Mixamo faces +Z with its left on +X; the model turns it to face -Z: right = -x, back = -z.
			a.set_meta("move", Vector2(-drift.x, -drift.z).normalized())
			if strip:
				a.set_meta("travel", drift.length())


## Team mask in UV space: each triangle goes to the shirt (spine, shoulders, arms, the hips above the belt) or the trousers
## (legs, the hips below it, down to the boots) by the bones that move it; skin-coloured texels on the shirt stay untinted.
func _mask(mi: MeshInstance3D) -> Vector2:
	var skel := mi.get_parent() as Skeleton3D
	var arr := mi.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var per := bones.size() / pos.size()
	var ground := mi.mesh.get_aabb().position.y  # the rest pose is centred on the origin; the clips stand it on y = 0
	var region := {}
	for i in skel.get_bone_count():
		var nm := skel.get_bone_name(i)
		var r := 0
		if nm.contains("Spine") or nm.contains("Shoulder") or nm.ends_with("Arm"):
			r = 1
		elif nm.ends_with("UpLeg") or nm.ends_with("Leg"):
			r = 2
		elif nm.ends_with("Hips"):
			r = 3
		elif nm.contains("Neck") or nm.contains("Head") or nm.ends_with("headfront"):
			r = 4
		elif nm.contains("Hand"):
			r = 5
		region[i] = r
	var bind_bone := PackedInt32Array()
	for i in mi.skin.get_bind_count():
		var b := mi.skin.get_bind_bone(i)
		bind_bone.append(b if b >= 0 else skel.find_bone(mi.skin.get_bind_name(i)))
	# Upper-arm vertices (T-pose: the arms lie along x) give the armband its span from shoulder to elbow.
	var upper := {skel.find_bone("mixamorig_LeftArm"): 0, skel.find_bone("mixamorig_RightArm"): 1}
	var vupper := PackedInt32Array()
	vupper.resize(pos.size())
	var span := [Vector2(INF, -INF), Vector2(INF, -INF)]
	var vreg := PackedInt32Array()
	vreg.resize(pos.size())
	for v in pos.size():
		var acc := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
		var arm_w := [0.0, 0.0]
		for j in per:
			var bb: int = bind_bone[bones[v * per + j]]
			acc[region[bb]] += weights[v * per + j]
			if upper.has(bb):
				arm_w[upper[bb]] += weights[v * per + j]
		var best := 0
		for r in 6:
			if acc[r] > acc[best]:
				best = r
		if best == 3:
			best = 1 if pos[v].y - ground > BELT_Y else 2
		if pos[v].y - ground < BOOT_Y:
			best = 0
		vreg[v] = best
		vupper[v] = -1
		for s in 2:
			if arm_w[s] > 0.5:
				vupper[v] = s
				span[s] = Vector2(minf(span[s].x, absf(pos[v].x)), maxf(span[s].y, absf(pos[v].x)))
	# Each upper-arm shirt vertex's place along the arm (0 = shoulder, 1 = elbow), interpolated per texel for a clean edge.
	var vt := PackedFloat32Array()
	vt.resize(pos.size())
	for v in pos.size():
		vt[v] = -1.0
		if vupper[v] >= 0 and vreg[v] == 1:
			var sp: Vector2 = span[vupper[v]]
			vt[v] = (absf(pos[v].x) - sp.x) / maxf(sp.y - sp.x, 1e-4)
	var img := Image.create(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_RGBA8)
	var albedo := Image.load_from_file(ProjectSettings.globalize_path(ALBEDO))
	albedo.resize(MASK_SIZE, MASK_SIZE, Image.INTERPOLATE_BILINEAR)
	var covered := PackedByteArray()
	covered.resize(MASK_SIZE * MASK_SIZE)
	for t in range(0, idx.size(), 3):
		var a := idx[t]
		var b := idx[t + 1]
		var c := idx[t + 2]
		var r := vreg[a] if vreg[a] == vreg[b] or vreg[a] == vreg[c] else vreg[b]
		var bt := Vector3(vt[a], vt[b], vt[c])
		_raster(img, covered, uv[a] * MASK_SIZE, uv[b] * MASK_SIZE, uv[c] * MASK_SIZE, r, bt, albedo)
	# Grow the islands a few texels so bilinear filtering and mips do not pull untinted colour in at the seams.
	for pass_i in 4:
		var src_img := img.duplicate() as Image
		var src_cov := covered.duplicate()
		for y in MASK_SIZE:
			for x in MASK_SIZE:
				if src_cov[y * MASK_SIZE + x]:
					continue
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + o
					if q.x >= 0 and q.y >= 0 and q.x < MASK_SIZE and q.y < MASK_SIZE and src_cov[q.y * MASK_SIZE + q.x]:
						img.set_pixel(x, y, src_img.get_pixelv(q))
						covered[y * MASK_SIZE + x] = 1
						break
	img.save_png(OUT + "soldier_team_mask.png")
	# Mean linear luminance of each region, so the tint keeps the cloth's light and dark detail around the kit colour.
	var sums := [0.0, 0.0]
	var counts := [0, 0]
	for y in range(0, MASK_SIZE, 2):
		for x in range(0, MASK_SIZE, 2):
			var m := img.get_pixel(x, y)
			var l := albedo.get_pixel(x, y).srgb_to_linear().get_luminance()
			for ch in 2:
				if (m.r if ch == 0 else m.g) > 0.5:
					sums[ch] += l
					counts[ch] += 1
	var lum := Vector2(sums[0] / maxi(counts[0], 1), sums[1] / maxi(counts[1], 1))
	print("mask saved; mean linear luminance shirt %.4f trousers %.4f" % [lum.x, lum.y])
	return lum

const BELT_Y := 1.12
const BOOT_Y := 0.17
## The armband: this stretch of the upper arm, from the shoulder (0) to the elbow (1).
const BAND_T := Vector2(0.38, 0.62)


## Skin weight of a baked texel: warm hue, saturated and bright enough (not hair, brows, eye whites, black gloves).
static func _skin(a: Color) -> float:
	var hue := 1.0 if a.h < 0.1 or a.h > 0.95 else clampf((0.13 - a.h) / 0.03, 0.0, 1.0)
	return hue * smoothstep(0.14, 0.24, a.s) * smoothstep(0.34, 0.48, a.v)


## `bt` = the three vertices' places along the upper arm (-1 off it); the armband covers the texels whose interpolated
## place falls in BAND_T.
func _raster(img: Image, covered: PackedByteArray, p0: Vector2, p1: Vector2, p2: Vector2, r: int, bt: Vector3, albedo: Image) -> void:
	var lo := Vector2i(floori(minf(p0.x, minf(p1.x, p2.x))), floori(minf(p0.y, minf(p1.y, p2.y))))
	var hi := Vector2i(ceili(maxf(p0.x, maxf(p1.x, p2.x))), ceili(maxf(p0.y, maxf(p1.y, p2.y))))
	lo = lo.clamp(Vector2i.ZERO, Vector2i(MASK_SIZE - 1, MASK_SIZE - 1))
	hi = hi.clamp(Vector2i.ZERO, Vector2i(MASK_SIZE - 1, MASK_SIZE - 1))
	var den := (p1.y - p2.y) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.y - p2.y)
	if absf(den) < 1e-9:
		return
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var w0 := ((p1.y - p2.y) * (p.x - p2.x) + (p2.x - p1.x) * (p.y - p2.y)) / den
			var w1 := ((p2.y - p0.y) * (p.x - p2.x) + (p0.x - p2.x) * (p.y - p2.y)) / den
			if w0 < -0.02 or w1 < -0.02 or w0 + w1 > 1.02:
				continue
			covered[y * MASK_SIZE + x] = 1
			var col := Color(0, 0, 0, 0)
			var a := albedo.get_pixel(x, y)
			var sk := _skin(a) if r == 1 or r == 4 or r == 5 else 0.0
			if r == 2:
				col = Color(0, 1, 0, 0)
			elif r == 1 and sk < 0.5:   # skin at the collar and cuffs stays skin
				var t := bt.x * w0 + bt.y * w1 + bt.z * (1.0 - w0 - w1)
				var band := minf(bt.x, minf(bt.y, bt.z)) >= 0.0 and t > BAND_T.x and t < BAND_T.y
				col = Color(1, 0, 0, 1.0 if band else 0.0)
			col.b = sk
			img.set_pixel(x, y, col)


func _rifle() -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(src + "m4.glb", st) != OK:
		printerr("cannot read m4.glb")
		return
	var scene := doc.generate_scene(st)
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var mat := mi.mesh.surface_get_material(0) as BaseMaterial3D
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(RIFLE_OUT))
	var save := func(tex: Texture2D, size: int, file: String) -> void:
		var im := tex.get_image()
		if im.is_compressed():
			im.decompress()
		im.resize(size, size, Image.INTERPOLATE_LANCZOS)
		if file.ends_with(".jpg"):
			im.convert(Image.FORMAT_RGB8)
			im.save_jpg(RIFLE_OUT + file, 0.9)
		else:
			im.save_png(RIFLE_OUT + file)
	save.call(mat.albedo_texture, 2048, "m4_albedo.jpg")
	save.call(mat.normal_texture, 2048, "m4_normal.jpg")
	save.call(mat.metallic_texture, 1024, "m4_metal_rough.png")
	var arr := mi.mesh.surface_get_arrays(0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if arr[Mesh.ARRAY_TANGENT] == null:
		var stool := SurfaceTool.new()
		stool.create_from(mesh, 0)
		stool.generate_tangents()
		mesh = stool.commit()
	mesh.resource_name = "m4"
	ResourceSaver.save(mesh, RIFLE_OUT + "m4.res", ResourceSaver.FLAG_COMPRESS)
	print("saved m4.res (%d tris, aabb %s)" % [mesh.surface_get_array_index_len(0) / 3, mesh.get_aabb()])
	scene.free()
