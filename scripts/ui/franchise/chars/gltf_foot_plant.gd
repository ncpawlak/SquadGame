class_name GltfFootPlant
extends SkeletonModifier3D
## GltfSoldierModel's foot plant: pins planted feet to the ground while he walks (see the model's PLANT_HEIGHT),
## after GltfLegLayer and before GltfRifleRig. Its tuning constants live on the model.

const PLANT_HEIGHT := GltfSoldierModel.PLANT_HEIGHT
const PLANT_REACH := GltfSoldierModel.PLANT_REACH
const PLANT_FADE := GltfSoldierModel.PLANT_FADE
const PLANT_RATE := GltfSoldierModel.PLANT_RATE

## stride_speed per body and clip ("<animation id>:<leg length>" -> model m/s): measured once, shared by every soldier.
static var _strides := {}

var model: GltfSoldierModel
var weight := 0.0
var _legs := []     # per foot: [up leg, leg, foot, toe] bone indices
var _locked := []   # per foot: planted now
var _pin := []      # per foot: where the planted toe is held, world space
var _off := []      # per foot: the correction applied last frame (skeleton space), faded once the foot lifts

func setup(m: GltfSoldierModel) -> void:
	model = m
	for side in ["Left", "Right"]:
		var leg := []
		for b in ["UpLeg", "Leg", "Foot", "ToeBase"]:
			leg.append(m._skel.find_bone("mixamorig_%s%s" % [side, b]))
		if leg.has(-1):
			continue
		_legs.append(leg)
		_locked.append(false)
		_pin.append(Vector3.ZERO)
		_off.append(Vector3.ZERO)

## The gait clip driving the feet now (the leg layer's under an upper-body clip), or &"" when none is.
func _gait_clip() -> StringName:
	if model._legs_w > 0.0 and model._legs_clip != &"":
		return model._legs_clip
	return model._clip if GltfSoldierModel._is_gait(model._clip) else &""

func _process_modification_with_delta(delta: float) -> void:
	var clip := _gait_clip()
	weight = move_toward(weight, 1.0 if clip != &"" else 0.0, delta * PLANT_RATE)
	var sk := get_skeleton()
	var ground := GltfSoldierModel.stride_ground(model._anim.get_animation(clip), sk) if clip != &"" else -INF
	var to_world := sk.global_transform
	var to_skel := to_world.affine_inverse()
	for i in _legs.size():
		var leg: Array = _legs[i]
		var toe := sk.get_bone_global_pose(leg[3]).origin
		var low: bool = toe.y < ground + PLANT_HEIGHT
		if weight <= 0.0 or not low:
			_locked[i] = false
			_off[i] = _off[i].move_toward(Vector3.ZERO, delta * PLANT_REACH / PLANT_FADE)
		else:
			if not _locked[i]:
				_locked[i] = true
				_pin[i] = to_world * (toe + _off[i])    # lands where the faded correction has it: no pop
			var want: Vector3 = to_skel * _pin[i] - toe
			want.y = 0.0
			if want.length() > PLANT_REACH:
				_pin[i] = to_world * (toe + _off[i])
				want = _off[i]
			_off[i] = want
		if _off[i].length_squared() > 1e-8:
			_shift(sk, leg, _off[i] * weight)

