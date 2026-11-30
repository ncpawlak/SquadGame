## Primitive-mesh stand-in for the soldier: capsule body, sphere head, box legs and a rifle bar. Animations are
## faked by blending a handful of pose parameters (crouch, lean, rifle height, fall...) so every state is visible.
class_name PlaceholderSoldierModel
extends SoldierModel

## Pose parameters; each state is a target for these and the live pose chases the target (that is the cross-fade).
const POSES := {
	&"idle": {"crouch": 0.0, "lean": 0.0, "side": 0.0, "rifle": 0.2, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"run": {"crouch": 0.1, "lean": 0.25, "side": 0.0, "rifle": 0.45, "fall": 0.0, "hop": 0.0, "stride": 1.0},
	&"aim": {"crouch": 0.0, "lean": 0.05, "side": 0.0, "rifle": 1.0, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"crouch": {"crouch": 0.75, "lean": 0.12, "side": 0.0, "rifle": 0.6, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"peek": {"crouch": 0.45, "lean": 0.05, "side": 1.0, "rifle": 1.0, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"reload": {"crouch": 0.15, "lean": 0.1, "side": 0.0, "rifle": -0.2, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"hit": {"crouch": 0.2, "lean": -0.45, "side": 0.0, "rifle": 0.0, "fall": 0.0, "hop": 0.0, "stride": 0.0},
	&"death": {"crouch": 0.0, "lean": 0.0, "side": 0.0, "rifle": -0.5, "fall": 1.0, "hop": 0.0, "stride": 0.0},
	&"celebrate": {"crouch": 0.0, "lean": -0.05, "side": 0.0, "rifle": 2.0, "fall": 0.0, "hop": 1.0, "stride": 0.0},
}

var _target: Dictionary = POSES[&"idle"]
var _pose: Dictionary = POSES[&"idle"].duplicate()
var _rate := 8.0
var _state: StringName = IDLE
var _firing := false
var _speed := 0.0
var _phase := 0.0
var _t := 0.0
var _recoil := 0.0
var _team_mat := StandardMaterial3D.new()
var _dark_mat := StandardMaterial3D.new()
var _skin_mat := StandardMaterial3D.new()
var _gun_mat := StandardMaterial3D.new()

var _body: Node3D       # pivots at the hips; crouch, lean, fall act here
var _torso: MeshInstance3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _visor_mat := StandardMaterial3D.new()
var _rifle: Node3D      # pivot at the chest
var _muzzle: Marker3D

func _init() -> void:
	_skin_mat.albedo_color = Color(0.85, 0.7, 0.58)
	_gun_mat.albedo_color = Color(0.12, 0.12, 0.14)
	_team_mat.albedo_color = Color.WHITE
	_dark_mat.albedo_color = Color(0.2, 0.2, 0.22)
	_visor_mat.albedo_color = Color(0.08, 0.1, 0.12)
	_visor_mat.metallic = 0.6
	_visor_mat.roughness = 0.25
	_build()

func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m

func _build() -> void:
	_body = Node3D.new()
	_body.position = Vector3(0, 0.9, 0)
	add_child(_body)
	var cap := CapsuleMesh.new()
	cap.radius = 0.26
	cap.height = 0.85
	_torso = _mesh(_body, cap, _team_mat, Vector3(0, 0.42, 0))
	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	_mesh(_body, head, _skin_mat, Vector3(0, 1.05, 0))
	var helmet := SphereMesh.new()
	helmet.radius = 0.19
	helmet.height = 0.2
	_mesh(_body, helmet, _team_mat, Vector3(0, 1.14, 0))
	var visor := BoxMesh.new()
	visor.size = Vector3(0.3, 0.09, 0.12)
	_mesh(_body, visor, _visor_mat, Vector3(0, 1.07, -0.13))
	var vest := BoxMesh.new()
	vest.size = Vector3(0.56, 0.5, 0.4)
	_mesh(_body, vest, _dark_mat, Vector3(0, 0.5, 0))
	var pack := BoxMesh.new()
	pack.size = Vector3(0.36, 0.45, 0.2)
	_mesh(_body, pack, _gun_mat, Vector3(0, 0.5, 0.3))
	for sx in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.34 * sx, 0.78, 0)
		_body.add_child(shoulder)
		var arm := BoxMesh.new()
		arm.size = Vector3(0.14, 0.55, 0.14)
		_mesh(shoulder, arm, _team_mat, Vector3(0, -0.27, 0))
		var hand := BoxMesh.new()
		hand.size = Vector3(0.13, 0.13, 0.13)
		_mesh(shoulder, hand, _skin_mat, Vector3(0, -0.58, 0))
		_arms.append(shoulder)
	for sx in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(0.12 * sx, 0.0, 0)
		_body.add_child(hip)
		var leg := BoxMesh.new()
		leg.size = Vector3(0.18, 0.85, 0.2)
		_mesh(hip, leg, _dark_mat, Vector3(0, -0.42, 0))
		var boot := BoxMesh.new()
		boot.size = Vector3(0.2, 0.14, 0.32)
		_mesh(hip, boot, _gun_mat, Vector3(0, -0.8, -0.05))
		_legs.append(hip)
	_rifle = Node3D.new()
	_rifle.position = Vector3(0.18, 0.62, -0.18)
	_body.add_child(_rifle)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.08, 0.1, 0.85)
	_mesh(_rifle, bar, _gun_mat, Vector3(0, 0, -0.25))
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0, -0.7)
	_rifle.add_child(_muzzle)
	_apply_pose()

func head_height() -> float:
	return 1.85 - 0.9 * float(_pose["crouch"]) * 0.45

func set_team_color(color: Color) -> void:
	_team_mat.albedo_color = color
	_dark_mat.albedo_color = color.darkened(0.65)

func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	if state != _state:
		_state = state
		_target = POSES.get(state, POSES[&"idle"])
		_rate = 1.0 / maxf(blend, 0.02) * 2.2
	_firing = firing
	_speed = speed

func get_muzzle() -> Node3D:
	return _muzzle

func advance(delta: float) -> void:
	_t += delta
	var k := 1.0 - exp(-_rate * delta)
	for key in _target:
		_pose[key] = lerpf(_pose[key], _target[key], k)
	_phase += delta * (4.0 + minf(_speed, 8.0) * 1.3)
	if _firing:
		# Fake recoil kick, about 6 shots a second.
		_recoil = maxf(_recoil, 0.0)
		if fmod(_t, 0.16) < delta:
			_recoil = 1.0
	_recoil = maxf(_recoil - delta * 9.0, 0.0)
	_apply_pose()

func _apply_pose() -> void:
	var crouch: float = _pose["crouch"]
	var fall: float = _pose["fall"]
	var stride: float = _pose["stride"]
	var hop := absf(sin(_t * 9.0)) * 0.35 * float(_pose["hop"])
	var bob := absf(sin(_phase)) * 0.07 * stride
	_body.position = Vector3(0, 0.9 - crouch * 0.38 + bob + hop - fall * 0.7, 0)
	var lean: float = _pose["lean"]
	_body.rotation = Vector3(-lean - fall * 1.45, 0.0, 0.0)
	_body.position.x = -float(_pose["side"]) * 0.32          # peek: sidestep out of cover, leaning
	_body.rotation.z = float(_pose["side"]) * 0.28 + fall * 0.25
	var swing := sin(_phase) * 0.75 * stride
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing
	var up: float = _pose["rifle"]
	if _firing and _state != RELOAD and _state != DEATH:
		up = maxf(up, 1.0)
	# up: -0.2 reload (held low), 0.2 low carry, 1 shouldered, 2 overhead (celebrate)
	# Rifle pitch: positive x tips the muzzle up, so a low carry is a downward tilt.
	var pitch := lerpf(-0.7, 0.0, clampf(up, 0.0, 1.0))
	if up > 1.0:
		pitch = (up - 1.0) * 1.4
	# Arms hang along -Y from the shoulder, so a POSITIVE rotation about X swings the hand toward the front (-Z).
	# Both reach for the rifle when it is up; swing when running with it low.
	var reach := lerpf(0.5, 1.45, clampf(up, 0.0, 1.0))
	if up > 1.0:
		reach = 1.45 + (up - 1.0) * 1.6   # celebrate: hands overhead
	var armswing := sin(_phase) * 0.6 * stride * (1.0 - clampf(up, 0.0, 1.0))
	var cheer := -1.3 if up > 1.0 else 1.0   # arms[0] is the left shoulder (-X), arms[1] the right (+X)
	_arms[0].rotation = Vector3(reach + armswing, 0.0, 0.15 * cheer)
	_arms[1].rotation = Vector3(reach - armswing - _recoil * 0.1, 0.0, -0.15 * cheer)
	if up <= 1.0 and up > -0.3:
		# Yaw about Y: positive swings a forward-reaching arm toward -X. The right hand (rifle side, +X) angles in
		# to the grip, the left (support) hand crosses to the foregrip.
		var grip := clampf(up, 0.0, 1.0)
		_arms[1].rotation.y = 0.3 * grip
		_arms[0].rotation.y = -0.5 * grip
	_rifle.rotation = Vector3(pitch + _recoil * 0.12, 0.0, 0.0)
	if _state == RELOAD:
		_rifle.rotation = Vector3(0.9 + sin(_t * 10.0) * 0.1, 0.0, sin(_t * 10.0) * 0.5)
