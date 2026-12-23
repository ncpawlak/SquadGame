class_name CombineStations
extends RefCounted
## Combine 2.0 facility layout as data ("PSL Combine Center", grey-box). CombineFacility builds the 3D scene from it.
##
## Coordinates are metres on the ground plane: Vector2(x, z), north = -Z. A Vector3 means (x, y, z) with an explicit
## height; otherwise heights follow ground_height() (the Hill berm is the only raised ground).
## The concourse is the square |x| <= CONCOURSE_HALF, |z| <= CONCOURSE_HALF around the origin.
##
## Loop rule: every station is a one-way circuit. `loop` runs from the entry gate through the tasks in order to the
## exit gate; both gates sit on the concourse wall. Rifle stations (rifle = true) have an arms_rack anchor by the entry
## and a return_rack anchor by the exit; the player is unarmed everywhere else.
##
## Station dictionary keys:
##   id, number, title, group, rifle, floor (Color), area (Rect2 in x/z), entry, exit (Vector2),
##   loop (Array of Vector2), tasks (anchor names the loop visits in order), anchors ({name: Vector2/Vector3}),
##   walls, boxes, marks, labels, rings, mounds, npc (NPC anchors), shot ({eye, look} screenshot camera),
##   extra_gaps (openings in the perimeter besides the gates), paths (worn dirt strips, no collision:
##   {points, width, smooth, alpha}).

const CONCOURSE_HALF := 20.0
const GATE_WIDTH := 3.0
const DOOR_WIDTH := 1.8
const WALL_H := 3.0
## Arms/return racks are low tables: the rack_pickup clip lifts the rifle from about knee height.
const RACK_H := 0.55
const CONCOURSE_WALL_H := 3.5

const ROLE_WARMUP := &"warmup_prospect"
const ROLE_WAITING := &"waiting_prospect"
const ROLE_STANDING_SCOUT := &"standing_scout"
const ROLE_SEATED_SCOUT := &"seated_scout"
const ROLE_RANGE_OFFICER := &"range_officer"
## OPFOR "killed" on the Hill: walks forward (-Z) 5-7 m into the dead zone after the wave.
const ROLE_OPFOR_OUT := &"opfor_out"
## A prospect shooting in a Range booth beside the player (armed: aims downrange, reloads).
const ROLE_BOOTH_SHOOTER := &"booth_shooter"
## A recruit milling about the concourse (CombineMingle walks and groups him; the anchor is only his first spot).
const ROLE_MINGLING := &"mingling_prospect"
## A recruit on a concourse bench (its "table" meta groups the ones who share a table or bench).
const ROLE_SEATED_RECRUIT := &"seated_prospect"
## A Shoot House instructor (coach, R3 caller, R4 shooters): holds his spot, gestures only.
const ROLE_HOUSE_INSTRUCTOR := &"house_instructor"
## A prospect looping the Weapons Lab drill ("drill" meta = his task spot, "watch" = where he stands during the player's
## rep; armed). CombineLabStation clears them off when the player starts.
const ROLE_LAB_PROSPECT := &"lab_prospect"
const NPC_ROLES := [ROLE_WARMUP, ROLE_WAITING, ROLE_STANDING_SCOUT, ROLE_SEATED_SCOUT, ROLE_RANGE_OFFICER, ROLE_OPFOR_OUT,
		ROLE_BOOTH_SHOOTER, ROLE_MINGLING, ROLE_SEATED_RECRUIT, ROLE_LAB_PROSPECT, ROLE_HOUSE_INSTRUCTOR]
## Seated scouts sit on a chair this high (hips); the facility builds the chair under each seated_scout anchor. The
## concourse benches (seated_prospect) are the same height.
const SEAT_HEIGHT := 0.45
## The Hill berm: a truncated cone (the only non-flat ground) with capture ring A on its top.
const HILL_BERM := {"pos": Vector2(56, 32), "r_bottom": 18.0, "r_top": 6.0, "h": 3.0}
## Chest-high cover on the Hill (trench walls, the flank's screen wall).
const HILL_COVER_H := 1.3
## The three ways from A to B for the retake (polylines from the south edge of A to the edge of ring B).
const HILL_ROUTES := {
	&"open": [Vector2(57, 36), Vector2(66, 44), Vector2(70.5, 59.2)],
	&"trench": [Vector2(55, 36.5), Vector2(55, 46), Vector2(56, 52), Vector2(62, 60), Vector2(68.6, 61.8)],
	&"flank": [Vector2(59.5, 34), Vector2(70, 34), Vector2(80, 36), Vector2(80, 50), Vector2(75, 59.6)],
}
## The hold's three counter-attack lanes: spawn, then the plywood the attackers move through, cover to cover.
const HILL_LANES: Array = [
	[Vector2(86, 22), Vector2(74, 24), Vector2(66, 30)],
	[Vector2(86, 36), Vector2(80, 30), Vector2(70, 37)],
	[Vector2(84, 70), Vector2(74, 50), Vector2(64, 41)],
]
## B's cover, held by its defenders in the retake.
const HILL_B_COVER: Array = [Vector2(69.2, 66.9), Vector2(75.2, 66.3), Vector2(75.9, 59.2)]
## Weapons Lab: the 15 m paper's centre height, the 25 m steel's, and the reload bay's pop-up line (x) and slots (z).
const LAB_PAPER_Y := 1.75
const LAB_PLATE_Y := 1.3
const LAB_POPUP_X := -42.0
const LAB_POPUP_Z: Array[float] = [3.6, 5.0, 6.4]

const C_WALL := Color(0.58, 0.59, 0.61)
const C_LOW := Color(0.42, 0.44, 0.47)
const C_CONCOURSE := Color(0.30, 0.33, 0.38)
const C_DIRT := Color(0.36, 0.31, 0.23)
const C_LAB := Color(0.40, 0.41, 0.44)
const C_TURF := Color(0.20, 0.42, 0.22)
const C_PLY := Color(0.56, 0.43, 0.29)
const C_TRACK := Color(0.56, 0.28, 0.19)
const C_BERM := Color(0.47, 0.39, 0.25)
const C_WHITE := Color(0.92, 0.92, 0.9)
const C_TITLE := Color(0.5, 0.85, 1.0)
const C_TARGET := Color(0.85, 0.78, 0.6)
const C_STEEL := Color(0.3, 0.32, 0.35)
const C_RACK := Color(0.25, 0.22, 0.18)
const C_TABLE := Color(0.24, 0.26, 0.3)
const C_MAT := Color(0.17, 0.32, 0.55)
const C_ORANGE := Color(1.0, 0.6, 0.1)
const C_RED := Color(0.9, 0.2, 0.2)
const C_LASER := Color(1.0, 0.15, 0.15)

static var _cache: Array = []


## The six loops: the five stations plus the ruck (the Gauntlet's Endurance task, with its own gate pair and lap).
static func all() -> Array:
	if _cache.is_empty():
		_cache = [_range(), _lab(), _gauntlet(), _shoot_house(), _hill(), _ruck()]
	return _cache


