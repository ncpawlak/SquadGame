class_name CombineFacility
extends Node3D
## Combine 2.0 grey-box facility ("PSL Combine Center"): the concourse hub, five station loops plus the ruck gate, and
## the perimeter ruck track, built from primitives out of CombineStations data. Solids are StaticBody3D on layer 1.
##
## Later code reads it through named Marker3D anchors:
##   anchor(&"range", "booth_2"), anchor(&"concourse", "player_spawn"), anchor(&"hill", "hill_ring_a") ...
##   Every station has entry_gate, exit_gate, start_mark, coach and marker (the HUD objective point above its entry);
##   rifle stations also arms_rack, return_rack. No floating text: each area has a flat name sign (signs()), each
##   station a sliding door in both gates (set_door / door_closed).
##   npc_anchors(role) lists Marker3Ds (group "combine_npc_anchor") with metadata role, station, yaw (+ activity, armed...).
##   loop_points(id) is the station's one-way circuit, entry gate -> tasks -> exit gate, as world points.
## Usage: `var f := CombineFacility.create()` (builds immediately) or instance scenes/fps/combine/combine_facility.tscn.

const NPC_GROUP := &"combine_npc_anchor"
const C_IN := Color(0.2, 0.85, 0.35)
const C_OUT := Color(1.0, 0.6, 0.1)
const C_TASK := Color(0.25, 0.7, 1.0)
const C_START := Color(0.3, 0.95, 1.0)
const C_COACH := Color(1.0, 0.85, 0.2)
const LABEL_PIXEL := 0.03
const C_FRAME := Color(0.3, 0.32, 0.35)
const C_DOOR := Color(0.45, 0.47, 0.5)
const DOOR_HEIGHT := 3.0
const DOOR_TIME := 0.6
## Height of the objective marker point above each station entry.
const MARKER_HEIGHT := 4.2
## Station name signs: on the concourse wall beside the entry, centre this high.
const STATION_SIGN := Vector2(2.8, 0.8)
const SIGN_HEIGHT := 2.55
const AREA_SIGN := Vector2(1.9, 0.6)
## The concourse areas' post signs: name, face centre, yaw (the face looks along +Z rotated by yaw).
const CONCOURSE_SIGNS := [
	{"text": "Warm-Up", "pos": Vector3(-4.2, 2.2, -8.7), "yaw": 0.0},
	{"text": "Reload Bay", "pos": Vector3(-13.0, 2.2, -17.4), "yaw": 0.0},
	# The check-out kiosk in the middle of the concourse (CombineStations.KIOSK): one sign over each desk, facing out.
	{"text": "Check-Out", "pos": Vector3(0.0, 2.6, 6.26), "yaw": 0.0},
	{"text": "Check-Out", "pos": Vector3(0.0, 2.6, 1.74), "yaw": PI},
	{"text": "Check-Out", "pos": Vector3(2.26, 2.6, 4.0), "yaw": PI * 0.5},
	{"text": "Check-Out", "pos": Vector3(-2.26, 2.6, 4.0), "yaw": -PI * 0.5},
	{"text": "Scout Tables", "pos": Vector3(12.5, 2.4, 15.0), "yaw": PI},
]

## Draw each station's loop (green out of the hub, blue tasks, orange back) on the floor.
@export var show_loops := true
## Draw a small pin at each NPC anchor (grey prospects, green scouts, orange range officer).
@export var show_npc_pins := true
## Put a live, directed soldier (CombineNpcCrowd) on every NPC anchor. Off by default: ~30 Mixamo models are slow to
## load, so tests and fast builds keep the bare anchors. The pins hide when the soldiers are on.
@export var spawn_npcs := false

