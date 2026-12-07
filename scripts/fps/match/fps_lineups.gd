class_name FpsLineups
extends RefCounted
## Lineups and bench for the career match: who is on the floor in each slot, who is on the bench, everyone's fatigue, and the
## decision at a game break. It has the same API the sub screen uses on MatchEngine (sub_info, substitute, use_auto_subs,
## confirm_lineup, awaiting_team, next_game_mode, result), so scripts/ui/franchise/sub_screen.gd works unchanged on it.
##
## The rule is the engine's (MatchEngine.auto_sub_plan: a starter under ST_SUB_BELOW stamina at the end of his game gives way to the
## bench soldier worth more right now; before Sudden Death every slot is open to a rested soldier who beats the one there), with the
## same constants. The human's soldier is never swapped (he is the one playing). Pure state, no nodes.

var teams: Array = [null, null]
## Slot id -> Soldier on the floor, per team (the next game's lineup while a break is open).
var floors: Array[Dictionary] = [{}, {}]
## Soldiers off the floor, per team (healthy roster minus the floor).
var bench: Array = [[], []]
## Soldier id -> fatigue 0..1, for everyone who has been on the floor or the bench of this match.
var fatigue: Dictionary = {}
## MatchEngine.SUBS_AUTO / SUBS_HOLD / SUBS_MANUAL per team.
var modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]
## The soldier a person plays (locked into his slot), or null.
var human: Soldier = null
var next_mode: StringName = &""
var match_result: MatchResult = null

var _awaiting := false
var _confirmed: Array[bool] = [false, false]
var _open := false


func setup(team_a: Team, team_b: Team, p_result: MatchResult, p_human: Soldier = null, initial_fatigue := {}) -> void:
	teams = [team_a, team_b]
	match_result = p_result
	human = p_human
	fatigue = initial_fatigue.duplicate()
	for i in 2:
		var tm: Team = teams[i]
		floors[i] = {}
		bench[i] = []
		for slot_id in tm.scheme.slot_ids():
			var s: Soldier = tm.lineup.get(slot_id)
			if s != null:
				floors[i][slot_id] = s
		for s in tm.roster:
			if not floors[i].values().has(s) and not s.is_injured():
				bench[i].append(s)
			if not fatigue.has(s.id):
				fatigue[s.id] = 0.0


## For the sub screen (it reads the teams from the result).
func result() -> MatchResult:
	return match_result


func next_game_mode() -> StringName:
	return next_mode


func stamina_of(soldier: Soldier) -> float:
	return 1.0 - float(fatigue.get(soldier.id, 0.0))


func fatigue_of(soldier: Soldier) -> float:
	return float(fatigue.get(soldier.id, 0.0))


func add_fatigue(soldier_id: int, amount: float) -> void:
	fatigue[soldier_id] = clampf(float(fatigue.get(soldier_id, 0.0)) + amount, 0.0, 1.0)


func is_on_floor(soldier: Soldier) -> bool:
	for i in 2:
		if floors[i].values().has(soldier):
			return true
	return false


func floor_soldiers(team_index: int) -> Array:
	return floors[team_index].values()


# --- the break -------------------------------------------------------------------

## Between two games: everyone recovers (played x ST_PLAYED_RECOVERY, bench x ST_BENCH_RECOVERY), then each team's lineup is decided:
## SUBS_AUTO by the rule, SUBS_HOLD not at all, SUBS_MANUAL by the caller (confirm_lineup). Returns true when the lineups are final.
func open_break(p_next_mode: StringName) -> bool:
	next_mode = p_next_mode
	for i in 2:
		for s: Soldier in floors[i].values():
			fatigue[s.id] = FpsStamina.after_break(fatigue_of(s), true)
		for s: Soldier in bench[i]:
			fatigue[s.id] = FpsStamina.after_break(fatigue_of(s), false)
	_confirmed = [false, false]
	_open = true
	for i in 2:
		if modes[i] == MatchEngine.SUBS_AUTO and FpsStamina.enabled():
			apply_plan(i, auto_sub_plan(i))
			_confirmed[i] = true
		elif modes[i] != MatchEngine.SUBS_MANUAL:
			_confirmed[i] = true
	_awaiting = not ready()
	if not _awaiting:
		_open = false
	return not _awaiting


func ready() -> bool:
	return _confirmed[0] and _confirmed[1]


func awaiting_lineup() -> bool:
	return _open and not ready()


func awaiting_team(team_index: int) -> bool:
	return awaiting_lineup() and not _confirmed[team_index]


func confirm_lineup(team_index: int) -> void:
	if not awaiting_team(team_index):
		return
	_confirmed[team_index] = true
	if ready():
		_open = false


