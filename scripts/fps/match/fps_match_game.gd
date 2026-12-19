class_name FpsMatchGame
extends Node3D
## The playable 3D career match: best of 3 games on the home team's ArenaMap field (Game 1 TDM, Game 2 King of the Hill,
## Game 3 TDM Sudden Death if it is 1-1), ten soldiers, one of whom may be the human (an FpsPlayer; everyone else is an
## FpsBot). The rules live in FpsMatchRules, the box score mirrors MatchEngine's, and the finished match is a normal
## MatchResult the season consumes. `sim_rest()` hands the unfinished part of the match to the numeric sim.
##
## The node must be in the scene tree before setup() (launch() does that). _physics_process just calls step(delta), so
## tests can drive a match with their own deltas.
##
## World interface used by FpsBot: enemies_of, allies_of, hill_center, hill_radius, cover_points, zone_name_for,
## count_on_point, arena_map, game_mode, scheme_of (and in_spawn_zone for the spawn-safety rule).

signal game_started(number: int, mode: StringName)
signal game_ended(game: Dictionary)
signal round_started(number: int)
signal round_ended(info: Dictionary)
## {killer, victim (soldier ids, killer -1 when unknown), team (killer's), victim_team, headshot, dist, wipe, assists}
signal kill_happened(info: Dictionary)
signal human_died(killer_id: int)
signal human_respawned
## The pause between games / rounds begins (also once before game 1). `kind` is "game" or "round".
signal intermission_started(kind: String, number: int, mode: StringName)
signal match_finished(result: MatchResult)
## The coach took the person's soldier off at a game break (or he starts on the bench): play stops here until the runner hands the
## match to FpsBench (bench_state) and, when he is back, resumes a new game from that state.
signal human_subbed_out(info: Dictionary)
## A team's lineup changed before the next game: [{game, team, slot, out_id, in_id}]. The units keep their nodes, the soldier behind
## them changes, so a viewer rebuilds what it shows for them.
signal lineups_changed(team: int, subs: Array)

enum Phase { INTERMISSION, PLAY, DONE }

const RESPAWN_S := FpsMatchRules.RESPAWN_S
const INTERMISSION_S := FpsMatchRules.INTERMISSION_S

var teams: Array = [null, null]
var seed_value := 1
var field: ArenaMap
var weather: Weather = null
## Rating points the home crowd adds in the part of the match that is simmed (see Market.crowd_edge).
var crowd := 0.0
var arena: FpsArena
var live: FpsMatchFire  # the rounds in the air (BulletPool) and the 3D arena's kits
var human: FpsPlayer = null
## FpsBot per team (the human's soldier is not in here, see `squad()` for everyone).
var bots: Array = [[], []]
## Tests can build bots another way: a Callable returning a bot-like Node3D.
var bot_factory: Callable = Callable()

var phase := Phase.INTERMISSION
var mode: StringName = MatchEngine.MODE_TDM
var game_number := 0
var round_number := 0
## TDM points / KOTH hold seconds / sudden-death rounds won, per team.
var game_scores: Array = [0.0, 0.0]
var games_won: Array[int] = [0, 0]
## Seconds into the current game (sudden death: into the current round).
var clock_s := 0.0
## Seconds left on the round clock (sudden death) or the stalemate guard (TDM/KOTH).
var time_left := 0.0
var intermission_left := 0.0
var next_game_number := 1
var next_mode: StringName = MatchEngine.MODE_TDM
## KOTH: which side banked time last (-1 none).
var hill_holder := -1
var finished := false
var result: MatchResult

var _units: Array = [[], []]  # every participant per team (bots and the human), same order as the starters
var _by_id: Dictionary = {}  # soldier id -> unit
var _down: Dictionary = {}  # soldier id -> true while logically dead
var _dead_for: Dictionary = {}  # soldier id -> seconds dead
var _dmg: Dictionary = {}  # victim id -> {attacker id: damage this life}
var _last_pos: Dictionary = {}
var _last_hit: Dictionary = {}  # shooter id -> {victim, headshot}
var _pending: Array = []  # kills waiting for the next step
var _rng := RandomNumberGenerator.new()
var _zone := FpsHillRules.Zone.EMPTY
var _hill := Rect2()
var _opening_open := true
var _clutch: Node3D = null
var _next_kind := "game"
var _game: Dictionary = {}
var _game_clock_total := 0.0
var _committed_box: Dictionary = {}
var _committed_events := 0
var _committed_rounds := 0
var _emitted_final := false
var _swapped_out := false
## Seconds of play (the clock freezes in intermissions) and the play time each soldier last spawned at: spawn protection fades with it.
var _play_time := 0.0
var _spawn_at: Dictionary = {}  # soldier id -> _play_time at his last spawn
## Floor, bench and fatigue (stamina v2, FpsStamina) and the lineup rule between games. The sub screen takes this object.
var lineups: FpsLineups = FpsLineups.new()
## Lineup rule per team. Career: the CPU coach decides for both teams (MatchEngine.SUBS_AUTO), never SUBS_MANUAL, whatever the
## franchise hold-subs setting says.
var sub_modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]
## A scrimmage: nobody tires (like MatchEngine.fatigue_free).
var fatigue_free := false
## True once the coach has taken the person off: nothing plays until the runner takes the match over.
var benched := false
var _committed_fatigue: Dictionary = {}
var _gstats: Dictionary = {}  # soldier id -> his ratings for the current game (conditioning applied)
var _tiers: Dictionary = {}  # soldier id -> active ability tiers {ability: tier}
var _endangered: Dictionary = {}  # victim id -> {by: Node3D, at: play time} when he fell below the sim's save HP
var _hill_lost_at: Array[float] = [-1000.0, -1000.0]  # play time each side last lost the hill (Retaker)


