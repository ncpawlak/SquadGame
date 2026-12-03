class_name PropSet
extends RefCounted
## The model-drawn props of ONE arena: collects the placements the library accepts, then draws them either as
## MultiMeshes (one draw call per model variant and surface; HIGH tier, full-detail meshes, shadows) or baked into
## one mesh per material (LOW tier: a whole field of a shared-palette pack costs a single draw call, cheaper
## LOD meshes, no shadows). set_quality() rebuilds the nodes in place, so the viewer's Q toggle keeps working.
##
## Arena3D hook (opt-in, null library = unchanged arena):
##   if prop_library != null: _prop_set = PropSet.new(prop_library, noise_tex, snow, wet)
##   per prop:   if _prop_set != null and _prop_set.try_add(kind, rect, surface, tint_hex): continue
##   afterwards: add_child(_prop_set.root); _prop_set.set_quality(quality)

enum Mode { MULTIMESH, BAKED }

## Draw strategy per quality tier (Arena3D.Quality: 0 = HIGH, 1 = LOW). Static so a tool can compare strategies.
static var mode_high: int = Mode.MULTIMESH
static var mode_low: int = Mode.BAKED

var library: PropLibrary
var root := Node3D.new()
var quality := 0
var handled_by_kind: Dictionary = {}   ## kind -> props drawn from a model
var _items: Array = []                 ## {model: PropModel, xf: Transform3D, tint: Color(linear rgb, a = brightness)}
var _ctx: Dictionary
var _mat_cache: Dictionary = {}
var _mesh_cache: Dictionary = {}
var _materials: Array = []


func _init(p_library: PropLibrary, noise_tex: Texture2D, snow: float, wet: float) -> void:
	library = p_library
	root.name = "ModelProps"
	_ctx = {"noise_tex": noise_tex, "snow": snow, "wet": wet}


## Takes over a prop if the library has a model for it; false = the caller draws the procedural prop.
func try_add(kind: StringName, r: Rect2, surface: String, tint_hex: String) -> bool:
	if PropSpec.DECALS.has(kind) or not library.has_kind(kind):
		return false
	var pl := PropFitter.placement(kind, r)
	var model := library.pick(kind, r, surface, pl["hash"])
	if model == null:
		return false
	var rnd: float = pl["rnd"]
	var base: Transform3D = pl["base"]
	var col := Color.WHITE
	if tint_hex != "" and Color.html_is_valid(tint_hex):
		col = Color.html(tint_hex)
	elif kind == &"container":
		col = Arena3DProps.CONTAINER_COLS[pl["hash"] % Arena3DProps.CONTAINER_COLS.size()]
	elif kind == &"car":
		col = Arena3DProps.CAR_COLS[pl["hash"] % Arena3DProps.CAR_COLS.size()]
	var lin := col.srgb_to_linear()
	lin.a = 0.92 + 0.16 * rnd
	var h := PropFitter.height_for(kind, model.height, pl["L"], rnd)
	for local in PropFitter.fit(model.size, pl["L"], pl["W"], h, model.fit_mode):
		_items.append({"model": model, "xf": base * local, "tint": lin})
	handled_by_kind[kind] = handled_by_kind.get(kind, 0) + 1
	return true


func is_empty() -> bool:
	return _items.is_empty()


func set_quality(q: int) -> void:
	if q == quality and root.get_child_count() > 0:
		return
	quality = q
	for c in root.get_children():
		root.remove_child(c)
		c.free()
	if _items.is_empty():
		return
	var low := q != 0
	if (mode_low if low else mode_high) == Mode.BAKED:
		_build_baked(low)
	else:
		_build_multimesh(low)


## {instances, models, draw_surfaces, triangles} of what is currently built.
func stats() -> Dictionary:
	var models := {}
	for it in _items:
		models[it["model"]] = true
	var surfaces := 0
	var tris := 0
	for c in root.get_children():
		if c is MultiMeshInstance3D:
			var mm := (c as MultiMeshInstance3D).multimesh
			surfaces += mm.mesh.get_surface_count()
			tris += PropModel.count_triangles(mm.mesh) * mm.instance_count
		elif c is MeshInstance3D:
			surfaces += (c as MeshInstance3D).mesh.get_surface_count()
			tris += PropModel.count_triangles((c as MeshInstance3D).mesh)
	return {"instances": _items.size(), "models": models.size(), "draw_surfaces": surfaces, "triangles": tris}


