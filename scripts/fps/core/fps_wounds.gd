class_name FpsWounds
extends RefCounted
## Where a soldier has been hit, and what it does to him until he respawns (or, for the head, until it clears):
## a leg wound slows him, an arm wound makes his rifle sway and kick more, a head hit keeps his aim shaking.
## Severity per region is 0..1, built by how much of his health the hits took.

## Max effects at full severity: a leg cuts this much of his pace, an arm adds this much sway / recoil, a head shakes the
## aim this many degrees.
const LEG_SLOW := 0.35
const ARM_SWAY := 1.5
const ARM_RECOIL := 0.6
const HEAD_SHAKE := 2.5
## A hit of this much of his max health is a full wound there.
const FULL_AT := 0.5
## Head shake clears at this much severity a second.
const HEAD_CLEAR := 0.25

var leg := 0.0
var arm := 0.0
var head := 0.0


## `amount` of damage (already applied) out of `max_health` landed on `region`.
func hit(region: StringName, amount: float, max_health := 100.0) -> void:
	var s := clampf(amount / maxf(max_health * FULL_AT, 0.001), 0.0, 1.0)
	match region:
		HitRegions.LEG:
			leg = minf(1.0, leg + s)
		HitRegions.ARM:
			arm = minf(1.0, arm + s)
		HitRegions.HEAD, HitRegions.NECK:
			head = minf(1.0, head + maxf(s, 0.4))


func tick(delta: float) -> void:
	head = maxf(0.0, head - HEAD_CLEAR * delta)


func reset() -> void:
	leg = 0.0
	arm = 0.0
	head = 0.0


func any() -> bool:
	return leg > 0.0 or arm > 0.0 or head > 0.0


static func effects(p_leg: float, p_arm: float, p_head: float) -> Dictionary:
	return {"speed": 1.0 - LEG_SLOW * clampf(p_leg, 0.0, 1.0), "sway": 1.0 + ARM_SWAY * clampf(p_arm, 0.0, 1.0),
		"recoil": 1.0 + ARM_RECOIL * clampf(p_arm, 0.0, 1.0), "shake": HEAD_SHAKE * clampf(p_head, 0.0, 1.0)}


func speed_mult() -> float:
	return 1.0 - LEG_SLOW * leg


## His rifle carries the arm and head wounds.
func apply(weapon: FpsWeapon) -> void:
	if weapon == null:
		return
	var e := effects(leg, arm, head)
	weapon.wound_sway = e["sway"]
	weapon.wound_recoil = e["recoil"]
	weapon.wound_shake = e["shake"]
