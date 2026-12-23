extends SceneTree
## Combine 2.0 facility grey-box: the scene builds, every station is a one-way loop that starts and ends at gates on
## the concourse wall, each loop is walkable (floor under it, nothing solid across it), tasks come in order,
## required anchors exist and rifle stations have racks at their gates.
## Run: godot --headless --path . --script res://tests/combine_facility_tests.gd

var _fails := 0
var _checks := 0
var _facility: CombineFacility

const COMMON_ANCHORS := ["entry_gate", "exit_gate", "start_mark", "coach", "marker"]
const STATION_ANCHORS := {
	&"range": ["booth_0", "booth_1", "booth_2", "booth_3", "booth_4", "target_row_10", "target_row_25",
		"target_row_50", "firing_line", "target_50_4"],
	&"lab": ["reload_bay", "bench", "paper_target", "kneel_spot", "barricade", "steel_plate"],
	&"gauntlet": ["dash_start", "dash_split_10", "dash_finish", "cones_start", "cones_finish", "sled_start",
		"sled_finish", "finish_line"],
	&"shoot_house": ["room_1", "room_2", "room_3", "room_4", "room_5", "catwalk", "buddy"],
	&"hill": ["hill_ring_a", "hill_ring_b", "attack_lane", "return_lane", "opfor_spawn_0", "opfor_defend_0"],
	&"ruck": ["track_start", "track_finish", "checkpoint_0", "checkpoint_1", "checkpoint_2", "checkpoint_3"],
}
const CONCOURSE_ANCHORS := ["hub_center", "player_spawn", "check_in", "check_out", "jumbotron", "scout_tables", "reload_practice"]


func _initialize() -> void:
	_facility = CombineFacility.create()
	root.add_child(_facility)
	# Colliders register with the physics server over a couple of frames.
	for i in 3:
		await physics_frame
	test_builds_all_stations()
	test_gates_on_concourse_wall()
	test_loops_start_and_end_at_gates()
	test_gate_passages_clear()
	test_loops_walkable()
	test_tasks_in_loop_order()
	test_required_anchors()
	test_rifle_racks()
	test_signs()
	test_no_floating_text()
	await test_doors()
	test_npc_anchors()
	test_viewer_scene_instantiates()
	await test_npc_crowd()
	test_recruit_look()
	test_open_air_sky()
	test_gauntlet_props()
	print("combine_facility_tests: %d checks, %d failures" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)
		print("FAIL: " + msg)


## Every area has one flat name sign whose text is only the area name and sits wholly inside its panel.
## The Gauntlet's cone course is 9 tippable cones (3-cone L + 6 slalom) and it has a push sled; a cone tips once.
func test_gauntlet_props() -> void:
	var cones := _facility.cones(&"gauntlet")
	check(cones.size() == 9, "gauntlet has 9 cones: %d" % cones.size())
	check(_facility.cones(&"range").is_empty(), "range has no cones")
	check(_facility.sled(&"gauntlet") != null, "gauntlet has a push sled")
	if cones.is_empty():
		return
	var c := cones[0]
	check(CombineGauntletProps.tip_cone(c, c.global_position + Vector3(-1, 0, 0)), "cone tips")
	check(not CombineGauntletProps.tip_cone(c, c.global_position), "a tipped cone can't tip again")
	CombineGauntletProps.reset_cone(c)
	check(not c.get_meta(&"tipped") and c.basis.is_equal_approx(Basis()), "reset stands the cone back up")