## Moves the foot by `off` (skeleton space), keeping its animated orientation, by bending the hip and knee.
func _shift(sk: Skeleton3D, leg: Array, off: Vector3) -> void:
	var gu := sk.get_bone_global_pose(leg[0])
	var gl := sk.get_bone_global_pose(leg[1])
	var gf := sk.get_bone_global_pose(leg[2])
	var a := gu.origin
	var b := gl.origin
	var c := gf.origin
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var to := c + off - a
	var d := clampf(to.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := to.normalized()
	var pole := (b - a) - dir * (b - a).dot(dir)
	if pole.length_squared() < 1e-10:
		pole = gu.basis.z.normalized()
	pole = pole.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var knee := a + dir * (l1 * cos_a) + pole * (l1 * sqrt(1.0 - cos_a * cos_a))
	var ankle := a + dir * d
	var swing_u := Quaternion((b - a).normalized(), (knee - a).normalized())
	sk.set_bone_global_pose(leg[0], Transform3D(Basis(swing_u) * gu.basis, a))
	var lower := Basis(swing_u) * gl.basis
	var swing_l := Quaternion((Basis(swing_u) * (c - b)).normalized(), (ankle - knee).normalized())
	sk.set_bone_global_pose(leg[1], Transform3D(Basis(swing_l) * lower, knee))
	sk.set_bone_global_pose(leg[2], Transform3D(gf.basis, ankle))


## [stride speed, planted toe height] of `anim` on `skel`, measured once per body and clip.
static func stride(anim: Animation, skel: Skeleton3D) -> Vector2:
	if anim == null:
		return Vector2.ZERO
	var feet := []
	for side in ["Left", "Right"]:
		var b := skel.find_bone("mixamorig_%sToeBase" % side)
		if b < 0:
			return Vector2(anim.get_meta("speed", 0.0), 0.0)
		feet.append(b)
	var leg := skel.get_bone_global_rest(feet[0]).origin.distance_to(skel.get_bone_global_rest(0).origin)
	var key := "%d:%.4f" % [anim.get_instance_id(), leg]
	if _strides.has(key):
		return _strides[key]
	var tracks := {}    # bone -> [position track, rotation track, scale track]
	for t in anim.get_track_count():
		var b := skel.find_bone(anim.track_get_path(t).get_concatenated_subnames())
		if b < 0:
			continue
		if not tracks.has(b):
			tracks[b] = [-1, -1, -1]
		match anim.track_get_type(t):
			Animation.TYPE_POSITION_3D: tracks[b][0] = t
			Animation.TYPE_ROTATION_3D: tracks[b][1] = t
			Animation.TYPE_SCALE_3D: tracks[b][2] = t
	var n := 120
	var dt := anim.length / n
	var rows := []    # per sample: [left toe, right toe] in skeleton space
	for i in n + 1:
		var t := dt * i
		var row := []
		for f in feet:
			var xf := Transform3D()
			var b: int = f
			while b >= 0:
				xf = _bone_pose(anim, skel, tracks, b, t) * xf
				b = skel.get_bone_parent(b)
			row.append(xf.origin)
		rows.append(row)
	var low := INF
	for r in rows:
		low = minf(low, minf(r[0].y, r[1].y))
	var travel := Vector2.ZERO
	var time := 0.0
	for i in n:
		var k := 0 if rows[i][0].y <= rows[i][1].y else 1
		var a: Vector3 = rows[i][k]
		var c: Vector3 = rows[i + 1][k]
		if a.y < low + 0.03 and c.y < low + 0.03:
			travel += Vector2(c.x - a.x, c.z - a.z)
			time += dt
	var speed: float = travel.length() / time if time > 0.0 else float(anim.get_meta("speed", 0.0))
	_strides[key] = Vector2(speed, low)
	return _strides[key]


static func _bone_pose(anim: Animation, skel: Skeleton3D, tracks: Dictionary, b: int, t: float) -> Transform3D:
	var rest := skel.get_bone_rest(b)
	if not tracks.has(b):
		return rest
	var tr: Array = tracks[b]
	var pos := anim.position_track_interpolate(tr[0], t) if tr[0] >= 0 else rest.origin
	var rot := anim.rotation_track_interpolate(tr[1], t) if tr[1] >= 0 else rest.basis.get_rotation_quaternion()
	var scl := anim.scale_track_interpolate(tr[2], t) if tr[2] >= 0 else rest.basis.get_scale()
	return Transform3D(Basis(rot).scaled(scl), pos)
