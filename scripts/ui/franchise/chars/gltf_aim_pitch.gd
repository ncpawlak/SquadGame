class_name GltfAimPitch
extends SkeletonModifier3D
## GltfSoldierModel's aim pitch: bends Spine / Spine1 / Spine2 a third each about his right axis so his chest, arms, head
## and rifle point up or down at what he aims at (player mode's hint "pitch"). Runs after the foot plant and before the rifle
## rig, which then places the M4 in the bent hands.

const LIMIT := 0.8     # radians of bend at most, up or down
const RATE := 10.0     # how fast the bend follows the aim (1/s)

var model: GltfSoldierModel
var pitch := 0.0
var _spine: Array[int] = []

func setup(m: GltfSoldierModel) -> void:
	model = m
	for b in ["Spine", "Spine1", "Spine2"]:
		var i := m._skel.find_bone("mixamorig_" + b)
		if i >= 0:
			_spine.append(i)

func _process_modification_with_delta(delta: float) -> void:
	var want := clampf(model.aim_pitch, -LIMIT, LIMIT)
	pitch = lerpf(pitch, want, 1.0 - exp(-RATE * delta))
	if absf(pitch) < 0.002 or _spine.is_empty():
		return
	var sk := get_skeleton()
	# The rig faces +Z in skeleton space, so his right is -X (turned with his chest by TurnStep's twist); turning about it
	# by +pitch lifts his chest.
	var turn := Basis(Basis(Vector3.UP, -model._turn_mod.offset) * Vector3.LEFT, pitch / _spine.size())
	for b in _spine:
		var g := sk.get_bone_global_pose(b)
		sk.set_bone_global_pose(b, Transform3D(turn * g.basis, g.origin))
