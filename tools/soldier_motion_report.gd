## How the Mixamo soldier's clips move him: each gait clip's planted-toe speed against its "speed" meta, which way each
## death clip falls, and how far a SoldierActor's planted feet slip over the ground when the sim moves him (forward,
## engaged diagonals and strafes at sim speeds, snapshots once per tick like the match viewer).
##   godot --headless --path . --script res://tools/soldier_motion_report.gd
extends SceneTree

const DT := 1.0 / 60.0


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	for path in [GltfSoldierModel.SCENE.resource_path, GltfSoldierModel.BASE_SCENE_PATH]:
		_clips(path)
	for plant in [false, true]:
		print("== actor foot slip, FootPlant %s (base body, planted toe, world m/s: mean / 90th percentile)" % ["off", "on"][int(plant)])
		for v in [1.2, 1.8, 2.4, 3.0, 4.0]:
			var line := "%.1f m/s:" % v
			for off in [0.0, 50.0, 90.0, 180.0]:
				var r := slip(v, off, plant)
				line += "  %3d deg %.2f / %.2f (%s)" % [off, r[0], r[1], r[2]]
			print(line)
	quit(0)


func _clips(path: String) -> void:
	var rig: Node3D = (load(path) as PackedScene).instantiate()
	root.add_child(rig)
	var skel: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = rig.find_children("*", "AnimationPlayer", true, false)[0]
	print("== %s gait clips (model m/s; the actor draws the model at ACTOR_SCALE)" % path.get_file())
	for an in ap.get_animation_list():
		var a := ap.get_animation(an)
		if not GltfSoldierModel._is_gait(an) and an != GltfSoldierModel.WALK_UNARMED:
			continue
		var stride := GltfSoldierModel.stride_speed(a, skel)
		print("%-26s meta %.2f  stride %.2f  slip at meta %.2f, at stride %.2f" % [an, a.get_meta("speed", 0.0),
				stride, own_slip(ap, skel, an, a.get_meta("speed", 0.0)), own_slip(ap, skel, an, stride)])
	print("== deaths (Mixamo faces +Z: head dz > 0 = falls forward)")
	for an in ap.get_animation_list():
		if not String(an).begins_with("death"):
			continue
		var h := fall(ap, skel, an)
		print("%-22s head moves forward %.2f m, right %.2f m -> falls %s" % [an, h.y, h.x, fall_word(h)])
	rig.queue_free()


## The clip's head travel start -> end in the soldier's own frame (x right, y forward), metres.
static func fall(ap: AnimationPlayer, skel: Skeleton3D, an: StringName) -> Vector2:
	var head := skel.find_bone("mixamorig_Head")
	ap.play(an)
	ap.seek(0.0, true)
	skel.force_update_all_bone_transforms()
	var h0 := skel.get_bone_global_pose(head).origin
	ap.seek(ap.get_animation(an).length, true)
	skel.force_update_all_bone_transforms()
	var h1 := skel.get_bone_global_pose(head).origin
	return Vector2(-(h1.x - h0.x), h1.z - h0.z)    # facing +Z, his right is -X


static func fall_word(h: Vector2) -> String:
	if absf(h.x) > absf(h.y):
		return "to his right" if h.x > 0.0 else "to his left"
	return "forward" if h.y > 0.0 else "backward"


## Mean horizontal speed of a toe while it is planted (within 3 cm of its lowest), in model metres per second.
static func stance_speed(ap: AnimationPlayer, skel: Skeleton3D, an: StringName, bone: String) -> float:
	var a := ap.get_animation(an)
	var b := skel.find_bone(bone)
	var n := 120
	var pts: Array[Vector3] = []
	ap.play(an)
	for i in n + 1:
		ap.seek(a.length * i / n, true)
		skel.force_update_all_bone_transforms()
		pts.append(skel.get_bone_global_pose(b).origin)
	var low := INF
	for p in pts:
		low = minf(low, p.y)
	var sum := 0.0
	var cnt := 0
	for i in n:
		if pts[i].y < low + 0.03 and pts[i + 1].y < low + 0.03:
			sum += Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).length() / (a.length / n)
			cnt += 1
	return sum / maxi(cnt, 1)