## Builds the arena and the soldiers under `parent`. `human` plays his own soldier when he starts for either team.
static func launch(parent: Node, team_a: Team, team_b: Team, seed_value := 1, p_human: Soldier = null,
		p_field: ArenaMap = null, wx: Weather = null, p_opts := {}) -> FpsMatchGame:
	var g := FpsMatchGame.new()
	g.name = "FpsMatchGame"
	parent.add_child(g)
	g.setup(team_a, team_b, seed_value, p_human, p_field, wx, p_opts)
	return g


## `p_opts`: arena3d (bool) draws the field with the franchise's Arena3D (props, floor, floodlights, weather) over the same
## colliders; quality (Arena3D.Quality) picks its tier. Left out, the plain box arena is built (tests, low-end fallback).
## To resume a match part-way (the person was on the bench for some games, see FpsBench): `prefix` is the result so far (games already
## played, which this game keeps adding to), `floors` the lineups for the next game (slot -> Soldier per team) and `fatigue` the stamina
## everyone has after the break that already decided them.
func setup(team_a: Team, team_b: Team, p_seed := 1, p_human: Soldier = null, p_field: ArenaMap = null,
		wx: Weather = null, p_opts := {}) -> void:
	var p_initial_fatigue: Dictionary = p_opts.get("fatigue", {})
	var p_prefix: MatchResult = p_opts.get("prefix")
	var p_floors: Array = p_opts.get("floors", [])
	var saved_lineups: Array = []
	if not p_floors.is_empty():
		saved_lineups = [team_a.lineup.duplicate(), team_b.lineup.duplicate()]
		team_a.lineup = p_floors[0].duplicate()
		team_b.lineup = p_floors[1].duplicate()
	teams = [team_a, team_b]
	seed_value = p_seed
	_rng.seed = p_seed
	field = p_field if p_field != null else ArenaMap.for_team(team_a.abbrev)
	field.ensure_built()
	weather = wx
	crowd = Market.crowd_edge(team_a)
	live = FpsMatchFire.make(self, team_a, team_b, bool(p_opts.get("arena3d", false)))
	var ao := {}
	if not live.kits.is_empty():
		ao = {"arena3d": true, "weather": weather, "home": team_a.abbrev, "away": team_b.abbrev,
			"team_colors": [live.kits[0]["main"], live.kits[1]["main"]],
			"quality": p_opts.get("quality", Arena3D.default_quality)}
	arena = FpsArena.make(field, ao)
	add_child(arena)
	_hill = arena.hill_rect()
	FpsHill.set_rect(_hill)
	if p_prefix != null:
		result = p_prefix
		game_number = p_prefix.games.size()
		games_won = [int(p_prefix.score[0]), int(p_prefix.score[1])]
	else:
		_start_result()
	for t in 2:
		var tm: Team = teams[t]
		var i := 0
		for s: Soldier in tm.starters():
			var slot: StringName = tm.slot_of(s)
			var unit: Node3D
			if p_human != null and s == p_human:
				unit = _make_human(s, t)
			else:
				unit = _make_bot(s, t, slot, i)
				bots[t].append(unit)
			_units[t].append(unit)
			_by_id[s.id] = unit
			if p_prefix == null:
				result.starters[t].append(s.id)
			result.soldiers[s.id] = s
			if p_prefix == null or not result.box.has(s.id):
				result.box[s.id] = FpsMatchRules.box_template(s.id, t, slot)
			else:
				result.box[s.id]["slot"] = slot
			_place(unit, t, slot)
			_spawn_at[s.id] = 0.0
			unit.died.connect(_on_unit_died.bind(unit))
			unit.damaged.connect(_on_unit_damaged.bind(unit))
			live.arm(unit, _on_unit_fired.bind(unit), _on_unit_fired.bind(unit, true))
			_wire_unit(unit)
			_last_pos[s.id] = unit.global_position
			i += 1
	lineups.setup(team_a, team_b, result, null, p_initial_fatigue)  # career: nobody is locked in, the coach decides for everyone
	if not saved_lineups.is_empty():
		team_a.lineup = saved_lineups[0]
		team_b.lineup = saved_lineups[1]
	_committed_fatigue = lineups.fatigue.duplicate()
	_freeze_all(true)
	_commit()
	_next_kind = "game"
	next_game_number = game_number + 1
	next_mode = MatchEngine.GAME_ORDER[mini(game_number, MatchEngine.GAME_ORDER.size() - 1)]
	intermission_left = INTERMISSION_S
	phase = Phase.INTERMISSION
	intermission_started.emit.call_deferred("game", next_game_number, next_mode)


func _exit_tree() -> void:
	if FpsHill.use_rect and FpsHill.rect == _hill:
		FpsHill.clear()


func _start_result() -> void:
	result = MatchResult.new()
	result.match_seed = seed_value
	var wx: Weather = weather if weather != null else Weather.clear()
	result.weather_kind = wx.kind
	result.weather_level = wx.level
	result.surface = field.surface
	result.crowd = crowd
	result.teams = [teams[0], teams[1]]
	result.events.append("=== %s vs %s (seed %d) ===" % [teams[0].name, teams[1].name, seed_value])
	result.events.append("%s OVR %d | %s OVR %d" % [teams[0].abbrev, teams[0].team_ovr(), teams[1].abbrev, teams[1].team_ovr()])
	if not wx.is_clear():
		result.events.append("Weather: %s. %s" % [wx.label(), wx.effect_text()])