func _material(src: Material, model: PropModel) -> Material:
	# Vertex-coloured meshes (no source material) always use the tint-mask path (their alpha is the mask), so
	# tinted and untinted placeholder kinds share one material and one draw call.
	var tinted := model.tint or src == null
	var key := [src.get_instance_id() if src != null else 0, tinted]
	if not _mat_cache.has(key):
		var ctx := _ctx.duplicate()
		ctx["tint"] = tinted
		var m := PropWeather.convert(src, ctx)
		_mat_cache[key] = m
		_materials.append(m)
	return _mat_cache[key]


## The model's mesh with weather materials on every surface (cached per model and tier).
func _mesh(model: PropModel, low: bool) -> ArrayMesh:
	var key := [model, low]
	if not _mesh_cache.has(key):
		var m := PropModel.bake(model.mesh_for(low), Transform3D())
		for s in m.get_surface_count():
			m.surface_set_material(s, _material(m.surface_get_material(s), model))
		_mesh_cache[key] = m
	return _mesh_cache[key]


func _build_multimesh(low: bool) -> void:
	var groups := {}
	for it in _items:
		if not groups.has(it["model"]):
			groups[it["model"]] = []
		(groups[it["model"]] as Array).append(it)
	for model: PropModel in groups:
		var list: Array = groups[model]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true   # GL Compatibility multiplies COLOR by the instance colour, which must then be set (white)
		mm.mesh = _mesh(model, low)
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i]["xf"])
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, list[i]["tint"])
		var mi := MultiMeshInstance3D.new()
		mi.name = "Props_%s" % model.id
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)


## Every instance transformed into one set of arrays per material: one draw call per material for the whole field.
func _build_baked(low: bool) -> void:
	var by_mat := {}
	var order: Array = []
	var src_cache := {}
	for it in _items:
		var model: PropModel = it["model"]
		var xf: Transform3D = it["xf"]
		var nb := xf.basis.inverse().transposed()
		var tint: Color = it["tint"]
		var src: ArrayMesh = model.mesh_for(low)
		for s in src.get_surface_count():
			var skey := [model, low, s]
			if not src_cache.has(skey):
				src_cache[skey] = src.surface_get_arrays(s)
			var arr: Array = src_cache[skey]
			var mat := _material(src.surface_get_material(s), model)
			if not by_mat.has(mat):
				by_mat[mat] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "uv": PackedVector2Array(), "i": PackedInt32Array()}
				order.append(mat)
			var d: Dictionary = by_mat[mat]
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var cs: Variant = arr[Mesh.ARRAY_COLOR]
			var uvs: Variant = arr[Mesh.ARRAY_TEX_UV]
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			var off: int = (d["v"] as PackedVector3Array).size()
			for k in v.size():
				d["v"].append(xf * v[k])
				d["n"].append((nb * n[k]).normalized())
				var c := Color.WHITE
				if cs != null:
					c = (cs as PackedColorArray)[k]
					if model.tint:
						c = Color(c.r * lerpf(1.0, tint.r, c.a) * tint.a, c.g * lerpf(1.0, tint.g, c.a) * tint.a, c.b * lerpf(1.0, tint.b, c.a) * tint.a, 1.0)
					else:
						c = Color(c.r * tint.a, c.g * tint.a, c.b * tint.a, 1.0)
				else:
					c = Color(tint.a, tint.a, tint.a, 1.0)
				d["c"].append(c)
				d["uv"].append((uvs as PackedVector2Array)[k] if uvs != null else Vector2.ZERO)
			if idx != null:
				for k in (idx as PackedInt32Array):
					d["i"].append(off + k)
			else:
				for k in v.size():
					d["i"].append(off + k)
	var mesh := ArrayMesh.new()
	for mat in order:
		var d: Dictionary = by_mat[mat]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = d["v"]
		arrays[Mesh.ARRAY_NORMAL] = d["n"]
		arrays[Mesh.ARRAY_COLOR] = d["c"]
		arrays[Mesh.ARRAY_TEX_UV] = d["uv"]
		arrays[Mesh.ARRAY_INDEX] = d["i"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Props_baked"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
