class_name SoldierLoadout
extends Resource
## What one soldier wears: slot -> SoldierPart id. Stores ids only, so a save stays valid when parts are refitted.
## A part filling several slots (a whole shirt: torso + both sleeves) is listed under each; equipping anything into one
## of them takes that part off all of them.

@export var parts := {}


static func of(ids: Array) -> SoldierLoadout:
	var l := SoldierLoadout.new()
	for id in ids:
		l.equip(id)
	return l


## Puts the part on (by id or SoldierPart), taking off whatever filled any of its slots. A part split into pieces
## (SoldierPart.split_into) is swapped for them first, so only the piece in the way comes off. False if it isn't
## catalogued.
func equip(part) -> bool:
	var p: SoldierPart = part if part is SoldierPart else PartCatalog.get_part(StringName(part))
	if p == null:
		push_warning("no part %s" % part)
		return false
	for s in p.slots:
		if parts.has(StringName(s)):
			_split_off(parts[StringName(s)], p.slots)
	for s in p.slots:
		parts[StringName(s)] = p.id
	emit_changed()
	return true


## Takes `id` off; if it splits into pieces (SoldierPart.split_into), the ones clear of `slots` stay on.
func _split_off(id: StringName, slots: PackedStringArray) -> void:
	var old := PartCatalog.get_part(id)
	take_off(id)
	if old == null:
		return
	for piece_id in old.split_into:
		var piece := PartCatalog.get_part(StringName(piece_id))
		if piece != null and piece.id != id and not Array(piece.slots).any(func(ps): return slots.has(ps)):
			for ps in piece.slots:
				parts[StringName(ps)] = piece.id


## Empties a slot. A part that splits keeps its other pieces on (clearing a sleeve of a whole shirt leaves its torso
## and other sleeve); one that doesn't comes off from every slot it fills.
func clear_slot(slot: StringName) -> void:
	if parts.has(slot):
		_split_off(parts[slot], PackedStringArray([slot]))
		emit_changed()


func take_off(id: StringName) -> void:
	for s in parts.keys():
		if parts[s] == id:
			parts.erase(s)
	emit_changed()


func part_in(slot: StringName) -> StringName:
	return parts.get(slot, &"")


## Each worn part once, sorted (stable for cache keys and saves).
func part_ids() -> Array[StringName]:
	var seen := {}
	for id in parts.values():
		seen[id] = true
	var out: Array[StringName] = []
	out.assign(seen.keys())
	out.sort_custom(func(a, b): return String(a) < String(b))
	return out


func to_dict() -> Dictionary:
	var d := {}
	for s in parts:
		d[String(s)] = String(parts[s])
	return d


static func from_dict(d: Dictionary) -> SoldierLoadout:
	var l := SoldierLoadout.new()
	for s in d:
		l.parts[StringName(s)] = StringName(d[s])
	return l
