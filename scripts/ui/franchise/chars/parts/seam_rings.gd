class_name SeamRings
extends RefCounted
## The standard places parts end on the base body, so a sleeve cut from one shirt meets a glove or wristband made for
## another. Arm rings are distances (metres) along the body's arm chain (shoulder joint -> elbow -> wrist), the same
## line tools/fit_garment.gd maps a sleeve onto, so a ring converts straight to a fitted top's "sleeve_u".

## A fitted sleeve's cuff stops this short of the wrist joint (the fitter's arm chain ends there).
const CUFF_SHORT := 0.015
## Arm rings: [joint the distance is measured from ("shoulder" or "elbow"), metres past it], or ["forearm", share of
## the forearm (elbow -> cuff) past the elbow].
const ARM := {
	"shoulder": ["shoulder", 0.0],
	"mid_bicep": ["shoulder", 0.10],
	"above_elbow": ["elbow", -0.035],
	"elbow": ["elbow", 0.0],
	"mid_forearm": ["forearm", 0.5],
	"wrist": ["elbow", INF],
}


## Shoulder joint, elbow and the cuff end (just short of the wrist) of one arm, in the skeleton's rest space (the base
## body's mesh space). side: 1 left (+x), -1 right.
static func arm_chain(skel: Skeleton3D, side: int) -> PackedVector3Array:
	var pre := "mixamorig_" + ("Left" if side > 0 else "Right")
	var at := func(b: String) -> Vector3: return skel.get_bone_global_rest(skel.find_bone(pre + b)).origin
	var shoulder: Vector3 = at.call("Arm")
	var elbow: Vector3 = at.call("ForeArm")
	var wrist: Vector3 = at.call("Hand")
	wrist -= (wrist - elbow).normalized() * CUFF_SHORT
	return PackedVector3Array([shoulder, elbow, wrist])


## Distance along the arm chain of a ring.
static func arm_arc(skel: Skeleton3D, side: int, ring: String) -> float:
	var c := arm_chain(skel, side)
	var upper := c[0].distance_to(c[1])
	var total := upper + c[1].distance_to(c[2])
	var r: Array = ARM[ring]
	if r[0] == "forearm":
		return upper + (total - upper) * float(r[1])
	var base := 0.0 if r[0] == "shoulder" else upper
	return clampf(base + float(r[1]), 0.0, total)


## A ring as a fitted top's sleeve_u (0 at the shoulder joint, 1 at the cuff).
static func arm_u(skel: Skeleton3D, side: int, ring: String) -> float:
	var c := arm_chain(skel, side)
	return arm_arc(skel, side, ring) / (c[0].distance_to(c[1]) + c[1].distance_to(c[2]))