static func ids() -> Array:
	var out: Array = []
	for s in all():
		out.append(s["id"])
	return out


static func find(id: StringName) -> Dictionary:
	for s in all():
		if s["id"] == id:
			return s
	return {}


## Ground height at (x, z): 0 except on the Hill berm (a truncated cone).
static func ground_height(x: float, z: float) -> float:
	var m := HILL_BERM
	var r := Vector2(x, z).distance_to(m["pos"])
	if r <= m["r_top"]:
		return m["h"]
	if r < m["r_bottom"]:
		return m["h"] * (m["r_bottom"] - r) / (m["r_bottom"] - m["r_top"])
	return 0.0


## A Vector2 (ground) or Vector3 (explicit) position as a world point.
static func to_3d(p) -> Vector3:
	if p is Vector3:
		return p
	return Vector3(p.x, ground_height(p.x, p.y), p.y)


## True when `p` is a gate-sized opening position on the concourse wall.
static func on_concourse_wall(p: Vector2, tol := 0.05) -> bool:
	var h := CONCOURSE_HALF
	var on_x := absf(absf(p.x) - h) < tol and absf(p.y) <= h - GATE_WIDTH * 0.5
	var on_z := absf(absf(p.y) - h) < tol and absf(p.x) <= h - GATE_WIDTH * 0.5
	return on_x or on_z


## Unit vector pointing from a concourse-wall gate into the concourse.
static func inward(p: Vector2) -> Vector2:
	if absf(absf(p.x) - CONCOURSE_HALF) < 0.05:
		return Vector2(-signf(p.x), 0)
	return Vector2(0, -signf(p.y))


## Rectangle perimeter as four walls, with gaps at `gaps` (gate positions on the edges).
static func rect_walls(r: Rect2, h: float, gaps: Array, color := C_WALL, gap_w := GATE_WIDTH) -> Array:
	var a := r.position
	var b := r.position + Vector2(r.size.x, 0)
	var c := r.end
	var d := r.position + Vector2(0, r.size.y)
	var out: Array = []
	for e in [[a, b], [b, c], [c, d], [d, a]]:
		out.append(_w(e[0], e[1], h, gaps, color, gap_w))
	return out


static func concourse() -> Dictionary:
	var h := CONCOURSE_HALF
	var gates: Array = []
	for s in all():
		gates.append(s["entry"])
		gates.append(s["exit"])
	var walls := rect_walls(Rect2(-h, -h, h * 2, h * 2), CONCOURSE_WALL_H, gates)
	var boxes: Array = [
		_box(Vector3(0, 7.0, -19.4), Vector3(14, 6, 0.5), Color(0.08, 0.09, 0.11), false),   # jumbotron
		_box(Vector3(-7.5, 2.0, -19.4), Vector3(0.5, 4.0, 0.5), C_STEEL),
		_box(Vector3(7.5, 2.0, -19.4), Vector3(0.5, 4.0, 0.5), C_STEEL),
		_box(Vector3(10, 0.38, 12), Vector3(3.6, 0.75, 1.3), C_TABLE),       # scout tables
		_box(Vector3(15, 0.38, 12), Vector3(3.6, 0.75, 1.3), C_TABLE),
		_box(Vector3(-15, 0.5, -15.5), Vector3(3.0, 1.0, 1.0), C_TABLE),     # reload practice table
		_box(Vector3(-17.5, 0.8, -15.5), Vector3(0.6, 1.6, 2.0), C_RACK),    # its rack of practice rifles
	]
	boxes.append_array(seating())
	boxes.append_array(kiosk())
	var marks: Array = [
		_mark(Vector2(-7, -5), Vector2(4, 6), C_MAT), _mark(Vector2(-1.5, -5), Vector2(4, 6), C_MAT),
		_mark(Vector2(0, 4), Vector2(2.4, 2.4), Color(0.2, 0.55, 0.8)),
	]
	var labels: Array = [
		_label(Vector3(0, 9.2, -19.1), "PSL COMBINE  -  LEADERBOARD", 48, false, Color(1, 0.8, 0.2)),
		_label(Vector3(0, 6.2, -19.1), "1  RVS 91.2  PROJ RD 1\n2  KMB 88.0  PROJ RD 1\n3  YOU --.-  PROJ RD ?", 40, false, C_WHITE),
	]
	var anchors := {
		"hub_center": Vector2(0, 4), "player_spawn": Vector2(-12, 11), "check_out": KIOSK, "check_in": KIOSK,
		"jumbotron": Vector3(0, 7.0, -19.1), "scout_tables": Vector2(12.5, 12), "reload_practice": Vector2(-15, -14),
	}
	var npc: Array = [
		_npc(Vector2(-8, -6), ROLE_WARMUP, Vector2(0, 0), {"activity": "pushups"}),
		_npc(Vector2(-6, -3.5), ROLE_WARMUP, Vector2(0, 0), {"activity": "stretch"}),
		_npc(Vector2(-2.5, -6.5), ROLE_WARMUP, Vector2(0, 0), {"activity": "jumping_jacks"}),
		_npc(Vector2(-0.5, -3.5), ROLE_WARMUP, Vector2(0, 0), {"activity": "jog_in_place"}),
		_npc(Vector2(-16, -14), ROLE_WARMUP, Vector2(-15, -15.5), {"activity": "reload_practice", "armed": true}),
		_npc(Vector2(-14, -14), ROLE_WARMUP, Vector2(-15, -15.5), {"activity": "reload_practice", "armed": true}),
		_npc(Vector2(8, 10.4), ROLE_WAITING, Vector2(10, 12), {"activity": "talk"}),
		_npc(Vector2(9, 13.4), ROLE_SEATED_SCOUT, Vector2(9, 0)),
		_npc(Vector2(11, 13.4), ROLE_SEATED_SCOUT, Vector2(11, 0)),
		_npc(Vector2(14, 13.4), ROLE_SEATED_SCOUT, Vector2(14, 0)),
		_npc(Vector2(16, 13.4), ROLE_SEATED_SCOUT, Vector2(16, 0)),
		# Against the concourse walls (lean_wall / take_knee in the director's warm-up pool).
		_npc(Vector2(-19.4, 0.5), ROLE_WARMUP, Vector2(0, 0.5), {"near_wall": true, "activity": "lean_wall"}),
		_npc(Vector2(-19.4, -1.5), ROLE_WARMUP, Vector2(0, -1.5), {"near_wall": true, "activity": "take_knee"}),
		_npc(Vector2(19.4, 0.0), ROLE_WARMUP, Vector2(0, 0), {"near_wall": true, "activity": "lean_wall"}),
		_npc(Vector2(6.0, -19.4), ROLE_WARMUP, Vector2(6, 0), {"near_wall": true}),
	]
	# Recruits sitting on the canteen benches (two a side, facing across the table) and on the free bench.
	for x: float in [CANTEEN.x - 0.6, CANTEEN.x + 0.6]:
		npc.append(_npc(Vector2(x, CANTEEN.y - 1.0), ROLE_SEATED_RECRUIT, Vector2(x, 20), {"table": "canteen"}))
		npc.append(_npc(Vector2(x, CANTEEN.y + 1.0), ROLE_SEATED_RECRUIT, Vector2(x, 0), {"table": "canteen"}))
	for x: float in [BENCH.x - 0.6, BENCH.x + 0.6]:
		npc.append(_npc(Vector2(x, BENCH.y), ROLE_SEATED_RECRUIT, Vector2(x, 0), {"table": "bench"}))
	# A check-out staffer behind each kiosk desk, facing out: he can talk to any of them.
	for d: Vector2 in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
		var p := KIOSK + d * KIOSK_STAFF
		npc.append(_npc(p, ROLE_STANDING_SCOUT, p + d * 5.0, {"activity": "check_out"}))
	# Recruits milling about between drills: CombineMingle moves them (wandering, standing in loose groups).
	for p: Vector2 in [Vector2(4, -2), Vector2(6, -1), Vector2(9, -6), Vector2(11, -5), Vector2(14, 0), Vector2(15, 2),
			Vector2(5, 7), Vector2(7, 6), Vector2(-6, 7), Vector2(12, -12), Vector2(3, 12)]:
		npc.append(_npc(p, ROLE_MINGLING, Vector2.ZERO))
	# Two prospects queue against the wall beside each entry gate (on the side away from the exit gate).
	for s in all():
		var e: Vector2 = s["entry"]
		var inn := inward(e)
		var away := (e - (s["exit"] as Vector2)).normalized()
		for i in 2:
			var p: Vector2 = e + inn * 0.6 + away * (2.6 + 1.0 * i)
			npc.append(_npc(p, ROLE_WAITING, p + inn, {"station": String(s["id"]), "activity": "queue", "near_wall": true}))
	return {"id": &"concourse", "floor": C_CONCOURSE, "area": Rect2(-h, -h, h * 2, h * 2), "walls": walls,
		"boxes": boxes, "marks": marks, "labels": labels, "anchors": anchors, "npc": npc,
		"shot": {"eye": Vector3(0, 17, 31), "look": Vector3(0, 0, -3)}}


