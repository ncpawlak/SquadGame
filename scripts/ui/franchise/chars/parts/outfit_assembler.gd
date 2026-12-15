class_name OutfitAssembler
extends RefCounted
## Turns a SoldierLoadout into meshes on a base-body skeleton:
##   1. resolve: drop parts whose requires fail, or whose slot a drawn part hides (on its layer or above; see SoldierPart)
##   2. tucks: an outer part's "tuck" meta swaps in another drawn part's tucked shape (trousers inside boots), and its
##      "tuck_hide" drops the extra skin that shape then covers; a part's own "under" meta ({other part id: its vertices
##      pulled inside that one}) is applied for each such part drawn (a head squeezed inside a helmet), deltas summed
##   3. the body without every triangle a drawn part covers ("hide_body"), so skin never pokes through
##   4. one MeshInstance3D per drawn part (named by its id) skinned to the body's Skin
## Everything built is shared: tucked meshes per (part, tucker), materials per part, and covered bodies per (body mesh,
## set of drawn parts), so soldiers in the same loadout cost one copy.

const CULL_MARGIN := 1.0

static var _bodies := {}
static var _tucked := {}
static var _materials := {}


## The parts of `loadout` that are drawn, sorted by id.
static func resolve(loadout: SoldierLoadout) -> Array[SoldierPart]:
	var worn: Array[SoldierPart] = []
	for id in loadout.part_ids():
		var p := PartCatalog.get_part(id)
		if p == null:
			push_warning("loadout names unknown part %s" % id)
		else:
			worn.append(p)
	var drawn: Array[SoldierPart] = []
	for p in worn:
		if _hidden(p, worn) or not _requirements_met(p, loadout):
			continue
		drawn.append(p)
	return drawn


static func _hidden(p: SoldierPart, worn: Array[SoldierPart]) -> bool:
	for h in worn:
		if h == p or h.layer < p.layer:
			continue
		for s in p.slots:
			if s in h.hides_slots:
				return true
	return false


static func _requirements_met(p: SoldierPart, loadout: SoldierLoadout) -> bool:
	for slot in p.requires:
		var tag: String = p.requires[slot]
		var other := PartCatalog.get_part(loadout.part_in(StringName(slot)))
		if tag == "":
			if other != null:
				return false
		elif other == null or not tag in other.tags:
			return false
	return true


## Dresses `body` (a base-body MeshInstance3D under `skel`, drawing `base_mesh`) in `loadout`: sets the body's covered
## mesh and returns the part instances it added under the skeleton.
static func dress(skel: Skeleton3D, body: MeshInstance3D, base_mesh: ArrayMesh, loadout: SoldierLoadout) -> Array[MeshInstance3D]:
	var drawn := resolve(loadout)
	var ids := PackedStringArray()
	for p in drawn:
		ids.append(p.id)
	var hide := {}
	var tuck := {}    # part id (String) -> the part tucking it
	for p in drawn:
		for t in p.mesh.get_meta("hide_body", PackedInt32Array()):
			hide[t] = true
		var tk: Dictionary = p.mesh.get_meta("tuck", {})
		for other in tk:
			if String(other) in ids:
				tuck[String(other)] = p
		var th: Dictionary = p.mesh.get_meta("tuck_hide", {})
		for other in th:
			if String(other) in ids:
				for t in th[other]:
					hide[t] = true
	var out: Array[MeshInstance3D] = []
	var face := loadout.part_in(&"face")
	for p in drawn:
		var mesh := p.mesh
		var variant := ""
		if p.mesh.has_meta("per_face"):
			var per: Dictionary = p.mesh.get_meta("per_face")
			if not per.has(String(face)):
				continue
			mesh = per[String(face)]
			variant = String(face)
		var mi := MeshInstance3D.new()
		mi.name = String(p.id)
		mi.mesh = _tucked_mesh(p, tuck[String(p.id)]) if tuck.has(String(p.id)) else _under_mesh(p, ids, mesh, variant)
		mi.skin = body.skin
		skel.add_child(mi)
		mi.skeleton = mi.get_path_to(skel)
		mi.material_override = _material(p, mesh, variant)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Skinned part AABBs come out too tight in a posed rig, so close cameras
		# (pilot, kill cam) culled helmets/vests while the body still drew.
		mi.extra_cull_margin = CULL_MARGIN
		out.append(mi)
	body.extra_cull_margin = CULL_MARGIN
	body.mesh = _covered_body(base_mesh, ",".join(ids), hide)
	return out


