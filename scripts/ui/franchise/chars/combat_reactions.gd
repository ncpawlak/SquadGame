class_name CombatReactions
extends RefCounted
## How a soldier reacts to a round, by where it hit him (HitRegions), which way it travelled and what he was doing.
## Generic and static: any model / mode with a region and a shot direction (PLAY today; watch, career and combine later).
##
## Hits: every hit kicks the bone it landed on (GltfFlinch, a spring over the current clip); a big hit (big_hit) also
## plays the hit clip for the state he was in (hit_clip). A head hit he survives snaps the head (the flinch) over
## hit_headshot standing / hit_crouched crouched.
## Deaths (death_clip), by where each clip really falls (measured; the pack's names don't say). shot_local is the bullet's
## travel in his frame (x his right, y his back), so (0, 1) is a shot from the front:
##   standing  front: head death_front_headshot (short fall back), else death_fall_back (falls back far)
##             behind: running death_running (falls forward, keeps going), head death_back_headshot, leg death_front,
##                     else death_back (all fall forward)
##             his right: death_right (falls to his left)   his left: death_left (death_right mirrored at runtime,
##                     MIRROR_LIB) or, without it, death_front_headshot turned a quarter toward the shot (death_turn)
##   crouched  front: head death_crouch_headshot (snaps back, slumps), else death_crouch_back (falls back)
##             behind: death_crouch_headshot (the nearest forward fall); a head shot from behind ragdolls on High
##                     (wants_ragdoll) over it
## Leg wounds: wound() slows the sim's soldier (Combatant.limp); the model limps (limp_walk legs under the rifle).

const HEAD := HitRegions.HEAD
const LEG := HitRegions.LEG
const ARM := HitRegions.ARM
## The per-player library the mirrored clips go in (the scene's shared one keeps its clips).
const MIRROR_LIB := &"combat"
const DEATH_LEFT := &"combat/death_left"
## Clips mirrored left / right at runtime: [source, mirrored name].
const MIRRORS := [[&"death_right", &"death_left"]]
## A leg hit he survives slows him to this share of his pace for the rest of his life (no ratings; else by Injury).
const LIMP_RATE := 0.6
## A limb hit this big (engine hp) also plays the hit clip; any torso / head hit does.
const BIG_HIT := 25.0
## The flinch's kick (rad/s) for a big hit and a small one.
const KICK_BIG := 7.0
const KICK_SMALL := 4.0
## The bone a region's flinch lands on when the hit bone is not known.
const REGION_BONE := {HEAD: "Head", HitRegions.NECK: "Neck", HitRegions.CHEST: "Spine2", HitRegions.BELLY: "Spine",
	ARM: "RightArm", LEG: "RightUpLeg"}

static var _mirrored := {}   # source Animation -> its mirror


## The hit clip for the state he was hit in: a head hit snaps the head back (hit_headshot, standing; the leg layer keeps
## a moving soldier striding), except crouched, where hit_crouched keeps him down.
static func hit_clip(was: StringName, head := false) -> StringName:
	if head and was != SoldierModel.CROUCH:
		return &"hit_headshot"
	match was:
		SoldierModel.CROUCH:
			return &"hit_crouched"
		SoldierModel.SPRINT:
			return &"hit_sprinting"
		SoldierModel.WALK, SoldierModel.RUN:
			return &"hit_walking"
	return &"hit_standing"


## Deterministic death (no randomness: the sim is deterministic) by region x posture x shot direction x moving; falls
## away from the shooter. `mirror`: the model has DEATH_LEFT.
static func death_clip(shot_local: Vector2, headshot: bool, crouched: bool, moving := false, region := &"",
		mirror := false) -> StringName:
	var d := _dir(shot_local)
	var head := headshot or region == HEAD
	if crouched:
		if d.y >= 0.0:
			return &"death_crouch_headshot" if head else &"death_crouch_back"
		return &"death_crouch_headshot"
	if d.x < -0.7:    # travelling to his left: shot from his right
		return &"death_right"
	if d.x > 0.7:
		return DEATH_LEFT if mirror else &"death_front_headshot"
	if d.y >= 0.0:
		return &"death_front_headshot" if head else &"death_fall_back"
	if moving:
		return &"death_running"
	if head:
		return &"death_back_headshot"
	return &"death_front" if region == LEG else &"death_back"


## The yaw (radians, + turns him to his left) he twists through as he dies: a quarter turn toward a shot from his left
## when there is no mirrored fall to his right, else none.
static func death_turn(shot_local: Vector2, mirror := false) -> float:
	return PI * 0.5 if _dir(shot_local).x > 0.7 and not mirror else 0.0


