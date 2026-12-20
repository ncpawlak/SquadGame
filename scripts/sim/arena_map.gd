class_name ArenaMap
extends RefCounted
## One field, in metres with (0, 0) at the middle of the hill. Every team has its own home field
## (data/fields.json, authored once by tools/build_fields.gd); teams without one play on the legacy
## crate layout. Team 0 (the home side) spawns on the left (-x) facing right; team 1 is the point
## reflection (x, y) -> (-x, -y), so "left" for either team is the same side relative to its own facing.
##
## A field is a list of props (see KINDS). Every prop blocks movement; tall ones (walls, buildings,
## containers) also block line of sight and low ones (cars, dumpsters, sandbags) give a soldier
## hugging them cover (shots crossing one are less likely to hit). Fences only block movement.
## Every layout is symmetric (point reflection, or both axes for "quad"), so neither side or flank
## is favoured. Movement uses straight lines where clear, otherwise a precomputed waypoint graph
## around obstacle corners (built once per field, lazily).

const HALF := Vector2(48.0, 30.0)
const SOLDIER_RADIUS := 0.8
## Nav nodes sit this far out from each obstacle corner.
const NODE_MARGIN := 1.7
const HILL := Rect2(-5.0, -5.0, 10.0, 10.0)
const FIELDS_PATH := "res://data/fields.json"

## Floor surfaces (cosmetic for now; weather depends on the home climate, not the surface).
const SURFACES: Array[String] = ["asphalt", "concrete", "turf", "sand"]

## Prop kinds: tall = blocks sight, cover = shots across it are less likely to hit.
## The empty entries are floor decals only (no collision): interior floor, grass, boards, dirt and
## shallow water.
const KINDS := {
	&"wall": {"tall": true, "cover": false},
	&"pillar": {"tall": true, "cover": false},
	&"container": {"tall": true, "cover": false},
	&"bleachers": {"tall": true, "cover": false},
	&"tree": {"tall": true, "cover": false},
	&"hedge": {"tall": true, "cover": false},
	&"car": {"tall": false, "cover": true},
	&"truck": {"tall": false, "cover": true},
	&"bus": {"tall": false, "cover": true},
	&"dumpster": {"tall": false, "cover": true},
	&"barrels": {"tall": false, "cover": true},
	&"sandbags": {"tall": false, "cover": true},
	&"barrier": {"tall": false, "cover": true},
	&"stall": {"tall": false, "cover": true},
	&"crate": {"tall": false, "cover": true},
	&"planter": {"tall": false, "cover": true},
	&"dugout": {"tall": false, "cover": true},
	&"boat": {"tall": false, "cover": true},
	&"cabana": {"tall": false, "cover": true},
	&"hay": {"tall": false, "cover": true},
	&"table": {"tall": false, "cover": true},
	&"fence": {"tall": false, "cover": false},
	&"pad": {}, &"grass": {}, &"boards": {}, &"dirt": {}, &"water": {},
}

## Each team starts in a zone behind a vertical line this far from the middle (x = +-START_X).
const START_X := 35.0

## Props whose look is part of the place (structure, containers, trees, hedges, stands) are never re-skinned.
const FIXED_SKINS: Array[StringName] = [&"wall", &"fence", &"bleachers", &"hedge", &"container", &"tree"]

## Cover-equivalent skins. The reflected copy of a prop keeps its footprint and class, so cover is
## identical on both sides, but it is drawn as something else from the same group. Themed kinds
## (boats, dugouts, stalls, cabanas, hay) only ever appear as authored, never as a swap.
const SKINS_COVER_LONG: Array[StringName] = [&"car", &"truck", &"sandbags", &"barrier", &"barrels", &"crate", &"planter"]
const SKINS_COVER_COMPACT: Array[StringName] = [&"dumpster", &"crate", &"planter", &"barrels", &"table"]
const SKINS_TALL_COMPACT: Array[StringName] = [&"pillar", &"wall"]

## The legacy field: one quadrant (x < 0, y < 0) as [center, size], mirrored on both axes.
const _WALLS_Q := [
	[Vector2(-30, -13), Vector2(2, 8)],
	[Vector2(-14, -6), Vector2(2, 7)],
	[Vector2(-12, -22), Vector2(10, 2)],
]
const _CRATES_Q := [
	[Vector2(-37, -8), Vector2(3, 3)],
	[Vector2(-22, -17), Vector2(3, 3)],
	[Vector2(-7.5, -12), Vector2(3, 2)],
	[Vector2(-22, -2.5), Vector2(2.5, 2.5)],
	[Vector2(0, -9), Vector2(4, 2)],
]

