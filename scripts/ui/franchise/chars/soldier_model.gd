## The seam between SoldierActor (state machine, interpolation, nameplate) and whatever draws the soldier.
## A model is any Node3D that extends this class. The actor only ever calls the methods below, so the placeholder
## (PlaceholderSoldierModel) and a future pack-backed model (e.g. AnimationPlayer + glTF scene) are interchangeable.
## The model's origin is at the soldier's feet and it faces -Z; the actor rotates and moves it.
class_name SoldierModel
extends Node3D

## Animation states, the vocabulary shared with SoldierActor.
const IDLE := &"idle"
const RUN := &"run"
const AIM := &"aim"
const CROUCH := &"crouch"
const PEEK := &"peek"
const RELOAD := &"reload"
const HIT := &"hit"
const DEATH := &"death"
const CELEBRATE := &"celebrate"
## Locomotion gaits chosen by speed: WALK (slow), RUN (jog), SPRINT (fast: forward lean, pumping arms, rifle held low).
const WALK := &"walk"
const SPRINT := &"sprint"
const ALL_STATES: Array[StringName] = [IDLE, WALK, RUN, SPRINT, AIM, CROUCH, PEEK, RELOAD, HIT, DEATH, CELEBRATE]

## Height of the top of the head, so the actor can float the nameplate above it.
func head_height() -> float:
	return 1.8

## Colour the team-coloured parts (armband, vest, helmet...).
func set_team_color(_color: Color) -> void:
	pass

## Two-colour outfit: `main` is the kit (jersey / torso / sleeves), `trim` the accent (helmet, shoulders, a vest
## stripe...). A pack-backed model implements this by tinting its main and trim materials. Default: main only.
func set_outfit(main: Color, _trim: Color, _base := Color(0, 0, 0, 0)) -> void:
	set_team_color(main)

## Cross-fade to `state`. `firing` is an overlay (weapon up, recoil) that applies on top of any state.
## `speed` is the ground speed in m/s (RUN: scale the playback rate / stride with it). `blend` is the fade time.
func set_state(_state: StringName, _firing: bool, _speed: float, _blend: float) -> void:
	pass

## Where shots leave the weapon.
func get_muzzle() -> Node3D:
	return null

## Called every frame by the actor. Procedural models animate here; AnimationPlayer models can ignore it.
func advance(_delta: float) -> void:
	pass

## Weather ground cue: `kind` is &"rain" or &"snow" while he stands in a slowing patch (else &""), `amount` 0..1.
## Models show a heavier stride, a lean and wet / snowy legs. Optional: the default does nothing.
func set_ground(_kind: StringName, _amount: float) -> void:
	pass

## Low quality tier: models may swap to cheaper geometry. Optional: the default does nothing.
func set_quality(_low: bool) -> void:
	pass

## Optional per-frame context, all keys optional (models ignore what they do not use):
##   lean_side: float   -1 left / +1 right, the side he leans out to when peeking round cover
##   over: bool         peeking over a low cover (pop up and duck) rather than leaning round its edge
##   move: Vector2      ground velocity in the model's frame (x right, y back); a strafe or a backpedal shows in it
##   aim: Vector3       direction from the soldier to his target in the model's frame (ZERO = no target)
func set_hint(_hint: Dictionary) -> void:
	pass

## One shot was fired (recoil kick).
func kick() -> void:
	pass

## The soldier has just been killed. `shot_local` is the direction the killing bullet travelled in the model's frame
## (x right, y back: a front hit is (0, 1)), `headshot` a head hit, `ragdoll` allows the physics ragdoll (High tier),
## `region` the HitRegions region it hit (&"" unknown). Call before set_state(DEATH).
func begin_death(_shot_local: Vector2, _headshot: bool, _ragdoll := false, _region := &"") -> void:
	pass

## A hit he survives kicks Mixamo bone `bone` (no prefix) along `dir_world` (the round's travel) at `strength` rad/s, over
## whatever plays (CombatReactions). Optional: the default does nothing.
func flinch(_bone: String, _dir_world: Vector3, _strength: float) -> void:
	pass

## Driven playback (the replay): every clock the model runs on (animation players included) advances only through
## advance(), so slow motion slows the clips too. Off: back to the scene tree's clock. Optional: the default does nothing.
func set_driven(_on: bool) -> void:
	pass

## Jumps a death already begun (begin_death + set_state(DEATH)) to its final pose: a soldier who was already dead when
## the scene was restored lies where he fell instead of falling again. Optional: the default does nothing.
func settle_death() -> void:
	pass

## Uniform style: camouflage (true) or solid kit (false). Optional: the default does nothing.
func set_camo(_on: bool) -> void:
	pass

## The player's skin tone (Look.SKIN). Optional: the default does nothing.
func set_skin(_color: Color) -> void:
	pass

## The player's hair colour (Look.HAIR), for facial hair. Optional: the default does nothing.
func set_hair(_color: Color) -> void:
	pass

## The detail level this model uses while the quality tier is High (0 HERO, 1 GAME, 2 LOW); the actor sets it by camera
## distance. Optional: the default does nothing.
func set_base_detail(_level: int) -> void:
	pass
