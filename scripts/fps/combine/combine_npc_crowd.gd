class_name CombineNpcCrowd
extends Node
## The Combine Center's NPCs: one GltfSoldierModel per facility NPC anchor, built by CombineNpcDirector.for_anchor and
## directed by its "role" meta. Every model is driven (its clips advance only when this node steps it), so the cost
## follows the camera (GL Compatibility):
##   near  (<= NEAR_M)  stepped every frame
##   mid   (<= FREEZE_M) stepped at MID_HZ with the time it skipped, so its schedule keeps pace
##   far   (beyond)     frozen on its last pose; picks up again when the camera comes back
## notify(event, active) passes a player event (player_good_rep, player_bad_rep, player_at_table) to every director.
## The mingling_prospect anchors are moved by a CombineMingle (seeded by mingle_seed): they wander the concourse and
## stand in loose groups; the director walks them (walk_unarmed) while they move and idles/chats them otherwise.

const NEAR_M := 30.0
const FREEZE_M := 90.0
const MID_HZ := 5.0
## Every NPC is on the base body (GltfSoldierModel.base_body). Recruits (the prospect roles, booth shooters included) wear the fitted long sleeve
## with a random head, facial hair and hair (CombineRecruitLook), rolled from the anchor's name so a facility always
## looks the same; everyone else (scouts, range officers, OPFOR) wears STAFF_GEAR.
const RECRUIT_ROLES := [&"warmup_prospect", &"waiting_prospect", &"booth_shooter", &"mingling_prospect"]
## The camo-sleeved long-sleeve combat shirt, pants and boots.
const STAFF_GEAR := ["shirt_combat_torso", "shirt_combat_sleeve_long_L", "shirt_combat_sleeve_long_R",
		"pants_multicam", "boots_coyote"]

enum Tier { NEAR, MID, FAR }

## The camera the tiers measure from; null = the viewport's current camera.
var camera: Camera3D
## Off: every NPC steps every frame whatever the distance (screenshot tools).
var lod := true
var _npcs: Array[Dictionary] = []   # {model, director, anchor, pending, tier}
## The minglers' walks and groups (null when there are no mingling_prospect anchors).
var mingle: CombineMingle
var mingle_seed := 7
## Minglers keep clear of him (null: no one).
var player: Node3D
var _minglers: Array[Dictionary] = []


## Spawns a directed NPC on every anchor in `anchors`. Returns how many were made.
func populate(anchors: Array[Marker3D]) -> int:
	for a in anchors:
		var recruit: bool = StringName(a.get_meta("role", "")) in RECRUIT_ROLES
		var was_base := GltfSoldierModel.base_body
		var was_loadout := GltfSoldierModel.default_loadout
		GltfSoldierModel.base_body = true
		GltfSoldierModel.default_loadout = null
		var m := CombineNpcDirector.for_anchor(a)
		GltfSoldierModel.base_body = was_base
		GltfSoldierModel.default_loadout = was_loadout
		var d := m.get_node_or_null("NpcDirector") as CombineNpcDirector
		if d == null:
			m.queue_free()
			continue
		d.manual = true
		m.name = "Npc"
		m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
		if recruit:
			CombineRecruitLook.dress(m, String(a.name).hash())
		else:
			var l := SoldierLoadout.new()
			for p in STAFF_GEAR:
				l.equip(p)
			m.set_loadout(l)
		m.set_driven(true)
		# Stagger the mid-tier updates so they don't all land on the same frame.
		var pending := fposmod(float(String(a.name).hash() % 1000) / 1000.0, 1.0) / MID_HZ
		_npcs.append({"model": m, "director": d, "anchor": a, "pending": -pending, "tier": Tier.NEAR})
		d.step(0.0)
		m.advance(0.0)
		if d.role == CombineStations.ROLE_MINGLING:
			_minglers.append(_npcs[-1])
	if not _minglers.is_empty():
		mingle = CombineMingle.new(mingle_seed, _minglers.size())
		_place_minglers()
	return _npcs.size()


func count() -> int:
	return _npcs.size()


func models() -> Array[GltfSoldierModel]:
	var out: Array[GltfSoldierModel] = []
	for n in _npcs:
		out.append(n["model"])
	return out


func directors() -> Array[CombineNpcDirector]:
	var out: Array[CombineNpcDirector] = []
	for n in _npcs:
		out.append(n["director"])
	return out


## How many NPCs sit in each tier now: [near, mid, far].
func tier_counts() -> Array[int]:
	var out: Array[int] = [0, 0, 0]
	for n in _npcs:
		out[n["tier"]] += 1
	return out


## Sends a player event to every director; returns how many reacted.
func notify(event: StringName, active := true) -> int:
	var changed := 0
	for n in _npcs:
		if (n["director"] as CombineNpcDirector).notify(event, active):
			changed += 1
			(n["model"] as GltfSoldierModel).advance(0.0)
	return changed


static func tier_for(distance: float) -> Tier:
	if distance <= NEAR_M:
		return Tier.NEAR
	return Tier.MID if distance <= FREEZE_M else Tier.FAR


func _process(delta: float) -> void:
	step(delta)


## Advances every NPC by `dt` according to its tier from the camera (all near when there is no camera).
func step(dt: float) -> void:
	if mingle != null:
		if is_instance_valid(player):
			mingle.player_pos = Vector2(player.global_position.x, player.global_position.z)
		mingle.step(dt)
		_place_minglers()
	var cam := camera if camera != null else get_viewport().get_camera_3d() if is_inside_tree() else null
	for n in _npcs:
		var m: GltfSoldierModel = n["model"]
		var tier := Tier.NEAR if cam == null or not lod else tier_for(cam.global_position.distance_to(m.global_position))
		n["tier"] = tier
		match tier:
			Tier.NEAR:
				_advance(n, dt + maxf(n["pending"], 0.0))
				n["pending"] = 0.0
			Tier.MID:
				n["pending"] += dt
				if n["pending"] >= 1.0 / MID_HZ:
					_advance(n, n["pending"])
					n["pending"] = 0.0
			Tier.FAR:
				pass


func _advance(n: Dictionary, dt: float) -> void:
	(n["director"] as CombineNpcDirector).step(dt)
	(n["model"] as GltfSoldierModel).advance(dt)


## Puts each mingler's anchor on his CombineMingle spot and heading, walking or not.
func _place_minglers() -> void:
	for i in _minglers.size():
		var a: Node3D = _minglers[i]["anchor"]
		var p := mingle.position(i)
		a.position = Vector3(p.x, CombineStations.ground_height(p.x, p.y), p.y)
		a.rotation.y = mingle.yaw(i)
		var d: CombineNpcDirector = _minglers[i]["director"]
		d.schedule.set_grouped(mingle.is_grouped(i))
		d.set_walking(mingle.is_walking(i))