## Spawn, hold and overwatch spots per slot live in Scheme.LAYOUTS (team-0 frame).
## Left flex's flank route (right flex mirrors it on y), walked as flank progress builds.
const FLANK := [Vector2(-32, -26.5), Vector2(-12, -26.5), Vector2(10, -18.5)]

static var _cache: Dictionary = {}
static var _fields_json: Dictionary = {}
static var _fields_loaded := false

var id := "legacy"
var venue := "Proving Grounds"
var surface := "concrete"
## Every prop, mirrored: {"k": StringName, "rect": Rect2, "color": String}.
var props: Array[Dictionary] = []
var walls: Array[Rect2] = []  # tall: block sight
var crates: Array[Rect2] = []  # low cover
var obstacles: Array[Rect2] = []  # everything that blocks movement
## Obstacles grown by the soldier radius (for movement).
var _grown: Array[Rect2] = []
var nodes: Array[Vector2] = []
var _dist: Array = []  # Array[PackedFloat32Array]
var _next: Array = []  # Array[PackedInt32Array]
var _built := false
var _vis_cache: Dictionary = {}
var _goal_cache: Dictionary = {}
## Spots hugging each obstacle side, for soldiers looking for cover.
var cover_spots: Array[Vector2] = []


# --- construction ----------------------------------------------------------------

## Team-frame point `t` (0..1) along the flank route; `right` mirrors it to the other side.
static func flank_point(t: float, right: bool) -> Vector2:
	var seg_count := FLANK.size() - 1
	var f := clampf(t, 0.0, 1.0) * seg_count
	var i := mini(int(f), seg_count - 1)
	var p: Vector2 = (FLANK[i] as Vector2).lerp(FLANK[i + 1], f - i)
	return Vector2(p.x, -p.y) if right else p


## The field a team plays its home games on (the legacy layout if it has none).
static func for_team(abbrev: String) -> ArenaMap:
	if _cache.has(abbrev):
		return _cache[abbrev]
	if abbrev == LAB_ID:
		return meshy_lab()
	_load_json()
	var field: ArenaMap
	if _fields_json.has(abbrev):
		field = from_data(abbrev, _fields_json[abbrev])
	else:
		field = legacy()
	_cache[abbrev] = field
	return field


## Abbreviations that have an authored field.
static func authored() -> Array:
	_load_json()
	return _fields_json.keys()


static func legacy() -> ArenaMap:
	if _cache.has(""):
		return _cache[""]
	var field := ArenaMap.new()
	for e in _WALLS_Q:
		field._add_quad(&"wall", e[0], e[1])
	for e in _CRATES_Q:
		field._add_quad(&"crate", e[0], e[1])
	_cache[""] = field
	return field


## Id of meshy_lab(): never in data/fields.json, so no team plays on it (for_team) and it is out of league rotation.
const LAB_ID := "meshy_lab"

## Live-fire test field (tools, tests): a small layout of only the textured Meshy props (jersey barriers, concrete pillars,
## wooden crates, steel drums and drum walls), mirrored exactly (no re-skin). Draw and collide it with
## PropsMeshy.lab_library() so the walls are drum walls.
static func meshy_lab() -> ArenaMap:
	if _cache.has(LAB_ID):
		return _cache[LAB_ID]
	var field := from_data(LAB_ID, {"name": "Meshy Lab", "surface": "concrete", "vary": false, "props": [
		{"k": "barrier", "x": -20, "y": -8, "w": 6, "h": 1},
		{"k": "barrier", "x": -12, "y": 12, "w": 1, "h": 4},
		{"k": "pillar", "x": -9, "y": -4, "w": 2, "h": 2},
		{"k": "pillar", "x": -26, "y": 14, "w": 2, "h": 2},
		{"k": "crate", "x": -16, "y": 0, "w": 2.2, "h": 2.2},
		{"k": "crate", "x": -30, "y": -18, "w": 3, "h": 2},
		{"k": "barrels", "x": -22, "y": 6, "w": 3.2, "h": 1.6},
		{"k": "barrels", "x": -6, "y": 12, "w": 1.6, "h": 1.6},
		{"k": "wall", "x": -14, "y": -16, "w": 6, "h": 1.6},
		{"k": "wall", "x": -30, "y": 4, "w": 1.6, "h": 6},
	]})
	_cache[LAB_ID] = field
	return field


