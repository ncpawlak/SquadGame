## Procedural low-poly soldier: helmet, goggles, plate-carrier vest with a separate chest harness, backpack, gloved arms,
## knee pads, boots and a scoped rifle with a magazine that really gets swapped. Built from a few rigid mesh parts
## (soldier_parts.gd) on a small skeleton; arms and legs are solved with two-bone IK so the hands stay on the rifle
## grips, the stock sits in the shoulder and the boots stay planted whatever the crouch, lean or stride.
## Pose parameters (crouch, lean, rifle, ...) describe each state; the live pose chases them (the cross-fade).
## Deaths are authored (stagger, knees buckle, a fall that depends on where the bullet came from, rifle tossed, settle,
## dissolve) and, on the High tier, hand over to a physics ragdoll (soldier_ragdoll.gd) after the stagger.
## Model faces -Z; origin at the feet.
class_name PlaceholderSoldierModel
extends SoldierModel

## Pose parameters per state. Missing keys take DEFAULTS, so every state chases a full set (no leftovers).
## crouch: 0 standing .. 1 low; lean: forward tilt; side: lean out (see set_hint); rifle: 0 low carry, 1 shouldered,
## 2 overhead, -0.2 reload; stride: gait amplitude; step: half stride length; lift: foot lift; freq: steps per second
## (a cycle is two steps); bob: vertical bounce; free: the left hand leaves the rifle and pumps (sprint); hop: cheering.
const DEFAULTS := {"crouch": 0.0, "lean": 0.0, "side": 0.0, "rifle": 0.2, "fall": 0.0, "hop": 0.0, "stride": 0.0,
	"step": 0.0, "lift": 0.0, "freq": 1.4, "bob": 0.0, "free": 0.0}
const POSES := {
	&"idle": {"rifle": 0.2},
	&"walk": {"crouch": 0.05, "lean": 0.07, "rifle": 0.35, "stride": 1.0, "step": 0.21, "lift": 0.09, "freq": 1.15, "bob": 0.03},
	&"run": {"crouch": 0.1, "lean": 0.22, "rifle": 0.45, "stride": 1.0, "step": 0.34, "lift": 0.18, "freq": 1.55, "bob": 0.06},
	&"sprint": {"crouch": 0.16, "lean": 0.42, "rifle": 0.0, "stride": 1.0, "step": 0.47, "lift": 0.28, "freq": 2.0, "bob": 0.1, "free": 1.0},
	&"aim": {"lean": 0.05, "rifle": 1.0},
	&"crouch": {"crouch": 0.8, "lean": 0.16, "rifle": 0.35},
	&"peek": {"crouch": 0.4, "lean": 0.05, "side": 1.0, "rifle": 1.0},
	&"reload": {"crouch": 0.15, "lean": 0.1, "rifle": -0.2},
	&"hit": {"crouch": 0.2, "lean": -0.45, "rifle": 0.0},
	&"death": {"rifle": 0.2},
	&"celebrate": {"lean": -0.05, "rifle": 2.0, "hop": 1.0},
}

const SHADER := preload("res://scripts/ui/franchise/chars/soldier_kit.gdshader")
const RAGDOLL := preload("res://scripts/ui/franchise/chars/soldier_ragdoll.gd")
const BASE_Y := 0.92            # hip height of a standing soldier
const RELOAD_PERIOD := 1.7      # seconds for one full magazine swap while the reload state lasts
# Rifle pose keys in body space: low ready (w = 0) and shouldered (w = 1): position and pitch (positive tips the muzzle up).
const RIFLE_LOW := Vector3(0.17, 0.5, -0.3)
const RIFLE_UP := Vector3(0.19, 0.74, -0.3)
const RIFLE_SPRINT := Vector3(0.15, 0.42, -0.2)  # carried low on the right hip, muzzle down and forward
const GRIP_R := Vector3(0.0, -0.1, 0.045)       # pistol grip centre in rifle space
const GRIP_L := Vector3(0.0, -0.1, -0.26)       # foregrip hold point (the grip hangs under the handguard)
const MAG_WELL := Vector3(0.0, -0.05, -0.02)    # magazine top in rifle space
const POUCH := Vector3(-0.02, 0.3, -0.26)       # magazine pouch on the vest front, body space
# Death timeline (seconds): authored fall, then lying, then the dissolve before the soldier is respawned or the next round.
const DEATH_FADE_AT := 3.4
const DEATH_FADE_S := 0.7

