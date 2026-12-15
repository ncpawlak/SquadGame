class_name CombineShootHouseProps
extends Node3D
## Combine 2.0 Shoot House props the slice drives: the pop-up targets on stands in each room (R3's carry a colour
## placard, R5's a gun / phone / empty hands and stand edge-on until they turn), R3's four lightbox signs, the sliding
## doors between rooms, R4's strobes, alarm beacon and the instructors' muzzle flashes, the rifles on both racks and the
## glowing start mark. Positions come from the station's anchors (CombineStations._shoot_house).

const STATION := &"shoot_house"
const SPOT_NAMES: Array = [
	["r1_spot_0", "r1_spot_1", "r1_spot_2", "r1_spot_3", "r1_spot_back"],
	["r2_spot_0", "r2_spot_1", "r2_spot_2", "r2_spot_3", "r2_spot_back"],
	["r3_spot_0", "r3_spot_1", "r3_spot_2", "r3_spot_3", "r3_spot_4", "r3_spot_5", "r3_spot_6", "r3_spot_7"],
	["r4_spot_0", "r4_spot_1", "r4_spot_2", "r4_spot_3", "r4_spot_4", "r4_spot_5"],
	["r5_spot_0", "r5_spot_1", "r5_spot_2", "r5_spot_3", "r5_spot_4"],
]
## Where each room's targets face: just inside the door he comes in by.
const FACE: Array[Vector2] = [Vector2(-12, 23.5), Vector2(-12, 40), Vector2(-4.5, 47), Vector2(7.5, 47), Vector2(12, 36)]
## Room rects (x, z) and the doors between room i and i+1 (centre, slides along x when true).
const ROOM_RECTS: Array[Rect2] = [Rect2(-18, 20, 12, 18), Rect2(-18, 38, 12, 18), Rect2(-6, 38, 12, 18),
	Rect2(6, 38, 12, 18), Rect2(6, 20, 12, 18)]
const DOORS: Array = [[Vector2(-12, 38), true], [Vector2(-6, 47), false], [Vector2(6, 47), false], [Vector2(12, 38), true]]
const DOOR_W := 1.8
const DOOR_H := 2.4
const DOOR_SECS := 0.5
const TARGET_Y := 0.3
const TAN := Color(0.78, 0.66, 0.48)
const COLOURS := {&"blue": Color(0.18, 0.44, 0.88), &"green": Color(0.18, 0.68, 0.29), &"red": Color(0.85, 0.16, 0.14),
	&"yellow": Color(0.95, 0.8, 0.16)}
const RACK_RIFLES := 4
const STROBE_ENERGY := 9.0

var facility: CombineFacility
var animate := true
## [room][slot] targets.
var targets: Array = []
## Room index for each target (by instance id), its face yaw, placard (R3) and kind props (R5).
var _face_yaw := {}
var _placard := {}
var _kinds := {}
var signs := {}
var _sign_lights := {}
var doors: Array[StaticBody3D] = []
var door_open: Array[bool] = []
var strobes: Array[OmniLight3D] = []
var alarm: OmniLight3D
var flashes: Array[Node3D] = []
## [arms rack props, return rack props].
var rack_rifles: Array = [[], []]
var mark: MeshInstance3D
var lit := &""


func build(f: CombineFacility) -> void:
	facility = f
	name = "ShootHouseProps"
	_build_targets()
	_build_signs()
	_build_doors()
	_build_r4()
	_build_rack_rifles()
	_build_mark()


func anchor2(n: String) -> Vector2:
	var m := facility.anchor(STATION, n)
	return Vector2(m.global_position.x, m.global_position.z) if m != null and m.is_inside_tree() \
		else (Vector2(m.position.x, m.position.z) if m != null else Vector2.ZERO)


func anchor3(n: String) -> Vector3:
	var m := facility.anchor(STATION, n)
	return (m.global_position if m.is_inside_tree() else m.position) if m != null else Vector3.ZERO


## Which room (0..4) the point is well inside (-1 in a doorway or outside the house).
static func room_at(p: Vector2, margin := 0.8) -> int:
	for i in ROOM_RECTS.size():
		if ROOM_RECTS[i].grow(-margin).has_point(p):
			return i
	return -1


## Everything back to the start of a rep: targets down, signs off, doors between rooms shut, strobes off.
func reset() -> void:
	for row in targets:
		for t in row:
			(t as FpsDrillTarget).set_up(false)
	light_sign(&"")
	for i in doors.size():
		set_room_door(i, false, false)
	set_strobe(false, 0.0)
	for i in flashes.size():
		set_flash(i, false)


