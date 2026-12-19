class_name ImpactFx
extends Node3D
## Purely visual impact effects for the 3D viewer, pooled MultiMeshes (a draw call per pool, however many pieces fly):
##   shell casings  brass casings thrown out of the shooter's right side that tumble and bounce on the floor (a small
##                  airborne pool), then lie there for the whole match: once still, a casing is written once into a
##                  resting MultiMesh (chunks of REST_CHUNK) and never touched again, so a floor of thousands costs no
##                  CPU a frame. Up to `rest_cap` lie at once (LiveFireBudget.casings: High 30000, Low and Web 12000);
##                  past it the oldest goes. Casings fly on every tier.
##   dust puffs     soft grey clouds where a missed round lands, rising, swelling and fading
##   scuffs         dark marks left on the floor where rounds landed, fading after a long while
## The viewer feeds it from the same visual events as its sparks, with its own RandomNumberGenerator (nothing here touches the
## sim). On the Low quality tier only the casings are made.

const CASINGS := 64
const PUFFS := 40
const SCUFFS := 48
const FLOOR_Y := 0.02
const CASING_LIFE := 7.0   # a replay's casings (not kept) fade after this
const CASING_MAX_AIR := 4.0   # a kept casing still bouncing after this lies down where it is
const REST_CHUNK := 1024
const _REST_BOX := AABB(Vector3(-400, -60, -400), Vector3(800, 120, 800))
const SCUFF_LIFE := 30.0

## Off on the Low tier: no dust or scuffs (clear() hides what is left). Casings fly either way.
var enabled := true:
	set(v):
		if enabled and not v:
			clear()
		enabled = v
## How many casings lie on the floor at most (the tier's LiveFireBudget.casings). Lowered below what lies there, the
## casings past it go.
var rest_cap := LiveFireBudget.casings(LiveFireBudget.HIGH):
	set(v):
		v = maxi(v, 1)
		if v == rest_cap:
			return
		var n := resting()
		rest_cap = v
		rested = mini(n, v)
		for c in _rest.size():
			_rest[c].visible_instance_count = mini(_rest[c].visible_instance_count, maxi(v - c * REST_CHUNK, 0))
## Casings laid on the floor so far (the newest is at (rested - 1) % rest_cap).
var rested := 0

var _cas := _Pool.new()
var _puf := _Pool.new()
var _scu := _Pool.new()
var _cas_mm: MultiMesh
var _keep := PackedByteArray()   # per airborne casing: lies on the floor for the match once still
var _floor := PackedFloat32Array()   # per airborne casing: the floor height it lands on (eject)
var _rest: Array[MultiMesh] = []
var _rest_mat: StandardMaterial3D
var _cas_mesh: PrismMesh
var _puf_mm: MultiMesh
var _scu_mm: MultiMesh


class _Pool extends RefCounted:
	var age := PackedFloat32Array()
	var life := PackedFloat32Array()
	var pos: Array[Vector3] = []
	var vel: Array[Vector3] = []
	var rot: Array[Vector3] = []     # euler angles
	var spin: Array[Vector3] = []
	var base := PackedFloat32Array()
	var next := 0
	var landed := PackedByteArray()

	func setup(n: int) -> void:
		age.resize(n)
		life.resize(n)
		base.resize(n)
		landed.resize(n)
		for i in n:
			age[i] = 99.0
			life[i] = 1.0
			base[i] = 1.0
			pos.append(Vector3.ZERO)
			vel.append(Vector3.ZERO)
			rot.append(Vector3.ZERO)
			spin.append(Vector3.ZERO)

	func take() -> int:
		var i := next
		next = (next + 1) % age.size()
		age[i] = 0.0
		landed[i] = 0
		return i


func _init() -> void:
	_cas.setup(CASINGS)
	_keep.resize(CASINGS)
	_floor.resize(CASINGS)
	_puf.setup(PUFFS)
	_scu.setup(SCUFFS)
	_cas_mesh = PrismMesh.new()   # 8 triangles
	_cas_mesh.size = Vector3(0.035, 0.035, 0.11)
	_cas_mm = _make(_cas_mesh, CASINGS, Color(0.86, 0.62, 0.2), false)
	_rest_mat = StandardMaterial3D.new()
	_rest_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_rest_mat.albedo_color = Color(0.86, 0.62, 0.2)
	_rest_mat.metallic = 0.6
	_rest_mat.roughness = 0.45
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 8
	sph.rings = 4
	_puf_mm = _make(sph, PUFFS, Color(0.72, 0.69, 0.62), true)
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.orientation = PlaneMesh.FACE_Y
	_scu_mm = _make(quad, SCUFFS, Color(0.06, 0.05, 0.05), true)


