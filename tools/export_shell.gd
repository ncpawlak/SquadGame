extends SceneTree
## Cuts a garment-shaped shell out of the base body (T-pose, the body's own coordinates and UVs), pushes it out along
## the normals, and writes it as a GLB for Meshy's Texture tool. Because the shell comes from the body itself, the
## textured result fits exactly and can take the body's skin weights.
##
##   godot --headless --path . --script res://tools/export_shell.gd -- <out.glb> [cut] [offset=<metres>]
##
## tee: torso from just above the hips up to a crew neckline round the neck, sleeves to about mid upper arm.
## tank: torso only (no sleeves, shoulders cut inside the deltoid). long: sleeves to the wrist.
## pants: waist (the fitted trousers' waistband line) to the ankles. helmet: the cranium above the brow and ears, like
## a high-cut helmet. wristband / guard: a band round the wrist / the forearm from below the elbow to the wrist, both
## arms. glove: both hands, fingers and a short cuff over the wrist.
## Each cut has its own default offset (CUT_OFFSET): the layers stack in order skin < glove < shirt < pants waistband
## under a tucked-out shirt hem < wristband < guard, and the helmet stands off the scalp like a padded shell.

const BODY := "res://assets/characters/soldier/soldier_base_body.scn"
const BODY_ALBEDO := "res://assets/characters/soldier/soldier_base_body_albedo.jpg"
## Undershirt texels: bright and grey (as fit_garment.gd's collar hiding).
const UNDERSHIRT_V := 0.62
const UNDERSHIRT_S := 0.2
## The collar ring round the neck axis and its highest point above the Neck joint (body units).
const COLLAR_R := 0.088
const COLLAR_TOP := 0.05
const CUT_OFFSET := {"tee": 0.006, "tank": 0.006, "long": 0.006, "pants": 0.009, "helmet": 0.022,
		"wristband": 0.010, "guard": 0.013, "glove": 0.003, "headset": 0.0, "headset_neck": 0.0}