func _make_bot(s: Soldier, t: int, slot: StringName, index: int) -> Node3D:
	var bot: Node3D = bot_factory.call() if bot_factory.is_valid() else FpsBot.new()
	bot.set("world", self)
	live.dress(bot, t)
	add_child(bot)
	bot.setup(s, t, Scheme.SLOT_ROLES.get(slot, Scheme.Role.FLEX))
	bot.set("slot", slot)
	if bot.get("rng") != null:
		bot.rng.seed = seed_value * 1000 + t * 100 + index
	return bot


func _make_human(s: Soldier, t: int) -> Node3D:
	var p := FpsPlayer.new()
	p.team_id = t
	add_child(p)
	p.setup(s)
	p.damage_gate = func(pl: FpsPlayer) -> bool: return not spawn_protected(pl)
	human = p
	return p


## Ties one unit to the match rules: spawn gate on his weapon and the ability knobs of his soldier (abilities.gd tiers; empty while
## Abilities.effects_enabled is off). Safe to call again when the soldier behind a unit changes.
func _wire_unit(unit: Node3D) -> void:
	var tiers := Abilities.active_tiers(unit.soldier)
	_tiers[unit.soldier.id] = tiers
	unit.set("abil", tiers)
	var w = unit.get("weapon")
	if w is FpsWeapon:
		var fw := w as FpsWeapon
		fw.fire_gate = may_fire.bind(unit)
		fw.spread_mult_hook = _shot_spread.bind(unit)
		fw.reload_mult = FpsAbilityFx.reload_mult(tiers)
		fw.headshot_bonus = FpsAbilityFx.headshot_bonus(tiers)
		fw.move_cut = FpsAbilityFx.move_cut(tiers)
		fw.fatigue_cut = FpsAbilityFx.fatigue_cut(tiers)


func tiers_of(u: Node) -> Dictionary:
	if u == null or not ("soldier" in u) or u.soldier == null:
		return {}
	return _tiers.get(u.soldier.id, {})


## The spread-cone multiplier the weapon asks for on every shot: 1 / (the ability hit-chance multiplier for this shooter,
## target and moment). Follow-up bullets of a burst also get the Suppressor bonus.
func _shot_spread(dist: float, target: Node, u: Node3D) -> float:
	var m := 1.0
	# The sim's fight behaviours: planted and aiming is steadier, a target mid-strafe is harder to hit.
	if u.has_method("plant_mult"):
		m *= u.plant_mult()
	if target != null and target.has_method("strafing_now") and target.strafing_now():
		m *= FpsFight.strafe_dodge_mult(target.agility_rating())
	var tiers := tiers_of(u)
	if not tiers.is_empty() or not tiers_of(target).is_empty() or _leader_tier(u) > 0:
		var w = u.get("weapon")
		var ctx := ability_ctx(u, target, dist, w.is_fresh() if w is FpsWeapon else false)
		m *= FpsAbilityFx.hit_mult(ctx)
		if w is FpsWeapon and (w as FpsWeapon).follow_up:
			m *= FpsAbilityFx.follow_mult(tiers)
	return FpsAbilityFx.spread_mult(m)


func _leader_tier(u: Node3D) -> int:
	var best := 0
	for a in _units[u.team_id]:
		if a != u and not _down.has(a.soldier.id):
			best = maxi(best, FpsAbilityFx.t(tiers_of(a), &"field_general"))
	return best


## The situation of one shot for FpsAbilityFx.hit_mult (the sim's _ability_hit_mult inputs, in play time).
func ability_ctx(u: Node3D, target: Node, dist: float, fresh := false) -> Dictionary:
	var t: int = u.team_id
	var ctx := {"shooter": tiers_of(u), "target": tiers_of(target), "band": FpsMatchRules.band(dist),
		"since_spawn_s": spawn_age(u), "fresh": fresh,
		"flanked": u.has_method("flanked_now") and u.flanked_now(),
		"outnumbered": alive_count(t) < alive_count(1 - t), "late": is_late(), "leader": _leader_tier(u)}
	if mode == MatchEngine.MODE_KOTH:
		ctx["koth"] = true
		ctx["on_point"] = _on_hill(u)
		ctx["goes_point"] = u.has_method("goes_point_now") and u.goes_point_now()
		ctx["target_on_point"] = target is Node3D and "soldier" in target and _on_hill(target)
		ctx["since_hill_lost_s"] = _play_time - _hill_lost_at[t]
	if target is Node3D and "soldier" in target:
		ctx["target_moving"] = target.has_method("move_fraction_now") and target.move_fraction_now() > 0.05
		ctx["target_in_cover"] = target.has_method("in_cover_now") and target.in_cover_now()
		var tw = target.get("weapon")
		ctx["target_reloading"] = tw != null and tw.get("reloading") == true
		for a in _units[t]:
			if a == u or _down.has(a.soldier.id):
				continue
			if a.get("target") == target:
				ctx["backed"] = true
			var e: Dictionary = _endangered.get(a.soldier.id, {})
			if not e.is_empty() and e["by"] == target and _play_time - float(e["at"]) <= FpsAbilityFx.save_window_s():
				ctx["saves"] = true
	return ctx


## A game is "late" once the leader has LATE_SHARE of what wins it; sudden death always counts (MatchEngine._late).
func is_late() -> bool:
	match mode:
		MatchEngine.MODE_TDM:
			return maxf(game_scores[0], game_scores[1]) >= FpsMatchRules.TDM_POINTS_TO_WIN * MatchEngine.LATE_SHARE
		MatchEngine.MODE_KOTH:
			return maxf(game_scores[0], game_scores[1]) >= FpsMatchRules.KOTH_HOLD_TO_WIN_S * MatchEngine.LATE_SHARE
	return true