var _built := false
var _crowd: CombineNpcCrowd
var _pins_root: Node3D
var _mats: Dictionary = {}
var _station_nodes: Dictionary = {}
var _anchors: Dictionary = {}
var _loops_root: Node3D
var _npc_root: Node3D
var _doors: Dictionary = {}
var _signs: Array[Node3D] = []
var _cones: Dictionary = {}   # station id -> Array[Node3D] (tippable training cones)
var _sleds: Dictionary = {}   # station id -> Node3D (push sled)
var _jumbotron: JumbotronScreen


static func create(loops := true, pins := true, npcs := false) -> CombineFacility:
	var f := CombineFacility.new()
	f.name = "CombineFacility"
	f.show_loops = loops
	f.show_npc_pins = pins
	f.spawn_npcs = npcs
	f.build()
	return f


func _ready() -> void:
	if not _built:
		build()


func build() -> void:
	if _built:
		return
	_built = true
	_build_ground()
	var con := CombineStations.concourse()
	_anchors[&"concourse"] = {}
	var con_node := _build_area(con, "Concourse", con["walls"], &"concourse")
	add_child(con_node)
	_concourse_signs(con_node)
	var track := CombineStations.track()
	var track_node := Node3D.new()
	track_node.name = "Track"
	add_child(track_node)
	var solids := _solids(track_node)
	for w in track["walls"]:
		_wall(track_node, solids, w)
	for m in track["marks"]:
		_mark(track_node, m)
	var stations := Node3D.new()
	stations.name = "Stations"
	add_child(stations)
	for s in CombineStations.all():
		stations.add_child(_build_station(s))
	_npc_root = Node3D.new()
	_npc_root.name = "NpcAnchors"
	add_child(_npc_root)
	_pins_root = Node3D.new()
	_pins_root.name = "Pins"
	_npc_root.add_child(_pins_root)
	_add_npcs(con["npc"], &"concourse")
	for s in CombineStations.all():
		_add_npcs(s["npc"], s["id"])
	_loops_root = Node3D.new()
	_loops_root.name = "Loops"
	add_child(_loops_root)
	for s in CombineStations.all():
		_draw_loop(s)
	_loops_root.visible = show_loops
	if spawn_npcs:
		populate_npcs()


# --- Public API -------------------------------------------------------------------------------------------

## Spawns the directed NPCs (CombineNpcCrowd) on every anchor, once, and hides the pins. Returns the crowd.
func populate_npcs() -> CombineNpcCrowd:
	if _crowd != null:
		return _crowd
	_crowd = CombineNpcCrowd.new()
	_crowd.name = "NpcCrowd"
	add_child(_crowd)
	_crowd.obstacles = solid_boxes()
	_crowd.populate(npc_anchors())
	_crowd.set_lab_drill(true)
	_pins_root.visible = false
	return _crowd


## Every enabled box collider of the facility (walls, booths, tables, racks; not the doors), as boxes in the facility's
## space: what the NPCs' clips must keep clear of.
func solid_boxes() -> Array[AABB]:
	var out: Array[AABB] = []
	for n in find_children("*", "CollisionShape3D", true, false):
		var cs := n as CollisionShape3D
		var box := cs.shape as BoxShape3D
		if box == null or cs.disabled or String(cs.get_parent().name).begins_with("Door"):
			continue
		var xf := Transform3D.IDENTITY
		var k: Node = cs
		while k != self and k is Node3D:
			xf = (k as Node3D).transform * xf
			k = k.get_parent()
		out.append(xf * AABB(-box.size * 0.5, box.size))
	return out

## The NPC crowd, or null when NPCs were not spawned.
func npc_crowd() -> CombineNpcCrowd:
	return _crowd


## Passes a player event (player_good_rep, player_bad_rep, player_at_table) to every NPC; returns how many reacted.
func notify_npcs(event: StringName, active := true) -> int:
	return _crowd.notify(event, active) if _crowd != null else 0


func station_ids() -> Array:
	return CombineStations.ids()


func station_node(id: StringName) -> Node3D:
	return _station_nodes.get(id)


func anchor(id: StringName, anchor_name: String) -> Marker3D:
	return _anchors.get(id, {}).get(anchor_name)


