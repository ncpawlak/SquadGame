## Procedural low-poly soldier: helmet, goggles, plate-carrier vest with a separate chest harness, backpack, gloved arms,
## knee pads, boots and a scoped rifle with a magazine that really gets swapped. Built from a few rigid mesh parts
## (soldier_parts.gd) on a small skeleton; arms and legs are solved with two-bone IK so the hands stay on the rifle
## grips, the stock sits in the shoulder and the boots stay planted whatever the crouch, lean or stride.
## Pose parameters (crouch, lean, rifle, ...) still describe each state; the live pose chases them (the cross-fade).
## Model faces -Z; origin at the feet.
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

const SHADER := preload("res://scripts/ui/franchise/chars/soldier_kit.gdshader")
const BASE_Y := 0.92            # hip height of a standing soldier
const RELOAD_PERIOD := 1.7      # seconds for one full magazine swap while the reload state lasts
# Rifle pose keys in body space: low ready (w = 0) and shouldered (w = 1): position and pitch (positive tips the muzzle up).
const RIFLE_LOW := Vector3(0.17, 0.5, -0.3)
const RIFLE_UP := Vector3(0.19, 0.74, -0.3)
const GRIP_R := Vector3(0.0, -0.1, 0.045)       # pistol grip centre in rifle space
const GRIP_L := Vector3(0.0, -0.06, -0.26)      # foregrip / handguard hold point
const MAG_WELL := Vector3(0.0, -0.05, -0.02)    # magazine top in rifle space
const POUCH := Vector3(-0.02, 0.3, -0.26)       # magazine pouch on the vest front, body space

var _target: Dictionary = POSES[&"idle"]
var _pose: Dictionary = POSES[&"idle"].duplicate()
var _rate := 8.0
var _state: StringName = IDLE
var _firing := false
var _speed := 0.0
var _phase := 0.0
var _t := 0.0
var _state_t := 0.0
var _recoil := 0.0
var _mat := ShaderMaterial.new()
var _boot_base := Color(0.12, 0.12, 0.14)   # boots wear the trim colour; weather tints blend from it
var _ground := &""
var _ground_amt := 0.0     # 0..1, eased toward its target
var _ground_goal := 0.0
var _dark_col := Color(0.2, 0.2, 0.22)
var _low := false
var _parts: Array = []   # [MeshInstance3D, part name, side]

var _body: Node3D       # pivots at the hips; crouch, lean, fall act here
var _torso: MeshInstance3D
var _legs: Array[Node3D] = []     # thigh pivots at the hips (left, right)
var _knees: Array[Node3D] = []    # shin pivots
var _boots: Array[Node3D] = []    # boot pivots at the ankles
var _arms: Array[Node3D] = []     # shoulder pivots (left -X, right +X); child 1 the elbow, child 2 the hand marker
var _elbows: Array[Node3D] = []
var _rifle: Node3D      # pivot at the middle of the receiver
var _mag: MeshInstance3D
var _muzzle: Marker3D


func _init() -> void:
	_mat.shader = SHADER
	_mat.set_shader_parameter("leg_col", _dark_col)
	_mat.set_shader_parameter("boot_col", _boot_base)
	_build()


func _part(parent: Node3D, part: String, pos := Vector3.ZERO, side := 1) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = SoldierParts.mesh(part, 1 if _low else 0, side)
	m.material_override = _mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	_parts.append([m, part, side])
	return m