func _place(unit: Node3D, t: int, slot: StringName) -> void:
	unit.global_position = arena.spawn_point(t, teams[t].scheme, slot)
	unit.rotation.y = arena.spawn_facing_yaw(t)


# --- queries -------------------------------------------------------------------------

## Everyone on a team (bots and the human).
func squad(team: int) -> Array:
	return _units[team]


func unit_of(soldier_id: int) -> Node3D:
	return _by_id.get(soldier_id)


func box() -> Dictionary:
	return result.box


## Seconds until the human is back, 0 when he is alive, -1 when he is out until the next round (sudden death).
func human_respawn_left() -> float:
	if human == null or not _down.has(human.soldier.id):
		return 0.0
	if mode == MatchEngine.MODE_SUDDEN_DEATH:
		return -1.0
	return maxf(0.0, RESPAWN_S - float(_dead_for.get(human.soldier.id, 0.0)))


func alive_count(team: int) -> int:
	var n := 0
	for u in _units[team]:
		if not _down.has(u.soldier.id):
			n += 1
	return n


func scoreboard() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for t in 2:
		for u in _units[t]:
			var s: Soldier = u.soldier
			var line: Dictionary = result.box[s.id]
			rows.append({
				"id": s.id, "team": t, "name": s.display_name(), "tag": s.tag(), "slot": line["slot"],
				"kills": line["kills"], "deaths": line["deaths"], "assists": line["assists"],
				"alive": not _down.has(s.id), "human": u == human,
			})
	return rows


# --- world interface for the bots ----------------------------------------------------

func enemies_of(team_id: int) -> Array:
	return _units[1 - team_id]


func allies_of(team_id: int) -> Array:
	return _units[team_id]


func hill_center() -> Vector3:
	return FpsArena.to3(_hill.get_center())


## Half the diagonal of the square, so a circle test around the centre covers the corners.
func hill_radius() -> float:
	return _hill.size.length() * 0.5


func cover_points() -> Array:
	return arena.cover_points()


func zone_name_for(team_id: int) -> String:
	if mode != MatchEngine.MODE_KOTH or phase != Phase.PLAY:
		return "empty"
	return FpsHillMatch.zone_name(_zone, team_id)


func count_on_point(team_id: int) -> int:
	var n := 0
	for u in _units[team_id]:
		if _on_hill(u):
			n += 1
	return n


func arena_map() -> ArenaMap:
	return field


func game_mode() -> StringName:
	return mode


func scheme_of(team_id: int) -> Scheme:
	return teams[team_id].scheme


## How far `team_id` leads (+) or trails (-) on what decides this game, -1..1 (the sim's mood, read by the bots).
func mood_of(team_id: int) -> float:
	if phase != Phase.PLAY:
		return 0.0
	return FpsFight.mood(mode, game_scores, team_id)


## In `team`'s own spawn zone.
func in_spawn_zone(team: int, v: Vector3) -> bool:
	return arena.in_spawn_zone(team, v)


## Seconds since this unit last spawned (play time only).
func spawn_age(u: Node3D) -> float:
	return _play_time - float(_spawn_at.get(u.soldier.id, -1000.0))


## Spawn protection (the sim's rule, see FpsSpawnRules): in a spawn zone within the protection window after spawning, nobody can
## hit him. It fades: a soldier who sits in a zone is fair game after FpsSpawnRules.protect_s().
func spawn_protected(u: Node3D) -> bool:
	return FpsSpawnRules.protected(Vector2(u.global_position.x, u.global_position.z), spawn_age(u))


## Nobody fires out of a spawn zone.
func may_fire(u: Node3D) -> bool:
	return FpsSpawnRules.may_fire(Vector2(u.global_position.x, u.global_position.z))


func _on_hill(u: Node3D) -> bool:
	return not _down.has(u.soldier.id) and u.alive and _hill.has_point(Vector2(u.global_position.x, u.global_position.z))


# --- stepping ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	if finished:
		return
	_flush_kills()
	match phase:
		Phase.INTERMISSION:
			if benched:
				return  # the person is on the bench: the runner takes the match over
			intermission_left -= delta
			if intermission_left <= 0.0:
				_begin_play()
		Phase.PLAY:
			_step_play(delta)
			live.pool.step(delta)


func _step_play(delta: float) -> void:
	clock_s += delta
	_play_time += delta
	var sd := mode == MatchEngine.MODE_SUDDEN_DEATH
	time_left = maxf(0.0, (FpsMatchRules.ROUND_TIME_LIMIT_S if sd else FpsMatchRules.ARENA_SAFETY_LIMIT_S) - clock_s)
	for t in 2:
		for u in _units[t]:
			var id: int = u.soldier.id
			if not _down.has(id):
				var p: Vector3 = u.global_position
				var moved := Vector2(p.x - _last_pos[id].x, p.z - _last_pos[id].z).length()
				result.box[id]["distance"] += moved
				_last_pos[id] = p
				if _tires():
					_tire(u, moved, delta)
	if sd:
		_step_sudden_death()
		return
	# Individual respawns.
	for id in _dead_for.keys():
		_dead_for[id] += delta
		if _dead_for[id] >= RESPAWN_S:
			_respawn_unit(_by_id[id])
	if mode == MatchEngine.MODE_KOTH:
		_score_hill(delta)
	var w := FpsMatchRules.tdm_winner(game_scores) if mode == MatchEngine.MODE_TDM else FpsMatchRules.koth_winner(game_scores)
	if w < 0 and clock_s >= FpsMatchRules.ARENA_SAFETY_LIMIT_S:
		w = FpsMatchRules.timeout_winner(game_scores, _rng.randi_range(0, 1))
	if w >= 0:
		_end_game(w)


