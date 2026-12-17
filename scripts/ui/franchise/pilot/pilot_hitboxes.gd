class_name PilotHitboxes
extends RefCounted
## PLAY's hitboxes: a CombatHitbox on every bone segment of every soldier's animated Mixamo skeleton (HitRegions.SEGS:
## head, neck, chest, belly, upper and lower arms and legs), moved onto the bones each frame, so a round hits what the
## person sees: the arm over the crate, the head popping up to peek, the legs mid-stride. Both ways: his rifle hits the
## others' boxes (layer LAYER_SOLDIERS), the AI's rounds (PilotFire) hit everyone's, his own included (LAYER_SELF, which his
## rifle never sees). Each box knows its soldier's team, so a round stops on a teammate without hurting him.
## A soldier off the floor or dead has no boxes. A model without a skeleton gets a body capsule and a head sphere.
##
## Damage by region: HitRegions.MULT.

const LAYER_SELF := CombatLayers.SELF
const HEAD := HitRegions.HEAD
const SEGS := HitRegions.SEGS
const MULT := HitRegions.MULT
## The order an AI rifle tries the regions in (points()).
const POINT_RANK := {HitRegions.CHEST: 0, HitRegions.HEAD: 1, HitRegions.BELLY: 2, HitRegions.NECK: 3,
	HitRegions.ARM: 4, HitRegions.LEG: 5}

var mode   # PilotMode or WatchLive (see PilotFire.mode)
var root: Node3D
var _sets := {}   # soldier id -> Array[Hitbox]


func _init(p_mode: Node, p_root: Node3D) -> void:
	mode = p_mode
	root = p_root


## Every frame, after the actors have posed: boxes onto the bones, on for the living on the floor.
func sync() -> void:
	var v: MatchViewer3D = mode.viewer
	for id: int in _sets.keys():
		if not v.actors.has(id):
			for h: Hitbox in _sets[id]:
				h.queue_free()
			_sets.erase(id)
	for id: int in v.actors:
		var a: SoldierActor = v.actors[id]
		if not _sets.has(id):
			_sets[id] = _build(id, a)
		var c: MatchEngine.Combatant = v._by_id.get(id)
		var on: bool = c != null and c.alive and v.engine.squads[c.team].has(c)
		var layer := 0
		if on:
			layer = LAYER_SELF if id == mode.pilot.soldier_id else PilotMode.LAYER_SOLDIERS
		for h: Hitbox in _sets[id]:
			h.collision_layer = layer
			if c != null:
				h.team = c.team
			if on and not h.follow():
				var up := PilotMode.HEAD_Y + h.radius if h.is_head() else PilotMode.HEAD_Y * 0.5
				h.place(a.position + Vector3(0.0, up, 0.0), PilotMode.RADIUS, PilotMode.HEAD_Y)


func ids() -> Array:
	return _sets.keys()


## Where to aim at soldier `id`: the middle of his chest as drawn (or of `region`, e.g. his head).
func aim_point(id: int, region := HitRegions.CHEST) -> Vector3:
	for h: Hitbox in _sets.get(id, []):
		if h.region == region:
			return h.global_position
	var a: SoldierActor = mode.viewer.actors.get(id)
	var up := PilotMode.HEAD_Y if region == HEAD else SoldierActor.CHEST
	return a.position + Vector3(0.0, up, 0.0) if a != null else Vector3.ZERO


## His own boxes (a shooter's rounds skip them).
func rids(id: int) -> Array[RID]:
	var out: Array[RID] = []
	for h: Hitbox in _sets.get(id, []):
		out.append(h.get_rid())
	return out


## Where an AI rifle may aim at soldier `id`, most wanted first: the chest, the head, the belly, the neck, then the arms
## and the legs (what pokes out past cover). Shooter.pick_point takes the first it can see.
func points(id: int) -> Array:
	var ranked: Array = []
	for h: Hitbox in _sets.get(id, []):
		if h.collision_layer == 0:
			continue
		var rank: int = POINT_RANK.get(h.region, 9)
		var seg: int = 0 if h.b0 < 0 else h.b0
		ranked.append([rank, seg, h.global_position])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array = []
	for r: Array in ranked:
		out.append(r[2])
	if out.is_empty():
		out.append(aim_point(id))
	return out


func _build(id: int, a: SoldierActor) -> Array:
	var out: Array = []
	var g := a.model as GltfSoldierModel
	var sk := g.skeleton() if g != null else null
	if sk != null and sk.find_bone("mixamorig_Hips") >= 0:
		for s: Array in SEGS:
			var b0 := sk.find_bone("mixamorig_" + String(s[1]))
			var b1 := sk.find_bone("mixamorig_" + String(s[2]))
			if b0 < 0:
				continue
			out.append(_add(id, s[0], float(s[3]) * SoldierActor.BODY_SCALE, sk, b0, b1))
	if out.is_empty():   # no skeleton: a body and a head
		out.append(_add(id, HitRegions.CHEST, PilotMode.RADIUS, null, -1, -1))
		out.append(_add(id, HEAD, 0.14 * SoldierActor.BODY_SCALE, null, -2, -1))
	return out


func _add(id: int, region: StringName, r: float, sk: Skeleton3D, b0: int, b1: int) -> Hitbox:
	var h := Hitbox.new()
	h.mode = mode
	h.soldier_id = id
	h.region = region
	h.radius = r
	h.skel = sk
	h.b0 = b0
	h.b1 = b1
	h.name = "Hit_%d_%s" % [id, region]
	root.add_child(h)
	return h


## One box: a CombatHitbox whose damage goes to PLAY (his rifle's rounds into PilotMode._hit).
class Hitbox extends CombatHitbox:
	var mode
	var soldier_id := -1:
		set(v):
			soldier_id = v
			owner_id = v

	## His rifle's round (FpsWeapon already doubled a headshot): the region's share of it, and the bone it hit kicks
	## away from the rifle (`info.source`).
	func take_damage(amount: float, info: Dictionary = {}) -> float:
		var head := is_head() or bool(info.get("headshot", false))
		var src: Variant = info.get("source")
		var from: Vector3 = (src as Node3D).global_position if src is Node3D and is_instance_valid(src) else Vector3.INF
		mode._hit(soldier_id, amount * (1.0 if head else mult()), head, region, from, bone())
		return amount

	## The Mixamo bone the box hangs from ("" without a skeleton).
	func bone() -> String:
		return skel.get_bone_name(b0) if skel != null and is_instance_valid(skel) and b0 >= 0 else ""

	## His ratings and how fast he moves, for FpsWeapon's graze (a fast mover at a run takes a little less).
	func rating_stats() -> Dictionary:
		var c: MatchEngine.Combatant = mode.viewer._by_id.get(soldier_id)
		return c.soldier.effective_stats() if c != null else {}

	func move_fraction_now() -> float:
		var c: MatchEngine.Combatant = mode.viewer._by_id.get(soldier_id)
		if c == null:
			return 0.0
		var top: float = mode.viewer.engine._step_rate(c) * mode.viewer.engine._sprint_mult(c)
		return clampf(c.pos.distance_to(c.prev_pos) / maxf(top, 0.01), 0.0, 1.0)