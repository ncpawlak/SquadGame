class_name BroadcastSafe
extends RefCounted
## One place for "where does the broadcast graphics layout go on this viewport".
##
## The broadcast UI (HUD, intro, victory screen) is laid out on a 1600x900 design stage. The project stretches with
## canvas_items / expand, so the viewport a Control sees is never smaller than 1600x900 but can be taller (16:10, 3:2,
## 4:3) or wider (21:9, 32:9) than 16:9. The stage is fitted into the viewport by the smaller of the two ratios, so
## nothing exceeds it, and centred, so the remainder of a wide or tall display is split evenly. On a 16:9 viewport the
## scale is 1 and the stage is the viewport. Full-bleed things (dimming, letterbox bars, wipes, flashes) are drawn over
## `full_rect`, which still covers the whole viewport.
##
##   Overlays draw in stage coordinates: draw_set_transform(BroadcastSafe.origin_for(size), 0.0, Vector2.ONE * scale).
##   Pixel-space layouts (the HUD's controls) place themselves in `stage_rect(size)`, optionally inset by `safe_rect`.

const DESIGN := Vector2(1600.0, 900.0)
## Title-safe inset (share of the stage on each side) for text that must never touch the edge of a TV.
const TITLE_SAFE := 0.03


## How much the design stage is scaled to fit the viewport (the smaller of the width and height ratios).
static func scale_for(size: Vector2) -> float:
	return maxf(minf(size.x / DESIGN.x, size.y / DESIGN.y), 0.1)


## Top-left of the stage in viewport pixels (centres the wide or tall remainder).
static func origin_for(size: Vector2) -> Vector2:
	var u := scale_for(size)
	return ((size - DESIGN * u) * 0.5).floor()


## The stage in viewport pixels.
static func stage_rect(size: Vector2) -> Rect2:
	var u := scale_for(size)
	return Rect2(origin_for(size), DESIGN * u)


## The stage inset by the title-safe margin, in viewport pixels.
static func safe_rect(size: Vector2) -> Rect2:
	var r := stage_rect(size)
	return r.grow_individual(-r.size.x * TITLE_SAFE, -r.size.y * TITLE_SAFE, -r.size.x * TITLE_SAFE, -r.size.y * TITLE_SAFE)


## The whole viewport in stage coordinates (use for backdrops, bars, wipes and flashes).
static func full_rect(size: Vector2) -> Rect2:
	var u := scale_for(size)
	return Rect2(-origin_for(size) / u, size / u)


## A stage-coordinate point in viewport pixels.
static func to_px(size: Vector2, p: Vector2) -> Vector2:
	return origin_for(size) + p * scale_for(size)