func _score_hill(delta: float) -> void:
	var on: Array = [[], []]
	for t in 2:
		for u in _units[t]:
			if _on_hill(u):
				on[t].append(u)
	var st := FpsMatchRules.hill_state(on[0].size(), on[1].size())
	_zone = FpsHillRules.zone_state(on[0].size(), on[1].size())
	if st == FpsMatchRules.HILL_CONTESTED:
		for side in on:
			for u in side:
				result.box[u.soldier.id]["contest_s"] += delta
	elif st >= 0:
		var before: float = game_scores[st]
		game_scores = FpsMatchRules.koth_step(game_scores, on[0].size(), on[1].size(), delta)
		var tiers_on: Array = []
		for u in on[st]:
			tiers_on.append(tiers_of(u))
		game_scores[st] += FpsAbilityFx.hold_pressure(tiers_on) * delta  # Point Controller banks hold time faster
		for u in on[st]:
			result.box[u.soldier.id]["hill_s"] += delta
		if hill_holder != st:
			if hill_holder == 1 - st:
				_hill_lost_at[1 - st] = _play_time
			hill_holder = st
			for u in on[st]:
				result.box[u.soldier.id]["caps"] += 1
			result.events.append("%s %s take the hill.  [%s - %s]" % [_stamp(), teams[st].abbrev,
				MatchEngine._fmt_secs(game_scores[0]), MatchEngine._fmt_secs(game_scores[1])])
		elif int(before / 30.0) != int(game_scores[st] / 30.0) and game_scores[st] < FpsMatchRules.KOTH_HOLD_TO_WIN_S:
			result.events.append("%s %s have held for %s.  [%s - %s]" % [_stamp(), teams[st].abbrev,
				MatchEngine._fmt_secs(game_scores[st]), MatchEngine._fmt_secs(game_scores[0]), MatchEngine._fmt_secs(game_scores[1])])
	FpsHill.state = {"holder": hill_holder, "zone": _zone, "scores": game_scores.duplicate(),
		"time_left": time_left, "hold_to_win": FpsMatchRules.KOTH_HOLD_TO_WIN_S}


func _step_sudden_death() -> void:
	# Clutch: one soldier left alone against 2+ enemies.
	for i in 2:
		if _clutch == null and alive_count(i) == 1 and alive_count(1 - i) >= 2:
			for u in _units[i]:
				if not _down.has(u.soldier.id):
					_clutch = u
	if FpsMatchRules.sd_round_over(alive_count(0), alive_count(1), clock_s):
		_end_round()


func _end_round() -> void:
	var a := alive_count(0)
	var b := alive_count(1)
	var winner := FpsMatchRules.sd_round_winner(a, b, _hp_total(0), _hp_total(1), _rng.randi_range(0, 1))
	game_scores[winner] = int(game_scores[winner]) + 1
	var info := {"number": round_number, "mode": MatchEngine.MODE_SUDDEN_DEATH, "winner": winner,
		"duration_s": clock_s, "survivors": [a, b], "clutch_soldier_id": -1}
	for t in 2:
		for u in _units[t]:
			if not _down.has(u.soldier.id):
				result.box[u.soldier.id]["rounds_survived"] += 1
	if _clutch != null and _clutch.team_id == winner:
		result.box[_clutch.soldier.id]["clutches"] += 1
		info["clutch_soldier_id"] = _clutch.soldier.id
		result.events.append("%s CLUTCH! %s wins it alone." % [_stamp(), _name(_clutch)])
	result.rounds.append(info)
	_game["rounds"].append(info)
	_game_clock_total += clock_s
	result.events.append("Round %d -> %s (%s)  [%d-%d]" % [round_number, teams[winner].abbrev,
		MatchEngine._fmt_secs(clock_s), game_scores[0], game_scores[1]])
	round_ended.emit(info)
	if FpsMatchRules.sd_game_over(game_scores, round_number):
		_end_game(FpsMatchRules.sd_game_winner(game_scores))
	else:
		_begin_intermission("round")


func _hp_total(team: int) -> float:
	var t := 0.0
	for u in _units[team]:
		if not _down.has(u.soldier.id):
			t += maxf(0.0, float(u.health))
	return t


# --- games and rounds ----------------------------------------------------------------

func _begin_intermission(kind: String) -> void:
	phase = Phase.INTERMISSION
	_next_kind = kind
	intermission_left = INTERMISSION_S
	if kind == "game":
		next_game_number = game_number + 1
		next_mode = MatchEngine.GAME_ORDER[mini(game_number, MatchEngine.GAME_ORDER.size() - 1)]
	_freeze_all(true)
	if kind == "game":
		_open_break()
	intermission_started.emit(kind, next_game_number if kind == "game" else round_number + 1,
		next_mode if kind == "game" else mode)
	if kind == "game" and human != null and not lineups.is_on_floor(human.soldier):
		benched = true
		human_subbed_out.emit.call_deferred(bench_state())


func _begin_play() -> void:
	if _next_kind == "game":
		_begin_game()
	else:
		_begin_round()
	phase = Phase.PLAY


