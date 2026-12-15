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
## The seated_prospect anchors sharing a "table" meta trade the laugh: every TABLE_GAP seconds one member gets
## table_laugh (sit_laugh), never while another at his table still laughs.

const NEAR_M := 30.0
const FREEZE_M := 90.0
const MID_HZ := 5.0
## Every NPC is on the base body (GltfSoldierModel.base_body). Recruits (the prospect roles, booth shooters included) wear the fitted long sleeve
## with a random head, facial hair and hair (CombineRecruitLook), rolled from the anchor's name so a facility always
## looks the same; everyone else (scouts, range officers, OPFOR) wears STAFF_GEAR.
const RECRUIT_ROLES := [&"warmup_prospect", &"waiting_prospect", &"booth_shooter", &"mingling_prospect",
		&"seated_prospect", &"lab_prospect"]
const TABLE_GAP := Vector2(6.0, 16.0)
const LAUGH := &"sit_laugh"
## The camo-sleeved long-sleeve combat shirt, pants and boots.
const STAFF_GEAR := ["shirt_combat_torso", "shirt_combat_sleeve_long_L", "shirt_combat_sleeve_long_R",
		"pants_multicam", "boots_coyote"]
## Staff on an anchor with the "vest" meta (the Weapons Lab scouts) add the plate carrier.
const VEST := "vest_plate_carrier_split"
## Lab prospects' walking pace between their drill and watch spots (m/s).
const LAB_WALK := 1.4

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
## The seated recruits by table: id -> {members: Array of CombineNpcDirector, wait: s until the next laugh}.
var tables := {}
var _table_rng := RandomNumberGenerator.new()
## Lab prospects walking between their drill and watch spots: [{n, to, yaw, drilling}].
var _lab_walks: Array[Dictionary] = []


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
			if a.get_meta(&"vest", false):
				l.equip(VEST)
			m.set_loadout(l)
		m.set_driven(true)
		# Stagger the mid-tier updates so they don't all land on the same frame.
		var pending := fposmod(float(String(a.name).hash() % 1000) / 1000.0, 1.0) / MID_HZ
		_npcs.append({"model": m, "director": d, "anchor": a, "pending": -pending, "tier": Tier.NEAR})
		d.step(0.0)
		m.advance(0.0)
		if d.role == CombineStations.ROLE_MINGLING:
			_minglers.append(_npcs[-1])
		if d.role == CombineStations.ROLE_SEATED_RECRUIT:
			var id := String(a.get_meta("table", a.name))
			if not tables.has(id):
				tables[id] = {"members": [], "wait": 0.0}
			tables[id]["members"].append(d)
	if not _minglers.is_empty():
		mingle = CombineMingle.new(mingle_seed, _minglers.size())
		_place_minglers()
	_table_rng.seed = mingle_seed + 1
	for id in tables:
		tables[id]["wait"] = _table_rng.randf_range(1.0, TABLE_GAP.y)    # desynced across tables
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


## The Weapons Lab prospects (anchors with "drill" and "watch" metas): `drilling` sends each to his task spot to loop
## the drill (the one with the "kneel" meta kneels behind the barricade); off, they clear to their watch spots and stand
## with the rifle lowered, facing the spot they left, through the player's rep. They walk there (LAB_WALK m/s).
## Returns how many set off.
func set_lab_drill(drilling: bool) -> int:
	var moved := 0
	for n in _npcs:
		var a: Node3D = n["anchor"]
		if not (a.has_meta(&"drill") and a.has_meta(&"watch")):
			continue
		var d: CombineNpcDirector = n["director"]
		var drill: Vector2 = a.get_meta(&"drill")
		var to: Vector2 = drill if drilling else a.get_meta(&"watch")
		var yaw: float = a.get_meta(&"yaw") if drilling else _yaw_to(to, drill)
		for i in range(_lab_walks.size() - 1, -1, -1):
			if is_same(_lab_walks[i]["n"], n):
				_lab_walks.remove_at(i)
		d.notify(&"lab_kneel", false)
		d.notify(&"player_in_lab", false)
		var from := Vector2(a.position.x, a.position.z)
		if from.distance_to(to) < 0.05:
			_lab_arrive(n, drilling, yaw)
			continue
		a.rotation.y = _yaw_to(from, to)
		d.set_walking(true)
		_lab_walks.append({"n": n, "to": to, "yaw": yaw, "drilling": drilling})
		moved += 1
	return moved


## The lab prospects still walking to their spots.
func lab_walking() -> int:
	return _lab_walks.size()


static func _yaw_to(from: Vector2, to: Vector2) -> float:
	var d := to - from
	return atan2(-d.x, -d.y) if d.length() > 0.01 else 0.0


func _step_lab_walks(dt: float) -> void:
	for w in _lab_walks.duplicate():
		var a: Node3D = w["n"]["anchor"]
		var at := Vector2(a.position.x, a.position.z).move_toward(w["to"], LAB_WALK * dt)
		a.position = Vector3(at.x, CombineStations.ground_height(at.x, at.y), at.y)
		if at.distance_to(w["to"]) < 0.01:
			_lab_walks.erase(w)
			_lab_arrive(w["n"], w["drilling"], w["yaw"])


func _lab_arrive(n: Dictionary, drilling: bool, yaw: float) -> void:
	var a: Node3D = n["anchor"]
	var d: CombineNpcDirector = n["director"]
	a.rotation.y = yaw
	d.set_walking(false)
	if drilling:
		if a.get_meta(&"kneel", false):
			d.notify(&"lab_kneel", true)
	else:
		d.notify(&"player_in_lab", true)
	(n["model"] as GltfSoldierModel).advance(0.0)


func _process(delta: float) -> void:
	step(delta)


## Advances every NPC by `dt` according to its tier from the camera (all near when there is no camera).
func step(dt: float) -> void:
	if mingle != null:
		if is_instance_valid(player):
			mingle.player_pos = Vector2(player.global_position.x, player.global_position.z)
		mingle.step(dt)
		_place_minglers()
	_step_tables(dt)
	_step_lab_walks(dt)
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


## Hands the laugh around each table: to one member at a time, a random one, never while another still laughs.
func _step_tables(dt: float) -> void:
	for id in tables:
		var t: Dictionary = tables[id]
		t["wait"] -= dt
		if t["wait"] > 0.0:
			continue
		t["wait"] = _table_rng.randf_range(TABLE_GAP.x, TABLE_GAP.y)
		var members: Array = t["members"]
		if members.any(func(d: CombineNpcDirector) -> bool: return d.current_clip() == LAUGH):
			continue
		var start := _table_rng.randi_range(0, members.size() - 1)
		for k in members.size():
			var d: CombineNpcDirector = members[(start + k) % members.size()]
			if d.notify(&"table_laugh"):
				d.model.advance(0.0)
				break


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
