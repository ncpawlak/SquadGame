class_name OutfitAssembler
extends RefCounted
## Turns a SoldierLoadout into meshes on a base-body skeleton:
##   1. resolve: drop parts whose requires fail, or whose slot a drawn part hides (on its layer or above; see SoldierPart)
##   2. tucks: an outer part's "tuck" meta swaps in another drawn part's tucked shape (trousers inside boots), and its
##      "tuck_hide" drops the extra skin that shape then covers
##   3. the body without every triangle a drawn part covers ("hide_body"), so skin never pokes through
##   4. one MeshInstance3D per drawn part (named by its id) skinned to the body's Skin
## Everything built is shared: tucked meshes per (part, tucker), materials per part, and covered bodies per (body mesh,
## set of drawn parts), so soldiers in the same loadout cost one copy.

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
	for p in drawn:
		var mi := MeshInstance3D.new()
		mi.name = String(p.id)
		mi.mesh = _tucked_mesh(p, tuck[String(p.id)]) if tuck.has(String(p.id)) else p.mesh
		mi.skin = body.skin
		skel.add_child(mi)
		mi.skeleton = mi.get_path_to(skel)
		mi.material_override = _material(p)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(mi)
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


static func _material(p: SoldierPart) -> StandardMaterial3D:
	if _materials.has(p.id):
		return _materials[p.id]
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = p.albedo
	if p.normal != null:
		mat.normal_enabled = true
		mat.normal_texture = p.normal
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED    # the inside shows through the openings
	_materials[p.id] = mat
	return mat


## Forget everything built (after parts are refitted).
static func clear_cache() -> void:
	_bodies.clear()
	_tucked.clear()
	_materials.clear()
