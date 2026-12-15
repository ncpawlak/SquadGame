class_name FpsHitMarker
extends RefCounted
## The hit / kill marker: four short diagonal ticks round the crosshair after one of his shots lands. White for a body hit,
## gold for a headshot, red (held longer) for a kill. Career matches (PilotHud) and the Combine drills (CombineCrosshair)
## both draw this one, so they look the same.

const HIT_S := 0.18
const KILL_S := 0.35
const INNER := 6.0
const OUTER := 14.0
const WIDTH := 2.5
const BODY := Color.WHITE
const HEAD := Color(1.0, 0.85, 0.2)
const KILL := Color(1.0, 0.25, 0.2)

## Seconds left on screen.
var t := 0.0
var color := BODY
var head := false
var kill := false


func show(p_head: bool, p_kill: bool) -> void:
	head = p_head
	kill = p_kill
	t = KILL_S if p_kill else HIT_S
	color = KILL if p_kill else (HEAD if p_head else BODY)


## A shot result from FpsWeapon (or PilotBody.shot_fired): marks it if it hit something damageable. Returns whether it did.
func shot(result: Dictionary) -> bool:
	if not result.get("hit", false) or result.get("target", null) == null:
		return false
	show(bool(result.get("headshot", false)), bool(result.get("killed", false)))
	return true


func tick(delta: float) -> void:
	t = maxf(t - delta, 0.0)


func active() -> bool:
	return t > 0.0


func draw(ci: CanvasItem, at: Vector2) -> void:
	if t <= 0.0:
		return
	for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		ci.draw_line(at + d * INNER, at + d * OUTER, color, WIDTH)
