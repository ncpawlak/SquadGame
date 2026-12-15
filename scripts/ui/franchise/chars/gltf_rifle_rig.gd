class_name GltfRifleRig
extends SkeletonModifier3D
## GltfSoldierModel's rifle rig: places the M4 each frame after the clip and IKs the arms onto it (see the model's
## header). Its tuning constants live on the model.

const ELBOW_FOLLOW := GltfSoldierModel.ELBOW_FOLLOW
const AIM_FIX_MAX := GltfSoldierModel.AIM_FIX_MAX
const AIM_FIX_RATE := GltfSoldierModel.AIM_FIX_RATE
const FINGERS := GltfSoldierModel.FINGERS
const HINGE_LOCAL := GltfSoldierModel.HINGE_LOCAL
const LEFT_CURL := GltfSoldierModel.LEFT_CURL
const LEFT_CURL_FULL := GltfSoldierModel.LEFT_CURL_FULL
const POCKET := GltfSoldierModel.POCKET
const RIFLE_BUTT := GltfSoldierModel.RIFLE_BUTT
const RIFLE_GRIP := GltfSoldierModel.RIFLE_GRIP
const RIFLE_MUZZLE := GltfSoldierModel.RIFLE_MUZZLE
const RIFLE_SCALE := GltfSoldierModel.RIFLE_SCALE
const RIG_RATE := GltfSoldierModel.RIG_RATE
const RIGHT_CURL := GltfSoldierModel.RIGHT_CURL
const THUMB_CURL := GltfSoldierModel.THUMB_CURL
const TORSO_HALF := GltfSoldierModel.TORSO_HALF
const WRIST_TWIST_SHARE := GltfSoldierModel.WRIST_TWIST_SHARE

var model: GltfSoldierModel
var weights := Vector2(-1, -1)    # (two-hand, shoulder); negative until the first frame snaps them
var _bones := {}
var _full_hands := false
var _rest_rel := {}
var _upper_rel := {}
var _fore_dir := {}
var _fix := Quaternion.IDENTITY   # the barrel's current swing onto the aim point (skeleton space)

func setup(m: GltfSoldierModel) -> void:
	model = m
	var sk := m._skel
	for b in ["RightArm", "RightForeArm", "RightHand", "LeftArm", "LeftForeArm", "LeftHand", "Spine2", "Neck",
			"LeftHandIndex1", "LeftHandIndex2", "LeftHandIndex3"]:
		_bones[b] = sk.find_bone("mixamorig_" + b)
	for side in ["Left", "Right"]:
		var ur := sk.get_bone_global_rest(_bones[side + "Arm"]).basis.orthonormalized()
		var frt := sk.get_bone_global_rest(_bones[side + "ForeArm"])
		var fr := frt.basis.orthonormalized()
		var hrt := sk.get_bone_global_rest(_bones[side + "Hand"])
		var hr := hrt.basis.orthonormalized()
		_rest_rel[side] = fr.inverse() * hr
		_upper_rel[side] = ur.inverse() * fr
		_fore_dir[side] = (fr.inverse() * (hrt.origin - frt.origin)).normalized()
	_full_hands = sk.find_bone("mixamorig_LeftHandPinky1") >= 0 and sk.find_bone("mixamorig_RightHandPinky1") >= 0
	if _full_hands:
		for side in ["Left", "Right"]:
			for f in FINGERS + ["Thumb"]:
				for i in 3:
					var b: String = "%sHand%s%d" % [side, f, i + 1]
					_bones[b] = sk.find_bone("mixamorig_" + b)

func snap() -> void:
	weights = Vector2(-1, -1)
	_fix = Quaternion.IDENTITY

## The rifle swung (about its butt when shouldered, else its grip) so the barrel points at the model's aim_point, by
## at most AIM_FIX_MAX and eased in at AIM_FIX_RATE; the arms' IK then follows it. Two-handed holds only.
func _aim_fix(sk: Skeleton3D, rifle: Transform3D, delta: float) -> Transform3D:
	var want := Quaternion.IDENTITY
	if model.aim_point.x < INF and weights.x > 0.0:
		var to := sk.global_transform.affine_inverse() * model.aim_point - rifle * (RIFLE_MUZZLE * RIFLE_SCALE)
		var have := -rifle.basis.x.normalized()
		var axis := have.cross(to)
		if to.length() > 0.5 and axis.length_squared() > 1e-10:
			want = Quaternion(axis.normalized(), minf(have.angle_to(to), AIM_FIX_MAX) * weights.x)
	_fix = _fix.slerp(want, 1.0 - exp(-AIM_FIX_RATE * delta))
	if _fix.is_equal_approx(Quaternion.IDENTITY):
		return rifle
	var pivot := rifle * (RIFLE_GRIP.lerp(RIFLE_BUTT, clampf(weights.y, 0.0, 1.0)) * RIFLE_SCALE)
	var b := Basis(_fix)
	return Transform3D(b * rifle.basis, pivot + b * (rifle.origin - pivot))

