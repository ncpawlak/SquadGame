extends Node3D
## Outfit Lab: one window to dress, pose and inspect the modular GltfSoldierModel (base body + SoldierParts) without
## booting a match.
##   godot --path . res://tools/outfit_lab.tscn
## Left panel: a part per slot (the "!" marks parts worn but not drawn: hidden by another part or missing a
## requirement), clip / scrub / speed / rifle, camera presets that follow a bone, debug views (bare body, covered skin,
## parts x-ray, wireframe, bones, per-part visibility) and an inspector that edits a worn part's rules and saves its .tres.
## Parts reload from disk on "Reload parts", or by themselves when "Auto-reload" is on and a part file changes (run the
## fitter in another terminal, the soldier re-dresses). The loadout is kept in user://outfit_lab_loadout.json.
## Mouse: left drag orbits, right / middle drag pans, wheel zooms. Keys: Space play / pause, F frame the preset again,
## [ / ] previous / next team kit, F12 screenshot to shots/lab/.
## Team kit: a league team's home or away colours on the soldier (shirt panels, trousers' multicam green), as in a match.
## Shots without the UI (needs a window, not --headless):
##   godot --path . res://tools/outfit_lab.tscn -- --shots shots/lab --parts helmet_mich,glove_tactical_R
##       [--pose idle_aiming@0.5 | --pose rest] [--views full_front,head_R,hand_R] [--size 1280x720] [--rifle off] [--ui]
##       [--team BKN,BOS:away]    (several teams: one set of views each, file names prefixed with the team)
##       [--hair 3]    (facial hair colour: index into Look.HAIR, or an html colour like 3a2a1e)
## `--parts none` shows the undressed body; without --parts the saved loadout is used.

const SAVE_PATH := "user://outfit_lab_loadout.json"
const TEAM_PATH := "user://outfit_lab_team.txt"
const SHOT_DIR := "shots/lab"
const DEFAULT_PARTS := SoldierLook3D.DEFAULT_PARTS
const REST := "(rest pose)"
## name: [bone ("" = the model's feet), height above it, yaw, pitch, distance]. The soldier faces -Z, his right is +X.
const VIEWS := {
	"full_front": ["", 0.95, PI, 0.08, 3.0],
	"full_back": ["", 0.95, 0.0, 0.08, 3.0],
	"full_34": ["", 0.95, PI + 0.7, 0.12, 3.0],
	"full_34_R": ["", 0.95, PI - 0.7, 0.12, 3.0],
	"head": ["Head", 0.08, PI, 0.05, 0.75],
	"head_L": ["Head", 0.08, -PI * 0.5, 0.05, 0.7],
	"head_R": ["Head", 0.08, PI * 0.5, 0.05, 0.7],
	"head_back": ["Head", 0.08, 0.0, 0.1, 0.75],
	"torso": ["Spine1", 0.0, PI, 0.05, 1.3],
	"torso_side": ["Spine1", 0.0, PI * 0.5, 0.05, 1.3],
	"torso_top": ["Spine2", 0.0, PI * 0.5, 1.45, 1.2],
	"arm_L": ["LeftForeArm", 0.0, -PI * 0.5, 0.1, 1.0],
	"arm_R": ["RightForeArm", 0.0, PI * 0.5, 0.1, 1.0],
	"hand_L": ["LeftHand", 0.0, -PI * 0.5 - 0.4, 0.3, 0.55],
	"hand_R": ["RightHand", 0.0, PI * 0.5 + 0.4, 0.3, 0.55],
	"legs": ["", 0.55, PI + 0.4, 0.05, 1.8],
	"feet": ["", 0.15, PI + 0.5, 0.25, 1.1],
}

var model: GltfSoldierModel
var loadout := SoldierLoadout.new()
var cam := Camera3D.new()
var cam_target := Vector3(0, 0.95, 0)
var cam_yaw := PI
var cam_pitch := 0.08
var cam_dist := 3.0
var follow_bone := ""
var follow_height := 0.0
var follow := true
var playing := true
var speed := 1.0
var clip := "breathing_idle"
var rifle_on := true
var view := "full_front"
## The kit on the soldier: a team abbrev (LeagueData.TEAMS) or "" for the parts' baked colours; `away` picks the away kit.
var team := ""
var away := false
var teams: Array[Team] = []

