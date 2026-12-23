class_name GltfSoldierModel
extends SoldierModel
## SoldierModel backed by the Meshy soldier re-rigged on Mixamo (full 36k-triangle mesh, 41 bones with fingers) and the
## Mixamo Pro Rifle Pack clips, built into one scene by tools/build_mixamo_soldier.gd. Every match actor uses it (SoldierActor.USE_GLTF).
## The full-resolution mesh is used at every distance (no LODs by design), so set_quality / set_base_detail are no-ops.
##
## States -> clips (cross-faded by the actor's blend time):
##   IDLE idle (idle_aiming while firing)    AIM, PEEK idle_aiming    RELOAD reload    CELEBRATE victory
##   CROUCH crouch / crouch_aiming (engaged or firing), crouch_walk_<dir> while moving
##   WALK, RUN, SPRINT  walk_ / run_ / sprint_<dir>: the gait by ground speed (GAITS: the clip that plays nearest 1x,
##                      so the planted foot keeps pace with the ground), the nearest of 8 directions to the move hint
##                      (strafe, backpedal), phase kept across changes, playback rate = ground speed / the clip's
##                      stride speed (stride_speed: how fast its planted toe travels), and FootPlant pins each stance
##                      toe to its spot on the ground, so the feet don't skate at sim speeds
##   HIT    CombatReactions.hit_clip by the state he was hit in (hit_headshot for a non-lethal headshot unless crouched);
##          every hit also kicks the bone it landed on (flinch: GltfFlinch, a spring over the clip)
##   DEATH  CombatReactions.death_clip by region x posture x shot direction x moving, falling away from the shooter;
##          held on its last frame. A crouched head shot from behind ragdolls on High (GltfRagdoll)
##   Leg wound (the limp hint): moving, limp_walk's legs under the rifle upper body (LegLayer)
##   On the move, reload / peek / celebrate / hit_standing keep their upper body over the gait's hips and legs (LegLayer).
## The clips are in place (loop root drift removed by the build tool), so the actor's interpolated positions move him.
## The M4 is placed every frame by RifleRig (GltfRifleRig in gltf_rifle_rig.gd, a SkeletonModifier3D, after the clip): the clips were retargeted onto this
## body, so their hands no longer sit where a rifle would. The rig takes the rifle's direction and cant from the clip
## (right palm to left palm), puts the stock in the right shoulder pocket while aiming, and two-bone-IKs both arms onto
## the pistol grip and the vertical foregrip (left palm facing right, index curled round it). Reload, victory and deaths carry the rifle in the right hand only.
## Given an aim_point (player mode: the crosshair's), the rig then swings the rifle onto it so the barrel lines up with the tracers.
## Team colours: a mask texture (R shirt, G trousers, B skin, A armband) and gltf_soldier_kit.gdshader tint the baked
## kit, keeping its fold and camo detail. Shirt = the main kit colour, trousers = the base layer (TeamKit's off-black /
## off-white) or, with set_camo, the baked multicam re-coloured to team tones; armband = trim. The colours are muted
## (MUTE_*) so the kit reads as dyed cloth. set_skin tints the face, neck and wrists (hair and gloves stay as baked).

const SCENE := preload("res://assets/characters/soldier/soldier_mixamo.scn")
## Opt-in: the undressed base body (tank top and shorts; same skeleton and clips) for the layered-outfit work. Its
## textures are only an albedo, so it gets no team tint, a flat normal and a plain cloth roughness.
const BASE_SCENE_PATH := "res://assets/characters/soldier/soldier_base_body.scn"
const BASE_ALBEDO_PATH := "res://assets/characters/soldier/soldier_base_body_albedo.jpg"
static var base_body := false
## The base body's scene and albedo, kept once loaded so menus that come and go (the player card) don't reload them.
static var _base_scene: PackedScene
static var _base_albedo: Texture2D
## Opt-in, on the base body only: the outfit new soldiers wear (SoldierLoadout of SoldierPart ids, fitted by
## tools/fit_garment.gd), drawn over it by OutfitAssembler; set_loadout changes one soldier's.
static var default_loadout: SoldierLoadout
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
const RATE_MIN := 0.3
const RATE_MAX := 1.6
const SPRINT_RATE_MIN := 0.6   # the forced sprint's slowest playback (slow motion reads worse than a little slide)
## The gait clips, slowest first. Mixamo authored them fast (world 2.6 / 6.4 / 9.6 m/s after ACTOR_SCALE) and the
## sim moves soldiers about 1.8-3 m/s, so the gait is picked by ground speed, not by the actor's WALK / RUN / SPRINT:
## the clip whose natural speed is nearest plays at about 1x and the planted foot keeps pace with the ground.
const GAITS := ["walk", "run", "sprint"]
## Hysteresis around the switch speed between two gaits (their geometric mean), so a speed near it never flickers.
const GAIT_BAND := 0.1
## A gait or direction, once chosen, is kept at least this long (seconds): the sim's speed and heading jitter between
## ticks would otherwise swap walk / run and forward / diagonal several times a second.
const GAIT_HOLD := 0.25
## Hit reactions are long (0.4-1.8 s) but the actor's HIT state lasts 0.35 s: play them faster, so the flinch reads.
const HIT_SHOWN := 0.6
## The 8 clip directions (suffix -> move in the model frame: x right, y back). The clips' "move" metas agree.
const DIRS := {
	"forward": Vector2(0, -1), "forward_left": Vector2(-0.7071, -0.7071), "forward_right": Vector2(0.7071, -0.7071),
	"left": Vector2(-1, 0), "right": Vector2(1, 0),
	"backward": Vector2(0, 1), "backward_left": Vector2(-0.7071, 0.7071), "backward_right": Vector2(0.7071, 0.7071),
}

