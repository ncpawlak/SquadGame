class_name CombineLabProps
extends RefCounted
## The Weapons Lab's props, built from primitives and the shared cover meshes onto the station node (CombineFacility
## calls build for the lab). Named so the lab controller (CombineLabStation) can find what it moves:
##   LabProps/ReloadTable/Mag*         magazines stood on the reload bay table
##   LabProps/Trolley                  the paper's carriage; slides along z under the rail (set z on it)
##   LabProps/Trolley/Paper            StaticBody3D (layer 1): the 15 m paper, its face toward the bench (-z)
##   LabProps/Plate                    the 25 m steel's hinge; LabProps/Plate/Steel is the StaticBody3D disc
## Bench sandbags and the kneeling barricade reuse PropsCover's sandbags and barrier (visual: the counter is the solid).

const NAME := "LabProps"
const PAPER_SIZE := Vector2(0.6, 0.8)
const PLATE_R := 0.3
const RAIL_Y := 2.7
## The trolley's stop in front of the bench (its home is the paper_target anchor's z).
const TROLLEY_NEAR_Z := 17.9
const C_PAPER := Color(0.94, 0.9, 0.8)
const C_INK := Color(0.12, 0.12, 0.12)
const C_STEEL := Color(0.62, 0.64, 0.66)
const C_STAND := Color(0.22, 0.23, 0.25)
const C_MAG := Color(0.1, 0.1, 0.11)
const C_RAIL := Color(0.35, 0.37, 0.4)