## The concourse canteen table (a top on two end panels, room for knees) with a bench either side, and a free bench.
const CANTEEN := Vector2(-4, 13)
const BENCH := Vector2(5, 15.5)
## The check-out kiosk in the middle of the concourse: a square of four counters (KIOSK_HALF out from its centre,
## KIOSK_DESK deep, KIOSK_DESK_H high) with a staffer inside each, under a canopy. Its four Check-Out signs are
## CombineFacility.CONCOURSE_SIGNS.
const KIOSK := Vector2(0, 4)
const KIOSK_HALF := 2.2
const KIOSK_DESK := 0.7
const KIOSK_DESK_H := 1.05
const KIOSK_STAFF := 1.05
const C_KIOSK := Color(0.85, 0.6, 0.15)


static func kiosk() -> Array:
	var c := KIOSK
	var h := KIOSK_HALF
	var dd := KIOSK_DESK
	var y := KIOSK_DESK_H * 0.5
	var side := h * 2.0 - dd * 2.0
	return [
		_box(Vector3(c.x, y, c.y - h + dd * 0.5), Vector3(h * 2.0, KIOSK_DESK_H, dd), C_TABLE),   # north counter
		_box(Vector3(c.x, y, c.y + h - dd * 0.5), Vector3(h * 2.0, KIOSK_DESK_H, dd), C_TABLE),   # south counter
		_box(Vector3(c.x - h + dd * 0.5, y, c.y), Vector3(dd, KIOSK_DESK_H, side), C_TABLE),      # west counter
		_box(Vector3(c.x + h - dd * 0.5, y, c.y), Vector3(dd, KIOSK_DESK_H, side), C_TABLE),      # east counter
		# An amber trim along the counter tops and a canopy over the whole kiosk.
		_box(Vector3(c.x, KIOSK_DESK_H + 0.02, c.y), Vector3(h * 2.0 + 0.1, 0.04, h * 2.0 + 0.1), C_KIOSK, false, true),
		_box(Vector3(c.x, 3.05, c.y), Vector3(h * 2.0 + 0.6, 0.18, h * 2.0 + 0.6), C_STEEL, false),
		_box(Vector3(c.x, 3.18, c.y), Vector3(h * 2.0 + 0.7, 0.08, h * 2.0 + 0.7), C_KIOSK, false, true),
	]


static func seating() -> Array:
	var sh := SEAT_HEIGHT
	var c := CANTEEN
	return [
		_box(Vector3(c.x, 0.73, c.y), Vector3(2.8, 0.06, 0.9), C_TABLE),                 # canteen table top
		_box(Vector3(c.x - 1.3, 0.35, c.y), Vector3(0.08, 0.7, 0.8), C_TABLE),
		_box(Vector3(c.x + 1.3, 0.35, c.y), Vector3(0.08, 0.7, 0.8), C_TABLE),
		_box(Vector3(c.x, sh * 0.5, c.y - 1.0), Vector3(2.8, sh, 0.4), C_STEEL),          # its benches
		_box(Vector3(c.x, sh * 0.5, c.y + 1.0), Vector3(2.8, sh, 0.4), C_STEEL),
		_box(Vector3(BENCH.x, sh * 0.5, BENCH.y), Vector3(2.4, sh, 0.4), C_STEEL),       # free bench
	]


## Height of the perimeter wall on the outer edge of the ruck track: it closes the facility off so the lap doesn't run
## beside endless open ground. A placeholder that may change: tune it here, or set it to 0 to drop back to the
## TRACK_FENCE_H rail.
const TRACK_OUTER_WALL_H := 4.5
## The low outer rail used when TRACK_OUTER_WALL_H is 0.
const TRACK_FENCE_H := 1.5


## The ruck track: one lap around the whole facility, between an inner rail and the outer perimeter wall.
static func track() -> Dictionary:
	var inner := Rect2(-80, -77, 172, 154)
	var outer := Rect2(-86, -83, 184, 166)
	var walls := rect_walls(inner, 1.0, [Vector2(0, -77)], C_LOW, 10.0)
	if TRACK_OUTER_WALL_H > 0.0:
		walls.append_array(rect_walls(outer, TRACK_OUTER_WALL_H, [], C_WALL))
	else:
		walls.append_array(rect_walls(outer, TRACK_FENCE_H, [], C_LOW))
	var marks: Array = []
	for r: Rect2 in [Rect2(-86, -83, 184, 6), Rect2(-86, 77, 184, 6), Rect2(-86, -77, 6, 154), Rect2(92, -77, 6, 154)]:
		marks.append(_mark(r.get_center(), r.size, C_TRACK))
	return {"inner": inner, "outer": outer, "walls": walls, "marks": marks}


