class_name BroadcastSafe
extends RefCounted
## One place for "where does the broadcast graphics layout go on this viewport".
##
## The broadcast UI (HUD, intro, victory screen) is laid out on a 1600x900 design stage. The project stretches with
## canvas_items / expand, so the viewport a Control sees is never smaller than 1600x900 but can be taller (16:10, 3:2,
## 4:3) or wider (21:9, 32:9) than 16:9. The stage is fitted into the viewport by the smaller of the two ratios and
## centred, so the remainder of a wide or tall display is split evenly.
##
## TWO margins keep graphics off the edge of the screen (bezels, overscan, scaling):
##   PRESENT_MARGIN (8% of the viewport on every side): the presentation screens (intro beats, FINAL slam, MVP, leaders,
##     buttons, skip hints). They draw their design stage scaled to fit INSIDE this safe rect, so nothing but pure
##     full-bleed background (the 3D view, dimming, letterbox bars, wipes, flashes) can touch the edge. The stage content
##     must stay inside the 1600x900 design box: that box is what gets fitted into the safe rect.
##   HUD_MARGIN (3%): the in-match HUD (scorebug, squad lists, kill feed, lower-third, control bar), which needs room for
##     the action but still never touches the edge.

const DESIGN := Vector2(1600.0, 900.0)
const PRESENT_MARGIN := 0.08
const HUD_MARGIN := 0.03


## The viewport inset by `margin` on each side, in viewport pixels.
static func inset_rect(size: Vector2, margin: float) -> Rect2:
	return Rect2(size * margin, size * (1.0 - 2.0 * margin))


## The safe rect for presentation screens (8% each side).
static func present_rect(size: Vector2) -> Rect2:
	return inset_rect(size, PRESENT_MARGIN)


## How much the design stage is scaled to fit inside the presentation safe rect.
static func present_scale(size: Vector2) -> float:
	var r := present_rect(size)
	return maxf(minf(r.size.x / DESIGN.x, r.size.y / DESIGN.y), 0.05)


## Top-left of the design stage in viewport pixels, centred in the presentation safe rect.
static func present_origin(size: Vector2) -> Vector2:
	var r := present_rect(size)
	return (r.position + (r.size - DESIGN * present_scale(size)) * 0.5).floor()


## A stage-coordinate point in viewport pixels (presentation screens).
static func present_to_px(size: Vector2, p: Vector2) -> Vector2:
	return present_origin(size) + p * present_scale(size)


## The whole viewport in presentation-stage coordinates (backdrops, bars, wipes and flashes are drawn over it).
static func present_full_rect(size: Vector2) -> Rect2:
	var u := present_scale(size)
	return Rect2(-present_origin(size) / u, size / u)


## The HUD's rect: the viewport inset by HUD_MARGIN, with the 16:9 design box centred inside it (an ultrawide or tall
## display keeps the same HUD layout instead of stretching it apart).
static func hud_rect(size: Vector2) -> Rect2:
	var r := inset_rect(size, HUD_MARGIN)
	var u := maxf(minf(r.size.x / DESIGN.x, r.size.y / DESIGN.y), 0.05)
	var fit := DESIGN * minf(u, 1.0)   # the HUD is pixel-sized: it never grows past its design size
	return Rect2((r.position + (r.size - fit) * 0.5).floor(), fit)
