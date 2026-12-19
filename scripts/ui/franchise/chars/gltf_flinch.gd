class_name GltfFlinch
extends SkeletonModifier3D
## GltfSoldierModel's procedural flinch: a hit kicks the bone it landed on (and, fading, its parents up the chain) along
## the round's travel, as a spring-damper rotation over whatever clip plays (after the leg layer and aim pitch, before
## the rifle rig, so the hands stay on the rifle). kick() from SoldierActor.notify_hit / notify_headshot.

const STIFF := 140.0          # spring, 1/s^2
const DAMP := 15.0            # 1/s
const CHAIN := 3              # parents that share the kick
const CHAIN_FALLOFF := 0.5
const MAX_ANGLE := 0.6        # radians

var model: GltfSoldierModel
var _springs := {}            # bone index -> [angle (rotation vector, skeleton space), angular velocity]


func setup(m: GltfSoldierModel) -> void:
	model = m


## Kicks Mixamo bone `bone` (no prefix) along `dir_world` (the round's travel) at `strength` rad/s.
func kick(bone: String, dir_world: Vector3, strength: float) -> void:
	var sk := model._skel
	var b := sk.find_bone("mixamorig_" + bone)
	if b < 0 or dir_world.length_squared() < 1e-6:
		return
	var dir := (sk.global_basis.inverse() * dir_world).normalized()
	var s := strength
	for i in CHAIN + 1:
		if b < 0:
			break
		var along := _along(sk, b)
		var axis := along.cross(dir)
		if axis.length_squared() > 1e-6:
			var sp: Array = _springs.get(b, [Vector3.ZERO, Vector3.ZERO])
			sp[1] += axis.normalized() * s
			_springs[b] = sp
		s *= CHAIN_FALLOFF
		b = sk.get_bone_parent(b)


## How far bone `b` is turned by the flinch now (radians); for tests.
func angle(b: int) -> float:
	return (_springs[b][0] as Vector3).length() if _springs.has(b) else 0.0


func _along(sk: Skeleton3D, b: int) -> Vector3:
	var g := sk.get_bone_global_pose(b)
	for c in sk.get_bone_children(b):
		var d := sk.get_bone_global_pose(c).origin - g.origin
		if d.length_squared() > 1e-8:
			return d.normalized()
	return (g.basis * Vector3.UP).normalized()


func _process_modification_with_delta(delta: float) -> void:
	if _springs.is_empty():
		return
	var sk := get_skeleton()
	var dt := minf(delta, 0.05)
	var keys := _springs.keys()
	keys.sort()   # parents first (Mixamo numbers parents before children)
	for b: int in keys:
		var sp: Array = _springs[b]
		sp[1] += (-STIFF * (sp[0] as Vector3) - DAMP * (sp[1] as Vector3)) * dt
		sp[0] = ((sp[0] as Vector3) + (sp[1] as Vector3) * dt).limit_length(MAX_ANGLE)
		var ang: Vector3 = sp[0]
		if ang.length() < 1e-4 and (sp[1] as Vector3).length() < 1e-3:
			_springs.erase(b)
			continue
		if ang.length_squared() < 1e-12:
			continue   # just kicked (or a zero-delta frame): moving, but not turned yet
		var q := Quaternion(ang.normalized(), ang.length())
		var p := sk.get_bone_parent(b)
		var pq := sk.get_bone_global_pose(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
		sk.set_bone_pose_rotation(b, (pq.inverse() * q * pq * sk.get_bone_pose_rotation(b)).normalized())
