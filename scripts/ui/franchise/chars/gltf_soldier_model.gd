class_name GltfSoldierModel
extends SoldierModel
## SoldierModel backed by the Meshy soldier re-rigged on Mixamo (full 36k-triangle mesh, 41 bones with fingers) and the
## Mixamo Pro Rifle Pack clips, built into one scene by tools/build_mixamo_soldier.gd. Opt in with SoldierActor.USE_GLTF.
## The full-resolution mesh is used at every distance (no LODs by design), so set_quality / set_base_detail / set_camo
## are no-ops.
##
## States -> clips (cross-faded by the actor's blend time):
##   IDLE idle (idle_aiming while firing)    AIM, PEEK idle_aiming    RELOAD reload    CELEBRATE victory
##   CROUCH crouch / crouch_aiming (engaged or firing), crouch_walk_<dir> while moving
##   WALK, RUN, SPRINT  walk_ / run_ / sprint_<dir>: the nearest of 8 directions to the move hint (strafe, backpedal),
##                      phase kept across direction changes, playback rate following the ground speed
##   HIT    by the state he was hit in: hit_crouched / hit_sprinting / hit_walking (walk, run) / hit_standing
##   DEATH  by the killing shot: death_front / death_back / death_right / *_headshot / death_crouch_headshot; held on
##          its last frame (deterministic: no randomness, the sim is deterministic)
## The clips are in place (loop root drift removed by the build tool), so the actor's interpolated positions move him.
## The M4 rides the right hand bone; the clips' own hand and finger poses grip it.
## Team colours: a mask texture (R shirt, G trousers) and gltf_soldier_kit.gdshader tint the baked kit, keeping its
## camo and fold detail. Shirt = the main kit colour, trousers = the base layer (TeamKit's off-black / off-white).

const SCENE := preload("res://assets/characters/soldier/soldier_mixamo.scn")
const KIT_SHADER := preload("res://scripts/ui/franchise/chars/gltf_soldier_kit.gdshader")
const ALBEDO := preload("res://assets/characters/soldier/soldier_base_texture_0.jpg")
const NORMAL := preload("res://assets/characters/soldier/soldier_base_normal.jpg")
const METAL_ROUGH := preload("res://assets/characters/soldier/soldier_base_texture_0_metallic_roughness.png")
const TEAM_MASK := preload("res://assets/characters/soldier/soldier_team_mask.png")
const RIFLE_MESH := preload("res://assets/weapons/m4/m4.res")
const RIFLE_ALBEDO := preload("res://assets/weapons/m4/m4_albedo.jpg")
const RIFLE_NORMAL := preload("res://assets/weapons/m4/m4_normal.jpg")
const RIFLE_METAL_ROUGH := preload("res://assets/weapons/m4/m4_metal_rough.png")

## The actor scales the model by this, so a world speed maps to speed / ACTOR_SCALE model metres.
const ACTOR_SCALE := 1.25
## Locomotion playback-rate limits: outside them the stride looks wrong, so the feet slide a little instead.
const RATE_MIN := 0.45
const RATE_MAX := 1.5
## Hit reactions are long (0.4-1.8 s) but the actor's HIT state lasts 0.35 s: play them faster, so the flinch reads.
const HIT_SHOWN := 0.6
## The 8 clip directions (suffix -> move in the model frame: x right, y back). The clips' "move" metas agree.
const DIRS := {
	"forward": Vector2(0, -1), "forward_left": Vector2(-0.7071, -0.7071), "forward_right": Vector2(0.7071, -0.7071),
	"left": Vector2(-1, 0), "right": Vector2(1, 0),
	"backward": Vector2(0, 1), "backward_left": Vector2(-0.7071, 0.7071), "backward_right": Vector2(0.7071, 0.7071),
}

## The M4 mesh (1.9 m long as modelled, muzzle toward -X, scope up +Y) scaled to a real 0.85 m rifle.
const RIFLE_SCALE := 0.85 / 1.9
## Rifle-mesh points (unscaled): pistol grip middle, vertical foregrip middle, muzzle.
const RIFLE_GRIP := Vector3(0.34, -0.144, 0.0)
const RIFLE_FOREGRIP := Vector3(-0.25, -0.1, 0.0)
const RIFLE_MUZZLE := Vector3(-0.95, 0.072, 0.027)
## Where the grip sits between the wrist (0) and the index knuckle (1), and how far toward the palm side, in metres.
const PALM_T := 0.55
const PALM_DROP := 0.025

## The rifle's transform relative to the right hand bone, solved once from the idle_aiming pose (shared by all).
static var _rifle_in_hand := Transform3D()
static var _rifle_solved := false

var _rig: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _kit := ShaderMaterial.new()
var _rifle_mat := StandardMaterial3D.new()
var _hand := BoneAttachment3D.new()
var _rifle := Node3D.new()
var _muzzle := Marker3D.new()