static func build(s: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = NAME
	var a: Dictionary = s["anchors"]
	_reload_table(root)
	_bench_rest(root, CombineStations.to_3d(a["bench"]))
	_barricade(root, CombineStations.to_3d(a["barricade"]))
	_rail(root, CombineStations.to_3d(a["paper_target"]))
	_trolley(root, CombineStations.to_3d(a["paper_target"]))
	_plate(root, CombineStations.to_3d(a["steel_plate"]))
	return root


static func trolley(props: Node3D) -> Node3D:
	return props.get_node_or_null("Trolley")


static func paper(props: Node3D) -> StaticBody3D:
	return props.get_node_or_null("Trolley/Paper")


static func plate(props: Node3D) -> Node3D:
	return props.get_node_or_null("Plate")


static func steel(props: Node3D) -> StaticBody3D:
	return props.get_node_or_null("Plate/Steel")


# --- Pieces ----------------------------------------------------------------------------------------------------

## Five magazines stood on the reload table (two short stands), the bay's spare mags.
static func _reload_table(root: Node3D) -> void:
	var t := Node3D.new()
	t.name = "ReloadTable"
	root.add_child(t)
	for k in 2:
		_mesh(t, "MagStand%d" % k, Vector3(-31.6, 0.93, 4.0 + k * 1.6), Vector3(0.3, 0.06, 0.7), C_STAND)
	for k in 5:
		var z := 3.8 + k * 0.32 + (0.3 if k >= 3 else 0.0)
		var m := _mesh(t, "Mag%d" % k, Vector3(-31.6, 1.07, z), Vector3(0.035, 0.22, 0.09), C_MAG)
		m.rotation.x = 0.12


static func _bench_rest(root: Node3D, bench: Vector3) -> void:
	var mi: Node3D = _cover(&"sandbags", Vector3(1.1, 0.3, 0.5))
	mi.name = "BenchSandbags"
	mi.position = Vector3(bench.x, 1.0, 17.0)
	root.add_child(mi)


static func _barricade(root: Node3D, at: Vector3) -> void:
	var mi: Node3D = _cover(&"barrier", Vector3(1.6, 0.95, 0.4))
	mi.name = "Barricade"
	mi.position = Vector3(at.x, 0.0, at.z)
	root.add_child(mi)


## The overhead trolley rail from the counter to the paper's home, on two posts.
static func _rail(root: Node3D, home: Vector3) -> void:
	var z0 := 17.2
	var z1 := home.z + 0.4
	_mesh(root, "Rail", Vector3(home.x, RAIL_Y, (z0 + z1) * 0.5), Vector3(0.08, 0.08, z1 - z0), C_RAIL)
	_mesh(root, "RailPostFar", Vector3(home.x, RAIL_Y * 0.5, z1), Vector3(0.1, RAIL_Y, 0.1), C_STAND)


## The trolley: a carriage on the rail, a hanger and the paper (a target face with rings, its holes added as children).
static func _trolley(root: Node3D, home: Vector3) -> void:
	var t := Node3D.new()
	t.name = "Trolley"
	t.position = Vector3(home.x, 0.0, home.z)
	root.add_child(t)
	_mesh(t, "Carriage", Vector3(0, RAIL_Y - 0.08, 0), Vector3(0.2, 0.12, 0.3), C_STAND)
	var top := home.y + PAPER_SIZE.y * 0.5
	_mesh(t, "Hanger", Vector3(0, (RAIL_Y + top) * 0.5, 0), Vector3(0.03, RAIL_Y - top, 0.03), C_STAND)
	var body := StaticBody3D.new()
	body.name = "Paper"
	body.collision_layer = 1
	body.position = Vector3(0, home.y, 0)
	body.rotation.y = PI   # its face (+z local) looks back at the bench (-z)
	t.add_child(body)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(PAPER_SIZE.x, PAPER_SIZE.y, 0.02)
	cs.shape = shape
	body.add_child(cs)
	_mesh(body, "Face", Vector3.ZERO, Vector3(PAPER_SIZE.x, PAPER_SIZE.y, 0.01), C_PAPER)
	for r in [[0.2, C_INK], [0.15, C_PAPER], [0.1, C_INK], [0.05, C_PAPER], [0.02, Color(0.85, 0.15, 0.1)]]:
		var d := _disc(float(r[0]), r[1])
		d.position = Vector3(0, 0, 0.006 + (0.2 - float(r[0])) * 0.005)
		body.add_child(d)


## The steel: a hinge bar on a stand; the disc hangs from it, its face toward the kneeling spot (-z).
static func _plate(root: Node3D, at: Vector3) -> void:
	var top := at.y + PLATE_R + 0.06
	_mesh(root, "PlatePostL", Vector3(at.x - 0.4, top * 0.5, at.z), Vector3(0.06, top, 0.06), C_STAND)
	_mesh(root, "PlatePostR", Vector3(at.x + 0.4, top * 0.5, at.z), Vector3(0.06, top, 0.06), C_STAND)
	_mesh(root, "PlateBar", Vector3(at.x, top, at.z), Vector3(0.86, 0.05, 0.05), C_STAND)
	var hinge := Node3D.new()
	hinge.name = "Plate"
	hinge.position = Vector3(at.x, top, at.z)
	root.add_child(hinge)
	_mesh(hinge, "Chain", Vector3(0, -0.03, 0), Vector3(0.03, 0.06, 0.03), C_STAND)
	var body := StaticBody3D.new()
	body.name = "Steel"
	body.collision_layer = 1
	body.position = Vector3(0, at.y - top, 0)
	body.rotation.y = PI
	hinge.add_child(body)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = PLATE_R
	shape.height = 0.03
	cs.shape = shape
	cs.rotation.x = PI * 0.5
	body.add_child(cs)
	var d := _disc(PLATE_R, C_STEEL, 0.03)
	body.add_child(d)


# --- Helpers ---------------------------------------------------------------------------------------------------

static func material(c: Color, vertex := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.vertex_color_use_as_albedo = vertex
	m.roughness = 0.8
	return m


static func _mesh(parent: Node3D, n: String, pos: Vector3, size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = material(c)
	parent.add_child(mi)
	return mi


## A flat disc facing +z (local).
static func _disc(r: float, c: Color, h := 0.004) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 32
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	mi.material_override = material(c)
	return mi


## A shared cover mesh scaled to `size` (w, h, d), its base centred on the returned node's origin.
static func _cover(kind: StringName, size: Vector3) -> Node3D:
	var mesh := PropsCover.build(kind, 0, true)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material(Color.WHITE, true)
	var box := mesh.get_aabb()
	var k := Vector3(size.x / maxf(box.size.x, 0.01), size.y / maxf(box.size.y, 0.01), size.z / maxf(box.size.z, 0.01))
	mi.scale = k
	mi.position = -Vector3((box.position.x + box.size.x * 0.5) * k.x, box.position.y * k.y,
		(box.position.z + box.size.z * 0.5) * k.z)
	var holder := Node3D.new()
	holder.add_child(mi)
	return holder