## The M4 mesh (1.9 m long as modelled, muzzle toward -X, scope up +Y, vertical foregrip under the rail) scaled
## to a real 0.85 m rifle.
const RIFLE_SCALE := 0.85 / 1.9
## Rifle-mesh points (unscaled): pistol grip middle (right palm), under the handguard (where the clips' left palm
## points the rifle), butt plate, muzzle.
const RIFLE_GRIP := Vector3(0.34, -0.144, 0.0)
const RIFLE_HANDGUARD := Vector3(-0.445, -0.12, 0.0)
const RIFLE_BUTT := Vector3(0.93, -0.01, 0.0)
const RIFLE_MUZZLE := Vector3(-0.95, 0.072, 0.027)
## The support (left) hand on the vertical foregrip (x -0.29..-0.20, z -0.025..0.066, y -0.10..-0.26), in rifle-mesh
## units (x toward the stock, y up, z the shooter's left): the palm against its left face, the fingers forward round
## its front and the thumb side up, so the palm faces the shooter's right.
const LEFT_PALM := Vector3(-0.22, -0.15, 0.10)
const LEFT_FINGERS := Vector3(-1.0, -0.15, -0.2)
## Where the thumb root lies from the wrist (beside the fingers): up, under the rail.
const LEFT_THUMB_SIDE := Vector3(0.0, 1.0, 0.0)
## Extra curl (radians) at the three left index joints on top of the clip's, so the fingers wrap the 4 cm foregrip.
const LEFT_CURL := [1.1, 1.2, 0.8]
## Bodies with full finger chains (the base body): curl (radians) per joint for every finger round the pistol grip
## (right) and the foregrip (left), and the thumb's, which closes across the palm.
const RIGHT_CURL := [1.4, 1.2, 0.4]
const THUMB_CURL := [0.35, 0.45, 0.4]
const FINGERS := ["Index", "Middle", "Ring", "Pinky"]
## Full hands on the pistol grip: palm against its right face, fingers forward round its front (square to the grip's
## rake), palm facing left.
const RIGHT_PALM := RIFLE_GRIP + Vector3(0.01, 0.045, -0.065)
const RIGHT_FINGERS := Vector3(-1.0, -0.35, 0.15)
## Full hands on the foregrip: the knuckles at its front-left corner, so the fingers close round its front.
const LEFT_PALM_FULL := Vector3(-0.155, -0.13, 0.08)
const LEFT_CURL_FULL := [1.4, 1.2, 0.4]
## Palm surface above the bones' plane, in metres.
const PALM_SKIN := 0.015
## Where the grip sits between the wrist (0) and the index knuckle (1), and how far toward the palm side, in metres.
const PALM_T := 0.55
const PALM_DROP := 0.025
## The shoulder pocket the butt sits in while aiming, from the right shoulder joint along the chest's
## (right, up, forward) axes, in metres.
const POCKET := Vector3(-0.05, -0.02, 0.09)
## Clips that carry the rifle in the right hand only (and sprint_*: the left arm pumps), and those that shoulder it.
const ONE_HAND_CLIPS := [&"reload", &"reload_crouched", &"victory", &"rack_pickup"]
const AIM_CLIPS := [&"idle_aiming", &"crouch_aiming"]
## Clips with empty hands (the rifle is not drawn while they play in tools/outfit_lab.gd).
const UNARMED_CLIPS := [&"breathing_idle", &"standby_dwarf", &"standby_neck_stretch", &"standby_shoulder_rub",
		&"standby_arm_stretch", &"standby_look_around", &"standby_bored", &"standby_offensive", &"standby_warrior",
		&"cheer_victory", &"cheer_clap", &"cheer_rally", &"cheer_arms_up", &"cheer_shout", &"cheer_fist_pump"]
## Empty-handed celebrations (play once): Standby.CHEER chains them at random, never the same twice running (the short
## clap repeats CLAP_REPEATS times); flourish() plays one over a standby and returns to it.
const CHEERS := [&"cheer_victory", &"cheer_clap", &"cheer_rally", &"cheer_arms_up", &"cheer_shout", &"cheer_fist_pump"]
const CLAP_REPEATS := 3
## Standby, for menus and the pregame / postgame (set_standby): UNARMED breathes (breathing_idle) with empty hands and,
## every STANDBY_GAP seconds (random, counted from the end of the last one), blends into a random fidget, never the
## same one twice running, and back; ARMED holds the rifle at rifle_idle. Each soldier starts at a random point of the
## loop so a line-up does not breathe in step. set_state (a match) ends it.
## CHEER celebrates with empty hands (CHEERS back to back).
enum Standby { OFF, UNARMED, ARMED, CHEER }
const STANDBY_FIDGETS := [&"standby_dwarf", &"standby_neck_stretch", &"standby_shoulder_rub", &"standby_arm_stretch",
		&"standby_look_around", &"standby_bored", &"standby_offensive", &"standby_warrior"]
const STANDBY_GAP := Vector2(2.0, 6.0)
const STANDBY_BLEND := 0.4
## The empty-handed walk (Mixamo "Walking") used by stroll().
const WALK_UNARMED := &"walk_unarmed"
## The unarmed gaits; move_unarmed plays the one whose stride speed is nearest his (any the scene lacks is skipped).
const UNARMED_GAITS := [&"walk_unarmed", &"jog_unarmed", &"run_unarmed"]
## An unarmed gait (walk_unarmed standing in for a missing faster one) plays up to this fast.
const UNARMED_RATE_MAX := 2.6
## Standing upper-body clips that can play while he moves (reload on the move, peeking out, a stumble, celebrating):
## their legs stand still, so while he is moving LegLayer poses the hips and legs from the gait clip for his speed and
## direction (LEG_BONES), stride-matched like locomotion, fading in and out at LEG_RATE per second.
const LEG_LAYER_CLIPS := [&"reload", &"reload_crouched", &"idle_aiming", &"idle", &"victory", &"hit_standing", &"hit_headshot"]
const LEG_BONES := ["Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase", "RightUpLeg", "RightLeg", "RightFoot",
		"RightToeBase"]
