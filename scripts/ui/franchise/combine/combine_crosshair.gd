class_name CombineCrosshair
extends Control
## The Combine stations' crosshair (the one PilotHud and FpsHud draw): four ticks and a dot that open with the live spread
## (bloom, movement, his ratings) and with heavy sway, so a tight crosshair means a steady aim. It sits where the shot goes
## (the camera line plus recoil, sway and flinch), so those visibly move it, and a ring fills round it while he reloads.
## It reads the station's PilotBody: `body`, else the `body` of the node that owns the HUD.
## Over it, the match hit marker (FpsHitMarker, as PilotHud): every shot of his that lands on something damageable
## (PilotBody.shot_fired) flashes it; gold for a headshot, red for a kill (the target drops / the enemy dies).
## As in PLAY the ticks become a red X while his barrel is behind hard cover and a green X over a teammate.

const GAP_MIN := 4.0
const GAP_MAX := 120.0
const TICK := 10.0
## The distance (m) the spread is read at, as PilotHud does.
const SPREAD_AT := 30.0

var body: PilotBody:
	set(v):
		body = v
		_bind(v)
var marker := FpsHitMarker.new()
## The X over the dot (PilotHud's): red while his barrel is behind hard cover, green over a teammate; clear: none.
var x_color := Color(0, 0, 0, 0)


func _init() -> void:
	name = "Crosshair"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	marker.tick(delta)
	var b := _body()
	x_color = Color(0, 0, 0, 0)
	if visible and b != null and b.is_inside_tree():
		if b.barrel_blocked():
			x_color = PilotHud.BLOCKED_COLOR
		elif b.aiming_at_teammate():
			x_color = PilotHud.FRIENDLY_COLOR
	if visible:
		queue_redraw()


## Shows the hit marker for a hit the station resolved itself (not through his weapon's shot).
func hit_marker(head: bool, kill: bool) -> void:
	marker.show(head, kill)


func _on_shot(result: Dictionary) -> void:
	marker.shot(result)


func _bind(b: PilotBody) -> void:
	if b != null and is_instance_valid(b) and not b.shot_fired.is_connected(_on_shot):
		b.shot_fired.connect(_on_shot)


## The spread the crosshair shows (degrees): the shot cone plus the sway above his normal idle sway (a drill's sway_mult,
## less what steady takes off). Display only: the cone the shots use (FpsWeapon.current_spread) is unchanged.
static func display_spread(w: FpsWeapon) -> float:
	var amp := FpsWeapon.sway_amplitude(w.def, w.stats)
	return w.current_spread(SPREAD_AT) + amp * maxf(w.sway_mult * w.steady - 1.0, 0.0) * 0.5


## Half the gap between opposite ticks, in pixels.
func gap() -> float:
	var b := _body()
	if b == null or b.weapon == null or b.camera == null:
		return GAP_MIN
	return clampf(FpsHud.spread_to_pixels(display_spread(b.weapon), b.camera.fov, _view().y), GAP_MIN, GAP_MAX)


## Where the crosshair is drawn: the screen centre moved by the weapon's aim offset (where the next shot goes).
func aim_point() -> Vector2:
	var mid := _view() * 0.5
	var b := _body()
	if b == null or b.weapon == null or b.camera == null:
		return mid
	return mid + FpsHud.aim_to_pixels(b.weapon.aim_offset(), b.camera.fov, _view().y)


func _draw() -> void:
	var c := aim_point()
	var g := gap()
	var col := Color(1, 1, 1, 0.9)
	if x_color.a > 0.0:
		for d: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			draw_line(c - d * 9.0, c + d * 9.0, Color(0, 0, 0, 0.6), 5.0)
			draw_line(c - d * 9.0, c + d * 9.0, x_color, 3.0)
	else:
		for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + d * g, c + d * (g + TICK), Color(0, 0, 0, 0.6), 4.0)
			draw_line(c + d * g, c + d * (g + TICK), col, 2.0)
	draw_circle(c, 2.4, Color(0, 0, 0, 0.6))
	draw_circle(c, 1.6, col)
	marker.draw(self, c)
	var b := _body()
	if b != null and b.weapon != null and b.weapon.reloading:
		draw_arc(c, g + 18.0, 0.0, TAU, 48, Color(0, 0, 0, 0.45), 4.0, true)
		draw_arc(c, g + 18.0, -PI * 0.5, -PI * 0.5 + TAU * b.reload_progress(), 48, UiKit.GOLD, 3.0, true)


func _body() -> PilotBody:
	if body != null and is_instance_valid(body):
		return body
	var n := get_parent()
	while n != null:
		var v = n.get(&"body")
		if v is PilotBody:
			body = v
			return body
		n = n.get_parent()
	return null


func _view() -> Vector2:
	if size.y > 0.0:
		return size
	var vp := get_viewport()
	return vp.get_visible_rect().size if vp != null else Vector2(1600, 900)
