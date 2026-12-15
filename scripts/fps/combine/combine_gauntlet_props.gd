class_name CombineGauntletProps
extends RefCounted
## Grey-box props for station 3 Gauntlet: tippable training cones and a push sled with handles.
## Pure geometry (no colliders on cones, so a clipped cone tips instead of blocking the runner).

const CONE_H := 0.46
const CONE_R := 0.17
const C_CONE := Color(0.98, 0.45, 0.08)
const C_BASE := Color(0.15, 0.15, 0.15)
const C_SLED := Color(0.32, 0.34, 0.38)
const C_PAD := Color(0.1, 0.1, 0.1)
const TIP_SECS := 0.35


## A training cone at ground point `pos` (y ignored).
static func build_cone(parent: Node3D, pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Cone"
	parent.add_child(root)
	root.position = Vector3(pos.x, 0.0, pos.z)
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.38, 0.03, 0.38)
	base.mesh = bm
	base.position.y = 0.015
	base.material_override = _mat(C_BASE)
	root.add_child(base)
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = CONE_R
	cm.height = CONE_H
	body.mesh = cm
	body.position.y = 0.03 + CONE_H * 0.5
	body.material_override = _mat(C_CONE)
	root.add_child(body)
	root.set_meta(&"tipped", false)
	return root


## Knock a cone over, falling away from `from` (the runner's position). Returns false if it was already down.
static func tip_cone(cone: Node3D, from: Vector3) -> bool:
	if cone.get_meta(&"tipped", false):
		return false
	cone.set_meta(&"tipped", true)
	var away := Vector2(cone.global_position.x - from.x, cone.global_position.z - from.z)
	if away.length() < 0.01:
		away = Vector2(1, 0)
	away = away.normalized()
	# Lay the cone along `away`: rotate about the horizontal axis perpendicular to it.
	var axis := Vector3(away.y, 0, -away.x).normalized()
	var target := Basis(axis, -PI * 0.5)
	if cone.is_inside_tree():
		var tw := cone.create_tween()
		tw.tween_method(func(t: float) -> void: cone.basis = Basis().slerp(target, t), 0.0, 1.0, TIP_SECS)
		cone.set_meta(&"tip_tween", tw)
	else:
		cone.basis = target
	return true


static func reset_cone(cone: Node3D) -> void:
	var tw: Tween = cone.get_meta(&"tip_tween", null)
	if tw != null and tw.is_valid():
		tw.kill()
	cone.set_meta(&"tipped", false)
	cone.basis = Basis()


## A push sled at ground point `pos`, its handles on the +x side (the pusher stands east and drives west).
## Yaw rotates the whole sled; the default pushes toward -x.
static func build_sled(parent: Node3D, pos: Vector3, yaw := 0.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Sled"
	parent.add_child(root)
	root.position = Vector3(pos.x, 0.0, pos.z)
	root.rotation.y = yaw
	var mat := _mat(C_SLED)
	for z in [-0.45, 0.45]:
		_part(root, Vector3(0, 0.04, z), Vector3(1.5, 0.08, 0.1), mat)              # skids
	_part(root, Vector3(-0.1, 0.12, 0), Vector3(1.1, 0.08, 1.0), mat)               # deck
	_part(root, Vector3(-0.25, 0.4, 0), Vector3(0.12, 0.5, 0.12), mat)              # weight horn
	for h in [-0.18, -0.05]:
		_part(root, Vector3(-0.25, 0.2 + h + 0.25, 0), Vector3(0.5, 0.06, 0.5), _mat(C_PAD))  # plates
	for z in [-0.35, 0.35]:
		var post := _part(root, Vector3(0.55, 0.62, z), Vector3(0.07, 1.1, 0.07), mat)  # uprights lean toward the pusher
		post.rotation.z = deg_to_rad(-18.0)
		_part(root, Vector3(0.82, 1.14, z), Vector3(0.28, 0.06, 0.06), _mat(C_PAD))  # grips
	_part(root, Vector3(0.45, 0.35, 0), Vector3(0.06, 0.06, 0.7), mat)              # crossbar
	root.set_meta(&"grip", Vector3(1.25, 0, 0))   # where the pusher's feet go, in sled space
	return root


## World-space spot the pusher stands to grab the sled.
static func grip_point(sled: Node3D) -> Vector3:
	return sled.global_transform * Vector3(sled.get_meta(&"grip", Vector3(1.25, 0, 0)))


static func _part(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m