const LEG_MIN_SPEED := 0.3
const LEG_RATE := 6.0
## FootPlant: while he walks, a toe within PLANT_HEIGHT of its standing height is planted and pinned where it landed
## (two-bone leg IK), so the clips' own foot drift and any rate mismatch never slide it over the ground. A pin further
## than PLANT_REACH (model metres) from the clip's foot lets go (he turned sharply or was moved); a lifted foot's
## correction fades over PLANT_FADE seconds, and the whole lock fades in and out with locomotion at PLANT_RATE / s.
const PLANT_HEIGHT := 0.035
const PLANT_REACH := 0.14
const PLANT_FADE := 0.12
const PLANT_RATE := 8.0
## How fast (1 / s, exponential) he twists through death_turn as he falls.
const DEATH_TURN_RATE := 9.0
## How fast the rig's two-hand and shoulder weights follow a clip change (per second).
const RIG_RATE := 8.0
## Arm IK: how far the elbow swings from the clip's toward lining the forearm up with the gripping hand (0..1), and the
## share of the hand's twist about the forearm that the forearm takes (the Mixamo rig has no twist bones).
const ELBOW_FOLLOW := {"Left": 0.8, "Right": 0.4}
const WRIST_TWIST_SHARE := 0.5
## The elbow's hinge axis in the upper-arm bone's frame (bone along +Y), as the Mixamo clips bend it.
const HINGE_LOCAL := {"Left": Vector3(0.0, 0.0, 1.0), "Right": Vector3(0.0, 0.0, -1.0)}
## The chest the elbows must stay out of, round Spine2 plus an elbow's thickness: half width (chest right), half depth
## (forward), and how far forward of Spine2 its middle sits, in metres.
const TORSO_HALF := Vector3(0.22, 0.17, 0.03)
## Lining the barrel up on aim_point: the largest swing (radians) the rig gives the rifle about its butt, and how fast
## (1/s, exponential) the swing follows a new aim point (the crosshair jumping from a far wall to a near crate).
const AIM_FIX_MAX := 0.35
const AIM_FIX_RATE := 18.0

## Solved once from the idle_aiming pose (shared by all): the rifle relative to the right hand bone, and both hand
## bones relative to the rifle.
static var _rifle_in_hand := Transform3D()
static var _right_in_rifle := Transform3D()
static var _left_in_rifle := Transform3D()
static var _rifle_solved := false
static var _solved_base := false

var _rig: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _body: MeshInstance3D
var _bare_mesh: ArrayMesh
var _is_base := false
var _worn: Array[MeshInstance3D] = []
## The muted kit colours, kept for parts dressed later. Until a kit is set (_tinted) parts show as baked.
var _main_col := Color(0.45, 0.15, 0.15)
var _second_col := Color(0.15, 0.15, 0.17)
var _tinted := false
var loadout: SoldierLoadout
var _kit := ShaderMaterial.new()
var _rifle_mat := StandardMaterial3D.new()
var _rig_mod := GltfRifleRig.new()
var _rifle := Node3D.new()
var _muzzle := Marker3D.new()

var _state := IDLE
var _prev_state := IDLE
var _firing := false
var _engaged := false
var _head_hit := false
var _limp := false
var _move := Vector2.ZERO
var _speed := 0.0
var _clip := &""
var _dir := "forward"
var _unarmed_dir := "forward"   # move_unarmed's direction (DIRS suffix), kept against flicker by nearest_dir
var _gait := "walk"
var _death_clip := &"death_front_headshot"
var _death_turn := 0.0   # extra yaw toward a shot from his left (death_turn), eased in by advance() while he dies
var _kick := 0.0
var _driven := false
## The leg layer: gait clip under the upper-body clip, its stride phase (0..1), playback rate and weight.
var _legs_clip := &""
var _legs_phase := 0.0
var _legs_rate := 1.0
var _legs_w := 0.0
var _legs_on := false
var _legs_mod := GltfLegLayer.new()
var _plant_mod := GltfFootPlant.new()
var _pitch_mod := GltfAimPitch.new()
var _flinch_mod := GltfFlinch.new()
var _turn_mod := GltfTurnStep.new()
var _head_mod := GltfHeadLook.new()
var _shift := GltfCrouchShift.new()   # stand_to_crouch / crouch_to_stand on the spot
var _crouched := false   # hint "crouched": a reload is reload_crouched, its legs crouch_walk
var _sprint := false     # hint "sprint": the sprint gait whatever the pace
var head_look := 0.0     # hint "look": where his head turns from his facing (radians, + left), GltfHeadLook
var aim_pitch := 0.0     # hint "pitch" (player mode): radians his rifle points up (+); GltfAimPitch bends the spine to it
## The world point his rifle is turned onto (hint "aim_point", player mode: the crosshair's); Vector3.INF = none. The clip
## and body leave the barrel a few degrees off it; RifleRig swings the rifle about its butt to close that, to AIM_FIX_MAX.
var aim_point := Vector3.INF
var _since_gait := 9.0
var _standby := Standby.OFF
var _standby_wait := 0.0
var _standby_rng := RandomNumberGenerator.new()
var _claps_left := 0
## When set, the CHEER standby always plays this clip (e.g. teammates applauding behind the MVP) instead of a random one.
var cheer_clip := &""

func _init() -> void:
	name = "GltfSoldierModel"
	_rig = (_base_res(BASE_SCENE_PATH) as PackedScene if base_body else SCENE).instantiate()
	_rig.rotation.y = PI    # Mixamo faces +Z, SoldierModel faces -Z
	add_child(_rig)
	_skel = _rig.find_children("*", "Skeleton3D", true, false)[0]
	_anim = _rig.find_children("*", "AnimationPlayer", true, false)[0]
	_is_base = base_body
	_body = _skel.find_children("*", "MeshInstance3D", false, false)[0]
	_bare_mesh = _body.mesh
	var body := _body
	_kit.shader = KIT_SHADER
	if base_body:
		_kit.set_shader_parameter("albedo_tex", _base_res(BASE_ALBEDO_PATH))
		_kit.set_shader_parameter("mr_tex", _plain_cloth())
		_kit.set_shader_parameter("skin_by_hue", true)
	else:
		_kit.set_shader_parameter("albedo_tex", ALBEDO)
		_kit.set_shader_parameter("normal_tex", NORMAL)
		_kit.set_shader_parameter("mr_tex", METAL_ROUGH)
		_kit.set_shader_parameter("mask_tex", TEAM_MASK)
	_kit.set_shader_parameter("mean_lum", _rig.get_meta("mask_luminance", Vector2(0.11, 0.2)))
	body.material_override = _kit
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if base_body and default_loadout != null:
		set_loadout(default_loadout.duplicate(true))
	_build_rifle()
	CombatReactions.add_mirrors(_anim)
	_anim.play(&"idle")
	_clip = &"idle"


