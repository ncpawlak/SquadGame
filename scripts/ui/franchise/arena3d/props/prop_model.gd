class_name PropModel
extends RefCounted
## One drawable variant of a prop kind: a mesh already normalised to the model contract (see PropSpec), the way
## it is fitted to a sim rect, and the rules for when it may be used. Build with from_mesh / from_scene.

var kind: StringName
var id := ""
var mesh: ArrayMesh            ## normalised, full detail
var mesh_low: ArrayMesh        ## optional cheaper mesh for the LOW quality tier (null = reuse `mesh`)
var size := Vector3.ONE        ## bounding size of the normalised mesh
var fit_mode: int = PropSpec.Fit.STRETCH
var height := -1.0             ## fitted height in metres, -1 = keep the model's proportions
var tint := false              ## vertex alpha is a tint mask recoloured by field tint / palette
var surfaces: Array[String] = []   ## empty = every surface
var accept := Callable()       ## optional (rect: Rect2, surface: String) -> bool; false = use the procedural prop
var tri_count := 0
var norm_xf := Transform3D()   ## how the source mesh was normalised (ProceduralColliders specs are in source coordinates)


## opts: mesh_low, fit (PropSpec.Fit), height, tint, surfaces, accept, pre (Basis applied first, e.g. a -90 degree
## rotation for a Z-up asset), auto_long (rotate so the long side runs along X, default true), keep_pivot
## (skip the bottom-centre normalisation: the mesh already follows the contract).
static func from_mesh(p_kind: StringName, p_id: String, src: Mesh, opts := {}) -> PropModel:
	var m := PropModel.new()
	m.kind = p_kind
	m.id = p_id
	m.fit_mode = opts.get("fit", PropSpec.fit_of(p_kind))
	m.height = opts.get("height", PropSpec.height_of(p_kind) if m.fit_mode != PropSpec.Fit.UNIFORM else -1.0)
	m.tint = opts.get("tint", false)
	m.surfaces.assign(opts.get("surfaces", []))
	m.accept = opts.get("accept", Callable())
	var norm: Dictionary
	if opts.get("keep_pivot", false):
		norm = {"xf": Transform3D(), "size": src.get_aabb().size}
	else:
		norm = PropFitter.normalise(src.get_aabb(), opts.get("pre", Basis()), opts.get("auto_long", true))
	m.norm_xf = norm["xf"]
	m.mesh = bake(src, norm["xf"])
	m.size = m.mesh.get_aabb().size
	var low: Mesh = opts.get("mesh_low", null)
	if low != null:
		m.mesh_low = bake(low, norm["xf"])
	m.tri_count = count_triangles(m.mesh)
	return m


## From an imported scene (GLB / PackedScene): every MeshInstance3D below the root is merged, transforms baked in,
## surface materials kept (PropSet turns them into weather-aware materials).
static func from_scene(p_kind: StringName, p_id: String, scene: PackedScene, opts := {}) -> PropModel:
	var root := scene.instantiate()
	var merged := ArrayMesh.new()
	_collect(root, Transform3D(), merged)
	root.free()
	return from_mesh(p_kind, p_id, merged, opts)


static func _collect(n: Node, xf: Transform3D, into: ArrayMesh) -> void:
	var here := xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			_transform_arrays(arrays, here)
			into.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			into.surface_set_material(into.get_surface_count() - 1, mi.get_active_material(s))
	for c in n.get_children():
		_collect(c, here, into)


static func _transform_arrays(arrays: Array, xf: Transform3D) -> void:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nb := xf.basis.inverse().transposed()
	for i in v.size():
		v[i] = xf * v[i]
	arrays[Mesh.ARRAY_VERTEX] = v
	if arrays[Mesh.ARRAY_NORMAL] != null:
		var nn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in nn.size():
			nn[i] = (nb * nn[i]).normalized()
		arrays[Mesh.ARRAY_NORMAL] = nn
	arrays[Mesh.ARRAY_TANGENT] = null


## A copy of `src` with `xf` baked into every surface (materials kept).
static func bake(src: Mesh, xf: Transform3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		_transform_arrays(arrays, xf)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, src.surface_get_material(s))
	return out


static func count_triangles(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx != null:
			n += (idx as PackedInt32Array).size() / 3
		else:
			n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


func mesh_for(low: bool) -> ArrayMesh:
	return mesh_low if low and mesh_low != null else mesh


func allows(r: Rect2, surface: String) -> bool:
	if not surfaces.is_empty() and surface not in surfaces:
		return false
	if accept.is_valid() and not accept.call(r, surface):
		return false
	return true