func _build() -> void:
	_body = Node3D.new()
	_body.position = Vector3(0, BASE_Y, 0)
	add_child(_body)
	_torso = _part(_body, "body")                         # child 0
	var head := Marker3D.new()                            # child 1: the head, for the lean / fall checks
	head.position = SoldierParts.HEAD
	_body.add_child(head)
	for sx in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(SoldierParts.SHOULDER.x * sx, SoldierParts.SHOULDER.y, 0)
		_body.add_child(shoulder)
		_part(shoulder, "arm_up")                         # child 0
		var elbow := Node3D.new()                         # child 1
		elbow.position = Vector3(0, -SoldierParts.UPPER, 0)
		shoulder.add_child(elbow)
		_part(elbow, "forearm")
		var hand := Marker3D.new()                        # child 2: follows the glove (set in _apply_pose)
		shoulder.add_child(hand)
		_arms.append(shoulder)
		_elbows.append(elbow)
	for sx in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(SoldierParts.HIP_X * sx, SoldierParts.HIP_Y, 0)
		_body.add_child(hip)
		_part(hip, "thigh", Vector3.ZERO, int(sx))
		var knee := Node3D.new()
		knee.position = Vector3(0, -SoldierParts.THIGH, 0)
		hip.add_child(knee)
		_part(knee, "shin", Vector3.ZERO, int(sx))
		var boot := Node3D.new()
		boot.position = Vector3(0, -SoldierParts.SHIN, 0)
		knee.add_child(boot)
		_part(boot, "boot", Vector3.ZERO, int(sx))
		_legs.append(hip)
		_knees.append(knee)
		_boots.append(boot)
	_rifle = Node3D.new()
	_rifle.position = RIFLE_LOW
	_body.add_child(_rifle)
	_part(_rifle, "rifle")
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0, -0.7)
	_rifle.add_child(_muzzle)
	_mag = _part(_body, "mag")
	_apply_pose()


func head_height() -> float:
	return 1.85 - 0.9 * float(_pose["crouch"]) * 0.45


func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	set_team_color(main)
	if base.a > 0.0:
		_dark_col = base
	_mat.set_shader_parameter("base_col", _dark_col)
	_mat.set_shader_parameter("trim_col", trim)
	_boot_base = trim
	_tint_legs()


func set_team_color(color: Color) -> void:
	_mat.set_shader_parameter("main_col", color)
	_mat.set_shader_parameter("vest_col", color.darkened(0.28))
	_dark_col = color.darkened(0.5)


func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	if state != _state:
		_state = state
		_state_t = 0.0
		_target = POSES.get(state, POSES[&"idle"])
		_rate = 1.0 / maxf(blend, 0.02) * 2.2
	_firing = firing
	_speed = speed


## Weather ground cue: kind &"rain" / &"snow" (or &"" for none) and how deep in a patch he is (0..1).
func set_ground(kind: StringName, amount: float) -> void:
	if kind != &"":
		_ground = kind
	_ground_goal = amount if kind != &"" else 0.0


func get_muzzle() -> Node3D:
	return _muzzle


## LOW quality swaps every part for its cheap mesh (about 270 instead of 1100 triangles). The rig is the same.
func set_quality(low: bool) -> void:
	if low == _low:
		return
	_low = low
	for p in _parts:
		(p[0] as MeshInstance3D).mesh = SoldierParts.mesh(p[1], 1 if low else 0, p[2])


func triangle_count() -> int:
	var n := 0
	for p in _parts:
		n += SoldierParts.triangles((p[0] as MeshInstance3D).mesh)
	return n


func advance(delta: float) -> void:
	_t += delta
	_state_t += delta
	var par := get_parent()
	if par is SoldierActor:   # the viewer's Low tier turns the actor's ground_fx off: use the cheap meshes with it
		set_quality(not (par as SoldierActor).ground_fx)
	var k := 1.0 - exp(-_rate * delta)
	for key in _target:
		_pose[key] = lerpf(_pose[key], _target[key], k)
	_ground_amt = lerpf(_ground_amt, _ground_goal, 1.0 - exp(-4.0 * delta))
	_tint_legs()
	# Heavier stride in a patch: slower cadence.
	_phase += delta * (4.0 + minf(_speed, 8.0) * 1.3) * (1.0 - 0.3 * _ground_amt)
	if _firing:
		# Fake recoil kick, about 6 shots a second.
		_recoil = maxf(_recoil, 0.0)
		if fmod(_t, 0.16) < delta:
			_recoil = 1.0
	_recoil = maxf(_recoil - delta * 9.0, 0.0)
	_apply_pose()