func test_signs() -> void:
	var names := {}
	for sign in _facility.signs():
		var l := CombineSign.label_of(sign)
		var panel: Vector2 = sign.get_meta(&"panel_size")
		var text := String(sign.get_meta(&"text"))
		names[text] = true
		check(l != null and l.billboard == BaseMaterial3D.BILLBOARD_DISABLED and not l.double_sided,
			"%s sign is a flat one-sided plate" % text)
		check(l.text.replace("\n", " ") == text, "%s sign shows only its name (%s)" % [text, l.text])
		check(not text.to_upper().contains("IN ") and not text.contains("OUT") and not text.is_valid_int()
			and not text.contains(":"), "%s sign has no IN/OUT, number or stat" % text)
		var ext := CombineSign.text_extent(l)
		var room := panel - Vector2(CombineSign.MARGIN, CombineSign.MARGIN) * 2.0
		check(ext.x <= room.x and ext.y <= room.y, "%s text %s fits inside its panel %s" % [text, ext, panel])
		check(absf(l.position.x) < 0.001 and absf(l.position.y) < 0.001, "%s text centred on its panel" % text)
		var aabb := l.get_aabb()
		if aabb.size.x > 0.0:
			check(aabb.size.x <= panel.x and aabb.size.y <= panel.y,
				"%s rendered text %s inside panel %s" % [text, aabb.size, panel])
		check(ext.y >= 0.12, "%s text is legible (%.2f m tall)" % [text, ext.y])
	for want in ["Marksmanship Range", "Weapons Lab", "Gauntlet", "Shoot House", "Hill", "Ruck Track", "Warm-Up",
			"Reload Bay", "Check-Out", "Scout Tables"]:
		check(names.has(want), "a sign names %s" % want)
	# Long names still fit a small panel (autofit shrinks or splits).
	var tiny := CombineSign.fit_text("Marksmanship Range", Vector2(0.9, 0.35))
	check(CombineSign.fits(CombineSign.extent(tiny["text"], tiny["font_size"], CombineSign.PIXEL, 0),
		Vector2(0.9, 0.35)), "autofit keeps a long name inside a small panel")


## Open-air clear day: a sky background (no black void) lights the ambient, and the sun casts soft shadows from above.
func test_open_air_sky() -> void:
	var host := Node3D.new()
	CombineFacility.add_environment(host)
	var we := host.get_node("Environment") as WorldEnvironment
	var env := we.environment
	check(env.background_mode == Environment.BG_SKY and env.sky != null, "facility background is a sky")
	check(env.ambient_light_source == Environment.AMBIENT_SOURCE_SKY, "ambient light comes from the sky")
	var mat := env.sky.sky_material as ShaderMaterial
	check(mat != null and mat.shader.get_mode() == Shader.MODE_SKY, "sky is a sky shader")
	var top: Color = mat.get_shader_parameter("top_color")
	check(top.b > top.r + 0.3 and top.v > 0.5, "sky overhead is blue, not black (%s)" % top)
	check(mat.shader.code.contains("fbm") and mat.shader.code.contains("cloud_cover"), "sky has clouds")
	var sun := host.get_node("Sun") as DirectionalLight3D
	check(sun.shadow_enabled and sun.shadow_blur > 1.0, "sun casts soft shadows")
	check(sun.rotation_degrees.x < -30.0, "sun is high in the sky")
	host.free()


## No floating words: the only Label3Ds are the sign faces and the jumbotron placeholder.
func test_no_floating_text() -> void:
	for l: Label3D in _facility.find_children("*", "Label3D", true, false):
		var on_sign := l.get_parent().is_in_group(CombineSign.GROUP)
		var on_jumbo := l.global_position.z < -18.5 and l.global_position.y > 4.0
		check(on_sign or on_jumbo, "no floating text: %s \"%s\"" % [l.get_path(), l.text.left(20)])
		check(l.billboard == BaseMaterial3D.BILLBOARD_DISABLED, "%s is not billboarded" % l.text.left(20))


## Station doors start open (passable), close solid in the gate and reopen.
func test_doors() -> void:
	for id in _facility.station_ids():
		var ds := _facility.doors(id)
		check(ds.size() == 2 and not _facility.door_closed(id), "%s has two open doors" % id)
	_facility.set_door(&"range", true, false)
	check(_facility.door_closed(&"range"), "range doors close")
	await physics_frame
	await physics_frame
	var e := CombineStations.to_3d(CombineStations.find(&"range")["entry"]) + Vector3(0, 1.2, 0)
	var inn := CombineStations.inward(CombineStations.find(&"range")["entry"])
	var q := PhysicsRayQueryParameters3D.create(e + Vector3(inn.x, 0, inn.y) * 1.5, e - Vector3(inn.x, 0, inn.y) * 1.5)
	var space := _facility.get_world_3d().direct_space_state
	check(not space.intersect_ray(q).is_empty(), "a closed door blocks the range entry")
	_facility.set_door(&"range", false, false)
	await physics_frame
	await physics_frame
	check(space.intersect_ray(q).is_empty(), "an open door clears the range entry")
	check(not _facility.door_closed(&"range"), "range doors reopen")


