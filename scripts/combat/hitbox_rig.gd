class_name HitboxRig
extends RefCounted
## One soldier's bone hitboxes outside PLAY (PilotHitboxes there): the career FPS units, the combine's recruit and OPFOR.
## A CombatHitbox per HitRegions.SEGS segment of his animated skeleton, moved onto the bones by sync(), so a round hits
## what is drawn: an elbow past cover, a head over a crate. A body without a skeleton (no model, headless tests) gets a
## mannequin of the same regions placed from its own transform.
## Damage goes to `body`: body.take_region_damage(amount, region, info) when it has one, else body.take_damage(amount,
## info) with info.region set. A round of his own team stops on his boxes without damage (CombatHitbox.friendly_to).

const POINT_RANK := {HitRegions.CHEST: 0, HitRegions.HEAD: 1, HitRegions.BELLY: 2, HitRegions.NECK: 3,
	HitRegions.ARM: 4, HitRegions.LEG: 5}
## Standing height the mannequin is laid out for; a crouch squashes it (sync's `height`).
const STAND := 1.8
## The mannequin, facing -Z: [region, centre (x, y) m, radius m, capsule height m (0: a sphere)].
const MANNEQUIN := [
	[HitRegions.HEAD, Vector2(0.0, 1.66), 0.12, 0.0],
	[HitRegions.NECK, Vector2(0.0, 1.5), 0.065, 0.16],
	[HitRegions.CHEST, Vector2(0.0, 1.28), 0.18, 0.42],
	[HitRegions.BELLY, Vector2(0.0, 0.98), 0.16, 0.3],
	[HitRegions.ARM, Vector2(-0.3, 1.16), 0.06, 0.62], [HitRegions.ARM, Vector2(0.3, 1.16), 0.06, 0.62],
	[HitRegions.LEG, Vector2(-0.12, 0.45), 0.085, 0.9], [HitRegions.LEG, Vector2(0.12, 0.45), 0.085, 0.9],
]

var body: Node3D
## Where the mannequin boxes are placed from when there is no skeleton (default: `body`).
var anchor: Node3D
var owner_id := -1
var team := -1
## The layer his boxes are on while he is up (HITBOX: everyone's rounds see them; his own skip them by RID).
var layer := CombatLayers.HITBOX
var boxes: Array = []
var _on := false
var _slot := 0
static var _slots := 0
static var _stride_frame := -1
static var _stride := 1


func _init(p_body: Node3D, p_owner_id := -1, p_team := -1) -> void:
	body = p_body
	owner_id = p_owner_id
	_slots += 1
	_slot = _slots
	team = p_team


## The boxes, under `parent` (top-level, so where they hang does not matter): on the bones of `skel` (Mixamo, sized by
## `bone_scale` x the life-size radii), else the mannequin. Off until the first sync(true).
func build(parent: Node, skel: Skeleton3D = null, bone_scale := 1.0) -> HitboxRig:
	clear()
	if skel != null and skel.find_bone("mixamorig_Hips") >= 0:
		for s: Array in HitRegions.SEGS:
			var b0 := skel.find_bone("mixamorig_" + String(s[1]))
			if b0 < 0:
				continue
			var h := _add(parent, s[0], float(s[3]) * bone_scale)
			h.skel = skel
			h.b0 = b0
			h.b1 = skel.find_bone("mixamorig_" + String(s[2]))
	if boxes.is_empty():
		for m: Array in MANNEQUIN:
			var h := _add(parent, m[0], float(m[2]))
			h.at = Vector3(m[1].x, m[1].y, 0.0)
			h.h = float(m[3])
	_on = true
	sync(false)
	return self


func skinned() -> bool:
	return not boxes.is_empty() and (boxes[0] as Box).skel != null


## Every frame after his model posed: boxes onto the bones (or the mannequin onto him, `height` tall) and on while `on`.
## On Low and Web a standing rig re-poses every LiveFireBudget.pose_stride() frames (rigs staggered), so a round meets the
## pose of a frame or so ago; High re-poses every frame. Going on or off always applies at once.
func sync(on: bool, height := STAND) -> void:
	var lay := layer if on else 0
	if on and _on and _skip():
		return
	var k := clampf(height / STAND, 0.3, 1.2)
	var src := anchor if anchor != null else body
	var xf := src.global_transform if src != null and src.is_inside_tree() else Transform3D.IDENTITY
	var shared := false
	var sx := Transform3D()
	for b: Box in boxes:
		if not is_instance_valid(b):
			continue
		b.team = team
		b.owner_id = owner_id
		if lay != b.collision_layer:
			b.collision_layer = lay
		if not (on or _on) or not b.is_inside_tree():
			continue
		var ok := b.follow_from(sx) if shared else b.follow()
		if ok and not shared:
			shared = true
			sx = b._pose.xform()   # one skeleton under all his boxes
		if not ok:
			b.place(xf * Vector3(b.at.x, b.at.y * k, 0.0), b.radius, b.h)
	_on = on