# --- Targets ---------------------------------------------------------------------------------------------------

func _build_targets() -> void:
	for r in SPOT_NAMES.size():
		var row: Array[FpsDrillTarget] = []
		for s in SPOT_NAMES[r].size():
			var p := anchor2(SPOT_NAMES[r][s])
			var t := FpsDrillTarget.new()
			t.name = "Room%dTarget%d" % [r + 1, s]
			t.position = Vector3(p.x, TARGET_Y, p.y)
			var d := FACE[r] - p
			var yaw := atan2(d.x, d.y)
			t.rotation.y = yaw
			_face_yaw[t.get_instance_id()] = yaw
			t.set_tint(TAN)
			_box(t, Vector3(0, -TARGET_Y * 0.5, -0.02), Vector3(0.06, TARGET_Y, 0.06), Color(0.25, 0.25, 0.27))
			_box(t, Vector3(0, -TARGET_Y + 0.02, -0.02), Vector3(0.5, 0.04, 0.35), Color(0.25, 0.25, 0.27))
			if r == 2:
				_placard[t.get_instance_id()] = _build_placard(t)
			elif r == 4:
				_kinds[t.get_instance_id()] = _build_kinds(t)
			add_child(t)
			row.append(t)
		targets.append(row)


func _box(parent: Node3D, pos: Vector3, size: Vector3, c: Color, glow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	if glow:
		mat.emission_enabled = true
		mat.emission = c
		mat.emission_energy_multiplier = 2.0
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


## A colour placard over the chest: a coloured board with a white border and the colour's name.
func _build_placard(t: FpsDrillTarget) -> Dictionary:
	var board := _box(t, Vector3(0, 0.62, 0.062), Vector3(0.46, 0.46, 0.02), Color.WHITE)
	var face := _box(t, Vector3(0, 0.62, 0.074), Vector3(0.38, 0.38, 0.01), Color.GRAY, true)
	var l := Label3D.new()
	l.font_size = 40
	l.pixel_size = 0.003
	l.outline_size = 8
	l.position = Vector3(0, 0.62, 0.082)
	t.add_child(l)
	return {"board": board, "face": face, "label": l}


## Gun, phone and empty-hands props for a shoot / no-shoot target (one shows per pop).
func _build_kinds(t: FpsDrillTarget) -> Dictionary:
	var gun := Node3D.new()
	_box(gun, Vector3(0.0, 0.0, 0.0), Vector3(0.34, 0.09, 0.05), Color(0.08, 0.08, 0.09))
	_box(gun, Vector3(0.1, -0.08, 0.0), Vector3(0.06, 0.12, 0.05), Color(0.08, 0.08, 0.09))
	gun.position = Vector3(0.05, 0.78, 0.09)
	var phone := Node3D.new()
	_box(phone, Vector3.ZERO, Vector3(0.09, 0.16, 0.02), Color(0.12, 0.12, 0.14))
	_box(phone, Vector3(0, 0, 0.011), Vector3(0.075, 0.13, 0.005), Color(0.45, 0.7, 1.0), true)
	phone.position = Vector3(0.16, 0.98, 0.09)
	var hands := Node3D.new()
	for x in [-0.3, 0.3]:
		_box(hands, Vector3(x, 0, 0), Vector3(0.09, 0.3, 0.07), Color(0.86, 0.68, 0.52))
	hands.position = Vector3(0, 1.28, 0.02)
	for n in [gun, phone, hands]:
		n.visible = false
		t.add_child(n)
	return {CombineShootHouseRep.KIND_GUN: gun, &"phone": phone, &"hands": hands}


func target(room: int, slot: int) -> FpsDrillTarget:
	if room < 0 or room >= targets.size() or slot < 0 or slot >= targets[room].size():
		return null
	return targets[room][slot]


## Pops target (room, slot): R3 shows `colour` on its placard, R5 holds `kind` and stands edge-on until turned.
func pop(room: int, slot: int, now: float, colour := &"", kind := &"", edge := false) -> void:
	var t := target(room, slot)
	if t == null:
		return
	var id := t.get_instance_id()
	if _placard.has(id):
		var p: Dictionary = _placard[id]
		var c: Color = COLOURS.get(colour, Color.GRAY)
		var mat := ((p["face"] as MeshInstance3D).mesh as BoxMesh).material as StandardMaterial3D
		mat.albedo_color = c
		mat.emission = c
		(p["label"] as Label3D).text = String(colour).to_upper()
	if _kinds.has(id):
		for k in _kinds[id]:
			(_kinds[id][k] as Node3D).visible = k == kind
	t.rotation.y = float(_face_yaw[id]) + (PI * 0.5 if edge else 0.0)
	t.pop(now, 999.0)


## The edge-on shoot / no-shoot target swings round to face him.
func turn(room: int, slot: int) -> void:
	var t := target(room, slot)
	if t == null:
		return
	var yaw := float(_face_yaw[t.get_instance_id()])
	if animate and t.is_inside_tree():
		t.create_tween().tween_property(t, "rotation:y", yaw, 0.15)
	else:
		t.rotation.y = yaw


func drop(room: int, slot: int) -> void:
	var t := target(room, slot)
	if t != null:
		t.set_up(false)


func colour_of(t: FpsDrillTarget) -> String:
	var p: Dictionary = _placard.get(t.get_instance_id(), {})
	return (p["label"] as Label3D).text if not p.is_empty() else ""


func kind_of(t: FpsDrillTarget) -> StringName:
	for k in _kinds.get(t.get_instance_id(), {}):
		if (_kinds[t.get_instance_id()][k] as Node3D).visible:
			return k
	return &""


func is_edge_on(t: FpsDrillTarget) -> bool:
	return absf(wrapf(t.rotation.y - float(_face_yaw[t.get_instance_id()]), -PI, PI)) > 0.5


# --- R3 signs ------------------------------------------------------------------------------------------------

func _build_signs() -> void:
	for k in COLOURS:
		var a := anchor3("r3_sign_" + String(k))
		var c: Color = COLOURS[k]
		var lamp := _box(self, a + Vector3(-0.075, 0, 0), Vector3(0.02, 0.72, 1.5), c.darkened(0.7))
		lamp.name = "Sign_" + String(k)
		signs[k] = lamp
		var light := OmniLight3D.new()
		light.light_color = c
		light.omni_range = 6.0
		light.light_energy = 0.0
		light.position = a + Vector3(-1.2, 0, 0)
		add_child(light)
		_sign_lights[k] = light
		var l := Label3D.new()
		l.text = String(k).to_upper()
		l.font_size = 48
		l.pixel_size = 0.005
		l.outline_size = 8
		l.modulate = c.lightened(0.2)
		l.position = a + Vector3(-0.1, -0.62, 0)
		l.rotation.y = -PI * 0.5
		add_child(l)


## Lights the `colour` sign (&"" puts them all out).
func light_sign(colour: StringName) -> void:
	lit = colour
	for k in signs:
		var on: bool = k == colour
		var c: Color = COLOURS[k]
		var mat := ((signs[k] as MeshInstance3D).mesh as BoxMesh).material as StandardMaterial3D
		mat.albedo_color = c if on else c.darkened(0.7)
		mat.emission_enabled = on
		mat.emission = c
		mat.emission_energy_multiplier = 3.0
		(_sign_lights[k] as OmniLight3D).light_energy = 2.5 if on else 0.0


func sign_lit(colour: StringName) -> bool:
	return lit == colour


# --- Doors between rooms -------------------------------------------------------------------------------------

func _build_doors() -> void:
	for i in DOORS.size():
		var p: Vector2 = DOORS[i][0]
		var along_x: bool = DOORS[i][1]
		var size := Vector3(DOOR_W, DOOR_H, 0.1) if along_x else Vector3(0.1, DOOR_H, DOOR_W)
		var d := StaticBody3D.new()
		d.name = "RoomDoor%d" % (i + 1)
		d.position = Vector3(p.x, DOOR_H * 0.5, p.y)
		d.set_meta(&"closed_at", d.position)
		d.set_meta(&"open_at", d.position + (Vector3(DOOR_W, 0, 0) if along_x else Vector3(0, 0, DOOR_W)))
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		d.add_child(cs)
		_box(d, Vector3.ZERO, size, Color(0.32, 0.34, 0.38))
		_box(d, Vector3(0, 0.45, 0), size * Vector3(1.02, 0.08, 1.2), CombineHudKit.AMBER, true)
		add_child(d)
		doors.append(d)
		door_open.append(false)


## Opens (or shuts) the door from room `i` into room i+1.
func set_room_door(i: int, open: bool, anim := true) -> void:
	if i < 0 or i >= doors.size():
		return
	var d := doors[i]
	door_open[i] = open
	var cs := d.get_child(0) as CollisionShape3D
	if d.is_inside_tree():
		cs.set_deferred("disabled", open)
	else:
		cs.disabled = open
	var to: Vector3 = d.get_meta(&"open_at" if open else &"closed_at")
	if anim and animate and d.is_inside_tree():
		d.create_tween().tween_property(d, "position", to, DOOR_SECS)
	else:
		d.position = to


# --- R4: strobes, alarm and the instructors' muzzle flashes --------------------------------------------------

func _build_r4() -> void:
	for k in ["r4_strobe_0", "r4_strobe_1"]:
		var l := OmniLight3D.new()
		l.name = "Strobe"
		l.light_color = Color(0.95, 0.97, 1.0)
		l.omni_range = 14.0
		l.light_energy = 0.0
		l.position = anchor3(k) + Vector3(0, -0.3, 0)
		add_child(l)
		strobes.append(l)
	alarm = OmniLight3D.new()
	alarm.name = "Alarm"
	alarm.light_color = Color(1.0, 0.15, 0.1)
	alarm.omni_range = 12.0
	alarm.light_energy = 0.0
	alarm.position = Vector3(12, 2.7, 47)
	add_child(alarm)
	for i in 2:
		var a := anchor3("r4_instructor_%d" % i)
		var f := Node3D.new()
		f.name = "MuzzleFlash%d" % i
		f.position = a + Vector3(0.2, 1.4, -0.75)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.85, 0.4)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.75, 0.3)
		mat.emission_energy_multiplier = 6.0
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = mat
		mi.mesh = sm
		f.add_child(mi)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.8, 0.45)
		l.omni_range = 5.0
		l.light_energy = 4.0
		f.add_child(l)
		f.visible = false
		add_child(f)
		flashes.append(f)


