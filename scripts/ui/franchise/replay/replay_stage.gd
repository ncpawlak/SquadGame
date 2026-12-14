class_name ReplayStage
extends Node3D
## The 3D side of the round replay (see BroadcastReplay for the overlay): plays recorded ticks back through the match's own
## SoldierActors and runs a small camera director over them. Read-only on the engine (it only sees recorded snapshots).
##
## Playback: the soldiers' own _process is switched off and driven here with replay-scaled time, so interpolation,
## animation, hits and tracers all slow down together in slow motion. Each recorded tick is pushed at its original
## 0.5 s cadence, and its events (shots, kills) go out through `tick_pushed` so the viewer can run the same effects.
##
## The soldiers' animation players are driven too (SoldierModel.set_driven), so the glTF soldiers' clips (the shooter's
## rifle, the victim's hit and his death fall) play at the replay's rate: slow motion slows the death down with
## everything else. Kills and headshots are announced to the actors from the recorded events exactly as the live viewer
## does, so the victim falls the way he fell live. Soldiers not in the clip (a substitute who came on later) are hidden.
##
## Kill cam (a play with a victim), relative to the key kill at time kt (seconds into the clip):
##   WIDE    start .. kt-2.0     high, wide, slowly closing on the pair
##   OTS     kt-2.0 .. kt+0.05   over the shooter's shoulder down his line of fire, slowing to 0.25x into the shot
##   VICTIM  kt+0.05 .. kt+1.5   cut to a close-up of the victim going down, still in slow motion
##   PULL    kt+1.5 .. end       pull back and up to a wide frame
## When no over-the-shoulder position sees the victim past the props, the arc shots stand in for it (TRACK until kt-0.7,
## then PUSH, a dolly in on the kill); when no close-up position sees him, the push-in carries on through the fall.
## A hill capture (no victim) keeps WIDE / TRACK (kt-2.0) / PUSH (kt-0.7) / PULL (kt+0.9).
## Reduced animations: no shake, no slow-motion ramp (a steady 0.6x), hard cuts between fixed shots.

signal tick_pushed(events: Array, n: int)
signal impact(n: int)

const TICK_S := 0.5
const SLOW := 0.25
const SLOW_REDUCED := 0.6
const T_TRACK := -2.0
const T_PUSH := -0.7
const T_PULL := 0.9
const T_VICTIM := 0.05
const T_KC_PULL := 1.5
const KC_HOLD := 0.1        # the kill cam stays slow this much longer (the victim's fall)
const SHAKE_TIME := 0.7

var cam: Camera3D
var reduced := false
var clip: Dictionary = {}
var ticks: Array = []
var rt := 0.0               # seconds into the clip (replay time)
var rate := 1.0
var duration := 0.0
var key_time := 0.0
var shake_age := 99.0       # real seconds since the impact
var flash := 0.0
var shot := &"wide"
var done := false

var _actors := {}
var _idx := 0
var _real := 0.0
var _kpos := Vector3.ZERO
var _vpos := Vector3.ZERO
var _p_pos := Vector3.ZERO
var _p_look := Vector3.ZERO
var _p_fov := 40.0
var _fresh := true
var _solids: Array = []     # the arena's prop boxes (ReplayShots)
var _rig: Dictionary = {}   # the chosen shot position (ReplayShots.choose)
var _rig_ok := false
var _rig_t := 0.0           # real seconds since the rig was chosen (slow orbit)
var _rig_cool := 0.0
var _side := 0
var rechooses := 0          # how many times a blocked shot was re-picked (tests)
var killcam := false        # a kill play: over the shoulder, then the victim close-up
var shots_seen: Array = []  # every shot name the clip has cut to, in order (tests)
var _ots: Dictionary = {}   # ReplayShots.choose_ots
var _ots_ok := false
var _vic: Dictionary = {}   # ReplayShots.choose_victim
var _vic_ok := false
var _pull_from: Dictionary = {}   # the camera pose the pull-back starts from
var _hidden: Array = []     # actors not in this clip (hidden until end)


