class_name PropLibrary
extends RefCounted
## Registry: prop kind (and its variants) -> PropModel. A kind with no model, or whose models all refuse a
## given rect, simply is not here: PropSet reports "not handled" and Arena3D draws the procedural prop.
##   var lib := PropLibrary.new()
##   lib.register(PropModel.from_scene(&"container", "container_a", load("res://assets/props/container_a.glb")))
##   Arena3D.prop_library = lib          # null (default) = today's procedural arena, unchanged

var _models: Dictionary = {}   ## StringName -> Array of PropModel


func register(m: PropModel) -> PropModel:
	if PropSpec.DECALS.has(m.kind):
		push_warning("PropLibrary: %s is a floor decal, models are ignored" % m.kind)
		return m
	if not _models.has(m.kind):
		_models[m.kind] = []
	(_models[m.kind] as Array).append(m)
	return m


func has_kind(kind: StringName) -> bool:
	return _models.has(kind)


## Drops every variant of `kind` (a textured pack replacing the procedural ones).
func clear(kind: StringName) -> void:
	_models.erase(kind)


func kinds() -> Array:
	return _models.keys()


func variants(kind: StringName) -> Array:
	return _models.get(kind, [])


## The variant for a prop, or null (= draw it procedurally). The variant index follows the prop's position hash, and
## the point-mirrored copy (the other half of the field) takes the next variant, so mirrored pairs never look identical
## even when the sim kept the same kind for both (see ArenaMap.mirror_skin).
func pick(kind: StringName, r: Rect2, surface: String, hash_v: int) -> PropModel:
	var all: Array = _models.get(kind, [])
	if all.is_empty():
		return null
	var ok: Array = []
	for m: PropModel in all:
		if m.allows(r, surface):
			ok.append(m)
	if ok.is_empty():
		return null
	var side := 1 if r.get_center().x > 0.0 else 0
	return ok[((hash_v / 7) + side) % ok.size()]