func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	var target := model.rig_targets()
	if weights.x < 0.0:
		weights = target
	else:
		weights = weights.move_toward(target, delta * RIG_RATE)
	var g := func(b: String) -> Transform3D: return sk.get_bone_global_pose(_bones[b])
	var rh: Transform3D = g.call("RightHand")
	var lh: Transform3D = g.call("LeftHand")
	var in_hand := rh * GltfSoldierModel._rifle_in_hand
	var rifle := in_hand
	if weights.x > 0.0:
		var rp := model._palm("Right")
		var two := GltfSoldierModel.two_hand_rifle(rp, model._palm("Left"), in_hand.basis.y)
		if weights.y > 0.0:
			two.origin += (_pocket(g) - two * (RIFLE_BUTT * RIFLE_SCALE)) * weights.y
		rifle = in_hand.interpolate_with(two, weights.x)
	rifle = _aim_fix(sk, rifle, delta)
	rifle = rifle.translated_local(Vector3(model.kick_offset(), 0, 0))
	model._rifle.transform = rifle
	_reach("Right", rifle * GltfSoldierModel._right_in_rifle)
	if _full_hands:
		_fist("Right", RIGHT_CURL, 1.0)
	if weights.x > 0.0:
		_reach("Left", lh.interpolate_with(rifle * GltfSoldierModel._left_in_rifle, weights.x))
		if _full_hands:
			_fist("Left", LEFT_CURL_FULL, weights.x)
		else:
			_curl(rifle.basis * Vector3.DOWN, weights.x)

## Closes every finger of a full hand toward its palm by `curl` per joint (scaled by `w`), and the thumb across
## it. The palm normal comes from the knuckle line and finger direction, so it follows whatever the IK did.
func _fist(side: String, curl: Array, w: float) -> void:
	var palm: Vector3 = model._hand_frame(side)[2]
	for f in FINGERS:
		_bend(side + "Hand" + f, palm, curl, w)
	_bend(side + "HandThumb", palm, THUMB_CURL, w)

## Turns each joint of a finger chain about (its direction x palm normal), which swings it toward the palm.
func _bend(chain: String, palm: Vector3, curl: Array, w: float) -> void:
	var sk := get_skeleton()
	for i in 3:
		var b: int = _bones["%s%d" % [chain, i + 1]]
		if b < 0:
			continue
		var g := sk.get_bone_global_pose(b)
		var child: int = _bones["%s%d" % [chain, i + 2]] if i < 2 else -1
		var tip := sk.get_bone_global_pose(child).origin if child >= 0 else g.origin + g.basis.y.normalized()
		var axis := (tip - g.origin).cross(palm)
		if axis.length_squared() < 1e-10:
			continue
		sk.set_bone_global_pose(b, Transform3D(Basis(axis.normalized(), curl[i] * w) * g.basis, g.origin))

## Wraps the left fingers round the foregrip: each index joint (the other fingers are skinned to it) turns about
## `axis` (fingers forward, palm right: the rifle's down) by its LEFT_CURL angle, compounding like a real fist.
func _curl(axis: Vector3, w: float) -> void:
	var sk := get_skeleton()
	for i in 3:
		var b: int = _bones["LeftHandIndex%d" % (i + 1)]
		var g := sk.get_bone_global_pose(b)
		sk.set_bone_global_pose(b, Transform3D(Basis(axis, LEFT_CURL[i] * w) * g.basis, g.origin))

## The right shoulder pocket from the chest's current axes.
func _pocket(g: Callable) -> Vector3:
	var ra: Vector3 = g.call("RightArm").origin
	var la: Vector3 = g.call("LeftArm").origin
	var up: Vector3 = (g.call("Neck").origin - g.call("Spine2").origin).normalized()
	var right := ra - la
	right = (right - up * right.dot(up)).normalized()
	var fwd := up.cross(right)
	return ra + right * POCKET.x + up * POCKET.y + fwd * POCKET.z

