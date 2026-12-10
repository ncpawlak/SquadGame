class_name PartCatalog
extends RefCounted
## Every SoldierPart under ROOT (one .tres per part, any depth), by id. Scanned once on first use; ResourceLoader's
## listing also sees exported (remapped) resources.

const ROOT := "res://assets/characters/parts/"

static var _parts := {}
static var _scanned := false


static func get_part(id: StringName) -> SoldierPart:
	_scan()
	return _parts.get(id)


static func all() -> Array[SoldierPart]:
	_scan()
	var out: Array[SoldierPart] = []
	out.assign(_parts.values())
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out


static func for_slot(slot: StringName) -> Array[SoldierPart]:
	var out: Array[SoldierPart] = []
	for p in all():
		if String(slot) in p.slots:
			out.append(p)
	return out


static var _fresh := false


## Forget the scan (after the fitter adds or changes a part). `fresh` also rereads every part (and its mesh and
## textures) from disk on the next scan instead of reusing what is already loaded; for tools/outfit_lab.gd.
static func reload(fresh := false) -> void:
	_parts.clear()
	_scanned = false
	_fresh = fresh


static func _scan() -> void:
	if _scanned:
		return
	_scanned = true
	_scan_dir(ROOT)
	_fresh = false


static func _scan_dir(dir: String) -> void:
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with("/"):
			_scan_dir(dir + f)
		elif f.ends_with(".tres"):
			var mode := ResourceLoader.CACHE_MODE_REPLACE_DEEP if _fresh else ResourceLoader.CACHE_MODE_REUSE
			var p := ResourceLoader.load(dir + f, "", mode) as SoldierPart
			if p == null:
				continue
			if _parts.has(p.id):
				push_warning("duplicate part id %s (%s)" % [p.id, dir + f])
			_parts[p.id] = p
