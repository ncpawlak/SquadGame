class_name BroadcastCanvas
extends RefCounted
## Thin drawing front for the presentation overlays: it forwards to the CanvasItem's draw_* calls and can also record the
## rectangle of every element drawn (in stage coordinates), so a headless test can check that each beat stays inside the
## safe area. Elements drawn while `bleed` is on (full-bleed backgrounds: dimming, bars, wipes, flashes) are not recorded.
##
## With `record_only` the real draw calls are skipped, so the overlay's `_draw()` can run outside the render loop.

var ci: CanvasItem
var record := false
var record_only := false
var bleed := false
var rects: Array = []     # [{rect: Rect2, kind: String}] in stage coordinates


func _add(r: Rect2, kind: String) -> void:
	if record and not bleed:
		rects.append({"rect": r, "kind": kind})


func rect(r: Rect2, color: Color, filled := true, width := -1.0) -> void:
	if color.a > 0.03:
		_add(r, "rect")
	if not record_only:
		ci.draw_rect(r, color, filled, width)


## A full-bleed background rectangle (dimming, bars, vignettes, flashes): drawn, never measured.
func bleed_rect(r: Rect2, color: Color) -> void:
	if not record_only:
		ci.draw_rect(r, color)


## A full-bleed backdrop fading horizontally from `left` to `right` (one vertex-coloured quad: no banding seams).
func bleed_hgrad(r: Rect2, left: Color, right: Color) -> void:
	if not record_only:
		ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
				PackedColorArray([left, right, right, left]))


func poly(points: PackedVector2Array, color: Color) -> void:
	if color.a > 0.03 and points.size() > 0:
		var lo := points[0]
		var hi := points[0]
		for p in points:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		_add(Rect2(lo, hi - lo), "poly")
	if not record_only:
		ci.draw_colored_polygon(points, color)


func polyline(points: PackedVector2Array, color: Color, width := -1.0) -> void:
	if color.a > 0.03 and points.size() > 0:
		var lo := points[0]
		var hi := points[0]
		for p in points:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		_add(Rect2(lo, hi - lo), "line")
	if not record_only:
		ci.draw_polyline(points, color, width)


func circle(pos: Vector2, radius: float, color: Color) -> void:
	if color.a > 0.03:
		_add(Rect2(pos - Vector2(radius, radius), Vector2(radius, radius) * 2.0), "circle")
	if not record_only:
		ci.draw_circle(pos, radius, color)


func tex(t: Texture2D, r: Rect2, tile: bool, modulate: Color) -> void:
	if modulate.a > 0.03:
		_add(r, "texture")
	if not record_only:
		ci.draw_texture_rect(t, r, tile, modulate)


## Text: the recorded rect is the ink box (alignment inside `width` taken into account).
func string(font: Font, pos: Vector2, text: String, align: int, width: float, fsize: int, color: Color) -> void:
	if color.a > 0.03 and text != "":
		var sz := font.get_string_size(text, align as HorizontalAlignment, width, fsize)
		var x := pos.x
		if width > 0.0:
			if align == HORIZONTAL_ALIGNMENT_CENTER:
				x = pos.x + (width - sz.x) * 0.5
			elif align == HORIZONTAL_ALIGNMENT_RIGHT:
				x = pos.x + width - sz.x
		var asc := font.get_ascent(fsize)
		_add(Rect2(x, pos.y - asc, sz.x, asc + font.get_descent(fsize)), "text")
	if not record_only:
		ci.draw_string(font, pos, text, align as HorizontalAlignment, width, fsize, color)


func set_transform(origin: Vector2, scale: Vector2) -> void:
	if not record_only:
		ci.draw_set_transform(origin, 0.0, scale)


func reset_transform() -> void:
	if not record_only:
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)
