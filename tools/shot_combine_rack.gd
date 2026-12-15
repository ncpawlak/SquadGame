## Combine 2.0 rack pickup / return frame sequence (CombineRangeSlice, the Weapons Lab's racks): a side camera on his arms
## through the whole pickup clip at the arms rack and the reversed clip at the return rack, plus a contact sheet.
##   godot --path . --windowed --fixed-fps 30 --script res://tools/shot_combine_rack.gd -- <out dir> [frames]
## Needs a real window (not --headless); --fixed-fps keeps the clips and the slice on the same 30 Hz clock.
## Output: <out dir>/rack_pick_NN.png, rack_return_NN.png, rack_sheet.png
extends SceneTree

const STEP := 1.0 / 30.0
const CELL := Vector2i(400, 450)

var out := "shots/combine_rack"
var frames := 12
var slice: CombineRangeSlice
var vp: SubViewport
var cam: Camera3D
var _cells: Array[Image] = []


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else out
	frames = int(args[1]) if args.size() > 1 else frames
	DirAccess.make_dir_recursive_absolute(out)
	vp = SubViewport.new()
	vp.size = CELL * 2
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	slice = CombineRangeSlice.new()
	slice.manual = true
	slice.spawn_npcs = false
	vp.add_child(slice)
	cam = Camera3D.new()
	cam.fov = 40.0
	slice.add_child(cam)
	await _ticks(1.0)
	slice.hud.visible = false
	var e := slice.anchor2("entry_gate", &"lab")
	slice.teleport(e + CombineStations.inward(e) * 1.5)
	await _ticks(STEP)
	slice.approach_enter(false)
	await _ticks(CombineRangeSlice.BEAT_SECS + STEP)
	slice.hud.visible = false
	var rack := slice.anchor2("arms_rack")
	slice.teleport(rack + Vector2(0, 2.0))
	await _ticks(0.3)
	slice.interact()
	await _sequence("rack_pick")
	await _ticks(1.0)
	slice.teleport(slice.anchor2("return_rack") + Vector2(0, 2.0))
	await _ticks(0.3)
	slice.start_rack(false)
	await _sequence("rack_return")
	await _ticks(1.0)
	_sheet()
	quit(0)


## Saves `frames` stills spread over the rack clip (and one just after it, settled back into his gait).
func _sequence(tag: String) -> void:
	var gap := (CombineRangeSlice.RACK_SECS + 0.4) / frames
	for i in frames + 1:
		await _ticks(gap if i > 0 else STEP)
		_aim_camera()
		await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png("%s/%s_%02d.png" % [out, tag, i])
		img.resize(CELL.x, CELL.y)
		_cells.append(img)


## From his left (the support arm) along the rack, a little toward its face, at chest height.
func _aim_camera() -> void:
	var b := slice.body
	var f := Vector3(-sin(b.rotation.y), 0, -cos(b.rotation.y))
	var left := -f.cross(Vector3.UP)
	var chest := b.global_position + Vector3(0, 0.9, 0)
	cam.global_position = chest + left * 2.8 + f * 0.7 + Vector3(0, 0.2, 0)
	cam.look_at(chest)
	cam.current = true


func _ticks(secs: float) -> void:
	var t := 0.0
	while t < secs - 0.0001:
		slice.tick(STEP)
		await process_frame
		t += STEP


func _sheet() -> void:
	var cols := frames + 1
	var rows := ceili(_cells.size() / float(cols))
	var scale := 0.5
	var w := int(CELL.x * scale)
	var h := int(CELL.y * scale)
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in _cells.size():
		var c := _cells[i].duplicate() as Image
		c.convert(Image.FORMAT_RGBA8)
		c.resize(w, h)
		sheet.blit_rect(c, Rect2i(Vector2i.ZERO, Vector2i(w, h)), Vector2i((i % cols) * w, (i / cols) * h))
	sheet.save_png("%s/rack_sheet.png" % out)
	print("saved rack_sheet ", sheet.get_size())