func _init() -> void:
	cam = Camera3D.new()
	cam.near = 0.3
	cam.far = 700.0
	add_child(cam)


## `ticks` with every soldier killed in a tick but already alive again in its snapshot (a team-deathmatch respawn, which
## the engine does in the same tick) kept dead where he fell, unarmed, for the rest of the clip: the replay shows the
## kill, not the respawn. Touched ticks and snapshots are copies; the recorder's are left alone.
static func pin_respawned(src: Array) -> Array:
	var out := src.duplicate()
	var pinned := {}   # id -> his snapshot from the tick before he died
	for i in out.size():
		var tk: Dictionary = out[i]
		for e: Dictionary in tk["events"]:
			if e["t"] != "kill" or i == 0:
				continue
			for s: Dictionary in tk["snaps"]:
				if int(s["id"]) == int(e["victim"]) and bool(s["alive"]):
					for s0: Dictionary in (out[i - 1] as Dictionary)["snaps"]:
						if int(s0["id"]) == int(e["victim"]):
							pinned[int(e["victim"])] = s0
		if pinned.is_empty():
			continue
		var snaps: Array = []
		for s: Dictionary in tk["snaps"]:
			var was: Variant = pinned.get(int(s["id"]))
			if was == null:
				snaps.append(s)
				continue
			var d: Dictionary = (was as Dictionary).duplicate()
			d["alive"] = false
			d["hp"] = 0.0
			d["prev_pos"] = d["pos"]
			d["firing"] = false
			d["hit_recently"] = false
			d["target_pos"] = Vector2.INF
			d["threat_pos"] = Vector2.INF
			d["called"] = false
			snaps.append(d)
		var t2 := tk.duplicate()
		t2["snaps"] = snaps
		out[i] = t2
	return out

## `actors`: soldier id -> SoldierActor (the live ones; their processing is taken over until `end`).
func begin(p_clip: Dictionary, p_ticks: Array, actors: Dictionary, reduced_motion: bool, arena: ArenaMap = null) -> void:
	_solids = ReplayShots.solids(arena)
	_rig_ok = false
	clip = p_clip
	ticks = pin_respawned(p_ticks)
	_actors = actors
	reduced = reduced_motion
	killcam = int(clip.get("victim", -1)) >= 0
	_ots = {}
	_ots_ok = false
	_vic = {}
	_vic_ok = false
	_pull_from = {}
	shots_seen = []
	shot = &"wide"
	# The sim stops on the deciding kill, so a clip can end right at it: hold the last frame (everyone standing where they
	# are, nothing firing) so the push-in and pull-back have their 2 s of tail (the kill cam's longer fall, one more).
	var key_idx := maxi(int(clip["key_n"]) - int(ticks[0]["n"]), 0)
	var want := key_idx + 1 + BestPlay.TAIL_TICKS + (1 if killcam else 0)
	while ticks.size() < want:
		var last: Dictionary = ticks[ticks.size() - 1]
		var held: Array = []
		for s: Dictionary in last["snaps"]:
			var d := s.duplicate()
			d["prev_pos"] = s["pos"]
			d["firing"] = false
			d["hit_recently"] = false
			held.append(d)
		ticks.append({"n": int(last["n"]) + 1, "snaps": held, "events": []})
	duration = ticks.size() * TICK_S
	key_time = float(key_idx) * TICK_S
	rt = 0.0
	_idx = 0
	shake_age = 99.0
	flash = 0.0
	done = false
	_fresh = true
	var present := {}
	for sn: Dictionary in ticks[0]["snaps"]:
		present[int(sn["id"])] = true
	_hidden = []
	for id in actors:
		var a: SoldierActor = actors[id]
		a.set_process(false)
		a.celebrating = false
		a.show_nameplate = false   # floating callsigns pile up in close shots
		a.set_playback_speed(1.0)
		a.set_driven(true)
		if not present.has(id) and a.visible:
			a.visible = false
			_hidden.append(a)
	_push_tick(0, true)
	_idx = 1
	for a: SoldierActor in actors.values():
		a._process(0.0)
	_update_cam(0.0)
	cam.current = true