func _make(mesh: Mesh, count: int, col: Color, alpha: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if alpha else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = col
	if alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		mat.metallic = 0.8
		mat.roughness = 0.35
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 200.0   # the instances spread over the whole field
	add_child(mi)
	# everything starts hidden (zero scale)
	for i in count:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
		mm.set_instance_color(i, Color(1, 1, 1, 0))
	return mm


## A casing leaves the shooter's right side. `from` is the shooter's position on the floor (x, z), `dir` the way he shoots.
## `keep`: it lies on the floor for the match once still (a replay's fade instead).
func casing(from: Vector2, dir: Vector2, rng: RandomNumberGenerator, keep := true) -> void:
	eject(Vector3(from.x, 1.25, from.y), Vector3(dir.x, 0.0, dir.y), rng, keep, 0.0)


## A casing out of the rifle at `at` (world, the ejection port's height; the first-person surfaces), `dir` the way he
## shoots, landing on the floor at height `floor_y`.
func eject(at: Vector3, dir: Vector3, rng: RandomNumberGenerator, keep := true, floor_y := 0.0) -> void:
	var d := Vector2(dir.x, dir.z).normalized()
	if d == Vector2.ZERO:
		d = Vector2(0, -1)
	var right := Vector3(-d.y, 0.0, d.x)
	var n := _cas.next
	if _keep[n] == 1 and _cas.age[n] < _cas.life[n]:
		_lay_from(n)   # the airborne pool is full: its oldest lies down where it is
	var i := _cas.take()
	_keep[i] = 1 if keep else 0
	_floor[i] = floor_y
	_cas.pos[i] = at + right * 0.25 + Vector3(d.x, 0, d.y) * 0.3
	_cas.vel[i] = right * rng.randf_range(1.6, 2.6) + Vector3(0, rng.randf_range(1.8, 2.8), 0) + Vector3(d.x, 0, d.y) * rng.randf_range(-0.4, 0.5)
	_cas.rot[i] = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	_cas.spin[i] = Vector3(rng.randf_range(-18, 18), rng.randf_range(-18, 18), rng.randf_range(-18, 18))
	_cas.life[i] = CASING_MAX_AIR if keep else CASING_LIFE


## A dust cloud at a missed round's landing point (x, z on the floor).
func dust(at: Vector2, n: int, rng: RandomNumberGenerator) -> void:
	if not enabled:
		return
	for k in n:
		var i := _puf.take()
		_puf.pos[i] = Vector3(at.x + rng.randf_range(-0.25, 0.25), 0.12, at.y + rng.randf_range(-0.25, 0.25))
		_puf.vel[i] = Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(0.5, 1.1), rng.randf_range(-0.7, 0.7))
		_puf.life[i] = rng.randf_range(0.7, 1.2)
		_puf.base[i] = rng.randf_range(0.35, 0.6)


## A dark scuff mark on the floor where a round landed.
func scuff(at: Vector2, rng: RandomNumberGenerator) -> void:
	if not enabled:
		return
	var i := _scu.take()
	_scu.pos[i] = Vector3(at.x, FLOOR_Y, at.y)
	_scu.rot[i] = Vector3(0, rng.randf() * TAU, 0)
	_scu.base[i] = rng.randf_range(0.22, 0.4)
	_scu.life[i] = SCUFF_LIFE


## Lays a still casing on the floor at `pos` (floor x, z), turned `yaw`: it lies there for the match.
func lay_casing(pos: Vector2, yaw: float) -> void:
	_lay(Vector3(pos.x, FLOOR_Y + 0.02, pos.y), yaw)


## How many casings lie on the floor now.
func resting() -> int:
	return mini(rested, rest_cap)


## Clears the floor of casings (the match is over).
func clear_casings() -> void:
	rested = 0
	for mm in _rest:
		mm.visible_instance_count = 0


## Hide what flies (but the casings that will lie down), the dust and the scuffs (the Low tier switch). The casings on
## the floor stay.
func clear() -> void:
	for pool in [_puf, _scu]:
		for i in (pool as _Pool).age.size():
			(pool as _Pool).age[i] = 99.0
	for i in CASINGS:
		if _keep[i] == 0:
			_cas.age[i] = 99.0
	_flush(true)