func _begin_game() -> void:
	game_number += 1
	mode = MatchEngine.GAME_ORDER[game_number - 1]
	clock_s = 0.0
	round_number = 0
	hill_holder = -1
	_zone = FpsHillRules.Zone.EMPTY
	_game_clock_total = 0.0
	_opening_open = true
	game_scores = [0, 0] if mode == MatchEngine.MODE_SUDDEN_DEATH else [0.0, 0.0]
	for t in 2:
		for u in _units[t]:
			result.box[u.soldier.id]["games"] += 1
			_prepare_for_game(u)
	_game = {"number": game_number, "mode": mode, "score": [0, 0], "winner": -1, "duration_s": 0.0, "rounds": []}
	var goal := ""
	match mode:
		MatchEngine.MODE_TDM:
			goal = "first to %d" % FpsMatchRules.TDM_POINTS_TO_WIN
		MatchEngine.MODE_KOTH:
			goal = "first to %d:%02d of hold time" % [int(FpsMatchRules.KOTH_HOLD_TO_WIN_S) / 60, int(FpsMatchRules.KOTH_HOLD_TO_WIN_S) % 60]
		_:
			goal = "first to %d rounds" % FpsMatchRules.ROUNDS_TO_WIN
	result.events.append("=== GAME %d: %s (%s) ===" % [game_number, MatchEngine.mode_name(mode), goal])
	game_started.emit(game_number, mode)
	if mode == MatchEngine.MODE_SUDDEN_DEATH:
		_begin_round()
	else:
		_respawn_all()


func _begin_round() -> void:
	round_number += 1
	clock_s = 0.0
	_clutch = null
	_opening_open = true
	for t in 2:
		for u in _units[t]:
			result.box[u.soldier.id]["rounds_played"] += 1
	result.events.append("--- Round %d ---" % round_number)
	if _tires():
		for t in 2:
			for u in _units[t]:
				lineups.fatigue[u.soldier.id] = FpsStamina.after_round(lineups.fatigue_of(u.soldier))
				_sync_fatigue(u)
	_respawn_all()
	round_started.emit(round_number)


func _end_game(winner: int) -> void:
	var sd := mode == MatchEngine.MODE_SUDDEN_DEATH
	_game["winner"] = winner
	_game["score"] = [int(game_scores[0]), int(game_scores[1])]
	_game["duration_s"] = _game_clock_total if sd else clock_s
	games_won[winner] += 1
	result.score = [games_won[0], games_won[1]]
	result.games.append(_game)
	var end_fatigue := {}
	for t in 2:
		for u in _units[t]:
			var pid: int = u.soldier.id
			result.minutes[pid] = float(result.minutes.get(pid, 0.0)) + float(_game["duration_s"])
			end_fatigue[pid] = lineups.fatigue_of(u.soldier)
	if _tires():
		result.game_fatigue.append(end_fatigue)
	result.events.append("=== Game %d -> %s %s  (games %d-%d) ===" % [game_number, teams[winner].abbrev,
		MatchResult.game_score_text(_game), games_won[0], games_won[1]])
	_commit()
	game_ended.emit(_game)
	FpsHill.state = {}
	if FpsMatchRules.match_winner(games_won) >= 0:
		_finish_match()
	else:
		_begin_intermission("game")


func _finish_match() -> void:
	result.winner_index = FpsMatchRules.match_winner(games_won)
	result.mvp_id = FpsMatchRules.pick_mvp(result.box, result.winner_index)
	result.events.append("=== FINAL: %s — %s wins ===" % [result.score_line(), result.winner().name])
	_conclude()


func _conclude() -> void:
	finished = true
	phase = Phase.DONE
	_freeze_all(true)
	FpsHill.clear()
	if not _emitted_final:
		_emitted_final = true
		match_finished.emit(result)


## Remembers what has been fully played, so sim_rest can drop a game in progress.
func _commit() -> void:
	_committed_box = result.box.duplicate(true)
	_committed_events = result.events.size()
	_committed_rounds = result.rounds.size()


# --- stamina and substitutions (the sim's stamina v2 model, see FpsStamina / FpsLineups) -------

## True when this match builds fatigue (stamina v2 on, the franchise Stamina setting on, not a scrimmage).
func _tires() -> bool:
	return FpsStamina.enabled() and not fatigue_free


## Where the match stands at a game break, for FpsBench: the result so far (complete games only), the lineups decided for the next
## game and everyone's stamina after the break's recovery.
func bench_state() -> Dictionary:
	return {"result": result, "floors": [lineups.floors[0].duplicate(), lineups.floors[1].duplicate()],
		"fatigue": lineups.fatigue.duplicate(), "fatigue_free": fatigue_free}


func _open_break() -> void:
	lineups.modes = sub_modes
	lineups.open_break(next_mode)
	if human != null and not lineups.is_on_floor(human.soldier):
		_committed_fatigue = lineups.fatigue.duplicate()
		return  # he is going to the bench: the runner takes the match over, nothing changes on this pitch
	_materialize_lineups()
	_committed_fatigue = lineups.fatigue.duplicate()


## Puts the decided floors on the pitch: a unit whose slot holds another soldier now takes him on.
func _materialize_lineups() -> void:
	for t in 2:
		var changed: Array = []
		for u in _units[t]:
			if u == human:
				continue
			var slot := _slot(u)
			var incoming: Soldier = lineups.floors[t].get(slot)
			if incoming != null and incoming != u.soldier:
				changed.append({"unit": u, "slot": slot, "out": u.soldier, "in": incoming})
		var subs: Array = []
		for ch in changed:
			subs.append(_swap_unit(ch["unit"], ch["slot"], ch["out"], ch["in"]))
		if not subs.is_empty():
			lineups_changed.emit(t, subs)
	_commit()
	_committed_fatigue = lineups.fatigue.duplicate()


