class_name BroadcastBoxScore
extends Control
## Pause / Tab overlay: both squads' box scores for the match so far, built from MatchResult.box.
## Away on the left, home on the right, matching the scorebug.

const AMBER := Color("#f59e0b")

var _engine: MatchEngine
var _teams: Array = []
var _left := 1
var _body: Control
var _since := 0.0


func setup(engine: MatchEngine, teams: Array, left_index := 1) -> void:
	_engine = engine
	_teams = teams
	_left = left_index
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func open() -> void:
	visible = true
	_rebuild()


func close() -> void:
	visible = false


func tick(dt: float) -> void:
	if not visible:
		return
	_since += dt
	if _since > 0.6:
		_since = 0.0
		_rebuild()


func _rebuild() -> void:
	if _body != null:
		_body.queue_free()
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.07, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body = dim
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	center.add_child(v)
	var title := UiKit.label("BOX SCORE", 34, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 28)
	v.add_child(h)
	var r := _engine.result()
	var koth := _engine.mode() == MatchEngine.MODE_KOTH
	for k in 2:
		var ti: int = _left if k == 0 else 1 - _left
		h.add_child(_team_block(ti, r, koth))
	var hint := UiKit.label("Hold Tab for the box score", 15, UiKit.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)


func _team_block(ti: int, r: MatchResult, koth: bool) -> Control:
	var t: Team = _teams[ti]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(UiKit.team_logo(t, 48))
	var nm := UiKit.label(t.name.to_upper(), 28, Color.WHITE)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(nm)
	var sc: Array = _engine.game_score()
	var s: String = MatchEngine._fmt_secs(sc[ti]) if koth else str(int(sc[ti]))
	head.add_child(UiKit.label("%s   (series %d)" % [s, r.score[ti]], 24, UiKit.accent_of(t).lightened(0.15)))
	v.add_child(head)
	var headers := ["PLAYER", "K", "D", "K/D", "A", "SV", "HS", "ACC", "DMG"]
	var widths := [150, 38, 38, 54, 38, 42, 42, 58, 66]
	if koth:
		headers.append("HILL")
		widths.append(60)
	var rows: Array = []
	# Everyone who has appeared so far (starters and subs), best impact first; players on the bench or already
	# subbed out are dimmed, as are the fallen.
	var floor_alive := {}
	for c: MatchEngine.Combatant in _engine.squads[ti]:
		floor_alive[c.soldier.id] = c.alive
	var used: Array = r.players_used(ti)
	used.sort_custom(func(a, b): return a["impact"] > b["impact"])
	var colors := {}
	for i in used.size():
		var u: Dictionary = used[i]
		var b: Dictionary = u["line"]
		var acc := 0 if b["shots"] == 0 else roundi(100.0 * b["hits"] / b["shots"])
		var kd := "%.2f" % (float(b["kills"]) / maxf(1.0, float(b["deaths"])))
		var row := [u["soldier"].tag() if u["soldier"] != null else "?", str(b["kills"]), str(b["deaths"]), kd, str(b["assists"]), str(b["saves"]), str(b["headshots"]), "%d%%" % acc, str(roundi(b["damage"]))]
		if koth:
			row.append(MatchEngine._fmt_secs(b["hill_s"]))
		rows.append(row)
		if not floor_alive.get(u["id"], false):
			colors[i] = {0: Color("#8b97ab")}
	v.add_child(UiKit.table(headers, rows, widths, {}, colors, Callable(), 40, 18))
	return v
