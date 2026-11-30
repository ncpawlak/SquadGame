## The redesigned soldier (v2) as a model: PlaceholderSoldierModel's skeleton, animation, aim, death and kit API, with the
## v2 meshes (soldier_v2_parts.gd) and an optional camo material. Not wired into the game yet: the actor still builds the
## placeholder; to try it, SoldierActor.set_model(SoldierV2Model.create(SoldierV2Parts.GAME)).
## Detail: HERO 0, GAME 1, LOW 2 (set_detail). set_quality(low) maps the viewer's quality switch to LOW / the level chosen.
class_name SoldierV2Model
extends PlaceholderSoldierModel

const V2_SHADER := preload("res://scripts/ui/franchise/chars/soldier_v2_kit.gdshader")

## Detail level the next model is built at (the base constructor builds the parts before this class's own fields exist).
static var _next_detail := SoldierV2Parts.GAME

var detail := SoldierV2Parts.GAME
var _high_detail := SoldierV2Parts.GAME   # what set_quality(false) returns to


static func create(level := SoldierV2Parts.GAME, camo := false) -> SoldierV2Model:
	_next_detail = level
	var m := SoldierV2Model.new()
	m.detail = level
	m._high_detail = level
	m._mat.shader = V2_SHADER
	m.set_camo(camo)
	return m


func _part(parent: Node3D, part: String, pos := Vector3.ZERO, side := 1) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = SoldierV2Parts.mesh(part, _next_detail, side)
	m.material_override = _mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	_parts.append([m, part, side])
	return m


func set_detail(level: int) -> void:
	detail = level
	for p in _parts:
		(p[0] as MeshInstance3D).mesh = SoldierV2Parts.mesh(p[1], level, p[2])


## The viewer's quality switch: Low = LOW, otherwise the level this soldier was made at.
func set_quality(low: bool) -> void:
	var level := SoldierV2Parts.LOW if low else _high_detail
	if level != detail:
		set_detail(level)


func set_camo(on: bool) -> void:
	_mat.set_shader_parameter("camo", 1.0 if on else 0.0)