func is_base_body() -> bool:
	return _is_base


## Starts loading what every base-body soldier needs (scene, albedo, the kit parts all players wear) on background
## threads, so the first one built afterwards (a player card, the pregame line-up) doesn't stall. Safe to call again.
static func warm_up() -> void:
	for path in [BASE_SCENE_PATH, BASE_ALBEDO_PATH]:
		if (_base_scene if path == BASE_SCENE_PATH else _base_albedo) == null \
				and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path, "", true)
	PartCatalog.warm(SoldierLook3D.common_part_ids())


static func _base_res(path: String) -> Resource:
	var have: Resource = _base_scene if path == BASE_SCENE_PATH else _base_albedo
	if have != null:
		return have
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		have = ResourceLoader.load_threaded_get(path)
	if have == null:
		have = load(path)
	if path == BASE_SCENE_PATH:
		_base_scene = have
	else:
		_base_albedo = have
	return have


## Dresses this soldier in `l` (null: undressed), replacing what he wore. Base body only (the original kit is one mesh).
func set_loadout(l: SoldierLoadout) -> void:
	if not _is_base:
		push_warning("set_loadout needs the base body (GltfSoldierModel.base_body)")
		return
	for mi in _worn:
		mi.get_parent().remove_child(mi)
		mi.queue_free()
	_worn.clear()
	_body.mesh = _bare_mesh
	loadout = l
	if l != null:
		_worn = OutfitAssembler.dress(_skel, _body, _bare_mesh, l)
		_tint_worn()
	_head_ratio = Vector3.ZERO
	for mi in _worn:
		var p := PartCatalog.get_part(StringName(mi.name))
		if p != null and p.mesh != null and p.mesh.has_meta("skin_ratio"):
			_head_ratio = p.mesh.get_meta("skin_ratio")
	_apply_skin()


func _build_rifle() -> void:
	_rifle.name = "Rifle"
	_skel.add_child(_rifle)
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
	if not _rifle_solved or _solved_base != base_body:
		_solve_rifle()
		_rifle_solved = true
		_solved_base = base_body
		_anim.play(_clip)
		_anim.seek(0.0, true)
	for m: Array in [[_legs_mod, "LegLayer"], [_plant_mod, "FootPlant"], [_turn_mod, "TurnStep"], [_pitch_mod, "AimPitch"],
			[_head_mod, "HeadLook"], [_flinch_mod, "Flinch"], [_rig_mod, "RifleRig"]]:
		m[0].name = m[1]
		m[0].setup(self)
		_skel.add_child(m[0])


## Roughness 0.8, not metallic (G = roughness, B = metallic), for a body that comes with an albedo only.
static func _plain_cloth() -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	img.fill(Color(1.0, 0.8, 0.0))
	return ImageTexture.create_from_image(img)


## From the idle_aiming pose: the rifle with its pistol grip in the right palm, its handguard toward the left palm and
## its scope up; then that rifle relative to the right hand, and both hands relative to it.
func _solve_rifle() -> void:
	_anim.play(&"idle_aiming")
	_anim.seek(0.0, true)
	var rh := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_RightHand"))
	var lh := _skel.get_bone_global_pose(_skel.find_bone("mixamorig_LeftHand"))
	var rifle := two_hand_rifle(_palm("Right"), _palm("Left"), Vector3.UP)
	_rifle_in_hand = rh.affine_inverse() * rifle
	_right_in_rifle = rifle.affine_inverse() * rh
	_left_in_rifle = support_grip(lh, _palm("Left"), _bone_pos("LeftHandIndex1"), _bone_pos("LeftHandThumb1"))
	if _skel.find_bone("mixamorig_RightHandPinky1") >= 0:
		_left_in_rifle = hand_grip(lh, _hand_frame("Left"), LEFT_PALM_FULL, LEFT_FINGERS, Vector3(0, 0, -1))
		_right_in_rifle = hand_grip(rh, _hand_frame("Right"), RIGHT_PALM, RIGHT_FINGERS, Vector3(0, 0, 1))


## Full hands: the hand bone in the rifle frame with the palm centre at `palm_at`, the fingers along `fingers` and the
## palm facing `facing` (rifle-mesh units / axes). `frame` is _hand_frame's [palm centre, finger direction, palm
## normal] in skeleton space, `hand` the posed hand bone.
static func hand_grip(hand: Transform3D, frame: Array, palm_at: Vector3, fingers: Vector3, facing: Vector3) -> Transform3D:
	var inv := hand.basis.inverse()
	var have := _frame(inv * frame[1], inv * frame[2])
	var rot := _frame(fingers, facing) * have.inverse()
	return Transform3D(rot, palm_at * RIFLE_SCALE - rot * (hand.affine_inverse() * frame[0]))


## [palm centre, finger direction, palm normal] of a full hand (skeleton space), from the wrist, the middle-finger
## root and the knuckle line. Mixamo hands: the palm faces knuckles x along on the left, along x knuckles on the right.
func _hand_frame(side: String) -> Array:
	var wrist := _bone_pos(side + "Hand")
	var along := _bone_pos(side + "HandMiddle1") - wrist
	var knuckles := _bone_pos(side + "HandPinky1") - _bone_pos(side + "HandIndex1")
	var n := (knuckles.cross(along) if side == "Left" else along.cross(knuckles)).normalized()
	return [wrist + along * 0.5 + n * PALM_SKIN, along.normalized(), n]