## The elbow direction (round its circle about the shoulder-wrist line) nearest `pole` that keeps the elbow out of
## the chest (an ellipse round Spine2 in the chest's right / forward plane) and no higher than the shoulder.
func _clear_elbow(a: Vector3, dir: Vector3, cos_a: float, l1: float, pole: Vector3) -> Vector3:
	var sk := get_skeleton()
	var c := sk.get_bone_global_pose(_bones["Spine2"]).origin
	var up := (sk.get_bone_global_pose(_bones["Neck"]).origin - c).normalized()
	var right := sk.get_bone_global_pose(_bones["RightArm"]).origin - sk.get_bone_global_pose(_bones["LeftArm"]).origin
	right = (right - up * right.dot(up)).normalized()
	var fwd := up.cross(right)
	var centre := a + dir * (l1 * cos_a)
	var radius := l1 * sqrt(1.0 - cos_a * cos_a)
	for i in 37:
		var p := pole if i == 0 else Basis(dir, deg_to_rad(5.0 * ceili(i / 2.0) * (1 - 2 * (i % 2)))) * pole
		var rel := centre + p * radius - c
		var x := rel.dot(right) / TORSO_HALF.x
		var z := (rel.dot(fwd) - TORSO_HALF.z) / TORSO_HALF.y
		if x * x + z * z >= 1.0 and (centre + p * radius - a).dot(up) <= 0.0:
			return p
	return pole

## Two-bone IK: bends the arm (keeping its elbow's side) so the hand bone lands on `target`.
func _reach(side: String, target: Transform3D) -> void:
	var sk := get_skeleton()
	var upper: int = _bones[side + "Arm"]
	var lower: int = _bones[side + "ForeArm"]
	var end: int = _bones[side + "Hand"]
	var gu := sk.get_bone_global_pose(upper)
	var gl := sk.get_bone_global_pose(lower)
	var a := gu.origin
	var b := gl.origin
	var c := sk.get_bone_global_pose(end).origin
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var to := target.origin - a
	var d := clampf(to.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := to.normalized()
	var pole := (b - a) - dir * (b - a).dot(dir)
	if pole.length_squared() < 1e-8:
		return
	pole = pole.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var wrist := a + dir * d
	# Swing the elbow round its circle toward where the forearm would point straight along the hand (no wrist
	# bend), from the clip's elbow by ELBOW_FOLLOW, never lifting it above the shoulder's level.
	var rest: Basis = _rest_rel[side]
	var hand_rot := target.basis.orthonormalized()
	var along := hand_rot * (rest.inverse() * Vector3.UP)
	var ideal := -(along - dir * along.dot(dir))
	if ideal.length_squared() > 1e-6:
		pole = pole.slerp(ideal.normalized(), ELBOW_FOLLOW[side])
	pole = _clear_elbow(a, dir, cos_a, l1, pole)
	var elbow := a + dir * (l1 * cos_a) + pole * (l1 * sqrt(1.0 - cos_a * cos_a))
	var ud := (elbow - a).normalized()
	var n := ud.cross((wrist - elbow).normalized())
	var up_b: Basis
	if n.length_squared() > 1e-6:
		# Roll the upper arm so its elbow hinge axis (as the clips bend it) is normal to the arm's bend plane;
		# otherwise the elbow bends sideways and the biceps folds into the chest.
		var h: Vector3 = HINGE_LOCAL[side]
		var want := Basis(ud, n.normalized(), ud.cross(n.normalized()))
		var have := Basis(Vector3.UP, h, Vector3.UP.cross(h))
		up_b = (want * have.inverse()) * Basis.from_scale(gu.basis.get_scale())
	else:
		up_b = Basis(Quaternion((b - a).normalized(), ud)) * gu.basis
	sk.set_bone_global_pose(upper, Transform3D(up_b, a))
	# The elbow is a hinge: the forearm keeps its rest roll relative to the upper arm, just bent onto the new
	# forearm line. The hand's twist about that line (pronation) is then split between the forearm and the wrist,
	# as the rig has no forearm twist bones and either joint alone would collapse (candy-wrapper).
	var axis := (wrist - elbow).normalized()
	var hinge: Basis = up_b.orthonormalized() * _upper_rel[side]
	hinge = Basis(Quaternion((hinge * _fore_dir[side]).normalized(), axis)) * hinge
	var w := Quaternion(hand_rot * (hinge * rest).inverse())
	var twist := wrapf(2.0 * atan2(Vector3(w.x, w.y, w.z).dot(axis), w.w), -PI, PI)
	var fore := Basis(axis, twist * WRIST_TWIST_SHARE) * hinge
	sk.set_bone_global_pose(lower, Transform3D(fore * Basis.from_scale(gl.basis.get_scale()), elbow))
	sk.set_bone_global_pose(end, Transform3D(target.basis, wrist))
