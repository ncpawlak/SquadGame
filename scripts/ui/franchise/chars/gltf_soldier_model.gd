class_name GltfSoldierModel
extends SoldierModel
## SoldierModel backed by an imported, skinned glTF (the Meshy "soldier base body", Mixamo rig) and its AnimationPlayer.
## Opt in with SoldierActor.USE_GLTF. The full-resolution mesh is used at every distance (no LODs by design), so
## set_quality / set_base_detail / set_camo are no-ops.
##
## The GLB only has Walking / Running / Casual_Walk. Other states degrade:
##   IDLE, AIM, PEEK, RELOAD, CELEBRATE, CROUCH  held standing pose (feet together frame of Walking), rifle up when aiming
##   HIT    short procedural flinch            DEATH  procedural topple in the shot direction, reset on respawn
## Both hands are pinned to the rifle with TwoBoneIK3D, so the arm swing of the clips is overridden.
## The kit texture is baked (one 2048 atlas), so team colour goes on armbands and the rifle instead of the uniform.

const SCENE := preload("res://assets/characters/soldier/soldier_base.glb")
const RIFLE_SHADER := preload("res://scripts/ui/franchise/chars/soldier_v2_kit.gdshader")

const CLIP_WALK := &"Walking"
const CLIP_RUN := &"Running"
## Ground speed of the clips in model metres per second (from foot travel per stance phase in the report tool).
const WALK_NATURAL := 1.3
const RUN_NATURAL := 3.4
## The actor scales the model by this, so a world speed maps to speed / ACTOR_SCALE model metres.
const ACTOR_SCALE := 1.25

## Rifle carry poses in model space (origin at the feet, facing -Z, right = +X): position + pitch (deg, + = muzzle up).
const CARRY_AIM := [Vector3(0.1, 1.38, -0.2), 0.0]
const CARRY_READY := [Vector3(0.13, 1.12, -0.22), -28.0]
const CARRY_SPRINT := [Vector3(0.12, 1.08, -0.14), -48.0]
## Hand holds in rifle space: pistol grip and foregrip (matches SoldierV2Parts' rifle).
const GRIP_R := Vector3(0.0, -0.07, 0.05)
const GRIP_L := Vector3(0.0, -0.08, -0.25)

var _body := Node3D.new()        # everything that falls over on death
var _glb: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _ik: TwoBoneIK3D
var _rifle := Node3D.new()
var _muzzle := Marker3D.new()
var _rifle_mat := ShaderMaterial.new()
var _band_mat := StandardMaterial3D.new()
var _bands: Array[MeshInstance3D] = []

var _state := IDLE
var _firing := false
var _idle_time := 0.0
var _clip := &""
var _kick := 0.0
var _hit_t := 0.0
var _dying := false
var _death_t := 0.0
var _death_axis := Vector3.RIGHT


func _init() -> void:
	name = "GltfSoldierModel"
	add_child(_body)
	_glb = SCENE.instantiate()
	_glb.rotation.y = PI    # Mixamo faces +Z, SoldierModel faces -Z
	_body.add_child(_glb)
	_skel = _glb.find_children("*", "Skeleton3D", true, false)[0]
	_anim = _glb.find_children("*", "AnimationPlayer", true, false)[0]
	for mi in _glb.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_rifle()
	_build_bands()
	_build_ik()
	_place_rifle(CARRY_READY, 1.0)


func _ready() -> void:
	var clip := _clip
	var rate := _anim.speed_scale
	_idle_time = _find_idle_time()
	if clip == &"" or clip == &"idle":
		_play_idle(0.0)
	else:
		_anim.play(clip)
		_anim.speed_scale = rate


func _build_rifle() -> void:
	_rifle.name = "Rifle"
	var mi := MeshInstance3D.new()
	mi.mesh = SoldierV2Parts.mesh("rifle", SoldierV2Parts.GAME)
	_rifle_mat.shader = RIFLE_SHADER
	mi.material_override = _rifle_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rifle.add_child(mi)
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0, 0, -0.7)
	_rifle.add_child(_muzzle)
	for g in [["GripR", GRIP_R], ["GripL", GRIP_L]]:
		var m := Marker3D.new()
		m.name = g[0]
		m.position = g[1]
		_rifle.add_child(m)
	# Elbow poles: right elbow down and out, left elbow down and slightly in.
	for p in [["PoleR", Vector3(0.5, -0.5, 0.25)], ["PoleL", Vector3(-0.35, -0.6, 0.1)]]:
		var m := Marker3D.new()
		m.name = p[0]
		m.position = p[1]
		_rifle.add_child(m)
	_body.add_child(_rifle)


func _build_bands() -> void:
	_band_mat.roughness = 0.8
	_band_mat.emission_enabled = true
	_band_mat.emission_energy_multiplier = 0.35
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.078
	mesh.bottom_radius = 0.082
	mesh.height = 0.09
	mesh.radial_segments = 12
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	for bone in ["mixamorig_LeftArm", "mixamorig_RightArm"]:
		var att := BoneAttachment3D.new()
		att.bone_name = bone
		_skel.add_child(att)
		var holder := Node3D.new()
		holder.scale = Vector3.ONE / _scale_to_glb(_skel)
		att.add_child(holder)
		var band := MeshInstance3D.new()
		band.mesh = mesh
		band.material_override = _band_mat
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		band.position = Vector3(0, 0.12, 0)    # Mixamo bones run along +Y
		holder.add_child(band)
		_bands.append(band)


