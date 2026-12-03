class_name MatchResult
extends RefCounted
## Output of MatchEngine.simulate(): games won, per-game and per-round summaries, play-by-play and
## box scores. A match is best of 3 games (see MatchEngine).

var match_seed: int
## The weather it was played in (Weather.CLEAR, RAIN or SNOW; level 0 = clear, 1 light, 2 inclement).
var weather_kind: StringName = Weather.CLEAR
var weather_level := 0
## The home field's floor surface ("" for results saved before it was kept).
var surface := ""
## Rating points the home crowd added to the home squad (0 when there was no crowd effect).
var crowd := 0.0
var teams: Array[Team] = []
## Games won by each side.
var score: Array[int] = [0, 0]
var winner_index: int = -1
## Each: { number, mode, score: [int, int], winner, duration_s, rounds: [round dicts] }. Score is
## TDM points, KOTH hold seconds or sudden-death rounds.
var games: Array[Dictionary] = []
## Sudden-death rounds only. Each: { number, mode, winner, duration_s, survivors: [int, int], clutch_soldier_id }
var rounds: Array[Dictionary] = []
var events: Array[String] = []
## soldier_id -> { team, slot, kills, deaths, assists, shots, hits, headshots, damage,
##                 rounds_played, rounds_survived, clutches, saves, games, wipes, hill_s, caps, contest_s,
##                 telemetry: opening_kills, kills_short/medium/long, kill_dist, bursts, fire_dist, distance,
##                 cover_s, first_shot_s, first_shot_n }
var box: Dictionary = {}
var mvp_id: int = -1
## Everyone who appeared: soldier_id -> Soldier (box lines are keyed by id only).
var soldiers: Dictionary = {}
## soldier_id -> seconds on the floor (sum of the durations of the games he played).
var minutes: Dictionary = {}
## Substitutions (stamina v2). Each: { game (number of the game he plays from, 1-based), team, slot, out_id, in_id }.
var subs: Array[Dictionary] = []
## Stamina v2: per game, soldier_id -> fatigue (0..1) he ended it with, before the break's recovery. Index = game - 1.
var game_fatigue: Array[Dictionary] = []
## Per team, the soldier ids in the starting lineup (in slot order).
var starters: Array = [[], []]


func winner() -> Team:
	return teams[winner_index] if winner_index >= 0 else null


func loser() -> Team:
	return teams[1 - winner_index] if winner_index >= 0 else null


func score_line() -> String:
	return "%s %d - %d %s" % [teams[0].abbrev, score[0], score[1], teams[1].abbrev]


func box_for(soldier: Soldier) -> Dictionary:
	return box.get(soldier.id, {})


func game_of(mode: StringName) -> Dictionary:
	for g in games:
		if g["mode"] == mode:
			return g
	return {}


## TDM points scored by each side (0 if somehow absent).
func tdm_points() -> Array[int]:
	var g := game_of(MatchEngine.MODE_TDM)
	if g.is_empty():
		return [0, 0]
	return [int(g["score"][0]), int(g["score"][1])]


## "50-38", "2:00-1:12", "4-2" for one game.
## Team 0 first; `flip` lists team 1 first.
static func game_score_text(game: Dictionary, flip := false) -> String:
	var s: Array = game["score"]
	if flip:
		s = [s[1], s[0]]
	if game["mode"] == MatchEngine.MODE_KOTH:
		return "%s-%s" % [MatchEngine._fmt_secs(s[0]), MatchEngine._fmt_secs(s[1])]
	return "%d-%d" % [s[0], s[1]]


## Simple performance score used for MVP and XP.
static func impact(line: Dictionary) -> float:
	return line["kills"] * 100.0 + line["assists"] * 40.0 + line["damage"] * 0.5 \
		+ line["rounds_survived"] * 20.0 + line["clutches"] * 100.0 - line["deaths"] * 20.0 \
		+ line.get("saves", 0) * 50.0 + line.get("wipes", 0) * 30.0 + line.get("caps", 0) * 40.0 \
		+ line.get("hill_s", 0.0) * 1.5


## Seconds on the floor for one soldier (0 if he never played).
func minutes_of(soldier_id: int) -> float:
	return float(minutes.get(soldier_id, 0.0))


## Games a soldier played in (0 if he did not appear).
func games_played(soldier_id: int) -> int:
	return int(box.get(soldier_id, {}).get("games", 0))


## Share (0..1) of the match's playing time a soldier was on the floor: his games over the games played in all.
func load_share(soldier_id: int) -> float:
	if games.is_empty():
		return 0.0
	return clampf(float(games_played(soldier_id)) / float(games.size()), 0.0, 1.0)


## Every player of `team_index` who appeared (starters first in slot order, then substitutes in the order they came on), each:
## { id, soldier, team, slot (last slot he played), starter, games, minutes, impact, line (the box line) }.
## For the home-screen post-game stats list.
func players_used(team_index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	var order: Array = starters[team_index].duplicate()
	for sb in subs:
		if sb["team"] == team_index:
			order.append(sb["in_id"])
	for id in order:
		if seen.has(id) or not box.has(id):
			continue
		seen[id] = true
		var line: Dictionary = box[id]
		out.append({"id": id, "soldier": soldiers.get(id), "team": team_index, "slot": line["slot"],
			"starter": starters[team_index].has(id), "games": int(line["games"]), "minutes": minutes_of(id),
			"impact": impact(line), "line": line})
	return out


## The top `count` performers of `team_index` by impact, whoever played (starters or substitutes); same dictionaries as
## players_used. Ties: more kills, then fewer deaths, then lower id. For the victory screen's leaders.
func top_performers(team_index: int, count := 5) -> Array[Dictionary]:
	var all := players_used(team_index)
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a["impact"], b["impact"]):
			return a["impact"] > b["impact"]
		if a["line"]["kills"] != b["line"]["kills"]:
			return a["line"]["kills"] > b["line"]["kills"]
		if a["line"]["deaths"] != b["line"]["deaths"]:
			return a["line"]["deaths"] < b["line"]["deaths"]
		return a["id"] < b["id"])
	return all.slice(0, count)