## The kind a prop's reflection is drawn as: same class (tall or low cover) and aspect, so the
## footprint and cover value match, but a different object. Walls, fences and decals stay as they are.
static func mirror_skin(kind: StringName, c: Vector2, size: Vector2, surface := "concrete") -> StringName:
	var def: Dictionary = KINDS[kind]
	if def.is_empty() or kind in FIXED_SKINS:
		return kind
	var long := maxf(size.x, size.y)
	var short := minf(size.x, size.y)
	var elongated := long >= short * 2.2
	var pool: Array[StringName] = []
	if def["tall"]:
		if not elongated:
			pool = SKINS_TALL_COMPACT
	else:
		pool = SKINS_COVER_LONG if elongated else SKINS_COVER_COMPACT
	var options: Array[StringName] = []
	for k in pool:
		if k != kind:
			options.append(k)
	# Greenery only grows on turf and sand.
	if def["tall"] and not elongated and (surface == "turf" or surface == "sand"):
		options.append(&"tree")
	if options.is_empty():
		return kind
	var h := (int(roundf(c.x * 10.0)) * 73856093) ^ (int(roundf(c.y * 10.0)) * 19349663)
	return options[absi(h) % options.size()]


## A field from its authored entry: {name, surface, sym, props: [{k, x, y, w, h, c?}]}. Props are
## listed once and reflected here ("point" by default, "quad" for both axes). Reflected copies are
## re-skinned (see mirror_skin) unless the entry says "vary": false.
static func from_data(abbrev: String, d: Dictionary) -> ArenaMap:
	var field := ArenaMap.new()
	field.id = abbrev
	field.venue = d.get("name", abbrev)
	field.surface = d.get("surface", "concrete")
	var quad: bool = d.get("sym", "point") == "quad"
	var vary: bool = d.get("vary", true)
	for p in d.get("props", []):
		var kind := StringName(p["k"])
		var c := Vector2(p["x"], p["y"])
		var size := Vector2(p["w"], p["h"])
		var color: String = p.get("c", "")
		if quad:
			field._add_quad(kind, c, size, color)
		else:
			field._add_prop(kind, c, size, color)
			field._add_prop(mirror_skin(kind, c, size, field.surface) if vary else kind, -c, size, color)
	return field


static func _load_json() -> void:
	if _fields_loaded:
		return
	_fields_loaded = true
	if not FileAccess.file_exists(FIELDS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIELDS_PATH))
	if parsed is Dictionary:
		_fields_json = parsed


func _add_quad(kind: StringName, c: Vector2, size: Vector2, color := "") -> void:
	for m in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		_add_prop(kind, c * m, size, color)


## Adds a prop unless an identical one (a prop on a mirror axis) is already there.
func _add_prop(kind: StringName, c: Vector2, size: Vector2, color := "") -> void:
	if not KINDS.has(kind):
		push_error("unknown prop kind %s" % kind)
		return
	var r := Rect2(c - size / 2.0, size)
	for p in props:
		if p["k"] == kind and (p["rect"] as Rect2).is_equal_approx(r):
			return
	props.append({"k": kind, "rect": r, "color": color})
	var def: Dictionary = KINDS[kind]
	if def.is_empty():
		return
	obstacles.append(r)
	if def["tall"]:
		walls.append(r)
	elif def["cover"]:
		crates.append(r)


func ensure_built() -> void:
	if _built:
		return
	_built = true
	for r in obstacles:
		_grown.append(r.grow(SOLDIER_RADIUS))
	_build_nav()
	_build_cover_spots()


# --- geometry --------------------------------------------------------------------

## Team frame -> world (team 1 is the point reflection).
static func world(team: int, p: Vector2) -> Vector2:
	return p if team == 0 else -p


static func in_bounds(p: Vector2, r := SOLDIER_RADIUS) -> bool:
	return absf(p.x) <= HALF.x - r and absf(p.y) <= HALF.y - r


## True if a soldier centred at p overlaps an obstacle or the map edge.
func blocked(p: Vector2) -> bool:
	if not in_bounds(p):
		return true
	for r in _grown:
		if r.has_point(p):
			return true
	return false