func test_builds_all_stations() -> void:
	var ids := _facility.station_ids()
	check(ids == [&"range", &"lab", &"gauntlet", &"shoot_house", &"hill", &"ruck"], "station ids: %s" % [ids])
	for id in ids:
		var n := _facility.station_node(id)
		check(n != null and n.is_inside_tree(), "%s node built" % id)
	var bodies := _facility.find_children("*", "StaticBody3D", true, false)
	check(bodies.size() >= 8, "static bodies built (%d)" % bodies.size())
	for b: StaticBody3D in bodies:
		check(b.collision_layer == 1, "%s collides on layer 1" % b.get_path())


func test_gates_on_concourse_wall() -> void:
	var seen := {}
	for s in CombineStations.all():
		for key in ["entry", "exit"]:
			var g: Vector2 = s[key]
			check(CombineStations.on_concourse_wall(g), "%s %s gate %s on the concourse wall" % [s["id"], key, g])
			check(not seen.has(g), "%s %s gate is unique" % [s["id"], key])
			seen[g] = true
		var e: Vector2 = s["entry"]
		var x: Vector2 = s["exit"]
		check(CombineStations.inward(e) == CombineStations.inward(x), "%s gates share one wall" % s["id"])
		check(e.distance_to(x) <= 25.0, "%s gates side by side (%.1f m)" % [s["id"], e.distance_to(x)])
		check(s["area"].grow(0.01).has_point(e) and s["area"].grow(0.01).has_point(x), "%s gates on its own edge" % s["id"])


func test_loops_start_and_end_at_gates() -> void:
	for s in CombineStations.all():
		var pts: Array = s["loop"]
		check(pts.size() >= 3, "%s loop has points" % s["id"])
		check(pts[0] == s["entry"], "%s loop starts at the entry gate" % s["id"])
		check(pts[-1] == s["exit"], "%s loop ends at the exit gate" % s["id"])
		check(CombineStations.loop_length(s) > 20.0, "%s loop length %.0f m" % [s["id"], CombineStations.loop_length(s)])
		check(_facility.loop_points(s["id"]).size() == pts.size(), "%s loop_points" % s["id"])


## From 1.5 m inside the concourse, straight out through each gate, nothing solid is in the way.
func test_gate_passages_clear() -> void:
	for s in CombineStations.all():
		for g: Vector2 in [s["entry"], s["exit"]]:
			var inn := CombineStations.inward(g)
			for h in [0.5, 1.4, 2.0]:
				var a := Vector3(g.x + inn.x * 1.5, h, g.y + inn.y * 1.5)
				var b := Vector3(g.x - inn.x * 1.5, h, g.y - inn.y * 1.5)
				var hit := _ray(a, b)
				check(hit.is_empty(), "%s gate %s passage clear at %.1f m (hit %s)" % [s["id"], g, h, hit.get("collider")])


## Walk every loop in 0.5 m steps: there is floor under each step, no cliff, and no solid in the way.
func test_loops_walkable() -> void:
	for s in CombineStations.all():
		var pts: Array = s["loop"]
		var bad := 0
		var prev_y := 0.0
		for i in range(1, pts.size()):
			var a: Vector2 = pts[i - 1]
			var b: Vector2 = pts[i]
			var n := maxi(1, ceili(a.distance_to(b) / 0.5))
			for k in n + 1:
				var p := a.lerp(b, float(k) / n)
				var gy := CombineStations.ground_height(p.x, p.y)
				var down := _ray(Vector3(p.x, gy + 2.0, p.y), Vector3(p.x, gy - 1.0, p.y))
				if down.is_empty() or absf(down["position"].y - gy) > 0.2:
					bad += 1
					if bad < 4:
						check(false, "%s loop: no floor at %s (hit %s)" % [s["id"], p, down.get("position")])
					continue
				var y: float = down["position"].y
				if (i > 1 or k > 0) and absf(y - prev_y) > 0.4:
					check(false, "%s loop: %.2f m step at %s" % [s["id"], absf(y - prev_y), p])
				prev_y = y
				if k == n:
					continue
				var q := a.lerp(b, float(k + 1) / n)
				var qy := CombineStations.ground_height(q.x, q.y)
				for h in [0.5, 1.4]:
					var hit := _ray(Vector3(p.x, y + h, p.y), Vector3(q.x, qy + h, q.y))
					if not hit.is_empty():
						bad += 1
						if bad < 4:
							check(false, "%s loop blocked between %s and %s at %.1f m by %s" % [s["id"], p, q, h,
								hit["collider"].get_parent().name])
		check(bad == 0, "%s loop walkable end to end (%d bad samples)" % [s["id"], bad])


