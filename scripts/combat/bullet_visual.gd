class_name BulletVisual
extends MultiMeshInstance3D
## Every round in the air drawn in one MultiMesh draw call: a slim glowing slug, an 8-triangle bipyramid stretched along
## its flight so it reads as a tracer streak. It is unshaded, casts no shadow, and is blended additively. BulletPool.step
## moves it.

## Slug length (m) and half-width. Long so a round at game speed reads as a streak rather than a dot.
const LENGTH := 0.7
const WIDTH := 0.022
const COLOR := Color(1.0, 0.82, 0.45)


func _init(cap := BulletPool.DEFAULT_CAPACITY) -> void:
	name = "Bullets"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = slug_mesh()
	mm.instance_count = cap
	mm.visible_instance_count = 0
	multimesh = mm
	custom_aabb = AABB(Vector3(-500, -50, -500), Vector3(1000, 200, 1000))   # rounds go anywhere on the field


## The slug: nose at -Z (the way it flies), tail LENGTH behind, a 4-sided waist near the nose. 6 vertices, 8 triangles.
static func slug_mesh() -> ArrayMesh:
	var nose := Vector3(0.0, 0.0, -LENGTH * 0.15)
	var tail := Vector3(0.0, 0.0, LENGTH * 0.85)
	var ring := [Vector3(WIDTH, 0, 0), Vector3(0, WIDTH, 0), Vector3(-WIDTH, 0, 0), Vector3(0, -WIDTH, 0)]
	var v := PackedVector3Array()
	for k in 4:
		var a: Vector3 = ring[k]
		var b: Vector3 = ring[(k + 1) % 4]
		v.append_array([nose, b, a, tail, a, b])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = COLOR
	mat.disable_receive_shadows = true
	m.surface_set_material(0, mat)
	return m


## The first `n` rounds of `pool`, where they are now, nose first.
func draw(pool: BulletPool, n: int) -> void:
	var mm := multimesh
	n = mini(n, mm.instance_count)
	mm.visible_instance_count = n
	for i in n:
		var d := pool.round_dir(i)
		var up := Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT
		mm.set_instance_transform(i, Transform3D(Basis.looking_at(d, up), pool.round_pos(i)))