const Extras := preload("res://tools/shell_extras.gd")
## Helmet UVs: the dome's body UVs are scaled into the left of the texture, the hardware (shell_extras.gd) packed to the
## right of this, as large as they fit.
const HELMET_UV_SPLIT := 0.6
## Trousers: waist above the Hips joint (fit_garment.gd's WAIST_ABOVE_HIPS) and hem above the ankle joint.
const PANTS_WAIST := 0.10
const PANTS_HEM := 0.03
## Helmet rim height above the Head joint at the back of the skull and at the brow (body units, metres).
const HELMET_BACK := 0.075
const HELMET_BROW := 0.155
## Ear cutaway: centre z and half-width where the rim is fully lifted, and the lift.
const HELMET_EAR := Vector2(-0.05, 0.035)
const HELMET_EAR_LIFT := 0.045
## Along the arm chain (1 = elbow, 2 = wrist joint, past 2 = the hand): each arm-band cut's start and end.
const ARM_BANDS := {"wristband": Vector2(1.78, 1.97), "guard": Vector2(1.22, 1.97), "glove": Vector2(1.86, 99.0)}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: export_shell.gd -- <out.glb> [%s] [offset=<metres>]" % "|".join(CUT_OFFSET.keys()))
		quit(1)
		return
	var out_path: String = args[0]
	var cut := "tee"
	var offset := -1.0
	for a in args.slice(1):
		if a.begins_with("offset="):
			offset = float(a.substr(7))
		else:
			cut = a
	if not CUT_OFFSET.has(cut):
		push_error("unknown cut %s: one of %s" % [cut, CUT_OFFSET.keys()])
		quit(1)
		return
	if offset < 0.0:
		offset = CUT_OFFSET[cut]
	var body := (load(BODY) as PackedScene).instantiate()
	var sk: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = sk.find_children("*", "MeshInstance3D", false, false)[0]
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var per := bones.size() / v.size()
	var skin: Skin = mi.skin
	var bind_name := {}
	for i in skin.get_bind_count():
		bind_name[i] = sk.get_bone_name(skin.get_bind_bone(i))

	var bone := func(nm: String) -> Vector3:
		return sk.get_bone_global_rest(sk.find_bone("mixamorig_" + nm)).origin
	var hem_y: float = bone.call("Hips").y + 0.04
	var neck: Vector3 = bone.call("Neck")
	var neck_y := neck.y - 0.005
	# Crew neckline: above neck_y only what stands further than COLLAR_R from the neck axis (the trapezius slope up to the
	# neck, which a single height cut leaves bare), and never higher than COLLAR_TOP.
	var collar := func(p: Vector3) -> bool:
		return p.y < neck_y or (Vector2(p.x - neck.x, p.z - neck.z).length() > COLLAR_R and p.y < neck.y + COLLAR_TOP)
	var sleeve_t := {"tee": 0.5, "tank": -0.35, "long": 1.85}.get(cut, 0.5) as float
	# The body's baked white undershirt must never show past the shirt: keep wherever it is painted (torso, upper arm).
	var albedo := Image.load_from_file(ProjectSettings.globalize_path(BODY_ALBEDO))
	var undershirt := func(i: int) -> bool:
		var c := albedo.get_pixel(clampi(int(uv[i].x * albedo.get_width()), 0, albedo.get_width() - 1),
				clampi(int(uv[i].y * albedo.get_height()), 0, albedo.get_height() - 1))
		return c.v > UNDERSHIRT_V and c.s < UNDERSHIRT_S

	var keep := PackedByteArray()
	keep.resize(v.size())
	var kept := 0
	var head_j: Vector3 = bone.call("Head")
	var head_z := Vector2(INF, -INF)
	for p in v:
		if p.y > head_j.y + HELMET_BACK:
			head_z = Vector2(minf(head_z.x, p.z), maxf(head_z.y, p.z))
	var waist_y: float = bone.call("Hips").y + PANTS_WAIST
	var ankle_y: float = bone.call("LeftFoot").y + PANTS_HEM
	for i in v.size():
		var arm := 0.0
		var leg := 0.0
		var foot := 0.0
		var head := 0.0
		var side := 0
		for k in per:
			var w := wts[i * per + k]
			var nm: String = bind_name.get(bones[i * per + k], "")
			if (nm.contains("Arm") or nm.contains("Hand")) and not nm.contains("Shoulder"):
				arm += w
				side = 1 if nm.contains("Left") else -1
			elif nm.contains("Leg") or nm.contains("Foot") or nm.contains("Toe"):
				leg += w
				if nm.contains("Foot") or nm.contains("Toe"):
					foot += w
			elif nm.contains("Head"):
				head += w
		var p := v[i]
		var ok := false
		var on_arm := arm > 0.4 or (absf(p.x) > 0.12 and p.y > hem_y + 0.25)
		var t := 0.0
		if on_arm:
			var s := "Left" if (side if side != 0 else (1 if p.x > 0.0 else -1)) > 0 else "Right"
			var sh: Vector3 = bone.call(s + "Arm")
			var el: Vector3 = bone.call(s + "ForeArm")
			var wr: Vector3 = bone.call(s + "Hand")
			t = (p - sh).dot(el - sh) / (el - sh).length_squared()
			if t > 1.0:
				t = 1.0 + (p - el).dot(wr - el) / (wr - el).length_squared()
		if cut == "pants":
			ok = not on_arm and p.y < waist_y and p.y > ankle_y and foot < 0.3
		elif cut.begins_with("headset"):
			ok = false
		elif cut == "helmet":
			var f := clampf(inverse_lerp(head_z.x, head_z.y, p.z), 0.0, 1.0)
			# High-cut: the rim arches over the ears (their tops sit about Head+0.13 at z -0.05).
			var ear := 1.0 - smoothstep(HELMET_EAR.y, HELMET_EAR.y + 0.03, absf(p.z - HELMET_EAR.x))
			ok = head > 0.5 and p.y > head_j.y + lerpf(HELMET_BACK, HELMET_BROW, f) + HELMET_EAR_LIFT * ear
		elif ARM_BANDS.has(cut):
			var band: Vector2 = ARM_BANDS[cut]
			ok = on_arm and t > band.x and t < band.y
		elif on_arm:
			ok = t < sleeve_t and collar.call(p) or t < 1.0 and cut != "tank" and undershirt.call(i)
		else:
			ok = p.y > hem_y and leg < 0.3 and head < 0.3 and (collar.call(p) or undershirt.call(i))
		keep[i] = 1 if ok else 0

	var remap := PackedInt32Array()
	remap.resize(v.size())
	remap.fill(-1)
	var ov := PackedVector3Array()
	var on := PackedVector3Array()
	var ouv := PackedVector2Array()
	var oi := PackedInt32Array()
	for t in idx.size() / 3:
		var a := idx[t * 3]
		var b := idx[t * 3 + 1]
		var c := idx[t * 3 + 2]
		if keep[a] == 0 or keep[b] == 0 or keep[c] == 0:
			continue
		for j in [a, b, c]:
			if remap[j] < 0:
				remap[j] = ov.size()
				ov.append(v[j] + n[j] * offset)
				on.append(n[j])
				ouv.append(uv[j])
			oi.append(remap[j])
	kept = ov.size()
	if cut == "helmet" or cut.begins_with("headset"):
		var hn := PackedFloat32Array()
		hn.resize(v.size())
		for i in v.size():
			for k in per:
				var nm: String = bind_name.get(bones[i * per + k], "")
				if nm.contains("Head") or nm.contains("Neck"):
					hn[i] += wts[i * per + k]
		var ex := Extras.new(v, n, idx, hn, head_j)
		var rim := func(z: float) -> float:
			var f := clampf(inverse_lerp(head_z.x, head_z.y, z), 0.0, 1.0)
			var ear := 1.0 - smoothstep(HELMET_EAR.y, HELMET_EAR.y + 0.03, absf(z - HELMET_EAR.x))
			return head_j.y + lerpf(HELMET_BACK, HELMET_BROW, f) + HELMET_EAR_LIFT * ear
		if cut == "helmet":
			var pieces := ex.helmet(rim)
			ex.build(pieces, _pack_helmet_uv(ov, ouv, oi, pieces))
		else:
			ex.headset(rim if cut == "headset" else null)
		var base := ov.size()
		ov.append_array(ex.v)
		on.append_array(ex.n)
		ouv.append_array(ex.uv)
		for i in ex.idx:
			oi.append(base + i)
		print("%s hardware: %d verts, %d tris" % [cut, ex.v.size(), ex.idx.size() / 3])

	var out_arr := []
	out_arr.resize(Mesh.ARRAY_MAX)
	out_arr[Mesh.ARRAY_VERTEX] = ov
	out_arr[Mesh.ARRAY_NORMAL] = on
	out_arr[Mesh.ARRAY_TEX_UV] = ouv
	out_arr[Mesh.ARRAY_INDEX] = oi
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.85, 0.85)
	m.surface_set_material(0, mat)
	var root := Node3D.new()
	root.name = "shell_" + cut
	var smi := MeshInstance3D.new()
	smi.name = "Shell"
	smi.mesh = m
	root.add_child(smi)
	smi.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, out_path)
	var bb := m.get_aabb()
	print("shell %s: %d verts, %d tris, size %s, offset %.3f -> %s (%s)" % [
			cut, kept, oi.size() / 3, bb.size, offset, out_path, error_string(err)])
	root.free()
	body.free()
	quit(0 if err == OK else 1)