## Accumulated scale from `n` up to the glTF root (the Mixamo Armature node is scaled 0.01).
func _scale_to_glb(n: Node3D) -> Vector3:
	var s := Vector3.ONE
	while n != null and n != _glb:
		s *= n.scale
		n = n.get_parent() as Node3D
	return s


func _build_ik() -> void:
	_ik = TwoBoneIK3D.new()
	_ik.name = "RifleIK"
	_skel.add_child(_ik)
	_ik.setting_count = 2
	var chains := [["Right", "GripR", "PoleR"], ["Left", "GripL", "PoleL"]]
	for i in 2:
		var side: String = chains[i][0]
		_ik.set_root_bone_name(i, "mixamorig_%sArm" % side)
		_ik.set_middle_bone_name(i, "mixamorig_%sForeArm" % side)
		_ik.set_end_bone_name(i, "mixamorig_%sHand" % side)
		_ik.set_target_node(i, _ik.get_path_to(_rifle.get_node(chains[i][1])))
		_ik.set_pole_node(i, _ik.get_path_to(_rifle.get_node(chains[i][2])))


## The Walking frame with the feet closest together along the walk axis, used as the standing pose.
func _find_idle_time() -> float:
	var a := _anim.get_animation(CLIP_WALK)
	var lf := _skel.find_bone("mixamorig_LeftFoot")
	var rf := _skel.find_bone("mixamorig_RightFoot")
	_anim.play(CLIP_WALK)
	var best := 0.0
	var best_d := INF
	for i in 32:
		var t := a.length * i / 32.0
		_anim.seek(t, true)
		var d := absf(_skel.get_bone_global_pose(lf).origin.z - _skel.get_bone_global_pose(rf).origin.z)
		if d < best_d:
			best_d = d
			best = t
	return best


func _play_idle(blend: float) -> void:
	_anim.play(CLIP_WALK, blend)
	_anim.seek(_idle_time, true)
	_anim.speed_scale = 0.0
	_clip = &"idle"


func _play_clip(clip: StringName, blend: float) -> void:
	if _clip != clip:
		_anim.play(clip, blend)
		_clip = clip


func head_height() -> float:
	return 1.8


func set_team_color(color: Color) -> void:
	_band_mat.albedo_color = color
	_band_mat.emission = color
	_rifle_mat.set_shader_parameter("main_col", color)
	_rifle_mat.set_shader_parameter("vest_col", color.darkened(0.28))


func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	set_team_color(main)
	_rifle_mat.set_shader_parameter("trim_col", trim)
	_rifle_mat.set_shader_parameter("base_col", base if base.a > 0.0 else main.darkened(0.5))


func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	_firing = firing
	if state != _state:
		if _state == DEATH:
			_reset_death()
		if state == HIT:
			_hit_t = 0.25
		_state = state
	match state:
		WALK, RUN, SPRINT:
			var clip := CLIP_WALK if state == WALK else CLIP_RUN
			_play_clip(clip, blend)
			var natural := (WALK_NATURAL if clip == CLIP_WALK else RUN_NATURAL) * ACTOR_SCALE
			_anim.speed_scale = clampf(speed / natural, 0.6, 1.8) if speed > 0.05 else 1.0
		DEATH:
			pass
		_:
			if _clip != &"idle":
				_play_idle(blend)


func get_muzzle() -> Node3D:
	return _muzzle


func kick() -> void:
	_kick = 1.0


func begin_death(shot_local: Vector2, _headshot: bool, _ragdoll := false) -> void:
	var d := shot_local.normalized() if shot_local.length() > 0.01 else Vector2(0, 1)
	_death_axis = Vector3.UP.cross(Vector3(d.x, 0, d.y)).normalized()
	_dying = true
	_death_t = 0.0
	_state = DEATH
	_anim.speed_scale = 0.0
	_ik.active = false


func _reset_death() -> void:
	_dying = false
	_body.transform = Transform3D.IDENTITY
	_ik.active = true
	_play_idle(0.0)


func advance(delta: float) -> void:
	_kick = maxf(0.0, _kick - delta * 9.0)
	_hit_t = maxf(0.0, _hit_t - delta)
	if _dying:
		_death_t += delta
		var k := clampf(_death_t / 0.55, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		_body.transform = Transform3D(Basis(_death_axis, k * PI * 0.5), Vector3(0, 0.12 * k, 0))
		_place_rifle(CARRY_READY, delta * 6.0)
		return
	var lean := 0.14 * (_hit_t / 0.25)
	_body.transform = Transform3D(Basis(Vector3.RIGHT, lean), Vector3.ZERO)
	var carry := CARRY_READY
	if _firing or _state in [AIM, PEEK]:
		carry = CARRY_AIM
	elif _state == SPRINT:
		carry = CARRY_SPRINT
	_place_rifle(carry, delta * 10.0)


func _place_rifle(carry: Array, rate: float) -> void:
	var pos: Vector3 = carry[0] + Vector3(0, 0.01, 0.05) * _kick
	var target := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(carry[1]) + 4.0 * _kick)), pos)
	_rifle.transform = _rifle.transform.interpolate_with(target, clampf(rate, 0.0, 1.0))