func anchor_names(id: StringName) -> Array:
	return _anchors.get(id, {}).keys()


func npc_anchors(role: StringName = &"") -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	if _npc_root == null:
		return out
	for m in _npc_root.get_children():
		if m is Marker3D and m.is_in_group(NPC_GROUP) and (role == &"" or m.get_meta(&"role") == role):
			out.append(m)
	return out


func loop_points(id: StringName) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in CombineStations.find(id).get("loop", []):
		out.append(CombineStations.to_3d(p))
	return out


func set_loops_visible(v: bool) -> void:
	show_loops = v
	if _loops_root:
		_loops_root.visible = v


## The clear-day sky, sun and sky-lit environment for the game scene, viewers and screenshots (open-air: no roof).
static func add_environment(parent: Node) -> void:
	parent.add_child(CombineSky.sun())
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = CombineSky.environment()
	parent.add_child(we)

# --- Building ---------------------------------------------------------------------------------------------

func _build_ground() -> void:
	var outer: Rect2 = CombineStations.track()["outer"].grow(12.0)
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	add_child(body)
	var size := Vector3(outer.size.x, 1.0, outer.size.y)
	var center := Vector3(outer.get_center().x, -0.5, outer.get_center().y)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = center
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = center
	mi.material_override = _mat(Color(0.16, 0.17, 0.18))
	body.add_child(mi)


func _build_station(s: Dictionary) -> Node3D:
	var id: StringName = s["id"]
	_anchors[id] = {}
	var gaps: Array = [s["entry"], s["exit"]]
	gaps.append_array(s.get("extra_gaps", []))
	var walls := CombineStations.rect_walls(s["area"], CombineStations.WALL_H, gaps,
		s.get("wall_color", CombineStations.C_WALL))
	walls.append_array(s["walls"])
	var node := _build_area(s, _node_name(id), walls, id)
	node.set_meta(&"station_id", id)
	node.set_meta(&"title", s["title"])
	node.set_meta(&"rifle", s["rifle"])
	node.set_meta(&"number", s["number"])
	_station_nodes[id] = node
	_gate(node, s["entry"])
	_gate(node, s["exit"])
	_doors[id] = [_door(node, s["entry"]), _door(node, s["exit"])]
	_station_sign(node, s)
	var e: Vector2 = s["entry"]
	var inn := CombineStations.inward(e)
	_add_anchor(node.get_node("Anchors"), id, "marker", Vector3(e.x + inn.x * 0.4, MARKER_HEIGHT, e.y + inn.y * 0.4))
	_disc(node, CombineStations.to_3d(s["anchors"]["start_mark"]), 0.8, C_START)
	_disc(node, CombineStations.to_3d(s["anchors"]["coach"]), 0.45, C_COACH)
	var cones: Array[Node3D] = []
	for c in s.get("cones", []):
		cones.append(CombineGauntletProps.build_cone(node, CombineStations.to_3d(c)))
	_cones[id] = cones
	var sled = s["anchors"].get("sled")
	if sled is Vector3:
		_sleds[id] = CombineGauntletProps.build_sled(node, sled)
	for sp in s.get("spare_sleds", []):
		CombineGauntletProps.build_sled(node, sp)
	for pth in s.get("paths", []):
		CombineGauntletProps.build_path(node, pth["points"], pth["width"], pth.get("smooth", false), pth.get("alpha", 1.0))
	if id == &"lab":
		node.add_child(CombineLabProps.build(s))
	return node


## The station's tippable training cones, in course order (empty for stations without a cone course).
func cones(id: StringName) -> Array[Node3D]:
	var empty: Array[Node3D] = []
	return _cones.get(id, empty)


## The station's push sled, or null.
func sled(id: StringName) -> Node3D:
	return _sleds.get(id)


