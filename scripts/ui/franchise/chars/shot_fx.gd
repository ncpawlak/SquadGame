## Muzzle flash and tracer helper. One per actor; shots are drawn in world space so they stay put when the
## shooter moves on.
class_name ShotFx
extends Node3D

const FLASH_TIME := 0.05
const TRACER_TIME := 0.09

var _flash_mat := StandardMaterial3D.new()
var _tracer_mat := StandardMaterial3D.new()
var _flash: MeshInstance3D
var _flash_left := 0.0

func _init() -> void:
	for m in [_flash_mat, _tracer_mat]:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1.0, 0.85, 0.4, 0.95)
	_tracer_mat.albedo_color = Color(1.0, 0.9, 0.55, 0.9)

## Team tint: muzzle flash and tracer lean toward the team's kit colour (still bright, warm-biased).
func set_tint(c: Color) -> void:
	_flash_mat.albedo_color = Color(1.0, 0.85, 0.4).lerp(c.lightened(0.35), 0.5)
	_flash_mat.albedo_color.a = 0.95
	_tracer_mat.albedo_color = Color(1.0, 0.9, 0.55).lerp(c.lightened(0.45), 0.55)
	_tracer_mat.albedo_color.a = 0.9

## Flash at `muzzle` (a node on the weapon) and, if `target` is not null, a tracer to that world point.
func fire(muzzle: Node3D, target = null) -> void:
	if muzzle == null:
		return
	if _flash == null:
		_flash = MeshInstance3D.new()
		var q := SphereMesh.new()
		q.radius = 0.1
		q.height = 0.3
		_flash.mesh = q
		_flash.material_override = _flash_mat
		_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		muzzle.add_child(_flash)
	elif _flash.get_parent() != muzzle:
		_flash.reparent(muzzle, false)
	_flash.scale = Vector3.ONE * randf_range(0.7, 1.2)
	_flash.visible = true
	_flash_left = FLASH_TIME
	if target is Vector3:
		_tracer(muzzle.global_position, target)

func _tracer(from: Vector3, to: Vector3) -> void:
	var len := from.distance_to(to)
	if len < 0.3:
		return
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.025, 0.025, len)
	m.mesh = b
	m.material_override = _tracer_mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true
	add_child(m)
	m.look_at_from_position((from + to) * 0.5, to, Vector3.UP)
	get_tree().create_timer(TRACER_TIME).timeout.connect(m.queue_free)

func _process(delta: float) -> void:
	if _flash and _flash.visible:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash.visible = false