## True if world point p is inside `team`'s own spawn zone (behind x = -+START_X). Soldiers there
## can't be fired upon.
static func in_spawn_zone(team: int, p: Vector2) -> bool:
	return p.x <= -START_X if team == 0 else p.x >= START_X


static func on_hill(p: Vector2) -> bool:
	return HILL.has_point(p)


## Tall props block sight; low ones don't.
func line_of_sight(a: Vector2, b: Vector2) -> bool:
	var box := _seg_box(a, b)
	for r in walls:
		if r.intersects(box, true) and seg_hits_rect(a, b, r):
			return false
	return true


## Where a shot from a to b stops: b, or the point where it first enters a sight-blocking prop.
func sight_end(a: Vector2, b: Vector2) -> Vector2:
	var best := 2.0
	var box := _seg_box(a, b)
	for r in walls:
		if r.intersects(box, true):
			var t := seg_entry(a, b, r)
			if t >= 0.0 and t < best:
				best = t
	return b if best > 1.0 else a.lerp(b, best)


## Fraction along a->b where the segment first enters rect r, or -1 if it misses.
static func seg_entry(a: Vector2, b: Vector2, r: Rect2) -> float:
	var lo := r.position
	var hi := r.end
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var da: float = d[axis]
		var pa: float = a[axis]
		if absf(da) < 0.000001:
			if pa < lo[axis] or pa > hi[axis]:
				return -1.0
		else:
			var ta := (lo[axis] - pa) / da
			var tb := (hi[axis] - pa) / da
			t0 = maxf(t0, minf(ta, tb))
			t1 = minf(t1, maxf(ta, tb))
			if t0 > t1:
				return -1.0
	return t0


## A shot from a to b crosses low cover (the target is behind it).
func through_cover(a: Vector2, b: Vector2) -> bool:
	var box := _seg_box(a, b)
	for r in crates:
		if r.intersects(box, true) and seg_hits_rect(a, b, r):
			return true
	return false


## Straight walk from a to b doesn't clip any obstacle.
func walk_clear(a: Vector2, b: Vector2) -> bool:
	var box := _seg_box(a, b)
	for r in _grown:
		if r.intersects(box, true) and seg_hits_rect(a, b, r):
			return false
	return true


## The segment's bounding box (a cheap native pre-check before the exact segment test).
static func _seg_box(a: Vector2, b: Vector2) -> Rect2:
	return Rect2(minf(a.x, b.x), minf(a.y, b.y), absf(b.x - a.x), absf(b.y - a.y))


## Liang-Barsky segment vs axis-aligned rect.
static func seg_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	var lo := r.position
	var hi := r.end
	if (a.x < lo.x and b.x < lo.x) or (a.x > hi.x and b.x > hi.x) \
			or (a.y < lo.y and b.y < lo.y) or (a.y > hi.y and b.y > hi.y):
		return false
	var dx := b.x - a.x
	var dy := b.y - a.y
	var t0 := 0.0
	var t1 := 1.0
	if absf(dx) < 0.000001:
		if a.x < lo.x or a.x > hi.x:
			return false
	else:
		var ta := (lo.x - a.x) / dx
		var tb := (hi.x - a.x) / dx
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return false
	if absf(dy) < 0.000001:
		if a.y < lo.y or a.y > hi.y:
			return false
	else:
		var ta := (lo.y - a.y) / dy
		var tb := (hi.y - a.y) / dy
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return false
	return true


# --- navigation -----------------------------------------------------------------

func _build_nav() -> void:
	for r in obstacles:
		var g := r.grow(NODE_MARGIN)
		for p in [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]:
			if not blocked(p):
				nodes.append(p)
	var n := nodes.size()
	for i in n:
		var d := PackedFloat32Array()
		var nx := PackedInt32Array()
		d.resize(n)
		nx.resize(n)
		for j in n:
			d[j] = 0.0 if i == j else INF
			nx[j] = j if i == j else -1
		_dist.append(d)
		_next.append(nx)
	for i in n:
		var di: PackedFloat32Array = _dist[i]
		var ni: PackedInt32Array = _next[i]
		for j in n:
			if i != j and walk_clear(nodes[i], nodes[j]):
				di[j] = nodes[i].distance_to(nodes[j])
				ni[j] = j
		_dist[i] = di
		_next[i] = ni
	for k in n:
		var dk: PackedFloat32Array = _dist[k]
		for i in n:
			var di: PackedFloat32Array = _dist[i]
			var dik := di[k]
			if dik == INF:
				continue
			var ni: PackedInt32Array = _next[i]
			for j in n:
				var alt := dik + dk[j]
				if alt < di[j]:
					di[j] = alt
					ni[j] = ni[k]
			_dist[i] = di
			_next[i] = ni