var _state := IDLE
var _prev_state := IDLE
var _firing := false
var _engaged := false
var _move := Vector2.ZERO
var _speed := 0.0
var _clip := &""
var _dir := "forward"
var _death_clip := &"death_front"
var _kick := 0.0


func _init() -> void:
	name = "GltfSoldierModel"
	_rig = SCENE.instantiate()
	_rig.rotation.y = PI    # Mixamo faces +Z, SoldierModel faces -Z
	add_child(_rig)
	_skel = _rig.find_children("*", "Skeleton3D", true, false)[0]
	_anim = _rig.find_children("*", "AnimationPlayer", true, false)[0]
	var body: MeshInstance3D = _skel.find_children("*", "MeshInstance3D", false, false)[0]
	_kit.shader = KIT_SHADER
	_kit.set_shader_parameter("albedo_tex", ALBEDO)
	_kit.set_shader_parameter("normal_tex", NORMAL)
	_kit.set_shader_parameter("mr_tex", METAL_ROUGH)
	_kit.set_shader_parameter("mask_tex", TEAM_MASK)
	_kit.set_shader_parameter("mean_lum", _rig.get_meta("mask_luminance", Vector2(0.11, 0.2)))
	body.material_override = _kit
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_rifle()
	_anim.play(&"idle")
	_clip = &"idle"


func _build_rifle() -> void:
	_hand.name = "RightHand"
	_hand.bone_name = "mixamorig_RightHand"
	_skel.add_child(_hand)
	_rifle.name = "Rifle"
	_hand.add_child(_rifle)
	var mi := MeshInstance3D.new()
	mi.name = "M4"
	mi.mesh = RIFLE_MESH
	_rifle_mat.albedo_texture = RIFLE_ALBEDO
	_rifle_mat.normal_enabled = true
	_rifle_mat.normal_texture = RIFLE_NORMAL
	_rifle_mat.metallic = 1.0
	_rifle_mat.metallic_texture = RIFLE_METAL_ROUGH
	_rifle_mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	_rifle_mat.roughness_texture = RIFLE_METAL_ROUGH
	_rifle_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mi.material_override = _rifle_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * RIFLE_SCALE
	_rifle.add_child(mi)
	_muzzle.name = "Muzzle"
	_muzzle.position = RIFLE_MUZZLE * RIFLE_SCALE
	_muzzle.basis = Basis(Vector3.UP, PI * 0.5)    # -Z (the flash's forward) along the barrel, toward -X
	_rifle.add_child(_muzzle)


func _ready() -> void:
	if not _rifle_solved:
		_rifle_in_hand = _solve_rifle()
		_rifle_solved = true
		_anim.play(_clip)
		_anim.seek(0.0, true)
	_rifle.transform = _rifle_in_hand


## Puts the pistol grip in the right palm and the foregrip toward the left palm of the idle_aiming pose, scope up, and
## returns that relative to the right hand bone. Every other clip then carries the rifle with the right hand.
func _solve_rifle() -> Transform3D:
	_anim.play(&"idle_aiming")
	_anim.seek(0.0, true)
	var rh := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_RightHand"))
	var right_palm := _palm("Right")
	var left_palm := _palm("Left")
	var mesh_frame := _frame(RIFLE_FOREGRIP - RIFLE_GRIP)
	var skel_frame := _frame(left_palm - right_palm)
	var rot := skel_frame * mesh_frame.inverse()
	var rifle := Transform3D(rot, right_palm - rot * (RIFLE_GRIP * RIFLE_SCALE))
	return rh.affine_inverse() * rifle


