class_name SoldierStage
extends SubViewportContainer
## A soldier standing in his own little 3D world for menus (player card, Data Edit): the base-body GltfSoldierModel
## wearing his 3D look (SoldierLook3D) in his team's kit, on standby (breathing idle with random fidgets, empty hands).
## Left drag turns him; grabbing him cuts a fidget short.

var model: GltfSoldierModel
var _vp: SubViewport
var _floor: Array[MeshInstance3D] = []


## `bg` with alpha 0 lets the page show through (he stands on the page, not in a box).
static func make(s: Soldier, team: Team, min_size: Vector2, bg := Color(0, 0, 0, 0)) -> SoldierStage:
	var st := SoldierStage.new()
	st.custom_minimum_size = min_size
	st._build(bg)
	if s != null:
		st.model.set_loadout(SoldierLook3D.loadout_for(s))
		st.model.set_hair(SoldierLook3D.hair_for(s))
	if team != null:
		var kit := TeamKit.team_kit(team)
		st.model.set_outfit(kit["main"], kit["trim"], kit["base"])
	st.set_floor(UiKit.accent_of(team) if team != null else UiKit.TRIM)
	return st


## Dresses him (again) as `s` in the Combine facility kit (CombineKit: helmet, headset, long sleeve, gloves, pants and
## boots in the facility olive) with his own face and hair. Only the worn parts change, so his idle keeps playing.
func wear_facility_kit(s: Soldier) -> void:
	var l := CombineKit.player_loadout(s)
	model.set_loadout(l)
	if s != null:
		model.set_hair(SoldierLook3D.hair_for(s))
	model.set_outfit(Color(0.25, 0.3, 0.22), Color(0.12, 0.14, 0.1), Color(0, 0, 0, 0))
	var head := String(l.part_in(CombineKit.SLOT_HEAD))
	var mat := model.body_instance().material_override as ShaderMaterial if model.body_instance() != null else null
	if head != "" and mat != null:
		mat.set_shader_parameter("skin_ratio", CombineRecruitLook.skin_ratio_for(head))


## Grounds him: a soft contact shadow under his boots on a faint glow in `glow` (the team accent).
func set_floor(glow: Color) -> void:
	for n in _floor:
		n.queue_free()
	_floor.clear()
	_floor.append(_disc(1.7, Color(glow, 0.6), 0.001))
	_floor.append(_disc(0.9, Color(0, 0, 0, 0.85), 0.002))


func _disc(width: float, c: Color, y: float) -> MeshInstance3D:
	var g := Gradient.new()
	g.set_color(0, c)
	g.set_color(1, Color(c, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 128
	tex.height = 128
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = tex
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, width)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = mat
	mi.position.y = y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(mi)
	return mi


func _build(bg: Color) -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = bg.a < 1.0
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR if bg.a < 1.0 else Environment.BG_COLOR
	env.background_color = bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.57, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	for l in [[Vector3(-0.7, 0.9, 0.0), 1.3, Color(1.0, 0.96, 0.9)], [Vector3(-0.3, PI * 0.8, 0.0), 0.45, Color(0.8, 0.88, 1.0)],
			[Vector3(-0.4, 0.0, 0.0), 0.7, Color(1, 1, 1)]]:
		var d := DirectionalLight3D.new()
		d.rotation = l[0]
		d.light_energy = l[1]
		d.light_color = l[2]
		_vp.add_child(d)
	var was := GltfSoldierModel.base_body
	GltfSoldierModel.base_body = true
	model = GltfSoldierModel.new()
	GltfSoldierModel.base_body = was
	model.rotation.y = PI    # face the camera (the model faces -Z)
	_vp.add_child(model)
	model.set_standby(GltfSoldierModel.Standby.UNARMED)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 1.3, 4.6)
	cam.rotation.x = -0.12
	_vp.add_child(cam)
	cam.current = true


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		model.standby_settle()    # grabbed: stop fidgeting while being turned
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		model.rotation.y += e.relative.x * 0.012