## Scales the dome's UVs (in place) into the left HELMET_UV_SPLIT of the texture, keeping their proportions, and packs
## the hardware pieces (their webbing width across, path length along) in columns to the right at the same texel
## density, shrunk if they would not fit. Returns each piece's UV rect.
func _pack_helmet_uv(ov: PackedVector3Array, ouv: PackedVector2Array, oi: PackedInt32Array, pieces: Array) -> Array:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for t in ouv:
		lo = lo.min(t)
		hi = hi.max(t)
	var k := minf(HELMET_UV_SPLIT / (hi.x - lo.x), 1.0 / (hi.y - lo.y))
	for i in ouv.size():
		ouv[i] = (ouv[i] - lo) * k
	var a3 := 0.0
	var a2 := 0.0
	for t in oi.size() / 3:
		var p := ov[oi[t * 3]]
		a3 += (ov[oi[t * 3 + 1]] - p).cross(ov[oi[t * 3 + 2]] - p).length()
		var q := ouv[oi[t * 3]]
		var e1 := ouv[oi[t * 3 + 1]] - q
		var e2 := ouv[oi[t * 3 + 2]] - q
		a2 += absf(e1.x * e2.y - e1.y * e2.x)
	var density := sqrt(a2 / a3) if a3 > 0.0 else 2.0
	var order := range(pieces.size())
	order.sort_custom(func(x, y): return Extras.length(pieces[x][1]) > Extras.length(pieces[y][1]))
	# Webbing and buckles carry the fine detail: as large as fits, never below the dome's density.
	var scale := maxf(density, 30.0)
	const GAP := 0.008
	while true:
		var rects := []
		rects.resize(pieces.size())
		var x := HELMET_UV_SPLIT + GAP
		var y := 0.0
		var col := 0.0
		var ok := true
		for i in order:
			var sz := Vector2(float(pieces[i][2]) * scale, Extras.length(pieces[i][1]) * scale)
			if y + sz.y > 1.0:
				x += col + GAP
				y = 0.0
				col = 0.0
			if x + sz.x > 1.0 or sz.y > 1.0:
				ok = false
				break
			rects[i] = Rect2(Vector2(x, y), sz)
			y += sz.y + GAP
			col = maxf(col, sz.x)
		if ok:
			print("helmet UVs: dome %.2f UV/m, hardware at %.2f UV/m" % [density, scale])
			return rects
		scale *= 0.95
	return []
