class_name Arena3DBatch
extends RefCounted
## Accumulates primitives (box, cylinder, sphere, cone) into ONE vertex-coloured ArrayMesh, so a whole
## field of props costs a single draw call (the web build is single-threaded and draw-call bound).
## Colours are given as sRGB (like every other Color in the project) and stored linear.

static var _prims: Dictionary = {}

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()


static func _prim(key: String) -> Array:
	if _prims.has(key):
		return _prims[key]
	var m: PrimitiveMesh
	match key:
		"box":
			m = BoxMesh.new()
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 10
			c.rings = 1
			m = c
		"cone":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 8
			c.rings = 1
			m = c
		"pyr":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 4
			c.rings = 1
			m = c
		_:
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 8
			s.rings = 4
			m = s
	var arr := m.get_mesh_arrays()
	var out := [arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_NORMAL], arr[Mesh.ARRAY_INDEX]]
	_prims[key] = out
	return out


## Adds unit primitive `key` ("box" 1x1x1, "cyl" r0.5 h1, "cone", "pyr", "sphere" d1), all centred on the
## origin, transformed by `xf` (put the size in the basis scale).
func add(key: String, xf: Transform3D, color: Color) -> void:
	var p := _prim(key)
	var verts: PackedVector3Array = p[0]
	var norms: PackedVector3Array = p[1]
	var idx: PackedInt32Array = p[2]
	var base := _v.size()
	var nb := xf.basis.inverse().transposed()
	var lin := color.srgb_to_linear()
	for k in verts.size():
		_v.append(xf * verts[k])
		_n.append((nb * norms[k]).normalized())
		_c.append(lin)
	for k in idx:
		_i.append(base + k)


## Box of `size` whose bottom-centre is at `pos`, in the frame `base`.
func box(base: Transform3D, pos: Vector3, size: Vector3, color: Color) -> void:
	add("box", base * Transform3D(Basis.from_scale(size), pos + Vector3(0, size.y * 0.5, 0)), color)


## Upright cylinder, bottom-centre at `pos`.
func cyl(base: Transform3D, pos: Vector3, radius: float, height: float, color: Color) -> void:
	add("cyl", base * Transform3D(Basis.from_scale(Vector3(radius * 2.0, height, radius * 2.0)), pos + Vector3(0, height * 0.5, 0)), color)


func sphere(base: Transform3D, pos: Vector3, radii: Vector3, color: Color) -> void:
	add("sphere", base * Transform3D(Basis.from_scale(radii * 2.0), pos), color)


func is_empty() -> bool:
	return _v.is_empty()


func commit(material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if _v.is_empty():
		return mi
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_INDEX] = _i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	mi.mesh = mesh
	return mi
