class_name PartCatalog
extends RefCounted
## Every SoldierPart under ROOT (one .tres per part, any depth, named <id>.tres), by id. The folders are listed once on
## first use, but a part (with its mesh and textures) is only loaded when first asked for: loading all of them up front
## took seconds, and one soldier wears about a dozen. ResourceLoader's listing also sees exported (remapped) resources.

const ROOT := "res://assets/characters/parts/"

static var _parts := {}
static var _paths := {}
static var _scanned := false


static func get_part(id: StringName) -> SoldierPart:
	_scan()
	if _parts.has(id):
		return _parts[id]
	var path: String = _paths.get(id, "")
	if path == "":
		return null
	var mode := ResourceLoader.CACHE_MODE_REPLACE_DEEP if _fresh else ResourceLoader.CACHE_MODE_REUSE
	var p: SoldierPart
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		p = ResourceLoader.load_threaded_get(path) as SoldierPart    # warmed by warm(): waits if still loading
	else:
		p = ResourceLoader.load(path, "", mode) as SoldierPart
	if p != null and p.id != id:
		push_warning("part %s has id %s; the file must be named after its id" % [path, p.id])
		p = null
	_parts[id] = p
	return p


static func all() -> Array[SoldierPart]:
	_scan()
	var out: Array[SoldierPart] = []
	for id in _paths:
		var p := get_part(id)
		if p != null:
			out.append(p)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out


static func for_slot(slot: StringName) -> Array[SoldierPart]:
	var out: Array[SoldierPart] = []
	for p in all():
		if String(slot) in p.slots:
			out.append(p)
	return out


static var _fresh := false


## Starts loading `ids` on background threads (e.g. the kit every player wears, when the franchise hub opens) so the
## first player card doesn't stall on them; get_part picks each up (waiting for it if it's still loading).
static func warm(ids: Array) -> void:
	_scan()
	for id in ids:
		var path: String = _paths.get(StringName(id), "")
		if path != "" and not _parts.has(StringName(id)) and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path, "", true)


## Forget the scan (after the fitter adds or changes a part). `fresh` also rereads every part (and its mesh and
## textures) from disk on the next scan instead of reusing what is already loaded; for tools/outfit_lab.gd.
static func reload(fresh := false) -> void:
	_parts.clear()
	_paths.clear()
	_scanned = false
	_fresh = fresh


static func _scan() -> void:
	if _scanned:
		return
	_scanned = true
	_scan_dir(ROOT)


static func _scan_dir(dir: String) -> void:
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with("/"):
			_scan_dir(dir + f)
		elif f.ends_with(".tres"):
			var id := StringName(f.get_basename())
			if _paths.has(id):
				push_warning("duplicate part id %s (%s)" % [id, dir + f])
			_paths[id] = dir + f
