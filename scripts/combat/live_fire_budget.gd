class_name LiveFireBudget
extends RefCounted
## What live fire may spend a frame, by performance tier: High (the High graphics setting), Low (the Low setting) and Web
## (the browser build, one thread, always Low). Over budget nothing turns to dice: a round that may not fly is an instant
## round, one ray down its whole path at once against the same geometry (BulletPool), so it still hits only what is
## really there.
##   live rounds      High 256, Low and Web 96 in the air at once (BulletPool); past it a new round is instant.
##   far rounds       Low and Web: a round whose path stays beyond FAR_M of the camera is instant (nobody sees its
##                    tracer). High flies every round.
##   hitbox poses    Low and Web: a HitboxRig re-poses every 2nd frame (staggered), High every frame.
##   resting casings  High 30000, Low and Web 12000 lie on the floor for the whole match (ImpactFx); past it the oldest
##                    goes.

const HIGH := 0
const LOW := 1
const WEB := 2

const MAX_LIVE := [256, 96, 96]
const FAR_M := [INF, 150.0, 150.0]
const CASINGS := [30000, 12000, 12000]
## A HitboxRig (career FPS, the combine) re-poses its bone hitboxes every this many frames.
const POSE_STRIDE := [1, 2, 2]

## Forces a tier (bench, tests); -1: from the build and the quality setting.
static var override := -1


## The tier on the quality `low` (a viewer's Low graphics, else Arena3D's default for the build).
static func tier(low: Variant = null) -> int:
	if override >= 0:
		return override
	if OS.has_feature("web"):
		return WEB
	if low == null:
		return LOW if Arena3D.default_quality == Arena3D.Quality.LOW else HIGH
	return LOW if bool(low) else HIGH


static func max_live(t: int) -> int:
	return MAX_LIVE[clampi(t, 0, 2)]


static func far_m(t: int) -> float:
	return FAR_M[clampi(t, 0, 2)]


static func pose_stride(t: int) -> int:
	return POSE_STRIDE[clampi(t, 0, 2)]


static func casings(t: int) -> int:
	return CASINGS[clampi(t, 0, 2)]


static func name_of(t: int) -> String:
	return ["High", "Low", "Web"][clampi(t, 0, 2)]