## Hands the soldiers back to the scene tree (the viewer restores their live state afterwards).
func end() -> void:
	for a: SoldierActor in _actors.values():
		if is_instance_valid(a):
			a.set_process(true)
			a.show_nameplate = true
			a.set_driven(false)
	for a: SoldierActor in _hidden:
		if is_instance_valid(a):
			a.visible = true
	_hidden = []
	_actors = {}
	done = true


## Replay speed at clip time `t`: 1x, easing down to SLOW around the key kill and back; `hold` keeps it slow that much
## longer after the kill (the kill cam's victim close-up).
static func rate_at(t: float, kt: float, reduced_motion := false, hold := 0.0) -> float:
	if reduced_motion:
		return SLOW_REDUCED
	var i := smoothstep(kt - 1.2, kt - 0.5, t)
	var o := smoothstep(kt + 0.5 + hold, kt + 1.2 + hold, t)
	return lerpf(1.0, SLOW, i * (1.0 - o))


func progress() -> float:
	return clampf(rt / maxf(duration, 0.01), 0.0, 1.0)


func key_progress() -> float:
	return clampf(key_time / maxf(duration, 0.01), 0.0, 1.0)


func shake_amount() -> float:
	if reduced or shake_age > SHAKE_TIME:
		return 0.0
	return exp(-shake_age * 5.5) * (1.0 - shake_age / SHAKE_TIME)


## Advance by `dt` real seconds (not called while paused).
func update(dt: float) -> void:
	if done:
		return
	_real += dt
	rate = rate_at(rt, key_time, reduced, KC_HOLD if killcam else 0.0)
	rt += dt * rate
	while _idx < ticks.size() and rt >= float(_idx) * TICK_S:
		_push_tick(_idx, false)
		_idx += 1
	var sdt := dt * rate
	for a: SoldierActor in _actors.values():
		a._process(sdt)
	shake_age += dt
	flash = maxf(flash - dt * 4.0, 0.0)
	_update_cam(dt)
	if rt >= duration:
		done = true


func _push_tick(i: int, snap: bool) -> void:
	var tk: Dictionary = ticks[i]
	var evs: Array = tk["events"]
	if not snap:
		_announce(tk)
	for s: Dictionary in tk["snaps"]:
		var a: SoldierActor = _actors.get(int(s["id"]))
		if a == null:
			continue
		if snap:
			# Quietly: no spawn pop, no flinch; the dead lie where they fell rather than falling again.
			var d: Dictionary = s.duplicate()
			d["firing"] = false
			d["hit_recently"] = false
			a.restore_snapshot(d, a.death_info())
		else:
			a.push_snapshot(s)
	for e: Dictionary in evs:
		if e["t"] == "kill" and int(tk["n"]) == int(clip["key_n"]) and int(e["victim"]) == int(clip["victim"]):
			_impact()
		elif e["t"] == "hill" and int(tk["n"]) == int(clip["key_n"]) and int(clip["victim"]) < 0:
			_impact()
	if not snap:
		tick_pushed.emit(evs, int(tk["n"]))


## The tick's kills and head hits, told to the actors before its snapshots (as the live viewer does), so each victim
## falls the way the shot came in and a head hit snaps the head back.
func _announce(tk: Dictionary) -> void:
	var pos := {}
	for s: Dictionary in tk["snaps"]:
		pos[int(s["id"])] = s["pos"]
	for e: Dictionary in tk["events"]:
		match e["t"]:
			"kill":
				var a: SoldierActor = _actors.get(int(e["victim"]))
				var kp: Variant = pos.get(int(e.get("killer", -1)))
				if a != null and kp != null:
					a.notify_kill(kp, bool(e.get("headshot", false)))
			"shot":
				if e.get("result", "") == "HEADSHOT":
					var a2: SoldierActor = _actors.get(int(e.get("target", -1)))
					if a2 != null:
						a2.notify_headshot()