func _tint_legs() -> void:
	var a := _ground_amt
	var rough := 1.0
	if _ground == &"snow":
		_mat.set_shader_parameter("leg_col", _dark_col.lerp(Color(0.88, 0.92, 0.97), 0.75 * a))
		_mat.set_shader_parameter("boot_col", _boot_base.lerp(Color(0.95, 0.97, 1.0), 0.7 * a))
	else:  # rain: dark, soaked, glossy, with a muddy blue cast
		_mat.set_shader_parameter("leg_col", _dark_col.lerp(Color(0.04, 0.07, 0.11), 0.65 * a))
		_mat.set_shader_parameter("boot_col", _boot_base.lerp(Color(0.05, 0.08, 0.12), 0.5 * a))
		rough = lerpf(1.0, 0.15, a)
	_mat.set_shader_parameter("leg_rough", rough)


# --- IK --------------------------------------------------------------------------------------------------------

## Two-bone chain from `origin` to `target` (same space) with segment lengths `l1`, `l2` and the middle joint pushed
## toward `pole`. Returns {basis: upper segment basis (its -Y runs along the segment), bend: rotation about the upper's
## local X that turns the lower segment (also hanging along -Y)}.
static func _ik(origin: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Dictionary:
	var d := target - origin
	var dist := clampf(d.length(), absf(l1 - l2) + 0.02, l1 + l2 - 0.005)
	var dh := d.normalized() if d.length() > 1e-5 else Vector3.DOWN
	var perp := pole - dh * pole.dot(dh)
	if perp.length() < 1e-4:
		perp = dh.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var ang := acos(cos_a)
	var joint := origin + dh * (l1 * cos_a) + perp * (l1 * sin(ang))
	var wrist := origin + dh * dist
	var u := (joint - origin).normalized()
	var f := (wrist - joint).normalized()
	var xa := dh.cross(perp).normalized()       # hinge axis: perpendicular to the bend plane
	var ya := -u
	var za := xa.cross(ya)
	var b := Basis(xa, ya, za)
	var fl := b.inverse() * f
	return {"basis": b, "bend": atan2(-fl.z, -fl.y)}


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# --- pose ------------------------------------------------------------------------------------------------------

func _apply_pose() -> void:
	var crouch: float = _pose["crouch"]
	var fall: float = _pose["fall"]
	var stride: float = _pose["stride"]
	var side: float = _pose["side"]
	var hopv: float = _pose["hop"]
	var hop := absf(sin(_t * 9.0)) * 0.35 * hopv
	var bob := absf(sin(_phase)) * 0.07 * stride
	var breathe := sin(_t * 2.2) * 0.006 * (1.0 - stride)
	var lean: float = float(_pose["lean"]) + 0.14 * _ground_amt * clampf(_speed, 0.0, 1.0)
	_body.position = Vector3(-side * 0.32, BASE_Y - (crouch + 0.07 * _ground_amt) * 0.38 + bob + hop - fall * 0.7 + breathe, 0)
	_body.rotation = Vector3(-lean - fall * 1.45, 0.0, side * 0.28 + fall * 0.25)
	var up: float = _pose["rifle"]
	if _firing and _state != RELOAD and _state != DEATH:
		up = maxf(up, 1.0)
	_pose_legs(crouch, fall, stride, side, hopv, up)
	_pose_rifle_and_arms(up, fall, hopv)


## Feet are targets in model space (planted on the floor), converted into body space so the legs follow the body.
func _pose_legs(crouch: float, fall: float, stride: float, side: float, hopv: float, up: float) -> void:
	var inv := _body.basis.inverse()
	var blade := clampf(up, 0.0, 1.0) * 0.14 + crouch * 0.12     # left foot forward, right back when ready to shoot
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var fz := -blade if i == 0 else blade * 0.7     # left foot forward (-Z), right foot back
		var fx := 0.15 * sx * (1.0 + 0.5 * side + 0.35 * crouch)
		var fy := SoldierParts.ANKLE_H
		var toe := 0.0
		if stride > 0.01:
			var p := fposmod(_phase / TAU + 0.5 * float(i), 1.0)
			var s := 0.36
			var swing := 0.38
			var z := 0.0
			var lift := 0.0
			if p < swing:
				var q := p / swing
				z = lerpf(s, -s, _smooth(q))        # +z is behind: the swing foot comes from behind to the front
				lift = sin(PI * q) * 0.2
				toe = -0.45 * sin(PI * q)
			else:
				var q2 := (p - swing) / (1.0 - swing)
				z = lerpf(-s, s, q2)               # stance: the foot slides back under the body
			fz = lerpf(fz, z, stride)
			fy += lift * stride
			toe *= stride
		var hop := absf(sin(_t * 9.0)) * 0.35 * hopv
		fy += hop * 0.6 + fall * 0.1
		var dead_splay := fall * (0.08 * sx)
		var ankle_model := Vector3(fx + dead_splay, fy, fz + fall * 0.15 * sx)
		var tgt := inv * (ankle_model - _body.position)
		var hip := _legs[i].position
		# Knee forward; when lying flat the knees point at the ground, which is the same plane.
		var r := _ik(hip, tgt, SoldierParts.THIGH, SoldierParts.SHIN, Vector3(0.12 * sx, 0.0, -1.0))
		_legs[i].basis = r["basis"]
		_knees[i].rotation = Vector3(r["bend"], 0.0, 0.0)
		# boots stay level with the floor (plus the toe-off), whatever the shin does
		var shin_b: Basis = (r["basis"] as Basis) * Basis(Vector3.RIGHT, float(r["bend"]))
		var level := inv * Basis(Vector3.RIGHT, toe)
		if fall > 0.0:
			level = Basis(Vector3.RIGHT, -0.2 * fall) * inv
		_boots[i].basis = shin_b.inverse() * level


func _rifle_xform(up: float, hopv: float) -> Transform3D:
	var w := clampf(up, 0.0, 1.0)
	var pos := RIFLE_LOW.lerp(RIFLE_UP, w)
	var pitch := lerpf(-0.7, 0.0, w)
	var roll := 0.0
	var yaw := 0.0
	if up > 1.0:
		# celebrate: rifle thrust overhead in the right hand
		var k := up - 1.0
		pos = RIFLE_UP.lerp(Vector3(0.36, 1.3, -0.08), k)
		pitch = lerpf(0.0, 1.35, k) + sin(_t * 9.0) * 0.08 * hopv
		roll = -0.1 * k
	if _state == RELOAD:
		# canted and held a little higher so the left hand can reach the mag well
		pos = Vector3(0.14, 0.62, -0.28)
		pitch = 0.3
		roll = -0.45
		yaw = 0.05
	elif _state == DEATH:
		pitch = -0.2
	pos += Vector3(0, 0, _recoil * 0.035)
	pitch += _recoil * 0.07
	var b := Basis.from_euler(Vector3(pitch, yaw, roll))
	return Transform3D(b, pos)


func _pose_rifle_and_arms(up: float, fall: float, hopv: float) -> void:
	var rx := _rifle_xform(up, hopv)
	var swayz := 0.0
	if float(_pose["stride"]) > 0.01:
		# carried rifle bounces with the stride
		rx.origin += Vector3(sin(_phase * 0.5) * 0.015, absf(sin(_phase)) * 0.03, 0) * float(_pose["stride"])
		swayz = sin(_phase) * 0.04 * float(_pose["stride"])
		rx.basis = rx.basis * Basis(Vector3.BACK, swayz)
	_rifle.transform = rx
	var grip_r := rx * GRIP_R
	var grip_l := rx * GRIP_L
	var mag_attached := true
	var mag_xf := rx * Transform3D(Basis.IDENTITY, MAG_WELL)
	var celebrate := up > 1.0
	if celebrate:
		# left fist punches the air
		grip_l = Vector3(-0.42, 1.45 + sin(_t * 9.0 + 1.0) * 0.08, -0.12)
	if _state == RELOAD:
		var ph := fposmod(_state_t, RELOAD_PERIOD) / RELOAD_PERIOD
		var well := rx * (MAG_WELL + Vector3(0, -0.1, 0))
		var low_well := well + Vector3(-0.04, -0.2, 0.06)
		var hold := POUCH
		if ph < 0.12:
			grip_l = grip_l.lerp(well, _smooth(ph / 0.12))
		elif ph < 0.3:
			var q := _smooth((ph - 0.12) / 0.18)
			grip_l = well.lerp(low_well, q * 0.6).lerp(hold, q * 0.4 + 0.0)
			mag_attached = q < 0.25
		elif ph < 0.5:
			grip_l = hold
			mag_attached = false
		elif ph < 0.72:
			var q2 := _smooth((ph - 0.5) / 0.22)
			grip_l = hold.lerp(well, q2)
			mag_attached = false
		elif ph < 0.8:
			grip_l = well + Vector3(0, 0.0, 0.0)
			mag_attached = true
		else:
			grip_l = well.lerp(rx * GRIP_L, _smooth((ph - 0.8) / 0.2))
			mag_attached = true
		if not mag_attached:
			mag_xf = Transform3D(Basis.from_euler(Vector3(0.1, 0, 0.1)), grip_l + Vector3(0, 0.07, 0))
		if ph >= 0.12 and ph < 0.17:
			mag_attached = true
		elif ph >= 0.72 and ph < 0.8:
			var q3 := _smooth((ph - 0.72) / 0.08)
			mag_xf = Transform3D(Basis.from_euler(Vector3(0.1, 0, 0.1)), grip_l + Vector3(0, 0.07, 0)).interpolate_with(rx * Transform3D(Basis.IDENTITY, MAG_WELL), q3)
			mag_attached = false
	_mag.transform = mag_xf
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var target := grip_l if i == 0 else grip_r
		var sh := _arms[i].position
		# the hand is a little beyond the wrist: aim the wrist a hand's length short of the grip
		var dir := (target - sh).normalized()
		var wrist := target - dir * SoldierParts.HAND
		var pole := Vector3(0.55 * sx, -1.0, 0.5)
		if celebrate:
			pole = Vector3(1.0 * sx, -0.3, 0.4)
		elif fall > 0.1:
			pole = Vector3(sx, 0.0, 0.2)
		var r := _ik(sh, wrist, SoldierParts.UPPER, SoldierParts.FORE, pole)
		_arms[i].basis = r["basis"]
		_elbows[i].rotation = Vector3(r["bend"], 0.0, 0.0)
		# hand marker: wrist plus the glove, in shoulder space
		var hand_pos: Vector3 = _elbows[i].position + (Basis(Vector3.RIGHT, float(r["bend"])) * Vector3(0, -(SoldierParts.FORE + SoldierParts.HAND), 0))
		(_arms[i].get_child(2) as Node3D).position = hand_pos
	if fall > 0.1:
		# fallen: arms flop outward and the rifle slips out of the hands
		var k := clampf(fall, 0.0, 1.0)
		for i in 2:
			var sx2 := -1.0 if i == 0 else 1.0
			var r2 := _ik(_arms[i].position, _arms[i].position + Vector3(0.45 * sx2, -0.15, -0.45), SoldierParts.UPPER, SoldierParts.FORE, Vector3(sx2, -0.5, 0.3))
			_arms[i].basis = (_arms[i].basis as Basis).slerp(r2["basis"], k)
			_elbows[i].rotation = Vector3(lerpf(_elbows[i].rotation.x, float(r2["bend"]), k), 0.0, 0.0)
			(_arms[i].get_child(2) as Node3D).position = _elbows[i].position + (Basis(Vector3.RIGHT, _elbows[i].rotation.x) * Vector3(0, -(SoldierParts.FORE + SoldierParts.HAND), 0))
		_rifle.position = _rifle.position.lerp(Vector3(0.45, 0.0, -0.5), k * 0.8)
		_rifle.rotation = _rifle.rotation.lerp(Vector3(-0.1, 0.5, 1.2), k * 0.8)
		_mag.transform = _rifle.transform * Transform3D(Basis.IDENTITY, MAG_WELL)