var _target: Dictionary = DEFAULTS.merged(POSES[&"idle"], true)
var _pose: Dictionary = _target.duplicate()
var _rate := 8.0
var _state: StringName = IDLE
var _firing := false
var _speed := 0.0
var _phase := 0.0
var _t := 0.0
var _state_t := 0.0
var _recoil := 0.0
var _rw := 0.0                 # reload weight, eases in and out so the rifle never pops
var _mat := ShaderMaterial.new()
var _boot_base := Color(0.12, 0.12, 0.14)   # boots wear the trim colour; weather tints blend from it
var _ground := &""
var _ground_amt := 0.0     # 0..1, eased toward its target
var _ground_goal := 0.0
var _dark_col := Color(0.2, 0.2, 0.22)
var _low := false
var _parts: Array = []   # [MeshInstance3D, part name, side]
# context from set_hint
var _lean_side := -1.0
var _over := false
var _mv := Vector2(0, -1)      # movement direction in the model's frame (x right, y back), smoothed
var _mv_raw := Vector2(0, -1)
var _aim := Vector3.ZERO
var _engaged := false          # an enemy is being aimed at: rifle up, no free arm
var _head_yaw := 0.0
var _aim_yaw := 0.0
var _aim_pitch := 0.0
# death
var _dying := false
var _dt := 0.0
var _d_dir := Vector2(0, 1)    # direction the killing bullet travelled (x right, y back): a front hit is (0, 1)
var _d_head := false
var _d_ragdoll := false
var _released := false
var _rf := Transform3D.IDENTITY   # the rifle once it has left the hands, in model space
var _rf_v := Vector3.ZERO
var _rf_w := Vector3.ZERO
var _rf_landed := false
var _ragdoll: Node3D
var _fade := 1.0

var _body: Node3D       # pivots at the hips; crouch, lean, fall act here
var _torso: MeshInstance3D
var _head: Node3D       # child 1 of the body; pivots at the neck
var _legs: Array[Node3D] = []     # thigh pivots at the hips (left, right)
var _knees: Array[Node3D] = []    # shin pivots
var _boots: Array[Node3D] = []    # boot pivots at the ankles
var _arms: Array[Node3D] = []     # shoulder pivots (left -X, right +X); child 1 the elbow, child 2 the hand marker
var _elbows: Array[Node3D] = []
var _rifle: Node3D      # pivot at the middle of the receiver
var _mag: MeshInstance3D
var _muzzle: Marker3D


func _init() -> void:
	_mat.shader = SHADER
	_mat.set_shader_parameter("leg_col", _dark_col)
	_mat.set_shader_parameter("boot_col", _boot_base)
	_build()


func _part(parent: Node3D, part: String, pos := Vector3.ZERO, side := 1) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = SoldierParts.mesh(part, 1 if _low else 0, side)
	m.material_override = _mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	_parts.append([m, part, side])
	return m


func _build() -> void:
	_body = Node3D.new()
	_body.position = Vector3(0, BASE_Y, 0)
	add_child(_body)
	_torso = _part(_body, "body")                         # child 0
	_head = Node3D.new()                                  # child 1: the head, turns about the neck
	_head.position = SoldierParts.NECK
	_body.add_child(_head)
	_part(_head, "head", -SoldierParts.NECK)
	for sx in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(SoldierParts.SHOULDER.x * sx, SoldierParts.SHOULDER.y, 0)
		_body.add_child(shoulder)
		_part(shoulder, "arm_up")                         # child 0
		var elbow := Node3D.new()                         # child 1
		elbow.position = Vector3(0, -SoldierParts.UPPER, 0)
		shoulder.add_child(elbow)
		_part(elbow, "forearm")
		var hand := Marker3D.new()                        # child 2: follows the glove (set in _apply_pose)
		shoulder.add_child(hand)
		_arms.append(shoulder)
		_elbows.append(elbow)
	for sx in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(SoldierParts.HIP_X * sx, SoldierParts.HIP_Y, 0)
		_body.add_child(hip)
		_part(hip, "thigh", Vector3.ZERO, int(sx))
		var knee := Node3D.new()
		knee.position = Vector3(0, -SoldierParts.THIGH, 0)
		hip.add_child(knee)
		_part(knee, "shin", Vector3.ZERO, int(sx))
		var boot := Node3D.new()
		boot.position = Vector3(0, -SoldierParts.SHIN, 0)
		knee.add_child(boot)
		_part(boot, "boot", Vector3.ZERO, int(sx))
		_legs.append(hip)
		_knees.append(knee)
		_boots.append(boot)
	_rifle = Node3D.new()
	_rifle.position = RIFLE_LOW
	_body.add_child(_rifle)
	_part(_rifle, "rifle")
	_muzzle = Marker3D.new()
	_muzzle.position = Vector3(0, 0, -0.7)
	_rifle.add_child(_muzzle)
	_mag = _part(_body, "mag")
	_apply_pose()


