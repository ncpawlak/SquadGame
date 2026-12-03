extends SceneTree
## Match engine golden test (issue #11, telemetry): fixed seeds must keep producing the same results, scores,
## play-by-play and original box-score counters, so bookkeeping added to the engine never moves a result.
## Run: godot --headless --path . --script res://tests/engine_golden.gd
## GOLDEN_WRITE=1 rewrites tests/engine_golden.txt (only when the sim is meant to change).

const SEEDS := [101, 102, 103]
const PATH := "res://tests/engine_golden.txt"
const LEGACY_PATH := "res://tests/engine_golden_legacy.txt"
## The box counters that existed before telemetry; new ones are not part of the golden.
const BOX_KEYS := ["team", "slot", "kills", "deaths", "assists", "shots", "hits", "headshots", "rounds_played",
	"rounds_survived", "clutches", "saves", "games", "wipes", "caps"]
const BOX_FLOATS := ["damage", "hill_s", "contest_s"]


func _init() -> void:
	Season.fixture_teams = 5
	Season.backfill_careers = false
	# The golden is the sim without ability effects: it proves they are the only thing that changes a match.
	Abilities.effects_enabled = false
	# Two goldens: the movement with soldier separation and teammate awareness (the game), and the legacy movement
	# (soldiers walk through each other, 25-round magazines, no line-of-sight recheck), which must keep reproducing the pre-separation results exactly.
	# LEGACY=1 limits a GOLDEN_WRITE (or a check) to the legacy golden, LEGACY=0 to the current one.
	var only := OS.get_environment("LEGACY")
	var ok := true
	for legacy in [false, true]:
		if only != "" and (only == "1") != legacy:
			continue
		MatchEngine.legacy_movement = legacy
		MatchEngine.legacy_combat = legacy
		MatchEngine.stamina_v2 = MatchEngine.STAMINA_V2_DEFAULT and not legacy  # the legacy golden predates stamina v2 and stays pinned
		var path := LEGACY_PATH if legacy else PATH
		var lines: Array[String] = []
		for sd in SEEDS:
			lines.append("%d %s" % [sd, _signature(sd)])
		if OS.get_environment("GOLDEN_WRITE") == "1":
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_string("
".join(lines) + "
")
			f.close()
			print("golden written: ", path)
			continue
		# Git may check the file out with CRLF line endings, so compare lines stripped.
		var want := Array(FileAccess.get_file_as_string(path).strip_edges().split("
")).map(func(l: String): return l.strip_edges())
		var this_ok := want.size() == lines.size()
		for i in lines.size():
			if i >= want.size() or want[i] != lines[i]:
				this_ok = false
				printerr("  %s seed %s differs:
    want %s
    got  %s" % ["legacy" if legacy else "current", SEEDS[i], want[i] if i < want.size() else "-", lines[i]])
		print("Engine golden (%s movement): %s" % ["legacy" if legacy else "current", "PASS" if this_ok else "FAIL"])
		ok = ok and this_ok
	MatchEngine.legacy_movement = false
	MatchEngine.legacy_combat = false
	quit(0 if ok else 1)


func _signature(seed_value: int) -> String:
	var s := Season.new_franchise(seed_value, 0)
	s.sim_to_end_of_season()
	var parts: Array[String] = []
	var all: Array = []
	for wk: Array in s.schedule:
		all.append_array(wk)
	all.append_array(s.playoff_matches)
	for m: ScheduledMatch in all:
		var r := m.result
		if r == null:
			continue
		parts.append("%d|%s|%s|%d" % [r.winner_index, r.score, "".join(r.games.map(func(g): return str(g["score"]))), r.events.size()])
		parts.append("".join(r.events))
		var ids := r.box.keys()
		ids.sort()
		for id in ids:
			var line: Dictionary = r.box[id]
			parts.append("%d:%s" % [id, ",".join(BOX_KEYS.map(func(k): return str(line.get(k, 0))))])
			parts.append(",".join(BOX_FLOATS.map(func(k): return "%.3f" % float(line.get(k, 0.0)))))
	return "".join(parts).sha256_text()