## Loop length in metres (flat distance).
static func loop_length(s: Dictionary) -> float:
	var total := 0.0
	var pts: Array = s["loop"]
	for i in range(1, pts.size()):
		total += (pts[i] as Vector2).distance_to(pts[i - 1])
	return total


# --- Stations ---------------------------------------------------------------------------------------------

static func _range() -> Dictionary:
	var area := Rect2(-78, -74, 58, 72)
	var booth_x := [-60.0, -54.0, -48.0, -42.0, -36.0]
	var line_z := -16.0
	var walls: Array = [
		_w(Vector2(-78, line_z), Vector2(-20, line_z), 1.0, [], C_LOW),           # firing-line counter
		_w(Vector2(-20, -8.5), Vector2(-66, -8.5), 1.1, [], C_LOW),              # rail: front walkway | rear walkway
		_w(Vector2(-78, -71), Vector2(-20, -71), 6.0, [], C_BERM, GATE_WIDTH, 2.0),  # backstop berm
	]
	for x in [-63.0, -57.0, -51.0, -45.0, -39.0, -33.0]:
		walls.append(_w(Vector2(x, line_z), Vector2(x, -12), 2.2, [], C_PLY, GATE_WIDTH, 0.15))
	var anchors := {
		"entry_gate": Vector2(-20, -10), "exit_gate": Vector2(-20, -5),
		"arms_rack": Vector2(-23, -12.9), "return_rack": Vector2(-23, -2.6),
		"start_mark": Vector2(-48, -13.5), "coach": Vector2(-44.5, -10.8), "firing_line": Vector2(-48, line_z),
	}
	var boxes: Array = [_rack(anchors["arms_rack"], true), _rack(anchors["return_rack"], true)]
	var marks: Array = []
	for i in booth_x.size():
		anchors["booth_%d" % i] = Vector2(booth_x[i], -13.5)
	for d in [10, 25, 50]:
		var z: float = line_z - d
		anchors["target_row_%d" % d] = Vector2(-48, z)
		marks.append(_mark(Vector2(-49, z), Vector2(58, 0.25), C_WHITE))
		for i in booth_x.size():
			var x: float = booth_x[i]
			anchors["target_%d_%d" % [d, i]] = Vector3(x, 1.4, z)
			boxes.append(_box(Vector3(x, 0.6, z), Vector3(0.12, 1.2, 0.12), C_STEEL, false))
			boxes.append(_box(Vector3(x, 1.4, z), Vector3(0.8, 0.8, 0.06), C_TARGET, false))
	var npc: Array = [_npc(Vector2(-30, -6.8), ROLE_RANGE_OFFICER, Vector2(-48, -16))]
	for i in [0, 1, 3, 4]:
		npc.append(_npc(Vector2(booth_x[i], -13.5), ROLE_BOOTH_SHOOTER, Vector2(booth_x[i], -40),
			{"station": "range", "activity": "booth", "armed": true, "booth": i}))
	# Prospects waiting their turn stand back against the rear wall, off the firing line and clear of the walkway.
	for x in [-38.0, -58.0, -62.0]:
		npc.append(_npc(Vector2(x, -2.6), ROLE_WAITING, Vector2(x, -16),
			{"station": "range", "activity": "queue", "near_wall": true}))
	npc.append(_npc(Vector2(-52, -3.5), ROLE_STANDING_SCOUT, Vector2(-52, -16), {"station": "range"}))
	npc.append(_npc(Vector2(-45, -3.5), ROLE_STANDING_SCOUT, Vector2(-45, -16), {"station": "range"}))
	return {
		"id": &"range", "number": 1, "title": "MARKSMANSHIP RANGE", "group": &"marksmanship", "rifle": true,
		"floor": C_DIRT, "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(-20, -10), Vector2(-24, -10), Vector2(-48, -10), Vector2(-48, -13.5), Vector2(-48, -10),
			Vector2(-70, -10), Vector2(-70, -5), Vector2(-24, -5), Vector2(-20, -5)],
		"tasks": ["start_mark"],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": marks, "labels": [], "npc": npc,
		"shot": {"eye": Vector3(-24, 16, 6), "look": Vector3(-50, 0, -36)},
	}


static func _lab() -> Dictionary:
	var area := Rect2(-62, 2, 42, 42)
	var walls: Array = [
		_w(Vector2(-20, 11), Vector2(-54, 11), WALL_H),                         # U divider (gap at the west end)
		_w(Vector2(-62, 17), Vector2(-20, 17), 1.0, [], C_LOW),                 # firing counter for bench + plate
	]
	var anchors := {
		"entry_gate": Vector2(-20, 6.5), "exit_gate": Vector2(-20, 13.5),
		"arms_rack": Vector2(-23, 2.6), "return_rack": Vector2(-23, 11.6),
		"reload_bay": Vector2(-30, 5.0), "start_mark": Vector2(-30, 5.0), "coach": Vector2(-27.5, 9.6),
		"bench": Vector2(-50, 15.5), "paper_target": Vector3(-50, LAB_PAPER_Y, 30.5), "trolley_home": Vector2(-50, 30.5),
		"kneel_spot": Vector2(-34, 15.5), "barricade": Vector2(-34, 16.35),
		"steel_plate": Vector3(-34, LAB_PLATE_Y, 40.5),
	}
	for i in LAB_POPUP_Z.size():
		anchors["popup_%d" % i] = Vector2(LAB_POPUP_X, LAB_POPUP_Z[i])
	var boxes: Array = [
		_rack(anchors["arms_rack"], true), _rack(anchors["return_rack"], true),
		_box(Vector3(-31.6, 0.45, 4.8), Vector3(0.7, 0.9, 2.6), C_TABLE),         # reload bay table (mags on it)
		_box(Vector3(LAB_POPUP_X - 2.5, 1.2, 4.9), Vector3(0.6, 2.4, 5.4), C_BERM),  # pop-up backstop
	]
	var marks: Array = [
		_mark(Vector2(LAB_POPUP_X, 4.9), Vector2(0.25, 5.0), C_WHITE),           # pop-up line, 12 m from the bay
		_mark(Vector2(-50, 24.0), Vector2(0.15, 13.0), Color(0.6, 0.6, 0.6)),    # paper lane
		_mark(Vector2(-34, 29.0), Vector2(0.15, 23.0), Color(0.6, 0.6, 0.6)),    # steel lane
	]
	var npc: Array = [
		_npc(anchors["coach"], ROLE_RANGE_OFFICER, anchors["reload_bay"], {"station": "lab"}),
		_npc(Vector2(-37, 10.1), ROLE_STANDING_SCOUT, Vector2(-30, 5), {"station": "lab", "vest": true}),
		_npc(Vector2(-46, 12.3), ROLE_STANDING_SCOUT, Vector2(-50, 15.5), {"station": "lab", "vest": true}),
		_npc(Vector2(-28, 12.3), ROLE_STANDING_SCOUT, Vector2(-34, 15.5), {"station": "lab", "vest": true}),
		# Prospects working the drill (drill = his task spot, watch = where he stands through the player's rep).
		_npc(anchors["reload_bay"], ROLE_LAB_PROSPECT, Vector2(LAB_POPUP_X, 5.0),
			{"station": "lab", "drill": anchors["reload_bay"], "watch": Vector2(-33, 10.1)}),
		_npc(anchors["bench"], ROLE_LAB_PROSPECT, Vector2(-50, 30.5),
			{"station": "lab", "drill": anchors["bench"], "watch": Vector2(-52, 12.3)}),
		_npc(anchors["kneel_spot"], ROLE_LAB_PROSPECT, Vector2(-34, 40.5),
			{"station": "lab", "drill": anchors["kneel_spot"], "watch": Vector2(-40, 12.3), "kneel": true}),
	]
	return {
		"id": &"lab", "number": 2, "title": "WEAPONS LAB", "group": &"weapons", "rifle": true,
		"floor": C_LAB, "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(-20, 6.5), Vector2(-30, 6.5), Vector2(-30, 8.5), Vector2(-58, 8.5), Vector2(-58, 15),
			Vector2(-50, 15.5), Vector2(-34, 15.5), Vector2(-20, 13.5)],
		"tasks": ["reload_bay", "bench", "kneel_spot"],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": marks, "labels": [], "npc": npc,
		"shot": {"eye": Vector3(-10, 24, 34), "look": Vector3(-42, 0, 18)},
	}


