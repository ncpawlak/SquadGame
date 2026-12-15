class_name CombineRecruitLook
extends RefCounted
## A Combine recruit's look on the base body (GltfSoldierModel.base_body): the kit's fitted long-sleeve combat shirt,
## pants and boots, the fitted helmet and headset, a random 3D head (the body's skin matched to its face), facial hair (or none),
## and scalp hair (a buzz cut or a crop, or bald) in a random natural hair colour that the
## facial hair shares. Rolled from a seed, so a facility's recruits always look the same.

const HEADS := ["head_h1", "head_h2", "head_h3", "head_h4", "head_h5", "head_h6", "head_h7", "head_h8"]
## The kit's fitted (formed) combat shirt with long sleeves, pants, boots, helmet and headset.
const GEAR := ["shirt_combat_torso", "shirt_combat_sleeve_long_L", "shirt_combat_sleeve_long_R", "pants_multicam",
		"boots_coyote", "helmet_shell", "headset_shell"]
## "" = clean shaven (listed twice: most recruits are young).
const BEARDS := ["", "", "beard_stubble", "beard_short", "beard_goatee", "beard_mustache", "beard_boxed", "beard_full"]
## Scalp hair density: 0 = shaved bald; buzz cuts show the scalp through, crops cover it.
const SCALP := [0.0, 0.55, 0.7, 0.85, 0.95, 0.95]
const BUZZ_SHADER := preload("res://scripts/fps/combine/buzz_cut.gdshader")
## Hairline height above the nose tip (head mesh units = metres on the model): at the forehead, above the ears and at
## the nape; FADE is the soft edge.
const HAIRLINE_FRONT := 0.085
const HAIRLINE_EAR := 0.055
const HAIRLINE_NAPE := -0.01
const FADE := 0.012
const SHELL_OFF := 0.0015

## Head mesh -> its buzz-cut shell (shared by every recruit with that head).
static var _shells := {}
## Head part id -> body skin_ratio matching that face (skin_ratio_for); "" -> the body's mean arm skin.
static var _skin := {}


