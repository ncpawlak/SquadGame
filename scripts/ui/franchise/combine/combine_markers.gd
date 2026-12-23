class_name CombineMarkers
extends Control
## Combine 2.0 objective markers (mockups 6a-6c): screen-space icons projected from world points above each station
## entry (or a drill's next spot). Tracked: a larger amber diamond with the number and the distance; off-screen or
## behind the camera it clamps to the screen edge as an arrow with number and distance. Untracked: a small white
## diamond with the number (hidden off-screen). Done: a small green check.
##   markers.set_markers([{"pos": Vector3, "badge": "1", "state": "tracked" / "idle" / "done", "label": ""}, ...])
##   (a tracked marker's optional "label" is drawn above its diamond, e.g. "CHECK OUT")
##   markers.update_view(camera, player_position)     # each frame; fills `points` and redraws

const EDGE := 48.0
const AMBER := Color("#f5a524")

var markers: Array = []
## Last projected markers: {badge, state, at (screen), dist, clamped, visible}.
var points: Array[Dictionary] = []


func _init() -> void:
	name = "Markers"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_markers(list: Array) -> void:
	markers = list


func update_view(cam: Camera3D, from: Vector3) -> void:
	points = []
	var view := get_viewport_rect().size if is_inside_tree() else Vector2(1600, 900)
	var inner := Rect2(Vector2(EDGE, EDGE), view - Vector2(EDGE, EDGE) * 2.0)
	for m in markers:
		var pos: Vector3 = m["pos"]
		var p := {"badge": m.get("badge", ""), "label": m.get("label", ""), "state": m.get("state", "idle"),
			"dist": from.distance_to(pos),
			"clamped": false, "visible": true, "at": Vector2.ZERO}
		var behind := cam == null or cam.is_position_behind(pos)
		var at := Vector2.ZERO if cam == null else cam.unproject_position(pos)
		if behind and cam != null:
			at = view - at   # mirrored: points the way to turn
		if behind or not inner.has_point(at):
			if p["state"] != "tracked":
				p["visible"] = false
			else:
				p["clamped"] = true
				at = _clamp_to_edge(at, view, inner, behind)
		p["at"] = at
		points.append(p)
	queue_redraw()


static func _clamp_to_edge(at: Vector2, view: Vector2, inner: Rect2, behind: bool) -> Vector2:
	var c := view * 0.5
	var d := at - c
	if behind and d.y < 0.0:
		d.y = absf(d.y) * 0.2
	if d.length() < 1.0:
		d = Vector2(0, 1)
	var half := inner.size * 0.5
	var k := minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
	return c + d * k


func tracked_point() -> Dictionary:
	for p in points:
		if p["state"] == "tracked":
			return p
	return {}


func _draw() -> void:
	var f := ThemeDB.fallback_font
	for p in points:
		if not p["visible"]:
			continue
		var at: Vector2 = p["at"]
		match p["state"]:
			"tracked":
				var r := 18.0
				if p["clamped"]:
					var dir := (at - get_viewport_rect().size * 0.5).normalized()
					var tip := at + dir * (r + 10.0)
					var side := Vector2(-dir.y, dir.x) * 9.0
					draw_colored_polygon(PackedVector2Array([tip, at + dir * (r + 1.0) + side, at + dir * (r + 1.0) - side]), AMBER)
				_diamond(at, r, Color(0.1, 0.35, 0.2, 0.0), AMBER, 2.5, Color(0.08, 0.08, 0.1, 0.55))
				_center_text(f, at, p["badge"], 16, AMBER)
				_center_text(f, at + Vector2(0, r + 13.0), "%d m" % roundi(p["dist"]), 13, Color.WHITE, true)
				if p["label"] != "":
					_center_text(f, at - Vector2(0, r + 12.0), p["label"], 14, AMBER, true)
			"done":
				draw_circle(at, 9.0, UiKit.GOOD)
				draw_polyline(PackedVector2Array([at + Vector2(-4, 0), at + Vector2(-1, 3), at + Vector2(4.5, -3)]),
					Color.WHITE, 2.0, true)
			_:
				_diamond(at, 10.0, Color.TRANSPARENT, Color(1, 1, 1, 0.85), 1.6, Color(0.08, 0.08, 0.1, 0.45))
				_center_text(f, at, p["badge"], 11, Color.WHITE)


func _diamond(at: Vector2, r: float, _unused: Color, line: Color, width: float, fill: Color) -> void:
	var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
	draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	draw_polyline(pts, line, width, true)


func _center_text(f: Font, at: Vector2, t: String, size: int, color: Color, outline := false) -> void:
	var sz := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var p := at + Vector2(-sz.x * 0.5, sz.y * 0.32)
	if outline:
		draw_string_outline(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.8))
	draw_string(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