static func _gauntlet() -> Dictionary:
	var area := Rect2(20, -74, 70, 72)
	var dash_z := -64.0
	var walls: Array = [
		_w(Vector2(20, -9), Vector2(27, -9), WALL_H),                            # access lane to the dash start
		_w(Vector2(27, -9), Vector2(27, -58), WALL_H),
	]
	var anchors := {
		"entry_gate": Vector2(20, -12), "exit_gate": Vector2(20, -6),
		"start_mark": Vector2(32, dash_z), "coach": Vector2(31, -60.5),
		"dash_start": Vector2(32, dash_z), "dash_split_10": Vector2(42, dash_z), "dash_finish": Vector2(72, dash_z),
		"cones_start": Vector2(82, -58), "cones_finish": Vector2(82, -22),
		"sled_start": Vector2(66, -12), "sled_finish": Vector2(46, -12), "sled": Vector3(67, 0.4, -12),
		"finish_line": Vector2(20, -6),
	}
	var boxes: Array = []
	var marks: Array = [
		_mark(Vector2(52, dash_z - 1.5), Vector2(44, 0.15), C_WHITE), _mark(Vector2(52, dash_z + 1.5), Vector2(44, 0.15), C_WHITE),
		_mark(Vector2(32, dash_z), Vector2(0.3, 3), C_WHITE), _mark(Vector2(72, dash_z), Vector2(0.3, 3), C_WHITE),
		_mark(Vector2(56, -10.5), Vector2(24, 0.15), C_WHITE), _mark(Vector2(56, -15), Vector2(24, 0.15), C_WHITE),
		_mark(Vector2(66, -12.7), Vector2(1.4, 1.4), Color(0.75, 0.75, 0.75)),
		_mark(Vector2(46, -12.7), Vector2(1.4, 1.4), Color(0.75, 0.75, 0.75)),
		_mark(Vector2(20.6, -6), Vector2(0.6, 3.0), C_WHITE),
	]
	for x in [32.0, 42.0, 72.0]:
		for side in [-1.8, 1.8]:
			boxes.append(_box(Vector3(x, 0.7, dash_z + side), Vector3(0.15, 1.4, 0.15), C_STEEL, false))
		boxes.append(_box(Vector3(x, 1.0, dash_z), Vector3(0.04, 0.04, 3.6), C_LASER, false, true))
	var cones: Array = [Vector2(78, -56), Vector2(86, -56), Vector2(86, -48)]   # 3-cone L, then the slalom
	for i in 6:
		cones.append(Vector2(80.0 if i % 2 == 0 else 84.0, -44.0 + i * 3.5))
	# The worn dirt route: wide on the scored legs, narrower on the walks between them. The cone weave rounds the
	# L (A west side, B south-east, C east-north) then passes the slalom cones on alternating outside edges.
	var weave: Array = [Vector2(82, -58), Vector2(79.2, -57.7), Vector2(77.0, -57.1), Vector2(76.6, -55.7),
		Vector2(77.7, -54.6), Vector2(81.5, -56.2), Vector2(84.6, -57.6), Vector2(86.6, -57.6), Vector2(87.5, -56.2),
		Vector2(87.5, -50.0), Vector2(87.2, -47.4), Vector2(86.0, -46.6), Vector2(84.4, -47.3), Vector2(80.4, -45.7),
		Vector2(78.6, -44.0)]
	for i in range(1, 6):
		weave.append(Vector2(78.6 if i % 2 == 0 else 85.4, -44.0 + i * 3.5))
	weave.append(Vector2(82, -22))
	# One gate per cone, in course order, on the weave on that cone's correct side (CombineGauntletRep takes them in
	# turn): A west, B south, C north, then the slalom's alternating outside edges.
	var gates: Array = [Vector2(76.6, -55.7), Vector2(86.6, -57.6), Vector2(86.0, -46.6)]
	for i in 6:
		gates.append(Vector2(78.6 if i % 2 == 0 else 85.4, -44.0 + i * 3.5))
	var paths: Array = [
		{"points": [Vector2(20, -12), Vector2(23.5, -12), Vector2(23.5, dash_z), Vector2(32, dash_z)], "width": 1.2, "alpha": 0.7},
		{"points": [Vector2(31.5, dash_z), Vector2(72.5, dash_z)], "width": 2.2},
		{"points": [Vector2(72, dash_z), Vector2(78, -62.5), Vector2(82, -58)], "width": 1.2, "alpha": 0.7, "smooth": true},
		{"points": weave, "width": 1.3, "smooth": true},
		{"points": [Vector2(82, -22), Vector2(77, -14), Vector2(69, -12)], "width": 1.2, "alpha": 0.7, "smooth": true},
		{"points": [Vector2(68.5, -12), Vector2(45.5, -12)], "width": 1.6},
		# The walk out: full-strength and wide from the sled finish to the exit door so it reads at a glance.
		{"points": [Vector2(46, -12), Vector2(40, -8.5), Vector2(34, -6), Vector2(20, -6)], "width": 2.0, "smooth": true},
	]
	var npc: Array = [
		_npc(Vector2(72, -59), ROLE_STANDING_SCOUT, Vector2(72, dash_z), {"station": "gauntlet", "activity": "stopwatch"}),
		_npc(Vector2(76, -61), ROLE_STANDING_SCOUT, Vector2(72, dash_z), {"station": "gauntlet"}),
		_npc(Vector2(48, -18), ROLE_STANDING_SCOUT, Vector2(46, -12), {"station": "gauntlet"}),
	]
	return {
		"id": &"gauntlet", "number": 3, "title": "GAUNTLET", "group": &"athletics", "rifle": false,
		"floor": C_TURF, "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(20, -12), Vector2(23.5, -12), Vector2(23.5, dash_z), Vector2(32, dash_z), Vector2(42, dash_z),
			Vector2(72, dash_z), Vector2(82, -58), Vector2(82, -22), Vector2(66, -12), Vector2(46, -12), Vector2(34, -6),
			Vector2(20, -6)],
		"tasks": ["dash_start", "dash_finish", "cones_start", "cones_finish", "sled_start", "sled_finish"],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": marks, "labels": [], "npc": npc, "cones": cones,
		"cone_gates": gates, "weave": weave, "paths": paths, "spare_sleds": [Vector3(66, 0, -16.5)],
		"shot": {"eye": Vector3(14, 30, 6), "look": Vector3(58, 0, -38)},
	}


