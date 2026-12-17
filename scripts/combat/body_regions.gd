class_name BodyRegions
extends RefCounted
## Where a round lands on a body and what that is worth. One table for every live-fire surface.
## A head hit is the rifle's headshot (FpsWeapon already doubles it); the rest scale the rifle's body damage.

const HEAD := &"head"
const NECK := &"neck"
const CHEST := &"chest"
const BELLY := &"belly"
const ARM := &"arm"
const LEG := &"leg"

const MULT := {HEAD: 2.0, NECK: 1.5, CHEST: 1.0, BELLY: 0.9, ARM: 0.6, LEG: 0.6}

## The Mixamo skeleton's bone segments: [region, from bone, to bone ("" = a sphere at the from bone), radius m at life
## size]. Bone names are without the "mixamorig_" prefix.
const SEGS := [
	[HEAD, "Head", "HeadTop_End", 0.12],
	[NECK, "Neck", "Head", 0.065],
	[CHEST, "Spine1", "Neck", 0.17],
	[BELLY, "Hips", "Spine1", 0.16],
	[ARM, "LeftArm", "LeftForeArm", 0.055], [ARM, "LeftForeArm", "LeftHand", 0.045],
	[ARM, "RightArm", "RightForeArm", 0.055], [ARM, "RightForeArm", "RightHand", 0.045],
	[LEG, "LeftUpLeg", "LeftLeg", 0.085], [LEG, "LeftLeg", "LeftFoot", 0.06],
	[LEG, "RightUpLeg", "RightLeg", 0.085], [LEG, "RightLeg", "RightFoot", 0.06],
]


static func mult(region: StringName) -> float:
	return float(MULT.get(region, 1.0))
