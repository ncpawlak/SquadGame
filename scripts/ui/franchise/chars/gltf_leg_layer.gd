class_name GltfLegLayer
extends SkeletonModifier3D
## GltfSoldierModel's leg layer: poses the hips and legs from the gait clip for his speed and direction under an
## upper-body clip (see the model's LEG_LAYER_CLIPS), before GltfFootPlant and GltfRifleRig.
## A STEADY clip's hips turn only the legs: the spine is turned back by as much, so the upper body (the rifle) keeps the
## upper-body clip's aim. limp_walk is an unarmed limp whose hips twist and roll the torso some 60 degrees.

const STEADY := [&"limp_walk"]

const LEG_BONES := GltfSoldierModel.LEG_BONES

var model: GltfSoldierModel
var _bones := {}             # bone name -> index
var _tracks := {}            # clip -> {bone name: [rotation track, position track]}
var _spine := -1

func setup(m: GltfSoldierModel) -> void:
	model = m
	for b in LEG_BONES:
		_bones[b] = m._skel.find_bone("mixamorig_" + b)
	_spine = m._skel.find_bone("mixamorig_Spine")

func _clip_tracks(clip: StringName) -> Dictionary:
	if not _tracks.has(clip):
		var a := model._anim.get_animation(clip)
		var d := {}
		for i in a.get_track_count():
			var bone := String(a.track_get_path(i).get_concatenated_subnames()).trim_prefix("mixamorig_")
			if not bone in LEG_BONES:
				continue
			if not d.has(bone):
				d[bone] = [-1, -1]
			if a.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				d[bone][0] = i
			elif a.track_get_type(i) == Animation.TYPE_POSITION_3D:
				d[bone][1] = i
		_tracks[clip] = d
	return _tracks[clip]

func _process_modification_with_delta(_delta: float) -> void:
	var w := model._legs_w
	if w <= 0.0 or model._legs_clip == &"":
		return
	var sk := get_skeleton()
	var a := model._anim.get_animation(model._legs_clip)
	var t := model._legs_phase * a.length
	var tr := _clip_tracks(model._legs_clip)
	var steady := model._legs_clip in STEADY and _spine >= 0
	for b in tr:
		var i: int = _bones[b]
		if i < 0:
			continue
		if tr[b][0] >= 0:
			var was := sk.get_bone_pose_rotation(i)
			var now := was.slerp(a.rotation_track_interpolate(tr[b][0], t), w)
			sk.set_bone_pose_rotation(i, now)
			if steady and b == "Hips":
				sk.set_bone_pose_rotation(_spine, (now.inverse() * was * sk.get_bone_pose_rotation(_spine)).normalized())
		if tr[b][1] >= 0:
			sk.set_bone_pose_position(i, sk.get_bone_pose_position(i).lerp(a.position_track_interpolate(tr[b][1], t), w))