static func _covered_body(base: ArrayMesh, key: String, hide: Dictionary) -> ArrayMesh:
	if hide.is_empty():
		return base
	var k := "%d|%s" % [base.get_instance_id(), key]
	if _bodies.has(k):
		return _bodies[k]
	var a := base.surface_get_arrays(0)
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for t in idx.size() / 3:
		if not hide.has(t):
			keep.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
	a[Mesh.ARRAY_INDEX] = keep
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			base.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	_bodies[k] = m
	return m


## `p` with its vertices moved by `by` worn over it.
static func _tucked_mesh(p: SoldierPart, by: SoldierPart) -> ArrayMesh:
	var k := "%s|%s" % [p.id, by.id]
	if _tucked.has(k):
		return _tucked[k]
	var pos: PackedVector3Array = (by.mesh.get_meta("tuck") as Dictionary)[String(p.id)]
	var a := p.mesh.surface_get_arrays(0)
	if (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != pos.size():
		push_warning("tuck of %s by %s does not match its mesh; refit %s" % [p.id, by.id, by.id])
		return p.mesh
	a[Mesh.ARRAY_VERTEX] = pos
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			p.mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	for meta in p.mesh.get_meta_list():
		m.set_meta(meta, p.mesh.get_meta(meta))
	_tucked[k] = m
	return m


## `mesh` (default `p`'s own; a "per_face" part's mesh for the worn head, named by `variant`) pulled inside the drawn
## parts its "under" meta names (each one's offsets added), or that mesh unchanged.
static func _under_mesh(p: SoldierPart, ids: PackedStringArray, mesh: ArrayMesh = null, variant := "") -> ArrayMesh:
	if mesh == null:
		mesh = p.mesh
	var under: Dictionary = mesh.get_meta("under", {})
	var by := PackedStringArray()
	for other in under:
		if String(other) in ids:
			by.append(String(other))
	if by.is_empty():
		return mesh
	by.sort()
	var k := "%s|%s|under|%s" % [p.id, variant, ",".join(by)]
	if _tucked.has(k):
		return _tucked[k]
	var a := mesh.surface_get_arrays(0)
	var base: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var pos := base.duplicate()
	for other in by:
		var u: PackedVector3Array = under[other]
		if u.size() != base.size():
			push_warning("under %s of %s does not match its mesh; refit %s" % [other, p.id, p.id])
			continue
		for i in pos.size():
			pos[i] += u[i] - base[i]
	a[Mesh.ARRAY_VERTEX] = pos
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	for meta in mesh.get_meta_list():
		m.set_meta(meta, mesh.get_meta(meta))
	_tucked[k] = m
	return m


## `p`'s material. A facial-hair part (its mesh has a "mask" meta: that head's mask texture) gets beard.gdshader on its
## style's channels ("chan" meta), one per (part, head) variant.
static func _material(p: SoldierPart, mesh: ArrayMesh = null, variant := "") -> Material:
	var key := "%s|%s" % [p.id, variant]
	if _materials.has(key):
		return _materials[key]
	if mesh != null and mesh.has_meta("mask"):
		var bm := ShaderMaterial.new()
		bm.shader = BEARD_SHADER
		bm.set_shader_parameter("mask_tex", load(String(mesh.get_meta("mask"))))
		bm.set_shader_parameter("chan", p.mesh.get_meta("chan", Vector3(1, 0, 0)))
		bm.set_shader_parameter("density", p.mesh.get_meta("density", 1.0))
		_materials[key] = bm
		return bm
	var role := p.tint_role()
	var mask := tint_mask(p) if TINT.has(role) else null
	var mat: Material
	if mask == null:
		var sm := StandardMaterial3D.new()
		sm.albedo_texture = p.albedo
		if p.normal != null:
			sm.normal_enabled = true
			sm.normal_texture = p.normal
		sm.roughness = 0.85
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED    # the inside shows through the openings
		mat = sm
	else:
		var sh := ShaderMaterial.new()
		sh.shader = TINT_SHADER
		sh.set_shader_parameter("albedo_tex", p.albedo)
		sh.set_shader_parameter("normal_tex", p.normal)
		sh.set_shader_parameter("use_normal", p.normal != null)
		sh.set_shader_parameter("mask_tex", mask)
		sh.set_shader_parameter("mean_lum", mean_luminance(p, mask))
		sh.set_shader_parameter("detail", TINT[role].detail)
		sh.set_shader_parameter("strength", TINT[role].strength)
		mat = sh
	_materials[key] = mat
	return mat


const BEARD_SHADER := preload("res://scripts/ui/franchise/chars/parts/beard.gdshader")
const TINT_SHADER := preload("res://scripts/ui/franchise/chars/parts/part_tint.gdshader")
## Per tint role, how the team colour is dyed in (part_tint.gdshader): `detail` = how hard the cloth's own light and dark
## is pushed (>1 deepens the folds of a near-flat panel), `strength` = how much of the bake it covers (the camo's specks
## less, so they stay a camo tone instead of confetti).
const TINT := {
	"main": {"detail": 1.5, "strength": 0.8},
	"base": {"detail": 1.0, "strength": 0.6},
}


## Where tools/build_tint_masks.gd writes the mask for an albedo: `legs/pants_multicam_albedo.jpg` ->
## `legs/pants_multicam_tint.png`.
static func mask_path(albedo_path: String) -> String:
	return albedo_path.get_basename().trim_suffix("_albedo") + "_tint.png"


## `p`'s tint mask, or null when it has none (the part then wears its bake whatever the team).
static func tint_mask(p: SoldierPart) -> Texture2D:
	if p.albedo == null or p.albedo.resource_path.is_empty():
		return null
	var path := mask_path(p.albedo.resource_path)
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


## Mean linear luminance of `p`'s albedo where its mesh samples it (at the vertices' UVs, so unused atlas space
## doesn't count), weighted by `mask` when given, for part_tint.gdshader's shading.
static func mean_luminance(p: SoldierPart, mask: Texture2D = null) -> float:
	var img := _readable(p.albedo)
	if img == null or p.mesh == null:
		return 0.15
	var m := _readable(mask)
	var uvs: PackedVector2Array = p.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	if uvs.is_empty():
		return 0.15
	var step := maxi(1, uvs.size() / 4000)
	var sum := 0.0
	var n := 0.0
	for i in range(0, uvs.size(), step):
		var uv := Vector2(fposmod(uvs[i].x, 1.0), fposmod(uvs[i].y, 1.0))
		var wt := _texel(m, uv).r if m != null else 1.0
		if wt <= 0.0:
			continue
		var c := _texel(img, uv).srgb_to_linear()
		sum += wt * (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b)
		n += wt
	return maxf(sum / n, 0.01) if n > 0.0 else 0.15


static func _readable(t: Texture2D) -> Image:
	var img := t.get_image() if t != null else null
	if img != null and img.is_compressed():
		img = img.duplicate()
		img.decompress()
	return img


static func _texel(img: Image, uv: Vector2) -> Color:
	return img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
			clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))


## Forget everything built (after parts are refitted).
static func clear_cache() -> void:
	_bodies.clear()
	_tucked.clear()
	_materials.clear()
