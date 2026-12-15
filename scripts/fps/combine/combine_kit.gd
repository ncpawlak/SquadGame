class_name CombineKit
extends RefCounted
## The player's Combine kit (combine plan, "Combine kit"): the base body's own tank top (GltfSoldierModel.base_body) with
## pants, coyote boots, the fitted helmet and headset; no vest, gloves or sleeves. His face stays his own: the head and
## facial hair SoldierLook3D gives him (FaceMatch plus his Data Edit changes) and his hair colour.

const PARTS := ["boots_coyote", "helmet_shell", "headset_shell"]
const SLOT_HEAD := &"face"
const SLOT_BEARD := &"lower_face"
const SLOT_PANTS := &"legs"
const DEFAULT_PANTS := "pants_multicam_straight"


## What `s` wears at the Combine: the kit plus his own head, facial hair and pants pick.
static func player_loadout(s: Soldier) -> SoldierLoadout:
	var own := SoldierLook3D.loadout_for(s) if s != null else SoldierLoadout.new()
	var l := SoldierLoadout.new()
	var pants := String(own.part_in(SLOT_PANTS))
	for id in PARTS + [pants if pants != "" else DEFAULT_PANTS]:
		if PartCatalog.get_part(StringName(id)) != null:
			l.equip(id)
	for slot in [SLOT_HEAD, SLOT_BEARD]:
		var id := own.part_in(slot)
		if id != &"":
			l.equip(id)
	return l


## Dresses `body` as `s` in the Combine kit (main / trim colour the kit's trim): the base body under it, his hair colour.
static func dress(body: PilotBody, s: Soldier, main := Color(0.25, 0.3, 0.22), trim := Color(0.12, 0.14, 0.1)) -> void:
	var was_base := GltfSoldierModel.base_body
	var was_loadout := GltfSoldierModel.default_loadout
	GltfSoldierModel.base_body = true
	GltfSoldierModel.default_loadout = null
	body.dress(player_loadout(s), main, trim)
	GltfSoldierModel.base_body = was_base
	GltfSoldierModel.default_loadout = was_loadout
	var g := body.actor.model as GltfSoldierModel if body.actor != null else null
	if g != null and s != null:
		g.set_hair(SoldierLook3D.hair_for(s))
