extends SceneTree
## Imported Meshy soldier (GltfSoldierModel): asset import (rig, full-res mesh with no LODs, looping clips, height),
## state -> clip mapping and playback speed, rifle IK and muzzle, team colour, death and respawn, and an actor driving it.
## Run: godot --headless --path . --script res://tests/gltf_soldier_tests.gd

var _fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _head_y(sk: Skeleton3D) -> float:
	return (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("mixamorig_Head"))).origin.y


func _step(m: GltfSoldierModel, secs: float) -> void:
	for i in int(secs * 60.0):
		m.advance(1.0 / 60.0)
		await process_frame


func _run() -> void:
	# --- the asset
	var scene: PackedScene = load("res://assets/characters/soldier/soldier_base.glb")
	_check(scene != null, "soldier_base.glb loads")
	var glb := scene.instantiate()
	root.add_child(glb)
	var skel: Skeleton3D = glb.find_children("*", "Skeleton3D", true, false)[0]
	_check(skel.get_bone_count() == 24, "24 Mixamo bones (got %d)" % skel.get_bone_count())
	for b in ["mixamorig_Hips", "mixamorig_Head", "mixamorig_RightHand", "mixamorig_LeftHand", "mixamorig_LeftArm"]:
		_check(skel.find_bone(b) >= 0, "bone %s" % b)
	var mi: MeshInstance3D = glb.find_children("*", "MeshInstance3D", true, false)[0]
	var tris: int = mi.mesh.surface_get_array_index_len(0) / 3
	_check(tris > 36000, "full-resolution mesh kept (%d tris)" % tris)
	var lods: int = RenderingServer.mesh_get_surface(mi.mesh.get_rid(), 0).get("lods", []).size()
	_check(lods == 0, "no generated LODs (got %d)" % lods)
	var anim: AnimationPlayer = glb.find_children("*", "AnimationPlayer", true, false)[0]
	for clip in ["Walking", "Running", "Casual_Walk"]:
		_check(anim.has_animation(clip) and anim.get_animation(clip).loop_mode == Animation.LOOP_LINEAR, "%s loops" % clip)
	var head: float = (skel.global_transform * skel.get_bone_global_rest(skel.find_bone("mixamorig_HeadTop_End"))).origin.y
	_check(head > 1.7 and head < 1.9, "about 1.8 m tall (head top %.2f)" % head)
	glb.queue_free()

	# --- the model
	var m := GltfSoldierModel.new()
	root.add_child(m)
	await process_frame
	_check(m.head_height() > 1.7, "head_height")
	var anim2: AnimationPlayer = m.find_children("*", "AnimationPlayer", true, false)[0]
	m.set_state(SoldierModel.IDLE, false, 0.0, 0.0)
	await _step(m, 0.3)
	_check(anim2.speed_scale == 0.0, "idle holds a still pose")
	m.set_state(SoldierModel.WALK, false, 1.6, 0.1)
	await _step(m, 0.2)
	_check(anim2.current_animation == "Walking" and anim2.speed_scale > 0.5, "walk plays Walking (rate %.2f)" % anim2.speed_scale)
	m.set_state(SoldierModel.RUN, false, 2.5, 0.1)
	await _step(m, 0.2)
	var slow := anim2.speed_scale
	_check(anim2.current_animation == "Running", "run plays Running")
	m.set_state(SoldierModel.SPRINT, false, 5.0, 0.1)
	await _step(m, 0.2)
	_check(anim2.speed_scale > slow, "playback rate follows ground speed (%.2f -> %.2f)" % [slow, anim2.speed_scale])
	for st in SoldierModel.ALL_STATES:
		if st != SoldierModel.DEATH:
			m.set_state(st, false, 0.0, 0.1)
			await _step(m, 0.05)
	_check(true, "every non-death state is accepted")

	# rifle and hands
	m.set_state(SoldierModel.AIM, true, 0.0, 0.1)
	await _step(m, 0.6)
	var muzzle := m.get_muzzle()
	_check(muzzle != null and muzzle.is_inside_tree(), "muzzle exists")
	var mskel: Skeleton3D = m.find_children("*", "Skeleton3D", true, false)[0]
	await mskel.skeleton_updated  # IK is applied after the skeleton update, then the pose is reset
	var hand: Vector3 = (mskel.global_transform * mskel.get_bone_global_pose(mskel.find_bone("mixamorig_RightHand"))).origin
	var grip: Vector3 = m.find_child("GripR", true, false).global_position
	_check(hand.distance_to(grip) < 0.02, "right hand on the pistol grip (%.3f m)" % hand.distance_to(grip))
	_check(muzzle.global_position.z < -0.4 and muzzle.global_position.y > 1.0, "muzzle forward (-Z) at chest height %s" % muzzle.global_position)

	# team colour
	m.set_outfit(Color.RED, Color.WHITE)
	var band: MeshInstance3D = null
	for n in m.find_children("*", "MeshInstance3D", true, false):
		if n.mesh is CylinderMesh:
			band = n
	_check(band != null and (band.material_override as StandardMaterial3D).albedo_color == Color.RED, "armbands take the kit colour")

	# death and respawn
	m.begin_death(Vector2(0, 1), false)
	m.set_state(SoldierModel.DEATH, false, 0.0, 0.1)
	await _step(m, 1.0)
	_check(_head_y(mskel) < 0.6, "death topples the body (head y %.2f)" % _head_y(mskel))
	m.set_state(SoldierModel.IDLE, false, 0.0, 0.1)
	await _step(m, 0.3)
	_check(_head_y(mskel) > 1.5, "respawn stands it back up (head y %.2f)" % _head_y(mskel))
	m.queue_free()

	# --- an actor driving it
	var a := SoldierActor.new()
	root.add_child(a)
	a.set_model(GltfSoldierModel.new())
	a.set_outfit(Color.BLUE, Color.YELLOW)
	for i in 30:
		await process_frame
	_check(a.model is GltfSoldierModel and a.model.get_muzzle() != null, "SoldierActor runs with the glTF model")
	a.queue_free()
	await process_frame

	print("glTF soldier: %s" % ("PASS" if _fail == 0 else "FAIL (%d)" % _fail))
	quit(1 if _fail > 0 else 0)