var _ui := CanvasLayer.new()
var _panel_box := VBoxContainer.new()
var _slot_opts := {}    # slot -> OptionButton
var _clip_opt := OptionButton.new()
var _play_btn := Button.new()
var _time := HSlider.new()
var _time_lbl := Label.new()
var _view_opt := OptionButton.new()
var _team_opt := OptionButton.new()
var _away_chk: CheckBox
var _kit_lbl := Label.new()
var _parts_box := VBoxContainer.new()
var _info := Label.new()
var _status := Label.new()
var _insp_opt := OptionButton.new()
var _insp := {}    # field -> control
var _insp_info := Label.new()
var _bones := MeshInstance3D.new()
var _bone_mesh := ImmediateMesh.new()
var _covered := MeshInstance3D.new()
var _show_bones := false
var _bare := false
var _xray := false
var _body_on := true
var _auto := false
var _mtimes := {}
var _poll := 0.0
var _hidden_parts := {}    # part id -> true: switched off in the part list
var _xray_mats := {}
var _syncing := false
var _tri_cache := {}
## False: the loadout file is read but never written (CLI shots, tests).
var persist := true


func _init() -> void:
	RenderingServer.set_debug_generate_wireframes(true)


func _ready() -> void:
	GltfSoldierModel.base_body = true
	GltfSoldierModel.default_loadout = null
	for i in LeagueData.TEAMS.size():
		teams.append(League.team_from_row(LeagueData.TEAMS[i], i + 1))
	teams.sort_custom(func(a: Team, b: Team): return a.abbrev < b.abbrev)
	_build_world()
	model = GltfSoldierModel.new()
	add_child(model)
	_build_bone_view()
	_build_ui()
	var cli := _parse_cli()
	if cli.has("shots"):
		persist = false
	if cli.has("parts"):
		loadout = SoldierLoadout.new()
		for id in cli["parts"]:
			loadout.equip(id)
	else:
		load_loadout()
	_redress()
	if cli.has("teams"):
		var t: String = cli["teams"][0]
		set_team(t.get_slice(":", 0), t.ends_with(":away"))
	else:
		_load_team()
	play(clip)
	set_view(view)
	_mtimes = _part_mtimes()
	if cli.has("shots"):
		_run_shots.call_deferred(cli)


# --- world -------------------------------------------------------------------------------------------------------

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.17, 0.18, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.57, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	for l in [[Vector3(-0.7, 0.9, 0.0), 1.3, Color(1.0, 0.96, 0.9)],    # key, front left (the soldier faces -Z)
			[Vector3(-0.3, PI * 0.8, 0.0), 0.45, Color(0.8, 0.88, 1.0)],    # fill, front right
			[Vector3(-0.4, 0.0, 0.0), 0.7, Color(1, 1, 1)]]:    # rim, from behind
		var d := DirectionalLight3D.new()
		d.rotation = l[0]
		d.light_energy = l[1]
		d.light_color = l[2]
		add_child(d)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8, 8)
	ground.mesh = plane
	var grid := ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
