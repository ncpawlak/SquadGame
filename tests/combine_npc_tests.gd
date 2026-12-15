extends SceneTree
## Combine Center NPC idle director (CombineNpcSchedule / CombineNpcDirector): every clip the roles use exists in both
## soldier scenes and is unarmed, chains are well-formed (in, loop xN, out back to standing), schedules are
## deterministic per seed and desynced across seeds, beats keep their gap, player events switch states, and the
## director hides the rifle on a model, an actor and a facility anchor.
## Run: godot --headless --path . --script res://tests/combine_npc_tests.gd

const SCENES := ["res://assets/characters/soldier/soldier_mixamo.scn", "res://assets/characters/soldier/soldier_base_body.scn"]
## The clip each floor clip must follow in a chain ("<" = played backwards).
const FOLLOWS := {
	"pushup": ["pushup_in"], "pushup_out": ["pushup"],
	"situp": ["situp_out<"], "sit_floor_a": ["situp_out<"], "sit_floor_b": ["situp_out<"],
	"situp_out": ["situp", "sit_floor_a", "sit_floor_b"],
}
## The Mixamo Gestures Pack Basic + Laughing chat clips the minglers play in groups.
const GESTURES: Array[StringName] = [&"nod_yes", &"nod_long", &"nod_hard", &"nod_sarcastic", &"acknowledge", &"head_no_b",
		&"head_no_annoyed", &"head_no_thoughtful", &"dismiss", &"angry_gesture", &"happy_gesture", &"cocky", &"laugh"]
const FLOOR := ["pushup_in", "pushup", "situp", "sit_floor_a", "sit_floor_b", "situp_out<"]

var _fail := 0
var _clips := {}


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail += 1
		printerr("  FAIL ", what)
	else:
		print("  ok   ", what)


