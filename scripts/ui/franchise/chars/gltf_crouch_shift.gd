class_name GltfCrouchShift
extends RefCounted
## GltfSoldierModel's going down and getting up: on the spot, a change between a standing pose (idle, aiming, peeking)
## and the crouch plays stand_to_crouch / crouch_to_stand, sped to SHOWN, before the new pose. Moving, firing, a reload,
## a hit or death skip it or cut it short and blend straight to the new pose (the clips have his feet planted, so a
## drop on the move would slide); turning back half way starts the other clip from the same height.

const SHOWN := {&"stand_to_crouch": 0.42, &"crouch_to_stand": 0.5}
const BLEND := 0.12
## The states the transition plays between; any other cuts it.
const POSES := [SoldierModel.IDLE, SoldierModel.AIM, SoldierModel.PEEK, SoldierModel.CROUCH]

## The transition playing now (&"": none).
var clip := &""
var _low := false
var _known := false   # the first pose just sets where he is (no drop on spawn)


## Each set_state: starts or cuts the transition for `state`; returns the clip to play over _choose() (&"": none).
func pick(m: GltfSoldierModel, state: StringName) -> StringName:
	var low := state == SoldierModel.CROUCH or (state == SoldierModel.RELOAD and m._crouched)
	var was := _low
	if state not in [SoldierModel.HIT, SoldierModel.DEATH]:
		_low = low
	var known := _known
	_known = true
	if state not in POSES or m._firing or m._speed > GltfSoldierModel.LEG_MIN_SPEED or m._standby != GltfSoldierModel.Standby.OFF:
		clip = &""
	elif low != was and known:
		var c: StringName = &"stand_to_crouch" if low else &"crouch_to_stand"
		if m._anim.has_animation(c):
			var back := clip != &"" and m._clip == clip and m._anim.current_animation_length > 0.0
			var frac := 1.0 - m._anim.current_animation_position / m._anim.current_animation_length if back else 0.0
			clip = c
			m._play(c, BLEND, true)
			m._anim.seek(frac * m._anim.get_animation(c).length, true)
	if clip != &"" and (m._clip != clip or m._anim.current_animation_position >= m._anim.get_animation(clip).length - BLEND * rate(m)):
		clip = &""
	return clip


## The playback rate that shows the transition over SHOWN (times his Agility's meta quickness, SoldierActor).
func rate(m: GltfSoldierModel) -> float:
	return m._anim.get_animation(clip).length / SHOWN[clip] * float(m.get_meta(&"quickness", 1.0)) if clip != &"" else 1.0