## Dresses `m` (a base-body GltfSoldierModel) from `seed_value`. Returns what was rolled
## {head, beard, hair: Color, scalp: density}.
static func dress(m: GltfSoldierModel, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var look := {
		"head": HEADS[rng.randi() % HEADS.size()],
		"beard": BEARDS[rng.randi() % BEARDS.size()],
		"hair": Look.HAIR[rng.randi() % Look.HAIR.size()] as Color,
		"scalp": SCALP[rng.randi() % SCALP.size()] as float,
	}
	var l := SoldierLoadout.new()
	for p in GEAR:
		l.equip(p)
	l.equip(look["head"])
	if look["beard"] != "":
		l.equip(look["beard"])
	m.set_loadout(l)
	# The head's stored skin_ratio samples its shadowed neck, which leaves the bare skin (hands, neck) darker than the
	# face on darker heads; match it to the whole face instead.
	var body_mat := m.body_instance().material_override as ShaderMaterial
	if body_mat != null:
		body_mat.set_shader_parameter("skin_ratio", skin_ratio_for(look["head"]))
	m.set_hair(look["hair"])
	if look["scalp"] > 0.0:
		add_scalp_hair(m, look["hair"], look["scalp"])
	return look


## The body skin_ratio (linear, per channel) that brings the base body's arm skin to `head_id`'s face skin: the mean
## skin texel of the head's front half over the mean of the body's arms (saturated, not-too-dark texels only).
static func skin_ratio_for(head_id: String) -> Vector3:
	if _skin.has(head_id):
		return _skin[head_id]
	if not _skin.has(""):
		var body := (load(GltfSoldierModel.BASE_SCENE_PATH) as PackedScene).instantiate()
		var mi: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
		var a := mi.mesh.surface_get_arrays(0)
		var bv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var reach := mi.mesh.get_aabb().size.x * 0.22
		_skin[""] = _mean_skin((load(GltfSoldierModel.BASE_ALBEDO_PATH) as Texture2D).get_image(),
				a[Mesh.ARRAY_TEX_UV], func(i: int) -> bool: return absf(bv[i].x) > reach)
		body.free()
	var p := PartCatalog.get_part(StringName(head_id))
	var ha := p.mesh.surface_get_arrays(0)
	var hv: PackedVector3Array = ha[Mesh.ARRAY_VERTEX]
	var face := _mean_skin(p.albedo.get_image(), ha[Mesh.ARRAY_TEX_UV], func(i: int) -> bool: return hv[i].z > 0.0)
	var arm: Vector3 = _skin[""]
	_skin[head_id] = Vector3(face.x / arm.x, face.y / arm.y, face.z / arm.z)
	return _skin[head_id]


static func _mean_skin(img: Image, uvs: PackedVector2Array, pick: Callable) -> Vector3:
	if img.is_compressed():
		img.decompress()
	var sum := Vector3.ZERO
	var k := 0
	for i in uvs.size():
		if not pick.call(i):
			continue
		var c := img.get_pixel(clampi(int(uvs[i].x * img.get_width()), 0, img.get_width() - 1),
				clampi(int(uvs[i].y * img.get_height()), 0, img.get_height() - 1))
		if c.get_luminance() < 0.15 or c.s < 0.15:
			continue
		c = c.srgb_to_linear()
		sum += Vector3(c.r, c.g, c.b)
		k += 1
	return sum / maxi(k, 1)


## Puts a buzz-cut shell over `m`'s worn head (skinned like it), in `color` at `density`. Returns it, or null when he
## wears no head part.
static func add_scalp_hair(m: GltfSoldierModel, color: Color, density: float) -> MeshInstance3D:
	for head in m.worn_instances():
		var p := PartCatalog.get_part(StringName(head.name))
		if p == null or not "head" in p.tags or not head.mesh is ArrayMesh:
			continue
		var hair := MeshInstance3D.new()
		hair.name = "ScalpHair"
		hair.mesh = shell_for(head.mesh)
		hair.skin = head.skin
		hair.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = BUZZ_SHADER
		mat.set_shader_parameter("density", density)
		hair.material_override = mat
		head.get_parent().add_child(hair)
		hair.skeleton = hair.get_path_to(head.get_node(head.skeleton))
		hair.set_instance_shader_parameter(&"hair_col", color)
		return hair
	return null


## The scalp shell of a head mesh: its vertices pushed out along their normals, COLOR.r the hair coverage (scalp())
## and only the triangles that have some.
static func shell_for(mesh: ArrayMesh) -> ArrayMesh:
	if _shells.has(mesh):
		return _shells[mesh]
	var a := mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var cov := scalp(pos)
	var cols := PackedColorArray()
	cols.resize(pos.size())
	var out := pos.duplicate()
	for i in pos.size():
		cols[i] = Color(cov[i], 0, 0, 1)
		out[i] += nrm[i] * SHELL_OFF
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		if cov[idx[t]] > 0.0 or cov[idx[t + 1]] > 0.0 or cov[idx[t + 2]] > 0.0:
			keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
	a[Mesh.ARRAY_VERTEX] = out
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = keep
	var shell := ArrayMesh.new()
	shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	_shells[mesh] = shell
	return shell


## Hair coverage (0..1) per head vertex (head faces +Z, up +Y): above a hairline that runs from the forehead
## (HAIRLINE_FRONT over the nose tip) over the ears (HAIRLINE_EAR) down to the nape (HAIRLINE_NAPE), soft over FADE.
static func scalp(pos: PackedVector3Array) -> PackedFloat32Array:
	var nose := pos[0]
	var back := pos[0].z
	var half := 0.0
	for v in pos:
		if v.z > nose.z:
			nose = v
		back = minf(back, v.z)
		half = maxf(half, absf(v.x))
	var out := PackedFloat32Array()
	out.resize(pos.size())
	for i in pos.size():
		var v := pos[i]
		var t := inverse_lerp(back, nose.z, v.z)              # 0 back, 1 nose
		var thr := lerpf(HAIRLINE_NAPE, HAIRLINE_FRONT, smoothstep(0.3, 0.85, t))
		# Clear the ears: the sides between the back and the face keep their hairline above them.
		var ear := smoothstep(0.6, 0.8, absf(v.x) / half) * (1.0 - absf(t - 0.5) / 0.3 if absf(t - 0.5) < 0.3 else 0.0)
		thr = maxf(thr, lerpf(thr, HAIRLINE_EAR, clampf(ear * 1.5, 0.0, 1.0)))
		out[i] = smoothstep(nose.y + thr, nose.y + thr + FADE, v.y)
	return out
