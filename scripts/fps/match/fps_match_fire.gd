class_name FpsMatchFire
extends RefCounted
## Live fire for a career match (FpsMatchGame): every round travels and lands on what is in its way (BulletPool), and in the
## 3D arena the bots are drawn as soldiers in their team's kit. Kept out of the match so it stays about the rules.

var pool: BulletPool
## TeamKit.outfits per team in the 3D arena; empty on the plain box arena (bots stay mannequins).
var kits: Array = []


## Adds the round pool under `game` (drawn only in the 3D arena).
static func make(game: Node, team_a: Team, team_b: Team, arena3d: bool) -> FpsMatchFire:
	var f := FpsMatchFire.new()
	f.pool = BulletPool.new()
	f.pool.name = "Bullets"
	game.add_child(f.pool)
	if arena3d:
		f.pool.with_visual()
		f.kits = TeamKit.outfits(team_a, team_b)
	return f


## Hooks a unit's weapon up: `on_fired` hears every trigger pull, `on_landed` every live round that lands.
func arm(unit: Node3D, on_fired: Callable, on_landed: Callable) -> void:
	var w = unit.get("weapon")
	if w != null and w is Object and (w as Object).has_signal("fired"):
		w.fired.connect(on_fired)
	if w is FpsWeapon:
		(w as FpsWeapon).projectiles = pool
		(w as FpsWeapon).landed.connect(on_landed)


## Dresses a bot in his team's kit before his setup (the 3D arena only).
func dress(bot: Node3D, team: int) -> void:
	if not kits.is_empty() and bot.get("kit") != null:
		bot.set("kit", kits[team])
