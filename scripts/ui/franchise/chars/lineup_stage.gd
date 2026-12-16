class_name LineupStage
extends Control
## A team's starting five on the Matchup screen: live 3D soldiers in a V (apex toward the camera) on a dark stage, idling
## with random fidgets (GltfSoldierModel UNARMED standby). Behind them (2D) a radial vignette, then additive soft light
## shafts and floor pools; in 3D a key light, a team-tinted rim light and a spotlight over each man, so the men lift off
## the zoomed team logo behind the row. A callsign + OVR pill sits at each man's feet (click it for his page).
## Without the 3D base body (e.g. a build that omits it) the five stand as portraits in a row instead.

## V-formation, [x, z] in metres, by slot index: the apex (slot 2) forward, the wings back.
const V := [[-1.4, 0.35], [1.4, 0.35], [0.0, 1.2], [-2.8, -0.5], [2.8, -0.5]]
const LIGHT := Color(1.0, 0.95, 0.84)

var team: Team
## The five shown, slot id -> Soldier (the team's lineup unless make() was given another, e.g. a match's floor after subs).
var lineup: Dictionary = {}
var models: Array[GltfSoldierModel] = []
var _men: Array = []   # [{pos: Vector3, cap: Control}] back-to-front
var _beams: _Beams
var _svc: SubViewportContainer
var _vp: SubViewport
var _cam: Camera3D


## True when the 3D soldiers can be shown (the base body is in the project).
static func available() -> bool:
	return ResourceLoader.exists(GltfSoldierModel.BASE_SCENE_PATH)


## `kit`: {main, trim, base} (TeamKit). `on_pick(so)` runs when a man's pill is clicked. `floor`: slot id -> Soldier to show
## instead of the team's lineup.
static func make(t: Team, kit: Dictionary, on_pick: Callable, use_3d := true, floor := {}) -> LineupStage:
	var st := LineupStage.new()
	st.team = t
	st.lineup = floor if not floor.is_empty() else t.lineup
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	st.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if use_3d and available():
		st._build_3d(kit, on_pick)
	else:
		st._build_flat(on_pick)
	return st


## Re-dresses the five in `kit` (the outfit dropdown), no rebuild.
func set_kit(kit: Dictionary) -> void:
	for m in models:
		m.set_outfit(kit["main"], kit["trim"], kit.get("base", Color(0, 0, 0, 0)))


func _build_3d(kit: Dictionary, on_pick: Callable) -> void:
	add_child(_vignette())
	_beams = _Beams.new()
	_beams.set_anchors_preset(Control.PRESET_FULL_RECT)
	_beams.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_beams.material = add
	add_child(_beams)
	_svc = SubViewportContainer.new()
	_svc.stretch = true
	_svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_svc)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_svc.add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.57, 0.62)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(-0.5, 0.35, 0.0)
	key.light_energy = 0.9
	key.light_color = LIGHT
	_vp.add_child(key)
	# Rim: from behind and above, in a light tint of the team colour, so the silhouettes lift off the background.
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(-0.35, PI, 0.0)
	rim.light_energy = 2.2
	rim.light_color = team.color.lerp(Color.WHITE, 0.6)
	_vp.add_child(rim)
	_cam = Camera3D.new()
	_cam.fov = 24.0
	var eye := Vector3(0, 2.6, 8.6)
	_cam.transform = Transform3D.IDENTITY.looking_at(Vector3(0, 0.78, 0.2) - eye, Vector3.UP).translated(eye)
	_cam.current = true
	_vp.add_child(_cam)
	var caps := Control.new()
	caps.set_anchors_preset(Control.PRESET_FULL_RECT)
	caps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(caps)
	var was := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	var ids := team.scheme.slot_ids()
	for k in mini(ids.size(), V.size()):
		var so: Soldier = lineup.get(ids[k])
		if so == null:
			continue
		var mdl := GltfSoldierModel.new()
		mdl.set_loadout(SoldierLook3D.loadout_for(so))
		mdl.set_hair(SoldierLook3D.hair_for(so))
		mdl.set_outfit(kit["main"], kit["trim"], kit.get("base", Color(0, 0, 0, 0)))
		var pos := Vector3(V[k][0], 0, V[k][1])
		mdl.position = pos
		mdl.rotation.y = PI - 0.12 * signf(pos.x)
		_vp.add_child(mdl)
		mdl.set_standby(GltfSoldierModel.Standby.UNARMED)
		models.append(mdl)
		var spot := SpotLight3D.new()
		spot.position = pos + Vector3(0, 4.5, 0.4)
		spot.rotation_degrees = Vector3(-90, 0, 0)
		spot.spot_angle = 16.0
		spot.spot_attenuation = 0.6
		spot.spot_range = 7.0
		spot.light_energy = 4.0
		spot.light_color = LIGHT
		_vp.add_child(spot)
		var cap := _pill(so, ids[k], on_pick)
		caps.add_child(cap)
		_men.append({"pos": pos, "cap": cap})
	GltfSoldierModel.base_body = was
	_men.sort_custom(func(a, b): return a["pos"].z < b["pos"].z)
	for i in _men.size():
		caps.move_child(_men[i]["cap"], i)
	_svc.resized.connect(func(): _layout.call_deferred())
	_layout.call_deferred()