## Orthonormal basis with x along `along` and y as close to up as possible.
static func _frame(along: Vector3) -> Basis:
	var x := along.normalized()
	var y := (Vector3.UP - x * Vector3.UP.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


## A palm centre in skeleton space: part way from the wrist to the index knuckle, dropped toward the palm side.
func _palm(side: String) -> Vector3:
	var hand := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_%sHand" % side))
	var knuckle := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_%sHandIndex1" % side)).origin
	var thumb := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_%sHandThumb1" % side)).origin
	var p := hand.origin.lerp(knuckle, PALM_T)
	var palm_side := (thumb - hand.origin).normalized()
	return p + palm_side * PALM_DROP


func head_height() -> float:
	return 1.8


func set_team_color(color: Color) -> void:
	_kit.set_shader_parameter("main_col", color)


## Shirt = main, trousers = base (the kit's lower half), or the trim when no base is given.
func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	set_team_color(main)
	_kit.set_shader_parameter("second_col", base if base.a > 0.0 else trim)


func set_hint(hint: Dictionary) -> void:
	_move = hint.get("move", Vector2.ZERO)
	_engaged = hint.get("engaged", false)


func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	_firing = firing
	_speed = speed
	var entering := state != _state
	if entering:
		_prev_state = _state
		_state = state
	var clip := _choose()
	var restart := entering and state in [HIT, RELOAD, DEATH]
	_play(clip, blend, restart)
	_anim.speed_scale = _rate(clip)


## The clip for the current state, from the move / engaged hints and (hit, death) how he was hit.
func _choose() -> StringName:
	match _state:
		WALK, RUN, SPRINT:
			_dir = nearest_dir(_move, _dir)
			return StringName("%s_%s" % [String(_state), _dir])
		CROUCH:
			if _speed > 0.3 and _move.length() > 0.1:
				_dir = nearest_dir(_move, _dir)
				return StringName("crouch_walk_" + _dir)
			return &"crouch_aiming" if _firing or _engaged else &"crouch"
		AIM, PEEK:
			return &"idle_aiming"
		RELOAD:
			return &"reload"
		CELEBRATE:
			return &"victory"
		HIT:
			return hit_clip(_prev_state)
		DEATH:
			return _death_clip
	return &"idle_aiming" if _firing else &"idle"


## The direction suffix whose move is nearest `move`; keeps `current` unless another is clearly closer (no flicker).
static func nearest_dir(move: Vector2, current := "forward") -> String:
	if move.length() < 0.05:
		return "forward"
	var m := move.normalized()
	var best := current if DIRS.has(current) else "forward"
	var best_dot: float = m.dot(DIRS[best]) + 0.08
	for d in DIRS:
		var dot: float = m.dot(DIRS[d])
		if dot > best_dot:
			best = d
			best_dot = dot
	return best


static func hit_clip(was: StringName) -> StringName:
	match was:
		CROUCH:
			return &"hit_crouched"
		SPRINT:
			return &"hit_sprinting"
		WALK, RUN:
			return &"hit_walking"
	return &"hit_standing"


## Deterministic death by the killing shot (`shot_local`: bullet travel, x right, y back). There is no death-from-left
## clip, so shots from the left fall front or back.
static func death_clip(shot_local: Vector2, headshot: bool, crouched: bool) -> StringName:
	var d := shot_local.normalized() if shot_local.length() > 0.01 else Vector2(0, 1)
	if headshot and crouched:
		return &"death_crouch_headshot"
	if headshot:
		return &"death_front_headshot" if d.y >= 0.0 else &"death_back_headshot"
	if d.x < -0.7:    # travelling to his left: shot from his right
		return &"death_right"
	return &"death_front" if d.y >= 0.0 else &"death_back"


func _play(clip: StringName, blend: float, restart: bool) -> void:
	if clip == _clip and not restart:
		return
	var phase := -1.0
	if _clip != &"" and _anim.has_animation(_clip) and _anim.get_animation(_clip).loop_mode != Animation.LOOP_NONE:
		var a := _anim.get_animation(clip)
		if a != null and a.loop_mode != Animation.LOOP_NONE and _is_gait(clip) and _is_gait(_clip):
			phase = _anim.current_animation_position / _anim.get_animation(_clip).length
	_anim.play(clip, blend)
	if phase >= 0.0:
		_anim.seek(phase * _anim.get_animation(clip).length)
	elif restart:
		_anim.seek(0.0)
	_clip = clip


static func _is_gait(clip: StringName) -> bool:
	var s := String(clip)
	return s.begins_with("walk_") or s.begins_with("run_") or s.begins_with("sprint_") or s.begins_with("crouch_walk_")


## Playback rate: gaits follow the ground speed (clip speed from the build tool's "speed" meta), hits are sped up.
func _rate(clip: StringName) -> float:
	var a := _anim.get_animation(clip)
	if _is_gait(clip):
		var natural: float = a.get_meta("speed", 0.0) * ACTOR_SCALE
		return clampf(_speed / natural, RATE_MIN, RATE_MAX) if natural > 0.0 and _speed > 0.05 else 1.0
	if String(clip).begins_with("hit_"):
		return maxf(1.0, a.length / HIT_SHOWN)
	return 1.0


func get_muzzle() -> Node3D:
	return _muzzle


## Freezes the current clip at `time` seconds (clamped to its length); for review shots and tests.
func pose_at(time: float) -> void:
	_anim.seek(minf(time, _anim.current_animation_length), true)
	_anim.speed_scale = 0.0


## The clip playing now.
func current_clip() -> StringName:
	return _clip


func kick() -> void:
	_kick = 1.0


func begin_death(shot_local: Vector2, headshot: bool, _ragdoll := false) -> void:
	var crouched := _state == CROUCH or (_state == HIT and _prev_state == CROUCH)
	_death_clip = death_clip(shot_local, headshot, crouched)


func advance(delta: float) -> void:
	if _kick > 0.0:
		_kick = maxf(0.0, _kick - delta * 9.0)
		_rifle.transform = _rifle_in_hand.translated_local(Vector3(0.05, 0, 0) * _kick)
