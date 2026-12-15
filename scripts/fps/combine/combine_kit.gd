class_name CombineKit
extends RefCounted
## The player's Combine kit (combine plan, "Combine kit"), the recruits' kit on the base body (GltfSoldierModel.base_body):
## the fitted long sleeve and gloves, coyote boots, the fitted helmet and headset (CombineRecruitLook.GEAR), with his own
## pants pick; no vest. His face stays his own: the head and facial hair SoldierLook3D gives him (FaceMatch plus his Data
## Edit changes), his hair colour, and the body's bare skin matched to that face.

const PARTS := ["longsleeve_shell", "glove_shell_L", "glove_shell_R", "boots_coyote", "helmet_shell", "headset_shell"]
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
	body.dress(player_loadout(s), main, trim, Color(0, 0, 0, 0), s)   # s: his skin and hair
	GltfSoldierModel.base_body = was_base
	GltfSoldierModel.default_loadout = was_loadout
	var g := body.actor.model as GltfSoldierModel if body.actor != null else null
	if g == null or s == null:
		return
	var head := String(player_loadout(s).part_in(SLOT_HEAD))
	var body_mat := g.body_instance().material_override as ShaderMaterial if g.body_instance() != null else null
	if head != "" and body_mat != null:
		body_mat.set_shader_parameter("skin_ratio", CombineRecruitLook.skin_ratio_for(head))

## The Combine rifle every station hands out: full-auto (hold the trigger) is the standard. A finite 30-round mag he
## reloads himself with R (no auto-reload; spare mags never run out), unless `infinite_mag` (a drill that scores
## only the shooting) keeps the mag topped up and reloads off.
static func arm(body: PilotBody, infinite_mag := false) -> void:
	body.weapon.equip(&"rifle")
	body.weapon.fire_mode = &"auto"
	body.weapon.infinite_reserve = true
	body.weapon.auto_reload = false
	body.weapon.mag_limit = -1
	body.reload_enabled = true
	if infinite_mag:
		body.set_weapon_overrides({"infinite_mag": true})
