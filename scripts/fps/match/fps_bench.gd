class_name FpsBench
extends RefCounted
## The match while the person is not on the floor (the coach took him off at a game break, or he starts on the bench). The numeric
## sim plays the games with MatchEngine.start_from (the same machinery "sim the rest" uses), both teams on SUBS_AUTO, from the lineups
## and the stamina the first-person match had at the break, so the result is the one MatchEngine would produce from that point:
## `start_from(0, 0, 0)` is `start()`, and a match started on the bench is MatchEngine.simulate for the same seed.
##
## The engine stops at the first game break after which the person is on the floor again (the coach brought him back), or when the
## match ends. `commit()` folds what the engine played into the match result so far; `resume_state()` is what a new FpsMatchGame
## needs to carry on from there with him in it, at the stamina he has.

var engine: MatchEngine
var human: Soldier
var teams: Array = [null, null]
## The result of everything played before this segment (null when the match starts here).
var prefix: MatchResult = null

var _committed := false
var _result: MatchResult = null


## `floors`: slot -> Soldier per team for the next game (null: the teams' own lineups). `fatigue`: stamina after the last break.
static func begin(team_a: Team, team_b: Team, seed_value: int, field: ArenaMap, wx: Weather, crowd_edge: float, p_human: Soldier,
		p_prefix: MatchResult = null, floors: Array = [], fatigue := {}, fatigue_free := false) -> FpsBench:
	var b := FpsBench.new()
	b.human = p_human
	b.teams = [team_a, team_b]
	b.prefix = p_prefix
	var saved: Array = []
	if not floors.is_empty():
		saved = [team_a.lineup.duplicate(), team_b.lineup.duplicate()]
		team_a.lineup = floors[0].duplicate()
		team_b.lineup = floors[1].duplicate()
	var eng := MatchEngine.new()
	eng.fatigue_free = fatigue_free
	eng.initial_fatigue = fatigue.duplicate()
	var done := p_prefix.games.size() if p_prefix != null else 0
	var wins_a := int(p_prefix.score[0]) if p_prefix != null else 0
	var wins_b := int(p_prefix.score[1]) if p_prefix != null else 0
	var modes: Array[int] = [MatchEngine.SUBS_AUTO, MatchEngine.SUBS_AUTO]  # never SUBS_MANUAL in career
	eng.team_sub_mode = modes
	eng.start_from(team_a, team_b, seed_value, field, wx, crowd_edge, done, wins_a, wins_b)
	if not saved.is_empty():
		team_a.lineup = saved[0]
		team_b.lineup = saved[1]
	b.engine = eng
	return b


## Is the person on the floor in the lineups the engine has built for the next (or current) game?
func user_on_floor() -> bool:
	if human == null:
		return false
	for squad in engine.squads:
		for c: MatchEngine.Combatant in squad:
			if c.soldier == human:
				return true
	return false


func games_done() -> int:
	return engine.result().games.size()


## Plays on until the person is back on the floor after a game break (true) or the match is over (false).
func sim_until_return() -> bool:
	var n := games_done()
	while engine.step():
		var g := games_done()
		if g > n:
			n = g
			if user_on_floor():
				return true
	return false


func sim_to_end() -> void:
	while engine.step():
		pass


func finished() -> bool:
	return engine.finished


## Folds this segment into the match result so far and returns that (the whole match once the engine has finished). Idempotent.
func commit(label := "--- played on without him ---") -> MatchResult:
	if _committed:
		return _result
	_committed = true
	var seg := engine.result()
	if prefix == null:
		_result = seg
		return _result
	merge_segment(prefix, seg, label)
	_result = prefix
	return _result


## What a new FpsMatchGame needs to carry on after the engine's last game break: the lineups the engine decided (slot -> Soldier per
## team) and everyone's stamina (already recovered and swapped by that break).
func resume_state() -> Dictionary:
	var floors: Array = [{}, {}]
	for i in 2:
		for c: MatchEngine.Combatant in engine.squads[i]:
			floors[i][c.slot_id] = c.soldier
	return {"floors": floors, "fatigue": engine.fatigue_state(), "result": commit()}


## Adds what an engine run (`seg`, started with start_from) played after `into` was complete up to a game boundary.
static func merge_segment(into: MatchResult, seg: MatchResult, label: String) -> void:
	for pid in seg.minutes:
		into.minutes[pid] = float(into.minutes.get(pid, 0.0)) + float(seg.minutes[pid])
	for sb in seg.subs:
		into.subs.append(sb)
	for gf in seg.game_fatigue:
		into.game_fatigue.append(gf)
	for pid in seg.soldiers:
		into.soldiers[pid] = seg.soldiers[pid]
	for g in seg.games:
		into.games.append(g)
	for r in seg.rounds:
		into.rounds.append(r)
	into.box = FpsMatchRules.merge_box(into.box, seg.box)
	into.events.append(label)
	var from := 0
	for i in seg.events.size():
		if seg.events[i].begins_with("=== GAME"):
			from = i
			break
	for i in range(from, seg.events.size()):
		into.events.append(seg.events[i])
	into.score = [seg.score[0], seg.score[1]]
	into.winner_index = seg.winner_index
	into.mvp_id = seg.mvp_id
