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
const ALL_STATES: Array[StringName] = [IDLE, RUN, AIM, CROUCH, PEEK, RELOAD, HIT, DEATH, CELEBRATE]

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
