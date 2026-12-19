class_name CombineOpforFigure
extends Node3D
## How one Hill OPFOR (CombineOpfor) looks in the world: a SoldierActor on the base body in the OPFOR kit (combat shirt,
## plate carrier, multicam, a red helmet cover and red armbands on both arms so they read at 40 m), fed a snapshot from
## the bot every SNAP_SECS, plus bone hitboxes (HitboxRig) on his animated skeleton that the recruit's live rounds hit:
## where a round lands decides the damage (HitRegions), so an elbow or a head over the plywood can be shot and a ducked
## body behind it is covered (the plywood carries a bullet stop on the hitbox layer). take_region_damage forwards to
## `hit`. The node itself sits at the ground height under him (the actor works on a flat floor); the actor and his
## boxes carry his x / z.

signal hit(id: int, amount: float, headshot: bool)

const SNAP_SECS := 0.1
const KIT_MAIN := Color(0.3, 0.33, 0.24)
const KIT_TRIM := Color(0.75, 0.08, 0.06)
const RED := Color(0.78, 0.07, 0.05)
const GEAR := ["shirt_combat_torso", "shirt_combat_sleeve_long_L", "shirt_combat_sleeve_long_R", "pants_multicam",
		"boots_coyote", "vest_plate_carrier", "helmet_fast", "glove_tactical_L", "glove_tactical_R"]
const HEADS := ["head_h2", "head_h3", "head_h5", "head_h6", "head_h8"]
## OPFOR's team on the boxes (the recruit's rounds are team 0).
const TEAM := 1
const STAND_H := 1.85
const CROUCH_H := 0.95
## Armbands round both upper arms: bone-local offset along the bone, radius and height (metres, before the body scale).
const BAND_AT := 0.13
const BAND_R := 0.088
const BAND_H := 0.1

var id := -1
var actor: SoldierActor
## His bone hitboxes; `target` is the chest box (where to aim at him).
var rig: HitboxRig
var target: CombatHitbox
## The bot this figure last showed (its `alive` is the kill truth for the hit marker).
var bot: CombineOpfor
var _snap_t := 0.0
var _last := Vector2.INF
var _was_alive := true
var _fired_t := 0.0
var _hit_t := 0.0
# The last round on him (take_region_damage): his flinch, or the way he falls, reads it (as a franchise soldier's).
var _hit_region := &""
var _hit_info := {}
var _hit_dmg := 0.0


## A figure for OPFOR `p_id` standing at `at` (world x / z).
func _init(p_id := -1, at := Vector2.ZERO) -> void:
	id = p_id
	name = "Opfor%d" % p_id
	var was_base := GltfSoldierModel.base_body
	var was_loadout := GltfSoldierModel.default_loadout
	GltfSoldierModel.base_body = true
	GltfSoldierModel.default_loadout = null
	actor = SoldierActor.new()
	GltfSoldierModel.base_body = was_base
	GltfSoldierModel.default_loadout = was_loadout
	actor.name = "Actor"
	actor.show_ring = false
	actor.show_nameplate = false
	actor.ground_fx = false
	actor.ragdoll_fx = false
	actor.tick_seconds = SNAP_SECS
	actor.set_outfit(KIT_MAIN, KIT_TRIM)
	add_child(actor)
	var g := actor.model as GltfSoldierModel
	if g != null and g.is_base_body():
		g.set_loadout(SoldierLoadout.of(GEAR + [HEADS[absi(p_id) % HEADS.size()]]))
		_red_kit(g)
	actor.update_lod(Vector3.ZERO, 0)
	rig = HitboxRig.new(self, p_id, TEAM)
	rig.anchor = actor
	rig.build(self, g.skeleton() if g != null else null, SoldierActor.BODY_SCALE)
	target = _box(HitRegions.CHEST)
	place(at)


## Snaps him to `at` without the walk in between.
func place(at: Vector2) -> void:
	actor.snap_to(at)
	_last = at
	_set_ground(at)
	rig.sync(_was_alive)


