class_name PropColliders
extends RefCounted
## Collision compounds for the textured Meshy props (PropsMeshy.PACK `collision`, `material`): the same model, rect fit and
## copies Arena3D draws (PropSet.try_add: PropFitter.placement, PropLibrary.pick, PropFitter.fit), so a round stops on the
## barrier it sees, passes over the drum it sees, and goes through the gap between two drums. Not the sim rect box, not the
## GLB's bounding box: one shape per drawn copy, its scale baked into the shape (physics wants unscaled shapes).
##   box        the model's bounding box (pillar, crate)
##   convex     the model's convex hull (jersey barrier)
##   cylinders  one upright cylinder per drum along the model's long side (drums, drum walls)
## The body is tagged with the pack's CombatMaterial (wood lets rounds through, concrete and steel stop them).
## A prop drawn procedurally (no Meshy model picked) gets its ProceduralColliders compound (meta procedural_id), or null
## without a spec: the caller keeps the rect box.

static var _hulls := {}   # model id -> PackedVector3Array (convex hull points, model space)


## The compound for prop `kind` on `r` (the ArenaMap rect) as drawn from `lib` on `surface`, or null.
static func build(kind: StringName, r: Rect2, surface: String, lib: PropLibrary) -> StaticBody3D:
	if lib == null or PropSpec.DECALS.has(kind) or not lib.has_kind(kind):
		return null
	var pl := PropFitter.placement(kind, r)
	var model := lib.pick(kind, r, surface, pl["hash"])
	if model == null:
		return null
	var e := PropsMeshy.info(model.id)
	var h := PropFitter.height_for(kind, model.height, pl["L"], pl["rnd"])
	if e.is_empty():
		return ProceduralColliders.build(model, pl, h)
	var body := StaticBody3D.new()
	body.transform = pl["base"]
	body.collision_layer = CombatLayers.WORLD_SOLID
	var how: String = e.get("collision", "box")
	for local: Transform3D in PropFitter.fit(model.size, pl["L"], pl["W"], h, model.fit_mode):
		for cs: CollisionShape3D in shapes(model, how, local):
			body.add_child(cs)
	CombatMaterial.tag(body, CombatMaterial.named(String(e.get("material", "solid"))))
	body.set_meta(&"meshy_id", model.id)
	return body


## The shapes of one copy of `model` placed by `local` (relative to the body).
static func shapes(model: PropModel, how: String, local: Transform3D) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	var aabb := model.mesh.get_aabb()
	var b := local.basis
	var sx := b.x.length()
	var sy := b.y.length()
	var sz := b.z.length()
	var rot := b.orthonormalized()
	match how:
		"convex":
			var src := hull_of(model)
			var pts := PackedVector3Array()
			pts.resize(src.size())
			for i in src.size():
				pts[i] = local * src[i]
			var cv := ConvexPolygonShape3D.new()
			cv.points = pts
			out.append(_cs(cv, Transform3D()))
		"cylinders":
			var n := maxi(1, roundi(aabb.size.x / maxf(aabb.size.z, 0.001)))
			var step := aabb.size.x / n
			for i in n:
				var cy := CylinderShape3D.new()
				cy.radius = minf(step, aabb.size.z) * 0.5 * (sx + sz) * 0.5
				cy.height = aabb.size.y * sy
				var c := Vector3(aabb.position.x + step * (i + 0.5), aabb.get_center().y, aabb.get_center().z)
				out.append(_cs(cy, Transform3D(rot, local * c)))
		_:
			var bx := BoxShape3D.new()
			bx.size = aabb.size * Vector3(sx, sy, sz)
			out.append(_cs(bx, Transform3D(rot, local * aabb.get_center())))
	return out


## The model's convex hull points (model space), made once per model.
static func hull_of(model: PropModel) -> PackedVector3Array:
	if not _hulls.has(model.id):
		var sh := model.mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
		_hulls[model.id] = sh.points if sh != null else PackedVector3Array()
	return _hulls[model.id]


static func _cs(shape: Shape3D, xf: Transform3D) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	return cs


## Wireframes of every shape under `root` (tools, screenshots): one MeshInstance3D per shape, drawn on top.
static func debug_wires(root: Node, color := Color(0.2, 1.0, 0.4)) -> Node3D:
	var out := Node3D.new()
	out.name = "ColliderWires"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.no_depth_test = true
	for cs: Node in root.find_children("*", "CollisionShape3D", true, false):
		var s := (cs as CollisionShape3D).shape
		if s == null or s is WorldBoundaryShape3D:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = _lines_of(s.get_debug_mesh())
		mi.material_override = mat
		mi.transform = (cs as Node3D).global_transform if (cs as Node3D).is_inside_tree() else _xf_to(cs as Node3D, root)
		out.add_child(mi)
	return out


## Only the edges of a debug mesh (it also carries filled faces).
static func _lines_of(m: ArrayMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in m.get_surface_count():
		if m.surface_get_primitive_type(i) == Mesh.PRIMITIVE_LINES:
			out.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, m.surface_get_arrays(i))
	return out if out.get_surface_count() > 0 else m


static func _xf_to(n: Node3D, root: Node) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf
