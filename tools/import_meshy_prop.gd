extends SceneTree
## Turns a Meshy export (FBX or GLB, plus its loose PBR PNGs) into a contract-ready prop GLB (see PropSpec):
## metres, +Y up, long side on +X, origin bottom-centre, one mesh, textures cut to --tex (default 1024) for the web
## build. Normal maps are left out unless --normal (the arena prop shader and its LOW bake carry no tangents).
## Prints the size, tris and the PropsMeshy.PACK entry to add.
##   godot --headless --path . --script res://tools/import_meshy_prop.gd -- <src.fbx> <kind> <id> [--tex 1024] [--normal]
## Output: res://assets/props/meshy/<kind>/<id>.glb. Run `godot --headless --path . --import` afterwards.

const OUT_DIR := "res://assets/props/meshy"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: -- <src.fbx|glb> <kind> <id> [--tex 1024]")
		quit(1)
		return
	var tex := 1024
	var i := args.find("--tex")
	if i >= 0:
		tex = int(args[i + 1])
	quit(_run(args[0], StringName(args[1]), args[2], tex, args.has("--normal")))


func _run(src: String, kind: StringName, id: String, tex: int, with_normal: bool) -> int:
	var doc: GLTFDocument = FBXDocument.new() if src.get_extension().to_lower() == "fbx" else GLTFDocument.new()
	var st: GLTFState = FBXState.new() if doc is FBXDocument else GLTFState.new()
	if doc.append_from_file(src, st) != OK:
		push_error("cannot read " + src)
		return 1
	var scene := doc.generate_scene(st)
	var merged := ArrayMesh.new()
	PropModel._collect(scene, Transform3D(), merged)
	scene.free()
	var norm := PropFitter.normalise(merged.get_aabb(), Basis(), true)
	var mesh := PropModel.bake(merged, norm["xf"])
	var mat := _material(src, st, tex, with_normal)
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, mat)
	var root := Node3D.new()
	root.name = id
	var mi := MeshInstance3D.new()
	mi.name = id
	mi.mesh = mesh
	root.add_child(mi)
	mi.owner = root
	var out_dir := "%s/%s" % [OUT_DIR, kind]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var out := "%s/%s.glb" % [out_dir, id]
	var gdoc := GLTFDocument.new()
	var gst := GLTFState.new()
	gdoc.append_from_scene(root, gst)
	var err := gdoc.write_to_filesystem(gst, ProjectSettings.globalize_path(out))
	root.free()
	if err != OK:
		push_error("write failed %d" % err)
		return 1
	var size := mesh.get_aabb().size
	var tris := PropModel.count_triangles(mesh)
	print("%s  %s  size %.2f x %.2f x %.2f m (L x H x D)  tris %d  tex %d" % [out, kind, size.x, size.y, size.z, tris, tex])
	var cap := PropSpec.height_of(kind)
	print("  kind height cap %.2f m; fit %s" % [cap, PropSpec.Fit.keys()[PropSpec.fit_of(kind)]])
	print("  PACK entry: {\"kind\": &\"%s\", \"id\": \"%s\", \"material\": \"?\", \"collision\": \"?\"}," % [kind, id])
	return 0


## Albedo, normal and packed metal/rough (glTF: G = roughness, B = metal) from the loose PNGs beside the source
## (Meshy names them <stem>.png, <stem>_normal.png, <stem>_metallic_roughness.png, or separate _roughness.png and
## _metallic.png), else from the source's own.
func _material(src: String, st: GLTFState, tex: int, with_normal: bool) -> StandardMaterial3D:
	var stem := src.get_basename()
	var mat := StandardMaterial3D.new()
	var embedded: StandardMaterial3D = st.get_materials()[0] if not st.get_materials().is_empty() else null
	var alb := _tex(stem + ".png", tex, embedded.albedo_texture if embedded else null)
	var nrm := _tex(stem + "_normal.png", tex, embedded.normal_texture if embedded else null) if with_normal else null
	var mr := _tex(stem + "_metallic_roughness.png", tex, null)
	if mr == null:
		mr = _pack_mr(stem + "_roughness.png", stem + "_metallic.png", tex)
	mat.albedo_texture = alb
	if nrm:
		mat.normal_enabled = true
		mat.normal_texture = nrm
	if mr:
		mat.roughness = 1.0
		mat.metallic = 1.0
		mat.roughness_texture = mr
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic_texture = mr
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	else:
		mat.roughness = 0.9
	return mat


## Some Meshy exports ship separate greyscale roughness and metallic maps; pack them as glTF does (G = rough, B = metal).
## A missing metallic map means non-metal.
func _pack_mr(rough_path: String, metal_path: String, size: int) -> Texture2D:
	if not FileAccess.file_exists(rough_path):
		return null
	var r := _img(rough_path, size)
	var m := _img(metal_path, size) if FileAccess.file_exists(metal_path) else null
	var out := Image.create(r.get_width(), r.get_height(), false, Image.FORMAT_RGB8)
	for y in r.get_height():
		for x in r.get_width():
			out.set_pixel(x, y, Color(0.0, r.get_pixel(x, y).r, m.get_pixel(x, y).r if m else 0.0))
	return ImageTexture.create_from_image(out)


func _img(path: String, size: int) -> Image:
	var img := Image.load_from_file(path)
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	if img.get_width() != size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return img


func _tex(path: String, size: int, fallback: Texture2D) -> Texture2D:
	var img: Image
	if FileAccess.file_exists(path):
		img = Image.load_from_file(path)
	elif fallback:
		img = fallback.get_image()
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_width() > size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)