func _swap_unit(u: Node3D, slot: StringName, out: Soldier, incoming: Soldier) -> Dictionary:
	var t: int = u.team_id
	_by_id.erase(out.id)
	u.setup(incoming, t, Scheme.SLOT_ROLES.get(slot, Scheme.Role.FLEX))
	if u.has_method("reset_ai"):
		u.reset_ai()
	if u.get("slot") != null:
		u.set("slot", slot)
	_by_id[incoming.id] = u
	_down.erase(out.id)
	_dead_for.erase(out.id)
	_dmg.erase(out.id)
	result.soldiers[incoming.id] = incoming
	if result.box.has(incoming.id):
		result.box[incoming.id]["slot"] = slot
	else:
		result.box[incoming.id] = FpsMatchRules.box_template(incoming.id, t, slot)
	_last_pos[incoming.id] = u.global_position
	_spawn_at[incoming.id] = _play_time
	_wire_unit(u)
	var sb := {"game": game_number + 1, "team": t, "slot": slot, "out_id": out.id, "in_id": incoming.id}
	result.subs.append(sb)
	result.events.append("%s substitution before game %d: %s out, %s in (%s)" % [teams[t].abbrev, game_number + 1, out.tag(), incoming.tag(), slot])
	return sb


## Ratings for the game he is about to play (weekly condition and the stamina he starts with) and the live effects of fatigue.
func _prepare_for_game(u: Node3D) -> void:
	var s: Soldier = u.soldier
	var f := lineups.fatigue_of(s) if _tires() else 0.0
	var gs := FpsStamina.game_stats(s, f)
	_gstats[s.id] = gs
	var w = u.get("weapon")
	if w is FpsWeapon:
		(w as FpsWeapon).apply_stats(gs)
	_sync_fatigue(u)


## His fatigue as it acts in real time: a wider cone, a slower pace, no sprinting when spent.
func _sync_fatigue(u: Node3D) -> void:
	var f := lineups.fatigue_of(u.soldier) if _tires() else 0.0
	var w = u.get("weapon")
	if w is FpsWeapon:
		(w as FpsWeapon).match_fatigue = f
	u.set("pace_mult", FpsStamina.pace_mult(f))
	u.set("sprint_locked", FpsStamina.sprint_locked(f))


func _endurance(u: Node3D) -> float:
	return float(_gstats.get(u.soldier.id, u.soldier.stats).get(Stats.ENDURANCE, 50))


func _is_sprinting(u: Node3D) -> bool:
	if u.get("sprinting") == true:
		return true
	return u.has_method("sprinting_now") and u.sprinting_now()


## Movement costs for one physics step (standing is free).
func _tire(u: Node3D, moved: float, delta: float) -> void:
	if delta <= 0.0 or moved / delta < 0.3:
		return
	var f := lineups.fatigue_of(u.soldier)
	var sprint := _is_sprinting(u) and not FpsStamina.sprint_locked(f)
	lineups.add_fatigue(u.soldier.id, FpsStamina.move_cost(_endurance(u), delta, sprint))
	_sync_fatigue(u)


# --- units ---------------------------------------------------------------------------

func _respawn_all() -> void:
	_dead_for.clear()
	_dmg.clear()
	for t in 2:
		for u in _units[t]:
			_respawn_unit(u)


func _respawn_unit(u: Node3D) -> void:
	var id: int = u.soldier.id
	var was_down := _down.has(id)
	if was_down and _tires() and mode != MatchEngine.MODE_SUDDEN_DEATH:
		lineups.fatigue[id] = FpsStamina.after_respawn(lineups.fatigue_of(u.soldier))
		_sync_fatigue(u)
	var t: int = u.team_id
	var at := arena.spawn_point(t, teams[t].scheme, _slot(u))
	_down.erase(id)
	_dead_for.erase(id)
	_dmg.erase(id)
	u.respawn(at)
	_spawn_at[id] = _play_time
	var uw = u.get("weapon")
	if uw is FpsWeapon:
		(uw as FpsWeapon).fresh = true  # Gunslinger: the first burst after spawning
	_endangered.erase(id)
	u.global_position = at
	u.rotation.y = arena.spawn_facing_yaw(t)
	if u == human:
		human.controls_enabled = true
		if was_down:
			human_respawned.emit()
	_last_pos[id] = at


func _freeze_all(on: bool) -> void:
	live.pool.clear()   # nothing left in the air across a break
	for t in 2:
		for u in _units[t]:
			if u == human:
				human.controls_enabled = not on
				if on:
					human.weapon.set_trigger(false)
			else:
				u.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


func _on_unit_died(source, unit: Node3D) -> void:
	if phase != Phase.PLAY:
		return
	var killer: Node3D = null
	if source != null and is_instance_valid(source) and source is Node3D and "soldier" in source and source.soldier != null:
		killer = source
	_pending.append({"killer": killer, "victim": unit,
		"dist": killer.global_position.distance_to(unit.global_position) if killer != null else 0.0})


func _on_unit_damaged(amount: float, source, victim: Node3D) -> void:
	if phase != Phase.PLAY or source == null or not is_instance_valid(source) or not ("soldier" in source) \
			or source.soldier == null or source.team_id == victim.team_id:
		return
	var aid: int = source.soldier.id
	var vid: int = victim.soldier.id
	if not _dmg.has(vid):
		_dmg[vid] = {}
	_dmg[vid][aid] = float(_dmg[vid].get(aid, 0.0)) + amount
	var vhp = victim.get("health")
	if vhp != null and float(vhp) > 0.0 and float(vhp) < MatchEngine.SAVE_HP:
		_endangered[vid] = {"by": source, "at": _play_time}
	if result.box.has(aid):
		result.box[aid]["damage"] += amount


func _on_unit_fired(res: Dictionary, unit: Node3D, landed := false) -> void:
	if phase != Phase.PLAY or not result.box.has(unit.soldier.id):
		return
	var line: Dictionary = result.box[unit.soldier.id]
	if not landed:   # one of his live rounds came down (BulletPool): only its hit counts, the shot did when he fired
		line["shots"] += 1
		if _tires() and unit.has_method("move_fraction_now") and unit.move_fraction_now() > 0.05:
			lineups.add_fatigue(unit.soldier.id, FpsStamina.fire_move_cost(_endurance(unit)))
	if not res.get("hit", false) or res.get("friendly", false):
		return
	line["hits"] += 1
	var head: bool = res.get("headshot", false)
	if head:
		line["headshots"] += 1
	_last_hit[unit.soldier.id] = {"victim": res.get("target", res.get("collider")), "headshot": head}