## Each station's tasks sit on its loop (within 2 m) in the listed order.
func test_tasks_in_loop_order() -> void:
	for s in CombineStations.all():
		var samples := _loop_samples(s["loop"])
		var at := 0
		for t: String in s["tasks"]:
			var target := CombineStations.to_3d(s["anchors"][t])
			var flat := Vector2(target.x, target.z)
			var found := -1
			for i in range(at, samples.size()):
				if samples[i].distance_to(flat) <= 2.0:
					found = i
					break
			check(found >= 0, "%s task %s is on the loop after the previous task" % [s["id"], t])
			if found >= 0:
				at = found


func test_required_anchors() -> void:
	for id in CONCOURSE_ANCHORS:
		check(_facility.anchor(&"concourse", id) is Marker3D, "concourse anchor %s" % id)
	for s in CombineStations.all():
		var id: StringName = s["id"]
		var names: Array = COMMON_ANCHORS + STATION_ANCHORS[id]
		if s["rifle"]:
			names += ["arms_rack", "return_rack"]
		for n: String in names:
			var m := _facility.anchor(id, n)
			check(m is Marker3D and m.is_inside_tree(), "%s anchor %s" % [id, n])
		var entry := _facility.anchor(id, "entry_gate")
		if entry:
			var g: Vector2 = s["entry"]
			check(entry.global_position.distance_to(Vector3(g.x, 0, g.y)) < 0.01, "%s entry anchor at the gate" % id)


func test_rifle_racks() -> void:
	for s in CombineStations.all():
		var id: StringName = s["id"]
		var expect: bool = id in [&"range", &"lab", &"shoot_house", &"hill"]
		check(s["rifle"] == expect, "%s rifle rule" % id)
		var arms := _facility.anchor(id, "arms_rack")
		var ret := _facility.anchor(id, "return_rack")
		if not expect:
			check(arms == null and ret == null, "%s has no racks (no rifle)" % id)
			continue
		var e: Vector2 = s["entry"]
		var x: Vector2 = s["exit"]
		check(arms != null and Vector2(arms.position.x, arms.position.z).distance_to(e) < 7.0, "%s arms rack at entry" % id)
		check(ret != null and Vector2(ret.position.x, ret.position.z).distance_to(x) < 7.0, "%s return rack at exit" % id)
		# Racks are outside the concourse (the player is unarmed in the hub).
		for r in [arms, ret]:
			if r:
				check(not Rect2(-20, -20, 40, 40).has_point(Vector2(r.position.x, r.position.z)), "%s rack outside hub" % id)


func test_npc_anchors() -> void:
	var all := _facility.npc_anchors()
	check(all.size() >= 30, "npc anchors placed (%d)" % all.size())
	for role in CombineStations.NPC_ROLES:
		check(not _facility.npc_anchors(role).is_empty(), "npc role %s has anchors" % role)
	for m in all:
		check(m.has_meta(&"role") and m.has_meta(&"station") and m.has_meta(&"yaw"), "%s has role/station/yaw" % m.name)
		check(m.is_in_group(CombineFacility.NPC_GROUP), "%s grouped" % m.name)
	var scouts := _facility.npc_anchors(CombineStations.ROLE_STANDING_SCOUT).filter(
		func(m): return m.get_meta(&"station") == &"shoot_house")
	check(scouts.size() == 2 and scouts.all(func(m): return m.position.y > 3.0), "shoot house scouts on the catwalk")
	test_npc_anchors_suit_director()