func update(delta: float) -> void:
	# casings: ballistic with floor bounces; a kept one then lies on the floor for good, a replay's fades
	for i in CASINGS:
		if _cas.age[i] >= _cas.life[i]:
			continue
		_cas.age[i] += delta
		if _keep[i] == 1 and (_cas.landed[i] == 1 or _cas.age[i] >= _cas.life[i]):
			_lay_from(i)
			continue
		if _cas.landed[i] == 0:
			_cas.vel[i].y -= 9.8 * delta
			_cas.pos[i] += _cas.vel[i] * delta
			_cas.rot[i] += _cas.spin[i] * delta
			if _cas.pos[i].y <= _floor[i] + FLOOR_Y + 0.02:
				_cas.pos[i].y = _floor[i] + FLOOR_Y + 0.02
				if _cas.vel[i].y < -1.2:
					_cas.vel[i].y = -_cas.vel[i].y * 0.35
					_cas.vel[i].x *= 0.5
					_cas.vel[i].z *= 0.5
					_cas.spin[i] *= 0.5
				else:
					_cas.landed[i] = 1
					_cas.rot[i] = Vector3(0, _cas.rot[i].y, 0)
	if not enabled:
		_flush_casings(false)
		return
	for i in PUFFS:
		if _puf.age[i] >= _puf.life[i]:
			continue
		_puf.age[i] += delta
		_puf.pos[i] += _puf.vel[i] * delta
		_puf.vel[i] *= exp(-1.8 * delta)
	for i in SCUFFS:
		if _scu.age[i] < _scu.life[i]:
			_scu.age[i] += delta
	_flush(false)


# Airborne casing `i` lies down where it is now, and leaves the airborne pool.
func _lay_from(i: int) -> void:
	var p := _cas.pos[i]
	_lay(Vector3(p.x, _floor[i] + FLOOR_Y + 0.02, p.z), _cas.rot[i].y)
	_cas.age[i] = _cas.life[i]   # hidden at the next flush


func _lay(at: Vector3, yaw: float) -> void:
	var slot := rested % rest_cap
	rested += 1
	var c := slot / REST_CHUNK
	while _rest.size() <= c:
		_rest.append(_rest_chunk())
	var mm := _rest[c]
	var k := slot % REST_CHUNK
	mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, yaw), at))
	if k >= mm.visible_instance_count:
		mm.visible_instance_count = k + 1


func _rest_chunk() -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _cas_mesh
	mm.instance_count = REST_CHUNK
	mm.visible_instance_count = 0
	mm.custom_aabb = _REST_BOX   # no bounds to work out as the floor fills
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _rest_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mm


func _flush(force: bool) -> void:
	_flush_casings(force)
	_flush_others(force)


func _flush_casings(force: bool) -> void:
	for i in CASINGS:
		if _cas.age[i] >= _cas.life[i]:
			if force or _cas.age[i] < _cas.life[i] + 1.0:
				_cas_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
				_cas.age[i] = _cas.life[i] + 5.0   # settled as hidden
			continue
		_cas_mm.set_instance_transform(i, Transform3D(Basis.from_euler(_cas.rot[i]), _cas.pos[i]))
		var fade := clampf((_cas.life[i] - _cas.age[i]) / 1.0, 0.0, 1.0)
		_cas_mm.set_instance_color(i, Color(1, 1, 1, fade))


func _flush_others(force: bool) -> void:
	for i in PUFFS:
		if _puf.age[i] >= _puf.life[i]:
			if force or _puf.age[i] < _puf.life[i] + 1.0:
				_puf_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
				_puf.age[i] = _puf.life[i] + 5.0
			continue
		var t := _puf.age[i] / _puf.life[i]
		var sz := _puf.base[i] * (0.6 + 1.4 * t)
		_puf_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sz), _puf.pos[i]))
		_puf_mm.set_instance_color(i, Color(1, 1, 1, 0.55 * (1.0 - t) * (1.0 - t)))
	for i in SCUFFS:
		if _scu.age[i] >= _scu.life[i]:
			if force or _scu.age[i] < _scu.life[i] + 1.0:
				_scu_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
				_scu.age[i] = _scu.life[i] + 5.0
			continue
		_scu_mm.set_instance_transform(i, Transform3D(Basis.from_euler(_scu.rot[i]).scaled(Vector3.ONE * _scu.base[i]), _scu.pos[i]))
		var a := clampf((_scu.life[i] - _scu.age[i]) / 6.0, 0.0, 1.0) * 0.55
		_scu_mm.set_instance_color(i, Color(1, 1, 1, a))


## Ages the viewer's pooled hit sparks (a zero delta holds them, as when paused).
static func tick_sparks(sparks: Array, delta: float) -> void:
	for s in sparks:
		if s["age"] >= s["life"]:
			continue
		s["age"] += delta
		var mi: MeshInstance3D = s["node"]
		if s["age"] >= s["life"]:
			mi.visible = false
			continue
		mi.position += s["vel"] * delta
		s["vel"] += Vector3(0, -6.0, 0) * delta
		mi.scale = Vector3.ONE * s["base"] * (1.0 - s["age"] / s["life"])
