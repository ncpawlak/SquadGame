## Combine 2.0 scout card + jumbotron screenshots from stub data (the scoring core's contract shape), to compare with
## the approved mockups (3_scout_card.png, 4_jumbotron.png): the card mid-animation and settled, out of tries, a
## single-rep station, the 2D board, the board after the player's draft round moves, the SubViewport texture the
## concourse's 3D screen shows, and that texture on a 14 x 6 box in a 3D scene.
##   godot --path . --windowed --script res://tools/shot_combine_board.gd -- shots/combine-board [WxH]
## Needs a real window (not --headless).
extends SceneTree

var out := "shots/combine-board"
var stage: Control


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var wh := (args[1] if args.size() > 1 else "1600x900").split("x")
	DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	root.size = Vector2i(int(wh[0]), int(wh[1]))
	UiKit.install_fonts()
	for i in 3: await process_frame
	await _run()
	quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("saved ", name)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## A stand-in for the concourse behind the overlays: dark gradient with a few olive "bays".
func _backdrop() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.theme = UiKit.theme()
	var g := Gradient.new()
	g.set_color(0, Color("#1b2333"))
	g.set_color(1, UiKit.BG)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(bg)
	for i in 5:
		var bay := ColorRect.new()
		bay.color = Color(CombineBoard.OLIVE, 0.35)
		bay.position = Vector2(80 + i * 300, 520)
		bay.size = Vector2(220, 300)
		c.add_child(bay)
	return c


func _clear() -> void:
	if stage != null:
		stage.queue_free()
	stage = _backdrop()
	root.add_child(stage)


func _card(reps: Array, name: String, mid := -1.0) -> void:
	_clear()
	var card := ScoutCard.new()
	stage.add_child(card)
	card.show_reps(reps, mid >= 0.0)
	await _frames(4)
	if mid >= 0.0:
		card.finish_animation()
		card.anim_t = mid
	await _frames(3)
	await _save(name)


func _board(rows: Array, name: String, from_round := -1, mid := -1.0) -> void:
	_clear()
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 60)
	stage.add_child(m)
	var j := Jumbotron.new()
	m.add_child(j)
	j.set_rows(rows, mid >= 0.0, from_round)
	j.set_ticker(CombineBoard.stub_ticker())
	await _frames(4)
	if mid >= 0.0:
		j.finish_animation()
		j.anim_t = mid
	await _frames(3)
	await _save(name)


func _screen(rows: Array) -> void:
	_clear()
	var s := JumbotronScreen.new()
	stage.add_child(s)
	s.board.set_rows(rows, false)
	s.board.set_ticker(CombineBoard.stub_ticker().slice(0, 1))
	await _frames(4)
	await RenderingServer.frame_post_draw
	s.texture().get_image().save_png("%s/6_screen_texture.png" % out)
	print("saved 6_screen_texture")
	# On a 14 x 6 box like the facility's, under a camera on the concourse floor.
	_clear()
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	svc.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#0d1118")
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.7)
	vp.add_child(env)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(14, 6, 0.4)
	mesh.mesh = box
	mesh.position = Vector3(0, 7, -19.4)
	vp.add_child(mesh)
	var screen := JumbotronScreen.attach(mesh)
	screen.board.set_rows(rows, false)
	screen.board.set_ticker(CombineBoard.stub_ticker().slice(0, 1))
	var floor_mesh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	floor_mesh.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#3a3f2a")
	floor_mesh.material_override = fm
	vp.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(-2.5, 2.2, -6.5)
	vp.add_child(cam)
	cam.look_at(Vector3(0, 6.5, -19.4))
	cam.current = true
	await _frames(8)
	await _save("7_screen_in_3d")


func _run() -> void:
	var lab := CombineBoard.stub_station_reps(&"weapons_lab", 2)
	await _card(lab, "1a_scout_card_mid", 0.45)
	await _card(lab, "1b_scout_card")
	await _card(CombineBoard.stub_station_reps(&"range", 0, 11), "2_scout_card_last_rep")
	await _card([CombineBoard.stub_rep(&"hill", Stats.ANCHOR, 52.0, 1, 4)], "3_scout_card_single_task")
	var rows := CombineBoard.stub_leaderboard()
	await _board(rows, "4_jumbotron")
	var before := 3
	for r in rows:
		if r["is_player"]:
			before = CombineBoard.round_rank(int(r["draft_round"])) + 1
	await _board(rows, "5a_jumbotron_round_flip_mid", before, 0.3)
	await _board(rows, "5b_jumbotron_round_flip", before)
	await _screen(rows)