## Floor, walls, boxes, marks, labels, rings, mounds and anchors of one area (the concourse or a station).
func _build_area(d: Dictionary, node_name: String, walls: Array, id: StringName) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	var solids := _solids(node)
	var area: Rect2 = d["area"]
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "Floor"
	var fm := BoxMesh.new()
	fm.size = Vector3(area.size.x, 0.02, area.size.y)
	floor_mi.mesh = fm
	floor_mi.position = Vector3(area.get_center().x, 0.01, area.get_center().y)
	floor_mi.material_override = _mat(d["floor"])
	node.add_child(floor_mi)
	for w in walls:
		_wall(node, solids, w)
	for b in d.get("boxes", []):
		_box(node, solids if b["solid"] else null, b["pos"], b["size"], b["color"], 0.0, b.get("glow", false))
	for m in d.get("marks", []):
		_mark(node, m)
	for l in d.get("labels", []):
		_text(node, l["pos"], l["text"], l["size"], l["billboard"], l["color"])
	for r in d.get("rings", []):
		_ring(node, r)
	for m in d.get("mounds", []):
		_mound(node, solids, m)
	var anchors_node := Node3D.new()
	anchors_node.name = "Anchors"
	node.add_child(anchors_node)
	for k in d.get("anchors", {}):
		_add_anchor(anchors_node, id, k, CombineStations.to_3d(d["anchors"][k]))
	return node


func _add_anchor(parent: Node3D, id: StringName, anchor_name: String, pos: Vector3, yaw := 0.0) -> Marker3D:
	var m := Marker3D.new()
	m.name = anchor_name
	m.position = pos
	m.rotation.y = yaw
	m.set_meta(&"station", id)
	parent.add_child(m)
	_anchors[id][anchor_name] = m
	return m


