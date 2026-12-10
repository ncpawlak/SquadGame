## Inspects the built Mixamo soldier (assets/characters/soldier/soldier_mixamo.scn, from tools/build_mixamo_soldier.gd): rig, clips, skin weights and how the mesh
## deforms through each clip (CPU-skinned: ground contact, height, stretched triangles), plus the gait numbers
## GltfSoldierModel derives from the clips.
##   godot --headless --path . --script res://tools/gltf_soldier_report.gd
extends SceneTree

const PATH := "res://assets/characters/soldier/soldier_mixamo.scn"


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var scene: Node3D = (load(PATH) as PackedScene).instantiate()
	root.add_child(scene)
	var skel: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var ap: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
	var mesh := mi.mesh as ArrayMesh
	print("== rig")
	print("skeleton %s bones %d, skeleton global scale %s" % [skel.name, skel.get_bone_count(), skel.global_transform.basis.get_scale()])
	var names := PackedStringArray()
	for b in skel.get_bone_count():
		names.append(skel.get_bone_name(b))
	print("bones: ", ", ".join(names))
	print("mesh surfaces %d, tris %d, lods %d, material %s" % [mesh.get_surface_count(), mesh.surface_get_array_index_len(0) / 3,
		RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", []).size(), mesh.surface_get_material(0)])

	print("== clips")
	for an in ap.get_animation_list():
		var a := ap.get_animation(an)
		var root_move := ""
		for t in a.get_track_count():
			if a.track_get_type(t) == Animation.TYPE_POSITION_3D and String(a.track_get_path(t)).ends_with(":mixamorig_Hips"):
				var p0: Vector3 = a.position_track_interpolate(t, 0.0)
				var p1: Vector3 = a.position_track_interpolate(t, a.length)
				root_move = " hips start %s end %s" % [p0, p1]
		print("%s: %.2f s, %d tracks, loop %d%s" % [an, a.length, a.get_track_count(), a.loop_mode, root_move])

	print("== skin weights")
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var bad_sum := 0
	var zero := 0
	var infl_hist := {}
	var bone_use := {}
	for v in verts.size():
		var s := 0.0
		var n := 0
		for k in per:
			var w := weights[v * per + k]
			s += w
			if w > 0.001:
				n += 1
				bone_use[bones[v * per + k]] = bone_use.get(bones[v * per + k], 0) + 1
		if s < 0.001:
			zero += 1
		elif absf(s - 1.0) > 0.01:
			bad_sum += 1
		infl_hist[n] = infl_hist.get(n, 0) + 1
	var skin := mi.skin
	var unused := PackedStringArray()
	for i in skin.get_bind_count():
		if not bone_use.has(i):
			unused.append(String(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skel.get_bone_name(skin.get_bind_bone(i)))
	print("verts %d, %d influences slot(s) per vertex, influence histogram %s" % [verts.size(), per, infl_hist])
	print("weight sum off by >1%%: %d, unweighted: %d, binds %d, binds with no weighted verts: %s" % [bad_sum, zero, skin.get_bind_count(), ", ".join(unused)])

	print("== deformation (CPU skinning, model space, metres)")
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var bind_bone := PackedInt32Array()
	for i in skin.get_bind_count():
		bind_bone.append(skel.find_bone(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skin.get_bind_bone(i))
	var rest := _skin(skel, skin, bind_bone, verts, bones, weights, per, mi)
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for q in rest:
		lo = lo.min(q)
		hi = hi.max(q)
	print("bind pose bounds (metres): min %s max %s" % [lo, hi])
	var foot_l := skel.find_bone("mixamorig_LeftFoot")
	var foot_r := skel.find_bone("mixamorig_RightFoot")
	for an in ap.get_animation_list():
		var a := ap.get_animation(an)
		var min_y := 99.0
		var max_y := -99.0
		var worst := 0.0
		var worst_bone := ""
		var stretched := 0
		var feet_z := []
		var steps := 6
		for f in steps:
			ap.play(an)
			ap.seek(a.length * f / steps, true)
			skel.force_update_all_bone_transforms()
			var p := _skin(skel, skin, bind_bone, verts, bones, weights, per, mi)
			for q in p:
				min_y = minf(min_y, q.y)
				max_y = maxf(max_y, q.y)
			var cnt := 0
			for t in range(0, idx.size(), 3):
				for e in 3:
					var i0 := idx[t + e]
					var i1 := idx[t + (e + 1) % 3]
					var r0 := rest[i0].distance_to(rest[i1])
					if r0 < 0.002:
						continue
					var ratio := p[i0].distance_to(p[i1]) / r0
					if ratio > 1.6 or ratio < 0.4:
						cnt += 1
					var dev := maxf(ratio, 1.0 / maxf(ratio, 0.001))
					if dev > worst:
						worst = dev
						worst_bone = skel.get_bone_name(bind_bone[bones[i0 * per]])
			stretched = maxi(stretched, cnt)
			feet_z.append([(skel.global_transform * skel.get_bone_global_pose(foot_l)).origin, (skel.global_transform * skel.get_bone_global_pose(foot_r)).origin])
		var zmin := 99.0
		var zmax := -99.0
		for fz in feet_z:
			zmin = minf(zmin, fz[0].z)
			zmax = maxf(zmax, fz[0].z)
		print("%s: lowest vertex y %.3f, top %.3f, edges stretched >1.6x or squashed <0.4x (worst frame) %d, worst edge %.2fx near %s, left foot z range %.2f m" % [
			an, min_y, max_y, stretched, worst, worst_bone, zmax - zmin])
	quit(0)


func _skin(skel: Skeleton3D, skin: Skin, bind_bone: PackedInt32Array, verts: PackedVector3Array, bones: PackedInt32Array,
		weights: PackedFloat32Array, per: int, mi: MeshInstance3D) -> PackedVector3Array:
	var mats: Array[Transform3D] = []
	for i in skin.get_bind_count():
		mats.append(skel.get_bone_global_pose(bind_bone[i]) * skin.get_bind_pose(i))
	var to_model := skel.global_transform
	var out := PackedVector3Array()
	out.resize(verts.size())
	for v in verts.size():
		var acc := Vector3.ZERO
		for k in per:
			var w := weights[v * per + k]
			if w > 0.0:
				acc += (mats[bones[v * per + k]] * verts[v]) * w
		out[v] = to_model * acc
	return out
