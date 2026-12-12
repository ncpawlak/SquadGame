class_name SoldierStage
extends SubViewportContainer
## A soldier standing in his own little 3D world for menus (player card, Data Edit): the base-body GltfSoldierModel
## wearing his 3D look (SoldierLook3D) in his team's kit, on standby (breathing idle with random fidgets, empty hands).
## Left drag turns him; grabbing him cuts a fidget short.

var model: GltfSoldierModel
var _vp: SubViewport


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
	return st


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
	cam.position = Vector3(0, 1.05, 4.1)
	cam.rotation.x = -0.04
	_vp.add_child(cam)
	cam.current = true


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		model.standby_settle()    # grabbed: stop fidgeting while being turned
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		model.rotation.y += e.relative.x * 0.012