func _run() -> void:
	_test_clips_exist()
	_test_chains()
	_test_determinism()
	_test_beats()
	_test_events()
	_test_opfor()
	_test_director()
	_test_recruit_headgear()
	_test_mingle()
	_test_mingle_crowd()
	_test_group_beats()
	_test_seated()
	_test_clip_filters()
	_test_walk_rate()
	_test_mingle_unjams()
	_test_facility_clearance()
	_test_range_officer_holds_his_spot()
	print("combine_npc_tests: %s" % ("PASS" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)


func _anim_of(path: String) -> AnimationPlayer:
	var rig: Node = (load(path) as PackedScene).instantiate()
	root.add_child(rig)
	return rig.find_children("*", "AnimationPlayer", true, false)[0]


func _test_clips_exist() -> void:
	for path in SCENES:
		var anim := _anim_of(path)
		if _clips.is_empty():
			_clips = CombineNpcDirector.clip_table(anim)
		for r in CombineNpcSchedule.ROLE_IDS:
			var missing := []
			var armed := []
			for c in CombineNpcSchedule.clips_of(r):
				if not anim.has_animation(c):
					missing.append(c)
				elif not CombineNpcSchedule.is_armed(r) and not (c in GltfSoldierModel.UNARMED_CLIPS or anim.get_animation(c).get_meta("unarmed", false)):
					armed.append(c)
			_check(missing.is_empty(), "%s: every %s clip exists in %s %s" % [r, r, path.get_file(), missing])
			_check(armed.is_empty(), "%s: every clip is empty-handed %s" % [r, armed])
		anim.get_parent().queue_free()
	_check(CombineNpcSchedule.ROLE_IDS.size() == 11 and CombineNpcSchedule.ROLES.size() == 11, "eleven roles")
	_check(CombineNpcSchedule.is_armed(&"booth_shooter") and not CombineNpcSchedule.is_armed(&"waiting_prospect"),
			"only booth shooters carry the rifle")


func _test_chains() -> void:
	for r in CombineNpcSchedule.ROLE_IDS:
		var bad := []
		for chain in CombineNpcSchedule.chains_of(r):
			if chain.is_empty():
				bad.append("empty chain")
			var prev := ""
			for s in chain:
				var before := prev    # alternatives in one step all follow the previous step
				for c in (s["c"] if s["c"] is Array else [s["c"]]):
					prev = before
					var key: String = c + ("<" if s.get("rate", 1.0) < 0.0 else "")
					var loops: bool = _clips[StringName(c)][1]
					if s.has("hold") and not loops:
						bad.append("hold on one-shot " + c)
					if s.get("rate", 1.0) < 0.0 and loops:
						bad.append("reversed loop " + c)
					if s.get("beats", false) and not s.has("hold"):
						bad.append("beats on a non-hold " + c)
					var n: Variant = s.get("n", 1)
					if (n is Array and (n[0] < 1 or n[0] > n[1])) or (n is int and n < 1):
						bad.append("bad count " + c)
					if FOLLOWS.has(key) and not prev in FOLLOWS[key]:
						bad.append("%s after '%s'" % [key, prev])
					prev = key
			if prev in FLOOR:
				bad.append("chain ends on the floor: " + prev)
		_check(bad.is_empty(), "%s: chains well-formed %s" % [r, bad])


## The cues `role_id` plays over `secs` seconds at 30 fps: [clip, start time, cue].
func _run_schedule(role_id: StringName, seed_value: int, secs: float, events := {}) -> Array:
	var s := CombineNpcSchedule.new(role_id, seed_value, _clips)
	var out := []
	var t := 0.0
	var frame := 0
	while t < secs:
		if events.has(frame):
			s.notify(events[frame][0], events[frame][1])
		var c := s.advance(0.0 if frame == 0 else 1.0 / 30.0)
		t = frame / 30.0
		if not c.is_empty():
			out.append([c["clip"], t, c])
		frame += 1
	return out


func _sig(cues: Array) -> String:
	return ",".join(cues.map(func(c): return "%s@%.2f+%.3f" % [c[0], c[1], c[2]["at"]]))


func _test_determinism() -> void:
	for r in CombineNpcSchedule.ROLE_IDS:
		var a := _run_schedule(r, 7, 240.0)
		var b := _run_schedule(r, 7, 240.0)
		_check(_sig(a) == _sig(b) and a.size() > 1, "%s: same seed, same %d cues" % [r, a.size()])
		var pool := CombineNpcSchedule.clips_of(r)
		_check(a.all(func(c): return c[0] in pool), "%s: only plays its own clips" % r)
	var firsts := {}
	for seed_value in 6:
		var c: Dictionary = _run_schedule(&"warmup_prospect", seed_value, 0.1)[0][2]
		firsts["%s %.3f" % [c["clip"], c["at"]]] = true
	_check(firsts.size() == 6, "six warm-up prospects start out of step %s" % [firsts.keys()])
	_check(_sig(_run_schedule(&"warmup_prospect", 1, 120.0)) != _sig(_run_schedule(&"warmup_prospect", 2, 120.0)),
			"different seeds, different warm-ups")
	var warm := _run_schedule(&"warmup_prospect", 3, 900.0)
	var names: Array = warm.map(func(c): return String(c[0]))
	var acts := ["jog_circle", "jumping_jacks", "air_squat", "pushup", "situp", "standby_neck_stretch"]
	_check(acts.all(func(a): return a in names), "a warm-up prospect gets through laps, jacks, squats, push-ups, sit-ups and stretches")
	var i := names.find("standby_neck_stretch")
	_check(i >= 0 and names.slice(i, i + 3) == ["standby_neck_stretch", "standby_arm_stretch", "standby_shoulder_rub"],
			"the stretch set plays neck, arm, shoulder back to back")
	var si := names.find("situp")
	_check(si > 0 and warm[si - 1][0] == &"situp_out" and warm[si - 1][2]["rate"] < 0.0, "sit-ups start from situp_out played backwards")
	var pi := names.find("pushup")
	_check(pi > 0 and names[pi - 1] == "pushup_in" and names[pi + 1] == "pushup_out", "push-ups go in, loop, out")
	var reps: float = warm[pi][2]["dur"] / _clips[&"pushup"][0]
	_check(reps >= 3.99 and reps <= 8.01, "a push-up set is 4-8 reps (%.1f)" % reps)


func _test_beats() -> void:
	var cues := _run_schedule(&"standing_scout", 11, 300.0)
	var beats := []
	for k in cues.size():
		if cues[k][2]["beat"] and (k == 0 or not cues[k - 1][2]["beat"]):
			beats.append(cues[k])
	var gaps_ok := true
	for k in range(1, beats.size()):
		if beats[k][1] - beats[k - 1][1] < CombineNpcSchedule.GAP.x - 0.05:
			gaps_ok = false
	_check(beats.size() >= 15, "a standing scout has a beat every 4-10 s (%d in 300 s)" % beats.size())
	_check(gaps_ok, "beats are at least %.0f s apart" % CombineNpcSchedule.GAP.x)
	var back := true
	for k in cues.size() - 1:
		if cues[k][2]["beat"] and not cues[k + 1][2]["beat"] and cues[k + 1][0] != &"scout_tablet":
			back = false
	_check(back, "after each beat the scout goes back to his tablet")
	var seated := _run_schedule(&"seated_scout", 4, 900.0)
	_check(seated.all(func(c): return c[0] in [&"scout_write_seated", &"sit_laugh"]),
			"a seated scout writes or laughs in his chair (no standing beats)")
	var laughs: Array = seated.filter(func(c): return c[0] == &"sit_laugh")
	_check(laughs.size() >= 1 and laughs.size() * 4 < seated.size(),
			"a seated scout laughs now and then (%d of %d cues)" % [laughs.size(), seated.size()])
	var first := []
	for sd in 6:
		var l: Array = _run_schedule(&"seated_scout", sd, 600.0).filter(func(c): return c[0] == &"sit_laugh")
		if not l.is_empty():
			first.append(snappedf(l[0][1], 0.1))
	_check(first.size() >= 3 and first.size() == first.duplicate().reduce(
			func(acc, x): return acc if x in acc else acc + [x], []).size(), "scouts' laughs are desynced %s" % [first])


## A schedule stepped until it is in a standing hold (one a beat or reaction may cut into).
func _in_hold(role_id: StringName, seed_value: int) -> CombineNpcSchedule:
	var s := CombineNpcSchedule.new(role_id, seed_value, _clips)
	s.advance(0.0)
	for k in 6000:
		if s.current().get("beats", false) and s.time_left() > CombineNpcSchedule.MIN_HOLD:
			break
		s.advance(0.1)
	return s


func _test_events() -> void:
	var s := _in_hold(&"standing_scout", 5)
	_check(_hit(s, &"player_good_rep") and s.current()["clip"] in [&"nod", &"cheer_clap"], "good rep: the scout nods or claps (%s)" % s.current()["clip"])
	for k in 100:
		s.advance(0.1)
	_check(s.current()["clip"] == &"scout_tablet", "then back to the tablet")
	s = _in_hold(&"standing_scout", 6)
	_check(_hit(s, &"player_bad_rep") and s.current()["clip"] in [&"head_no", &"shrug"], "bad rep: head shake or shrug")
	s = _in_hold(&"waiting_prospect", 8)
	_check(s.current()["clip"] == &"breathing_idle", "waiting prospect found standing")
	_check(_hit(s, &"player_good_rep") and s.current()["clip"] == &"cheer_clap", "good rep: waiting prospects clap")
	s = _in_hold(&"range_officer", 2)
	_check(_hit(s, &"player_good_rep") and s.current()["clip"] == &"point", "good rep: the range officer points")
	var w := CombineNpcSchedule.new(&"warmup_prospect", 1, _clips)
	w.advance(0.0)
	_check(not w.notify(&"player_good_rep"), "a prospect mid-set ignores the rep")
	var t := CombineNpcSchedule.new(&"seated_scout", 3, _clips)
	t.advance(0.0)
	_check(t.current()["clip"] == &"scout_write_seated", "seated scout writes")
	_check(_hit(t, &"player_at_table") and t.current()["clip"] == &"scout_talk_seated", "player at the table: he talks")
	var talks := true
	for k in 1200:
		var c := t.advance(0.1)
		if not c.is_empty() and c["clip"] != &"scout_talk_seated":
			talks = false
	_check(talks and t.is_active(&"player_at_table"), "he keeps talking while the player stays (2 min)")
	_check(not t.notify(&"player_at_table"), "a repeated at-table event changes nothing")
	_check(_hit(t, &"player_at_table", false) and t.current()["clip"] == &"scout_write_seated", "player leaves: back to writing")


## Sends `event` and steps 0 s so the reaction starts, as the director does.
func _hit(s: CombineNpcSchedule, event: StringName, active := true) -> bool:
	var changed := s.notify(event, active)
	s.advance(0.0)
	return changed


func _test_opfor() -> void:
	var cues := _run_schedule(&"opfor_out", 9, 120.0)
	_check(cues[0][0] == &"out_wave" and cues[1][0] == &"limp_walk" and cues[1][2]["move"] > 0.0,
			"OPFOR out: waves, then limps off")
	_check(cues.slice(2).all(func(c): return c[0] in [&"out_idle_a", &"out_idle_b"]) and cues.size() > 4,
			"then waits in the dead zone (out_idle_a / b)")


func _test_director() -> void:
	var m := GltfSoldierModel.new()
	root.add_child(m)
	var d := CombineNpcDirector.attach(m, &"standing_scout", 1)
	d.manual = true
	d.step(0.0)
	_check(not m.rifle_node().visible and not m.rifle_rig().active, "director: unarmed role hides the rifle")
	_check(m.current_clip() == &"scout_tablet" and m.animation_player().current_animation == "scout_tablet", "director: plays the schedule's clip")
	_check(d.notify(&"player_good_rep") and m.current_clip() == d.current_clip() and m.current_clip() != &"scout_tablet",
			"director: an event plays at once")
	var actor := SoldierActor.new()
	root.add_child(actor)
	actor.snap_to(Vector2.ZERO)
	var ad := CombineNpcDirector.attach(actor, &"warmup_prospect", 4)
	ad.manual = true
	ad.step(0.0)
	for k in 30:
		actor._process(1.0 / 30.0)
	var g := actor.model as GltfSoldierModel
	_check(actor.directed and g.current_clip() == ad.current_clip() and not g.rifle_node().visible,
			"director on a SoldierActor: the actor leaves his clip alone, rifle hidden")
	var mk := Marker3D.new()
	mk.name = "ScoutAnchor"
	mk.set_meta("role", "seated_scout")
	root.add_child(mk)
	var am := CombineNpcDirector.for_anchor(mk)
	var dir := am.get_node("NpcDirector") as CombineNpcDirector
	dir.manual = true
	dir.step(0.0)
	_check(dir.role == &"seated_scout" and am.current_clip() == &"scout_write_seated", "anchor: role from the marker's meta")
	var o := GltfSoldierModel.new()
	root.add_child(o)
	var od := CombineNpcDirector.attach(o, &"opfor_out", 3)
	od.manual = true
	od.step(0.0)
	while od.current_clip() == &"out_wave":
		od.step(0.1)
	var z0 := o.position.z
	for k in 10:
		od.step(0.1)
	_check(od.current_clip() == &"limp_walk" and o.position.z < z0 - 1.0, "OPFOR limps forward at about 1.25 m/s")


## Every crowd recruit, in every prospect role (concourse idles, station loops, the armed reload table and booths), wears
## the whole recruit kit (CombineRecruitLook.GEAR: fitted long sleeve, gloves, pants, boots, helmet and headset); the
## staff roles wear CombineNpcCrowd.STAFF_GEAR.
func _test_recruit_headgear() -> void:
	var anchors: Array[Marker3D] = []
	var i := 0
	for role_id in CombineNpcSchedule.ROLE_IDS:
		for armed in [false, true]:
			var mk := Marker3D.new()
			mk.name = "A%d" % i
			i += 1
			mk.set_meta("role", String(role_id))
			if armed:
				mk.set_meta("armed", true)
			root.add_child(mk)
			anchors.append(mk)
	var crowd := CombineNpcCrowd.new()
	root.add_child(crowd)
	_check(crowd.populate(anchors) == anchors.size(), "headgear: one NPC per anchor (%d)" % anchors.size())
	var bare := []
	for m in crowd.models():
		var role: StringName = m.get_parent().get_meta("role")
		var worn := m.worn_instances().map(func(w: Node) -> String: return String(w.name))
		if role in CombineNpcCrowd.RECRUIT_ROLES:
			if not CombineRecruitLook.GEAR.all(func(p: String) -> bool: return p in worn):
				bare.append("%s/%s" % [m.get_parent().name, role])
		elif not CombineNpcCrowd.STAFF_GEAR.all(func(p: String) -> bool: return p in worn):
			bare.append("%s/%s (staff)" % [m.get_parent().name, role])
	_check(bare.is_empty(), "kit: every recruit (armed or not) wears the recruit kit incl. helmet + headset %s" % [bare])
	crowd.free()
	for mk in anchors:
		mk.free()


## The concourse minglers (CombineMingle, pure): from one seed they wander, form groups of 2-4 that others walk over
## to join, never stand in a station doorway or on top of each other, and replay exactly.
func _test_mingle() -> void:
	var m := CombineMingle.new(7, 11)
	var start: Array[Vector2] = []
	for i in m.agents.size():
		start.append(m.position(i))
	var in_door := []
	var min_gap := INF
	var max_groups := 0
	var biggest := 0
	var walked := 0.0
	for k in 1200:
		m.step(0.1)
		max_groups = maxi(max_groups, m.formed_groups())
		for id in m.groups:
			biggest = maxi(biggest, m.groups[id]["members"].size())
		for i in m.agents.size():
			var p := m.position(i)
			if not CombineMingle.doorway_clear(p):
				in_door.append("%d@%s" % [i, p])
			for j in range(i + 1, m.agents.size()):
				min_gap = minf(min_gap, p.distance_to(m.position(j)))
	for i in m.agents.size():
		walked = maxf(walked, start[i].distance_to(m.position(i)))
	_check(walked > 3.0, "mingle: wanderers move (furthest %.1f m)" % walked)
	_check(max_groups >= 1 and m.joins >= 1, "mingle: groups form and walkers join them (%d groups, %d joins)" % [max_groups, m.joins])
	_check(biggest <= CombineMingle.MAX_GROUP, "mingle: groups stay 2-4 (biggest %d)" % biggest)
	_check(in_door.is_empty(), "mingle: no recruit ever in a station doorway %s" % [in_door.slice(0, 4)])
	_check(min_gap >= CombineMingle.SEPARATION * 0.9, "mingle: recruits never overlap (closest %.2f m)" % min_gap)
	var a := CombineMingle.new(7, 11)
	var b := CombineMingle.new(7, 11)
	for k in 300:
		a.step(0.1)
		b.step(0.1)
	var same := true
	for i in a.agents.size():
		same = same and a.position(i) == b.position(i)
	_check(same, "mingle: the same seed replays the same walks")
	m.player_pos = Vector2(5, 5)
	_check(not m.is_free_spot(Vector2(5.5, 5)) and not m.is_free_spot(Vector2(-16, 0.5)), "mingle: no spot by the player or a doorway")


## The minglers in a crowd: their anchors walk with the walk clip, the standing ones play varied idles and chats
## (not in lockstep), in the recruit kit.
func _test_mingle_crowd() -> void:
	var anchors: Array[Marker3D] = []
	for i in 8:
		var mk := Marker3D.new()
		mk.name = "M%d" % i
		mk.set_meta("role", "mingling_prospect")
		root.add_child(mk)
		anchors.append(mk)
	var crowd := CombineNpcCrowd.new()
	crowd.lod = false
	root.add_child(crowd)
	crowd.populate(anchors)
	_check(crowd.mingle != null and crowd.mingle.agents.size() == 8, "mingle crowd: one mingler per anchor")
	var clips := {}
	var chat := {}
	var walk_ok := true
	var moved := 0.0
	var p0 := anchors[0].position
	var lockstep := true
	for k in 600:
		crowd.step(0.1)
		var standing := {}
		for i in anchors.size():
			var d := crowd.directors()[i]
			if crowd.mingle.is_walking(i):
				walk_ok = walk_ok and d.current_clip() == CombineNpcDirector.WALK_CLIP
			else:
				clips[d.current_clip()] = true
				if crowd.mingle.is_grouped(i) and d.current_clip() in GESTURES:
					chat[d.current_clip()] = true
				standing[d.current_clip()] = true
		if standing.size() >= 2:
			lockstep = false
		for mk in anchors:
			moved = maxf(moved, mk.position.distance_to(p0))
	_check(moved > 1.0, "mingle crowd: anchors move with the walks")
	_check(walk_ok, "mingle crowd: walkers play %s" % CombineNpcDirector.WALK_CLIP)
	_check(clips.size() >= 4 and not lockstep, "mingle crowd: idle/chat clips vary across recruits %s" % [clips.keys()])
	_check(chat.size() >= 2, "mingle crowd: grouped recruits play the gesture pack %s" % [chat.keys()])
	crowd.free()
	for mk in anchors:
		mk.free()

## The mingler's beats: in a group he agrees, disagrees and reacts from the whole gesture pack; alone he only plays
## the solo pool (weight shift, look away, ...), never a chat gesture.
func _test_group_beats() -> void:
	var group_pool := _pool_clips(&"mingling_prospect", "beats")
	var solo_pool := _pool_clips(&"mingling_prospect", "solo_beats")
	var seen := {true: {}, false: {}}
	for grouped in [true, false]:
		for seed_value in 4:
			var s := CombineNpcSchedule.new(&"mingling_prospect", seed_value, _clips)
			s.set_grouped(grouped)
			for frame in 30 * 240:
				var c := s.advance(0.0 if frame == 0 else 1.0 / 30.0)
				if not c.is_empty() and c["beat"]:
					seen[grouped][c["clip"]] = true
	var stray := []
	for c in seen[false]:
		if not c in solo_pool:
			stray.append(c)
	_check(stray.is_empty() and seen[false].has(&"look_away") and seen[false].has(&"weight_shift"),
			"mingle beats: alone, only the solo pool (look away, weight shift) %s %s" % [seen[false].keys(), stray])
	var off_pool: Array = seen[true].keys().filter(func(c): return not c in group_pool)
	var pack: Array = seen[true].keys().filter(func(c): return c in GESTURES)
	_check(off_pool.is_empty() and pack.size() >= 8,
			"mingle beats: in a group, the chat pool with %d gesture-pack clips %s %s" % [pack.size(), pack, off_pool])
	_check(CombineNpcSchedule.clips_of(&"mingling_prospect").has(&"weight_shift"), "mingle: weight shift in the idles")


## Recruits on the concourse benches: they exist (in the recruit kit), sit at seat height, laugh (sit_laugh) one at a
## time per table, and no bench or table sits in a doorway.
func _test_seated() -> void:
	var c := CombineStations.concourse()
	var seated: Array = c["npc"].filter(func(n): return n["role"] == CombineStations.ROLE_SEATED_RECRUIT)
	_check(seated.size() >= 4, "seated recruits on the concourse benches (%d)" % seated.size())
	_check(&"seated_prospect" in CombineNpcCrowd.RECRUIT_ROLES, "seated recruits wear the recruit kit")
	var doors: Array[Vector2] = []
	for s in CombineStations.all():
		for g: Vector2 in [s["entry"], s["exit"]]:
			doors.append(g + CombineStations.inward(g) * CombineMingle.DOOR_IN)
	var bad := []
	for b in CombineStations.seating():
		var r := Rect2(b["pos"].x - b["size"].x * 0.5, b["pos"].z - b["size"].z * 0.5, b["size"].x, b["size"].z)
		for d in doors:
			if Vector2(clampf(d.x, r.position.x, r.end.x), clampf(d.y, r.position.y, r.end.y)).distance_to(d) < CombineMingle.DOOR_R:
				bad.append(b["pos"])
	for n in seated:
		if not CombineMingle.doorway_clear(n["pos"]):
			bad.append(n["pos"])
	_check(bad.is_empty(), "no bench, table or seated recruit inside a doorway radius %s" % [bad])
	var anchors: Array[Marker3D] = []
	for i in 5:
		var mk := Marker3D.new()
		mk.name = "S%d" % i
		mk.set_meta("role", "seated_prospect")
		mk.set_meta("table", "a" if i < 3 else "b")
		root.add_child(mk)
		anchors.append(mk)
	var crowd := CombineNpcCrowd.new()
	crowd.lod = false
	root.add_child(crowd)
	crowd.populate(anchors)
	_check(crowd.tables.size() == 2 and crowd.tables["a"]["members"].size() == 3, "seated recruits grouped by table")
	var laughed := {}
	var trade := true
	var idle_beside := false
	for k in 1200:
		crowd.step(0.1)
		var at := {"a": 0, "b": 0}
		for i in anchors.size():
			var clip := crowd.directors()[i].current_clip()
			if clip == &"sit_laugh":
				laughed[i] = true
				at["a" if i < 3 else "b"] += 1
		trade = trade and at["a"] <= 1 and at["b"] <= 1
		if at["a"] == 1:
			idle_beside = true
	_check(laughed.size() >= 4, "seated recruits play sit_laugh (%d of 5 laughed in 120 s)" % laughed.size())
	_check(trade and idle_beside, "a table trades the laugh: one laughs while the others sit idle")
	var seated_ok := true
	for i in anchors.size():
		seated_ok = seated_ok and crowd.directors()[i].current_clip() in [&"scout_talk_seated", &"scout_write_seated", &"sit_laugh"]
	_check(seated_ok, "seated recruits only play seated clips")
	crowd.free()
	for mk in anchors:
		mk.free()


func _pool_clips(role_id: StringName, key: String) -> Array:
	var out := []
	for e in CombineNpcSchedule.ROLES[role_id].get(key, []):
		for s in e["chain"]:
			for c in (s["c"] if s["c"] is Array else [s["c"]]):
				out.append(StringName(c))
	return out

## The schedule never plays a clip its placement rules out (the FALLBACK idle aside), avoids one a neighbour plays,
## and never plays the same clip twice running from separate picks.
func _test_clip_filters() -> void:
	var banned := ["jog_circle", "pushup_in", "pushup", "pushup_out", "situp_out", "situp", "sit_floor_a",
			"sit_floor_b", "lean_wall_a", "lean_wall_b"]
	var s := CombineNpcSchedule.new(&"warmup_prospect", 3, _clips)
	s.placement = func(c: StringName) -> bool: return not String(c) in banned
	s.taken = func(c: StringName) -> bool: return c == &"jumping_jacks"
	var seen := {}
	for k in 9000:
		var c := s.advance(0.0 if k == 0 else 0.1)
		if not c.is_empty():
			seen[String(c["clip"])] = true
	var played := banned.filter(func(c: String) -> bool: return seen.has(c))
	_check(played.is_empty() and seen.size() >= 3, "filters: placement rules out floor/wall clips %s (played %s)" % [played, seen.keys()])
	_check(not seen.has("jumping_jacks"), "filters: a clip a neighbour plays is skipped while others fit")
	var none := CombineNpcSchedule.new(&"waiting_prospect", 3, _clips)
	none.placement = func(_c: StringName) -> bool: return false
	var only := {}
	for k in 600:
		var c := none.advance(0.0 if k == 0 else 0.1)
		if not c.is_empty():
			only[c["clip"]] = true
	_check(only.keys() == [CombineNpcSchedule.FALLBACK], "filters: nothing fits -> the fallback idle %s" % [only.keys()])
	var repeats := []
	for seed_value in 6:
		var cues := _run_schedule(&"waiting_prospect", seed_value, 400.0)
		for i in range(1, cues.size()):
			if cues[i][0] == cues[i - 1][0]:
				repeats.append("%s@%.0f" % [cues[i][0], cues[i][1]])
	_check(repeats.is_empty(), "filters: no clip twice running %s" % [repeats.slice(0, 4)])


## A walker's stride keeps pace with his ground speed, and the player's unarmed gait is the one nearest his pace.
func _test_walk_rate() -> void:
	var mk := Marker3D.new()
	mk.name = "W"
	mk.set_meta("role", "mingling_prospect")
	root.add_child(mk)
	var m := CombineNpcDirector.for_anchor(mk)
	m.scale = Vector3.ONE * SoldierActor.BODY_SCALE
	var d := m.get_node("NpcDirector") as CombineNpcDirector
	d.manual = true
	d.set_walking(true, 1.4)
	var nat := GltfSoldierModel.stride_speed(m.animation_player().get_animation(CombineNpcDirector.WALK_CLIP),
			m.skeleton()) * m.scale.x
	var rate := m.animation_player().speed_scale
	_check(absf(rate * nat - 1.4) < 0.05, "walk rate: stride %.2f m/s at %.2fx matches 1.4 m/s" % [nat, rate])
	d.set_walking(true, 0.7)
	_check(absf(m.animation_player().speed_scale - rate * 0.5) < 0.05, "walk rate: half the speed, half the rate")
	_check(m.unarmed_gait(1.5) == &"walk_unarmed" and m.unarmed_gait(4.4) != &"walk_unarmed",
			"unarmed gait: walk when slow, a faster gait at the player's 4.4 m/s pace")
	mk.free()


## Two recruits walking head-on through each other's spot pass (or give up and pick again) instead of jamming.
func _test_mingle_unjams() -> void:
	var m := CombineMingle.new(11, 2)
	for i in 2:
		m._leave(i)
	m.agents[0]["pos"] = Vector2(8, 4)
	m.agents[1]["pos"] = Vector2(12, 4)
	m._go(0, Vector2(12.5, 4), -1, -1)
	m._go(1, Vector2(7.5, 4), -1, -1)
	var stuck := 0.0
	var worst := 0.0
	var furthest := 0.0
	var gap := INF
	var last := [m.position(0), m.position(1)]
	for k in 200:
		m.step(0.05)
		var slow := true
		for i in 2:
			slow = slow and m.position(i).distance_to(last[i]) < 0.005 and m.agents[i]["state"] == CombineMingle.State.WALK
			last[i] = m.position(i)
		stuck = stuck + 0.05 if slow else 0.0
		worst = maxf(worst, stuck)
		if k < 100:
			furthest = maxf(furthest, m.position(0).x)
			gap = minf(gap, m.position(0).distance_to(m.position(1)))
	_check(worst <= CombineMingle.STUCK_TIME + 0.1, "mingle: head-on walkers never stand jammed (longest %.2f s)" % worst)
	_check(furthest > 12.0 and gap >= CombineMingle.SEPARATION * 0.9, "mingle: they step round each other and pass (x %.1f, closest %.2f m)" % [furthest, gap])


## The whole facility with NPCs for 20 s: no NPC's bones go into a wall or prop, and no two NPCs stand inside each
## other for more than a second.
func _test_facility_clearance() -> void:
	var f := CombineFacility.create(false, false, true)
	root.add_child(f)
	var crowd := f.npc_crowd()
	crowd.lod = false
	var solids := crowd.obstacles.filter(func(o: AABB) -> bool:
		return o.end.y > CombineNpcCrowd.FLOOR_TOP and o.position.y < CombineNpcCrowd.BODY_TOP).map(
		func(o: AABB) -> AABB: return o.grow(-0.05) if o.size[o.size.min_axis_index()] > 0.12 else o)
	var bones := ["mixamorig_Hips", "mixamorig_Head", "mixamorig_LeftHand", "mixamorig_RightHand",
			"mixamorig_LeftFoot", "mixamorig_RightFoot"]
	var models := crowd.models()
	var dirs := crowd.directors()
	var hits := {}
	var close := {}
	var overlaps := {}
	var dt := 0.1
	for k in 200:
		crowd.step(dt)
		var hips: Array[Vector2] = []
		for i in models.size():
			var m := models[i]
			var skel := m.skeleton()
			var placed: bool = dirs[i].role in CombineNpcCrowd.PLACED_ROLES
			for bn in bones:
				var b := skel.find_bone(bn)
				var p := skel.global_transform * skel.get_bone_global_pose(b).origin
				if bn == bones[0]:
					hips.append(Vector2(p.x, p.z))
				if placed:
					continue
				for o in solids:
					if o.has_point(p):
						hits["%s %s %s" % [dirs[i].role, dirs[i].current_clip(), bn.trim_prefix("mixamorig_")]] = true
		for i in hips.size():
			for j in range(i + 1, hips.size()):
				var key := i * 1000 + j
				close[key] = close.get(key, 0.0) + dt if hips[i].distance_to(hips[j]) < 0.45 else 0.0
				if close[key] > 1.0:
					overlaps["%s/%s" % [dirs[i].role, dirs[j].role]] = true
	_check(hits.is_empty(), "facility: no NPC bone inside a wall or prop %s" % [hits.keys().slice(0, 6)])
	_check(overlaps.is_empty(), "facility: no two NPCs overlap over 1 s %s" % [overlaps.keys().slice(0, 6)])
	f.free()


## The Range RO directs from his spot: once directed, no clip of his role (the goalkeeper-directing loops included,
## pinned in place) carries his hips more than 0.3 m off the anchor, on either soldier scene, at the actor's scale.
func _test_range_officer_holds_his_spot() -> void:
	var was := GltfSoldierModel.base_body
	for base in [false, true]:
		GltfSoldierModel.base_body = base
		var m := GltfSoldierModel.new()
		root.add_child(m)
		CombineNpcDirector.attach(m, &"range_officer", 1)
		var ap := m.animation_player()
		var sk := m.skeleton()
		var hips := sk.find_bone("mixamorig_Hips")
		_check(hips >= 0, "the rig has its hips")
		for c in CombineNpcSchedule.clips_of(&"range_officer"):
			var a := ap.get_animation(c)
			var worst := 0.0
			var t := 0.0
			while t <= a.length:
				ap.play(c)
				ap.seek(t, true)
				var p := sk.get_bone_global_pose(hips).origin * SoldierActor.BODY_SCALE
				worst = maxf(worst, Vector2(p.x, p.z).length())
				t += 0.1
			_check(worst <= 0.3, "RO %s keeps him on his spot (%.2f m%s)" % [c, worst, ", base body" if base else ""])
		m.free()
	GltfSoldierModel.base_body = was