func _solids(parent: Node3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Solids"
	body.collision_layer = 1
	parent.add_child(body)
	return body


## A wall line split around its gaps; each piece is a box with a collider.
func _wall(parent: Node3D, solids: StaticBody3D, w: Dictionary) -> void:
	var a: Vector2 = w["a"]
	var b: Vector2 = w["b"]
	var length := a.distance_to(b)
	if length < 0.01:
		return
	var dir := (b - a) / length
	var cuts: Array = []
	for g: Vector2 in w["gaps"]:
		var t := (g - a).dot(dir)
		var off := absf((g - a).cross(dir))
		if off < 0.4 and t > -0.01 and t < length + 0.01:
			cuts.append(Vector2(t - w["gap_w"] * 0.5, t + w["gap_w"] * 0.5))
	cuts.sort_custom(func(p, q): return p.x < q.x)
	var t0 := 0.0
	var pieces: Array = []
	for c: Vector2 in cuts:
		if c.x > t0:
			pieces.append(Vector2(t0, c.x))
		t0 = maxf(t0, c.y)
	if t0 < length:
		pieces.append(Vector2(t0, length))
	var th: float = w["t"]
	var h: float = w["h"]
	for p: Vector2 in pieces:
		var s0 := p.x - (th * 0.5 if p.x <= 0.001 else 0.0)
		var s1 := p.y + (th * 0.5 if p.y >= length - 0.001 else 0.0)
		if s1 - s0 < 0.05:
			continue
		var mid := a + dir * (s0 + s1) * 0.5
		_box(parent, solids, Vector3(mid.x, h * 0.5, mid.y), Vector3(th, h, s1 - s0), w["color"], atan2(dir.x, dir.y))


func _box(parent: Node3D, solids: StaticBody3D, pos: Vector3, size: Vector3, color: Color, yaw := 0.0,
		glow := false) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation.y = yaw
	mi.material_override = _mat(color, glow)
	parent.add_child(mi)
	if solids != null:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.position = pos
		cs.rotation.y = yaw
		solids.add_child(cs)


func _mark(parent: Node3D, m: Dictionary) -> void:
	var p: Vector2 = m["pos"]
	var sz: Vector2 = m["size"]
	_box(parent, null, Vector3(p.x, CombineStations.ground_height(p.x, p.y) + 0.03, p.y), Vector3(sz.x, 0.01, sz.y), m["color"])


func _text(parent: Node3D, pos: Vector3, text: String, size: int, billboard: bool, color: Color, yaw := 0.0,
		pixel := LABEL_PIXEL, wrap_m := 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	if wrap_m > 0.0:
		l.width = wrap_m / pixel
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.outline_size = 10
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	l.rotation.y = yaw
	l.double_sided = true
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(l)
	return l


func _disc(parent: Node3D, pos: Vector3, radius: float, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.04
	cm.radial_segments = 32
	mi.mesh = cm
	mi.position = pos + Vector3(0, 0.06, 0)
	mi.material_override = _mat(color, true)
	parent.add_child(mi)


func _ring(parent: Node3D, r: Dictionary) -> void:
	var p: Vector2 = r["pos"]
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r["radius"] - 0.18
	tm.outer_radius = r["radius"] + 0.18
	tm.rings = 48
	mi.mesh = tm
	mi.position = Vector3(p.x, CombineStations.ground_height(p.x, p.y) + 0.06, p.y)
	mi.scale = Vector3(1, 0.3, 1)
	mi.material_override = _mat(r["color"], true)
	parent.add_child(mi)


## The Hill berm: a truncated cone, walkable (slope ~14 degrees) with a convex collider.
func _mound(parent: Node3D, solids: StaticBody3D, m: Dictionary) -> void:
	var p: Vector2 = m["pos"]
	var cm := CylinderMesh.new()
	cm.top_radius = m["r_top"]
	cm.bottom_radius = m["r_bottom"]
	cm.height = m["h"]
	cm.radial_segments = 48
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = "Berm"
	mi.mesh = cm
	mi.position = Vector3(p.x, m["h"] * 0.5, p.y)
	mi.material_override = _mat(CombineStations.C_BERM)
	parent.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = cm.create_convex_shape()
	cs.position = mi.position
	solids.add_child(cs)


## A plain steel doorway frame (two posts and a header) around gate `g`.
func _gate(parent: Node3D, g: Vector2) -> void:
	var inn := CombineStations.inward(g)
	var side := Vector2(inn.y, -inn.x)
	var w := CombineStations.GATE_WIDTH
	for k in [-1.0, 1.0]:
		var q: Vector2 = g + side * (w * 0.5 + 0.05) * k
		_box(parent, null, Vector3(q.x, DOOR_HEIGHT * 0.5, q.y), Vector3(0.36, DOOR_HEIGHT, 0.36), C_FRAME)
	_box(parent, null, Vector3(g.x, DOOR_HEIGHT + 0.1, g.y), Vector3(0.36, 0.2, w + 0.46), C_FRAME, atan2(side.x, side.y))


## A sliding door in gate `g`: a solid panel that slides sideways into the wall when open. Starts open.
func _door(parent: Node3D, g: Vector2) -> StaticBody3D:
	var inn := CombineStations.inward(g)
	var side := Vector2(inn.y, -inn.x)
	var w := CombineStations.GATE_WIDTH
	var body := StaticBody3D.new()
	body.name = "Door"
	body.collision_layer = 1
	body.rotation.y = atan2(side.x, side.y)
	body.set_meta(&"closed_pos", Vector3(g.x, 0, g.y))
	body.set_meta(&"open_pos", Vector3(g.x + side.x * w, 0, g.y + side.y * w))
	body.position = body.get_meta(&"open_pos")
	var size := Vector3(0.1, DOOR_HEIGHT, w)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position.y = size.y * 0.5
	cs.disabled = true
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position.y = size.y * 0.5
	mi.material_override = _mat(C_DOOR)
	body.add_child(mi)
	parent.add_child(body)
	return body


## The station's name sign on the concourse wall beside its entry (on the side away from its exit), facing the hub.
func _station_sign(parent: Node3D, s: Dictionary) -> void:
	var e: Vector2 = s["entry"]
	var inn := CombineStations.inward(e)
	var away := (e - (s["exit"] as Vector2)).normalized()
	var p := e + away * (CombineStations.GATE_WIDTH * 0.5 + STATION_SIGN.x * 0.5 + 0.4) + inn * 0.16
	_signs.append(CombineSign.build(parent, String(s["title"]).to_lower().capitalize(), Vector3(p.x, SIGN_HEIGHT, p.y),
		atan2(inn.x, inn.y), STATION_SIGN))


## Free-standing post signs naming the concourse areas.
func _concourse_signs(parent: Node3D) -> void:
	for d in CONCOURSE_SIGNS:
		var pos: Vector3 = d["pos"]
		var yaw: float = d["yaw"]
		var face := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
		var side := Vector3(face.z, 0, -face.x)
		for k in [-1.0, 1.0]:
			var q: Vector3 = pos - face * 0.05 + side * (AREA_SIGN.x * 0.5 - 0.1) * k
			_box(parent, null, Vector3(q.x, pos.y * 0.5, q.z), Vector3(0.08, pos.y, 0.08), C_FRAME)
		_signs.append(CombineSign.build(parent, d["text"], pos, yaw, AREA_SIGN))


## Every area-name sign (stations and concourse areas).
func signs() -> Array[Node3D]:
	return _signs


## Closes (or opens) both doors of station `id`. Animated doors slide over DOOR_TIME; the collider follows at once.
func set_door(id: StringName, closed: bool, animate := true) -> void:
	for d: StaticBody3D in _doors.get(id, []):
		d.set_meta(&"closed", closed)
		(d.get_child(0) as CollisionShape3D).disabled = not closed
		var target: Vector3 = d.get_meta(&"closed_pos" if closed else &"open_pos")
		if animate and d.is_inside_tree():
			d.create_tween().tween_property(d, "position", target, DOOR_TIME).set_trans(Tween.TRANS_SINE)
		else:
			d.position = target


func door_closed(id: StringName) -> bool:
	var ds: Array = _doors.get(id, [])
	return not ds.is_empty() and bool((ds[0] as Node).get_meta(&"closed", false))


## The two door bodies of station `id` (entry, exit).
func doors(id: StringName) -> Array:
	return _doors.get(id, [])

## Puts a live JumbotronScreen on the concourse jumbotron (replacing the placeholder text). Returns the screen.
func attach_jumbotron() -> JumbotronScreen:
	if _jumbotron != null:
		return _jumbotron
	var con := get_node_or_null("Concourse")
	var mesh: MeshInstance3D = null
	for n in con.find_children("*", "MeshInstance3D", true, false):
		var bm := (n as MeshInstance3D).mesh as BoxMesh
		if bm != null and bm.size.x >= 12.0 and bm.size.y >= 5.0 and bm.size.z < 1.0:
			mesh = n
			break
	if mesh == null:
		return null
	var half := (mesh.mesh as BoxMesh).size * 0.5
	for l in con.find_children("*", "Label3D", true, false):
		var d: Vector3 = (l as Label3D).position - mesh.position
		if absf(d.x) < half.x and absf(d.y) < half.y and absf(d.z) < 1.0:
			l.visible = false
	_jumbotron = JumbotronScreen.attach(mesh)
	return _jumbotron


## The live jumbotron screen, or null before attach_jumbotron.
func jumbotron() -> JumbotronScreen:
	return _jumbotron


func _add_npcs(list: Array, station: StringName) -> void:
	for n in list:
		var extra: Dictionary = n["extra"]
		var p: Vector2 = n["pos"]
		var role: StringName = n["role"]
		var m := Marker3D.new()
		m.name = "%s_%02d" % [role, npc_anchors(role).size()]
		var y: float = extra.get("y", CombineStations.ground_height(p.x, p.y))
		m.position = Vector3(p.x, y, p.y)
		m.rotation.y = n["yaw"]
		m.set_meta(&"role", role)
		m.set_meta(&"station", StringName(extra.get("station", station)))
		m.set_meta(&"yaw", n["yaw"])
		for k in extra:
			if k != "station":
				m.set_meta(StringName(k), extra[k])
		m.add_to_group(NPC_GROUP)
		_npc_root.add_child(m)
		if role == CombineStations.ROLE_SEATED_SCOUT or role == CombineStations.ROLE_SEATED_RECRUIT:
			m.set_meta(&"seat_height", CombineStations.SEAT_HEIGHT)
		if role == CombineStations.ROLE_SEATED_SCOUT:
			_chair(m.position, n["yaw"])
		if show_npc_pins:
			_npc_pin(m.position, role)


## A grey-box chair whose seat top sits at SEAT_HEIGHT under a seated_scout anchor; the backrest is behind (+Z local).
func _chair(pos: Vector3, yaw: float) -> void:
	var sh := CombineStations.SEAT_HEIGHT
	var rot := Basis(Vector3.UP, yaw)
	var c := Color(0.2, 0.2, 0.22)
	_box(_npc_root, null, pos + Vector3(0, sh * 0.5, 0), Vector3(0.5, sh, 0.5), c, yaw)
	_box(_npc_root, null, pos + rot * Vector3(0, sh + 0.35, 0.23), Vector3(0.5, 0.7, 0.06), c, yaw)


func _npc_pin(pos: Vector3, role: StringName) -> void:
	var color := Color(0.75, 0.75, 0.78)
	var h := 1.7
	var base := 0.0
	if role == CombineStations.ROLE_STANDING_SCOUT or role == CombineStations.ROLE_SEATED_SCOUT:
		color = Color(0.45, 0.6, 0.3)
	elif role == CombineStations.ROLE_RANGE_OFFICER or role == CombineStations.ROLE_HOUSE_INSTRUCTOR:
		color = C_OUT
	elif role == CombineStations.ROLE_OPFOR_OUT:
		color = Color(0.8, 0.25, 0.25)
	if role == CombineStations.ROLE_SEATED_SCOUT or role == CombineStations.ROLE_SEATED_RECRUIT:
		h = 1.0
		base = CombineStations.SEAT_HEIGHT
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.28
	cm.height = h
	mi.mesh = cm
	mi.position = pos + Vector3(0, base + h * 0.5, 0)
	mi.material_override = _mat(color)
	mi.name = "Pin"
	_pins_root.add_child(mi)


## The station loop on the floor: first leg green (out of the hub), task legs blue, last leg orange (back to the hub).
func _draw_loop(s: Dictionary) -> void:
	var pts: Array = s["loop"]
	var root := Node3D.new()
	root.name = _node_name(s["id"])
	_loops_root.add_child(root)
	for i in range(1, pts.size()):
		var color := C_TASK
		if i == 1:
			color = C_IN
		elif i == pts.size() - 1:
			color = C_OUT
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var n := maxi(1, ceili(a.distance_to(b) / 2.0))
		for k in n:
			var p := a.lerp(b, float(k) / n)
			var q := a.lerp(b, float(k + 1) / n)
			var mid := (p + q) * 0.5
			var y := (CombineStations.ground_height(p.x, p.y) + CombineStations.ground_height(q.x, q.y)) * 0.5
			var d := q - p
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.35, 0.02, d.length() * 0.8)
			mi.mesh = bm
			mi.position = Vector3(mid.x, y + 0.07, mid.y)
			var rise := CombineStations.ground_height(q.x, q.y) - CombineStations.ground_height(p.x, p.y)
			mi.rotation = Vector3(-atan2(rise, d.length()), atan2(d.x, d.y), 0)
			mi.material_override = _mat(color, true)
			root.add_child(mi)


func _mat(color: Color, glow := false) -> StandardMaterial3D:
	var key := "%s|%s" % [color.to_html(), glow]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if glow:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


static func _node_name(id: StringName) -> String:
	return String(id).to_pascal_case()
