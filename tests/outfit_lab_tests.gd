extends SceneTree
## Outfit Lab (tools/outfit_lab.tscn): it opens on the base body, dresses and undresses slots, marks parts that aren't
## drawn, plays clips and the rest pose, frames every camera view on its bone, switches the debug views and reloads parts
## from disk without losing the loadout.
## Run: godot --headless --path . --script res://tests/outfit_lab_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Whether `a` is `b` or a reshaped copy of it (same vertices and triangles, e.g. tucked under a helmet).
func _same_layout(a: Mesh, b: Mesh) -> bool:
	return a == b or (a.surface_get_array_len(0) == b.surface_get_array_len(0)
			and a.surface_get_array_index_len(0) == b.surface_get_array_index_len(0))


func _run() -> void:
	var lab = load("res://tools/outfit_lab.tscn").instantiate()
	lab.persist = false
	root.add_child(lab)
	await _frames(3)
	var m: GltfSoldierModel = lab.model
	_check(m != null and GltfSoldierModel.base_body, "opens on the base body")
	var bare := m.bare_body_mesh().surface_get_array_index_len(0) / 3

	lab.clear_outfit()
	_check(m.worn_instances().is_empty() and m.body_instance().mesh == m.bare_body_mesh(), "Clear undresses him")
	lab.equip("helmet_mich")
	lab.equip("glove_tactical_R")
	_check(m.skeleton().get_node_or_null("helmet_mich") != null and m.skeleton().get_node_or_null("glove_tactical_R") != null,
			"equipping adds the parts")
	_check(m.body_instance().mesh.surface_get_array_index_len(0) / 3 < bare, "the covered skin is removed")
	lab.equip("none", "headgear")
	_check(m.skeleton().get_node_or_null("helmet_mich") == null and lab.loadout.part_in(&"headgear") == &"",
			"(none) empties the slot")

	# the headset cups need a helmet that isn't a mount; whichever one is undrawn is marked in its slot
	lab.clear_outfit()
	var cups := PartCatalog.get_part(&"headset_comtac_cups")
	if cups != null:
		lab.equip("headset_comtac_cups")
		var drawn: bool = lab.drawn_parts().any(func(p): return p.id == &"headset_comtac_cups")
		var opt: OptionButton = lab._slot_opts[&"ears"]
		var marked: bool = opt.get_item_text(opt.selected).begins_with("! ")
		_check(marked == not drawn, "an undrawn part is marked in its slot (drawn %s)" % drawn)

	# covered-skin overlay, bare body, x-ray, bones
	lab.clear_outfit()
	lab.equip("glove_tactical_L")
	lab.set_debug("covered", true)
	var cov: MeshInstance3D = lab._covered
	_check(cov.mesh != null and cov.mesh.surface_get_array_index_len(0) / 3
			== bare - m.body_instance().mesh.surface_get_array_index_len(0) / 3, "the covered-skin overlay is the hidden skin")
	lab.set_debug("bare", true)
	_check(m.body_instance().mesh == m.bare_body_mesh(), "bare body shows all the skin")
	lab.set_debug("bare", false)
	_check(m.body_instance().mesh != m.bare_body_mesh(), "and puts the covered body back")
	lab.set_debug("xray", true)
	var glove: MeshInstance3D = m.skeleton().get_node("glove_tactical_L")
	_check((glove.material_override as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "x-ray parts")
	lab.set_debug("xray", false)
	_check((glove.material_override as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "x-ray off")
	lab.set_debug("covered", false)
	lab.set_debug("bones", true)
	await _frames(2)
	_check(lab._bone_mesh.get_surface_count() == 1, "bone lines drawn")
	lab.set_debug("bones", false)

	# poses
	_check(m.current_clip() == &"breathing_idle" and not m.rifle_node().visible and not m.rifle_rig().active,
			"opens on the breathing idle, empty-handed")
	lab.play("rest")
	await _frames(2)
	_check(not m.rifle_node().visible and not m.animation_player().is_playing(), "rest pose: no clip, no rifle")
	lab.play("idle_aiming")
	await _frames(2)
	_check(m.current_clip() == &"idle_aiming" and m.rifle_node().visible, "plays a clip with the rifle")
	lab.seek(0.4)
	await _frames(2)
	_check(not lab.playing and is_equal_approx(m.animation_player().current_animation_position, 0.4), "scrubbing pauses at the time")
	lab.set_playing(true)

	# every view looks at its bone
	for v in lab.VIEWS:
		lab.set_view(v)
		await _frames(1)
		var to: Vector3 = lab._follow_point() - lab.cam.global_position
		var fwd: Vector3 = -lab.cam.global_transform.basis.z
		_check(fwd.dot(to.normalized()) > 0.99, "view %s frames its target" % v)

	# reload keeps the loadout
	var before: Array = lab.loadout.part_ids()
	lab.reload_parts()
	await _frames(1)
	_check(lab.loadout.part_ids() == before and m.skeleton().get_node_or_null("glove_tactical_L") != null,
			"reload parts keeps the loadout")

	# a head part: the body's skin follows its tone, and under a helmet its skull is tucked inside
	lab.clear_outfit()
	var head := PartCatalog.get_part(&"head_h1")
	if head != null:
		lab.equip("head_h1")
		_check(m.body_instance().mesh.surface_get_array_index_len(0) / 3 < bare and m._kit.get_shader_parameter("skin_ratio")
				== head.mesh.get_meta("skin_ratio"), "a head part replaces the head and sets the body's skin to its tone")
		var free_skull: Mesh = (m.skeleton().get_node("head_h1") as MeshInstance3D).mesh
		lab.equip("helmet_mich")
		_check((m.skeleton().get_node("head_h1") as MeshInstance3D).mesh != free_skull, "a helmet tucks the head under it")
		lab.equip("none", "face")
		_check(m._head_ratio == Vector3.ZERO, "taking it off gives the skin back to the Look")

	# facial hair: one fitted variant per head (its own mask), only over a head, in the hair colour
	var beard := PartCatalog.get_part(&"beard_boxed")
	if beard != null and head != null:
		lab.equip("beard_boxed")
		_check(m.skeleton().get_node_or_null("beard_boxed") == null, "a beard needs a head to sit on")
		lab.equip("head_h1")
		lab.equip("beard_boxed")
		var b1: MeshInstance3D = m.skeleton().get_node_or_null("beard_boxed")
		var per: Dictionary = beard.mesh.get_meta("per_face")
		_check(b1 != null and _same_layout(b1.mesh, per["head_h1"]) and b1.material_override is ShaderMaterial,
				"a beard draws its variant fitted to the worn head (tucked under the helmet)")
		m.set_hair(Look.HAIR[4])
		_check(b1 != null and (b1.get_instance_shader_parameter(&"hair_col") as Color).is_equal_approx(Look.HAIR[4]),
				"the beard takes the hair colour")
		var mat1: Material = b1.material_override if b1 != null else null
		lab.equip("head_h5")
		var b5: MeshInstance3D = m.skeleton().get_node_or_null("beard_boxed")
		_check(b5 != null and _same_layout(b5.mesh, per["head_h5"]) and b5.material_override != mat1
				and (b5.get_instance_shader_parameter(&"hair_col") as Color).is_equal_approx(Look.HAIR[4]),
				"changing head swaps the beard's variant and mask, keeping the colour")
		lab.equip("none", "lower_face")
		lab.equip("none", "face")

	# team kit: a team's home / away colours on the shirt, kept through a redress; "" goes back to the bake
	lab.equip("shirt_combat")
	lab.set_team("BKN")
	var shirt: MeshInstance3D = m.skeleton().get_node("shirt_combat")
	var bkn := lab.team_by_abbrev("BKN") as Team
	var home_col: Color = shirt.get_instance_shader_parameter(&"tint_col")
	_check(lab.teams.size() == LeagueData.TEAMS.size() and lab._team_opt.item_count == lab.teams.size() + 1
			and shirt.get_instance_shader_parameter(&"tint_on") == 1.0
			and is_equal_approx(home_col.h, GltfSoldierModel.mute(TeamKit.kit(bkn.color), GltfSoldierModel.MUTE_MAIN).h),
			"picking a team puts its home kit on the shirt")
	lab.set_team("BKN", true)
	var away_col: Color = m.skeleton().get_node("shirt_combat").get_instance_shader_parameter(&"tint_col")
	_check(not away_col.is_equal_approx(home_col) and lab._away_chk.button_pressed, "the away kit wears the secondary")
	lab.equip("boots_coyote")
	_check((m.skeleton().get_node("shirt_combat").get_instance_shader_parameter(&"tint_col") as Color).is_equal_approx(away_col),
			"redressing keeps the team kit")
	lab.step_team(1)
	_check(lab.team != "BKN" and lab.away, "next team keeps the away choice")
	lab.set_team("")
	_check(m.skeleton().get_node("shirt_combat").get_instance_shader_parameter(&"tint_on") == 0.0
			and lab._team_opt.selected == 0, "(baked colours) takes the kit off")

	lab.queue_free()
	GltfSoldierModel.base_body = false
	await _frames(2)
	print("outfit lab: %s" % ("PASS" if _fail == 0 else "FAIL (%d)" % _fail))
	quit(1 if _fail > 0 else 0)