static func _shoot_house() -> Dictionary:
	var area := Rect2(-18, 20, 36, 36)
	var walls: Array = [
		_w(Vector2(-6, 20), Vector2(-6, 56), WALL_H, [Vector2(-6, 47)], C_PLY, DOOR_WIDTH),   # R2 -> R3 door
		_w(Vector2(6, 20), Vector2(6, 56), WALL_H, [Vector2(6, 47)], C_PLY, DOOR_WIDTH),      # R3 -> R4 door
		_w(Vector2(-18, 38), Vector2(-6, 38), WALL_H, [Vector2(-12, 38)], C_PLY, DOOR_WIDTH), # R1 -> R2 door
		_w(Vector2(6, 38), Vector2(18, 38), WALL_H, [Vector2(12, 38)], C_PLY, DOOR_WIDTH),    # R4 -> R5 door
		_w(Vector2(-6, 38), Vector2(6, 38), WALL_H, [], C_PLY),                                # catwalk core
	]
	var anchors := {
		"entry_gate": Vector2(-12, 20), "exit_gate": Vector2(12, 20),
		"arms_rack": Vector2(-17.6, 23), "return_rack": Vector2(17.6, 23),
		"start_mark": Vector2(-12, 23.5), "coach": Vector2(-14.5, 21),
		"room_1": Vector2(-12, 29), "room_2": Vector2(-12, 47), "room_3": Vector2(0, 47), "room_4": Vector2(12, 47),
		"room_5": Vector2(12, 29), "buddy": Vector2(-5.4, 44.8), "catwalk": Vector3(0, 3.25, 29),
	}
	var boxes: Array = [
		_rack(anchors["arms_rack"], false), _rack(anchors["return_rack"], false),
		_box(Vector3(0, 3.1, 29), Vector3(13, 0.3, 19), C_STEEL),                       # raised scout catwalk deck
		_box(Vector3(-8.5, 0.5, 33), Vector3(1.2, 1.0, 2.0), C_PLY), _box(Vector3(-15.5, 0.5, 52), Vector3(2.0, 1.0, 1.2), C_PLY),
		_box(Vector3(3.0, 0.5, 52.5), Vector3(2.0, 1.0, 1.2), C_PLY), _box(Vector3(15.5, 0.5, 42), Vector3(1.2, 1.0, 2.0), C_PLY),
		_box(Vector3(8.5, 0.5, 26), Vector3(1.2, 1.0, 2.0), C_PLY),
	]
	# Pop-up spots (R1-R2 awareness, R5 shoot/no-shoot): the drill picks a seeded subset; "_back" spots sit behind the
	# player as he steps in. R4 has two strobes.
	var spots := {
		"r1_spot_0": Vector2(-16.5, 36.5), "r1_spot_1": Vector2(-8.5, 34.3), "r1_spot_2": Vector2(-7.2, 27),
		"r1_spot_3": Vector2(-17, 28), "r1_spot_back": Vector2(-7.5, 21.5),
		"r2_spot_0": Vector2(-17, 55), "r2_spot_1": Vector2(-15.5, 53.4), "r2_spot_2": Vector2(-7.5, 54.5),
		"r2_spot_3": Vector2(-17, 44), "r2_spot_back": Vector2(-16.5, 39.5),
		"r5_spot_0": Vector2(7.5, 22), "r5_spot_1": Vector2(16.5, 22), "r5_spot_2": Vector2(8.5, 24.7),
		"r5_spot_3": Vector2(16.5, 30), "r5_spot_4": Vector2(7.5, 32),
		# Staff stand at fixed spots out of every firing lane (tests check it) and only turn to watch: R4's two
		# instructors flank its entry door, behind him once he steps in.
		"r4_instructor_0": Vector2(6.8, 44.2), "r4_instructor_1": Vector2(6.8, 49.8),
		"r4_strobe_0": Vector3(12, 2.8, 55.7), "r4_strobe_1": Vector3(17.7, 2.8, 41),
		"r4_spot_0": Vector2(16.8, 39.8), "r4_spot_1": Vector2(9, 40.5), "r4_spot_2": Vector2(16.5, 51), "r4_spot_3": Vector2(8.2, 52),
		"r4_spot_4": Vector2(14.5, 44.5), "r4_spot_5": Vector2(17.2, 46.5),
	}
	anchors.merge(spots)
	# R3 colour call: four unlit lightbox signs on the far (exit) wall flank the door; the drill lights one per round and
	# colour-placarded pop-ups appear behind the cover between the player and that wall.
	var signs := {"blue": [40.5, Color(0.18, 0.44, 0.88)], "green": [43.3, Color(0.18, 0.68, 0.29)],
		"red": [50.7, C_RED], "yellow": [53.5, Color(0.91, 0.78, 0.16)]}
	for k in signs:
		var sp := Vector3(5.85, 2.2, signs[k][0])
		anchors["r3_sign_" + k] = sp
		boxes.append(_box(sp, Vector3(0.12, 0.8, 1.6), (signs[k][1] as Color).darkened(0.65), false))
	# Targets fan out at distinct bearings from the door, clear of the sign sightlines, and the cover stands behind or
	# beside them, never between: every colour face reads from the doorway (tests check it).
	var r3_spots := {"r3_spot_0": Vector2(-1.96, 41.56), "r3_spot_1": Vector2(1.16, 41.34), "r3_spot_2": Vector2(4.41, 45.75),
		"r3_spot_3": Vector2(2.43, 47.97), "r3_spot_4": Vector2(-0.26, 51.24), "r3_spot_5": Vector2(-0.25, 54.36),
		"r3_spot_6": Vector2(-3.04, 53.85), "r3_spot_7": Vector2(0.66, 39.63)}
	anchors.merge(r3_spots)
	boxes.append_array([
		_box(Vector3(-1.1, 1.2, 39.9), Vector3(0.2, 2.4, 2.4), C_PLY),            # tall partition
		_box(Vector3(-2.5, 1.2, 55.3), Vector3(2.4, 2.4, 0.2), C_PLY),            # tall partition
		_box(Vector3(1.2, 0.6, 52.7), Vector3(1.2, 1.2, 1.2), C_RACK),            # crate
		_box(Vector3(-4.8, 0.6, 54.8), Vector3(1.2, 1.2, 1.2), C_RACK),           # crate stack
		_box(Vector3(-4.8, 1.6, 54.9), Vector3(0.8, 0.8, 0.8), C_RACK),
		_box(Vector3(2.6, 0.45, 39.9), Vector3(1.6, 0.9, 0.8), C_STEEL),          # barrel stack
		_box(Vector3(2.6, 1.25, 39.9), Vector3(0.8, 0.7, 0.8), C_STEEL),
	])
	for k in ["r4_strobe_0", "r4_strobe_1"]:
		boxes.append(_box(anchors[k], Vector3(0.3, 0.2, 0.3), C_WHITE, false, true))
	for r in [[Vector3(0, 3.8, 19.6), Vector3(13, 1.0, 0.06)], [Vector3(0, 3.8, 38.4), Vector3(13, 1.0, 0.06)],
			[Vector3(-6.4, 3.8, 29), Vector3(0.06, 1.0, 19)], [Vector3(6.4, 3.8, 29), Vector3(0.06, 1.0, 19)]]:
		boxes.append(_box(r[0], r[1], C_STEEL, false))
	var npc: Array = [
		_npc(Vector2(-3, 26), ROLE_STANDING_SCOUT, Vector2(-12, 29), {"station": "shoot_house", "y": 3.25}),
		_npc(Vector2(3, 33), ROLE_STANDING_SCOUT, Vector2(12, 29), {"station": "shoot_house", "y": 3.25}),
		# The coach beside the entry gate, the R3 instructor by its door and R4's two instructors flanking its door.
		_npc(anchors["coach"], ROLE_HOUSE_INSTRUCTOR, Vector2(-12, 26), {"station": "shoot_house"}),
		_npc(anchors["buddy"], ROLE_HOUSE_INSTRUCTOR, Vector2(0, 47), {"station": "shoot_house"}),
		_npc(anchors["r4_instructor_0"], ROLE_HOUSE_INSTRUCTOR, Vector2(12, 47), {"station": "shoot_house"}),
		_npc(anchors["r4_instructor_1"], ROLE_HOUSE_INSTRUCTOR, Vector2(12, 47), {"station": "shoot_house"}),
	]
	return {
		"id": &"shoot_house", "number": 5, "title": "SHOOT HOUSE", "group": &"awareness", "rifle": true,
		"floor": C_PLY.darkened(0.25), "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(-12, 20), Vector2(-12, 23.5), Vector2(-12, 29), Vector2(-12, 38), Vector2(-12, 47), Vector2(-6, 47),
			Vector2(0, 47), Vector2(6, 47), Vector2(12, 47), Vector2(12, 38), Vector2(12, 29), Vector2(12, 20)],
		"tasks": ["room_1", "room_2", "room_3", "room_4", "room_5"],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": [], "labels": [], "npc": npc,
		"shot": {"eye": Vector3(0, 30, 76), "look": Vector3(0, 0, 37)},
	}