func _flush_kills() -> void:
	if _pending.is_empty():
		return
	var queue := _pending
	_pending = []
	for k in queue:
		_apply_kill(k["killer"], k["victim"], k["dist"])


func _apply_kill(killer: Node3D, victim: Node3D, dist: float) -> void:
	var vid: int = victim.soldier.id
	if _down.has(vid):
		return
	_down[vid] = true
	result.box[vid]["deaths"] += 1
	if _tires():
		lineups.add_fatigue(vid, FpsStamina.death_cost(_endurance(victim)))
		_sync_fatigue(victim)
	var vt: int = victim.team_id
	var kid := -1
	var wipe := false
	var assist_tags: Array[String] = []
	var assist_ids: Array[int] = []
	var headshot := false
	var line := ""
	if killer != null and killer.team_id != vt:
		kid = killer.soldier.id
		var kt: int = killer.team_id
		var kb: Dictionary = result.box[kid]
		var lh: Dictionary = _last_hit.get(kid, {})
		headshot = bool(lh.get("headshot", false)) and lh.get("victim") == victim
		kb["kills"] += 1
		kb["kills_%s" % FpsMatchRules.band(dist)] += 1
		kb["kill_dist"] += dist
		if _opening_open:
			_opening_open = false
			kb["opening_kills"] += 1
		var hurt: Dictionary = _dmg.get(vid, {})
		for u in _units[kt]:
			var aid: int = u.soldier.id
			if aid != kid and float(hurt.get(aid, 0.0)) >= FpsMatchRules.ASSIST_MIN_DAMAGE:
				result.box[aid]["assists"] += 1
				assist_ids.append(aid)
				assist_tags.append(u.soldier.tag())
		line = "%s %s %s %s at %dm (%s)" % [_stamp(), _name(killer), "HEADSHOT" if headshot else "killed",
			_name(victim), roundi(dist), FpsMatchRules.band(dist)]
		if not assist_tags.is_empty():
			line += " — assist: " + ", ".join(assist_tags)
		if mode != MatchEngine.MODE_SUDDEN_DEATH:
			wipe = alive_count(vt) == 0
			if mode == MatchEngine.MODE_TDM:
				game_scores[kt] += FpsMatchRules.tdm_kill_points(wipe)
			if wipe:
				kb["wipes"] += 1
				line += " — TEAM WIPE"
				if mode == MatchEngine.MODE_TDM:
					line += " (+%d)" % FpsMatchRules.TDM_WIPE_BONUS
			if mode == MatchEngine.MODE_TDM:
				line += "  [%d-%d]" % [int(game_scores[0]), int(game_scores[1])]
	else:
		line = "%s %s went down" % [_stamp(), _name(victim)]
	_dmg.erase(vid)
	result.events.append(line)
	if mode != MatchEngine.MODE_SUDDEN_DEATH:
		_dead_for[vid] = 0.0
	var info := {"killer": kid, "victim": vid, "team": 1 - vt if kid >= 0 else -1, "victim_team": vt,
		"headshot": headshot, "dist": dist, "wipe": wipe, "assists": assist_ids}
	kill_happened.emit(info)
	if victim == human:
		human_died.emit(kid)


func _name(u: Node3D) -> String:
	return "[%s] %s (%s)" % [teams[u.team_id].abbrev, u.soldier.tag(), _slot(u)]


func _slot(u: Node3D) -> StringName:
	return result.box[u.soldier.id]["slot"]


func _stamp() -> String:
	var secs := MatchEngine._fmt_secs(clock_s)
	if mode == MatchEngine.MODE_SUDDEN_DEATH:
		return "G%d R%d %s" % [game_number, round_number, secs]
	return "G%d %s" % [game_number, secs]


# --- sim the rest --------------------------------------------------------------------

## Stops the 3D play and finishes the match with the numeric sim. Games already completed here keep their 3D data; the game
## in progress (and anything after it) is simulated. Returns the whole MatchResult and emits match_finished once.
func sim_rest() -> MatchResult:
	if finished:
		return result
	_pending.clear()
	_swapped_out = true
	# Drop whatever the unfinished game had added.
	result.box = _committed_box.duplicate(true)
	result.events.resize(_committed_events)
	result.rounds.resize(_committed_rounds)
	var done := result.games.size()
	# The sim carries on with the lineups on the floor now and the stamina everyone has (after the last break's recovery); its own
	# game breaks use the auto rule (a manual team would make the engine wait forever).
	var saved_lineups: Array = [teams[0].lineup.duplicate(), teams[1].lineup.duplicate()]
	for t in 2:
		teams[t].lineup = lineups.floors[t].duplicate()
	var eng := MatchEngine.new()
	eng.fatigue_free = fatigue_free
	eng.initial_fatigue = _committed_fatigue.duplicate()
	eng.start_from(teams[0], teams[1], seed_value, field, weather, crowd, done, games_won[0], games_won[1])
	while eng.step():
		pass
	for t in 2:
		teams[t].lineup = saved_lineups[t]
	var sr := eng.result()
	FpsBench.merge_segment(result, sr, "--- the rest of the match is simulated ---")
	games_won = [sr.score[0], sr.score[1]]
	result.mvp_id = FpsMatchRules.pick_mvp(result.box, result.winner_index)
	_conclude()
	return result