## Next point to walk toward on the way from `from` to `to`: `to` itself when the straight line is
## clear, otherwise the first waypoint of the shortest route through the nav graph. Visibility
## from 1 m cells and per-goal-cell route costs are cached, so planning stays cheap. A soldier who
## can't see any nav node (tucked into a dead-end pocket) first steps somewhere that can, so he
## never just walks into a wall.
func next_waypoint(from: Vector2, to: Vector2) -> Vector2:
	if walk_clear(from, to):
		return to
	var costs := _goal_costs(to)
	var candidates := _visible_nodes(from)
	for a in nodes.size():
		if from.distance_squared_to(nodes[a]) < ON_NODE * ON_NODE:
			# Standing on a node: carry on along its route rather than turning back.
			var ahead := _along_route(from, a, costs, to)
			if ahead != Vector2.INF:
				return ahead
			# Its graph neighbours are walkable even when the cell centre can't see them.
			var row: PackedInt32Array = _next[a]
			candidates = candidates.duplicate()
			for b in nodes.size():
				if b != a and row[b] == b:
					candidates.append(b)
			break
	var best_node := _best_node(from, candidates, costs)
	if best_node == -1:
		# The cell's view was wrong for this exact spot: check from the spot itself.
		best_node = _best_node(from, _nodes_seen_from(from), costs)
	if best_node != -1:
		# Already partway along the route edge out of that node: keep going instead of turning back.
		var nxt := _route_next(best_node, costs, to)
		if nxt != Vector2.INF and _on_segment(from, nodes[best_node], nxt):
			var ahead := _along_route(from, best_node, costs, to)
			if ahead != Vector2.INF:
				return ahead
		return nodes[best_node]
	var step := _escape_step(from, costs)
	return step if step != Vector2.INF else to


## Cheapest candidate node to head for (walkable from this exact spot), or -1.
func _best_node(from: Vector2, candidates: PackedInt32Array, costs: PackedFloat32Array) -> int:
	# The cheapest walkable candidate, the earliest in `candidates` among equal costs. Costs are cheap and the
	# walk test is not, so take candidates in cost order and stop at the first walkable one (same pick as testing
	# every candidate that beats the best so far).
	var cand_cost := PackedFloat64Array()
	var cand_node := PackedInt32Array()
	for a in candidates:
		var da := from.distance_to(nodes[a])
		# Standing on a node: route through its neighbours instead of back to it.
		if da < ON_NODE:
			continue
		cand_cost.append(da + costs[a])
		cand_node.append(a)
	var live := cand_cost.size()
	while live > 0:
		var best := INF
		var at := -1
		for i in cand_cost.size():
			if cand_cost[i] < best:
				best = cand_cost[i]
				at = i
		if at == -1:
			return -1
		if walk_clear(from, nodes[cand_node[at]]):
			return cand_node[at]
		cand_cost[at] = INF
		live -= 1
	return -1


## How close counts as standing on a nav node, and how far off a route edge still counts as on it.
const ON_NODE := 0.6
const ON_EDGE := 0.4


## Next node after `a` on its cheapest route to the goal, or -1 when `a` heads straight for it.
func _hop(a: int, costs: PackedFloat32Array) -> int:
	var row: PackedInt32Array = _next[a]
	var pa := nodes[a]
	var best := costs[a] + 0.01
	var hop := -1
	for b in nodes.size():
		if b != a and row[b] == b and costs[b] < costs[a]:
			var c := pa.distance_to(nodes[b]) + costs[b]
			if c < best:
				best = c
				hop = b
	return hop


## Where the route out of node `a` heads next: the following node, or the goal itself when `a` can
## walk straight to it (Vector2.INF if neither).
func _route_next(a: int, costs: PackedFloat32Array, to: Vector2) -> Vector2:
	var hop := _hop(a, costs)
	if hop != -1:
		return nodes[hop]
	if costs[a] < INF and walk_clear(nodes[a], to):
		return to
	return Vector2.INF


