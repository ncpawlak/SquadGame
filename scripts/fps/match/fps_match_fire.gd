class_name FpsMatchFire
extends RefCounted
## Live fire for a career match (FpsMatchGame): every round travels and lands on what is in its way (BulletPool), and in the
## 3D arena the bots are drawn as soldiers in their team's kit and every round fired throws a casing that lies on the
## floor for the rest of the match (CasingFloor). The pool's LiveFireBudget tier follows the match's graphics quality
## (always Web in the browser build). Kept out of the match so it stays about the rules.

var pool: BulletPool
## The brass on the floor (the 3D arena only; null on the plain box arena and headless).
var casings: CasingFloor
## TeamKit.outfits per team in the 3D arena; empty on the plain box arena (bots stay mannequins).
var kits: Array = []


## Adds the round pool under `game` (drawn only in the 3D arena). `opts`: the match's options ("arena3d", "quality").
static func make(game: Node, team_a: Team, team_b: Team, opts: Dictionary) -> FpsMatchFire:
	var f := FpsMatchFire.new()
	f.pool = BulletPool.new()
	f.pool.name = "Bullets"
	f.pool.tier = LiveFireBudget.tier(int(opts.get("quality", Arena3D.default_quality)) == Arena3D.Quality.LOW)
	game.add_child(f.pool)
	if bool(opts.get("arena3d", false)):
		f.pool.with_visual()
		f.kits = TeamKit.outfits(team_a, team_b)
		f.casings = CasingFloor.new(f.pool.tier)
		game.add_child(f.casings)
	return f


## Hooks a unit's weapon up: `on_fired` hears every trigger pull, `on_landed` every live round that lands. Each round
## fired also drops his casing, and a drawn bot gets his overhead plates.
func arm(unit: Node3D, on_fired: Callable, on_landed: Callable) -> void:
	plate(unit)
	var w = unit.get("weapon")
	if w != null and w is Object and (w as Object).has_signal("fired"):
		w.fired.connect(on_fired)
		if casings != null:
			w.fired.connect(_shell.bind(unit))
	if w is FpsWeapon:
		(w as FpsWeapon).projectiles = pool
		(w as FpsWeapon).landed.connect(on_landed)


## Dresses a bot in his team's kit before his setup (the 3D arena only).
## `soldier`: the human's, so his posed (hidden) body wears his look and his team's kit. Returns the unit.
func dress(bot: Node3D, team: int, soldier: Soldier = null) -> Node3D:
	if soldier != null:
		bot.set("team_id", team)
		bot.set("soldier", soldier)
	if not kits.is_empty() and "kit" in bot:
		bot.set("kit", kits[team])
	return bot


## After his setup: in the 3D arena a drawn bot (not the human: his body is hidden) carries PLAY's overhead callsign and health bar.
func plate(bot: Node3D) -> void:
	var b: Variant = bot.get("body")
	if not kits.is_empty() and b is FpsSoldierBody:
		(b as FpsSoldierBody).show_plates()


## The match is over (or reset): the floor is swept.
func clear() -> void:
	if casings != null:
		casings.clear()


func _shell(res: Dictionary, unit: Node3D) -> void:
	if casings == null or not res.get("fired", true) or not is_instance_valid(unit):
		return
	casings.shell_from(unit)