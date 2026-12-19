class_name GltfTurnStep
extends SkeletonModifier3D
## GltfSoldierModel's turn in place: standing (or kneeling) still, his feet keep their own yaw while his aim turns, and
## the spine twists the difference (his chest, arms, head and rifle on the aim, his hips and legs where they stand). Once
## the twist passes TURN_AT the feet step round to the aim (a short procedural step: one foot lifts and swings round,
## then the other, each held where it stood until its turn, so nothing slides); past TWIST_MAX the feet are dragged so
## the upper body never twists further. Moving, the feet follow the body. The hitboxes sit on the bones after this, so
## an elbow turned past cover is exactly where it is drawn.
##
## The hook for clips: when the scene has a TURN_CLIPS entry (e.g. Mixamo "Rifle Turn Left" re-targeted as
## rifle_turn_left, in place), its leg tracks pose the step instead of the procedural swing, played over STEP_TIME; the
## turn itself stays the rig's, so the clip's own hip yaw is not used.
## Runs after GltfFootPlant and before GltfAimPitch (whose pitch axis follows the twist).

const TURN_AT := deg_to_rad(60.0)
const TWIST_MAX := deg_to_rad(75.0)
const STEP_TIME := 0.38
const STEP_LIFT := 0.09
## How fast the feet come round under him once he moves (1/s).
const FOLLOW_RATE := 12.0
## The clips (set_state's still poses) over which the feet keep their own yaw; anything else turns him whole.
const STILL_CLIPS := [&"idle", &"idle_aiming", &"crouch", &"crouch_aiming", &"reload", &"reload_crouched",
	&"stand_to_crouch", &"crouch_to_stand"]
const TURN_CLIPS := {"left": &"rifle_turn_left", "right": &"rifle_turn_right",
	"crouch_left": &"crouch_turn_left", "crouch_right": &"crouch_turn_right"}

var model: GltfSoldierModel
## His feet's yaw minus his body's (radians): the rig turns by it and the spine twists it back.
var offset := 0.0
var _feet := NAN      # the feet's world yaw
var _step := -1.0     # the step's progress 0..1 (below 0: not stepping)
var _from := 0.0      # the feet's world yaw when the step began
var _left_first := true
var _clip := &""      # the turn clip posing this step (&"": procedural)
var _spine: Array[int] = []
var _legs := []       # [up leg, leg, foot] for the left then the right leg


func setup(m: GltfSoldierModel) -> void:
	model = m
	for b in ["Spine", "Spine1", "Spine2"]:
		var i := m._skel.find_bone("mixamorig_" + b)
		if i >= 0:
			_spine.append(i)
	for side in ["Left", "Right"]:
		var leg := []
		for b in ["UpLeg", "Leg", "Foot"]:
			leg.append(m._skel.find_bone("mixamorig_%s%s" % [side, b]))
		if not leg.has(-1):
			_legs.append(leg)


## Stepping now (for tests and tools).
func stepping() -> bool:
	return _step >= 0.0


## The turn clip used for a step to the left / right, or &"" (procedural) when the scene has none.
func turn_clip(left: bool, crouched: bool) -> StringName:
	var c: StringName = TURN_CLIPS["%s%s" % ["crouch_" if crouched else "", "left" if left else "right"]]
	return c if model._anim.has_animation(c) else &""


## Each frame from the model's advance(): moves the feet and returns `offset`, the rig's extra yaw. Before the model's
## _ready has set it up (advanced while still out of the tree) there are no feet to turn yet.
func tick(delta: float) -> float:
	if model == null:
		return 0.0
	var y := _body_yaw()
	if is_nan(_feet) or not _still():
		_step = -1.0
		_feet = y if is_nan(_feet) else lerp_angle(_feet, y, 1.0 - exp(-FOLLOW_RATE * delta))
	else:
		if _step < 0.0 and absf(angle_difference(y, _feet)) > TURN_AT:
			_step = 0.0
			_from = _feet
			_left_first = angle_difference(_feet, y) > 0.0   # turning left: the left foot leads
			_clip = turn_clip(_left_first, model._crouched)
		if _step >= 0.0:
			_step += delta / STEP_TIME
			if _step >= 1.0:
				_step = -1.0
				_feet = y
			else:
				_feet = lerp_angle(_from, y, smoothstep(0.0, 1.0, _step))
		var f := angle_difference(y, _feet)
		if absf(f) > TWIST_MAX:
			_feet = y + signf(f) * TWIST_MAX
	offset = angle_difference(y, _feet)
	return offset


func _body_yaw() -> float:
	if not model.is_inside_tree():
		return 0.0
	var z := model.global_basis.orthonormalized().z
	return atan2(z.x, z.z)


func _still() -> bool:
	return model._state != SoldierModel.DEATH and model._standby == GltfSoldierModel.Standby.OFF \
		and model._clip in STILL_CLIPS and model._speed < GltfSoldierModel.LEG_MIN_SPEED


func _process_modification_with_delta(_delta: float) -> void:
	if model._state == SoldierModel.DEATH:   # the death clip and its turn take him whole
		offset = 0.0
		_step = -1.0
		_feet = NAN
		return
	if (absf(offset) < 0.001 and _step < 0.0) or _spine.is_empty():
		return
	var sk := get_skeleton()
	# Skeleton space turns with the rig (feet); the spine turns back by -offset so the chest is on the aim.
	var turn := Basis(Vector3.UP, -offset / _spine.size())
	for b in _spine:
		var g := sk.get_bone_global_pose(b)
		sk.set_bone_global_pose(b, Transform3D(turn * g.basis, g.origin))
	if _step < 0.0 or _legs.size() < 2:
		return
	if _clip != &"":
		_pose_clip(sk)
		return
	var lift := STEP_LIFT * (0.6 if model._crouched else 1.0)
	var y := _feet - offset   # his body's yaw
	for i in 2:
		var first := (i == 0) == _left_first
		var s := clampf((_step if first else _step - 0.4) / 0.6, 0.0, 1.0)
		var want := lerp_angle(_from, y, smoothstep(0.0, 1.0, s))   # where this foot stands now (world yaw)
		var c := sk.get_bone_global_pose(_legs[i][2]).origin
		var flat := Vector3(c.x, 0.0, c.z)
		var off := Basis(Vector3.UP, angle_difference(_feet, want)) * flat - flat
		off.y = sin(PI * s) * lift
		model._plant_mod._shift(sk, _legs[i], off)


## The turn clip's leg tracks (not the hips' yaw: the rig turns him) at the step's progress.
func _pose_clip(sk: Skeleton3D) -> void:
	var a := model._anim.get_animation(_clip)
	var tr := model._legs_mod._clip_tracks(_clip)
	for b: String in tr:
		var i := sk.find_bone("mixamorig_" + b)
		if i >= 0 and b != "Hips" and tr[b][0] >= 0:
			sk.set_bone_pose_rotation(i, a.rotation_track_interpolate(tr[b][0], _step * a.length))
