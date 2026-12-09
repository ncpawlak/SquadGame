class_name PostGamePage
extends RefCounted
## Career mode: the player-focused post-game page, one screen for a played, watched or simmed match (PostGame builds the
## data from the recorded log entry). Continue is the one primary action (docs/ui-button-standard.md); Box Score opens the
## full team box. A DNP version shows why he sat instead.

const W := 980

var hub: Control


func _season() -> Season:
	return hub.season


func _vbox(sep := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _hbox(sep := 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


func _card(accent: Color, inner: Control) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL, 8, 1, Color(accent, 0.4)))
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	m.add_child(inner)
	pc.add_child(m)
	return pc


func _section(title: String) -> Label:
	return UiKit.label(title, 12, UiKit.MUTED)


func _fmt_time(sec: float) -> String:
	return "%d:%02d" % [int(sec) / 60, int(sec) % 60]


func _avg_text(d: Dictionary) -> String:
	return "-" if int(d["games"]) == 0 else "%s (%d)" % [d["letter"], roundi(float(d["avg"]))]


## The page for the log entry `e` of `m` (the user's match, for the Box Score button). `on_continue` runs on Continue.
func page(e: Dictionary, m: ScheduledMatch, on_continue: Callable) -> Control:
	var d := PostGame.build(_season(), e)
	var root := _vbox(12)
	root.name = "PostGame"
	root.custom_minimum_size.x = W
	if bool(d.get("empty", true)):
		root.add_child(UiKit.label("Nothing was recorded for this match.", 18, UiKit.MUTED))
	elif bool(d["played"]):
		_played(root, d)
	else:
		_dnp(root, d)
	if not bool(d.get("empty", true)):
		if String(d["coach"]) != "":
			root.add_child(CoachCard.make(String(d["coach"])))
		root.add_child(_team_strip(d, m))
	var cont := UiKit.primary_button("Continue", on_continue)
	cont.name = "Continue"
	UiKit.dock_footer(root, UiKit.nav_footer(cont))
	cont.focus_mode = Control.FOCUS_ALL
	cont.call_deferred("grab_focus")
	return root