## The one death without a clip of its own: a crouched head shot from behind. On High it ragdolls.
static func wants_ragdoll(shot_local: Vector2, headshot: bool, crouched: bool, region := &"") -> bool:
	return crouched and (headshot or region == HEAD) and _dir(shot_local).y < 0.0


## Whether a hit plays the hit clip (else only the flinch): every torso / head hit, and limb hits of BIG_HIT or more.
static func big_hit(region: StringName, damage: float) -> bool:
	return not (region == ARM or region == LEG) or damage >= BIG_HIT


## The Mixamo bone (no prefix) the flinch lands on: `bone` when known, else the region's.
static func flinch_bone(region: StringName, bone := "") -> String:
	return bone.trim_prefix("mixamorig_") if bone != "" else String(REGION_BONE.get(region, "Spine2"))


## A live round on `a`'s `region` (the first-person surfaces: a career match, the Combine; PLAY does the same in
## PilotFire): the hit clip and flinch, the head snap, or (`killed`) the death falling away from the shooter. `info` is
## the round's hit (FpsWeapon: source, origin, position, headshot, hitbox), `damage` what it did.
static func react(a: SoldierActor, region: StringName, info: Dictionary, damage: float, killed: bool) -> void:
	if a == null or not is_instance_valid(a):
		return
	var from := Vector3.INF
	var src: Variant = info.get("source")
	if src is Node3D and is_instance_valid(src):
		from = (src as Node3D).global_position
	elif info.get("origin") is Vector3:
		from = info["origin"]
	var at: Variant = info.get("position")
	var to: Vector3 = at if at is Vector3 else a.global_position
	var dir := to - from if from.x < INF else Vector3.ZERO
	var head := region == HEAD or bool(info.get("headshot", false))
	if killed:
		a.notify_kill(Vector2(from.x, from.z) if from.x < INF else Vector2.INF, head, region)
	elif head:
		a.notify_headshot(dir)
	else:
		var box: Variant = info.get("hitbox")
		var bone: String = box.bone() if box is Object and is_instance_valid(box) and (box as Object).has_method(&"bone") else ""
		a.notify_hit(region, dir, big_hit(region, damage), bone)


## A hit he survives: a leg wound slows `c` (a MatchEngine.Combatant) for the rest of his life, by his Injury rating
## (Shooter.limp_rate: a sound body keeps more of his pace; LIMP_RATE without match ratings).
static func wound(c: Object, region: StringName) -> void:
	if c != null and region == LEG:
		var st: Variant = c.get(&"_stats")
		var rate := Shooter.limp_rate(st) if st is Dictionary and not (st as Dictionary).is_empty() else LIMP_RATE
		c.set(&"limp", minf(float(c.get(&"limp")), rate))


## Adds MIRROR_LIB (each MIRRORS clip mirrored left / right) to `anim`; the mirrors are built once and shared.
static func add_mirrors(anim: AnimationPlayer) -> void:
	if anim.has_animation_library(MIRROR_LIB):
		return
	var lib := AnimationLibrary.new()
	for m: Array in MIRRORS:
		if anim.has_animation(m[0]):
			var src := anim.get_animation(m[0])
			if not _mirrored.has(src):
				_mirrored[src] = mirror_clip(src)
			lib.add_animation(m[1], _mirrored[src])
	anim.add_animation_library(MIRROR_LIB, lib)


## `a` mirrored across his left / right: Left and Right bone tracks swapped, rotations reflected across the YZ plane
## ((x, y, z, w) -> (x, -y, -z, w)) and positions' x negated. The Mixamo rest poses are mirror images to within a few
## centimetres, so the mirror's joints land within ~0.1 m of the source's mirrored.
static func mirror_clip(a: Animation) -> Animation:
	var m: Animation = a.duplicate(true)
	for i in m.get_track_count():
		var p := String(m.track_get_path(i))
		m.track_set_path(i, NodePath(p.replace("Left", "#").replace("Right", "Left").replace("#", "Right")))
		var ty := m.track_get_type(i)
		for k in m.track_get_key_count(i):
			if ty == Animation.TYPE_ROTATION_3D:
				var q: Quaternion = m.track_get_key_value(i, k)
				m.track_set_key_value(i, k, Quaternion(q.x, -q.y, -q.z, q.w))
			elif ty == Animation.TYPE_POSITION_3D:
				var v: Vector3 = m.track_get_key_value(i, k)
				m.track_set_key_value(i, k, Vector3(-v.x, v.y, v.z))
	return m


static func _dir(shot_local: Vector2) -> Vector2:
	return shot_local.normalized() if shot_local.length() > 0.01 else Vector2(0, 1)
