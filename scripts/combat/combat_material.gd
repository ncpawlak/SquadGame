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

## Share of a round's damage that comes out the other side (0 = it stops).
const PASS := {SOLID: 0.0, FOLIAGE: 0.75, MESH: 0.85, CLOTH: 0.9, HAY: 0.4, WOOD: 0.5, CONCRETE: 0.0, STEEL: 0.0,
	SANDBAG: 0.0}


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