func _played(root: VBoxContainer, d: Dictionary) -> void:
	var letter := String(d["letter"])
	var color := PlayerGrade.letter_color(letter)
	# Grade and how it added up against his averages.
	var top := _hbox(26)
	var big := _vbox(0)
	big.custom_minimum_size.x = 200
	big.add_child(UiKit.label("YOUR GRADE", 12, UiKit.MUTED))
	var l := UiKit.display(letter, 96, color, true)
	l.name = "Grade"
	big.add_child(l)
	var mvp := bool(d.get("mvp", false))
	big.add_child(UiKit.label("%d / 100%s" % [roundi(float(d["score"])), "   ·   MVP" if mvp else ""], 16, UiKit.GOLD if mvp else UiKit.MUTED))
	top.add_child(big)
	var rows := _vbox(2)
	rows.custom_minimum_size.x = 620
	rows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rows.add_child(_section("HOW IT ADDED UP"))
	for r in d["rows"]:
		var h := _hbox(8)
		var lab := UiKit.label(String(r["label"]), 14, UiKit.TEXT)
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(lab)
		var v := float(r["value"])
		var first := String(r["label"]) == "Starting point"
		h.add_child(UiKit.label(("%d" % roundi(v)) if first else ("%+.1f" % v), 14, UiKit.TEXT if first else (UiKit.GOOD if v > 0.0 else UiKit.BAD)))
		rows.add_child(h)
	rows.add_child(UiKit.label("Season average: %s    ·    Career average: %s" % [_avg_text(d["vs_season"]), _avg_text(d["vs_career"])], 14, UiKit.MUTED))
	top.add_child(rows)
	root.add_child(_card(color, top))
	# His line.
	var ln: Dictionary = d["line"]
	var tiles := _hbox(10)
	var acc := "-" if float(ln["acc"]) < 0.0 else "%d%%" % roundi(float(ln["acc"]) * 100.0)
	for t in [["KILLS", str(ln["kills"])], ["K / D", "%.2f" % float(ln["kd"])], ["ASSISTS", str(ln["assists"])], ["ACCURACY", acc],
			["OBJECTIVE TIME", _fmt_time(float(ln["objective_s"]))], ["MINUTES", _fmt_time(float(ln["minutes"]))]]:
		var c := _vbox(0)
		c.add_child(UiKit.label(t[0], 11, UiKit.MUTED))
		c.add_child(UiKit.display(t[1], 26, UiKit.TEXT, true))
		tiles.add_child(_card(UiKit.MUTED, c))
	root.add_child(tiles)
	# Progression.
	var pr: Dictionary = d["prog"]
	var pv := _vbox(6)
	pv.add_child(_section("PROGRESSION"))
	var xp_line := "+%d XP" % int(pr["xp_total"])
	var mvp_bit := ", %d MVP bonus" % int(pr["xp_mvp"]) if int(pr["xp_mvp"]) > 0 else ""
	if int(pr["xp_bonus"]) > 0:
		xp_line += "   (%d for playing%s, %d good-game bonus)" % [int(pr["xp_base"]), mvp_bit, int(pr["xp_bonus"])]
	else:
		xp_line += "   (%d for playing%s, no good-game bonus)" % [int(pr["xp_base"]), mvp_bit]
	pv.add_child(UiKit.label(xp_line, 17, UiKit.INFO))
	var need := float(Progression.xp_progress(_season().player)[1])
	var leveled := int(pr["levels"]) > 0
	var bar := PlayerPages.Meter.new(float(pr["xp_after"]), need, UiKit.GOOD if leveled else UiKit.INFO, 0.0 if leveled else float(pr["xp_before"]), 10.0)
	bar.name = "XpBar"
	pv.add_child(bar)
	if leveled:
		pv.add_child(UiKit.label("LEVEL UP: level %d  ·  +%d skill point%s to spend" % [int(pr["level_after"]), int(pr["points"]), "" if int(pr["points"]) == 1 else "s"], 16, UiKit.GOOD))
	var meter_bits: Array = []
	for g in (pr["meters"] as Dictionary):
		var pct := roundi(float(pr["meters"][g]) / CapMeters.FULL * 100.0)
		if pct >= 1:
			meter_bits.append("%s +%d%%" % [String(Stats.GROUP_LABELS.get(StringName(g), g)), pct])
	if not meter_bits.is_empty():
		pv.add_child(UiKit.label("Ceiling meters (share of a point): " + ",  ".join(meter_bits), 14, UiKit.TEXT))
	if float(pr["brand_gain"]) >= 0.05:
		pv.add_child(UiKit.label("Brand +%.1f" % float(pr["brand_gain"]), 14, UiKit.GOLD))
	if float(pr["study_gain"]) >= 0.5:
		pv.add_child(UiKit.label("Star study +%d" % roundi(float(pr["study_gain"])), 14, UiKit.GOLD))
	root.add_child(_card(UiKit.INFO, pv))
	# Consequences, milestones and the Hall of Fame pace.
	var row := _hbox(12)
	var cons: Dictionary = d["consequences"]
	var cv := _vbox(4)
	cv.add_child(_section("WHAT IT COST"))
	cv.add_child(UiKit.label(String(cons["fatigue_text"]), 15, UiKit.TEXT))
	if bool(cons["injured"]):
		var inj := String(cons["injury"]) if String(cons["injury"]) != "" else "hurt"
		cv.add_child(UiKit.label("Injured: %s, out %d week%s." % [inj, int(cons["injury_weeks"]), "" if int(cons["injury_weeks"]) == 1 else "s"], 15, UiKit.BAD))
	var gm := int(cons["wear_games"])
	cv.add_child(UiKit.label("Wear: %s  ·  %d game%s this season" % [Wear.TIER_NAMES[int(cons["wear_tier"])], gm, "" if gm == 1 else "s"], 14, UiKit.MUTED))
	row.add_child(_card(UiKit.GOLD, cv))
	var hv := _vbox(4)
	hv.add_child(_section("MILESTONES AND THE HALL OF FAME"))
	var ms: Array = d["milestones"]
	hv.add_child(UiKit.label(("Milestone reached: " + ", ".join(ms)) if not ms.is_empty() else "No new milestone this game.", 15, UiKit.GOLD if not ms.is_empty() else UiKit.MUTED))
	var hof: Dictionary = d["hof"]
	var hb := _hbox(8)
	hb.add_child(PlayerPages.Meter.new(float(hof["score"]), maxf(1.0, float(hof["threshold"])), UiKit.GOLD, 0.0, 8.0))
	hb.add_child(UiKit.label("%d / %d" % [roundi(float(hof["score"])), roundi(float(hof["threshold"]))], 13, UiKit.GOLD))
	hv.add_child(hb)
	if int(hof["pace"]) >= 0:
		hv.add_child(UiKit.label("Career pace: %d (Hall of Fame needs %d)" % [int(hof["pace"]), roundi(float(hof["threshold"]))], 13, UiKit.MUTED))
	row.add_child(_card(UiKit.GOLD, hv))
	root.add_child(row)