func head_height() -> float:
	return 1.85 - 0.9 * float(_pose["crouch"]) * 0.45


func set_outfit(main: Color, trim: Color, base := Color(0, 0, 0, 0)) -> void:
	set_team_color(main)
	if base.a > 0.0:
		_dark_col = base
	_mat.set_shader_parameter("base_col", _dark_col)
	_mat.set_shader_parameter("trim_col", trim)
	_boot_base = trim
	_tint_legs()


func set_team_color(color: Color) -> void:
	_mat.set_shader_parameter("main_col", color)
	_mat.set_shader_parameter("vest_col", color.darkened(0.28))
	_dark_col = color.darkened(0.5)


func set_state(state: StringName, firing: bool, speed: float, blend: float) -> void:
	if state != _state:
		if _state == DEATH and state != DEATH:
			_reset_death()
		_state = state
		_state_t = 0.0
		if state == DEATH and not _dying:
			begin_death(Vector2(0, 1), false)
		_retarget()
		_rate = 1.0 / maxf(blend, 0.02) * 2.2
	_firing = firing
	_speed = speed


func set_hint(h: Dictionary) -> void:
	if h.has("lean_side"):
		var ls := float(h["lean_side"])
		if ls != 0.0:
			_lean_side = signf(ls)
	var over := bool(h.get("over", _over))
	var changed := over != _over
	_over = over
	if h.has("move"):
		var m: Vector2 = h["move"]
		if m.length() > 0.05:
			_mv_raw = _mv_raw.lerp(m.normalized(), 0.25)
			_mv = _mv_raw.normalized() if _mv_raw.length() > 0.2 else m.normalized()
	_aim = h.get("aim", Vector3.ZERO)
	var eng := bool(h.get("engaged", false))
	if eng != _engaged:
		_engaged = eng
		changed = true
	if changed:
		_retarget()


func kick() -> void:
	_recoil = 1.0


## See SoldierModel.begin_death. Starts the authored fall (and, on the High tier, the ragdoll after the stagger).
func begin_death(shot_local: Vector2, headshot: bool, ragdoll := false) -> void:
	_dying = true
	_dt = 0.0
	_d_dir = shot_local.normalized() if shot_local.length() > 0.01 else Vector2(0, 1)
	_d_head = headshot
	_d_ragdoll = ragdoll
	_released = false
	_rf_landed = false


## Seconds since the death started (-1 when alive).
func death_time() -> float:
	return _dt if _dying else -1.0


## True while a physics ragdoll stands in for the body.
func has_ragdoll() -> bool:
	return _ragdoll != null and is_instance_valid(_ragdoll)


func _reset_death() -> void:
	_dying = false
	_dt = 0.0
	_released = false
	if _ragdoll != null and is_instance_valid(_ragdoll):
		_ragdoll.queue_free()
	_ragdoll = null
	_fade = 1.0
	_mat.set_shader_parameter("fade", 1.0)
	visible = true
	_body.visible = true


## Target pose for the current state, adjusted by the cover hints.
func _retarget() -> void:
	var t: Dictionary = DEFAULTS.merged(POSES.get(_state, POSES[&"idle"]), true)
	if _state == PEEK and _over:
		t["crouch"] = 0.3   # over a low cover: popped up behind it
		t["side"] = 0.0
	if _engaged and (_state == IDLE or _state == WALK or _state == RUN or _state == SPRINT):
		t["rifle"] = 1.0   # rifle up on the enemy whatever the legs are doing
		t["free"] = 0.0
		t["lean"] = minf(float(t["lean"]), 0.12)
	_target = t