## Pins each pill under its man's feet and tells the beams where the men stand.
func _layout() -> void:
	if not is_instance_valid(_svc) or _svc.size.y <= 0.0 or _vp.size.y <= 0:
		return
	var sc := _svc.size / Vector2(_vp.size)
	var xs: Array = []
	for man in _men:
		var sp: Vector2 = _cam.unproject_position(man["pos"]) * sc
		var cap: Control = man["cap"]
		cap.reset_size()
		cap.position = Vector2(sp.x - cap.size.x * 0.5, sp.y - 4)
		xs.append([sp.x, sp.y, man["pos"].z])
	_beams.men = xs
	_beams.queue_redraw()


## Callsign + OVR in a dark pill; the slot as its tooltip; a click opens the man's page.
func _pill(so: Soldier, sid: Variant, on_pick: Callable) -> Control:
	var cap := Button.new()
	cap.name = "Pill_" + so.tag()
	cap.focus_mode = Control.FOCUS_NONE
	cap.add_theme_stylebox_override("normal", UiKit.flat(Color(0.02, 0.02, 0.03, 0.88), 4, 1, Color(1, 1, 1, 0.14)))
	cap.add_theme_stylebox_override("hover", UiKit.flat(Color(0.06, 0.07, 0.1, 0.95), 4, 1, UiKit.ACCENT))
	cap.add_theme_stylebox_override("pressed", UiKit.flat(Color(0.06, 0.07, 0.1, 0.95), 4, 1, UiKit.ACCENT))
	var ch := HBoxContainer.new()
	ch.add_theme_constant_override("separation", 6)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var callsign := UiKit.display(" " + so.tag(), 15, Color.WHITE)
	callsign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_child(callsign)
	var ovr: int = team.ovr_in_slot(so, sid)
	var o := UiKit.display(str(ovr) + " ", 17, UiKit.ovr_color(ovr))
	o.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_child(o)
	ch.resized.connect(func(): cap.custom_minimum_size = ch.get_combined_minimum_size())
	cap.add_child(ch)
	cap.custom_minimum_size = ch.get_combined_minimum_size()
	cap.tooltip_text = "%s  -  %s" % [team.scheme.label_for_slot(sid), so.full_name()]
	cap.pressed.connect(func(): on_pick.call(so))
	return cap


## No 3D: the five as portraits in a row, callsign + OVR under each.
func _build_flat(on_pick: Callable) -> void:
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	add_child(h)
	var ids := team.scheme.slot_ids()
	for sid in ids:
		var so: Soldier = lineup.get(sid)
		if so == null:
			continue
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 4)
		var p := Portrait.new(so, 96, team.color, team)
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(p)
		col.add_child(_pill(so, sid, on_pick))
		h.add_child(col)


func _vignette() -> TextureRect:
	var vig := TextureRect.new()
	var vt := GradientTexture2D.new()
	vt.fill = GradientTexture2D.FILL_RADIAL
	vt.fill_from = Vector2(0.5, 0.62)
	vt.fill_to = Vector2(0.5, 0.0)
	var vg := Gradient.new()
	vg.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	vg.colors = PackedColorArray([Color(0, 0, 0, 0.72), Color(0, 0, 0, 0.45), Color(0, 0, 0, 0.0)])
	vt.gradient = vg
	vt.width = 256
	vt.height = 128
	vig.texture = vt
	vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.offset_left = -60
	vig.offset_right = 60
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return vig


## Additive light: per man a soft shaft from a lamp above the frame (many faint nested trapezoids = feathered edges)
## and a bright elliptical pool on the floor.
class _Beams extends Control:
	var men: Array = []   # [x, feet_y, depth]
	const C := Color(1.0, 0.93, 0.78)

	func _draw() -> void:
		for m in men:
			var cx: float = m[0]
			var fy: float = m[1]
			var depth: float = m[2]
			var pool := 46.0 + depth * 8.0
			for i in 10:
				var f := (i + 1) / 10.0
				var top_w := 4.0 + 10.0 * f
				var bot_w := pool * (0.35 + 0.75 * f)
				var a := 0.045 * (1.0 - f * 0.6)
				var poly := PackedVector2Array([Vector2(cx - top_w, -4), Vector2(cx + top_w, -4),
					Vector2(cx + bot_w, fy), Vector2(cx - bot_w, fy)])
				draw_polygon(poly, PackedColorArray([Color(C, a * 1.6), Color(C, a * 1.6), Color(C, a * 0.5), Color(C, a * 0.5)]))
			draw_set_transform(Vector2(cx, fy), 0, Vector2(1, 0.22))
			for i in 8:
				var f := 1.0 - i / 8.0
				draw_circle(Vector2.ZERO, pool * 1.5 * f, Color(C, 0.07 + 0.03 * i))
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
			for i in 4:
				draw_circle(Vector2(cx, 0), 14.0 - i * 3.0, Color(C, 0.12 + 0.2 * i))