shader_type spatial;
render_mode unshaded;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(wp.xz * 4.0 - 0.5) - 0.5) / fwidth(wp.xz * 4.0);
	float line = 1.0 - min(min(g.x, g.y), 1.0);
	vec2 m = abs(fract(wp.xz - 0.5) - 0.5) / fwidth(wp.xz);
	float major = 1.0 - min(min(m.x, m.y), 1.0);
	float fade = 1.0 - smoothstep(1.5, 4.0, length(wp.xz));
	ALBEDO = vec3(0.13, 0.14, 0.15) + vec3(0.06) * line * fade + vec3(0.12) * major * fade;
}
"""
	ground.material_override = grid
	add_child(ground)
	cam.fov = 40.0
	cam.near = 0.02
	add_child(cam)
	cam.make_current()


func _build_bone_view() -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.vertex_color_use_as_albedo = true
	m.render_priority = 10
	_bones.mesh = _bone_mesh
	_bones.material_override = m
	_bones.visible = false
	add_child(_bones)
	var c := StandardMaterial3D.new()
	c.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	c.albedo_color = Color(1.0, 0.1, 0.4, 0.55)
	c.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	c.no_depth_test = true
	c.cull_mode = BaseMaterial3D.CULL_DISABLED
	c.render_priority = 5
	_covered.material_override = c
	_covered.visible = false


# --- outfit --------------------------------------------------------------------------------------------------------

## Puts part `id` on ("" or "none" takes off whatever fills `slot`).
func equip(id: String, slot := "") -> void:
	if id == "" or id == "none":
		loadout.clear_slot(StringName(slot))
	else:
		loadout.equip(id)
	_redress()


func clear_outfit() -> void:
	loadout = SoldierLoadout.new()
	_redress()


func _redress() -> void:
	model.set_loadout(loadout.duplicate(true))
	_xray_mats.clear()
	if _covered.get_parent() == null:
		model.skeleton().add_child(_covered)
	_apply_debug()
	_refresh_slots()
	_refresh_parts()
	save_loadout()


func save_loadout() -> void:
	if not persist:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(loadout.to_dict(), "  "))


func load_loadout() -> void:
	loadout = SoldierLoadout.new()
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	var d = JSON.parse_string(txt) if txt != "" else null
	if d is Dictionary:
		for s in d:
			if PartCatalog.get_part(StringName(d[s])) != null:
				loadout.parts[StringName(s)] = StringName(d[s])
	else:
		for id in DEFAULT_PARTS:
			if PartCatalog.get_part(StringName(id)) != null:
				loadout.equip(id)


# --- team kit ------------------------------------------------------------------------------------------------------

func team_by_abbrev(abbrev: String) -> Team:
	for t in teams:
		if t.abbrev == abbrev:
			return t
	return null


## Dresses the soldier in `abbrev`'s kit as the match viewer would (TeamKit.team_kit: home = primary main, away =
## secondary main), or back to the parts' baked colours for "" / an unknown team.
func set_team(abbrev: String, away_kit := false) -> void:
	var t := team_by_abbrev(abbrev)
	team = t.abbrev if t != null else ""
	away = away_kit
	if t == null:
		model.clear_team_kit()
		_kit_lbl.text = "baked colours"
	else:
		var k := TeamKit.team_kit(t, away)
		model.set_outfit(k["main"], k["trim"], k["base"])
		_kit_lbl.text = "%s %s kit   main #%s  trim #%s  base #%s" % [t.abbrev, "away" if away else "home",
				k["main"].to_html(false), k["trim"].to_html(false), k["base"].to_html(false)]
	_syncing = true
	var idx := 0
	for i in _team_opt.item_count:
		if _team_opt.get_item_metadata(i) == team:
			idx = i
	_team_opt.select(idx)
	if _away_chk != null:
		_away_chk.set_pressed_no_signal(away)
	_syncing = false
	if persist:
		var f := FileAccess.open(TEAM_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string("%s%s" % [team, ":away" if away else ""])


## The next / previous team in the list (wrapping through "baked").
func step_team(dir: int) -> void:
	var n := _team_opt.item_count
	set_team(_team_opt.get_item_metadata(posmod(_team_opt.selected + dir, n)), away)


func _load_team() -> void:
	var s := FileAccess.get_file_as_string(TEAM_PATH).strip_edges()
	set_team(s.get_slice(":", 0), s.ends_with(":away"))


## A swatch of the team's primary (left) and secondary (right) for the team list.
static func _swatch(t: Team) -> Texture2D:
	var img := Image.create(28, 14, false, Image.FORMAT_RGB8)
	img.fill_rect(Rect2i(0, 0, 14, 14), t.color)
	img.fill_rect(Rect2i(14, 0, 14, 14), t.color2)
	return ImageTexture.create_from_image(img)


## Rereads every part from disk and re-dresses (after a refit).
func reload_parts() -> void:
	PartCatalog.reload(true)
	OutfitAssembler.clear_cache()
	for s in loadout.parts.keys():
		if PartCatalog.get_part(loadout.parts[s]) == null:
			loadout.parts.erase(s)
	_redress()
	_mtimes = _part_mtimes()
	_say("parts reloaded (%d)" % PartCatalog.all().size())


func _part_mtimes() -> Dictionary:
	var out := {}
	_scan_mtimes(PartCatalog.ROOT, out)
	return out


func _scan_mtimes(dir: String, out: Dictionary) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".tres") or f.ends_with(".res") or f.ends_with(".import"):
			out[dir + f] = FileAccess.get_modified_time(dir + f)
	for sub in d.get_directories():
		_scan_mtimes(dir + sub + "/", out)


func drawn_parts() -> Array[SoldierPart]:
	return OutfitAssembler.resolve(loadout)


# --- pose ----------------------------------------------------------------------------------------------------------

## Plays `clip_name` (REST or "rest" for the bind pose).
func play(clip_name: String) -> void:
	clip = clip_name
	var anim := model.animation_player()
	if clip_name == REST or clip_name == "rest":
		clip = REST
		anim.stop()
		model.skeleton().reset_bone_poses()
		model.rifle_rig().active = false
		model.rifle_node().visible = false
	else:
		model.play_clip(StringName(clip_name))
		var armed := _armed()
		model.rifle_rig().active = armed
		model.rifle_node().visible = armed
		anim.speed_scale = speed if playing else 0.0
	_sync_clip_ui()


## The rifle is drawn (and the hands IK onto it) when it is switched on and the clip holds one (not UNARMED_CLIPS, nor a
## clip imported with the "unarmed" meta, like tools/combine_clips.json's).
func _armed() -> bool:
	if not rifle_on or StringName(clip) in GltfSoldierModel.UNARMED_CLIPS:
		return false
	var a := model.animation_player().get_animation(clip)
	return a == null or not a.get_meta("unarmed", false)


func set_playing(on: bool) -> void:
	playing = on
	if clip != REST:
		model.animation_player().speed_scale = speed if on else 0.0
	_play_btn.text = "Pause" if on else "Play"


func seek(t: float) -> void:
	if clip == REST:
		return
	set_playing(false)
	model.animation_player().seek(t, true)


func set_rifle(on: bool) -> void:
	rifle_on = on
	if clip != REST:
		model.rifle_rig().active = _armed()
		model.rifle_rig().snap()
		model.rifle_node().visible = _armed()


func _sync_clip_ui() -> void:
	_syncing = true
	for i in _clip_opt.item_count:
		if _clip_opt.get_item_text(i) == clip:
			_clip_opt.select(i)
	var length := 0.0 if clip == REST else model.animation_player().current_animation_length
	_time.max_value = maxf(length, 0.01)
	_syncing = false


func _on_time(t: float) -> void:
	if not _syncing:
		seek(t)


func _on_speed(v: float) -> void:
	speed = v
	if playing and clip != REST:
		model.animation_player().speed_scale = v


func _on_view(i: int) -> void:
	follow = true
	set_view(_view_opt.get_item_text(i))


func _on_auto(on: bool) -> void:
	_auto = on
	_mtimes = _part_mtimes()


func _on_default() -> void:
	loadout = SoldierLoadout.of(DEFAULT_PARTS.filter(func(id): return PartCatalog.get_part(id) != null))
	_redress()


func _on_copy() -> void:
	var ids := ",".join(loadout.part_ids())
	DisplayServer.clipboard_set(ids)
	_say("copied: " + ids)


# --- camera --------------------------------------------------------------------------------------------------------

func set_view(view_name: String) -> void:
	if not VIEWS.has(view_name):
		push_warning("no view %s (%s)" % [view_name, ", ".join(VIEWS.keys())])
		return
	view = view_name
	var v: Array = VIEWS[view_name]
	follow_bone = v[0]
	follow_height = v[1]
	cam_yaw = v[2]
	cam_pitch = v[3]
	cam_dist = v[4]
	cam_target = _follow_point()
	for i in _view_opt.item_count:
		if _view_opt.get_item_text(i) == view_name:
			_view_opt.select(i)
	_place_cam()


func _follow_point() -> Vector3:
	if follow_bone == "":
		return model.global_position + Vector3(0, follow_height, 0)
	var sk := model.skeleton()
	var b := sk.find_bone("mixamorig_" + follow_bone)
	if b < 0:
		return model.global_position + Vector3(0, 1.0, 0)
	return sk.global_transform * sk.get_bone_global_pose(b).origin + Vector3(0, follow_height, 0)


func _place_cam() -> void:
	var off := Vector3(sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch)) * cam_dist
	cam.global_position = cam_target + off
	cam.look_at(cam_target, Vector3.UP)


func _unhandled_input(e: InputEvent) -> void:
	var mm := e as InputEventMouseMotion
	var mb := e as InputEventMouseButton
	var key := e as InputEventKey
	if mm != null:
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			cam_yaw -= mm.relative.x * 0.008
			cam_pitch = clampf(cam_pitch + mm.relative.y * 0.006, -1.4, 1.4)
			_place_cam()
		elif mm.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			follow_bone = ""
			follow = false
			var b := cam.global_transform.basis
			cam_target += (-b.x * mm.relative.x + b.y * mm.relative.y) * cam_dist * 0.0015
			_place_cam()
	elif mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = maxf(0.15, cam_dist * 0.9)
			_place_cam()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = minf(12.0, cam_dist * 1.1)
			_place_cam()
	elif key != null and key.pressed and not key.echo:
		match key.keycode:
			KEY_BRACKETLEFT:
				step_team(-1)
			KEY_BRACKETRIGHT:
				step_team(1)
			KEY_SPACE:
				set_playing(not playing)
			KEY_F:
				follow = true
				set_view(view)
			KEY_F12:
				screenshot()


# --- debug views ---------------------------------------------------------------------------------------------------

func set_debug(what: String, on: bool) -> void:
	match what:
		"bare":
			_bare = on
			if not on:
				_redress()    # set_loadout puts the covered body back
				return
		"covered":
			_covered.visible = on
		"xray":
			_xray = on
		"body":
			_body_on = on
		"bones":
			_show_bones = on
			_bones.visible = on
		"wireframe":
			get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME if on else Viewport.DEBUG_DRAW_DISABLED
	_apply_debug()


func _apply_debug() -> void:
	var body := model.body_instance()
	body.visible = _body_on
	if _bare:
		body.mesh = model.bare_body_mesh()
	_covered.mesh = _covered_mesh() if _covered.visible else null
	for mi in model.worn_instances():
		var id := String(mi.name)
		mi.visible = not _hidden_parts.has(id)
		if _xray:
			if not _xray_mats.has(id):
				var src := mi.material_override
				var m := StandardMaterial3D.new()
				m.albedo_texture = src.albedo_texture if src is StandardMaterial3D \
						else (src as ShaderMaterial).get_shader_parameter("albedo_tex")
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_color.a = 0.35
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
				_xray_mats[id] = [mi.material_override, m]
			mi.material_override = _xray_mats[id][1]
		elif _xray_mats.has(id):
			mi.material_override = _xray_mats[id][0]


## The body triangles the drawn parts cover (as OutfitAssembler.dress hides them).
func _covered_tris() -> Dictionary:
	var hide := {}
	var drawn := drawn_parts()
	var ids := []
	for p in drawn:
		ids.append(String(p.id))
	for p in drawn:
		for t in p.mesh.get_meta("hide_body", PackedInt32Array()):
			hide[t] = true
		var th: Dictionary = p.mesh.get_meta("tuck_hide", {})
		for other in th:
			if String(other) in ids:
				for t in th[other]:
					hide[t] = true
	return hide


func _covered_mesh() -> ArrayMesh:
	var hide := _covered_tris()
	if hide.is_empty():
		return null
	var base := model.bare_body_mesh()
	var a := base.surface_get_arrays(0)
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for t in hide:
		keep.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
	a[Mesh.ARRAY_INDEX] = keep
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
			base.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	_covered.skin = model.body_instance().skin
	_covered.skeleton = _covered.get_path_to(model.skeleton())
	return m


func _draw_bones() -> void:
	_bone_mesh.clear_surfaces()
	var sk := model.skeleton()
	_bone_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for b in sk.get_bone_count():
		var p := sk.get_bone_parent(b)
		if p < 0:
			continue
		var bname := sk.get_bone_name(b)
		_bone_mesh.surface_set_color(Color(0.3, 1.0, 0.4) if "Left" in bname else Color(1.0, 0.8, 0.2) if "Right" in bname else Color(0.4, 0.8, 1.0))
		_bone_mesh.surface_add_vertex(sk.global_transform * sk.get_bone_global_pose(p).origin)
		_bone_mesh.surface_add_vertex(sk.global_transform * sk.get_bone_global_pose(b).origin)
	_bone_mesh.surface_end()


# --- frame -----------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if follow and follow_bone != "":
		cam_target = _follow_point()
		_place_cam()
	if _show_bones:
		_draw_bones()
	var anim := model.animation_player()
	if clip != REST and anim.is_playing():
		_time.set_value_no_signal(anim.current_animation_position)
		_time_lbl.text = "%.2f / %.2f s" % [anim.current_animation_position, anim.current_animation_length]
	_info.text = _info_text()
	if _auto:
		_poll += delta
		if _poll >= 1.0:
			_poll = 0.0
			var now := _part_mtimes()
			if now != _mtimes:
				reload_parts()


func _info_text() -> String:
	var body_tris := _tris(model.body_instance().mesh)
	var total := body_tris
	var lines := PackedStringArray()
	lines.append("FPS %d   %.1f ms" % [Engine.get_frames_per_second(), 1000.0 / maxf(1.0, Engine.get_frames_per_second())])
	lines.append("clip %s   view %s" % [clip, view])
	lines.append("body %d tris (bare %d)" % [body_tris, _tris(model.bare_body_mesh())])
	for mi in model.worn_instances():
		var n := _tris(mi.mesh)
		total += n
		lines.append("  %s %d" % [mi.name, n])
	lines.append("total %d tris" % total)
	return "\n".join(lines)


func _tris(m: Mesh) -> int:
	if m == null:
		return 0
	var k := m.get_instance_id()
	if not _tri_cache.has(k):
		var n := 0
		for s in m.get_surface_count():
			var a := m.surface_get_arrays(s)
			var idx = a[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		_tri_cache[k] = n
	return _tri_cache[k]


# --- screenshots -----------------------------------------------------------------------------------------------------

func screenshot(shot_name := "") -> String:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	if shot_name == "":
		shot_name = "lab_%s" % Time.get_datetime_string_from_system().replace(":", "-")
	var path := "%s/%s.png" % [SHOT_DIR, shot_name]
	_capture(path)
	return path


func _capture(path: String) -> void:
	_ui.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path)
	_ui.visible = true
	_say("saved %s" % path)
	print("saved ", path)


func _parse_cli() -> Dictionary:
	var args := OS.get_cmdline_user_args()
	var out := {}
	var i := 0
	while i < args.size():
		var a := args[i]
		var v := args[i + 1] if i + 1 < args.size() else ""
		match a:
			"--shots":
				out["shots"] = v
			"--parts":
				out["parts"] = [] if v == "none" else Array(v.split(","))
			"--pose":
				out["pose"] = v
			"--views":
				out["views"] = Array(v.split(","))
			"--size":
				out["size"] = v
			"--rifle":
				out["rifle"] = v != "off"
			"--team":
				out["teams"] = Array(v.split(","))
			"--hair":
				out["hair"] = v
			"--ui":
				out["ui"] = true
				i -= 1
			_:
				i -= 1
		i += 2
	return out


func _run_shots(cli: Dictionary) -> void:
	_ui.visible = cli.has("ui")
	if cli.has("size"):
		var wh: PackedStringArray = String(cli["size"]).split("x")
		DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	if cli.has("rifle"):
		set_rifle(cli["rifle"])
	if cli.has("hair"):
		var h: String = cli["hair"]
		model.set_hair(Look.HAIR[clampi(int(h), 0, Look.HAIR.size() - 1)] if h.is_valid_int() else Color.html(h))
	var pose: String = cli.get("pose", "idle")
	var at := -1.0
	if "@" in pose:
		at = float(pose.get_slice("@", 1))
		pose = pose.get_slice("@", 0)
	play(pose)
	for i in 3: await get_tree().process_frame
	if at >= 0.0 and clip != REST:
		model.pose_at(at)
	else:
		set_playing(false)
	var dir: String = cli["shots"]
	DirAccess.make_dir_recursive_absolute(dir)
	var views: Array = cli.get("views", ["full_front", "full_back", "full_34", "head_L", "head_R", "hand_L", "hand_R",
			"arm_L", "arm_R", "feet"])
	var kits: Array = cli.get("teams", [""])
	for t: String in kits:
		set_team(t.get_slice(":", 0), t.ends_with(":away"))
		var prefix := "" if kits.size() == 1 else "%s_" % t.replace(":", "_")
		for v in views:
			set_view(v)
			for i in 3: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png("%s/%s%s.png" % [dir, prefix, v])
			print("saved %s/%s%s.png" % [dir, prefix, v])
	get_tree().quit()


# --- UI ----------------------------------------------------------------------------------------------------------------

func _build_ui() -> void:
	add_child(_ui)
	var panel := PanelContainer.new()
	panel.anchor_bottom = 1.0
	panel.custom_minimum_size = Vector2(330, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.1, 0.88)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	panel.add_theme_stylebox_override("panel", sb)
	_ui.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	_panel_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_panel_box)

	_header("OUTFIT")
	for slot in SoldierPart.SLOTS:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = String(slot)
		l.custom_minimum_size.x = 90
		row.add_child(l)
		var o := OptionButton.new()
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		o.clip_text = true
		o.item_selected.connect(func(i): equip(o.get_item_metadata(i), String(slot)))
		row.add_child(o)
		_slot_opts[slot] = o
		_panel_box.add_child(row)
	_buttons([["Clear", clear_outfit], ["Default", _on_default], ["Copy ids", _on_copy]])
	_buttons([["Reload parts", reload_parts]])
	_check("Auto-reload when part files change", false, _on_auto)

	_header("TEAM KIT")
	_team_opt.add_item("(baked colours)")
	_team_opt.set_item_metadata(0, "")
	for t in teams:
		_team_opt.add_icon_item(_swatch(t), "%s  %s" % [t.abbrev, t.name])
		_team_opt.set_item_metadata(_team_opt.item_count - 1, t.abbrev)
	_team_opt.clip_text = true
	_team_opt.item_selected.connect(func(i): if not _syncing: set_team(_team_opt.get_item_metadata(i), away))
	_panel_box.add_child(_team_opt)
	_away_chk = _check("Away kit (secondary colour main)", false, func(on): set_team(team, on))
	_buttons([["< Prev ( [ )", func(): step_team(-1)], ["Next ( ] ) >", func(): step_team(1)]])
	_kit_lbl.add_theme_font_size_override("font_size", 12)
	_kit_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_box.add_child(_kit_lbl)

	_header("HAIR (facial hair colour)")
	var hair_opt := OptionButton.new()
	for i in Look.HAIR.size():
		var img := Image.create(16, 16, false, Image.FORMAT_RGB8)
		img.fill(Look.HAIR[i])
		hair_opt.add_icon_item(ImageTexture.create_from_image(img), "Look.HAIR[%d]  #%s" % [i, Look.HAIR[i].to_html(false)])
	hair_opt.select(1)
	hair_opt.item_selected.connect(func(i): model.set_hair(Look.HAIR[i]))
	_panel_box.add_child(hair_opt)

	_header("POSE")
	_clip_opt.add_item(REST)
	var clips := Array(model.animation_player().get_animation_list())
	clips.sort()
	for c in clips:
		if c != "RESET":
			_clip_opt.add_item(c)
	_clip_opt.item_selected.connect(func(i): play(_clip_opt.get_item_text(i)))
	_panel_box.add_child(_clip_opt)
	var prow := HBoxContainer.new()
	_play_btn.text = "Pause"
	_play_btn.pressed.connect(func(): set_playing(not playing))
	prow.add_child(_play_btn)
	_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time.step = 0.001
	_time.value_changed.connect(_on_time)
	prow.add_child(_time)
	_panel_box.add_child(prow)
	_panel_box.add_child(_time_lbl)
	_slider("speed", 0.05, 2.0, 1.0, _on_speed)
	_check("Rifle + arm IK", true, set_rifle)

	_header("CAMERA")
	for v in VIEWS:
		_view_opt.add_item(v)
	_view_opt.item_selected.connect(_on_view)
	_panel_box.add_child(_view_opt)
	_check("Follow bone", true, func(on): follow = on)
	_buttons([["Screenshot (F12)", func(): screenshot()]])

	_header("DEBUG")
	_check("Body", true, func(on): set_debug("body", on))
	_check("Bare body (no covered skin removed)", false, func(on): set_debug("bare", on))
	_check("Covered skin (pink, through parts)", false, func(on): set_debug("covered", on))
	_check("Parts x-ray", false, func(on): set_debug("xray", on))
	_check("Wireframe", false, func(on): set_debug("wireframe", on))
	_check("Bones", false, func(on): set_debug("bones", on))
	_panel_box.add_child(_parts_box)

	_header("INSPECTOR")
	_insp_opt.item_selected.connect(func(_i): _inspect())
	_panel_box.add_child(_insp_opt)
	_insp["display_name"] = _field("name")
	var layer := OptionButton.new()
	for k in SoldierPart.Layer.keys():
		layer.add_item(k)
	_insp["layer"] = _row("layer", layer)
	_insp["tags"] = _field("tags")
	_insp["hides_slots"] = _field("hides")
	_insp["requires"] = _field("requires")
	_insp_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_insp_info.add_theme_font_size_override("font_size", 12)
	_panel_box.add_child(_insp_info)
	_buttons([["Apply", func(): _apply_inspector(false)], ["Save .tres", func(): _apply_inspector(true)]])
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_box.add_child(_status)

	_info.anchor_left = 1.0
	_info.anchor_right = 1.0
	_info.offset_left = -300
	_info.offset_top = 8
	_info.offset_right = -10
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_info.add_theme_color_override("font_shadow_color", Color.BLACK)
	_ui.add_child(_info)
	var help := Label.new()
	help.text = "LMB orbit   RMB/MMB pan   wheel zoom   Space play/pause   F reframe   F12 shot"
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.anchor_left = 1.0
	help.anchor_right = 1.0
	help.offset_left = -560
	help.offset_top = -26
	help.offset_right = -10
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	help.modulate = Color(1, 1, 1, 0.6)
	_ui.add_child(help)


func _header(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	_panel_box.add_child(HSeparator.new())
	_panel_box.add_child(l)


func _buttons(list: Array) -> void:
	var row := HBoxContainer.new()
	for b in list:
		var btn := Button.new()
		btn.text = b[0]
		btn.pressed.connect(b[1])
		row.add_child(btn)
	_panel_box.add_child(row)


func _check(t: String, on: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = t
	c.button_pressed = on
	c.toggled.connect(cb)
	_panel_box.add_child(c)
	return c


func _slider(t: String, lo: float, hi: float, v: float, cb: Callable) -> void:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	_row(t, s)


func _field(t: String) -> LineEdit:
	var e := LineEdit.new()
	_row(t, e)
	return e


func _row(t: String, c: Control) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = t
	l.custom_minimum_size.x = 70
	row.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(c)
	_panel_box.add_child(row)
	return c


func _refresh_slots() -> void:
	var drawn := {}
	for p in drawn_parts():
		drawn[p.id] = true
	for slot in _slot_opts:
		var o: OptionButton = _slot_opts[slot]
		o.clear()
		o.add_item("(none)")
		o.set_item_metadata(0, "none")
		var worn := loadout.part_in(slot)
		for p in PartCatalog.for_slot(slot):
			var label := p.display_name if p.display_name != "" else String(p.id)
			if p.id == worn and not drawn.has(p.id):
				label = "! " + label + "  (not drawn)"
			o.add_item(label)
			o.set_item_metadata(o.item_count - 1, String(p.id))
			o.set_item_tooltip(o.item_count - 1, "%s  slots %s  %d tris" % [p.id, ",".join(p.slots), p.tri_count])
			if p.id == worn:
				o.select(o.item_count - 1)
		if worn == &"":
			o.select(0)


func _refresh_parts() -> void:
	for c in _parts_box.get_children():
		c.queue_free()
	var prev := _insp_opt.get_item_text(_insp_opt.selected) if _insp_opt.selected >= 0 else ""
	_insp_opt.clear()
	for mi in model.worn_instances():
		var c := CheckBox.new()
		c.text = "show %s" % mi.name
		c.button_pressed = not _hidden_parts.has(String(mi.name))
		c.toggled.connect(_on_part_shown.bind(String(mi.name)))
		_parts_box.add_child(c)
	for id in loadout.part_ids():
		_insp_opt.add_item(String(id))
		if String(id) == prev:
			_insp_opt.select(_insp_opt.item_count - 1)
	_inspect()


func _on_part_shown(on: bool, id: String) -> void:
	if on:
		_hidden_parts.erase(id)
	else:
		_hidden_parts[id] = true
	_apply_debug()


func _inspect() -> void:
	var p := _inspected()
	for k in _insp:
		if _insp[k] is LineEdit:
			_insp[k].editable = p != null
		else:
			_insp[k].disabled = p == null
	if p == null:
		_insp_info.text = ""
		return
	_insp["display_name"].text = p.display_name
	(_insp["layer"] as OptionButton).select(p.layer)
	_insp["tags"].text = ",".join(p.tags)
	_insp["hides_slots"].text = ",".join(p.hides_slots)
	var req := PackedStringArray()
	for s in p.requires:
		req.append("%s=%s" % [s, p.requires[s]])
	_insp["requires"].text = ",".join(req)
	var drawn := drawn_parts().any(func(d): return d.id == p.id)
	_insp_info.text = "%s\nslots %s   %d tris   hides %d body tris%s\ncovers %s\n%s" % [p.resource_path,
			",".join(p.slots), p.tri_count, p.mesh.get_meta("hide_body", PackedInt32Array()).size(),
			"" if drawn else "   NOT DRAWN", ",".join(p.covers),
			"requires as slot=tag (slot= for empty); tags / hides comma separated"]


func _inspected() -> SoldierPart:
	if _insp_opt.selected < 0:
		return null
	return PartCatalog.get_part(StringName(_insp_opt.get_item_text(_insp_opt.selected)))


func _apply_inspector(save: bool) -> void:
	var p := _inspected()
	if p == null:
		return
	p.display_name = _insp["display_name"].text
	p.layer = (_insp["layer"] as OptionButton).selected
	p.tags = _csv(_insp["tags"].text)
	p.hides_slots = _csv(_insp["hides_slots"].text)
	var req := {}
	for kv in _csv(_insp["requires"].text):
		req[kv.get_slice("=", 0).strip_edges()] = kv.get_slice("=", 1).strip_edges() if "=" in kv else ""
	p.requires = req
	OutfitAssembler.clear_cache()
	_redress()
	if save:
		var err := ResourceSaver.save(p, p.resource_path)
		_say("saved %s" % p.resource_path if err == OK else "save failed: %s" % error_string(err))
		_mtimes = _part_mtimes()


static func _csv(s: String) -> PackedStringArray:
	var out := PackedStringArray()
	for x in s.split(","):
		if x.strip_edges() != "":
			out.append(x.strip_edges())
	return out


func _say(t: String) -> void:
	_status.text = t