func _impact() -> void:
	shake_age = 0.0
	if not reduced:
		flash = 1.0
	impact.emit(int(clip["key_n"]))


# --- camera director -------------------------------------------------------------------------------------

func _update_cam(dt: float) -> void:
	var ka: SoldierActor = _actors.get(int(clip["killer"]))
	var va: SoldierActor = _actors.get(int(clip["victim"]))
	if ka != null:
		_kpos = ka.position
	var focus: Vector2 = clip["focus"]
	_vpos = va.position if va != null else Vector3(focus.x, 0.0, focus.y)
	var t := rt
	var s: StringName = _killcam_shot(t, dt) if killcam else _arc_shot(t)
	if s != shot or _fresh:
		if s == &"pull" and shot != &"pull" and killcam:
			_pull_from = {"pos": _p_pos, "look": _p_look, "fov": _p_fov}
		shot = s
		_fresh = true
		if shots_seen.is_empty() or shots_seen[shots_seen.size() - 1] != s:
			shots_seen.append(s)
	_plates()
	if s in [&"track", &"push"]:
		_rig_cool = maxf(_rig_cool - dt, 0.0)
		_rig_t += dt
		if not _rig_ok:
			_pick()
		elif _rig_cool <= 0.0 and not _rig_valid(_rig_pos(_push_u(t), _orbit())):
			_pick()   # blocked: cut to the next best position
	var pose := _pose(s, t)
	var pos: Vector3 = pose["pos"]
	var look: Vector3 = pose["look"]
	var fov: float = pose["fov"]
	if _fresh or reduced:
		_p_pos = pos
		_p_look = look
		_p_fov = fov
		_fresh = false
	else:
		var k := 1.0 - exp(-12.0 * dt)
		_p_pos = _p_pos.lerp(pos, k)
		_p_look = _p_look.lerp(look, k)
		_p_fov = lerpf(_p_fov, fov, k)
	pos = _p_pos
	pos.y = maxf(pos.y, 1.0)
	cam.global_position = pos
	cam.look_at(_p_look, Vector3.UP)
	cam.fov = _p_fov
	var sh := shake_amount()
	if sh > 0.0:
		var q := _real * 61.0
		cam.global_position += Vector3(sin(q * 1.3), sin(q * 1.7 + 1.0), sin(q * 1.1 + 2.0)) * 0.14 * sh
		cam.rotate_object_local(Vector3.RIGHT, sin(q * 1.9) * 0.022 * sh)
		cam.rotate_object_local(Vector3.UP, sin(q * 1.5 + 0.7) * 0.022 * sh)
		cam.rotate_object_local(Vector3.FORWARD, sin(q * 1.2 + 1.9) * 0.03 * sh)
		cam.fov = _p_fov - 3.0 * sh


## Only the featured player's nameplate (and the victim's around the kill) stays on: stacked callsigns are unreadable.
## Over the shooter's shoulder his own plate would sit in front of the lens, so it goes; the close-up shows only the victim's.
func _plates() -> void:
	var kid := int(clip["killer"])
	var vid := int(clip["victim"])
	var near_kill := rt >= key_time - 0.6 and rt <= key_time + (T_KC_PULL + 0.1 if killcam else 1.6)
	var close := shot in [&"ots", &"victim"]
	for id in _actors:
		var on: bool = (id == kid and not close) or (id == vid and near_kill)
		(_actors[id] as SoldierActor).show_nameplate = on


## The shot of the arc director (hill plays) at clip time `t`.
func _arc_shot(t: float) -> StringName:
	if t >= key_time + T_PULL:
		return &"pull"
	if t >= key_time + T_PUSH:
		return &"push"
	if t >= key_time + T_TRACK:
		return &"track"
	return &"wide"