## The left hand bone in the rifle frame for a support grip on the foregrip, from its posed bone `hand`, palm centre
## and its index and thumb roots (skeleton space; the rig has no other finger chains): the palm at LEFT_PALM, the
## fingers along LEFT_FINGERS and the thumb side along LEFT_THUMB_SIDE.
static func support_grip(hand: Transform3D, palm: Vector3, index: Vector3, thumb: Vector3) -> Transform3D:
	var inv := hand.basis.inverse()
	var have := _frame(inv * (index - hand.origin), inv * (thumb - hand.origin))
	var want := _frame(LEFT_FINGERS, LEFT_THUMB_SIDE)
	var rot := want * have.inverse()
	var palm_local := hand.affine_inverse() * palm
	return Transform3D(rot, LEFT_PALM * RIFLE_SCALE - rot * palm_local)


func _bone_pos(bone: String) -> Vector3:
	return _skel.get_bone_global_pose(_skel.find_bone("mixamorig_" + bone)).origin


## The rifle (skeleton space) with its pistol grip at `right_palm`, its grip-to-handguard line through `left_palm` and
## its scope as close to `up` as possible.
static func two_hand_rifle(right_palm: Vector3, left_palm: Vector3, up: Vector3) -> Transform3D:
	var rot := _frame(left_palm - right_palm, up) * _frame(RIFLE_HANDGUARD - RIFLE_GRIP, Vector3.UP).inverse()
	return Transform3D(rot, right_palm - rot * (RIFLE_GRIP * RIFLE_SCALE))


## Orthonormal basis with x along `along` and y as close to `up` as possible.
static func _frame(along: Vector3, up: Vector3) -> Basis:
	var x := along.normalized()
	var y := (up - x * up.dot(x)).normalized()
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
	_main_col = mute(color, MUTE_MAIN)
	_kit.set_shader_parameter("main_col", _main_col)
	_tinted = true
	_tint_worn()


## Shirt = main, trousers = base (the kit's lower half), or the trim when no base is given; armband = trim.
## Worn parts (base body) wear the main colour through their tint masks: the shirt's solid panels and the camo's green
## specks on sleeves and trousers; the rest of the camo, vest, helmet, boots, gloves and guards stay as baked.
func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	_second_col = mute(base if base.a > 0.0 else trim, MUTE_BASE)
	_kit.set_shader_parameter("second_col", _second_col)
	_kit.set_shader_parameter("trim_col", mute(trim, MUTE_TRIM))
	set_team_color(main)


func set_camo(on: bool) -> void:
	_kit.set_shader_parameter("camo", 1.0 if on else 0.0)


## Worn parts back to their baked colours (until the next set_team_color / set_outfit).
func clear_team_kit() -> void:
	_tinted = false
	_tint_worn()


## Puts the kit colours on the worn parts' part_tint.gdshader instance uniforms (their materials are shared).
func _tint_worn() -> void:
	for mi in _worn:
		if not mi.material_override is ShaderMaterial:
			continue
		var p := PartCatalog.get_part(StringName(mi.name))
		if p != null and "beard" in p.tags:
			mi.set_instance_shader_parameter(&"hair_col", _hair_col)
			continue
		var role := p.tint_role() if p != null else "none"
		mi.set_instance_shader_parameter(&"tint_col", _main_col if role in ["main", "base"] else _second_col)
		mi.set_instance_shader_parameter(&"tint_on", 1.0 if _tinted else 0.0)


## The hair colour (Look.HAIR) a worn facial-hair part (tag "beard") is drawn in.
func set_hair(color: Color) -> void:
	_hair_col = color
	_tint_worn()


## The skin tone (Look.SKIN): the baked skin scaled channel by channel by `tone / SKIN_BAKED` (linear), so SKIN_BAKED
## keeps the bake and the face keeps its shading and features. The ratio is softened (^SKIN_GAMMA) so the darkest tones
## keep readable features under the broadcast lighting. A worn head part (face slot) brings its own skin, so while one is
## worn the body's remaining skin follows the head's tone (its "skin_ratio" mesh meta) instead.
func set_skin(color: Color) -> void:
	_skin_tone = color
	_apply_skin()


func _apply_skin() -> void:
	if _head_ratio != Vector3.ZERO:
		_kit.set_shader_parameter("skin_ratio", _head_ratio)
		return
	if _skin_tone.a <= 0.0:
		_kit.set_shader_parameter("skin_ratio", Vector3.ONE)
		return
	var t := _skin_tone.srgb_to_linear()
	var b := SKIN_BAKED.srgb_to_linear()
	_kit.set_shader_parameter("skin_ratio", Vector3(pow(t.r / b.r, SKIN_GAMMA), pow(t.g / b.g, SKIN_GAMMA),
			pow(t.b / b.b, SKIN_GAMMA)))


var _skin_tone := Color(0, 0, 0, 0)   # the requested tone; alpha 0 = none (the bake)
var _head_ratio := Vector3.ZERO       # a worn head's skin over the body's bake; zero = no head worn
var _hair_col := Color("#3b2618")
const SKIN_GAMMA := 0.6


## The Look.SKIN tone closest to the baked face.
const SKIN_BAKED := Color("#ecbf98")
## Kit colour limits (max saturation, min value, max value): team colours are bright UI colours; cloth is duller and dark,
## since the broadcast lighting brightens albedo ~3.5x (the baked olive shirt is only ~0.37 sRGB).
const MUTE_MAIN := Vector3(0.5, 0.08, 0.22)
const MUTE_BASE := Vector3(0.35, 0.06, 0.26)
const MUTE_TRIM := Vector3(0.6, 0.15, 0.5)


static func mute(c: Color, lim: Vector3) -> Color:
	return Color.from_hsv(c.h, minf(c.s, lim.x), clampf(c.v, lim.y, lim.z))


func set_hint(hint: Dictionary) -> void:
	_move = hint.get("move", Vector2.ZERO)
	_engaged = hint.get("engaged", false)
	_head_hit = hint.get("head_hit", false)
	_limp = hint.get("limp", false)
	_crouched = hint.get("crouched", false)
	_sprint = hint.get("sprint", false)
	head_look = hint.get("look", 0.0)
	aim_pitch = hint.get("pitch", 0.0)
	aim_point = hint.get("aim_point", Vector3.INF)


