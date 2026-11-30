## Numeric checks for BroadcastCamera. godot --headless --path . --script res://tools/probe_camera.gd
extends SceneTree

const Cam := preload("res://scripts/ui/franchise/cam/broadcast_camera.gd")
const Scn := preload("res://tools/cam_scenario.gd")
const DT := 1.0 / 60.0
const MAX_NDC_STEP := 0.05     # on-screen movement of the field centre per frame (screen half-widths)
const MAX_NDC_STEP_CUT := 0.09 # same, for cinematic cuts and mode switches (deliberate fast moves)
const MAX_ZOOM_STEP := 0.02    # relative distance change per frame
const MAX_ANGLE_STEP := 0.8    # degrees per frame

var failures := 0

func _init() -> void:
	for aspect in [16.0 / 9.0, 21.0 / 9.0]:
		print("=== aspect %.3f ===" % aspect)
		_run_mode(Cam.Mode.BROADCAST, "broadcast", aspect, true)
		_run_mode(Cam.Mode.TACTICAL, "tactical", aspect, false)
		_run_mode(Cam.Mode.FOLLOW, "follow", aspect, false)
		_run_mode(Cam.Mode.CINEMATIC, "cinematic", aspect, true)
		_run_switching(aspect)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)

func _check(ok: bool, msg: String) -> void:
	print(("  PASS " if ok else "  FAIL ") + msg)
	if not ok:
		failures += 1

func _make(aspect: float) -> Node3D:
	var cam: Node3D = Cam.new()
	cam.aspect_override = aspect
	root.add_child(cam)
	cam.setup(Scn.BOUNDS, Scn.HILL)
	return cam

func _run_mode(m: int, label: String, aspect: float, keep_in_frame: bool) -> void:
	var cam := _make(aspect)
	cam.set_mode(m)
	if m == Cam.Mode.FOLLOW:
		cam.follow(3)
	var t := 0.0
	var worst_ndc := 0.0
	var worst_pos := 0.0
	var worst_ang := 0.0
	var worst_ndc_step := 0.0
	var prev := {}
	var dmin := INF
	var dmax := 0.0
	var first := true
	while t < Scn.DURATION:
		var sl := Scn.soldiers_at(t)
		for ev in Scn.events_between(t - DT, t):
			cam.notify_event(ev[0], ev[1])
		cam.update(DT, sl)
		t += DT
		var st: Dictionary = cam.get_state()
		dmin = minf(dmin, st.distance)
		dmax = maxf(dmax, st.distance)
		if m == Cam.Mode.BROADCAST or m == Cam.Mode.CINEMATIC:
			if not cam.is_cutting():
				for sd in sl:
					if sd.alive:
						for h in [0.0, 1.9]:
							var n: Vector3 = cam.to_ndc(Vector3(sd.pos.x, h, sd.pos.y))
							worst_ndc = maxf(worst_ndc, maxf(absf(n.x), absf(n.y)))
		var fc: Vector3 = cam.to_ndc(Vector3(0, 0, 0))
		if not first:
			worst_pos = maxf(worst_pos, absf(st.distance - prev.distance) / st.distance)
			worst_ang = maxf(worst_ang, absf(st.pitch - prev.pitch) + absf(st.yaw - prev.yaw))
			worst_ndc_step = maxf(worst_ndc_step, Vector2(fc.x, fc.y).distance_to(prev.fc))
		first = false
		prev = {"target": st.target, "distance": st.distance, "pitch": st.pitch, "yaw": st.yaw, "fc": Vector2(fc.x, fc.y)}
	print("[%s] distance %.1f..%.1f  max step pos %.3f m  angle %.3f deg  field-centre ndc step %.4f" % [label, dmin, dmax, worst_pos, worst_ang, worst_ndc_step])
	if m == Cam.Mode.BROADCAST or m == Cam.Mode.CINEMATIC:
		_check(worst_ndc <= 1.0, "all live soldiers inside frustum (worst |ndc| %.3f)" % worst_ndc)
	if m == Cam.Mode.TACTICAL:
		for c in [Vector3(-48, 0, -30), Vector3(48, 0, 30), Vector3(-48, 0, 30), Vector3(48, 0, -30)]:
			var n: Vector3 = cam.to_ndc(c)
			_check(absf(n.x) <= 1.0 and absf(n.y) <= 1.0, "tactical field corner %s in frame (%.2f, %.2f)" % [c, n.x, n.y])
	var lim := MAX_NDC_STEP_CUT if m == Cam.Mode.CINEMATIC else MAX_NDC_STEP
	_check(worst_ndc_step <= lim, "no on-screen jump (%.4f <= %.2f)" % [worst_ndc_step, lim])
	_check(worst_pos <= MAX_ZOOM_STEP or m == Cam.Mode.CINEMATIC, "no zoom jump (%.4f <= %.2f)" % [worst_pos, MAX_ZOOM_STEP])
	_check(worst_ang <= MAX_ANGLE_STEP, "no angle jump (%.3f <= %.2f)" % [worst_ang, MAX_ANGLE_STEP])
	if m == Cam.Mode.CINEMATIC:
		_check(cam.cuts_started >= 2 and cam.cuts_started <= 5, "cinematic cuts respect cooldown (%d cuts for 7 events)" % cam.cuts_started)
	cam.queue_free()

## Cycle through all modes every 6 s and check there is no jump.
func _run_switching(aspect: float) -> void:
	var cam := _make(aspect)
	var order := [Cam.Mode.BROADCAST, Cam.Mode.TACTICAL, Cam.Mode.FOLLOW, Cam.Mode.BROADCAST, Cam.Mode.CINEMATIC]
	var t := 0.0
	var prev: Dictionary = {}
	var worst := 0.0
	var worst_ang := 0.0
	var pfc := Vector2.ZERO
	while t < 30.0:
		var idx := int(t / 6.0)
		var m: int = order[idx]
		if cam.mode != m:
			if m == Cam.Mode.FOLLOW:
				cam.follow(3)
			else:
				cam.set_mode(m)
		var sl := Scn.soldiers_at(t + 18.0)
		cam.update(DT, sl)
		t += DT
		var st: Dictionary = cam.get_state()
		var fc: Vector3 = cam.to_ndc(Vector3.ZERO)
		if not prev.is_empty():
			worst = maxf(worst, Vector2(fc.x, fc.y).distance_to(pfc))
			worst_ang = maxf(worst_ang, absf(st.pitch - prev.pitch) + absf(st.yaw - prev.yaw))
		prev = st
		pfc = Vector2(fc.x, fc.y)
	print("[mode switching] max on-screen step %.4f, angle %.3f deg" % [worst, worst_ang])
	_check(worst <= MAX_NDC_STEP_CUT and worst_ang <= MAX_ANGLE_STEP, "smooth mode transitions")
	cam.queue_free()