static func _on_segment(p: Vector2, a: Vector2, b: Vector2) -> bool:
	var ab := b - a
	var t := (p - a).dot(ab) / ab.length_squared()
	return t > 0.0 and t < 1.0 and p.distance_to(a + ab * t) < ON_EDGE


## The farthest point along the route edge out of node `a` that `from` (on or beside that edge) can
## walk to in a straight line, or Vector2.INF. Edges can graze a corner so closely that spots just
## off them lose sight of the far end; this keeps a soldier moving along rather than turning back.
func _along_route(from: Vector2, a: int, costs: PackedFloat32Array, to: Vector2) -> Vector2:
	var pb := _route_next(a, costs, to)
	if pb == Vector2.INF:
		return Vector2.INF
	var pa := nodes[a]
	var ab := pb - pa
	var len := ab.length()
	if len < ON_NODE:
		return Vector2.INF
	var t0 := clampf((from - pa).dot(ab) / (len * len), 0.0, 1.0)
	var t := 1.0
	while t > t0:
		var q := pa + ab * t
		if from.distance_to(q) >= ON_NODE and walk_clear(from, q):
			return q
		t -= 0.5 / len
	return Vector2.INF


## Grid step and reach of the local search a soldier boxed in with no nav node in view uses.
const ESCAPE_STEP := 0.25
const ESCAPE_RANGE := 10.0


## Breadth-first search over a fine local grid for the nearest open spot that can walk to a nav
## node with a route to the goal; returns the farthest point along that path walkable in a straight
## line from `from` (Vector2.INF if there is none). Threads gaps the nav graph's corner nodes miss.
func _escape_step(from: Vector2, costs: PackedFloat32Array) -> Vector2:
	var reach := int(ESCAPE_RANGE / ESCAPE_STEP)
	var parent := {Vector2i.ZERO: Vector2i.ZERO}
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	var dirs: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]
	var head := 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		var q := from + Vector2(cell) * ESCAPE_STEP
		if cell != Vector2i.ZERO:
			var ckey := _cell(q)
			if not _vis_cache.has(ckey) and blocked(Vector2(ckey) + Vector2(0.5, 0.5)):
				# Cell centre inside an obstacle: _visible_nodes would walk-test every node from q itself, only for the
				# loop below to test the ones with a route again. Test those directly and stop at the first one.
				for a in nodes.size():
					if costs[a] < INF and walk_clear(q, nodes[a]):
						return _farthest_clear(from, cell, parent)
			else:
				for a in _visible_nodes(q):
					if costs[a] < INF and walk_clear(q, nodes[a]):
						return _farthest_clear(from, cell, parent)
		for d in dirs:
			var n: Vector2i = cell + d
			if parent.has(n) or absi(n.x) > reach or absi(n.y) > reach:
				continue
			if blocked(from + Vector2(n) * ESCAPE_STEP):
				continue
			parent[n] = cell
			queue.append(n)
	return Vector2.INF


func _farthest_clear(from: Vector2, cell: Vector2i, parent: Dictionary) -> Vector2:
	var path: Array[Vector2i] = []
	while cell != Vector2i.ZERO:
		path.append(cell)
		cell = parent[cell]
	# path runs goal -> start; the first clear one is the farthest.
	for c in path:
		var p := from + Vector2(c) * ESCAPE_STEP
		if walk_clear(from, p):
			return p
	return from + Vector2(path[-1]) * ESCAPE_STEP


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x), floori(p.y))


## Nav nodes walkable from p, judged from its 1 m cell centre (cached) unless that centre is inside
## an obstacle (p hugs one), in which case from p itself.
func _visible_nodes(p: Vector2) -> PackedInt32Array:
	var key := _cell(p)
	if _vis_cache.has(key):
		return _vis_cache[key]
	var centre := Vector2(key) + Vector2(0.5, 0.5)
	if blocked(centre):
		return _nodes_seen_from(p)
	var out := _nodes_seen_from(centre)
	_vis_cache[key] = out
	return out


## Soldiers hug props and come back to the same exact spot, so the answer for an exact point is kept (the cell cache
## cannot hold it); emptied when it grows large. Read-only for callers: the same array is handed out again.
var _seen_exact: Dictionary = {}
const SEEN_CACHE_MAX := 2048