## Weather ground cue: kind &"rain" / &"snow" (or &"" for none) and how deep in a patch he is (0..1).
func set_ground(kind: StringName, amount: float) -> void:
	if kind != &"":
		_ground = kind
	_ground_goal = amount if kind != &"" else 0.0


## Collision shapes for the ragdoll (soldier_ragdoll.gd), in rig space: [size or radius, centre] per part. A model with other
## proportions overrides this.
func ragdoll_dims() -> Dictionary:
	return {"torso": [Vector3(0.5, 0.72, 0.34), Vector3(0, 0.45, 0.02)], "pack": [],
		"head": [0.15, Vector3(0, 0.14, 0)], "upper": [0.065, 0.34], "fore": [0.055, 0.4], "thigh": [0.1, 0.44], "shin": [0.075, 0.4],
		"foot": [Vector3(0.15, 0.12, 0.32), Vector3(0, -0.4, -0.07)]}


func get_muzzle() -> Node3D:
	return _muzzle


## LOW quality swaps every part for its cheap mesh (about 270 instead of 1100 triangles). The rig is the same.
func set_quality(low: bool) -> void:
	if low == _low:
		return
	_low = low
	for p in _parts:
		(p[0] as MeshInstance3D).mesh = SoldierParts.mesh(p[1], 1 if low else 0, p[2])


func triangle_count() -> int:
	var n := 0
	for p in _parts:
		n += SoldierParts.triangles((p[0] as MeshInstance3D).mesh)
	return n


func advance(delta: float) -> void:
	_t += delta
	_state_t += delta
	var par := get_parent()
	# The viewer's Low tier turns the actor's ground_fx off: use the cheap meshes with it. Duck-typed on purpose: no script
	# dependency from the model back to SoldierActor (a cycle there crashes the engine at exit).
	if par != null and par.has_method("update_lod"):
		set_quality(not bool(par.get("ground_fx")))
	var k := 1.0 - exp(-_rate * delta)
	for key in _target:
		_pose[key] = lerpf(_pose.get(key, 0.0), _target[key], k)
	_ground_amt = lerpf(_ground_amt, _ground_goal, 1.0 - exp(-4.0 * delta))
	_tint_legs()
	# Heavier stride in a patch: slower cadence. One cycle is two steps (left, right).
	_phase += delta * TAU * float(_pose["freq"]) * 0.5 * (1.0 - 0.3 * _ground_amt)
	_recoil = maxf(_recoil - delta * 9.0, 0.0)
	_rw = move_toward(_rw, 1.0 if _state == RELOAD else 0.0, delta * 5.0)
	var aim_k := 1.0 - exp(-12.0 * delta)
	if _aim.length() > 0.01:
		_aim_yaw = lerpf(_aim_yaw, clampf(atan2(-_aim.x, -_aim.z), -0.5, 0.5), aim_k)
		_aim_pitch = lerpf(_aim_pitch, clampf(atan2(_aim.y, Vector2(_aim.x, _aim.z).length()), -0.3, 0.3), aim_k)
		_head_yaw = lerpf(_head_yaw, clampf(atan2(-_aim.x, -_aim.z), -1.1, 1.1), 1.0 - exp(-16.0 * delta))   # the head leads
	else:
		_aim_yaw = lerpf(_aim_yaw, 0.0, aim_k)
		_aim_pitch = lerpf(_aim_pitch, 0.0, aim_k)
		_head_yaw = lerpf(_head_yaw, 0.0, aim_k)
	if _dying:
		_dt += delta
		_advance_death(delta)
	_apply_pose()


func _tint_legs() -> void:
	var a := _ground_amt
	var rough := 1.0
	if _ground == &"snow":
		_mat.set_shader_parameter("leg_col", _dark_col.lerp(Color(0.88, 0.92, 0.97), 0.75 * a))
		_mat.set_shader_parameter("boot_col", _boot_base.lerp(Color(0.95, 0.97, 1.0), 0.7 * a))
	else:  # rain: dark, soaked, glossy, with a muddy blue cast
		_mat.set_shader_parameter("leg_col", _dark_col.lerp(Color(0.04, 0.07, 0.11), 0.65 * a))
		_mat.set_shader_parameter("boot_col", _boot_base.lerp(Color(0.05, 0.08, 0.12), 0.5 * a))
		rough = lerpf(1.0, 0.15, a)
	_mat.set_shader_parameter("leg_rough", rough)


# --- IK --------------------------------------------------------------------------------------------------------

