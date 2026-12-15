class_name JumbotronScreen
extends SubViewport
## The Jumbotron drawn into a SubViewport, for the concourse's 3D screen. Lay it out at LOGICAL size (the same
## 14 x 6 shape as the facility's screen box) and render it `scale` times larger so it stays sharp up close.
##   var screen := JumbotronScreen.attach(jumbotron_mesh)     # material + texture wired up
##   screen.board.set_rows(rows)
## or, to wire your own material:  mat.albedo_texture = screen.texture()

const LOGICAL := Vector2i(1260, 540)

var board: Jumbotron


func _init(scale := 1.5) -> void:
	size = Vector2i(Vector2(LOGICAL) * scale)
	size_2d_override = LOGICAL
	size_2d_override_stretch = true
	transparent_bg = false
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	board = Jumbotron.new()
	board.max_rows = 5
	board.show_footnote = false
	board.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(board)


## The board as a texture for a 3D material (the screen must be in the tree to render).
func texture() -> ViewportTexture:
	return get_texture()


## An unshaded, self-lit material showing the board.
func make_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = texture()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m


## Builds a screen, parents it to `host` (default: the mesh) and puts the board on the mesh. A BoxMesh (the facility's
## grey-box screen) gets a quad on its front (+Z) face, since a box's UVs split a texture across its six faces; any
## other mesh gets the board as its material. Returns the screen.
static func attach(mesh: MeshInstance3D, host: Node = null, scale := 1.5) -> JumbotronScreen:
	var s := JumbotronScreen.new(scale)
	(host if host != null else mesh).add_child(s)
	if mesh.mesh is BoxMesh:
		var box := mesh.mesh as BoxMesh
		var q := QuadMesh.new()
		q.size = Vector2(box.size.x, box.size.y)
		var face := MeshInstance3D.new()
		face.name = "JumbotronFace"
		face.mesh = q
		face.position = Vector3(0, 0, box.size.z * 0.5 + 0.01)
		face.material_override = s.make_material()
		mesh.add_child(face)
	else:
		mesh.material_override = s.make_material()
	return s