## Strobes on (`phase` 0..1 picks which flashes this frame) or off; the alarm beacon pulses with them.
func set_strobe(on: bool, phase: float) -> void:
	for i in strobes.size():
		var hot := on and fmod(phase + i * 0.5, 1.0) < 0.35
		strobes[i].light_energy = STROBE_ENERGY if hot else 0.0
	if alarm != null:
		alarm.light_energy = (1.5 + 1.5 * sin(phase * TAU)) if on else 0.0


func strobe_on() -> bool:
	return strobes.any(func(l: OmniLight3D) -> bool: return l.light_energy > 0.0)


func set_flash(i: int, on: bool) -> void:
	if i >= 0 and i < flashes.size():
		flashes[i].visible = on


func instructor_pos(i: int) -> Vector3:
	return anchor3("r4_instructor_%d" % i) + Vector3(0, 1.4, 0)


# --- Racks and the start mark --------------------------------------------------------------------------------

## Rifles lying across the low racks (the racks run along z on the side walls): arms rack full, return rack empty.
func _build_rack_rifles() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.09, 0.1)
	mat.roughness = 0.5
	for i in 2:
		var rack := anchor2("arms_rack" if i == 0 else "return_rack")
		for k in RACK_RIFLES:
			var r := Node3D.new()
			r.name = "RackRifle%d_%d" % [i, k]
			r.position = Vector3(rack.x, CombineStations.RACK_H + 0.035, rack.y - 0.675 + k * 0.45)
			r.rotation = Vector3(0, PI * 0.5, PI * 0.5)
			for part in [[Vector3(0.06, 0.07, 0.9), Vector3.ZERO], [Vector3(0.05, 0.05, 0.18), Vector3(0, 0, -0.55)],
					[Vector3(0.04, 0.16, 0.06), Vector3(0, -0.02, 0.08)]]:
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = part[0]
				mi.mesh = bm
				mi.position = part[1]
				mi.material_override = mat
				r.add_child(mi)
			r.visible = i == 0
			add_child(r)
			rack_rifles[i].append(r)


func reset_racks() -> void:
	for i in 2:
		for r: Node3D in rack_rifles[i]:
			r.visible = i == 0


func _build_mark() -> void:
	var m := anchor2("start_mark")
	mark = MeshInstance3D.new()
	mark.name = "StartMark"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.45
	cm.height = 0.02
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.75, 0.15)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.1)
	mat.emission_energy_multiplier = 1.6
	cm.material = mat
	mark.mesh = cm
	mark.position = Vector3(m.x, 0.03, m.y)
	add_child(mark)