## Drives a SoldierActor in a straight line at `speed` m/s for 6 s, engaged with a target `off` degrees off his travel
## (0: not engaged, he faces his travel), one snapshot per engine tick. Returns [mean, p90 planted-toe world slip, clip].
func slip(speed: float, off: float, plant := true) -> Array:
	var actor := SoldierActor.new()
	root.add_child(actor)
	actor.set_process(false)
	var m := actor.model as GltfSoldierModel
	m.foot_plant().active = plant
	var ap := m.animation_player()
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var skel := m.skeleton()
	skel.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	var toes := [skel.find_bone("mixamorig_LeftToeBase"), skel.find_bone("mixamorig_RightToeBase")]
	var dir := Vector2(0, -1)
	var pos := Vector2.ZERO
	actor.snap_to(pos)
	var tick := actor.tick_seconds
	var frames := int(6.0 / DT)
	var samples := []    # per frame: [left, right] world toe positions
	var clip := &""
	var since := tick
	# Modifier poses are only readable while the skeleton reports its update (they are discarded afterwards).
	var grab := func() -> void:
		var row := []
		for b in toes:
			row.append(skel.global_transform * skel.get_bone_global_pose(b).origin)
		samples.append(row)
	skel.skeleton_updated.connect(grab)
	for f in frames:
		if since >= tick - 0.0001:
			since -= tick
			var nxt := pos + dir * speed * SoldierActor.ENGINE_TICK
			var snap := {"pos": nxt, "prev_pos": pos, "posture": &"advancing"}
			if off > 0.0:
				var aim := nxt + dir.rotated(deg_to_rad(off)) * 30.0
				snap["aim_pos"] = aim
				snap["target_pos"] = aim
			actor.push_snapshot(snap)
			pos = nxt
		actor._process(DT)
		ap.advance(DT)
		var before := samples.size()
		skel.advance(DT)    # runs LegLayer, FootPlant and RifleRig on the new clip pose
		if samples.size() == before:
			skel.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
		since += DT
		samples.resize(before + 1)    # one sample per frame, however many updates ran
		if samples[before] == null:
			grab.call()
			samples.resize(before + 1)
		if f == frames / 2:
			clip = m.current_clip()
	actor.queue_free()
	var r := stance_slip(samples.slice(int(1.5 / DT)), DT)    # settled into the stride
	return [r[0], r[1], clip]


## The clip's own planted-foot slip (model m/s) played at 1x while the ground moves at its "speed" meta along its "move":
## what is left once the playback rate is right (only foot IK would remove it).
static func own_slip(ap: AnimationPlayer, skel: Skeleton3D, an: StringName, speed: float) -> float:
	var a := ap.get_animation(an)
	var mv: Vector2 = a.get_meta("move", Vector2.ZERO)
	var vel := Vector3(-mv.x, 0.0, -mv.y) * speed    # Mixamo faces +Z: forward +Z, right -X
	var toes := [skel.find_bone("mixamorig_LeftToeBase"), skel.find_bone("mixamorig_RightToeBase")]
	var n := 120
	var rows := []
	ap.play(an)
	for i in n + 1:
		var t := a.length * i / n
		ap.seek(t, true)
		skel.force_update_all_bone_transforms()
		rows.append([skel.get_bone_global_pose(toes[0]).origin + vel * t, skel.get_bone_global_pose(toes[1]).origin + vel * t])
	return stance_slip(rows, a.length / n)[0]


## Mean and 90th-percentile horizontal speed of the stance foot (the lower toe, while within 4 cm of the lowest) over
## `rows` of [left, right] toe positions `dt` apart.
static func stance_slip(rows: Array, dt: float) -> Array:
	var low := INF
	for r in rows:
		low = minf(low, minf(r[0].y, r[1].y))
	var slips: Array[float] = []
	for i in rows.size() - 1:
		var k := 0 if rows[i][0].y <= rows[i][1].y else 1
		var a: Vector3 = rows[i][k]
		var b: Vector3 = rows[i + 1][k]
		if a.y < low + 0.04:
			slips.append(Vector2(b.x - a.x, b.z - a.z).length() / dt)
	if slips.is_empty():
		return [0.0, 0.0]
	slips.sort()
	var mean := 0.0
	for x in slips:
		mean += x
	return [mean / slips.size(), slips[int(slips.size() * 0.9)]]