## Two-bone chain from `origin` to `target` (same space) with segment lengths `l1`, `l2` and the middle joint pushed
## toward `pole`. Returns {basis: upper segment basis (its -Y runs along the segment), bend: rotation about the upper's
## local X that turns the lower segment (also hanging along -Y)}.
static func _ik(origin: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Dictionary:
	var d := target - origin
	var dist := clampf(d.length(), absf(l1 - l2) + 0.02, l1 + l2 - 0.005)
	var dh := d.normalized() if d.length() > 1e-5 else Vector3.DOWN
	var perp := pole - dh * pole.dot(dh)
	if perp.length() < 1e-4:
		perp = dh.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var ang := acos(cos_a)
	var joint := origin + dh * (l1 * cos_a) + perp * (l1 * sin(ang))
	var wrist := origin + dh * dist
	var u := (joint - origin).normalized()
	var f := (wrist - joint).normalized()
	var xa := dh.cross(perp).normalized()       # hinge axis: perpendicular to the bend plane
	var ya := -u
	var za := xa.cross(ya)
	var b := Basis(xa, ya, za)
	var fl := b.inverse() * f
	return {"basis": b, "bend": atan2(-fl.z, -fl.y)}


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# --- authored death --------------------------------------------------------------------------------------------

## Everything the fall needs at time `_dt`. Direction d = where the bullet was going: (0, 1) shot from the front (he
## buckles and falls backward), (0, -1) from behind (a slump forward), (+-1, 0) from the flank (a spin and a sideways
## fall). A headshot snaps the head back and drops him straight away.
func _death_params() -> Dictionary:
	var t := _dt
	var head := _d_head
	var stag_t := 0.12 if head else 0.24
	var t0 := 0.16 if head else 0.42        # when the fall proper starts
	var dur := 0.5 if head else 0.62
	var stag := sin(PI * clampf(t / stag_t, 0.0, 1.0))
	var p := clampf((t - t0) / dur, 0.0, 1.0)
	var fall := pow(p, 1.8)
	var buckle := _smooth((t - 0.05) / 0.12) if head else _smooth((t - 0.12) / 0.3)
	var s := maxf(t - (t0 + dur), 0.0)
	return {"stag": stag, "fall": fall, "buckle": buckle, "settle": exp(-7.0 * s), "s": s,
		"wl": _smooth((fall - 0.1) / 0.5), "wa1": _smooth((t - 0.06) / 0.18), "wa2": _smooth((t - t0) / 0.4)}


func _advance_death(delta: float) -> void:
	# the rifle leaves the hands early in the stagger and is tossed in the shot direction
	var t_rel := 0.06 if _d_head else 0.1
	if not _released and _dt >= t_rel:
		_released = true
		_rf = _body.transform * _rifle.transform
		_rf_v = Vector3(_d_dir.x, 0.0, _d_dir.y) * 1.5 + Vector3(0, 2.2, 0)
		_rf_w = Vector3(-4.0 * _d_dir.y, 2.0 * _d_dir.x + 1.2, 5.0 * _d_dir.x + 2.5)
	if _released:
		if not _rf_landed:
			_rf_v.y -= 9.8 * delta
			_rf.origin += _rf_v * delta
			var spin := _rf_w * delta
			if spin.length() > 1e-5:
				_rf.basis = Basis(spin.normalized(), spin.length()) * _rf.basis
			if _rf.origin.y < 0.06:
				_rf.origin.y = 0.06
				if _rf_v.y < -1.0:
					_rf_v.y = -_rf_v.y * 0.3
					_rf_v.x *= 0.6
					_rf_v.z *= 0.6
					_rf_w *= 0.4
				else:
					_rf_landed = true
		else:
			# settles flat on its side, the slide of the toss dying away
			_rf_v.x *= exp(-8.0 * delta)
			_rf_v.z *= exp(-8.0 * delta)
			_rf.origin += Vector3(_rf_v.x, 0, _rf_v.z) * delta
			var e := _rf.basis.get_euler()
			var flat := Basis.from_euler(Vector3(0.0, e.y, PI * 0.5 * (1.0 if _rf.basis.x.y >= 0.0 else -1.0)))
			_rf.basis = _rf.basis.orthonormalized().slerp(flat, 1.0 - exp(-9.0 * delta))
	# physics ragdoll takes over once the stagger is done
	var handover := 0.12 if _d_head else 0.24
	if _d_ragdoll and not _low and _ragdoll == null and _dt >= handover and is_inside_tree():
		var par := get_parent()
		_ragdoll = RAGDOLL.spawn(self, Vector3(_d_dir.x, 0.0, _d_dir.y), _d_head, par.get("ragdoll_props") if par != null and par.has_method("update_lod") else [])
		if _ragdoll != null:
			_body.visible = false
	# dissolve once he has lain there a while
	var f := 1.0 - _smooth((_dt - DEATH_FADE_AT) / DEATH_FADE_S)
	if absf(f - _fade) > 0.004 or (f <= 0.0 and _fade > 0.0):
		_fade = f
		_mat.set_shader_parameter("fade", f)
	if f <= 0.0:
		visible = false


# --- pose ------------------------------------------------------------------------------------------------------

func _apply_pose() -> void:
	var crouch: float = _pose["crouch"]
	var stride: float = _pose["stride"]
	var side: float = _pose["side"]
	var hopv: float = _pose["hop"]
	var hop := absf(sin(_t * 9.0)) * 0.35 * hopv
	var bob := absf(sin(_phase * 2.0)) * float(_pose["bob"]) * stride
	var breathe := sin(_t * 2.2) * 0.006 * (1.0 - stride)
	var back := clampf(_mv.y, 0.0, 1.0) * stride     # backpedalling: stand more upright
	var lean: float = float(_pose["lean"]) * (1.0 - 0.8 * back) + 0.14 * _ground_amt * clampf(_speed, 0.0, 1.0) - _recoil * 0.012
	var pos := Vector3(_lean_side * side * 0.3, BASE_Y - (crouch + 0.07 * _ground_amt) * 0.38 + bob + hop + breathe, 0)
	var rot := Vector3(-lean, 0.0, -_lean_side * side * 0.28)
	var dp := {}
	var head_rot := Vector3(lean * 0.55, _head_yaw * float(_pose["rifle"] > 0.5), _lean_side * side * 0.2)
	if _dying:
		dp = _death_params()
		var f: float = dp["fall"]
		var st: float = dp["stag"]
		var dx := _d_dir.x
		var dz := _d_dir.y
		var lie_y := 0.2 + 0.17 * maxf(dz, 0.0) + 0.1 * absf(dx)
		pos.y = lerpf(pos.y - 0.3 * float(dp["buckle"]) * (1.0 - f), lie_y, f)
		pos.y += 0.03 * float(dp["settle"]) * sin(24.0 * float(dp["s"]))
		pos.x = 0.0
		pos += Vector3(dx, 0.0, dz) * (0.1 * st + 0.5 * f)
		var spin := -1.1 * dx * (1.0 - 0.6 * absf(dz)) * clampf(f + 0.3 * st, 0.0, 1.0)
		rot = Vector3(0.22 * dz * st + 1.45 * dz * f - 0.05 * dz * float(dp["settle"]) * sin(18.0 * float(dp["s"])),
			spin, -(0.25 * dx * st + 1.4 * dx * f))
		var whip := (0.75 if _d_head else 0.3) * dz * sin(PI * clampf(_dt / (0.3 if _d_head else 0.45), 0.0, 1.0))
		head_rot = Vector3(whip, 0.25 * dx * f, 0.1 * dx * f)
	_body.position = pos
	_body.rotation = rot
	_head.basis = Basis.from_euler(head_rot)
	_pose_legs(crouch, stride, side, hopv, dp)
	_pose_rifle_and_arms(dp)


## Feet are targets in model space (planted on the floor), converted into body space so the legs follow the body.
func _pose_legs(crouch: float, stride: float, side: float, hopv: float, dp: Dictionary) -> void:
	var inv := _body.basis.inverse()
	var up: float = _pose["rifle"]
	if _firing and _state != RELOAD and _state != DEATH:
		up = maxf(up, 1.0)
	var blade := clampf(up, 0.0, 1.0) * 0.14 + crouch * 0.12     # left foot forward, right back when ready to shoot
	var step: float = _pose["step"]
	var lift: float = _pose["lift"]
	var wl: float = dp.get("wl", 0.0)
	# feet point along the travel direction (folded so a backpedal keeps them forward): the hips follow part of the way
	var heading := atan2(_mv.x, -_mv.y)
	if absf(heading) > PI * 0.5:
		heading -= signf(heading) * PI
	var toe_yaw := -clampf(heading * 0.6, -0.8, 0.8) * stride
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var fz := -blade if i == 0 else blade * 0.7     # left foot forward (-Z), right foot back
		var fx := 0.15 * sx * (1.0 + 0.5 * side + 0.35 * crouch)
		var fy := SoldierParts.ANKLE_H
		var toe := 0.0
		var off := Vector2.ZERO
		if stride > 0.01:
			var p := fposmod(_phase / TAU + 0.5 * float(i), 1.0)
			var u := 0.0       # how far behind the body (along the movement direction) the foot is
			var lf := 0.0
			var swing := 0.38
			if p < swing:
				var q := p / swing
				u = lerpf(step, -step, _smooth(q))
				lf = sin(PI * q) * lift
				toe = -0.45 * sin(PI * q)
			else:
				u = lerpf(-step, step, (p - swing) / (1.0 - swing))
			off = -_mv * u * stride        # feet trail opposite to the movement direction
			fy += lf * stride
			toe *= stride
		fy += absf(sin(_t * 9.0)) * 0.35 * hopv * 0.6
		var ankle_model := Vector3(fx + off.x, fy, fz + off.y)
		var tgt := inv * (ankle_model - _body.position)
		if wl > 0.0:
			# dead: legs go limp, trailing straight along the body with a little splay
			var limp := Vector3(0.15 * sx, -0.76 - 0.04 * sx, -0.06 + 0.1 * sx)
			tgt = tgt.lerp(limp, wl)
		var r := _ik(_legs[i].position, tgt, SoldierParts.THIGH, SoldierParts.SHIN, Vector3(0.12 * sx, 0.0, -1.0))   # knee forward
		_legs[i].basis = r["basis"]
		_knees[i].rotation = Vector3(r["bend"], 0.0, 0.0)
		# boots stay level with the floor (plus the toe-off), whatever the shin does
		var shin_b: Basis = (r["basis"] as Basis) * Basis(Vector3.RIGHT, float(r["bend"]))
		var bb := shin_b.inverse() * (inv * Basis(Vector3.UP, toe_yaw) * Basis(Vector3.RIGHT, toe))
		if wl > 0.0:
			bb = bb.orthonormalized().slerp(Basis(Vector3.RIGHT, -0.35), wl)
		_boots[i].basis = bb


func _rifle_xform(up: float) -> Transform3D:
	var w := clampf(up, 0.0, 1.0)
	var pos := RIFLE_LOW.lerp(RIFLE_UP, w)
	var pitch := lerpf(-0.7, 0.0, w) + (_aim_pitch + float(_pose["lean"]) * (1.0 - 0.8 * clampf(_mv.y, 0.0, 1.0) * float(_pose["stride"]))) * w   # stays level on the target when he leans
	var roll := 0.0
	var yaw := _aim_yaw * w * w
	if up > 1.0:
		# celebrate: rifle thrust overhead in the right hand
		var k := up - 1.0
		pos = RIFLE_UP.lerp(Vector3(0.36, 1.3, -0.08), k)
		pitch = lerpf(0.0, 1.35, k) + sin(_t * 9.0) * 0.08 * float(_pose["hop"])
		roll = -0.1 * k
		yaw = 0.0
	var free: float = _pose["free"]
	if free > 0.0:
		# sprint: the rifle hangs low on the right hip, the left arm is free to pump
		pos = pos.lerp(RIFLE_SPRINT, free)
		pitch = lerpf(pitch, -0.8, free)
		roll = lerpf(roll, 0.15, free)
		yaw = lerpf(yaw, 0.0, free)
	pos += Vector3(0, 0, _recoil * 0.035)
	pitch += _recoil * 0.07
	return Transform3D(Basis.from_euler(Vector3(pitch, yaw, roll)), pos)


func _pose_rifle_and_arms(dp: Dictionary) -> void:
	var up: float = _pose["rifle"]
	if _firing and _state != RELOAD and _state != DEATH:
		up = maxf(up, 1.0)
	var stride: float = _pose["stride"]
	var rx := _rifle_xform(up)
	if stride > 0.01:
		# carried rifle bounces with the stride
		var amt := stride * (1.0 - clampf(_pose["free"], 0.0, 1.0) * 0.4)
		rx.origin += Vector3(sin(_phase) * 0.015, absf(sin(_phase * 2.0)) * 0.03, 0) * amt
		rx.basis = rx.basis * Basis(Vector3.BACK, sin(_phase) * 0.04 * amt)
	var rw := _smooth(_rw)
	if rw > 0.0:
		# reload: canted and held a little higher so the left hand can reach the mag well (blended in and out)
		var rl := Transform3D(Basis.from_euler(Vector3(0.3, 0.05, -0.45)), Vector3(0.14, 0.62, -0.28))
		rx = rx.interpolate_with(rl, rw)
	var grip_r := rx * GRIP_R
	var grip_l := rx * GRIP_L
	var mag_xf := rx * Transform3D(Basis.IDENTITY, MAG_WELL)
	var celebrate := up > 1.0
	if celebrate:
		# left fist punches the air
		grip_l = Vector3(-0.42, 1.45 + sin(_t * 9.0 + 1.0) * 0.08, -0.12)
	var free: float = _pose["free"]
	if free > 0.0 and not celebrate:
		# sprinting: the left arm pumps against the legs
		var pump := Vector3(-0.3, 0.44 + 0.1 * cos(_phase), -0.12 - 0.34 * sin(_phase))
		grip_l = grip_l.lerp(pump, free)
	if _state == RELOAD:
		var ph := fposmod(_state_t, RELOAD_PERIOD) / RELOAD_PERIOD
		var well := rx * (MAG_WELL + Vector3(0, -0.1, 0))
		var path := grip_l
		var attached := true
		if ph < 0.12:
			path = grip_l.lerp(well, _smooth(ph / 0.12))
		elif ph < 0.3:
			path = well.lerp(POUCH, _smooth((ph - 0.12) / 0.18))
			attached = ph < 0.17
		elif ph < 0.5:
			path = POUCH
			attached = false
		elif ph < 0.72:
			path = POUCH.lerp(well, _smooth((ph - 0.5) / 0.22))
			attached = false
		elif ph < 0.8:
			path = well
			attached = false
		else:
			path = well.lerp(grip_l, _smooth((ph - 0.8) / 0.2))
		grip_l = grip_l.lerp(path, rw)
		if not attached:
			var in_hand := Transform3D(Basis.from_euler(Vector3(0.1, 0, 0.1)), path + Vector3(0, 0.07, 0))
			if ph >= 0.72 and ph < 0.8:
				mag_xf = in_hand.interpolate_with(rx * Transform3D(Basis.IDENTITY, MAG_WELL), _smooth((ph - 0.72) / 0.08))
			else:
				mag_xf = in_hand
	# dying: the hands let go, flail, then go limp
	var wa1: float = dp.get("wa1", 0.0)
	var wa2: float = dp.get("wa2", 0.0)
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var target := grip_l if i == 0 else grip_r
		var pole := Vector3(0.55 * sx, -1.0, 0.5)
		if celebrate:
			pole = Vector3(1.0 * sx, -0.3, 0.4)
		if wa1 > 0.0:
			var flail := Vector3(0.55 * sx, 0.95, -0.1) + Vector3(_d_dir.x, 0.0, -_d_dir.y) * 0.18
			var limp := Vector3(0.42 * sx, -0.02, 0.05)
			target = target.lerp(flail, wa1).lerp(limp, wa2)
			pole = Vector3(sx, -0.5, 0.3)
		var sh := _arms[i].position
		# the hand is a little beyond the wrist: aim the wrist a hand's length short of the grip
		var dir := (target - sh).normalized()
		var wrist := target - dir * SoldierParts.HAND
		var r := _ik(sh, wrist, SoldierParts.UPPER, SoldierParts.FORE, pole)
		_arms[i].basis = r["basis"]
		_elbows[i].rotation = Vector3(r["bend"], 0.0, 0.0)
		# hand marker: wrist plus the glove, in shoulder space
		(_arms[i].get_child(2) as Node3D).position = _elbows[i].position + (Basis(Vector3.RIGHT, float(r["bend"])) * Vector3(0, -(SoldierParts.FORE + SoldierParts.HAND), 0))
	if _released:
		_rifle.transform = _body.transform.affine_inverse() * _rf
		mag_xf = _rifle.transform * Transform3D(Basis.IDENTITY, MAG_WELL)
	else:
		_rifle.transform = rx
	_mag.transform = mag_xf