## CombineNpcDirector needs: lean_wall / take_knee prospects with a wall at their back, a chair under seated scouts,
## and opfor_out markers whose forward (-Z) 5-7 m walk ends in the dead zone, clear of every loop.
func test_npc_anchors_suit_director() -> void:
	var walled := 0
	for role in [CombineStations.ROLE_WARMUP, CombineStations.ROLE_WAITING]:
		for m in _facility.npc_anchors(role):
			if not m.get_meta(&"near_wall", false):
				continue
			walled += 1
			var back: Vector3 = m.global_basis.z
			var hit := _ray(m.global_position + Vector3(0, 1.0, 0), m.global_position + Vector3(0, 1.0, 0) + back * 1.0)
			check(not hit.is_empty(), "%s has a wall at its back" % m.name)
	check(walled >= 12, "wall-side warm-up / queue anchors (%d)" % walled)
	for m in _facility.npc_anchors(CombineStations.ROLE_SEATED_SCOUT):
		check(is_equal_approx(m.get_meta(&"seat_height", 0.0), CombineStations.SEAT_HEIGHT), "%s seat height" % m.name)
	var outs := _facility.npc_anchors(CombineStations.ROLE_OPFOR_OUT)
	check(outs.size() >= 3, "opfor_out anchors (%d)" % outs.size())
	var dead: Vector2 = CombineStations.find(&"hill")["anchors"]["dead_zone"]
	var zone := Rect2(dead - Vector2(6, 4), Vector2(12, 8))
	var hill_loop := _loop_samples(CombineStations.find(&"hill")["loop"])
	for m in outs:
		var fwd: Vector3 = -m.global_basis.z
		for d in [5.0, 7.0]:
			var p: Vector3 = m.global_position + fwd * d
			check(zone.has_point(Vector2(p.x, p.z)), "%s walks %.0f m into the dead zone" % [m.name, d])
		for d in [0.0, 3.0, 6.0]:
			var p: Vector3 = m.global_position + fwd * d
			var near := hill_loop.any(func(q): return q.distance_to(Vector2(p.x, p.z)) < 4.0)
			check(not near, "%s stays off the hill loop" % m.name)


func test_viewer_scene_instantiates() -> void:
	var ps: PackedScene = load("res://scenes/fps/combine/combine_facility_viewer.tscn")
	check(ps != null, "viewer scene loads")
	var fac_ps: PackedScene = load("res://scenes/fps/combine/combine_facility.tscn")
	check(fac_ps != null, "facility scene loads")
	if fac_ps:
		var f := fac_ps.instantiate()
		check(f is CombineFacility, "facility scene instantiates")
		f.free()
	if ps:
		var v := ps.instantiate()
		check(v != null, "viewer instantiates")
		if v:
			v.free()


