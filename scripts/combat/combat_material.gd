class_name CombatMaterial
extends RefCounted
## What a collider is made of, for rounds: solid stops them; soft (foliage, chain-link, cloth, a hay bale) lets them
## through at a share of their damage. Set on a collider with `CombatMaterial.tag(body, kind)`; untagged is solid.

const SOLID := &"solid"
const FOLIAGE := &"foliage"
const MESH := &"mesh"   # chain-link, netting
const CLOTH := &"cloth"
const HAY := &"hay"
## Prop materials (the Meshy pack's `material`): wood lets a round through at half its punch; concrete, steel and sandbag
## stop it.
const WOOD := &"wood"
const CONCRETE := &"concrete"
const STEEL := &"steel"
const SANDBAG := &"sandbag"
## Vehicle windows: a round goes through and keeps most of its punch.
const GLASS := &"glass"

## Share of a round's damage that comes out the other side (0 = it stops).
const PASS := {SOLID: 0.0, FOLIAGE: 0.75, MESH: 0.85, CLOTH: 0.9, HAY: 0.4, WOOD: 0.5, CONCRETE: 0.0, STEEL: 0.0,
	SANDBAG: 0.0, GLASS: 0.8}


## Tags `body` as `kind`. Only rounds read it: the body stays on its layer, so a hedge still blocks movement and sight.
static func tag(body: Object, kind: StringName) -> void:
	body.set_meta(&"combat_material", kind)


## The kind called `name` (a prop pack's `material` string); unknown names are solid.
static func named(name: String) -> StringName:
	var k := StringName(name)
	return k if PASS.has(k) else SOLID


static func kind_of(collider: Object) -> StringName:
	if collider != null and is_instance_valid(collider) and collider.has_meta(&"combat_material"):
		return collider.get_meta(&"combat_material")
	return SOLID


## Share of the damage a round keeps going through `collider` (0: it stops there).
static func pass_share(collider: Object) -> float:
	return float(PASS.get(kind_of(collider), 0.0))


## True when something that stops a round (pass_share 0) sits between `from` and `at` (on `mask`, skipping `skip`), closer
## than `slack` m short of `at` (cover right at the aim point is what he is aiming at): a blocked barrel. Soft cover
## lets rounds through, so it does not count. Up to four rays.
static func hard_between(space: PhysicsDirectSpaceState3D, from: Vector3, at: Vector3, mask: int, skip: Array[RID],
		slack := 0.3) -> bool:
	if space == null:
		return false
	var reach := from.distance_to(at) - slack
	var ex := skip.duplicate()
	for _i in 4:
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, mask, ex))
		if h.is_empty() or from.distance_to(h["position"]) >= reach:
			return false
		if pass_share(h["collider"]) <= 0.0:
			return true
		ex.append(h["rid"])
	return false
