class_name CombineSign
extends RefCounted
## A diegetic area-name sign for the Combine facility: a flat plate (dark face on a steel frame) with one Label3D laid on
## its face. The text is the area name only, never billboarded, and autofit (one line, or two when that reads bigger)
## so its whole extent, outline included, stays inside the plate's margins.
##   var sign := CombineSign.build(parent, "Marksmanship Range", Vector3(-20, 2.5, -13), yaw, Vector2(2.6, 0.8))
##   sign.get_meta(&"panel_size"); CombineSign.label_of(sign); CombineSign.text_extent(label)

const GROUP := &"combine_sign"
const PIXEL := 0.004
const MARGIN := 0.08
const DEPTH := 0.06
const FRAME := 0.05
const MAX_FONT := 160
const MIN_FONT := 8
const C_FACE := Color(0.07, 0.09, 0.13)
const C_FRAME := Color(0.3, 0.32, 0.35)
const C_TEXT := Color(0.95, 0.95, 0.92)


## Builds the sign under `parent`, its face centred at `center` and facing yaw `yaw` (the label's +Z). Returns its root.
static func build(parent: Node3D, text: String, center: Vector3, yaw: float, panel: Vector2, face := C_FACE) -> Node3D:
	var root := Node3D.new()
	root.name = "Sign_" + text.to_pascal_case().replace("-", "")
	root.position = center
	root.rotation.y = yaw
	root.set_meta(&"panel_size", panel)
	root.set_meta(&"text", text)
	root.add_to_group(GROUP)
	parent.add_child(root)
	root.add_child(_plate(Vector3(panel.x + FRAME * 2, panel.y + FRAME * 2, DEPTH), Vector3(0, 0, -DEPTH * 0.5), C_FRAME))
	root.add_child(_plate(Vector3(panel.x, panel.y, DEPTH), Vector3(0, 0, -DEPTH * 0.5 + 0.01), face))
	var l := Label3D.new()
	l.name = "Text"
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = false
	l.shaded = false
	l.outline_size = 0
	l.pixel_size = PIXEL
	l.modulate = C_TEXT
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = Vector3(0, 0, 0.02)
	var fit := fit_text(text, panel)
	l.text = fit["text"]
	l.font_size = fit["font_size"]
	root.add_child(l)
	return root


static func label_of(sign: Node3D) -> Label3D:
	return sign.get_node_or_null("Text") as Label3D


## The widest font (and the line split) that fits `text` inside `panel` less MARGIN each side: {text, font_size}.
static func fit_text(text: String, panel: Vector2) -> Dictionary:
	var best := {"text": text, "font_size": MIN_FONT}
	var options := [text]
	var words := text.split(" ")
	if words.size() > 1:
		var mid := ceili(words.size() / 2.0)
		options.append(" ".join(words.slice(0, mid)) + "\n" + " ".join(words.slice(mid)))
	for opt in options:
		for f in range(MAX_FONT, MIN_FONT - 1, -2):
			if f <= int(best["font_size"]):
				break
			if fits(extent(opt, f, PIXEL, 0), panel):
				best = {"text": opt, "font_size": f}
				break
	return best


## True when a text extent fits inside `panel` less MARGIN each side.
static func fits(size: Vector2, panel: Vector2) -> bool:
	return size.x <= panel.x - MARGIN * 2 and size.y <= panel.y - MARGIN * 2


## Metres (width, height) that `text` covers at `font_size` / `pixel` with `outline` pixels of outline.
static func extent(text: String, font_size: int, pixel: float, outline: int, font: Font = null) -> Vector2:
	if font == null:
		font = ThemeDB.fallback_font
	var lines := text.split("\n")
	var w := 0.0
	for line in lines:
		w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var h := font.get_height(font_size) * lines.size()
	return (Vector2(w, h) + Vector2(outline, outline) * 2.0) * pixel


## The metres a Label3D's text covers on its plane.
static func text_extent(l: Label3D) -> Vector2:
	return extent(l.text, l.font_size, l.pixel_size, l.outline_size, l.font)


static func _plate(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	mi.material_override = m
	return mi