## The kill cam's shot at clip time `t`: picks (and re-picks, when it gets blocked) the over-the-shoulder and close-up
## positions, and falls back to the arc shots when no position sees the victim.
func _killcam_shot(t: float, dt: float) -> StringName:
	if t >= key_time + T_KC_PULL:
		return &"pull"
	if t >= key_time + T_VICTIM:
		if _vic.is_empty():
			_vic = ReplayShots.choose_victim(_kc_solids(), _kpos, _vpos, int(_ots.get("side", 1)))
			_vic_ok = bool(_vic["ok"])
		return &"victim" if _vic_ok else &"push"
	if t >= key_time + T_TRACK:
		_rig_cool = maxf(_rig_cool - dt, 0.0)
		if _ots.is_empty():
			_ots = ReplayShots.choose_ots(_kc_solids(), _kpos, _vpos)
			_ots_ok = bool(_ots["ok"])
			_rig_cool = 0.4
		elif not _ots_ok and _rig_cool <= 0.0:
			# the pair moves through the lead-up: a blocked shoulder can clear a moment later
			_rig_cool = 0.4
			var retry := ReplayShots.choose_ots(_kc_solids(), _kpos, _vpos)
			if retry["ok"]:
				_ots = retry
				_ots_ok = true
				_fresh = true
		elif _ots_ok and _rig_cool <= 0.0 and not ReplayShots.ots_still_valid(_kc_solids(), _kpos, _vpos, _ots):
			var again := ReplayShots.choose_ots(_kc_solids(), _kpos, _vpos, int(_ots["side"]))
			rechooses += 1
			_rig_cool = 0.4
			_ots_ok = bool(again["ok"])
			if _ots_ok:
				_ots = again
				_fresh = true   # cut to the new shoulder
		if _ots_ok:
			return &"ots"
		return &"push" if t >= key_time + T_PUSH else &"track"
	return &"wide"


## Props plus everyone else still standing (a 0.6 m post 1.9 m tall: camera_clear then keeps even the 2.35 m
## over-the-shoulder camera out of him), so a kill-cam camera never sits inside a team-mate or loses the victim behind one.
func _kc_solids() -> Array:
	var out := _solids.duplicate()
	var kid := int(clip["killer"])
	var vid := int(clip["victim"])
	for id in _actors:
		var a: SoldierActor = _actors[id]
		if id == kid or id == vid or not a.visible or not a.death_info().is_empty():
			continue
		out.append({"rect": Rect2(a.position.x - 0.3, a.position.z - 0.3, 0.6, 0.6), "h": 1.9})
	return out


func _aspect() -> float:
	if is_inside_tree():
		var sz := get_viewport().get_visible_rect().size
		if sz.y > 0.0:
			return sz.x / sz.y
	return 16.0 / 9.0


## Chooses the shot position for the track and push-in (and again whenever it gets blocked).
func _pick() -> void:
	var prev := _side
	_rig = ReplayShots.choose(_solids, _kpos, _vpos, {"bounds": Rect2(-48, -30, 96, 60), "aspect": _aspect(), "prefer_side": prev})
	_rig_ok = true
	_rig_t = 0.0
	_rig_cool = 0.4
	_side = int(_rig["side"])
	if prev != 0 or shot == &"push":
		rechooses += 1
	_fresh = true


## 0 on the track shot, 0..1 through the push-in.
func _push_u(t: float) -> float:
	if t < key_time + T_PUSH:
		return 0.0
	if reduced:
		return 1.0
	return _ease(clampf((t - (key_time + T_PUSH)) / (T_PULL - T_PUSH), 0.0, 1.0))


## Slow orbit around the pair (radians), off in reduced motion.
func _orbit() -> float:
	return 0.0 if reduced else float(_rig.get("side", 1)) * deg_to_rad(3.0) * _rig_t


func _rig_pos(u: float, orbit: float) -> Vector3:
	var off: Vector2 = (_rig["off"] as Vector2).rotated(orbit)
	var scale := lerpf(1.0, ReplayShots.PUSH_END_SCALE, u)
	var h := lerpf(float(_rig["h"]), ReplayShots.PUSH_END_HEIGHT, u)
	return ReplayShots.place(_kpos, _vpos, _rig["anchor"], off, scale, h)