## The live NPCs: one directed soldier per anchor, pins hidden, and the camera-distance LOD (near steps every frame,
## mid in 1/MID_HZ batches, far frozen).
func test_npc_crowd() -> void:
	check(_facility.npc_crowd() == null, "no NPCs unless asked for")
	var f := CombineFacility.create(false, true, true)
	root.add_child(f)
	var crowd := f.npc_crowd()
	check(crowd != null, "npcs=true builds the crowd")
	if crowd == null:
		return
	crowd.set_process(false)
	var anchors := f.npc_anchors()
	check(crowd.count() == anchors.size(), "one NPC per anchor (%d / %d)" % [crowd.count(), anchors.size()])
	check(not f.get_node("NpcAnchors/Pins").visible, "pins hidden under live NPCs")
	for m in crowd.models():
		check(m.get_parent() is Marker3D and m.get_parent().is_in_group(CombineFacility.NPC_GROUP),
			"%s stands on an anchor" % m.get_parent().name)
		check(m.is_driven(), "%s is driven by the crowd" % m.get_parent().name)
		var recruit: bool = m.get_parent().get_meta("role") in CombineNpcCrowd.RECRUIT_ROLES
		check(m.is_base_body(), "%s is on the dressable base body" % m.get_parent().name)
		var worn := m.worn_instances().map(func(w: Node) -> String: return String(w.name))
		if recruit:
			var heads := m.worn_instances().filter(func(w: Node) -> bool:
				return "head" in PartCatalog.get_part(StringName(w.name)).tags)
			check(heads.size() == 1, "%s wears a 3D head" % m.get_parent().name)
			check(CombineRecruitLook.GEAR.all(func(p: String) -> bool: return p in worn),
					"%s wears the fitted long sleeve, gloves, pants, boots, helmet and headset" % m.get_parent().name)
		else:
			check(CombineNpcCrowd.STAFF_GEAR.all(func(p: String) -> bool: return p in worn)
					and not "longsleeve_shell" in worn, "%s wears the camo long-sleeve combat shirt" % m.get_parent().name)
	var cam := Camera3D.new()
	root.add_child(cam)
	crowd.camera = cam
	var near := crowd.models()[0]
	cam.global_position = near.global_position + Vector3(0, 2, 3)
	var mid: GltfSoldierModel = null
	var far: GltfSoldierModel = null
	for m in crowd.models():
		var d := cam.global_position.distance_to(m.global_position)
		if mid == null and d > CombineNpcCrowd.NEAR_M + 2.0 and d < CombineNpcCrowd.FREEZE_M - 2.0:
			mid = m
		if far == null and d > CombineNpcCrowd.FREEZE_M + 2.0:
			far = m
	check(mid != null and far != null, "anchors at mid and far range from the concourse")
	if mid == null or far == null:
		return
	var pos := func(m: GltfSoldierModel) -> float: return m.animation_player().current_animation_position
	var n0: float = pos.call(near)
	var f0: float = pos.call(far)
	var mid_moved := false
	var mid_steps := 0
	var m_last: float = pos.call(mid)
	for i in 12:
		crowd.step(0.05)
		if not is_equal_approx(pos.call(mid), m_last):
			mid_steps += 1
			m_last = pos.call(mid)
			mid_moved = true
	check(not is_equal_approx(pos.call(near), n0), "near NPC animates every frame")
	check(mid_moved and mid_steps <= 4, "mid NPC steps in batches (%d of 12 frames)" % mid_steps)
	check(is_equal_approx(pos.call(far), f0), "far NPC is frozen")
	var t := crowd.tier_counts()
	check(t[0] >= 1 and t[1] >= 1 and t[2] >= 1, "all three tiers in use %s" % [t])
	check(f.notify_npcs(&"player_good_rep") > 0, "player_good_rep reaches the NPCs")
	cam.free()
	f.free()
	await process_frame


func _recruit(seed_value: int) -> Dictionary:
	var was := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	var m := GltfSoldierModel.new()
	GltfSoldierModel.base_body = was
	var look := CombineRecruitLook.dress(m, seed_value)
	m.free()
	return look


func test_recruit_look() -> void:
	check(_recruit(0) == _recruit(0), "a recruit's look is fixed by its seed")
	var looks := {}
	for s in 24:
		looks[str(_recruit(s * 7919))] = true
	check(looks.size() >= 12, "recruit looks vary (%d distinct of 24)" % looks.size())
	# Scalp coverage on the head mesh: crown covered; nose tip, chin and the sides at ear height clear.
	var head: ArrayMesh = PartCatalog.get_part(&"head_h1").mesh
	var pos: PackedVector3Array = head.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cov := CombineRecruitLook.scalp(pos)
	var top := 0
	var nose := 0
	for i in pos.size():
		if pos[i].y > pos[top].y:
			top = i
		if pos[i].z > pos[nose].z:
			nose = i
	check(cov[top] > 0.9, "the crown has hair")
	check(cov[nose] == 0.0, "no hair on the face")
	var shell := CombineRecruitLook.shell_for(head)
	check(shell.get_surface_count() == 1 and shell.surface_get_array_index_len(0) > 0
			and shell.surface_get_array_index_len(0) < head.surface_get_array_index_len(0),
			"the buzz-cut shell covers part of the head")

func _loop_samples(pts: Array) -> Array:
	var out: Array = []
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var n := maxi(1, ceili(a.distance_to(b) / 0.5))
		for k in n:
			out.append(a.lerp(b, float(k) / n))
	out.append(pts[-1])
	return out


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return _facility.get_world_3d().direct_space_state.intersect_ray(q)