## One frame: the bot `o` as it stands now and `player` (world), the recruit he fights.
func sync(o: CombineOpfor, player: Vector3, dt: float) -> void:
	bot = o
	_snap_t -= dt
	_fired_t = maxf(_fired_t - dt, 0.0)
	_hit_t = maxf(_hit_t - dt, 0.0)
	# Always solid while he lives: ducked, his crouched body sits behind the plywood (its bullet stop takes the rounds);
	# what pokes out, or all of him flanked or seen from above, takes them. (Switching them off in HIDE made him a ghost.)
	rig.sync(o.alive, CROUCH_H / STAND_H * HitboxRig.STAND if o.crouched() else HitboxRig.STAND)
	o.muzzle = muzzle_at()
	if o.alive != _was_alive and not o.alive:
		actor.notify_kill(Vector2(player.x, player.z), _hit_region == HitRegions.HEAD, _hit_region)
	if _snap_t > 0.0 and o.alive == _was_alive:
		_set_ground(Vector2(actor.position.x, actor.position.z))
		return
	_snap_t = SNAP_SECS
	_was_alive = o.alive
	var p2 := Vector2(player.x, player.z)
	var cover: Vector2 = o.spots[o.spot] if not o.spots.is_empty() else o.pos
	var posture := &"advancing"
	if o.state == CombineOpfor.State.HIDE:
		posture = &"ducked"
	elif o.state == CombineOpfor.State.PEEK:
		posture = &"peeking"
	elif o.state == CombineOpfor.State.MOVE:
		posture = &"bounding"
	var snap := {"pos": o.pos, "prev_pos": _last if _last.x < INF else o.pos, "alive": o.alive, "hp": o.hp,
		"posture": posture, "firing": _fired_t > 0.0, "threat_pos": p2, "hit_recently": _hit_t > 0.0,
		"aim_pos": p2 if o.state == CombineOpfor.State.PEEK else Vector2.INF,
		"target_pos": p2 if _fired_t > 0.0 else Vector2.INF}
	if o.state != CombineOpfor.State.MOVE and o.pos.distance_to(cover) < 2.0:
		snap["cover_rect"] = Rect2(cover - Vector2(0.8, 0.8), Vector2(1.6, 1.6))
		snap["cover_h"] = 1.0
	actor.push_snapshot(snap)
	_last = o.pos
	_set_ground(o.pos)


## His drawn rifle's muzzle (world; INF before he is in the tree): where his rounds leave (CombineOpfor.shot_from).
func muzzle_at() -> Vector3:
	var m: Node3D = actor.model.get_muzzle() if actor.model != null and actor.model.has_method(&"get_muzzle") else null
	return m.global_position if m != null and m.is_inside_tree() else Vector3.INF


## Up and in the fight as last shown (dead figures lie where they fell).
func alive_shown() -> bool:
	return _was_alive


## He fired a round this step (the muzzle flash and the aim clip).
func fired() -> void:
	_fired_t = 0.25


## He took a round that didn't put him down: the franchise soldiers' reaction to where it hit (CombatReactions: the
## hit clip and the bone flinch, or the head snap), standing or crouched.
func flinch() -> void:
	_hit_t = 0.3
	if _hit_region != &"":
		CombatReactions.react(actor, _hit_region, _hit_info, _hit_dmg, false)


func _set_ground(p: Vector2) -> void:
	position.y = CombineStations.ground_height(p.x, p.y)


## Down once his bot is dead (the rifle reads this, through his boxes, for the red kill marker).
func is_down() -> bool:
	return bot != null and not bot.alive


## A round on his `region` box (HitboxRig.Box, already scaled by the region): the hit goes to the rep.
func take_region_damage(amount: float, region: StringName, info := {}) -> float:
	_hit_region = region
	_hit_info = info
	_hit_dmg = amount
	hit.emit(id, amount, region == HitRegions.HEAD)
	return amount


## One of his rig boxes.
func owns(collider: Object) -> bool:
	return rig != null and rig.owns(collider)


## His `region` box (the first box when there is no such region).
func _box(region: StringName) -> CombatHitbox:
	for b in rig.boxes:
		if (b as CombatHitbox).region == region:
			return b
	return rig.boxes[0] if not rig.boxes.is_empty() else null


## The red helmet cover and the red armbands.
func _red_kit(g: GltfSoldierModel) -> void:
	var red := StandardMaterial3D.new()
	red.albedo_color = RED
	red.roughness = 0.85
	for mi in g.worn_instances():
		if String(mi.name).begins_with("helmet"):
			mi.material_override = red
	var skel := g.skeleton()
	if skel == null:
		return
	for side in ["Left", "Right"]:
		var bone := skel.find_bone("mixamorig_%sArm" % side)
		if bone < 0:
			continue
		var att := BoneAttachment3D.new()
		att.name = side + "Armband"
		att.bone_idx = bone
		skel.add_child(att)
		var band := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = BAND_R
		cm.bottom_radius = BAND_R
		cm.height = BAND_H
		cm.radial_segments = 12
		band.mesh = cm
		band.material_override = red
		# Bone-space metres: undo the rig's own scale (Mixamo rigs import at 0.01) so the band is BAND_R round.
		var s := 1.0
		var n: Node = skel
		while n != null and n != g:
			if n is Node3D:
				s *= (n as Node3D).scale.x
			n = n.get_parent()
		band.scale = Vector3.ONE / maxf(s, 0.0001)
		band.position = Vector3(0, BAND_AT, 0) * band.scale.y
		att.add_child(band)