func _rig_valid(p: Vector3) -> bool:
	if not ReplayShots.camera_clear(_solids, p):
		return false
	return not ReplayShots.blocked(_solids, p, _kpos + Vector3(0, ReplayShots.CHEST, 0)) 		and not ReplayShots.blocked(_solids, p, _vpos + Vector3(0, ReplayShots.CHEST, 0))


## Camera pose of shot `s` at clip time `t`: {pos, look, fov}.
func _pose(s: StringName, t: float) -> Dictionary:
	var d := _vpos - _kpos
	d.y = 0.0
	d = d.normalized() if d.length() >= 0.5 else Vector3(0, 0, 1)
	var mid := (_kpos + _vpos) * 0.5
	var span := maxf(_kpos.distance_to(_vpos), 6.0)
	match s:
		&"wide":
			var u := 0.0 if reduced else clampf(t / maxf(key_time + T_TRACK, 0.5), 0.0, 1.0)
			var back := lerpf(1.0, 0.8, u)
			return {"pos": mid + Vector3(0, 22.0 + span * 0.15, -(28.0 + span * 0.2)) * back, "look": mid + Vector3(0, 1.0, 0), "fov": lerpf(40.0, 36.0, u)}
		&"track", &"push":
			var u2 := _push_u(t)
			return {"pos": _rig_pos(u2, _orbit()), "look": ReplayShots.aim(_kpos, _vpos, u2), "fov": ReplayShots.fov_for(_kpos, _vpos, u2)}
		&"ots":
			var u5 := 1.0 if reduced else smoothstep(key_time - 0.6, key_time, t)
			var dist := Vector2(_vpos.x - _kpos.x, _vpos.z - _kpos.z).length()
			return {"pos": ReplayShots.over_shoulder(_kpos, _vpos, int(_ots["side"]), float(_ots["back"])), "look": ReplayShots.ots_look(_vpos), "fov": ReplayShots.fov_ots(dist, u5)}
		&"victim":
			var u6 := 1.0 if reduced else _ease(clampf((t - (key_time + T_VICTIM)) / (T_KC_PULL - T_VICTIM), 0.0, 1.0))
			var look6 := ReplayShots.victim_look(_vpos)
			var p6: Vector3 = _vic["pos"]
			var off6 := Vector2(p6.x - _vpos.x, p6.z - _vpos.z)
			if off6.length() < ReplayShots.VICTIM_MIN_R:
				# he ran (or fell) toward the lens after the cut: keep him whole in frame
				off6 = (off6 if off6.length() > 0.01 else Vector2(0, 1)).normalized() * ReplayShots.VICTIM_MIN_R
				p6 = Vector3(_vpos.x + off6.x, p6.y, _vpos.z + off6.y)
			return {"pos": p6, "look": look6, "fov": ReplayShots.VICTIM_FOV - 4.0 * u6}
		_:
			var t_pull := key_time + (T_KC_PULL if killcam else T_PULL)
			var u4 := 1.0 if reduced else _ease(clampf((t - t_pull) / maxf(duration - t_pull, 0.5), 0.0, 1.0))
			var close := _rig_pos(1.0, _orbit()) if _rig_ok else _vpos + Vector3(0, 3.0, 0) - d * 6.0
			var close_look := ReplayShots.aim(_kpos, _vpos, 1.0)
			var close_fov := ReplayShots.fov_for(_kpos, _vpos, 1.0)
			if killcam and not _pull_from.is_empty():
				close = _pull_from["pos"]
				close_look = _pull_from["look"]
				close_fov = _pull_from["fov"]
			var side := float(_rig.get("side", 1)) if _rig_ok else float(_ots.get("side", 1))
			var high := mid + Vector3(0, 14.0 + span * 0.2, 0) + (-d).rotated(Vector3.UP, side * deg_to_rad(65.0)) * (12.0 + span * 0.35)
			return {"pos": close.lerp(high, u4), "look": close_look.lerp(mid + Vector3(0, 0.8, 0), u4), "fov": lerpf(close_fov, 40.0, u4)}


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)