## Standby on (Standby.UNARMED / ARMED / CHEER) or off; off draws the rifle again and leaves the clip to set_state.
func set_standby(mode: Standby) -> void:
	_standby = mode
	var armed := mode == Standby.ARMED or mode == Standby.OFF
	_rifle.visible = armed
	_rig_mod.active = armed
	if mode == Standby.OFF:
		return
	_standby_rng.randomize()
	if mode == Standby.CHEER:
		_next_cheer(0.2 if _clip != &"" else 0.0)
		return
	var base := standby_base()
	_play(base, STANDBY_BLEND if _clip != &"" else 0.0, true)
	_anim.speed_scale = 1.0
	_anim.seek(_standby_rng.randf() * _anim.get_animation(base).length, true)
	_standby_wait = _standby_rng.randf_range(STANDBY_GAP.x, STANDBY_GAP.y)
	_rig_mod.snap()


func standby() -> Standby:
	return _standby


## The loop standby rests in: breathing_idle, or rifle_idle when armed.
func standby_base() -> StringName:
	return &"rifle_idle" if _standby == Standby.ARMED else &"breathing_idle"


## Back to the resting loop now (e.g. the user grabs him to turn him), the next fidget a fresh gap away.
func standby_settle() -> void:
	if _standby == Standby.OFF:
		return
	if _clip != standby_base():
		_play(standby_base(), STANDBY_BLEND, true)
	_standby_wait = _standby_rng.randf_range(STANDBY_GAP.x, STANDBY_GAP.y)


## Plays one celebration (a CHEERS clip, or a random one when empty) over an UNARMED standby, then settles back to
## breathing; e.g. the star of a pregame line-up when the camera reaches him.
func flourish(clip := &"") -> void:
	if _standby != Standby.UNARMED:
		return
	var c := clip if clip != &"" else next_cheer(&"", _standby_rng)
	_play(c, 0.25, true)
	_anim.speed_scale = 1.0


func _next_cheer(blend: float) -> void:
	var c := next_cheer(_clip, _standby_rng) if cheer_clip == &"" else cheer_clip
	if _clip == &"cheer_clap" and _claps_left > 0:
		c = &"cheer_clap"
		_claps_left -= 1
		blend = 0.08
	elif c == &"cheer_clap":
		_claps_left = CLAP_REPEATS - 1
	_play(c, blend, true)
	_anim.speed_scale = 1.0


## A random celebration other than `last`.
static func next_cheer(last: StringName, rng: RandomNumberGenerator) -> StringName:
	var pool := CHEERS.filter(func(f: StringName) -> bool: return f != last)
	return pool[rng.randi_range(0, pool.size() - 1)]


func _clip_ending(blend: float) -> bool:
	return not _anim.is_playing() or _anim.current_animation_position >= _anim.current_animation_length - blend


func _process(delta: float) -> void:
	if _standby == Standby.CHEER:
		if _clip_ending(0.2 if _clip != &"cheer_clap" else 0.08):
			_next_cheer(0.2)
		return
	if _standby != Standby.UNARMED:
		return
	if _clip in STANDBY_FIDGETS or _clip in CHEERS:
		if _clip_ending(STANDBY_BLEND):
			standby_settle()
		return
	_standby_wait -= delta
	if _standby_wait <= 0.0:
		_play(next_fidget(_clip, _standby_rng), STANDBY_BLEND, true)


## A random fidget other than `last` (the one just played).
static func next_fidget(last: StringName, rng: RandomNumberGenerator) -> StringName:
	var pool := STANDBY_FIDGETS.filter(func(f: StringName) -> bool: return f != last)
	return pool[rng.randi_range(0, pool.size() - 1)]


func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	if _standby != Standby.OFF:
		set_standby(Standby.OFF)
	_firing = firing
	_speed = speed
	var entering := state != _state
	if entering:
		_prev_state = _state
		_state = state
	var clip := _shift.pick(self, state)
	clip = clip if clip != &"" else _choose()
	var restart := entering and state in [HIT, RELOAD, DEATH]
	_update_legs(clip)
	_play(clip, blend, restart)
	_anim.speed_scale = _shift.rate(self) if _shift.clip != &"" else _rate(clip)


## Picks the leg layer's gait clip while a standing upper-body clip plays on the move; it starts in step with the
## gait he was in.
func _update_legs(clip: StringName) -> void:
	var on := clip in LEG_LAYER_CLIPS and _speed > LEG_MIN_SPEED and _move.length() > 0.1
	if on:
		_pick_gait()
		var legs := &"limp_walk" if _limp and _anim.has_animation(&"limp_walk") else StringName("%s_%s" % ["crouch_walk" if _crouched else _gait, _dir])
		if not _legs_on and _legs_w <= 0.0 and _is_gait(_clip) and _anim.current_animation_length > 0.0:
			_legs_phase = fposmod(_anim.current_animation_position / _anim.current_animation_length, 1.0)
		_legs_clip = legs
		_legs_rate = clampf(_speed / maxf(_natural(legs), 0.01), RATE_MIN, RATE_MAX) if legs == &"limp_walk" else _rate(legs)
	_legs_on = on


## Re-picks the gait and direction for the speed and move hint, unless one was picked within GAIT_HOLD.
func _pick_gait() -> void:
	if _since_gait < GAIT_HOLD:
		return
	var d := nearest_dir(_move, _dir)
	var g := "sprint" if _sprint else gait_for(_speed, _gait_speeds(), _gait)
	if d != _dir or g != _gait:
		_since_gait = 0.0
	_dir = d
	_gait = g