static func _hill() -> Dictionary:
	var area := Rect2(20, 2, 70, 72)
	var a: Vector2 = HILL_BERM["pos"]
	var b := Vector2(72, 62)
	var walls: Array = [
		_w(Vector2(20, 11), Vector2(28, 11), WALL_H),                            # attack lane | return lane
		_w(Vector2(28, 11), Vector2(28, 62), WALL_H),
		# Retake routes off the south side of A: the trench (two chest-high berm walls) and the flank's screen wall.
		_w(Vector2(53.5, 50), Vector2(55, 55), HILL_COVER_H, [], C_BERM, GATE_WIDTH, 0.6),
		_w(Vector2(55, 55), Vector2(61, 61.5), HILL_COVER_H, [], C_BERM, GATE_WIDTH, 0.6),
		_w(Vector2(57, 50), Vector2(58, 53.5), HILL_COVER_H, [], C_BERM, GATE_WIDTH, 0.6),
		_w(Vector2(58, 53.5), Vector2(63, 58.5), HILL_COVER_H, [], C_BERM, GATE_WIDTH, 0.6),
		_w(Vector2(78.4, 39), Vector2(78.4, 52), HILL_COVER_H + 0.2, [], C_PLY),
	]
	var anchors := {
		"entry_gate": Vector2(20, 6), "exit_gate": Vector2(20, 15),
		"arms_rack": Vector2(23, 2.6), "return_rack": Vector2(20.6, 18),
		"start_mark": Vector2(34, 6), "coach": Vector2(31, 3.5), "attack_lane": Vector2(34, 6),
		"hill_ring_a": a, "hill_ring_b": b, "return_lane": Vector2(24, 40),
		"route_open": Vector2(66, 44), "route_trench": Vector2(56, 52), "route_flank": Vector2(80, 36),
		"opfor_spawn_0": Vector2(86, 22), "opfor_spawn_1": Vector2(86, 36), "opfor_spawn_2": Vector2(84, 70),
		"dead_zone": Vector2(83, 9),
	}
	var boxes: Array = [_rack(anchors["arms_rack"], true), _rack(anchors["return_rack"], false)]
	for i in 5:
		var ang := TAU * i / 5.0 + 0.3
		var p: Vector2 = a + Vector2(cos(ang), sin(ang)) * 6.5
		anchors["opfor_defend_%d" % i] = p
		boxes.append(_box(Vector3(p.x, ground_height(p.x, p.y) + 0.5, p.y), Vector3(1.6, 1.0, 0.4), C_PLY, false))
	# Hold: plywood the counter-attack moves through cover to cover; retake: B's cover for its 2 defenders.
	for c in [[74, 24, true], [66, 30, true], [80, 30, true], [70, 37, true], [74, 50, true]] + \
			HILL_B_COVER.map(func(v: Vector2): return [v.x, v.y, v.y > 62.0]):
		var size := Vector3(2.0, 1.0, 0.4) if c[2] else Vector3(0.4, 1.0, 2.0)
		boxes.append(_box(Vector3(c[0], ground_height(c[0], c[1]) + 0.5, c[1]), size, C_PLY))
	# Painted chevron lanes (grey-box: dots every 2.5 m) from the south edge of A toward B, one per retake route.
	for route in HILL_ROUTES.values():
		for i in range(1, route.size()):
			var p0: Vector2 = route[i - 1]
			var p1: Vector2 = route[i]
			var n := floori(p0.distance_to(p1) / 2.5)
			for k in n:
				var q := p0.lerp(p1, float(k) / maxf(n, 1))
				boxes.append(_box(Vector3(q.x, ground_height(q.x, q.y) + 0.06, q.y), Vector3(0.45, 0.02, 0.45),
					C_ORANGE, false, true))
	var rings: Array = [{"pos": a, "radius": 4.0, "color": C_ORANGE}, {"pos": b, "radius": 3.5, "color": C_RED}]
	var npc: Array = [
		_npc(Vector2(32, 9.5), ROLE_STANDING_SCOUT, a, {"station": "hill"}),
		_npc(Vector2(40, 4), ROLE_STANDING_SCOUT, a, {"station": "hill"}),
	]
	# OPFOR taken out on the Hill walk 6 m forward (-Z) into the dead zone, off the attack and return lanes.
	var dead: Vector2 = anchors["dead_zone"]
	for x in [79.0, 83.0, 87.0]:
		npc.append(_npc(Vector2(x, dead.y + 6.0), ROLE_OPFOR_OUT, Vector2(x, dead.y),
			{"station": "hill", "dead_zone": dead, "walk_m": 6.0}))
	var marks: Array = [_mark(dead, Vector2(12, 8), Color(0.3, 0.3, 0.32))]
	# The worn dirt walk out from B: west along the south fence, round the end of the lane wall and up the return
	# lane past the return rack to the exit door.
	var paths: Array = [
		{"points": [b, Vector2(64, 66.5), Vector2(52, 68), Vector2(30, 68.5), Vector2(24, 65), Vector2(24, 22),
			Vector2(22.6, 16.5), Vector2(20, 15)], "width": 2.0, "smooth": true},
	]
	return {
		"id": &"hill", "number": 6, "title": "HILL", "group": &"objective", "rifle": true,
		"floor": C_TURF, "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(20, 6), Vector2(34, 6), Vector2(44, 20), a, b, Vector2(52, 68), Vector2(24, 68), Vector2(24, 15),
			Vector2(20, 15)],
		"tasks": ["attack_lane", "hill_ring_a", "hill_ring_b", "return_lane"],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": marks, "labels": [], "npc": npc,
		"rings": rings, "mounds": [HILL_BERM], "paths": paths,
		"shot": {"eye": Vector3(96, 26, 84), "look": Vector3(52, 0, 34)},
	}