func _dnp(root: VBoxContainer, d: Dictionary) -> void:
	var dn: Dictionary = d["dnp"]
	var v := _vbox(6)
	v.add_child(UiKit.display("DID NOT PLAY", 40, UiKit.MUTED, true))
	v.add_child(UiKit.label("Reason: %s" % dn["reason"], 18, UiKit.TEXT))
	if dn["where"] == PlayerCoach.WHERE_GREEN and String(dn["holder"]) != "":
		v.add_child(UiKit.label("To be called up you need %d OVR (you are %d) to pass %s." % [int(dn["target"]), int(dn["ovr"]), dn["holder"]], 15, UiKit.TEXT))
	elif String(dn["holder"]) != "" and int(dn["gap"]) > 0:
		v.add_child(UiKit.label("%s is ahead of you by %d OVR (you need %d)." % [dn["holder"], int(dn["gap"]), int(dn["target"])], 15, UiKit.TEXT))
	elif String(dn["holder"]) != "" and dn["where"] == PlayerCoach.WHERE_BENCH:
		v.add_child(UiKit.label("You match %s on rating: the coach is going with the starter." % dn["holder"], 15, UiKit.TEXT))
	if int(dn["plan_xp"]) > 0:
		v.add_child(UiKit.label("Practice and your weekly plan still paid about %d XP." % int(dn["plan_xp"]), 15, UiKit.INFO))
	root.add_child(_card(UiKit.MUTED, v))


func _team_strip(d: Dictionary, m: ScheduledMatch) -> Control:
	var t: Dictionary = d["team"]
	var h := _hbox(14)
	var won := bool(t["won"])
	var res := UiKit.label("WIN" if won else "LOSS", 20, UiKit.GOOD if won else UiKit.BAD)
	res.name = "Result"
	h.add_child(res)
	var opp: Team = t["opp"]
	var txt := UiKit.label("%s %s  %s" % ["vs" if bool(t["home"]) else "at", opp.name, t["score_line"]], 17, UiKit.TEXT)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(txt)
	if m != null and m.result != null:
		var b := UiKit.button("Box Score", func(): hub.open("Box Score", func(): return hub.pages.week_results(_season().week_label(m.week), [m])), 16)
		b.name = "BoxScore"
		b.custom_minimum_size = Vector2(UiKit.NAV_SECONDARY_SIZE.x, 40)
		h.add_child(b)
	return _card(UiKit.MUTED, h)