func _nodes_seen_from(p: Vector2) -> PackedInt32Array:
	if _seen_exact.has(p):
		return _seen_exact[p]
	var out := PackedInt32Array()
	for i in nodes.size():
		if walk_clear(p, nodes[i]):
			out.append(i)
	if _seen_exact.size() >= SEEN_CACHE_MAX:
		_seen_exact.clear()
	_seen_exact[p] = out
	return out


## For every nav node: cheapest route length from it to the goal cell. A goal tucked where no node
## can see it is approximated by the straight-line distance from each node.
func _goal_costs(goal: Vector2) -> PackedFloat32Array:
	var key := _cell(goal)
	if _goal_cache.has(key):
		return _goal_cache[key]
	var centre := Vector2(key) + Vector2(0.5, 0.5)
	var exact := blocked(centre)
	var end_p := goal if exact else centre
	var ends := _visible_nodes(goal)
	var out := PackedFloat32Array()
	out.resize(nodes.size())
	for a in nodes.size():
		var row: PackedFloat32Array = _dist[a]
		var best := INF
		for b in ends:
			var c := row[b] + nodes[b].distance_to(end_p)
			if c < best:
				best = c
		if ends.is_empty():
			best = nodes[a].distance_to(end_p)
		out[a] = best
	if not exact:
		_goal_cache[key] = out
	return out


func _build_cover_spots() -> void:
	var off := SOLDIER_RADIUS + 0.3
	for r in obstacles:
		var c := r.get_center()
		for p in [Vector2(r.position.x - off, c.y), Vector2(r.end.x + off, c.y),
				Vector2(c.x, r.position.y - off), Vector2(c.x, r.end.y + off)]:
			if not blocked(p):
				cover_spots.append(p)


## Cover spot within `radius` of `p` that hides it from `threat` and sits closest to `goal`, for moving
## cover to cover. A spot must end up at least `gain` metres nearer the goal than `p` (negative allows a
## step back). Spots within 1.8 m of one in `taken` are penalised by `crowd_penalty` so squads spread out.
## Vector2.INF if nothing fits.
## `reserve` (positions) with `reserve_r` hard-excludes spots too close to teammates or their spots, and `lanes`
## (segments [from, to]) with `lane_half` excludes spots inside a friendly firing lane (the match engine's
## soldier separation); both are off by default.
func cover_toward(p: Vector2, goal: Vector2, threat: Vector2, radius: float, gain: float,
		taken: Array = [], crowd_penalty := 0.0, reserve: Array = [], reserve_r := 0.0,
		lanes: Array = [], lane_half := 0.0) -> Vector2:
	var best := Vector2.INF
	var best_score := INF
	var here := p.distance_to(goal)
	var r2 := radius * radius
	for s in cover_spots:
		if p.distance_squared_to(s) > r2:
			continue
		var gd := s.distance_to(goal)
		if gd > here - gain:
			continue
		if (reserve_r > 0.0 or lane_half > 0.0) and _spot_reserved(s, reserve, reserve_r, lanes, lane_half):
			continue
		var score := gd + p.distance_to(s) * 0.4
		for t: Vector2 in taken:
			if s.distance_squared_to(t) < 3.24:
				score += crowd_penalty
		if score >= best_score:
			continue
		if not line_of_sight(threat, s) or through_cover(threat, s):
			best = s
			best_score = score
	return best


## Closest cover spot within `radius` of `p` that hides it from `threat` (behind a wall, or with a
## crate in between). Vector2.INF if none.
func find_cover(p: Vector2, threat: Vector2, radius: float, reserve: Array = [], reserve_r := 0.0,
		lanes: Array = [], lane_half := 0.0) -> Vector2:
	var best := Vector2.INF
	var best_d := radius * radius
	for s in cover_spots:
		var d := p.distance_squared_to(s)
		if d > best_d:
			continue
		if (reserve_r > 0.0 or lane_half > 0.0) and _spot_reserved(s, reserve, reserve_r, lanes, lane_half):
			continue
		if not line_of_sight(threat, s) or through_cover(threat, s):
			best = s
			best_d = d
	return best


static func _spot_reserved(s: Vector2, reserve: Array, reserve_r: float, lanes: Array, lane_half: float) -> bool:
	var r2 := reserve_r * reserve_r
	for t: Vector2 in reserve:
		if s.distance_squared_to(t) < r2:
			return true
	for l: Array in lanes:
		if Geometry2D.get_closest_point_to_segment(s, l[0], l[1]).distance_to(s) < lane_half:
			return true
	return false