func substitute(team_index: int, slot_id: StringName, incoming: Soldier) -> bool:
	if not awaiting_team(team_index) or modes[team_index] != MatchEngine.SUBS_MANUAL:
		return false
	return swap(team_index, slot_id, incoming)


func use_auto_subs(team_index: int) -> void:
	if awaiting_team(team_index) and modes[team_index] == MatchEngine.SUBS_MANUAL:
		apply_plan(team_index, auto_sub_plan(team_index))


func swap(team_index: int, slot_id: StringName, incoming: Soldier) -> bool:
	if not floors[team_index].has(slot_id) or not bench[team_index].has(incoming) or incoming.is_injured():
		return false
	var out: Soldier = floors[team_index][slot_id]
	if out == human:
		return false  # he is playing: his seat is not for sale
	bench[team_index].erase(incoming)
	bench[team_index].append(out)
	floors[team_index][slot_id] = incoming
	return true


func apply_plan(team_index: int, plan: Array) -> void:
	for sw: Dictionary in plan:
		swap(team_index, sw["slot"], sw["in"])


# --- the rule (MatchEngine.auto_sub_plan with the same constants) ------------------

## Under ST_SUB_BELOW stamina at the end of the game he played; at a break his fatigue is already x ST_PLAYED_RECOVERY, so the same
## limit is applied to that.
func is_tired(so: Soldier) -> bool:
	return fatigue_of(so) > (1.0 - MatchEngine.ST_SUB_BELOW) * MatchEngine.ST_PLAYED_RECOVERY


## Value in a role right now: positional OVR, less his weekly condition and the stamina he has.
func sub_value(so: Soldier, role: Scheme.Role) -> float:
	return float(so.ovr_at_role(role)) * (1.0 - Conditioning.penalty(so.fatigue)) * (1.0 - MatchEngine.ST_VALUE_FATIGUE * fatigue_of(so))


## [{slot, out: Soldier, in: Soldier}], biggest gains first, one swap per slot and per bench soldier.
func auto_sub_plan(team_index: int) -> Array:
	var team: Team = teams[team_index]
	var sd := next_mode == MatchEngine.MODE_SUDDEN_DEATH
	var pairs: Array = []
	var slots := team.scheme.slot_ids()
	for si in slots.size():
		var slot_id: StringName = slots[si]
		var cur: Soldier = floors[team_index].get(slot_id)
		if cur == null or cur == human:
			continue
		var tired := is_tired(cur)
		if not tired and not sd:
			continue
		var role := team.scheme.role_for_slot(slot_id)
		var cur_val := sub_value(cur, role)
		for bi in bench[team_index].size():
			var b: Soldier = bench[team_index][bi]
			if b.is_injured():
				continue
			var gain := sub_value(b, role) - cur_val
			if gain > (0.0 if tired else 0.5):
				pairs.append({"gain": gain, "si": si, "bi": bi, "slot": slot_id, "out": cur, "in": b})
	pairs.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if not is_equal_approx(x["gain"], y["gain"]):
			return x["gain"] > y["gain"]
		if x["si"] != y["si"]:
			return x["si"] < y["si"]
		return x["bi"] < y["bi"])
	var plan: Array = []
	var used_slots := {}
	var used_bench := {}
	for pr: Dictionary in pairs:
		if used_slots.has(pr["si"]) or used_bench.has(pr["bi"]):
			continue
		used_slots[pr["si"]] = true
		used_bench[pr["bi"]] = true
		plan.append({"slot": pr["slot"], "out": pr["out"], "in": pr["in"]})
	return plan


## The sub screen's inputs (same shape as MatchEngine.sub_info).
func sub_info(team_index: int) -> Dictionary:
	var team: Team = teams[team_index]
	var floor_rows: Array[Dictionary] = []
	for slot_id in team.scheme.slot_ids():
		var so: Soldier = floors[team_index].get(slot_id)
		if so == null:
			continue
		floor_rows.append({"slot": slot_id, "role": team.scheme.role_for_slot(slot_id), "soldier": so,
			"stamina": stamina_of(so), "tired": is_tired(so), "ovr": team.ovr_in_slot(so, slot_id)})
	var bench_rows: Array[Dictionary] = []
	for so: Soldier in bench[team_index]:
		var at := {}
		var best := 0
		for slot_id in team.scheme.slot_ids():
			at[slot_id] = team.ovr_in_slot(so, slot_id)
			best = maxi(best, at[slot_id])
		bench_rows.append({"soldier": so, "stamina": stamina_of(so), "ovr": best, "ovr_at": at})
	return {"mode": next_mode, "team": team_index, "floor": floor_rows, "bench": bench_rows,
		"suggested": auto_sub_plan(team_index),
		"recovery": {"played": MatchEngine.ST_PLAYED_RECOVERY, "bench": MatchEngine.ST_BENCH_RECOVERY}}