## The clip for the current state, from the move / engaged hints and (hit, death) how he was hit.
func _choose() -> StringName:
	match _state:
		WALK, RUN, SPRINT:
			if _limp and _anim.has_animation(&"limp_walk"):   # the rifle upper body over limp_walk's legs
				return &"idle_aiming" if _firing or _engaged else &"idle"
			_pick_gait()
			return StringName("%s_%s" % [_gait, _dir])
		CROUCH:
			if _speed > 0.3 and _move.length() > 0.1:
				_dir = nearest_dir(_move, _dir)
				return StringName("crouch_walk_" + _dir)
			return &"crouch_aiming" if _firing or _engaged else &"crouch"
		AIM, PEEK:
			return &"idle_aiming"
		RELOAD:
			return &"reload_crouched" if _crouched and _anim.has_animation(&"reload_crouched") else &"reload"
		CELEBRATE:
			return &"victory"
		HIT:
			return CombatReactions.hit_clip(CROUCH if _crouched else _prev_state, _head_hit)   # a crouched reload stays down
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


## The gait (GAITS entry) for a world ground speed, given each gait's natural world speed; keeps `current` within
## GAIT_BAND of a switch speed.
static func gait_for(speed: float, natural: Array, current := "walk") -> String:
	var i := maxi(GAITS.find(current), 0)
	while i + 1 < GAITS.size() and speed > sqrt(natural[i] * natural[i + 1]) * (1.0 + GAIT_BAND):
		i += 1
	while i > 0 and speed < sqrt(natural[i - 1] * natural[i]) * (1.0 - GAIT_BAND):
		i -= 1
	return GAITS[i]


## Each gait's natural forward speed in world metres per second (its forward clip's stride speed times ACTOR_SCALE).
func _gait_speeds() -> Array:
	var out := []
	for g in GAITS:
		out.append(_natural(StringName(g + "_forward")))
	return out


## The world ground speed at which `clip`, played at 1x, keeps this body's planted foot still.
func _natural(clip: StringName) -> float:
	return stride_speed(_anim.get_animation(clip), _skel) * ACTOR_SCALE


## How fast the planted foot of `skel` moves back under him while `anim` plays at 1x, in model metres per second: the
## ground speed the clip is in step with. The clips' "speed" metas were measured on the Meshy kit body; the base body's
## legs are shaped differently, so the same clip strides about half as fast on it, and a rate from the meta made its
## feet slide. Sampled from the tracks by forward kinematics (the live player is not disturbed), cached per body.
static func stride_speed(anim: Animation, skel: Skeleton3D) -> float:
	return GltfFootPlant.stride(anim, skel).x


## The planted toe's height (skeleton space) while `anim` plays: the ground FootPlant pins feet to.
static func stride_ground(anim: Animation, skel: Skeleton3D) -> float:
	return GltfFootPlant.stride(anim, skel).y


func _play(clip: StringName, blend: float, restart: bool) -> void:
	if clip == _clip and not restart:
		return
	var phase := -1.0
	if _legs_w > 0.0 and _is_gait(clip) and not _is_gait(_clip):
		phase = _legs_phase    # back to plain locomotion in step with the leg layer
	elif _clip != &"" and _anim.has_animation(_clip) and _anim.get_animation(_clip).loop_mode != Animation.LOOP_NONE:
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


## Playback rate: gaits follow the ground speed (the clip's stride speed on this body), hits are sped up.
func _rate(clip: StringName) -> float:
	var a := _anim.get_animation(clip)
	if _is_gait(clip):
		var natural := _natural(clip)
		var lo := SPRINT_RATE_MIN if _sprint and String(clip).begins_with("sprint_") else RATE_MIN
		return clampf(_speed / natural, lo, RATE_MAX) if natural > 0.0 and _speed > 0.05 else 1.0
	if String(clip).begins_with("hit_"):
		return maxf(1.0, a.length / (HIT_SHOWN * float(get_meta(&"hit_pace", 1.0))))   # his Toughness (SoldierActor)
	var rr := float(get_meta(&"reload_rate", 1.0))   # the Weapons Lab's mag-seat sync; a crouched reload takes as long
	return rr * a.length / _anim.get_animation(&"reload").length if String(clip).begins_with("reload") else 1.0


func get_muzzle() -> Node3D:
	return _muzzle


## Freezes the current clip at `time` seconds (clamped to its length); for review shots and tests.
func pose_at(time: float) -> void:
	_anim.seek(minf(time, _anim.current_animation_length), true)
	_anim.speed_scale = 0.0
	_rig_mod.snap()


func current_clip() -> StringName:
	return _clip


## Plays `clip` at `rate` (negative: backwards), bypassing set_state, cross-faded over `blend` (0: cut). For PilotBody.
func play_clip(clip: StringName, rate := 1.0, blend := 0.0) -> void:
	_play(clip, blend, true)
	_anim.speed_scale = rate
	if rate < 0.0 and _anim.has_animation(clip):
		_anim.seek(maxf(_anim.get_animation(clip).length - 0.001, 0.0), true)   # the full length wraps a loop to 0
	if blend <= 0.0: _rig_mod.snap()


## Hands the clips to an outside director (CombineNpcDirector): no standby fidgets; the rifle drawn only when `armed`.
func set_directed(armed: bool) -> void:
	_standby = Standby.OFF
	_rifle.visible = armed
	_rig_mod.active = armed


## Director playback: cross-fade over `blend` at `rate` (negative: backwards, from the end when `at` is 0), from `at` s.
func direct_clip(clip: StringName, blend: float, rate := 1.0, at := 0.0) -> void:
	_anim.play(clip, blend, rate, rate < 0.0)
	_anim.seek(_anim.get_animation(clip).length if rate < 0.0 and at <= 0.0 else at)
	_anim.speed_scale = 1.0
	_clip = clip


## Walks forward unarmed at `speed` m/s (caller moves him) on UNARMED standby; the rifle walk without walk_unarmed.
func stroll(speed: float, blend := 0.2) -> void:
	if not _anim.has_animation(WALK_UNARMED):
		set_state(WALK, false, speed, blend)
		return
	_standby = Standby.UNARMED
	_rifle.visible = false
	_rig_mod.active = false
	_play(WALK_UNARMED, blend, true)
	_anim.speed_scale = clampf(speed / maxf(_natural(WALK_UNARMED), 0.01), RATE_MIN, RATE_MAX)
	_standby_wait = INF


