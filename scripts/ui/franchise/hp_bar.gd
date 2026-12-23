class_name HpBar
extends RefCounted
## The one health-bar colour scheme (pilot HUD, squad lists, overhead bars, the 2D map): green, amber at half, red at a
## quarter. Never the team accent, so a blue team's bars read the same as your own.

const MID := 0.5
const LOW := 0.25


static func color(frac: float) -> Color:
	return UiKit.GOOD if frac > MID else (UiKit.GOLD if frac > LOW else UiKit.BAD)
