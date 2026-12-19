class_name CasingFloor
extends Node3D
## The brass that stays on the floor for the whole match on the first-person surfaces (career matches, the Combine
## stations and drills), as on the franchise viewer: an ImpactFx with only its casings on (no dust or scuffs), capped at
## the tier's LiveFireBudget.casings (High 30000, Low and Web 12000), stepped by its own _process. One per arena.
## shell() throws one casing out of a shooter's right side; once still it is a MultiMesh instance that costs nothing a
## frame.

var fx := ImpactFx.new()
var rng := RandomNumberGenerator.new()


## A floor for budget tier `tier` (LiveFireBudget; -1: the build's tier).
func _init(tier := -1) -> void:
	name = "Casings"
	fx.enabled = false
	set_tier(tier)
	rng.seed = 7
	add_child(fx)


func set_tier(tier: int) -> void:
	fx.rest_cap = LiveFireBudget.casings(tier if tier >= 0 else LiveFireBudget.tier())


func _process(delta: float) -> void:
	fx.update(delta)


## A casing out of a rifle at `at` (world: the muzzle or the eye), fired along `dir`, landing on the floor at `floor_y`
## (default: 1.25 m under `at`, the shooter's feet for a standing shot; pass his feet for anything else).
func shell(at: Vector3, dir: Vector3, floor_y := INF) -> void:
	var fy := floor_y if floor_y < INF else at.y - 1.25
	fx.eject(Vector3(at.x, maxf(at.y - 0.15, fy + 0.3), at.z), dir, rng, true, fy)


## A casing out of `unit`'s rifle (a CharacterBody3D whose origin is at his feet): from his muzzle_origin() when he has
## one, else his eye_pos(), else 1.4 m up; fired the way he faces.
func shell_from(unit: Node3D) -> void:
	var feet := unit.global_position
	var at := feet + Vector3(0, 1.4, 0)
	if unit.has_method(&"muzzle_origin"):
		at = unit.call(&"muzzle_origin")
	elif unit.has_method(&"eye_pos"):
		at = unit.call(&"eye_pos")
	shell(at, -unit.global_basis.z, feet.y)


## Casings lying on the floor now.
func resting() -> int:
	return fx.resting()


func clear() -> void:
	fx.clear_casings()