## Moves without the rifle at `speed` m/s (player mode in the career combine; the caller moves him and plays this every frame):
## breathing_idle standing, else the unarmed gait for the pace. Scenes without jog / run / sprint_unarmed fall back to
## walk_unarmed played faster. `move` is his travel in his own frame (x right, y back): off his facing (backpedal, strafe,
## diagonals) the 8-way unarmed jog set (jog_backward, jog_left, ...) plays instead, forward keeps the gaits above.
## set_armed(true) gives the rifle back.
func move_unarmed(speed: float, move := Vector2.ZERO, blend := 0.2) -> void:
	set_armed(false)
	_legs_on = false
	var clip := &"breathing_idle"
	if speed > 0.4:
		_unarmed_dir = nearest_dir(move, _unarmed_dir)
		clip = unarmed_gait(speed)
		var dir_clip := StringName("jog_" + _unarmed_dir)
		if _unarmed_dir != "forward" and _anim.has_animation(dir_clip):
			clip = dir_clip
	else:
		_unarmed_dir = "forward"
	if not _anim.has_animation(clip):
		return
	if clip != _clip:
		_play(clip, blend, true)
	var natural := _natural(clip) if clip != &"breathing_idle" else 0.0
	_anim.speed_scale = clampf(speed / natural, RATE_MIN, UNARMED_RATE_MAX) if natural > 0.0 else 1.0


## The unarmed gait whose stride is nearest `speed` (rate nearest 1x: no slow-motion cadence), current kept by GAIT_BAND.
func unarmed_gait(speed: float) -> StringName:
	var best := WALK_UNARMED
	var best_d := INF
	for g: StringName in UNARMED_GAITS:
		var d := absf(log(speed / _natural(g))) - (GAIT_BAND if g == _clip else 0.0) if _anim.has_animation(g) else INF
		if d < best_d:
			best = g
			best_d = d
	return best


## Shows or hides the M4 and the arms' IK onto it (unarmed: move_unarmed; armed: set_state takes over again).
func set_armed(armed: bool) -> void:
	_rifle.visible = armed
	_rig_mod.active = armed
	if armed:
		_rig_mod.snap()

# Read access for tools (tools/outfit_lab.gd).
func skeleton() -> Skeleton3D:
	return _skel


func animation_player() -> AnimationPlayer:
	return _anim


func body_instance() -> MeshInstance3D:
	return _body


## The base body without any part's covered skin removed.
func bare_body_mesh() -> ArrayMesh:
	return _bare_mesh


func worn_instances() -> Array[MeshInstance3D]:
	return _worn


func rifle_node() -> Node3D:
	return _rifle


func rifle_rig() -> SkeletonModifier3D:
	return _rig_mod


func foot_plant() -> SkeletonModifier3D:
	return _plant_mod


func kick() -> void:
	_kick = 1.0


func begin_death(shot_local: Vector2, headshot: bool, ragdoll := false, region := &"") -> void:
	var was := CROUCH if _crouched else (_prev_state if _state == HIT else _state)
	var mirror := _anim.has_animation(CombatReactions.DEATH_LEFT)
	_death_clip = CombatReactions.death_clip(shot_local, headshot, was == CROUCH, was in [RUN, SPRINT], region, mirror)
	_death_turn = CombatReactions.death_turn(shot_local, mirror)
	if ragdoll and CombatReactions.wants_ragdoll(shot_local, headshot, was == CROUCH, region) and is_inside_tree():
		GltfRagdoll.spawn(self, global_basis * Vector3(shot_local.x, 0.0, shot_local.y), "Head")


## The procedural flinch: kicks Mixamo bone `bone` (no prefix) along `dir_world` at `strength` rad/s (GltfFlinch).
func flinch(bone: String, dir_world: Vector3, strength: float) -> void:
	_flinch_mod.kick(bone, dir_world, strength)


## Driven (the replay): the clips advance only in advance(), on the replay's scaled clock, so a slow-motion kill
## plays its hit and death clips in slow motion too.
func set_driven(on: bool) -> void:
	_driven = on
	_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if on else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


func is_driven() -> bool:
	return _driven


func settle_death() -> void:
	if _clip != _death_clip or not _anim.has_animation(_clip):
		return
	_anim.play(_clip, 0.0)
	_anim.seek(_anim.get_animation(_clip).length, true)
	_rig.rotation.y = PI + _death_turn
	_rig_mod.snap()


func advance(delta: float) -> void:
	if _driven:
		_anim.advance(delta)
	if _state == DEATH:
		_rig.rotation.y = lerp_angle(_rig.rotation.y, PI + _death_turn, 1.0 - exp(-DEATH_TURN_RATE * delta))
	else:
		_rig.rotation.y = PI + _turn_mod.tick(delta)   # the feet's own yaw while he turns on the spot
	_since_gait += delta
	_legs_w = move_toward(_legs_w, 1.0 if _legs_on else 0.0, delta * LEG_RATE)
	if _legs_clip != &"" and (_legs_on or _legs_w > 0.0):
		_legs_phase = fposmod(_legs_phase + delta * _legs_rate / _anim.get_animation(_legs_clip).length, 1.0)
	if _kick > 0.0:
		_kick = maxf(0.0, _kick - delta * 9.0)


## The two-hand (0 = right hand only) and shoulder (1 = butt in the pocket) weights the current clip asks of the rig.
func rig_targets() -> Vector2:
	var two := 0.0 if _clip in ONE_HAND_CLIPS or String(_clip).contains("death_") or String(_clip).begins_with("sprint_") else 1.0
	return Vector2(two, 1.0 if _clip in AIM_CLIPS else 0.0)


## The rifle's rest place behind the muzzle while recoiling, in metres along the stock.
func kick_offset() -> float:
	return 0.05 * _kick


## The leg layer's weight now (0 = the upper-body clip's own legs) and its gait clip; for tests and tools.
func leg_layer() -> Array:
	return [_legs_w, _legs_clip]