# Whether this frame is not this rig's to re-pose (LiveFireBudget.pose_stride).
func _skip() -> bool:
	var f := Engine.get_process_frames()
	if f != _stride_frame:
		_stride_frame = f
		_stride = LiveFireBudget.pose_stride(LiveFireBudget.tier())
	return _stride > 1 and (f + _slot) % _stride != 0


func on() -> bool:
	return _on


## His boxes' RIDs (his own rounds and sight lines skip them).
func rids() -> Array[RID]:
	var out: Array[RID] = []
	for b: Box in boxes:
		if is_instance_valid(b):
			out.append(b.get_rid())
	return out


## Where to aim at him, most wanted first: the chest, the head, the belly, the neck, then the arms and the legs (what
## pokes out past cover). Shooter.pick_point takes the first it can see.
func points() -> Array:
	var ranked: Array = []
	var i := 0
	for b: Box in boxes:
		if is_instance_valid(b) and b.collision_layer != 0:
			ranked.append([int(POINT_RANK.get(b.region, 9)), i, b.global_position])
		i += 1
	ranked.sort_custom(func(a: Array, c: Array) -> bool: return a[0] < c[0] or (a[0] == c[0] and a[1] < c[1]))
	var out: Array = []
	for r: Array in ranked:
		out.append(r[2])
	return out


## The middle of `region` as drawn now (INF: no such box).
func aim_point(region := HitRegions.CHEST) -> Vector3:
	for b: Box in boxes:
		if is_instance_valid(b) and b.region == region:
			return b.global_position
	return Vector3.INF


func owns(collider: Object) -> bool:
	return collider is Box and (collider as Box).rig == self


func clear() -> void:
	for b: Box in boxes:
		if is_instance_valid(b):
			b.queue_free()
	boxes.clear()


## The body a collider belongs to: a rig box's soldier, else the collider itself.
static func body_of(collider: Object) -> Object:
	if collider is Box:
		return (collider as Box).body
	return collider


func _add(parent: Node, region: StringName, r: float) -> Box:
	var h := Box.new()
	h.rig = self
	h.body = body
	h.region = region
	h.radius = r
	h.team = team
	h.owner_id = owner_id
	h.name = "Hit_%s_%d" % [region, boxes.size()]
	parent.add_child(h)
	boxes.append(h)
	return h


## One box: its damage goes to the body, scaled by its region (a head hit is the rifle's headshot, already doubled).
class Box extends CombatHitbox:
	var rig: HitboxRig
	var body: Node
	var at := Vector3.ZERO
	var h := 0.0

	func take_damage(amount: float, info: Dictionary = {}) -> float:
		if body == null or not is_instance_valid(body):
			return 0.0
		var head := is_head() or bool(info.get("headshot", false))
		var dmg := amount * (1.0 if head else mult())
		var i := info.duplicate()
		i["region"] = region
		i["hitbox"] = self
		if body.has_method("take_region_damage"):
			return float(body.take_region_damage(dmg, region, i))
		var r: Variant = body.take_damage(dmg, i)
		return float(r) if (r is float or r is int) else dmg

	## Down with him (FpsWeapon's kill marker).
	func is_down() -> bool:
		return FpsWeapon.is_down(body) if body != null and is_instance_valid(body) else true

	## The Mixamo bone the box hangs from ("" on the mannequin): the hit reaction's limb.
	func bone() -> String:
		return skel.get_bone_name(b0) if skel != null and is_instance_valid(skel) and b0 >= 0 else ""

	## His ratings and pace, for FpsWeapon's graze.
	func rating_stats() -> Dictionary:
		return body.rating_stats() if body != null and is_instance_valid(body) and body.has_method("rating_stats") else {}

	func move_fraction_now() -> float:
		if body != null and is_instance_valid(body) and body.has_method("move_fraction_now"):
			return float(body.move_fraction_now())
		return 0.0