static func _ruck() -> Dictionary:
	var area := Rect2(-5, -77, 10, 57)
	var walls: Array = [_w(Vector2(0, -20), Vector2(0, -74), WALL_H)]        # out lane | back lane
	var anchors := {
		"entry_gate": Vector2(-2.5, -20), "exit_gate": Vector2(2.5, -20),
		"start_mark": Vector2(-2.5, -73), "coach": Vector2(-4.2, -70), "track_start": Vector2(-2.5, -80),
		"track_finish": Vector2(2.5, -80),
		"checkpoint_0": Vector2(-83, -80), "checkpoint_1": Vector2(-83, 80), "checkpoint_2": Vector2(95, 80),
		"checkpoint_3": Vector2(95, -80),
	}
	var boxes: Array = []
	for i in 4:
		var p: Vector2 = anchors["checkpoint_%d" % i]
		var q := p + Vector2(signf(p.x), signf(p.y)) * 2.6
		boxes.append(_box(Vector3(q.x, 1.5, q.y), Vector3(0.1, 3.0, 0.1), C_STEEL, false))
		boxes.append(_box(Vector3(q.x, 2.7, q.y + 0.5), Vector3(0.04, 0.6, 1.0), C_ORANGE, false))
	# One line across the track at the lane divider is both start and finish: the lap leaves west of it and ends
	# crossing it from the east. It's a thin box so it sits above the track surface mark. The toe line is in the
	# out lane.
	boxes.append(_box(Vector3(0, 0.05, -80), Vector3(0.4, 0.02, 6), C_WHITE, false))
	var marks: Array = [_mark(anchors["start_mark"], Vector2(4.6, 0.25), C_WHITE)]
	# Scouts stand against the back lane's east wall to see the finish, leaving the lane clear for the walk in.
	var npc: Array = [
		_npc(Vector2(4.2, -72), ROLE_STANDING_SCOUT, Vector2(2.5, -80), {"station": "ruck", "near_wall": true}),
		_npc(Vector2(4.2, -68.5), ROLE_STANDING_SCOUT, Vector2(2.5, -80), {"station": "ruck", "near_wall": true}),
	]
	return {
		"id": &"ruck", "number": 4, "title": "RUCK TRACK", "group": &"athletics", "rifle": false,
		"floor": C_CONCOURSE, "area": area, "entry": anchors["entry_gate"], "exit": anchors["exit_gate"],
		"loop": [Vector2(-2.5, -20), Vector2(-2.5, -73), Vector2(-2.5, -80), Vector2(-83, -80), Vector2(-83, 80),
			Vector2(95, 80), Vector2(95, -80), Vector2(2.5, -80), Vector2(2.5, -20)],
		"tasks": ["start_mark", "checkpoint_0", "checkpoint_1", "checkpoint_2", "checkpoint_3", "track_finish"],
		"extra_gaps": [Vector2(-2.5, -77), Vector2(2.5, -77)],
		"anchors": anchors, "walls": walls, "boxes": boxes, "marks": marks, "labels": [], "npc": npc,
		"shot": {"eye": Vector3(0, 16, -24), "look": Vector3(0, 0, -80)},
	}


# --- Builders for the data entries --------------------------------------------------------------------------

static func _w(a: Vector2, b: Vector2, h: float, gaps: Array = [], color := C_WALL, gap_w := GATE_WIDTH,
		t := 0.3) -> Dictionary:
	return {"a": a, "b": b, "h": h, "t": t, "gaps": gaps, "gap_w": gap_w, "color": color}


static func _box(pos: Vector3, size: Vector3, color: Color, solid := true, glow := false) -> Dictionary:
	return {"pos": pos, "size": size, "color": color, "solid": solid, "glow": glow}


static func _mark(pos: Vector2, size: Vector2, color: Color) -> Dictionary:
	return {"pos": pos, "size": size, "color": color}


static func _label(pos: Vector3, text: String, size: int, billboard := false, color := C_WHITE) -> Dictionary:
	return {"pos": pos, "text": text, "size": size, "billboard": billboard, "color": color}


## An arms or return rack against a wall; `along_x` = the rack runs along x (its wall is to the north or south).
static func _rack(p: Vector2, along_x: bool) -> Dictionary:
	var size := Vector3(2.0, RACK_H, 0.5) if along_x else Vector3(0.5, RACK_H, 2.0)
	return _box(Vector3(p.x, RACK_H * 0.5, p.y), size, C_RACK)



## An NPC anchor: role (NPC_ROLES), standing at `pos` facing `face`; `extra` goes into the marker metadata.
static func _npc(pos: Vector2, role: StringName, face: Vector2, extra := {}) -> Dictionary:
	var d := face - pos
	var yaw := atan2(-d.x, -d.y) if d.length() > 0.01 else 0.0
	return {"pos": pos, "role": role, "yaw": yaw, "extra": extra}
