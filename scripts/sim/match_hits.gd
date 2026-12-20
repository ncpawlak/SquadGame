class_name MatchHits
extends RefCounted
## One bullet that hit, resolved on a MatchEngine: the target's own ratings soak it (Strength always, Stand Fast under half
## health, Anchor on the KOTH point), then the damage, the credit and the kill. The AI's bursts (MatchEngine._fire) and a
## piloted soldier's shots (MatchPilot) both land through here, so the target's defensive ratings count exactly once
## whoever pulls the trigger. Draws no random numbers.


## True if the hit killed him. `dmg` is the raw bullet damage (headshot already applied).
static func land(eng: MatchEngine, c: MatchEngine.Combatant, target: MatchEngine.Combatant, allies: Array, enemies: Array,
		band: StringName, dist: float, dmg: float, headshot: bool) -> bool:
	# Live fire: flat damage out of his health pool (200 + Strength); the dice: Strength soaks up to a quarter.
	dmg = LivePace.hp_cost(target, dmg) if LivePace.on(eng.pilot) else dmg * (1.0 - target.stat(Stats.STRENGTH) / 100.0 * 0.25)
	if target.hp < 50.0:
		dmg *= 1.0 - Abilities.GUARD[target.ab(&"stand_fast")]
	if eng._mode == MatchEngine.MODE_KOTH and target.on_point():
		dmg *= 1.0 - target.stat(Stats.ANCHOR) / 100.0 * 0.35
	dmg = minf(dmg, target.hp)
	target.hp -= dmg
	eng._result.box[c.soldier.id]["damage"] += dmg
	c.damage_to[target.soldier.id] = c.damage_to.get(target.soldier.id, 0.0) + dmg
	target.soldier.add_usage(Stats.STRENGTH, dmg / 50.0)
	if target.hp <= 0.0:
		eng._kill(c, target, allies, enemies, band, dist, headshot)
		return true
	if target.hp < MatchEngine.SAVE_HP:
		target.endangered_by = c
		target.endangered_tick = eng._tick
	return false
